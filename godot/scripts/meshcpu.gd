extends RefCounted
## Lote 42 — vértices de malhas na CPU, SEM ler de volta da GPU.
## No Vulkan do celular, get_mesh_arrays()/surface_get_arrays()/SurfaceTool.append_from() leem os
## vértices de volta da placa de vídeo: cada leitura faz a CPU parar e esperar a GPU terminar tudo.
## A cidade fazia isso em cada caixa (milhares) e o LOD médio dos carros em cada peça: a abertura
## levava ~120 s no POCO M6 Pro (no PC, com OpenGL por software, a mesma leitura é quase de graça).
## Aqui: caixas saem de um molde lido UMA vez (vértices × tamanho; normais/tangentes/UV da caixa não
## dependem do tamanho), outras primitivas ficam em cache pelos parâmetros, e malhas montadas guardam
## os próprios vértices na meta "cpu" (lidos uma vez por malha; malhas de modelo são compartilhadas).
## Ninguém pode alterar os arrays devolvidos (são compartilhados): duplique antes de mexer.

static var _box_tpl := {}      # subdivisões -> arrays da caixa de tamanho 1
static var _prim := {}         # chave dos parâmetros -> arrays
static var readbacks := 0      # leituras de volta feitas (para o diagnóstico)
static var avoided := 0        # leituras que o código antigo faria (cada caixa/primitiva/superfície pedida)

## arrays de uma caixa (BoxMesh) do tamanho dado, sem criar nem ler malha nenhuma
static func box(size: Vector3, sub := Vector3i.ZERO) -> Array:
	avoided += 1
	if not _box_tpl.has(sub):
		var u := BoxMesh.new()
		u.size = Vector3.ONE
		u.subdivide_width = sub.x
		u.subdivide_height = sub.y
		u.subdivide_depth = sub.z
		readbacks += 1
		_box_tpl[sub] = u.get_mesh_arrays()
	var t: Array = _box_tpl[sub]
	var out: Array = t.duplicate()
	out[Mesh.ARRAY_VERTEX] = Transform3D(Basis.from_scale(size), Vector3.ZERO) * (t[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	return out

## arrays de uma primitiva (caixa pelo molde; prisma/cilindro/esfera… em cache pelos parâmetros)
static func prim(mesh: Mesh) -> Array:
	if mesh is BoxMesh and not (mesh as BoxMesh).add_uv2:
		var bm: BoxMesh = mesh
		return box(bm.size, Vector3i(bm.subdivide_width, bm.subdivide_height, bm.subdivide_depth))
	if mesh is PrimitiveMesh:
		avoided += 1
		var key := _key(mesh)
		if not _prim.has(key):
			readbacks += 1
			_prim[key] = mesh.get_mesh_arrays()
		return _prim[key]
	return surf(mesh, 0)

static func _key(m: Object) -> String:
	var k := m.get_class()
	for p in m.get_property_list():
		if (p.usage & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var n: String = p.name
		if n.begins_with("resource_") or n == "material" or n == "script":
			continue
		k += "|" + n + "=" + var_to_str(m.get(n))
	return k

## arrays de uma superfície de qualquer malha; a 1ª leitura fica guardada na própria malha
static func surf(mesh: Mesh, si: int) -> Array:
	if mesh is PrimitiveMesh:
		return prim(mesh) if si == 0 else []
	var c: Array = mesh.get_meta("cpu") if mesh.has_meta("cpu") else []
	if c.size() != mesh.get_surface_count():
		c = []
		c.resize(mesh.get_surface_count())
	avoided += 1
	if c[si] == null:
		readbacks += 1
		c[si] = mesh.surface_get_arrays(si)
		mesh.set_meta("cpu", c)
	return c[si]

## guarda na malha os arrays que acabaram de ser usados para criá-la (evita a 1ª leitura de volta)
static func remember(mesh: ArrayMesh, si: int, arr: Array) -> void:
	var c: Array = mesh.get_meta("cpu") if mesh.has_meta("cpu") else []
	if c.size() < mesh.get_surface_count():
		c.resize(mesh.get_surface_count())
	c[si] = arr
	mesh.set_meta("cpu", c)

## triângulos (vértice a vértice) de todas as superfícies, como Mesh.get_faces(), sem ler da GPU
static func faces(mesh: Mesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	for si in mesh.get_surface_count():
		var a := surf(mesh, si)
		if a.is_empty():
			continue
		var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ix = a[Mesh.ARRAY_INDEX]
		if ix != null and (ix as PackedInt32Array).size() > 0:
			for i in ix:
				out.append(vs[i])
		else:
			out.append_array(vs)
	return out

## igual a SurfaceTool.append_from(mesh, si, xf), mas com os arrays já na CPU. `counters` guarda
## quantos vértices cada SurfaceTool já tem (para os índices); usar o mesmo dicionário para o mesmo st
static func append(st: SurfaceTool, a: Array, xf: Transform3D, counters: Dictionary) -> void:
	var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ns = a[Mesh.ARRAY_NORMAL]
	var tg = a[Mesh.ARRAY_TANGENT]
	var cs = a[Mesh.ARRAY_COLOR]
	var uv = a[Mesh.ARRAY_TEX_UV]
	var uv2 = a[Mesh.ARRAY_TEX_UV2]
	var ix = a[Mesh.ARRAY_INDEX]
	var has_n: bool = ns != null and (ns as PackedVector3Array).size() == vs.size()
	var has_t: bool = tg != null and (tg as PackedFloat32Array).size() >= vs.size() * 4
	var has_c: bool = cs != null and (cs as PackedColorArray).size() == vs.size()
	var has_u: bool = uv != null and (uv as PackedVector2Array).size() == vs.size()
	var has_u2: bool = uv2 != null and (uv2 as PackedVector2Array).size() == vs.size()
	var b := xf.basis
	var id := st.get_instance_id()
	var base: int = counters.get(id, 0)
	for i in vs.size():
		if has_n:
			st.set_normal(b * ns[i])
		if has_t:
			st.set_tangent(Plane(b * Vector3(tg[i * 4], tg[i * 4 + 1], tg[i * 4 + 2]), tg[i * 4 + 3]))
		if has_c:
			st.set_color(cs[i])
		if has_u:
			st.set_uv(uv[i])
		if has_u2:
			st.set_uv2(uv2[i])
		st.add_vertex(xf * vs[i])
	if ix != null and (ix as PackedInt32Array).size() > 0:
		for k in ix:
			st.add_index(base + k)
	counters[id] = base + vs.size()

## Lote 52: igual a st.commit(into), mas a malha já nasce com os vértices guardados na CPU (meta "cpu"):
## quem precisar dos vértices depois (LOD médio dos carros, amassado, sangue no carro) não lê da GPU.
static func commit(st: SurfaceTool, into: ArrayMesh = null) -> ArrayMesh:
	var arr := st.commit_to_arrays()
	var am := into if into != null else ArrayMesh.new()
	var vs = arr[Mesh.ARRAY_VERTEX]
	if vs == null or (vs as PackedVector3Array).is_empty():
		return am
	var si := am.get_surface_count()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	remember(am, si, arr)
	return am

## Lote 53: junta superfícies com arrays inteiros (transformação de PackedVector3Array é feita em C++),
## sem o laço vértice a vértice do SurfaceTool (no celular custava 20–34 ms por carro no LOD médio).
## Use um acumulador por (material, formato, índice); todas as superfícies dele têm o mesmo formato.
static func acc_new() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "t": PackedFloat32Array(),
		"c": PackedColorArray(), "u": PackedVector2Array(), "u2": PackedVector2Array(), "i": PackedInt32Array(),
		"hn": false, "ht": false, "hc": false, "hu": false, "hu2": false, "hi": false, "first": true}

static func acc_add(acc: Dictionary, a: Array, xf: Transform3D) -> void:
	if a.is_empty():
		return
	var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nv := vs.size()
	if nv == 0:
		return
	var ns = a[Mesh.ARRAY_NORMAL]
	var tg = a[Mesh.ARRAY_TANGENT]
	var cs = a[Mesh.ARRAY_COLOR]
	var uv = a[Mesh.ARRAY_TEX_UV]
	var uv2 = a[Mesh.ARRAY_TEX_UV2]
	var ix = a[Mesh.ARRAY_INDEX]
	var has_n: bool = ns != null and (ns as PackedVector3Array).size() == nv
	var has_t: bool = tg != null and (tg as PackedFloat32Array).size() >= nv * 4
	var has_c: bool = cs != null and (cs as PackedColorArray).size() == nv
	var has_u: bool = uv != null and (uv as PackedVector2Array).size() == nv
	var has_u2: bool = uv2 != null and (uv2 as PackedVector2Array).size() == nv
	var has_i: bool = ix != null and (ix as PackedInt32Array).size() > 0
	if acc.first:
		acc.first = false
		acc.hn = has_n; acc.ht = has_t; acc.hc = has_c; acc.hu = has_u; acc.hu2 = has_u2; acc.hi = has_i
	var base: int = (acc.v as PackedVector3Array).size()
	var vv: PackedVector3Array = acc.v
	vv.append_array(xf * vs)
	acc.v = vv
	var rot := Transform3D(xf.basis, Vector3.ZERO)
	if acc.hn:
		var nn: PackedVector3Array = acc.n
		if has_n:
			nn.append_array(rot * (ns as PackedVector3Array))
		else:
			var z := PackedVector3Array(); z.resize(nv); z.fill(Vector3.UP); nn.append_array(z)
		acc.n = nn
	if acc.ht:
		var tt: PackedFloat32Array = acc.t
		var o := tt.size()
		tt.resize(o + nv * 4)
		for i in nv:
			var w := Vector3(0, 0, 1)
			var sg := 1.0
			if has_t:
				w = xf.basis * Vector3(tg[i * 4], tg[i * 4 + 1], tg[i * 4 + 2])
				sg = tg[i * 4 + 3]
			tt[o + i * 4] = w.x; tt[o + i * 4 + 1] = w.y; tt[o + i * 4 + 2] = w.z; tt[o + i * 4 + 3] = sg
		acc.t = tt
	if acc.hc:
		var cc: PackedColorArray = acc.c
		if has_c:
			cc.append_array(cs)
		else:
			var z2 := PackedColorArray(); z2.resize(nv); z2.fill(Color.WHITE); cc.append_array(z2)
		acc.c = cc
	if acc.hu:
		var u1: PackedVector2Array = acc.u
		if has_u:
			u1.append_array(uv)
		else:
			var z3 := PackedVector2Array(); z3.resize(nv); u1.append_array(z3)
		acc.u = u1
	if acc.hu2:
		var u2: PackedVector2Array = acc.u2
		if has_u2:
			u2.append_array(uv2)
		else:
			var z4 := PackedVector2Array(); z4.resize(nv); u2.append_array(z4)
		acc.u2 = u2
	if acc.hi:
		var ii: PackedInt32Array = acc.i
		var o2 := ii.size()
		if has_i:
			var src: PackedInt32Array = ix
			ii.append_array(src)
			if base != 0:
				for k in src.size():
					ii[o2 + k] += base
		else:
			ii.resize(o2 + nv)
			for k in nv:
				ii[o2 + k] = base + k
		acc.i = ii

static func acc_commit(acc: Dictionary, am: ArrayMesh) -> bool:
	if (acc.v as PackedVector3Array).is_empty():
		return false
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = acc.v
	if acc.hn: arr[Mesh.ARRAY_NORMAL] = acc.n
	if acc.ht: arr[Mesh.ARRAY_TANGENT] = acc.t
	if acc.hc: arr[Mesh.ARRAY_COLOR] = acc.c
	if acc.hu: arr[Mesh.ARRAY_TEX_UV] = acc.u
	if acc.hu2: arr[Mesh.ARRAY_TEX_UV2] = acc.u2
	if acc.hi: arr[Mesh.ARRAY_INDEX] = acc.i
	var si := am.get_surface_count()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	remember(am, si, arr)
	return true
