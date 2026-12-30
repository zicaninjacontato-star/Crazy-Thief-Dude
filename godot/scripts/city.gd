extends Node3D
## Gera o bairro de teste: quadras com calçadas, prédios com fachadas PBR, ruas com faixas,
## postes e árvores (MultiMesh), além de toda a colisão estática.

const M := preload("res://scripts/mats.gd")

const W2 := preload("res://scripts/world2.gd")
const N := 7            # quadras por lado
const CELL := 64.0      # distância entre centros de quadras
# túnel norte–sul por baixo da cidade (x = TUN_X): bocas a céu aberto entre TUN_N0..TUN_N1 e TUN_S1..TUN_S0
const TUN_X := -128.0
const TUN_W := 14.0
const TUN_D := 7.0             # profundidade do piso
const TUN_N0 := 232.0          # começo da rampa norte (embaixo)
const TUN_N1 := 290.0          # boca norte (nível da rua)
const TUN_S1 := -232.0
const TUN_S0 := -292.0
# via expressa elevada norte–sul em cima da rua x = EXP_X
const EXP_X := 96.0
const EXP_H := 9.0
const ROADW := 14.0     # largura do asfalto entre quadras
const MCPU := preload("res://scripts/meshcpu.gd")
const SIDE := 4.0       # largura da calçada
var BLOCK := CELL - ROADW   # lado da laje da quadra (calçada + lotes)

var body: StaticBody3D
var rng := RandomNumberGenerator.new()
var lanes: Array = []   # pontos de rota de carros (centro das faixas)
var house_loops: Array = []   # índices em walk_loops das ruas de casas (norte/sul)
var walk_loops: Array = []  # percursos de pedestres (um por quadra)
var hospital_pos := Vector3.ZERO
var police_pos := Vector3.ZERO
var shops: Array = []   # {type, pos, name}
var lamp_mat: StandardMaterial3D
var bus_route: Array = []   # [{p: Vector3 (faixa), stop: bool}] em volta das quadras 1..3 x 1..3

## manual = true: o main chama build() aos poucos (tela de título com barra de progresso)
var manual := false
func _ready() -> void:
	if not manual:
		build()

func build(step: Callable = Callable()) -> void:
	_party_rng.seed = 99
	rng.seed = 2026
	body = StaticBody3D.new()
	body.name = "Colisao"
	add_child(body)
	_ground()
	for i in N:
		for j in N:
			_block(_center(i), _center(j))
		if step.is_valid():
			await step.call(0.05 + 0.45 * float(i + 1) / N, "Construindo a cidade")
	_markings()
	_props()
	_landmarks()
	_bus_line()
	_race_lot()
	if step.is_valid():
		await step.call(0.55, "Bairros, morros e ponte")
	_districts()
	_rail()
	_roads_flush()
	if step.is_valid():
		await step.call(0.62, "Juntando a cidade")
	_flush()
	for sc in _store_cars:
		var b: Dictionary = preload("res://scripts/carmodel.gd").build(sc[2], sc[3])
		var root: Node3D = b.root
		add_child(root)
		root.position = sc[0]
		root.rotation.y = sc[1]
		for wd in b.wheels:
			root.add_child(wd.node)
			wd.node.position = wd.pos

## linha de ônibus: retângulo em volta das quadras 1..3 x 1..3, com ponto no meio de cada lado
func _bus_line() -> void:
	var r := CELL * 0.5 + 2.6
	var x0 := _center(1) - r
	var x1 := _center(3) + r
	var z0 := _center(1) - r
	var z1 := _center(3) + r
	var xm := _center(2)
	var zm := _center(2)
	var pts := [[x0, z0, false], [x0, zm, true], [x0, z1, false], [xm, z1, true], [x1, z1, false], [x1, zm, true], [x1, z0, false], [xm, z0, true]]
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var pole := M.plain(Color(0.3, 0.32, 0.34), 0.4, 0.8)
	var roof := M.plain(Color(0.15, 0.4, 0.75), 0.4, 0.3)
	var glass := M.plain(Color(0.6, 0.7, 0.75), 0.1, 0.6)
	var bench := M.plain(Color(0.35, 0.22, 0.12), 0.7)
	for q in pts:
		var p := Vector3(q[0], 0.0, q[1])
		bus_route.append({"p": p, "stop": q[2]})
		if not q[2]:
			continue
		# abrigo na calçada, do lado de fora do retângulo
		var out := Vector3(signf(p.x - cx), 0, 0) if absf(p.x - cx) > absf(p.z - cz) else Vector3(0, 0, signf(p.z - cz))
		var c := p + out * 6.2 + Vector3(0, 0.15, 0)
		var side := Vector3(out.z, 0, out.x).abs()
		var lng := side * 3.2 + out.abs() * 0.12
		_box(Vector3(0.1, 2.6, 0.1), c + side * 1.5 + out * 0.5 + Vector3(0, 1.3, 0), pole, false)
		_box(Vector3(0.1, 2.6, 0.1), c - side * 1.5 + out * 0.5 + Vector3(0, 1.3, 0), pole, false)
		_box(side * 3.4 + out.abs() * 1.4 + Vector3(0, 0.08, 0), c + Vector3(0, 2.62, 0), roof, false)
		_box(lng + Vector3(0, 1.6, 0), c + out * 0.62 + Vector3(0, 1.2, 0), glass, true)
		_box(side * 2.4 + out.abs() * 0.4 + Vector3(0, 0.08, 0), c + out * 0.35 + Vector3(0, 0.48, 0), bench, false)
		_box(Vector3(0.08, 2.4, 0.08), c - out * 0.55 + side * 2.2 + Vector3(0, 1.2, 0), pole, true)
		_box(side * 0.5 + out.abs() * 0.06 + Vector3(0, 0.5, 0), c - out * 0.55 + side * 2.2 + Vector3(0, 2.6, 0), M.emissive(Color(0.15, 0.45, 0.95), 1.2), false)
		var lb := Label3D.new()
		lb.text = "ÔNIBUS"
		lb.font_size = 64
		lb.pixel_size = 0.004
		lb.outline_size = 8
		lb.shaded = false
		lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		lb.position = c - out * 0.55 + side * 2.2 + Vector3(0, 3.05, 0)
		add_child(lb)

func _flush() -> void:
	if OS.get_cmdline_user_args().has("--view=matstat"):
		var st := {}
		for mat in _batch:
			var m: StandardMaterial3D = mat
			var k := "tex" if m.albedo_texture else "notex"
			k += "_emi" if m.emission_enabled else ""
			k += "_tri" if m.uv1_triplanar else ""
			k += "_alpha" if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else ""
			k += "_nrm" if m.normal_enabled else ""
			k += "_vc" if m.vertex_color_use_as_albedo else ""
			st[k] = st.get(k, 0) + 1
		print("MATSTAT ", st, " total=", _batch.size())
	for mat in _batch:
		for ck in _batch[mat]:
			var mi := MeshInstance3D.new()
			mi.mesh = _batch[mat][ck].commit()
			mi.material_override = mat
			if ck is Vector3i and ck.z == 1:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if ck is Vector3i and ck.z == 2:
				# lote de detalhe: a distância conta até o centro do pedaço (meia diagonal ≈ 45 m)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = DET_RANGE * M.lod_k + DET_CELL * 0.71
				mi.visibility_range_end_margin = 6.0
				mi.add_to_group("city_det")
			add_child(mi)
	_batch.clear()
	_bcount.clear()
	_sh_flush()
	_occ_flush()

## Lote 61: OCLUSÃO. Cada prédio maciço (corpo dos prédios da grade e das casas) ganha uma caixa de
## oclusão um pouco MENOR que o visual (`OCC_IN` para dentro em cada lado, para nunca esconder algo que
## aparece de verdade). O Godot desenha essas caixas num buffer de profundidade na CPU (Embree) e não
## manda para a GPU o que ficou inteiro atrás delas: carros, pessoas, postes/árvores, pedaços da cidade.
## Só a câmera usa (a sombra não muda). Prédios ocos (lojas, hospital, delegacia, shopping) não entram.
const OCC_IN := 0.45
var _occ_v := PackedVector3Array()
var _occ_i := PackedInt32Array()
const _OCC_TRI := [0, 1, 2, 0, 2, 3, 4, 6, 5, 4, 7, 6, 0, 4, 5, 0, 5, 1, 1, 5, 6, 1, 6, 2, 2, 6, 7, 2, 7, 3, 3, 7, 4, 3, 4, 0]
func occ_box(xf: Transform3D, size: Vector3, center: Vector3) -> void:
	var h := Vector3(maxf(size.x * 0.5 - OCC_IN, 0.2), maxf(size.y * 0.5 - OCC_IN, 0.2), maxf(size.z * 0.5 - OCC_IN, 0.2))
	if size.x < 3.0 or size.z < 3.0 or size.y < 2.0:
		return
	var b := _occ_v.size()
	for k in 8:
		var y := -h.y if k < 4 else h.y
		var q := k % 4
		var x := -h.x if q == 0 or q == 3 else h.x
		var z := -h.z if q < 2 else h.z
		_occ_v.append(xf * (center + Vector3(x, y, z)))
	for t in _OCC_TRI:
		_occ_i.append(b + t)

func _occ_flush() -> void:
	if _occ_v.is_empty():
		return
	var ao := ArrayOccluder3D.new()
	ao.set_arrays(_occ_v, _occ_i)
	var oi := OccluderInstance3D.new()
	oi.name = "oclusao"
	oi.occluder = ao
	add_child(oi)
	print("OCC boxes=", _occ_v.size() / 8)
	_occ_v = PackedVector3Array()
	_occ_i = PackedInt32Array()

func _center(i: int) -> float:
	return (i - (N - 1) * 0.5) * CELL

func extent() -> float:
	return N * CELL * 0.5

## Caixas estáticas são acumuladas por material e fundidas numa malha só no fim (_flush):
## a cidade inteira vira ~15 draw calls em vez de centenas.
var _batch := {}

## material liso (só cor, sem textura/emissão/transparência): vai para um lote único com cor por
## vértice, separado só por rugosidade/metal. Antes eram ~580 materiais = ~580 malhas/draw calls.
var _vc_mats := {}
func _vc_key(mat: Material):
	if not (mat is StandardMaterial3D):
		return null
	var m: StandardMaterial3D = mat
	# letreiros/luzes de uma cor só (emissão sem textura): um material sem sombreamento com cor por vértice
	if m.emission_enabled and m.emission_texture == null and m.albedo_texture == null and m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		if not _vc_mats.has("emi"):
			var em := StandardMaterial3D.new()
			em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			em.vertex_color_use_as_albedo = true
			_vc_mats["emi"] = em
		return "emi"
	if m.emission_enabled or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or m.vertex_color_use_as_albedo or m.albedo_color.a < 0.99:
		return null
	# mesmo "acabamento" (texturas, rugosidade, metal, escala/triplanar) = mesmo material; a cor vai no vértice
	var key := "vc|%s|%s|%s|%.1f|%.1f|%s|%s" % [m.albedo_texture, m.normal_texture if m.normal_enabled else null, m.roughness_texture, snappedf(m.roughness, 0.1), snappedf(m.metallic, 0.1), m.uv1_scale, m.uv1_triplanar]
	if not _vc_mats.has(key):
		var vm: StandardMaterial3D = m.duplicate()
		vm.vertex_color_use_as_albedo = true
		vm.albedo_color = Color.WHITE
		vm.roughness = snappedf(m.roughness, 0.1)
		vm.metallic = snappedf(m.metallic, 0.1)
		_vc_mats[key] = vm
	return key

## Lote 45b: os lotes são separados também por pedaço do mapa (BATCH_CELL m). Antes cada material
## era UMA malha cobrindo o mapa inteiro: a câmera e principalmente a SOMBRA desenhavam a cidade
## toda (≈450 mil triângulos só na sombra). Mesmo material e mesma aparência; só dá para cortar.
const BATCH_CELL := 256.0
func _bst(mat: Material, at: Vector3, flat := false, det := false) -> SurfaceTool:
	var ck := Vector3i(floori(at.x / BATCH_CELL), floori(at.z / BATCH_CELL), 1 if flat else 0)
	if det:
		ck = Vector3i(floori(at.x / DET_CELL), floori(at.z / DET_CELL), 2)
	if not _batch.has(mat):
		_batch[mat] = {}
	var d: Dictionary = _batch[mat]
	if not d.has(ck):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		d[ck] = st
	return d[ck]

## Lote 52: peça rente ao chão (rua, calçada, faixa, grama, piso: topo ≤ 0,22 m e altura ≤ 0,3 m) vai num
## lote à parte que NÃO projeta sombra — ela continua recebendo sombra. A sombra dela cairia no próprio
## chão embaixo (invisível) e custava a GPU desenhar todo o piso de novo em cada divisão da sombra.
func _is_flat(arr: Array, xf: Transform3D) -> bool:
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	if vs.size() == 0 or vs.size() > 64:
		return false
	var y0 := INF
	var y1 := -INF
	for v in vs:
		var y: float = (xf * v).y
		y0 = minf(y0, y)
		y1 = maxf(y1, y)
	return y1 <= 0.22 and y1 - y0 <= 0.3

## Lote 53: SOMBRA em pedaços menores. Os lotes da cidade têm 256 m: a sombra do sol (45–75 m) desenhava
## o lote inteiro em cada divisão (no celular ~140 mil triângulos só de sombra). Agora a peça opaca vai
## para o lote normal SEM projetar sombra e uma cópia só de posições vai para um lote "só sombra" de
## SH_CELL m (mesma geometria = mesma sombra; material liso com o mesmo modo de face).
const SH_CELL := 64.0
static var SH_SPLIT := OS.get_environment("NOSHSPLIT") != "1"
var _sh := {}
var _sh_mats := {}
func _sh_ok(mat: Material) -> bool:
	return _sh_ok_s(mat)

static func _sh_ok_s(mat: Material) -> bool:
	if not (mat is BaseMaterial3D):
		return false
	var m: BaseMaterial3D = mat
	return m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not m.grow and m.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED

func _sh_add(arr: Array, xf: Transform3D, mat: BaseMaterial3D) -> void:
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var key := Vector3i(floori(xf.origin.x / SH_CELL), floori(xf.origin.z / SH_CELL), int(mat.cull_mode))
	if not _sh.has(key):
		_sh[key] = [PackedVector3Array(), PackedInt32Array()]
	var e: Array = _sh[key]
	var pv: PackedVector3Array = e[0]
	var pi: PackedInt32Array = e[1]
	var base := pv.size()
	pv.append_array(xf * vs)
	var ix = arr[Mesh.ARRAY_INDEX]
	if ix != null and (ix as PackedInt32Array).size() > 0:
		var o := pi.size()
		pi.append_array(ix)
		if base != 0:
			for k in (ix as PackedInt32Array).size():
				pi[o + k] += base
	else:
		var o2 := pi.size()
		pi.resize(o2 + vs.size())
		for k in vs.size():
			pi[o2 + k] = base + k
	e[0] = pv
	e[1] = pi

func _sh_flush() -> void:
	for key in _sh:
		var e: Array = _sh[key]
		if (e[0] as PackedVector3Array).is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = e[0]
		arr[Mesh.ARRAY_INDEX] = e[1]
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		if not _sh_mats.has(key.z):
			var sm := StandardMaterial3D.new()
			sm.cull_mode = key.z
			_sh_mats[key.z] = sm
		var mi := MeshInstance3D.new()
		mi.name = "shadow"
		mi.mesh = am
		mi.material_override = _sh_mats[key.z]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		add_child(mi)
	_sh.clear()

func _batch_add(mesh: Mesh, xf: Transform3D, mat: Material) -> void:
	_batch_arrays(MCPU.prim(mesh), xf, mat)

## Lote 52 (vindo do Lote 42 da branch de diagnóstico): junta os vértices sem ler nada de volta da
## GPU — no Vulkan do celular cada leitura faz a CPU esperar a placa (ver meshcpu.gd)
var _bcount := {}
## Lote 61: LOD de DETALHE. Peça pequena da cidade (maior lado < DET_SIZE: placas, letreiros, aparelhos
## de ar, bancos, lixeiras, janelinhas, molduras) vai para um lote de DET_CELL m que some de longe
## (`visibility_range_end`); o corpo dos prédios, ruas e o que é grande continuam até o horizonte.
## A sombra delas continua no lote "só sombra" (a sombra do sol só chega a 45–75 m mesmo).
const DET_SIZE := 2.0
const DET_CELL := 64.0
const DET_RANGE := 110.0
static var DET_ON := OS.get_environment("NODET") != "1"
func _is_detail(arr: Array, xf: Transform3D) -> bool:
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	if vs.size() == 0 or vs.size() > 64:
		return false
	var ab := AABB(xf * vs[0], Vector3.ZERO)
	for v in vs:
		ab = ab.expand(xf * v)
	return maxf(ab.size.x, maxf(ab.size.y, ab.size.z)) < DET_SIZE

func _batch_arrays(arr: Array, xf: Transform3D, mat: Material) -> void:
	var key = _vc_key(mat)
	var noc := _is_flat(arr, xf)
	var det: bool = DET_ON and SH_SPLIT and not noc and _sh_ok(mat) and _is_detail(arr, xf)
	if not noc and SH_SPLIT and _sh_ok(mat):
		_sh_add(arr, xf, mat)
		noc = true
	if key == null:
		MCPU.append(_bst(mat, xf.origin, noc, det), arr, xf, _bcount)
		return
	var vm: StandardMaterial3D = _vc_mats[key]
	var col: Color = (mat as StandardMaterial3D).albedo_color
	if key == "emi":
		var sm: StandardMaterial3D = mat
		col = sm.emission.lightened(clampf((sm.emission_energy_multiplier - 1.0) * 0.15, 0.0, 0.35))
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var tg = arr[Mesh.ARRAY_TANGENT]
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var stv: SurfaceTool = _bst(vm, xf.origin, noc, det)
	var has_tg: bool = tg != null and tg.size() >= vs.size() * 4
	for i in ix:
		stv.set_color(col)
		stv.set_normal((xf.basis * ns[i]).normalized())
		stv.set_uv(uvs[i])
		if has_tg:
			var t3 := (xf.basis * Vector3(tg[i * 4], tg[i * 4 + 1], tg[i * 4 + 2])).normalized()
			stv.set_tangent(Plane(t3, tg[i * 4 + 3]))
		stv.add_vertex(xf * vs[i])

func _box(size: Vector3, pos: Vector3, mat: Material, collide := true, parent: Node = self) -> void:
	if parent == self:
		_batch_arrays(MCPU.box(size), Transform3D(Basis(), pos), mat)
	else:
		var bm := BoxMesh.new()
		bm.size = size
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = mat
		mi.position = pos
		parent.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.position = pos
		body.add_child(cs)

func _ground() -> void:
	var ext := extent() + ROADW * 0.5
	var asphalt := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(ext * 2.0, ext * 2.0)
	asphalt.mesh = pm
	asphalt.material_override = M.asphalt()
	add_child(asphalt)
	# terra só na ilha (cidade + praia) e na península do aeroporto: mar em volta
	for r in W2.land_rects():
		# a ilha principal ganha um corte para o túnel (as bocas ficam a céu aberto; no meio, o teto)
		var pieces: Array = [r]
		var cols: Array = [Rect2(r.position.x + (4.0 if W2.beach_rect(r) else 0.0) - (4.0 if W2.beach_rect(r) else 0.0), r.position.y, r.size.x + (8.0 if W2.beach_rect(r) else 0.0), r.size.y)]
		# só a ilha principal (que contém o túnel): a ilha do sul também tem praia e ganhava um "corte"
		# com tamanho negativo = um plano de grama virado, visto por baixo ao sair do túnel
		if W2.beach_rect(r) and r.position.x < TUN_X - TUN_W and r.end.x > TUN_X + TUN_W and r.position.y < TUN_S0 and r.end.y > TUN_N1:
			var tx0 := TUN_X - TUN_W * 0.5
			var tx1 := TUN_X + TUN_W * 0.5
			pieces = [Rect2(r.position.x, r.position.y, tx0 - r.position.x, r.size.y), Rect2(tx1, r.position.y, r.end.x - tx1, r.size.y),
				Rect2(tx0, TUN_S1, TUN_W, TUN_N0 - TUN_S1), Rect2(tx0, TUN_N1, TUN_W, r.end.y - TUN_N1), Rect2(tx0, r.position.y, TUN_W, TUN_S0 - r.position.y)]
			cols = [Rect2(r.position.x, r.position.y, tx0 - r.position.x, r.size.y), Rect2(tx1, r.position.y, r.end.x + 8.0 - tx1, r.size.y),
				Rect2(tx0, TUN_N1, TUN_W, r.end.y - TUN_N1), Rect2(tx0, r.position.y, TUN_W, TUN_S0 - r.position.y)]
		for pr in pieces:
			var grass := MeshInstance3D.new()
			var gm := PlaneMesh.new()
			gm.size = (pr as Rect2).size
			grass.mesh = gm
			grass.position = Vector3((pr as Rect2).get_center().x, -0.03, (pr as Rect2).get_center().y)
			grass.material_override = M.grass()
			add_child(grass)
		# chão firme só em terra (o leito do mar fica no world2, a −12 m)
		for cr in cols:
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3((cr as Rect2).size.x, 20.0, (cr as Rect2).size.y)
			cs.shape = bx
			cs.position = Vector3((cr as Rect2).get_center().x, -10.0, (cr as Rect2).get_center().y)
			body.add_child(cs)

func _block(cx: float, cz: float) -> void:
	# laje da calçada (meio-fio de 15 cm)
	_box(Vector3(BLOCK, 0.15, BLOCK), Vector3(cx, 0.075, cz), M.sidewalk())
	# percurso de pedestres ao redor da quadra
	var r := BLOCK * 0.5 - 1.6
	walk_loops.append([Vector3(cx - r, 0.15, cz - r), Vector3(cx + r, 0.15, cz - r), Vector3(cx + r, 0.15, cz + r), Vector3(cx - r, 0.15, cz + r)])
	var inner := BLOCK - SIDE * 2.0
	var downtown: float = 1.0 - clamp(Vector2(cx, cz).length() / (extent() * 1.1), 0.0, 1.0)
	var plan := rng.randi_range(0, 9)
	# quadra com loja: prédios ao redor e a loja (com vitrine e interior visível) de frente para a rua sul
	var bi := roundi(cx / CELL + (N - 1) * 0.5)
	var bj := roundi(cz / CELL + (N - 1) * 0.5)
	if Vector2i(bi, bj) == POLICE_BLOCK:
		_police_station(cx, cz)
		return
	if Vector2i(bi, bj) == SAFE_BLOCK:
		_safehouse(cx, cz, inner, downtown)
		return
	if Vector2i(bi, bj) == HOSPITAL_BLOCK:
		_hospital(cx, cz)
		return
	if Vector2i(bi, bj) == GANG_BLOCK:
		_gang_hq(cx, cz, inner, "p", PI)
		return
	# fileira norte: rua só de casas · fileira sul: galpões e obras
	if bj == N - 1 and STORE_BLOCKS.get(Vector2i(bi, bj), "") == "":
		_houses_block(cx, cz, inner)
		return
	if bj == 0 and STORE_BLOCKS.get(Vector2i(bi, bj), "") == "":
		if bi == 1 or bi == 5:
			_construction(cx, cz, inner)
		else:
			_warehouses(cx, cz, inner)
		return
	_avenue = bj == 3 or bj == 4      # avenida central: térreo cheio de lojas
	var stype: String = STORE_BLOCKS.get(Vector2i(bi, bj), "")
	if stype != "":
		var hh := inner * 0.5
		_building(Rect2(cx - hh, cz - hh, hh - 9.0, inner), downtown * 0.6)
		_building(Rect2(cx + 9.0, cz - hh, hh - 9.0, inner), downtown * 0.6)
		_building(Rect2(cx - 9.0, cz - hh + 14.0, 18.0, inner - 14.0), downtown * 0.6)
		_store(Rect2(cx - 9.0, cz - hh, 18.0, 14.0), stype)
		return
	if plan == 0:
		_park(cx, cz, inner)
		return
	var lots: Array = []
	var h := inner * 0.5
	if plan < 3:
		lots.append(Rect2(cx - h, cz - h, inner, inner))
	elif plan < 6:
		lots.append(Rect2(cx - h, cz - h, inner * 0.5, inner))
		lots.append(Rect2(cx, cz - h, inner * 0.5, inner))
	else:
		for a in 2:
			for b in 2:
				lots.append(Rect2(cx - h + a * inner * 0.5, cz - h + b * inner * 0.5, inner * 0.5, inner * 0.5))
	for lot in lots:
		_building(lot, downtown)

var _avenue := false
func _building(lot: Rect2, downtown: float) -> void:
	var gap := 1.2
	var w := lot.size.x - gap * 2.0
	var d := lot.size.y - gap * 2.0
	var floors := int(round(lerp(2.0, 16.0, pow(downtown, 1.3)) * rng.randf_range(0.6, 1.25)))
	floors = clamp(floors, 2, 22)
	var style := rng.randi_range(0, 4)
	if floors > 11 and rng.randf() < 0.6:
		style = 2
	var hgt := floors * 3.4
	var c := lot.get_center()
	# térreo com vitrines (4 m) + corpo do prédio
	var ground_h := 4.0
	_box(Vector3(w, ground_h, d), Vector3(c.x, ground_h * 0.5 + 0.15, c.y), M.facade(4 if style != 4 else 0))
	_box(Vector3(w, hgt - ground_h, d), Vector3(c.x, ground_h + (hgt - ground_h) * 0.5 + 0.15, c.y), M.facade(style))
	occ_box(Transform3D.IDENTITY, Vector3(w, hgt + 0.9, d), Vector3(c.x, (hgt + 0.9) * 0.5 + 0.15, c.y))
	# marquise sobre o térreo
	var awn := M.plain(Color.from_hsv(rng.randf(), 0.55, 0.55), 0.6)
	_box(Vector3(w + 1.6, 0.25, d + 1.6), Vector3(c.x, ground_h + 0.25, c.y), awn, false)
	if _avenue:
		# avenida: letreiros luminosos coloridos das lojas do térreo nos 4 lados
		for sd in 4:
			for k in 2:
				var col := Color.from_hsv(rng.randf(), 0.75, 1.0)
				var off := (k - 0.5) * 0.45
				var pos := Vector3(c.x, ground_h - 0.5, c.y)
				var sz := Vector3(w * 0.35, 0.6, 0.12)
				match sd:
					0: pos += Vector3(off * w, 0, -d * 0.5 - 0.1)
					1: pos += Vector3(off * w, 0, d * 0.5 + 0.1)
					2:
						pos += Vector3(-w * 0.5 - 0.1, 0, off * d)
						sz = Vector3(0.12, 0.6, d * 0.35)
					3:
						pos += Vector3(w * 0.5 + 0.1, 0, off * d)
						sz = Vector3(0.12, 0.6, d * 0.35)
				_box(sz, pos, M.emissive(col, 1.4), false)
	# platibanda e laje de cobertura
	var top := hgt + 0.15
	var roof := M.concrete(Color(0.42, 0.41, 0.4))
	# platibanda e laje COM colisão (antes o jogador pisava 1 m abaixo e "afundava" no telhado)
	_box(Vector3(w + 0.5, 0.9, d + 0.5), Vector3(c.x, top + 0.45, c.y), roof, true)
	_box(Vector3(w - 0.3, 0.2, d - 0.3), Vector3(c.x, top + 0.95, c.y), M.concrete(Color(0.3, 0.3, 0.31)), true)
	# alguns prédios médios têm festa no terraço (piscina, churrasco, gente conversando)
	var party: bool = rooftops.size() < 4 and w >= 15.0 and d >= 15.0 and floors >= 4 and floors <= 14 and _party_rng.randf() < 0.3
	# cobertura à venda (Lote 28): o 1º prédio médio do centro sem festa (não gasta sorteio)
	var pent: bool = not party and not estates.has("pent") and w >= 15.0 and d >= 15.0 and floors >= 6 and floors <= 16 and absf(c.x) < 110.0 and absf(c.y) < 110.0
	# equipamentos no telhado (o sorteio acontece sempre, para não mudar o resto do mapa)
	for k in rng.randi_range(1, 4):
		var p := Vector3(c.x + rng.randf_range(-w * 0.3, w * 0.3), top + 1.6, c.y + rng.randf_range(-d * 0.3, d * 0.3))
		var esz := Vector3(rng.randf_range(1.5, 3.0), 1.2, rng.randf_range(1.5, 2.5))
		if not party and not pent:
			_box(esz, p, M.plain(Color(0.6, 0.62, 0.63), 0.4, 0.6), true)
	if party:
		_roof_party(c, w, d, top + 1.05)
	if pent:
		_penthouse(c, w, d, top + 1.05)

var rooftops: Array = []     # festas nos terraços: {top, entry, exit, people, pool, grill}
var _party_rng := RandomNumberGenerator.new()
func _roof_party(c: Vector2, w: float, d: float, fy: float) -> void:
	# lado da entrada: o que dá para a rua (longe do centro da quadra)
	var bi := roundi(c.x / CELL + (N - 1) * 0.5)
	var bj := roundi(c.y / CELL + (N - 1) * 0.5)
	var rel := c - Vector2(_center(bi), _center(bj))
	var sd := Vector2(0, 1)
	if absf(rel.x) > absf(rel.y) + 1.0:
		sd = Vector2(signf(rel.x), 0)
	elif absf(rel.y) > 1.0:
		sd = Vector2(0, signf(rel.y))
	var half := Vector2(w, d) * 0.5
	var edge := Vector2(c.x + sd.x * (half.x + 0.9), c.y + sd.y * (half.y + 0.9))
	var entry := Vector3(edge.x, 0.3, edge.y)
	# portaria no térreo
	var col := Color(0.2, 0.85, 1.0)
	_box(Vector3(2.4 if sd.y != 0 else 0.15, 2.6, 0.15 if sd.y != 0 else 2.4), Vector3(c.x + sd.x * (half.x + 0.08), 1.45, c.y + sd.y * (half.y + 0.08)), M.plain(Color(0.08, 0.08, 0.1), 0.3), false)
	var lb := Label3D.new()
	lb.text = "TERRAÇO · POOL PARTY"
	lb.double_sided = false
	lb.font_size = 64
	lb.pixel_size = 0.01
	lb.modulate = col
	lb.outline_size = 10
	lb.shaded = false
	lb.position = Vector3(edge.x, 3.4, edge.y)
	lb.rotation.y = atan2(sd.x, sd.y)
	add_child(lb)
	# deque de madeira e piscina (borda + água)
	var deck := M.wood()
	_box(Vector3(w - 1.2, 0.08, d - 1.2), Vector3(c.x, fy + 0.04, c.y), deck, false)
	var pw := w * 0.5
	var pd := d * 0.34
	var pc := Vector3(c.x - sd.x * w * 0.12, fy, c.y - sd.y * d * 0.12)
	var rim := M.concrete(Color(0.92, 0.92, 0.9))
	for k in 4:
		var horiz := k < 2
		var sz := Vector3(pw + 0.6, 0.55, 0.3) if horiz else Vector3(0.3, 0.55, pd)
		var off := Vector3(0, 0.27, (pd * 0.5 + 0.15) * (1 if k == 0 else -1)) if horiz else Vector3((pw * 0.5 + 0.15) * (1 if k == 2 else -1), 0.27, 0)
		_box(sz, pc + off, rim, true)
	_box(Vector3(pw, 0.4, pd), pc + Vector3(0, 0.2, 0), M.plain(Color(0.25, 0.6, 0.85), 0.3), false)
	var wt := MeshInstance3D.new()
	var wm := PlaneMesh.new()
	wm.size = Vector2(pw, pd)
	wt.mesh = wm
	wt.material_override = M.water()
	wt.position = pc + Vector3(0, 0.46, 0)
	add_child(wt)
	# espreguiçadeiras, guarda-sóis, churrasqueira, mesa, caixas de som e luzes
	var ppl: Array = []
	var side := Vector3(sd.y, 0, -sd.x) if sd.y != 0 else Vector3(0, 0, 1)
	for k in 4:
		var lp := pc + side * ((k - 1.5) * 2.4) + Vector3(sd.x, 0, sd.y) * (pd * 0.5 + 1.8 if sd.y != 0 else pw * 0.5 + 1.8)
		_box(Vector3(0.7, 0.3, 1.8), lp + Vector3(0, 0.25, 0), M.plain([Color(0.95, 0.95, 0.95), Color(0.95, 0.5, 0.1)][k % 2], 0.6), false)
	for k in 2:
		var up := pc + side * (k * 2.0 - 1.0) * (pw * 0.5 + 1.6) + Vector3(0, 0, 0)
		_box(Vector3(0.08, 2.3, 0.08), up + Vector3(0, 1.15, 0), M.plain(Color(0.8, 0.8, 0.8), 0.4), false)
		_box(Vector3(2.4, 0.12, 2.4), up + Vector3(0, 2.3, 0), M.plain([Color(0.95, 0.2, 0.3), Color(0.2, 0.7, 0.9)][k], 0.7), false)
	var gp := Vector3(c.x + sd.x * (half.x - 2.5) + side.x * (w * 0.3), fy, c.y + sd.y * (half.y - 2.5) + side.z * (d * 0.3))
	if sd.y == 0:
		gp = Vector3(c.x + sd.x * (half.x - 2.5), fy, c.y + d * 0.3)
	_box(Vector3(1.6, 0.9, 0.7), gp + Vector3(0, 0.45, 0), M.plain(Color(0.12, 0.12, 0.13), 0.4, 0.5), true)
	_box(Vector3(1.5, 0.05, 0.6), gp + Vector3(0, 0.93, 0), M.emissive(Color(1.0, 0.35, 0.05), 1.6), false)
	var mesa := gp + Vector3(-sd.x * 3.0, 0, -sd.y * 3.0) + side * 2.0
	_box(Vector3(1.8, 0.08, 0.9), mesa + Vector3(0, 0.75, 0), deck, false)
	_box(Vector3(0.12, 0.72, 0.12), mesa + Vector3(0, 0.37, 0), deck, false)
	for k in 2:
		_box(Vector3(0.6, 1.1, 0.6), Vector3(c.x, fy, c.y) + side * (k * 2.0 - 1.0) * (minf(w, d) * 0.5 - 1.2) + Vector3(0, 0.55, 0), M.plain(Color(0.05, 0.05, 0.06), 0.4), false)
	for k in 10:
		var t := float(k) / 9.0
		var lp2 := Vector3(c.x, fy + 2.6, c.y) + side * lerpf(-0.45, 0.45, t) * maxf(w, d) + Vector3(sd.x, 0, sd.y) * 0.3 * minf(w, d)
		_box(Vector3(0.18, 0.18, 0.18), lp2, M.emissive(Color.from_hsv(t, 0.7, 1.0), 1.8), false)
	var li := OmniLight3D.new()
	li.omni_range = 16.0
	li.light_energy = 0.8
	li.light_color = Color(1.0, 0.8, 0.6)
	li.position = Vector3(c.x, fy + 3.5, c.y)
	li.add_to_group("lim_light")
	add_child(li)
	# gente: rodinhas de conversa no deque, churrasqueiro, gente na beira da piscina
	var grill_man := gp + Vector3(-sd.x * 1.0, 0, -sd.y * 1.0)
	for k in 7:
		var ang := float(k) / 7.0 * TAU
		var r := minf(w, d) * 0.5 - 2.2
		var pp2 := Vector3(c.x + cos(ang) * r * 0.9, fy, c.y + sin(ang) * r * 0.9)
		if pp2.distance_to(pc) < maxf(pw, pd) * 0.5 + 0.8:
			pp2 = pp2 + (pp2 - pc).normalized() * 2.0
		ppl.append([pp2, atan2(c.x - pp2.x, c.y - pp2.z)])
	ppl.append([grill_man, atan2(gp.x - grill_man.x, gp.z - grill_man.z)])
	# saída: porta da escada no terraço
	var ex := Vector3(edge.x - sd.x * 2.6, fy, edge.y - sd.y * 2.6) + side * (maxf(w, d) * 0.3)
	_box(Vector3(1.6, 2.4, 1.6), ex + Vector3(0, 1.2, 0) - Vector3(sd.x, 0, sd.y) * 1.2, M.concrete(Color(0.5, 0.5, 0.52)), true)
	rooftops.append({"top": Vector3(c.x, fy, c.y), "entry": entry, "exit": ex, "people": ppl, "pool": pc + Vector3(0, 0.46, 0), "fee": 50,
		"rect": Rect2(c.x - w * 0.5, c.y - d * 0.5, w, d), "pool_size": Vector2(pw, pd)})

# ---------------------------------------------------------------- imóveis à venda (Lote 28)
## estates[id] = {name, price, door (onde aparece COMPRAR/ENTRAR na rua), sign (placa VENDE-SE), sign_yaw,
## bed (DORMIR = salvar), spawn (renascer/carregar), garage: [[posição, yaw], ...], up/down (cobertura)}
var estates := {}

## cobertura: suíte de vidro no terraço com cama, sala, jacuzzi e deque; portaria na rua (elevador)
func _penthouse(c: Vector2, w: float, d: float, fy: float) -> void:
	var bi := roundi(c.x / CELL + (N - 1) * 0.5)
	var bj := roundi(c.y / CELL + (N - 1) * 0.5)
	var rel := c - Vector2(_center(bi), _center(bj))
	var sd := Vector2(0, 1)
	if absf(rel.x) > absf(rel.y) + 1.0:
		sd = Vector2(signf(rel.x), 0)
	elif absf(rel.y) > 1.0:
		sd = Vector2(0, signf(rel.y))
	var a := atan2(sd.x, sd.y)
	var W: float = w if sd.y != 0.0 else d      # largura ao longo da fachada (x local)
	var D: float = d if sd.y != 0.0 else w      # profundidade (z local, +z = rua)
	var base := Transform3D(Basis(Vector3.UP, a), Vector3(c.x, fy, c.y))
	var gbase := Transform3D(Basis(Vector3.UP, a), Vector3(c.x, 0.0, c.y))
	# portaria no térreo (porta escura + placa)
	_lb(gbase, Vector3(2.4, 2.6, 0.15), Vector3(0, 1.45, D * 0.5 + 0.08), M.plain(Color(0.08, 0.08, 0.1), 0.3), false)
	_lb(gbase, Vector3(3.2, 0.12, 1.4), Vector3(0, 2.9, D * 0.5 + 0.7), M.plain(Color(0.85, 0.75, 0.45), 0.4, 0.6), false)
	# deque e suíte de vidro
	var deck := M.wood()
	_lb(base, Vector3(W - 1.2, 0.08, D - 1.2), Vector3(0, 0.04, 0), deck, false)
	var sw := minf(W - 2.4, 14.0)
	var sz0 := -D * 0.5 + 1.0
	var sz1 := sz0 + 7.0
	var gl := M.plain(Color(0.55, 0.72, 0.82), 0.05, 0.3)
	gl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gl.albedo_color = Color(0.55, 0.72, 0.82, 0.25)
	var frame := M.plain(Color(0.12, 0.12, 0.13), 0.4, 0.6)
	var H := 3.0
	_lb(base, Vector3(sw, H, 0.2), Vector3(0, H * 0.5, sz0), M.plain(Color(0.92, 0.9, 0.86), 0.8), true)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(0.1, H, 7.0), Vector3(sx * sw * 0.5, H * 0.5, (sz0 + sz1) * 0.5), gl, true)
		_lb(base, Vector3(0.18, H, 0.18), Vector3(sx * sw * 0.5, H * 0.5, sz1), frame, true)
		# frente de vidro com porta de 1,6 m no meio
		var segw := sw * 0.5 - 0.8
		_lb(base, Vector3(segw, H, 0.1), Vector3(sx * (0.8 + segw * 0.5), H * 0.5, sz1), gl, true)
		_lb(base, Vector3(0.12, H, 0.12), Vector3(sx * 0.86, H * 0.5, sz1), frame, false)
	_lb(base, Vector3(1.6, H - 2.35, 0.1), Vector3(0, 2.35 + (H - 2.35) * 0.5, sz1), frame, true)
	_lb(base, Vector3(sw + 0.6, 0.25, 7.6), Vector3(0, H + 0.12, (sz0 + sz1) * 0.5), M.plain(Color(0.95, 0.95, 0.95), 0.7), true)
	_lb(base, Vector3(sw - 0.4, 0.04, 6.6), Vector3(0, 0.1, (sz0 + sz1) * 0.5), M.plain(Color(0.78, 0.7, 0.6), 0.35), false)
	# cama de casal, criado-mudo, sofá, TV, tapete, planta
	var bx := -sw * 0.5 + 2.2
	var bz := sz0 + 1.5
	_lb(base, Vector3(2.0, 0.45, 2.3), Vector3(bx, 0.33, bz), M.wood(), true)
	_lb(base, Vector3(1.9, 0.2, 2.2), Vector3(bx, 0.65, bz), M.plain(Color(0.95, 0.95, 0.97), 0.9), false)
	_lb(base, Vector3(1.9, 0.22, 1.2), Vector3(bx, 0.72, bz + 0.45), M.plain(Color(0.15, 0.2, 0.35), 0.9), false)
	_lb(base, Vector3(1.9, 1.1, 0.12), Vector3(bx, 0.65, sz0 + 0.2), M.plain(Color(0.25, 0.18, 0.12), 0.6), false)
	_lb(base, Vector3(0.5, 0.5, 0.5), Vector3(bx + 1.4, 0.3, sz0 + 0.5), M.wood(), false)
	_lb(base, Vector3(0.25, 0.05, 0.25), Vector3(bx + 1.4, 0.58, sz0 + 0.5), M.emissive(Color(1.0, 0.85, 0.6), 2.0), false)
	var sx2 := sw * 0.5 - 2.6
	_lb(base, Vector3(2.6, 0.45, 0.9), Vector3(sx2, 0.3, sz0 + 4.0), M.plain(Color(0.25, 0.25, 0.28), 0.8), true)
	_lb(base, Vector3(2.6, 0.5, 0.2), Vector3(sx2, 0.7, sz0 + 4.45), M.plain(Color(0.25, 0.25, 0.28), 0.8), false)
	_lb(base, Vector3(2.0, 1.1, 0.06), Vector3(sx2, 1.6, sz0 + 0.18), M.plain(Color(0.02, 0.02, 0.03), 0.2, 0.4), false)
	_lb(base, Vector3(1.8, 0.02, 1.4), Vector3(sx2, 0.13, sz0 + 2.3), M.plain(Color(0.6, 0.25, 0.2), 0.95), false)
	_lb(base, Vector3(0.5, 1.2, 0.5), Vector3(sw * 0.5 - 0.6, 0.6, sz1 - 0.6), M.plain(Color(0.2, 0.5, 0.22), 0.9), false)
	var li := OmniLight3D.new()
	li.omni_range = 9.0
	li.light_energy = 0.6
	li.light_color = Color(1.0, 0.85, 0.7)
	li.position = base * Vector3(0, H - 0.4, (sz0 + sz1) * 0.5)
	li.add_to_group("lim_light")
	add_child(li)
	# jacuzzi e espreguiçadeiras no deque, vasos na borda
	var jz := Vector3(-W * 0.22, 0, sz1 + 3.0)
	_lb(base, Vector3(2.6, 0.6, 2.6), jz + Vector3(0, 0.3, 0), M.concrete(Color(0.9, 0.9, 0.88)), true)
	var wt := MeshInstance3D.new()
	var wm := PlaneMesh.new()
	wm.size = Vector2(2.1, 2.1)
	wt.mesh = wm
	wt.material_override = M.water()
	wt.transform = base * Transform3D(Basis(), jz + Vector3(0, 0.62, 0))
	add_child(wt)
	for k in 2:
		_lb(base, Vector3(0.7, 0.3, 1.8), Vector3(W * 0.1 + k * 1.2, 0.25, sz1 + 3.0), M.plain([Color(0.95, 0.95, 0.95), Color(0.1, 0.1, 0.12)][k], 0.6), false)
	for k in 4:
		_lb(base, Vector3(0.6, 0.9, 0.6), Vector3((k - 1.5) * W * 0.28, 0.45, D * 0.5 - 1.2), M.plain(Color(0.2, 0.45, 0.2), 0.9), false)
	# casinha do elevador no terraço (porta para descer)
	var ex := Vector3(W * 0.5 - 2.2, 0, D * 0.5 - 2.8)
	_lb(base, Vector3(2.0, 2.6, 2.0), ex + Vector3(0, 1.3, -1.6), M.concrete(Color(0.5, 0.5, 0.52)), true)
	_lb(base, Vector3(1.1, 2.1, 0.06), ex + Vector3(0, 1.05, -0.58), M.plain(Color(0.6, 0.62, 0.66), 0.3, 0.8), false)
	# vagas na rua em frente (2 carros), paralelas à calçada
	var gar: Array = []
	for k in 2:
		gar.append([gbase * Vector3(-3.5 + k * 7.0, 0.7, D * 0.5 + 4.6), a + PI * 0.5])
	estates["pent"] = {"name": "Cobertura", "price": 45000, "door": gbase * Vector3(0, 0.3, D * 0.5 + 1.0), "sign": gbase * Vector3(-2.4, 2.2, D * 0.5 + 0.25), "sign_yaw": a,
		"bed": base * Vector3(bx + 1.3, 0.1, bz), "spawn": base * Vector3(0, 0.3, sz1 - 1.5), "up": base * Vector3(ex.x, 0.3, ex.z), "down": base * Vector3(ex.x, 0.3, ex.z),
		"garage": gar, "icon": "home"}

## casa de praia (ilha do sul): sala com janelão para o mar, quarto, varanda e garagem coberta
func _beach_house(base: Transform3D) -> void:
	var wallm := M.plain(Color(0.96, 0.94, 0.88), 0.85)
	var trim := M.plain(Color(0.2, 0.55, 0.7), 0.7)
	var gl := M.plain(Color(0.55, 0.72, 0.82), 0.05, 0.3)
	gl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gl.albedo_color = Color(0.55, 0.72, 0.82, 0.25)
	var H := 3.2
	var x0 := -7.0
	var x1 := 3.5
	var z0 := -6.5
	var z1 := 2.0        # frente (rua)
	_lb(base, Vector3(x1 - x0, 0.25, z1 - z0), Vector3((x0 + x1) * 0.5, 0.12, (z0 + z1) * 0.5), M.wood(), true)
	_lb(base, Vector3(x1 - x0, H, 0.2), Vector3((x0 + x1) * 0.5, H * 0.5 + 0.2, z0), wallm, true)
	_lb(base, Vector3(0.2, H, z1 - z0), Vector3(x0, H * 0.5 + 0.2, (z0 + z1) * 0.5), wallm, true)
	_lb(base, Vector3(0.2, H, z1 - z0), Vector3(x1, H * 0.5 + 0.2, (z0 + z1) * 0.5), wallm, true)
	# frente: porta (x −4,5, 1,3 m), parede e janelão de vidro
	_lb(base, Vector3(1.2, H, 0.2), Vector3(x0 + 0.6, H * 0.5 + 0.2, z1), wallm, true)
	_lb(base, Vector3(1.3, H - 2.35, 0.2), Vector3(-4.55, 2.55 + (H - 2.35) * 0.5, z1), wallm, true)
	_lb(base, Vector3(1.2, H, 0.2), Vector3(-3.3, H * 0.5 + 0.2, z1), wallm, true)
	_lb(base, Vector3(x1 - (-2.7), H - 0.6, 0.08), Vector3((x1 - 2.7) * 0.5, H * 0.5 + 0.2, z1), gl, true)
	_lb(base, Vector3(x1 - (-2.7), 0.3, 0.22), Vector3((x1 - 2.7) * 0.5, H + 0.05, z1), trim, false)
	# parede interna (quarto no fundo à esquerda) com porta
	_lb(base, Vector3(2.2, H, 0.15), Vector3(x0 + 1.1, H * 0.5 + 0.2, -2.6), wallm, true)
	_lb(base, Vector3(2.2, H, 0.15), Vector3(-1.6, H * 0.5 + 0.2, -2.6), wallm, true)
	_lb(base, Vector3(0.15, H, 3.9), Vector3(-0.5, H * 0.5 + 0.2, -4.55), wallm, true)
	# telhado plano com beiral e deque em cima
	_lb(base, Vector3(x1 - x0 + 1.2, 0.25, z1 - z0 + 3.2), Vector3((x0 + x1) * 0.5, H + 0.32, (z0 + z1) * 0.5 + 1.0), M.plain(Color(0.9, 0.9, 0.88), 0.8), true)
	_lb(base, Vector3(x1 - x0 + 1.25, 0.35, 0.1), Vector3((x0 + x1) * 0.5, H + 0.32, z1 + 2.6), trim, false)
	# varanda (deque na frente) com 2 cadeiras e rede
	_lb(base, Vector3(x1 - x0, 0.2, 2.6), Vector3((x0 + x1) * 0.5, 0.1, z1 + 1.3), M.wood(), true)
	for px in [x0 + 0.2, x1 - 0.2, -3.0]:
		_lb(base, Vector3(0.15, H, 0.15), Vector3(px, H * 0.5 + 0.2, z1 + 2.5), M.wood(), true)
	_lb(base, Vector3(0.6, 0.4, 0.6), Vector3(0.0, 0.4, z1 + 1.4), M.plain(Color(0.95, 0.5, 0.15), 0.8), false)
	_lb(base, Vector3(0.6, 0.4, 0.6), Vector3(1.6, 0.4, z1 + 1.4), M.plain(Color(0.2, 0.55, 0.7), 0.8), false)
	# dentro: cama, sofá, mesa, cozinha americana, tapete, luz
	var bed := Vector3(-5.6, 0.25, -5.0)
	_lb(base, Vector3(2.0, 0.4, 2.2), bed + Vector3(0, 0.2, 0), M.wood(), true)
	_lb(base, Vector3(1.9, 0.18, 2.1), bed + Vector3(0, 0.48, 0), M.plain(Color(0.95, 0.95, 0.97), 0.9), false)
	_lb(base, Vector3(1.9, 0.2, 1.0), bed + Vector3(0, 0.55, 0.5), M.plain(Color(0.2, 0.55, 0.7), 0.9), false)
	_lb(base, Vector3(2.4, 0.45, 0.9), Vector3(0.8, 0.45, -1.2), M.plain(Color(0.85, 0.8, 0.7), 0.85), true)
	_lb(base, Vector3(2.4, 0.5, 0.2), Vector3(0.8, 0.85, -1.6), M.plain(Color(0.85, 0.8, 0.7), 0.85), false)
	_lb(base, Vector3(1.2, 0.05, 0.7), Vector3(0.8, 0.62, 0.2), M.wood(), false)
	_lb(base, Vector3(3.0, 0.95, 0.7), Vector3(1.8, 0.7, -5.9), M.plain(Color(0.9, 0.9, 0.92), 0.4), true)
	_lb(base, Vector3(3.0, 0.05, 0.75), Vector3(1.8, 1.2, -5.9), M.plain(Color(0.25, 0.25, 0.27), 0.3), false)
	_lb(base, Vector3(2.2, 0.02, 1.6), Vector3(0.8, 0.26, -0.3), M.plain(Color(0.85, 0.65, 0.35), 0.95), false)
	var li := OmniLight3D.new()
	li.omni_range = 8.0
	li.light_energy = 0.5
	li.light_color = Color(1.0, 0.85, 0.7)
	li.position = base * Vector3(-2.0, H - 0.3, -2.0)
	li.add_to_group("lim_light")
	add_child(li)
	# garagem coberta ao lado (2 vagas em fila)
	var gx := 6.6
	for pz in [-6.0, 2.6]:
		for px in [gx - 1.9, gx + 1.9]:
			_lb(base, Vector3(0.15, 2.7, 0.15), Vector3(px, 1.35, pz), M.wood(), true)
	_lb(base, Vector3(4.4, 0.15, 9.4), Vector3(gx, 2.75, -1.7), trim, true)
	_lb(base, Vector3(3.8, 0.04, 9.0), Vector3(gx, 0.05, -1.7), M.concrete(Color(0.7, 0.7, 0.68)), false)
	var gar := [[base * Vector3(gx, 0.7, 0.4), base.basis.get_euler().y], [base * Vector3(gx, 0.7, -4.2), base.basis.get_euler().y]]
	map_houses.append(PackedVector2Array([Vector2((base * Vector3(x0, 0, z0)).x, (base * Vector3(x0, 0, z0)).z), Vector2((base * Vector3(x1, 0, z0)).x, (base * Vector3(x1, 0, z0)).z), Vector2((base * Vector3(x1, 0, z1)).x, (base * Vector3(x1, 0, z1)).z), Vector2((base * Vector3(x0, 0, z1)).x, (base * Vector3(x0, 0, z1)).z)]))
	estates["beach"] = {"name": "Casa de praia", "price": 28000, "door": base * Vector3(-4.55, 0.3, z1 + 1.6), "sign": base * Vector3(-1.5, 1.4, z1 + 2.62), "sign_yaw": base.basis.get_euler().y,
		"bed": base * Vector3(-4.3, 0.3, -5.0), "spawn": base * Vector3(-3.0, 0.4, -1.0), "garage": gar, "icon": "home"}

## galpão-garagem: barracão aberto na frente com 6 vagas pintadas e escritório com cama de campanha
func _garage_lot(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	_box(Vector3(inner, 0.06, inner), Vector3(cx, 0.18, cz), M.concrete(Color(0.45, 0.45, 0.46)), false)
	var W := inner - 6.0
	var D := h - 1.0
	var bz := cz + h - 1.0 - D      # frente do galpão (abre para o pátio, lado −z)
	var bz1 := cz + h - 1.0          # fundo
	var H := 7.0
	var shed := M.plain(Color(0.55, 0.6, 0.66), 0.6, 0.4)
	var dark := M.plain(Color(0.25, 0.27, 0.3), 0.5, 0.5)
	_box(Vector3(W, H, 0.3), Vector3(cx, H * 0.5 + 0.2, bz1), shed)
	_box(Vector3(0.3, H, D), Vector3(cx - W * 0.5, H * 0.5 + 0.2, (bz + bz1) * 0.5), shed)
	_box(Vector3(0.3, H, D), Vector3(cx + W * 0.5, H * 0.5 + 0.2, (bz + bz1) * 0.5), shed)
	var open_w := W - 9.0      # vão da porta (o escritório fica no canto esquerdo)
	_box(Vector3(W - open_w, H, 0.3), Vector3(cx - W * 0.5 + (W - open_w) * 0.5, H * 0.5 + 0.2, bz), shed)
	_box(Vector3(open_w, H - 4.6, 0.3), Vector3(cx + W * 0.5 - open_w * 0.5, 4.6 + (H - 4.6) * 0.5 + 0.2, bz), shed)
	_box(Vector3(open_w, 0.5, 0.5), Vector3(cx + W * 0.5 - open_w * 0.5, 4.5, bz - 0.1), M.plain(Color(0.85, 0.65, 0.1), 0.6), false)
	_box(Vector3(W + 1.0, 0.4, D + 1.0), Vector3(cx, H + 0.4, (bz + bz1) * 0.5), dark)
	_box(Vector3(W - 0.6, 0.05, D - 0.6), Vector3(cx, 0.23, (bz + bz1) * 0.5), M.concrete(Color(0.5, 0.5, 0.52)), false)
	for k in 4:
		_box(Vector3(W * 0.6, 0.08, 0.4), Vector3(cx, H - 0.05, bz + D * (k + 0.5) / 4.0), M.emissive(Color(1, 0.97, 0.9), 2.2), false)
	var li := OmniLight3D.new()
	li.omni_range = 22.0
	li.light_energy = 0.7
	li.position = Vector3(cx + 4.0, H - 1.0, (bz + bz1) * 0.5)
	li.add_to_group("lim_light")
	add_child(li)
	# 6 vagas (linhas amarelas), carros de frente para a porta
	var gar: Array = []
	var x_from := cx - W * 0.5 + 9.0
	var bay := (W - 9.0) / 6.0
	for k in 6:
		var px := x_from + bay * (k + 0.5)
		gar.append([Vector3(px, 0.7, bz1 - 4.2), PI])
		_box(Vector3(0.12, 0.02, 7.0), Vector3(x_from + bay * k, 0.26, bz1 - 4.2), M.plain(Color(0.95, 0.8, 0.1), 0.7), false)
	_box(Vector3(0.12, 0.02, 7.0), Vector3(x_from + bay * 6, 0.26, bz1 - 4.2), M.plain(Color(0.95, 0.8, 0.1), 0.7), false)
	# escritório (canto esquerdo): paredes, porta, mesa, cama de campanha, armário
	var ox0 := cx - W * 0.5
	var ox1 := ox0 + 8.0
	_wall_x(ox0, ox1, bz + 6.0, 0.2, 3.0, [], dark)
	_wall_z(bz, bz + 6.0, ox1, 0.2, 3.0, [[bz + 3.0, 1.4]], dark)
	_box(Vector3(8.0, 0.2, 6.0), Vector3(ox0 + 4.0, 3.3, bz + 3.0), dark)
	_table(Vector3(ox0 + 2.0, 0.2, bz + 1.6), Vector2(1.6, 0.8), Color(0.45, 0.35, 0.25))
	_chair(Vector3(ox0 + 2.0, 0.2, bz + 2.4), PI)
	var cot := Vector3(ox0 + 5.8, 0.2, bz + 4.6)
	_box(Vector3(2.1, 0.35, 0.9), cot + Vector3(0, 0.2, 0), M.plain(Color(0.3, 0.35, 0.25), 0.8), true)
	_box(Vector3(2.0, 0.12, 0.85), cot + Vector3(0, 0.42, 0), M.plain(Color(0.6, 0.6, 0.55), 0.9), false)
	_box(Vector3(0.6, 1.9, 0.5), Vector3(ox0 + 0.6, 1.15, bz + 4.8), M.plain(Color(0.4, 0.42, 0.45), 0.4, 0.7), true)
	var li2 := OmniLight3D.new()
	li2.omni_range = 6.0
	li2.light_energy = 0.5
	li2.position = Vector3(ox0 + 4.0, 2.8, bz + 3.0)
	li2.add_to_group("lim_light")
	add_child(li2)
	# bancada de ferramentas no fundo
	_box(Vector3(3.0, 0.95, 0.8), Vector3(cx + W * 0.5 - 2.0, 0.68, bz1 - 0.7), M.wood(), true)
	_box(Vector3(3.0, 1.2, 0.06), Vector3(cx + W * 0.5 - 2.0, 2.0, bz1 - 0.2), M.plain(Color(0.3, 0.3, 0.32), 0.5, 0.6), false)
	estates["garage"] = {"name": "Galpão-garagem", "price": 36000, "door": Vector3(cx + 3.0, 0.3, bz - 3.5), "sign": Vector3(cx - W * 0.5 + 4.5, 2.6, bz - 0.2), "sign_yaw": PI,
		"bed": cot + Vector3(0, 0.1, -1.0), "spawn": Vector3(ox0 + 4.0, 0.4, bz + 3.0), "garage": gar, "icon": "home"}

# ---------------------------------------------------------------- boate (Lote 28b)
## Galpão da quadra (3,0) vira a BOATE NEON: fila na porta com corda e segurança (ENTRAR $30),
## pista de dança com piso que pisca, cabine do DJ, bar com bartender, área VIP e escritório com o
## cofre (negócio à venda). Pontos em `club` para o main/estate: entrada, saída, pista, bar, cofre.
var club := {}
var club_tiles: Array = []      # 4 materiais do piso (o main troca as cores no ritmo)
func _club(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	_box(Vector3(inner, 0.06, inner), Vector3(cx, 0.18, cz), M.concrete(Color(0.32, 0.32, 0.34)), false)
	var W := 34.0
	var D := 26.0
	var x0 := cx - W * 0.5
	var x1 := cx + W * 0.5
	var z0 := cz - h + 4.0          # fachada (rua ao sul)
	var z1 := z0 + D
	var H := 7.0
	var ext := M.plain(Color(0.09, 0.08, 0.12), 0.6)
	var inn := M.plain(Color(0.06, 0.05, 0.08), 0.9)
	_wall_x(x0, x1, z0, 0.2, H, [[cx, 2.4]], ext, 0.4)
	_wall_x(x0, x1, z1, 0.2, H, [], ext, 0.4)
	_wall_z(z0, z1, x0, 0.2, H, [], ext, 0.4)
	_wall_z(z0, z1, x1, 0.2, H, [], ext, 0.4)
	_box(Vector3(W + 0.8, 0.4, D + 0.8), Vector3(cx, H + 0.4, (z0 + z1) * 0.5), M.plain(Color(0.2, 0.2, 0.22), 0.6))
	_box(Vector3(W - 0.6, 0.06, D - 0.6), Vector3(cx, 0.24, (z0 + z1) * 0.5), inn, false)
	_box(Vector3(W - 0.8, 0.08, D - 0.8), Vector3(cx, H + 0.15, (z0 + z1) * 0.5), M.plain(Color(0.03, 0.03, 0.04), 0.9), false)
	# fachada: faixas de neon, marquise, corda de veludo (colisão) e luzes
	var mag := M.emissive(Color(1.0, 0.15, 0.75), 2.6)
	var cya := M.emissive(Color(0.15, 0.85, 1.0), 2.6)
	_box(Vector3(W, 0.18, 0.1), Vector3(cx, H - 0.4, z0 - 0.26), mag, false)
	_box(Vector3(W, 0.18, 0.1), Vector3(cx, 0.6, z0 - 0.26), cya, false)
	_box(Vector3(6.0, 0.25, 2.4), Vector3(cx, 3.2, z0 - 1.2), M.plain(Color(0.05, 0.05, 0.06), 0.4, 0.5), false)
	_box(Vector3(6.0, 0.08, 0.1), Vector3(cx, 3.05, z0 - 2.4), mag, false)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.12, 1.0, 0.12), Vector3(cx + sx * 1.6, 0.7, z0 - 1.9), M.plain(Color(0.85, 0.7, 0.2), 0.3, 0.9), false)
	_box(Vector3(3.2, 0.1, 0.1), Vector3(cx, 1.05, z0 - 1.9), M.plain(Color(0.55, 0.05, 0.12), 0.8), false)
	_col_box(Vector3(3.4, 2.4, 0.4), Transform3D(Basis(), Vector3(cx, 1.3, z0 - 1.9)))
	var nm := Label3D.new()
	nm.text = "BOATE NEON"
	nm.font_size = 120
	nm.pixel_size = 0.012
	nm.modulate = Color(1.0, 0.3, 0.85)
	nm.outline_modulate = Color(0.1, 0.0, 0.2)
	nm.outline_size = 14
	nm.shaded = false
	nm.double_sided = false
	nm.rotation.y = PI
	nm.position = Vector3(cx, H - 1.4, z0 - 0.3)
	add_child(nm)
	# pista de dança: 6×5 placas de 2 m em 4 materiais que piscam
	club_tiles = []
	for k in 4:
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color(0.05, 0.05, 0.05)
		tm.emission_enabled = true
		tm.emission = Color.from_hsv(k * 0.25, 0.9, 1.0)
		tm.emission_energy_multiplier = 1.4
		club_tiles.append(tm)
	var dcx := cx
	var dcz := z0 + 13.0
	# (Lote 57) 1 MultiMesh por material (antes 30 malhas = 30 draw calls, visíveis de longe)
	var tbm := BoxMesh.new()
	tbm.size = Vector3(1.92, 0.05, 1.92)
	var tpos: Array = [[], [], [], []]
	for i in 6:
		for j in 5:
			tpos[(i + j * 2) % 4].append(Vector3(dcx - 5.0 + i * 2.0, 0.29, dcz - 4.0 + j * 2.0))
	for k in 4:
		var tmm := MultiMesh.new()
		tmm.transform_format = MultiMesh.TRANSFORM_3D
		tmm.mesh = tbm
		tmm.instance_count = tpos[k].size()
		for q in tpos[k].size():
			tmm.set_instance_transform(q, Transform3D(Basis(), tpos[k][q]))
		var tmi := MultiMeshInstance3D.new()
		tmi.multimesh = tmm
		tmi.material_override = club_tiles[k]
		add_child(tmi)
	# cabine do DJ (fundo), caixas de som, bola espelhada
	_box(Vector3(5.0, 1.1, 1.4), Vector3(cx, 0.75, z1 - 3.2), M.plain(Color(0.08, 0.08, 0.1), 0.4, 0.5), true)
	_box(Vector3(5.0, 0.12, 0.05), Vector3(cx, 0.9, z1 - 3.93), cya, false)
	_box(Vector3(1.0, 0.08, 0.6), Vector3(cx - 1.2, 1.34, z1 - 3.2), M.plain(Color(0.2, 0.2, 0.22), 0.3, 0.7), false)
	_box(Vector3(1.0, 0.08, 0.6), Vector3(cx + 1.2, 1.34, z1 - 3.2), M.plain(Color(0.2, 0.2, 0.22), 0.3, 0.7), false)
	_box(Vector3(9.0, 3.0, 0.1), Vector3(cx, 3.8, z1 - 0.35), M.emissive(Color(0.35, 0.1, 0.9), 1.2), false)
	for sx in [-1.0, 1.0]:
		_box(Vector3(1.4, 2.6, 1.2), Vector3(cx + sx * 4.2, 1.5, z1 - 2.0), M.plain(Color(0.05, 0.05, 0.06), 0.5), true)
		_box(Vector3(0.9, 0.9, 0.05), Vector3(cx + sx * 4.2, 1.9, z1 - 2.63), M.plain(Color(0.2, 0.2, 0.22), 0.4, 0.6), false)
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 1.1
	sm.radial_segments = 12
	sm.rings = 6
	ball.mesh = sm
	ball.material_override = M.plain(Color(0.85, 0.85, 0.9), 0.05, 1.0)
	ball.position = Vector3(dcx, H - 1.0, dcz)
	add_child(ball)
	# bar (parede oeste): balcão, prateleira de garrafas iluminada, banquetas
	var bx := x0 + 2.4
	_box(Vector3(1.0, 1.1, 12.0), Vector3(bx, 0.75, z0 + 12.0), M.plain(Color(0.12, 0.08, 0.06), 0.4), true)
	_box(Vector3(1.1, 0.06, 12.1), Vector3(bx, 1.33, z0 + 12.0), M.plain(Color(0.7, 0.7, 0.75), 0.15, 0.8), false)
	_box(Vector3(0.05, 0.08, 12.0), Vector3(bx + 0.53, 0.35, z0 + 12.0), mag, false)
	_box(Vector3(0.4, 2.2, 12.0), Vector3(x0 + 0.45, 2.1, z0 + 12.0), M.emissive(Color(0.9, 0.6, 0.25), 0.7), false)
	for k in 10:
		_box(Vector3(0.12, 0.3, 0.12), Vector3(x0 + 0.5, 2.0 + (k % 2) * 0.8, z0 + 7.0 + k * 1.1), M.emissive(Color.from_hsv(k * 0.13, 0.7, 0.9), 1.5), false)
	for k in 6:
		var sp := Vector3(bx + 1.2, 0.2, z0 + 7.5 + k * 1.8)
		_box(Vector3(0.08, 0.75, 0.08), sp + Vector3(0, 0.4, 0), M.plain(Color(0.7, 0.7, 0.75), 0.2, 0.9), false)
		_box(Vector3(0.45, 0.08, 0.45), sp + Vector3(0, 0.8, 0), M.plain(Color(0.6, 0.05, 0.15), 0.7), false)
	# VIP (leste): sofás em U e mesinhas
	for k in 3:
		var vz := z0 + 6.0 + k * 5.0
		_box(Vector3(1.0, 0.5, 3.4), Vector3(x1 - 1.0, 0.45, vz), M.plain(Color(0.45, 0.05, 0.3), 0.6), true)
		_box(Vector3(0.3, 0.8, 3.4), Vector3(x1 - 0.55, 0.85, vz), M.plain(Color(0.45, 0.05, 0.3), 0.6), false)
		_box(Vector3(1.0, 0.45, 1.0), Vector3(x1 - 2.6, 0.45, vz), M.plain(Color(0.1, 0.1, 0.12), 0.2, 0.6), true)
		_box(Vector3(0.2, 0.05, 0.2), Vector3(x1 - 2.6, 0.7, vz), cya, false)
	# escritório (canto nordeste) com porta e cofre
	var ox0 := x1 - 7.0
	var oz0 := z1 - 6.0
	_wall_x(ox0, x1, oz0, 0.2, 3.0, [[ox0 + 1.4, 1.2]], M.plain(Color(0.2, 0.18, 0.22), 0.8))
	_wall_z(oz0, z1, ox0, 0.2, 3.0, [], M.plain(Color(0.2, 0.18, 0.22), 0.8))
	_box(Vector3(7.0, 0.2, 6.0), Vector3(ox0 + 3.5, 3.3, oz0 + 3.0), M.plain(Color(0.2, 0.18, 0.22), 0.8))
	_table(Vector3(ox0 + 3.5, 0.2, oz0 + 3.0), Vector2(1.8, 0.9), Color(0.35, 0.25, 0.15))
	_chair(Vector3(ox0 + 3.5, 0.2, oz0 + 3.9), PI)
	var safe := Vector3(x1 - 1.0, 0.2, z1 - 1.0)
	_box(Vector3(0.9, 1.1, 0.8), safe + Vector3(0, 0.55, 0), M.plain(Color(0.22, 0.24, 0.26), 0.35, 0.8), true)
	_box(Vector3(0.14, 0.14, 0.06), safe + Vector3(-0.42, 0.62, 0.12), M.plain(Color(0.85, 0.75, 0.3), 0.3, 0.9), false)
	# luzes coloridas (o main troca a cor no ritmo)
	var lights: Array = []
	for k in 2:
		var li := OmniLight3D.new()
		li.omni_range = 14.0
		li.light_energy = 1.4
		li.light_color = Color.from_hsv(k * 0.5, 0.8, 1.0)
		li.position = Vector3(dcx + (k * 2 - 1) * 4.0, H - 1.5, dcz)
		li.add_to_group("lim_light")
		add_child(li)
		lights.append(li)
	var li2 := OmniLight3D.new()
	li2.omni_range = 9.0
	li2.light_energy = 0.7
	li2.light_color = Color(1.0, 0.7, 0.4)
	li2.position = Vector3(bx + 1.0, 3.0, z0 + 12.0)
	li2.add_to_group("lim_light")
	add_child(li2)
	club = {"entry": Vector3(cx, 0.3, z0 - 3.4), "in": Vector3(cx, 0.35, z0 + 2.2), "exit": Vector3(cx, 0.35, z0 + 1.0),
		"floor": Rect2(dcx - 6.0, dcz - 5.0, 12.0, 10.0), "rect": Rect2(x0 + 0.5, z0 + 0.5, W - 1.0, D - 1.0), "lights": lights, "ball": ball,
		"bar": Rect2(bx + 0.9, z0 + 6.5, 2.0, 11.0), "dj": Vector3(cx, 0.25, z1 - 2.2), "bouncer": Vector3(cx + 2.4, 0.3, z0 - 2.6), "fee": 30}
	map_houses.append(PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]))
	_store_info["club"] = {"door": Vector3(cx, 0.3, z0 - 1.2), "counter": Vector3(bx, 0.3, z0 + 12.0), "clerk": Vector3(bx - 0.9, 0.3, z0 + 12.0), "center": Vector3(cx, 0.3, (z0 + z1) * 0.5),
		"x0": x0, "x1": x1, "z0": z0, "z1": z1, "safe": safe + Vector3(-1.1, 0.1, 0)}

# ---------------------------------------------------------------- Lote 29b: posto, centro esportivo e trem
## POSTO (quadra 0,0): cobertura com 4 bombas (cada uma é um corpo próprio: explodem), loja de
## conveniência com caixa (assaltável), placa alta de preços. `gas` = {pumps: [{node, pos}], ...}
var gas := {}
func _gas_station(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	_box(Vector3(inner, 0.06, inner), Vector3(cx, 0.18, cz), M.concrete(Color(0.5, 0.5, 0.5)), false)
	var white := M.plain(Color(0.93, 0.93, 0.94), 0.5)
	var red := M.plain(Color(0.8, 0.08, 0.06), 0.5)
	# cobertura
	var ccz := cz - h + 13.0
	_box(Vector3(24.0, 0.7, 14.0), Vector3(cx, 5.6, ccz), white, true)
	_box(Vector3(24.2, 0.5, 14.2), Vector3(cx, 5.1, ccz), red, false)
	for k in 6:
		_box(Vector3(0.5, 0.05, 2.4), Vector3(cx - 8.0 + (k % 3) * 8.0, 5.23, ccz - 3.0 + (k / 3) * 6.0), M.emissive(Color(1.0, 0.97, 0.9), 2.2), false)
	for px in [-10.0, 10.0]:
		for pz in [-5.5, 5.5]:
			_box(Vector3(0.5, 5.3, 0.5), Vector3(cx + px, 2.8, ccz + pz), white, true)
	# ilhas e bombas
	var pumps: Array = []
	for ix in [-5.0, 5.0]:
		_box(Vector3(1.4, 0.25, 8.0), Vector3(cx + ix, 0.3, ccz), M.concrete(Color(0.75, 0.75, 0.73)), true)
		for iz in [-2.2, 2.2]:
			var pos := Vector3(cx + ix, 0.42, ccz + iz)
			var b := StaticBody3D.new()
			b.position = pos
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3(0.8, 1.9, 0.6)
			cs.shape = bx
			cs.position = Vector3(0, 0.95, 0)
			b.add_child(cs)
			for part in [[Vector3(0.8, 1.9, 0.6), Vector3(0, 0.95, 0), red], [Vector3(0.82, 0.5, 0.62), Vector3(0, 1.55, 0), white],
					[Vector3(0.5, 0.3, 0.05), Vector3(0, 1.3, 0.32), M.emissive(Color(0.3, 0.9, 0.5), 1.2)], [Vector3(0.5, 0.3, 0.05), Vector3(0, 1.3, -0.32), M.emissive(Color(0.3, 0.9, 0.5), 1.2)],
					[Vector3(0.12, 0.7, 0.12), Vector3(0.46, 0.9, 0), M.plain(Color(0.08, 0.08, 0.08), 0.6)]]:
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = part[0]
				mi.mesh = bm
				mi.position = part[1]
				mi.material_override = part[2]
				b.add_child(mi)
			b.set_meta("pump", pumps.size())
			add_child(b)
			pumps.append({"node": b, "pos": pos})
	# loja de conveniência (fundos), frente para as bombas
	var zf := cz + 1.0
	var zb := zf + 13.0
	var x0 := cx - 10.0
	var x1 := cx + 10.0
	var ext := M.facade(4)
	_box(Vector3(20.0, 4.6, 0.3), Vector3(cx, 2.45, zb), ext)
	_box(Vector3(0.3, 4.6, 13.0), Vector3(x0, 2.45, (zf + zb) * 0.5), ext)
	_box(Vector3(0.3, 4.6, 13.0), Vector3(x1, 2.45, (zf + zb) * 0.5), ext)
	_box(Vector3(20.6, 0.5, 13.6), Vector3(cx, 4.95, (zf + zb) * 0.5), M.concrete(Color(0.4, 0.4, 0.42)))
	_box(Vector3(20.6, 0.9, 0.3), Vector3(cx, 4.4, zf - 0.1), red, false)
	var g2 := M.plain(Color(0.55, 0.72, 0.82), 0.05, 0.3)
	g2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g2.albedo_color = Color(0.55, 0.72, 0.82, 0.25)
	_box(Vector3(8.6, 3.4, 0.06), Vector3(cx - 5.7, 1.9, zf), g2)
	_box(Vector3(8.6, 3.4, 0.06), Vector3(cx + 5.7, 1.9, zf), g2)
	_box(Vector3(2.8, 1.0, 0.3), Vector3(cx, 3.7, zf), M.plain(Color(0.1, 0.1, 0.11), 0.4, 0.6))
	_box(Vector3(19.4, 0.06, 12.4), Vector3(cx, 0.24, (zf + zb) * 0.5), M.plain(Color(0.85, 0.85, 0.82), 0.3), false)
	for k in 3:
		_box(Vector3(2.4, 0.06, 0.5), Vector3(cx - 5.0 + k * 5.0, 4.62, (zf + zb) * 0.5), M.emissive(Color(1, 0.97, 0.9), 2.5), false)
	for k in 3:
		var sx := cx - 6.0 + k * 3.0
		_box(Vector3(0.6, 1.8, 6.0), Vector3(sx, 1.1, zb - 5.0), M.plain(Color(0.75, 0.75, 0.78), 0.4, 0.5), true)
		for r in 3:
			_box(Vector3(0.65, 0.25, 5.6), Vector3(sx, 0.6 + r * 0.55, zb - 5.0), M.plain(Color.from_hsv(float(k * 3 + r) / 9.0, 0.6, 0.8), 0.6), false)
	_box(Vector3(1.2, 1.9, 0.8), Vector3(x1 - 1.0, 1.15, zb - 1.0), M.plain(Color(0.2, 0.5, 0.85), 0.3), true)      # geladeira
	var cnt := Vector3(cx + 6.0, 0.3, zf + 3.0)
	_box(Vector3(3.0, 1.05, 0.8), cnt + Vector3(0, 0.35, 0), M.wood(), true)
	_box(Vector3(0.4, 0.3, 0.35), cnt + Vector3(0.6, 1.05, 0), M.plain(Color(0.12, 0.12, 0.13), 0.4), false)
	var nm := Label3D.new()
	nm.text = "POSTO MAUÁ · CONVENIÊNCIA"
	nm.font_size = 70
	nm.pixel_size = 0.008
	nm.modulate = Color(1.0, 0.9, 0.3)
	nm.outline_size = 10
	nm.shaded = false
	nm.double_sided = false
	nm.rotation.y = PI
	nm.position = Vector3(cx, 4.4, zf - 0.3)
	add_child(nm)
	# placa alta de preços na esquina
	var pole := Vector3(cx - h + 2.0, 0.2, cz - h + 2.0)
	_box(Vector3(0.5, 9.0, 0.5), pole + Vector3(0, 4.5, 0), M.plain(Color(0.3, 0.3, 0.32), 0.4, 0.7), true)
	_box(Vector3(3.6, 3.0, 0.4), pole + Vector3(0, 8.0, 0), red, false)
	# Lote 47: texto fixo nas duas faces da placa (antes era um texto "virado para a câmera" no meio
	# da caixa: a placa vermelha cortava as letras)
	for sd in [1.0, -1.0]:
		var pr := Label3D.new()
		pr.text = "POSTO\nGASOLINA 5,99\nETANOL 3,89"
		pr.font_size = 44
		pr.pixel_size = 0.0085
		pr.modulate = Color(1, 1, 1)
		pr.outline_size = 6
		pr.shaded = false
		pr.double_sided = false
		pr.rotation.y = 0.0 if sd > 0.0 else PI
		pr.position = pole + Vector3(0, 8.0, sd * 0.215)
		add_child(pr)
	gas = {"pumps": pumps, "canopy": Vector3(cx, 0.3, ccz), "center": Vector3(cx, 0.3, cz)}
	_store_info["gas"] = {"door": Vector3(cx, 0.3, zf - 1.2), "counter": cnt, "clerk": cnt + Vector3(0, 0, 1.0), "center": Vector3(cx, 0.3, (zf + zb) * 0.5),
		"x0": x0, "x1": x1, "z0": zf, "z1": zb}
	map_houses.append(PackedVector2Array([Vector2(x0, zf), Vector2(x1, zf), Vector2(x1, zb), Vector2(x0, zb)]))

## CENTRO ESPORTIVO (quadra 4,0): academia (esteiras, saco de pancada, halteres, supino) e quadra
## de basquete cercada com tabela. `sports` = {stations: [{kind, pos, yaw}], hoop, spot, court, gym_door}
var sports := {}
func _sports(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	_box(Vector3(inner, 0.06, inner), Vector3(cx, 0.18, cz), M.concrete(Color(0.48, 0.48, 0.5)), false)
	# ---- academia (lado oeste)
	var x0 := cx - h + 1.0
	var x1 := x0 + 20.0
	var z0 := cz - h + 1.5      # frente (rua ao sul)
	var z1 := z0 + 17.0
	var H := 5.0
	var wall := M.plain(Color(0.22, 0.24, 0.3), 0.7)
	var inn := M.plain(Color(0.92, 0.92, 0.9), 0.8)
	_wall_x(x0, x1, z0, 0.2, H, [[x0 + 10.0, 2.6]], wall, 0.3)
	_wall_x(x0, x1, z1, 0.2, H, [], wall, 0.3)
	_wall_z(z0, z1, x0, 0.2, H, [], wall, 0.3)
	_wall_z(z0, z1, x1, 0.2, H, [], wall, 0.3)
	_box(Vector3(20.6, 0.4, 17.6), Vector3((x0 + x1) * 0.5, H + 0.4, (z0 + z1) * 0.5), M.concrete(Color(0.35, 0.35, 0.37)))
	_box(Vector3(19.4, 0.05, 16.4), Vector3((x0 + x1) * 0.5, 0.24, (z0 + z1) * 0.5), M.plain(Color(0.12, 0.12, 0.14), 0.9), false)
	_box(Vector3(19.4, 0.08, 16.4), Vector3((x0 + x1) * 0.5, H + 0.15, (z0 + z1) * 0.5), inn, false)
	_box(Vector3(19.0, 2.4, 0.05), Vector3((x0 + x1) * 0.5, 1.8, z1 - 0.2), M.plain(Color(0.7, 0.8, 0.85), 0.02, 0.9), false)   # espelho
	for k in 3:
		_box(Vector3(2.4, 0.06, 0.5), Vector3(x0 + 4.0 + k * 6.0, H + 0.08, (z0 + z1) * 0.5), M.emissive(Color(1, 0.97, 0.9), 2.5), false)
	var li := OmniLight3D.new()
	li.omni_range = 16.0
	li.light_energy = 1.3
	li.position = Vector3((x0 + x1) * 0.5, H - 0.6, (z0 + z1) * 0.5)
	li.add_to_group("lim_light")
	add_child(li)
	var stations: Array = []
	var dark := M.plain(Color(0.08, 0.08, 0.09), 0.5, 0.4)
	var steel := M.plain(Color(0.7, 0.72, 0.75), 0.3, 0.9)
	# esteiras (olham para o espelho do fundo)
	for k in 3:
		var tp := Vector3(x0 + 3.0 + k * 2.4, 0.25, z1 - 3.5)
		_box(Vector3(0.9, 0.25, 2.1), tp + Vector3(0, 0.12, 0), dark, true)
		_box(Vector3(0.08, 1.2, 0.08), tp + Vector3(-0.42, 0.75, 0.9), steel, false)
		_box(Vector3(0.08, 1.2, 0.08), tp + Vector3(0.42, 0.75, 0.9), steel, false)
		_box(Vector3(0.9, 0.35, 0.2), tp + Vector3(0, 1.4, 0.95), dark, false)
		stations.append({"kind": "tread", "pos": tp + Vector3(0, 0.27, 0), "yaw": 0.0})
	# sacos de pancada pendurados
	for k in 2:
		var bp := Vector3(x0 + 12.0 + k * 3.0, 0.25, z1 - 4.0)
		_box(Vector3(0.1, 1.6, 0.1), bp + Vector3(0, 4.0, 0), M.plain(Color(0.2, 0.2, 0.2), 0.5, 0.6), false)
		_box(Vector3(0.6, 1.3, 0.6), bp + Vector3(0, 2.2, 0), M.plain(Color(0.6, 0.08, 0.06), 0.6), false)
		stations.append({"kind": "bag", "pos": bp + Vector3(0, 0, -1.0), "yaw": 0.0})
	# halteres (suporte + espelho) e supino
	var dr := Vector3(x1 - 2.5, 0.25, z0 + 6.0)
	_box(Vector3(0.8, 1.0, 3.0), dr + Vector3(0, 0.5, 0), dark, true)
	for k in 5:
		_box(Vector3(0.3, 0.14, 0.14), dr + Vector3(0, 0.95, -1.2 + k * 0.6), steel, false)
	stations.append({"kind": "curl", "pos": dr + Vector3(-1.3, 0, 0), "yaw": -PI * 0.5})
	var bn := Vector3(x1 - 6.0, 0.25, z0 + 10.5)
	_box(Vector3(0.5, 0.45, 1.8), bn + Vector3(0, 0.22, 0), M.plain(Color(0.1, 0.1, 0.12), 0.6), true)
	_box(Vector3(1.9, 0.05, 0.05), bn + Vector3(0, 1.1, -0.7), steel, false)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.08, 1.1, 0.08), bn + Vector3(sx * 0.6, 0.55, -0.7), steel, false)
		_box(Vector3(0.08, 0.4, 0.4), bn + Vector3(sx * 0.95, 1.1, -0.7), dark, false)
	stations.append({"kind": "curl", "pos": bn + Vector3(0, 0, 1.4), "yaw": PI})
	# recepção
	_box(Vector3(2.6, 1.05, 0.8), Vector3(x0 + 3.0, 0.75, z0 + 3.0), M.wood(), true)
	var nm := Label3D.new()
	nm.text = "ACADEMIA FORÇA TOTAL"
	nm.font_size = 80
	nm.pixel_size = 0.008
	nm.modulate = Color(0.95, 0.85, 0.2)
	nm.outline_size = 10
	nm.shaded = false
	nm.double_sided = false
	nm.rotation.y = PI
	nm.position = Vector3(x0 + 10.0, H - 0.8, z0 - 0.25)
	add_child(nm)
	# ---- quadra de basquete (lado leste), cercada
	var qx0 := x1 + 2.0
	var qx1 := cx + h - 1.0
	var qz0 := cz - h + 1.5
	var qz1 := cz + h - 1.5
	var qcx := (qx0 + qx1) * 0.5
	_box(Vector3(qx1 - qx0, 0.05, qz1 - qz0), Vector3(qcx, 0.23, (qz0 + qz1) * 0.5), M.plain(Color(0.75, 0.38, 0.18), 0.8), false)
	_box(Vector3(qx1 - qx0 - 4.0, 0.06, qz1 - qz0 - 6.0), Vector3(qcx, 0.24, (qz0 + qz1) * 0.5), M.plain(Color(0.2, 0.35, 0.6), 0.8), false)
	_box(Vector3(qx1 - qx0 - 4.0, 0.07, 0.12), Vector3(qcx, 0.25, (qz0 + qz1) * 0.5), M.plain(Color(1, 1, 1), 0.8), false)
	_box(Vector3(4.9, 0.07, 5.8), Vector3(qcx, 0.255, qz1 - 3.0 - 2.9), M.plain(Color(0.6, 0.15, 0.1), 0.8), false)
	_box(Vector3(3.6, 0.075, 0.1), Vector3(qcx, 0.26, qz1 - 3.0 - 5.8), M.plain(Color(1, 1, 1), 0.8), false)
	# alambrado de ferro: postes, travessas e tela em losango (textura com furos, alpha scissor)
	_court_fence(qx0, qx1, qz0, qz1, qcx)
	# tabela no fundo (norte): poste, tabela, aro (colisão de verdade para a bola bater)
	var board_z := qz1 - 1.2
	var hoop := Vector3(qcx, 3.05, board_z - 0.4)
	_box(Vector3(0.2, 3.9, 0.2), Vector3(qcx, 2.15, qz1 - 0.3), M.plain(Color(0.3, 0.3, 0.32), 0.4, 0.7), true)
	_box(Vector3(0.12, 0.12, 0.9), Vector3(qcx, 3.9, (qz1 - 0.3 + board_z) * 0.5), M.plain(Color(0.3, 0.3, 0.32), 0.4, 0.7), false)
	var hb := StaticBody3D.new()
	add_child(hb)
	var bcs := CollisionShape3D.new()
	var bbx := BoxShape3D.new()
	bbx.size = Vector3(1.8, 1.05, 0.06)
	bcs.shape = bbx
	bcs.position = Vector3(qcx, 3.45, board_z)
	hb.add_child(bcs)
	var bmi := MeshInstance3D.new()
	var bbm := BoxMesh.new()
	bbm.size = bbx.size
	bmi.mesh = bbm
	bmi.position = bcs.position
	bmi.material_override = M.plain(Color(0.97, 0.97, 0.97), 0.3)
	hb.add_child(bmi)
	var sq := MeshInstance3D.new()
	var sqm := BoxMesh.new()
	sqm.size = Vector3(0.6, 0.45, 0.02)
	sq.mesh = sqm
	sq.position = Vector3(qcx, 3.3, board_z - 0.04)
	sq.material_override = M.plain(Color(0.85, 0.1, 0.05), 0.5)
	hb.add_child(sq)
	var tor := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.215
	tm.outer_radius = 0.24
	tm.rings = 16
	tm.ring_segments = 6
	tor.mesh = tm
	tor.position = hoop
	tor.material_override = M.plain(Color(0.95, 0.35, 0.05), 0.4, 0.5)
	hb.add_child(tor)
	for k in 10:
		var a := TAU * k / 10.0
		var rc := CollisionShape3D.new()
		var rs := SphereShape3D.new()
		rs.radius = 0.02
		rc.shape = rs
		rc.position = hoop + Vector3(cos(a) * 0.228, 0, sin(a) * 0.228)
		hb.add_child(rc)
	var net := MeshInstance3D.new()
	var nc := CylinderMesh.new()
	nc.top_radius = 0.22
	nc.bottom_radius = 0.14
	nc.height = 0.4
	nc.radial_segments = 10
	nc.rings = 1
	net.mesh = nc
	net.position = hoop - Vector3(0, 0.22, 0)
	var nmt := M.plain(Color(1, 1, 1), 0.8)
	nmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	nmt.albedo_color = Color(1, 1, 1, 0.45)
	nmt.cull_mode = BaseMaterial3D.CULL_DISABLED
	net.material_override = nmt
	hb.add_child(net)
	var ql := Label3D.new()
	ql.text = "QUADRA · ARREMESSO $10"
	ql.font_size = 60
	ql.pixel_size = 0.008
	ql.modulate = Color(1, 0.75, 0.2)
	ql.outline_size = 8
	ql.shaded = false
	ql.double_sided = false
	ql.rotation.y = PI
	ql.position = Vector3(qcx, 3.6, qz0 - 0.15)
	add_child(ql)
	sports = {"stations": stations, "hoop": hoop, "spot": Vector3(qcx, 0.3, hoop.z - 4.6), "court": Rect2(qx0, qz0, qx1 - qx0, qz1 - qz0),
		"gym": Rect2(x0, z0, x1 - x0, z1 - z0), "gym_door": Vector3(x0 + 10.0, 0.3, z0 - 1.5), "desk": Vector3(x0 + 3.0, 0.3, z0 + 4.2), "court_door": Vector3(qcx, 0.3, qz0 - 1.5)}

static var _chain_mat: StandardMaterial3D
static func chain_mat() -> StandardMaterial3D:
	if _chain_mat != null:
		return _chain_mat
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in 32:
		# arame em losango: duas diagonais de 2 px
		for w in 2:
			img.set_pixel((i + w) % 32, i, Color(0.55, 0.57, 0.6, 1))
			img.set_pixel((31 - i + w) % 32, i, Color(0.55, 0.57, 0.6, 1))
	var tex := ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.metallic = 0.6
	m.roughness = 0.5
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(1.4, 1.4, 1.4)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	_chain_mat = m
	return m

func _court_fence(x0: float, x1: float, z0: float, z1: float, door_x: float) -> void:
	var fh := 3.4
	var pole := M.plain(Color(0.35, 0.37, 0.4), 0.4, 0.8)
	var sides := [[Vector3(x0, 0, z0), Vector3(x1, 0, z0), true], [Vector3(x0, 0, z1), Vector3(x1, 0, z1), false],
		[Vector3(x0, 0, z0), Vector3(x0, 0, z1), false], [Vector3(x1, 0, z0), Vector3(x1, 0, z1), false]]
	for sd in sides:
		var a: Vector3 = sd[0]
		var b: Vector3 = sd[1]
		var L: float = a.distance_to(b)
		var dir: Vector3 = (b - a) / L
		var n: int = int(ceil(L / 3.0))
		for k in n + 1:
			var p: Vector3 = a + dir * minf(k * 3.0, L)
			_box(Vector3(0.09, fh, 0.09), p + Vector3(0, fh * 0.5 + 0.2, 0), pole, false)
		for yy in [0.3, fh + 0.15]:
			_box(Vector3(absf(b.x - a.x) + 0.06, 0.06, absf(b.z - a.z) + 0.06), (a + b) * 0.5 + Vector3(0, yy, 0), pole, false)
		# tela: trechos (com portão de 2,4 m no meio da frente)
		var gaps: Array = [[0.0, L]]
		if sd[2]:
			var gc: float = door_x - a.x
			gaps = [[0.0, gc - 1.2], [gc + 1.2, L]]
		for gp in gaps:
			var l2: float = gp[1] - gp[0]
			if l2 < 0.1:
				continue
			var c: Vector3 = a + dir * (gp[0] + l2 * 0.5) + Vector3(0, fh * 0.5 + 0.2, 0)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(l2 if absf(dir.x) > 0.5 else 0.02, fh, l2 if absf(dir.z) > 0.5 else 0.02)
			mi.mesh = bm
			mi.material_override = chain_mat()
			mi.position = c
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3(bm.size.x + 0.04, fh, bm.size.z + 0.04)
			cs.shape = bx
			cs.position = c
			body.add_child(cs)

## TREM elevado em ANEL sobre as ruas (x = ±160 e z = ±160, cantos arredondados): via a 14 m com
## pilares no canteiro central (longe dos cruzamentos), 4 estações (Sul, Leste, Norte, Oeste) com
## plataforma do lado de fora e torre de elevador na calçada.
## `rail` = {path: [Vector3], cum: [float], len, y, stations: [{s, name, ground, plat, board}]}
var rail := {}
const RAIL_R := 160.0
const RAIL_Y := 14.0
const RAIL_CR := 18.0         # raio das curvas dos cantos
func _rail_path() -> Array:
	var r := RAIL_R
	var c := RAIL_CR
	var pts: Array = []
	# sentido horário visto de cima (+x leste, +z norte): sul (z=−r) indo para leste…
	var corners := [[Vector2(r - c, -r + c), -PI * 0.5], [Vector2(r - c, r - c), 0.0], [Vector2(-r + c, r - c), PI * 0.5], [Vector2(-r + c, -r + c), PI]]
	for k in 4:
		var cc: Vector2 = corners[k][0]
		var a0: float = corners[k][1]
		for j in 7:
			var a := a0 + PI * 0.5 * float(j) / 6.0
			pts.append(Vector3(cc.x + cos(a) * c, 0, cc.y + sin(a) * c))
	# retas em trechos de ~16 m (a mureta se abre só no trecho da estação)
	var out: Array = []
	for i in pts.size():
		var a2: Vector3 = pts[i]
		var b2: Vector3 = pts[(i + 1) % pts.size()]
		out.append(a2)
		var L := a2.distance_to(b2)
		if L > 20.0:
			var nseg := int(ceil(L / 16.0))
			for k2 in range(1, nseg):
				out.append(a2.lerp(b2, float(k2) / nseg))
	return out

func _rail() -> void:
	var conc := M.concrete(Color(0.62, 0.62, 0.6))
	var steel := M.plain(Color(0.45, 0.45, 0.48), 0.3, 0.9)
	var pts := _rail_path()
	var n := pts.size()
	var cum: Array = [0.0]
	for i in n:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % n]
		var L: float = a.distance_to(b)
		var mid := (a + b) * 0.5
		var yaw := atan2(b.x - a.x, b.z - a.z)
		var bs := Basis(Vector3.UP, yaw)
		_boxr(Vector3(5.0, 0.8, L + 0.4), Transform3D(bs, mid + Vector3(0, RAIL_Y - 0.4, 0)), conc, true)
		for sx in [-1.0, 1.0]:
			# na estação a mureta do lado da plataforma (de fora do anel) fica aberta
			var off: Vector3 = bs * Vector3(sx * 2.38, 0, 0)
			var at_station := false
			for sm in [Vector3(0, 0, -RAIL_R), Vector3(RAIL_R, 0, 0), Vector3(0, 0, RAIL_R), Vector3(-RAIL_R, 0, 0)]:
				if mid.distance_to(sm) < 17.0 and off.dot(sm) > 0.0:
					at_station = true
			if at_station:
				continue
			_boxr(Vector3(0.25, 0.9, L + 0.4), Transform3D(bs, mid + off + Vector3(0, RAIL_Y + 0.45, 0)), conc, true)
			_boxr(Vector3(0.12, 0.12, L + 0.2), Transform3D(bs, mid + bs * Vector3(sx * 0.72, 0, 0) + Vector3(0, RAIL_Y + 0.06, 0)), steel, false)
		if i < n - 1:
			cum.append(cum[-1] + L)
		else:
			cum.append(cum[-1] + L)
	var total: float = cum[n]
	# pilares no meio da rua, longe dos cruzamentos (ruas que cruzam a cada 64 m: ±32, ±96, ±160…)
	var s := 8.0
	while s < total:
		var p := _rail_at(pts, cum, s)
		var along: float = p.z if absf(absf(p.x) - RAIL_R) < 0.5 else p.x
		var near_x := false
		for gx in [-224.0, -160.0, -96.0, -32.0, 32.0, 96.0, 160.0, 224.0]:
			if absf(along - gx) < 11.0:
				near_x = true
		var on_line: bool = absf(absf(p.x) - RAIL_R) < 0.5 or absf(absf(p.z) - RAIL_R) < 0.5
		if on_line and not near_x and absf(p.x - EXP_X) > 9.0:
			_box(Vector3(1.4, RAIL_Y - 0.8, 1.4), Vector3(p.x, (RAIL_Y - 0.8) * 0.5, p.z), conc, true)
			pillars.append(Vector2(p.x, p.z))
		s += 16.0
	# estações no meio de cada lado (plataforma e elevador do lado de fora do anel)
	var stations: Array = []
	var names := ["Sul", "Leste", "Norte", "Oeste"]
	var mids := [Vector3(0, 0, -RAIL_R), Vector3(RAIL_R, 0, 0), Vector3(0, 0, RAIL_R), Vector3(-RAIL_R, 0, 0)]
	for k in 4:
		var m: Vector3 = mids[k]
		var outn: Vector3 = m.normalized()
		var along_dir := Vector3(-outn.z, 0, outn.x)
		var bs2 := Basis(Vector3.UP, atan2(along_dir.x, along_dir.z))
		var pc: Vector3 = m + outn * 4.3
		_boxr(Vector3(3.6, 0.5, 34.0), Transform3D(bs2, pc + Vector3(0, RAIL_Y - 0.25, 0)), M.concrete(Color(0.78, 0.78, 0.76)), true)
		_boxr(Vector3(0.25, 0.06, 34.0), Transform3D(bs2, pc - outn * 1.65 + Vector3(0, RAIL_Y + 0.03, 0)), M.plain(Color(0.95, 0.8, 0.1), 0.6), false)
		# guarda-corpo de fora da plataforma, com vão na escada (along −17..−15.7) e no elevador (13,25..14,75)
		for seg in [[-15.7, 13.25], [14.75, 17.0]]:
			var sl: float = seg[1] - seg[0]
			_boxr(Vector3(0.12, 1.1, sl), Transform3D(bs2, pc + outn * 1.75 + along_dir * ((seg[0] + seg[1]) * 0.5) + Vector3(0, RAIL_Y + 0.55, 0)), M.plain(Color(0.3, 0.3, 0.32), 0.4, 0.7), true)
		_boxr(Vector3(4.2, 0.2, 34.0), Transform3D(bs2, pc + Vector3(0, RAIL_Y + 3.25, 0)), M.plain(Color(0.2, 0.45, 0.7), 0.5), false)
		for j in 4:
			_boxr(Vector3(0.2, 3.2, 0.2), Transform3D(bs2, pc + outn * 1.4 + along_dir * (-15.0 + j * 10.0) + Vector3(0, RAIL_Y + 1.6, 0)), M.plain(Color(0.35, 0.35, 0.38), 0.4, 0.7), false)
		for j in 3:
			_boxr(Vector3(0.45, 0.45, 1.6), Transform3D(bs2, pc + outn * 1.1 + along_dir * (-8.0 + j * 8.0) + Vector3(0, RAIL_Y + 0.25, 0)), M.wood(), false)
		# poço do elevador na calçada (vazado: a cabine sobe e desce de verdade, places.gd) e
		# torre de escada do outro lado da plataforma
		var tw: Vector3 = m + outn * 9.0 + along_dir * 14.0
		_elevator_shaft(Transform3D(bs2, tw), RAIL_Y)
		_boxr(Vector3(1.4, 0.4, 1.6), Transform3D(bs2, tw - outn * 2.2 + Vector3(0, RAIL_Y - 0.2, 0)), M.concrete(Color(0.78, 0.78, 0.76)), true)
		var ts: Vector3 = m + outn * 9.0 - along_dir * 14.0
		_stair_tower(Transform3D(bs2, ts), RAIL_Y)
		_boxr(Vector3(1.4, 0.4, 1.3), Transform3D(bs2, ts - outn * 2.25 - along_dir * 2.35 + Vector3(0, RAIL_Y - 0.2, 0)), M.concrete(Color(0.78, 0.78, 0.76)), true)
		var lb := Label3D.new()
		lb.text = "ESTAÇÃO " + names[k].to_upper()
		lb.font_size = 64
		lb.pixel_size = 0.009
		lb.modulate = Color(0.3, 0.75, 1.0)
		lb.outline_size = 10
		lb.shaded = false
		lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		lb.position = tw + along_dir * 1.7 + Vector3(0, 3.4, 0)
		add_child(lb)
		var s_at := _rail_s_of(pts, cum, m)
		stations.append({"s": s_at, "name": names[k], "ground": tw + along_dir * 2.4 + Vector3(0, 0.3, 0), "plat": tw - outn * 2.3 + Vector3(0, RAIL_Y + 0.3, 0),
			"board": m + outn * 3.4 + Vector3(0, RAIL_Y + 0.3, 0), "out": outn, "elev": Transform3D(bs2, tw), "stairs": ts - along_dir * 3.6 + outn * 0.75 + Vector3(0, 0.3, 0)})
	rail = {"path": pts, "cum": cum, "len": total, "y": RAIL_Y, "stations": stations}

## poço do elevador (3×3 m, local: x = para fora do anel, z = ao longo): porta embaixo na face +z,
## porta em cima (altura y) na face −x (lado da plataforma). A cabine e as portas são de places.gd.
func _elevator_shaft(base: Transform3D, y: float) -> void:
	var H := y + 3.2
	var wm := M.plain(Color(0.55, 0.58, 0.62), 0.4, 0.4)
	var gl := M.plain(Color(0.3, 0.45, 0.55), 0.2, 0.6)
	_lb(base, Vector3(0.15, H, 3.15), Vector3(1.5, H * 0.5, 0), wm)                    # fora
	_lb(base, Vector3(3.15, H, 0.15), Vector3(0, H * 0.5, -1.5), wm)                   # −z
	# +z: porta de baixo (x −0,75..0,75, até 2,4 m)
	_lb(base, Vector3(0.75, H, 0.15), Vector3(-1.125, H * 0.5, 1.5), wm)
	_lb(base, Vector3(0.75, H, 0.15), Vector3(1.125, H * 0.5, 1.5), wm)
	_lb(base, Vector3(1.5, H - 2.4, 0.15), Vector3(0, 2.4 + (H - 2.4) * 0.5, 1.5), wm)
	# −x: porta de cima (z −0,75..0,75, de y a y+2,4)
	_lb(base, Vector3(0.15, H, 0.75), Vector3(-1.5, H * 0.5, -1.125), wm)
	_lb(base, Vector3(0.15, H, 0.75), Vector3(-1.5, H * 0.5, 1.125), wm)
	_lb(base, Vector3(0.15, y, 1.5), Vector3(-1.5, y * 0.5, 0), wm)
	_lb(base, Vector3(0.15, H - y - 2.4, 1.5), Vector3(-1.5, y + 2.4 + (H - y - 2.4) * 0.5, 0), wm)
	_lb(base, Vector3(3.2, 0.25, 3.2), Vector3(0, H, 0), wm)
	# moldura colorida das portas e placa "ELEVADOR"
	_lb(base, Vector3(1.8, 0.2, 0.05), Vector3(0, 2.5, 1.6), gl, false)
	_lb(base, Vector3(0.05, 0.2, 1.8), Vector3(-1.6, y + 2.5, 0), gl, false)

## torre de escada em U (3,3 × 6,3 m; local: x = para fora do anel, z = ao longo): 8 lances de y/8,
## patamares nas pontas, parede no meio, rampa invisível de colisão em cada lance. Entrada embaixo
## pela face −z (lado de fora), saída em cima pela face −x (patamar da ponta −z, lado da plataforma).
func _stair_tower(base: Transform3D, y: float) -> void:
	var H := y + 3.2
	var nf := 8
	var h := y / nf
	var run := 3.4
	var ns := 10
	var wm := M.concrete(Color(0.7, 0.7, 0.68))
	var stepm := M.concrete(Color(0.6, 0.6, 0.6))
	var nose := M.plain(Color(0.85, 0.75, 0.2), 0.6)
	for k in nf:
		var lane: float = 0.75 if k % 2 == 0 else -0.75
		var dirz: float = 1.0 if k % 2 == 0 else -1.0
		var y0 := k * h
		for j in ns:
			var zz: float = dirz * (-run * 0.5 + (j + 0.5) * run / ns)
			var top: float = y0 + (j + 1) * h / ns
			_lb(base, Vector3(1.38, h / ns + 0.03, run / ns + 0.02), Vector3(lane, top - h / ns * 0.5, zz), stepm, false)
			_lb(base, Vector3(1.38, 0.02, 0.04), Vector3(lane, top + 0.005, zz + dirz * run / ns * 0.46), nose, false)
		var ang := atan2(h, run)
		var ln := sqrt(h * h + run * run)
		_col_box(Vector3(1.38, 0.1, ln), base * Transform3D(Basis(Vector3.RIGHT, -ang * dirz), Vector3(lane, y0 + h * 0.5 - 0.03, 0)))
		# patamar na ponta de chegada (largura toda)
		_lb(base, Vector3(3.0, 0.16, 1.3), Vector3(0, y0 + h - 0.08, dirz * (run * 0.5 + 0.65)), wm)
		# embaixo do lance: laje inclinada visível (sem vão vazado)
		_boxr(Vector3(1.38, 0.08, ln), base * Transform3D(Basis(Vector3.RIGHT, -ang * dirz), Vector3(lane, y0 + h * 0.5 - 0.12, 0)), wm, false)
	_lb(base, Vector3(0.1, H, run), Vector3(0, H * 0.5, 0), wm)                        # parede do meio
	_lb(base, Vector3(0.15, H, 6.3), Vector3(1.575, H * 0.5, 0), wm)                   # fora (+x)
	_lb(base, Vector3(3.3, H, 0.15), Vector3(0, H * 0.5, 3.075), wm)                   # +z
	# −z: entrada embaixo no lado +x (x 0..1,5, até 2,4 m)
	_lb(base, Vector3(1.5, H, 0.15), Vector3(-0.825, H * 0.5, -3.075), wm)
	_lb(base, Vector3(1.65, H - 2.4, 0.15), Vector3(0.825, 2.4 + (H - 2.4) * 0.5, -3.075), wm)
	# −x: saída em cima no patamar da ponta −z (z −3..−1,7, de y a y+2,4)
	_lb(base, Vector3(0.15, H, 4.7), Vector3(-1.575, H * 0.5, 0.8), wm)
	_lb(base, Vector3(0.15, y, 1.6), Vector3(-1.575, y * 0.5, -2.35), wm)
	_lb(base, Vector3(0.15, H - y - 2.4, 1.6), Vector3(-1.575, y + 2.4 + (H - y - 2.4) * 0.5, -2.35), wm)
	_lb(base, Vector3(3.3, 0.25, 6.4), Vector3(0, H, 0), wm)
	# luzes no teto de cada patamar (emissivo, sem luz real)
	for k in nf:
		_lb(base, Vector3(0.6, 0.04, 0.3), Vector3(0, (k + 1) * h + 2.6, (1.0 if k % 2 == 0 else -1.0) * 2.4), M.emissive(Color(1, 0.97, 0.9), 1.5), false)
	var lb := Label3D.new()
	lb.text = "ESCADA"
	lb.font_size = 48
	lb.pixel_size = 0.008
	lb.modulate = Color(0.95, 0.85, 0.3)
	lb.outline_size = 8
	lb.shaded = false
	add_child(lb)
	lb.global_transform = base * Transform3D(Basis(Vector3.UP, PI), Vector3(0.75, 2.85, -3.2))

## ponto do anel a uma distância s do início
static func _rail_at(pts: Array, cum: Array, s: float) -> Vector3:
	var n := pts.size()
	var total: float = cum[n]
	s = fposmod(s, total)
	var i: int = clampi(cum.bsearch(s) - 1, 0, n - 1)      # busca binária (antes laço linear)
	var a: Vector3 = pts[i]
	var b: Vector3 = pts[(i + 1) % n]
	var t: float = (s - cum[i]) / maxf(0.001, cum[i + 1] - cum[i])
	return a.lerp(b, t)

static func _rail_s_of(pts: Array, cum: Array, p: Vector3) -> float:
	var best := 0.0
	var bd := 1e9
	var n := pts.size()
	for i in n:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % n]
		var q := Geometry3D.get_closest_point_to_segment(p, a, b)
		var d := q.distance_to(p)
		if d < bd:
			bd = d
			best = cum[i] + a.distance_to(q)
	return best

const STORE_BLOCKS := {Vector2i(4, 4): "guns", Vector2i(2, 2): "cars", Vector2i(3, 4): "clothes", Vector2i(1, 3): "food", Vector2i(3, 2): "shop24", Vector2i(5, 4): "tuning", Vector2i(5, 2): "shop24b"}
const STORE_NAMES := {"guns": "AMMU★NATION", "cars": "CONCESSIONÁRIA", "clothes": "ROUPAS", "food": "LANCHONETE", "shop24": "LOJA 24H", "shop24b": "LOJA 24H", "tuning": "OFICINA TUNING", "club": "BOATE NEON", "gas": "POSTO"}
const STORE_COLS := {"guns": Color(0.95, 0.15, 0.1), "cars": Color(0.2, 0.75, 1.0), "clothes": Color(0.95, 0.45, 0.85), "food": Color(1.0, 0.7, 0.15), "shop24": Color(0.3, 0.9, 0.4), "shop24b": Color(0.3, 0.9, 0.4), "tuning": Color(1.0, 0.55, 0.1), "club": Color(1.0, 0.25, 0.8), "gas": Color(0.95, 0.2, 0.15)}
const POLICE_BLOCK := Vector2i(4, 2)
const SAFE_BLOCK := Vector2i(2, 3)
const HOSPITAL_BLOCK := Vector2i(1, 4)     # hospital de 3 andares com heliponto
const GANG_BLOCK := Vector2i(5, 6)       # esconderijo da Gangue Rosa (o da Verde fica ao sul, x −90)
var _store_info := {}        # tipo -> {door, counter, clerk, center, x0, x1, z0, z1}
var station_cars: Array = []     # vagas da garagem da polícia [pos, yaw]
var station := {}
var pillars: Array = []          # Vector2 dos pilares no meio das ruas (trem elevado, via expressa): a IA desvia                # pontos da delegacia: cela, saída da garagem, heliponto, porta
var safehouse := {}              # casa segura: spawn, cama, porta

## loja de um andar: paredes, vitrine de vidro na frente (sul) e um interior de verdade visto de fora
func _store(r: Rect2, type: String) -> void:
	var x0 := r.position.x + 0.6
	var x1 := r.end.x - 0.6
	var z0 := r.position.y + 0.6        # frente (rua)
	var z1 := r.end.y - 0.6
	var H := 5.2
	var cx := (x0 + x1) * 0.5
	var w := x1 - x0
	var d := z1 - z0
	var wall_c: Color = {"guns": Color(0.3, 0.28, 0.26), "clothes": Color(0.9, 0.87, 0.85), "cars": Color(0.88, 0.9, 0.93), "food": Color(0.95, 0.82, 0.55), "shop24": Color(0.9, 0.93, 0.9), "shop24b": Color(0.9, 0.93, 0.9), "tuning": Color(0.35, 0.36, 0.4)}[type]
	var wall := M.plain(wall_c, 0.8)
	var ext := M.facade(4)
	# casca externa
	_box(Vector3(w, H, 0.3), Vector3(cx, H * 0.5 + 0.15, z1), ext)
	_box(Vector3(0.3, H, d), Vector3(x0, H * 0.5 + 0.15, (z0 + z1) * 0.5), ext)
	_box(Vector3(0.3, H, d), Vector3(x1, H * 0.5 + 0.15, (z0 + z1) * 0.5), ext)
	_box(Vector3(w + 0.6, 0.5, d + 0.6), Vector3(cx, H + 0.4, (z0 + z1) * 0.5), M.concrete(Color(0.4, 0.4, 0.42)))
	_box(Vector3(w + 1.2, 0.9, 0.4), Vector3(cx, H + 0.6, z0 - 0.1), M.plain(Color(0.08, 0.08, 0.09), 0.5))
	# paredes de dentro (cor da loja), piso e teto com luzes
	_box(Vector3(w - 0.4, H - 0.2, 0.05), Vector3(cx, H * 0.5 + 0.15, z1 - 0.18), wall, false)
	_box(Vector3(0.05, H - 0.2, d), Vector3(x0 + 0.18, H * 0.5 + 0.15, (z0 + z1) * 0.5), wall, false)
	_box(Vector3(0.05, H - 0.2, d), Vector3(x1 - 0.18, H * 0.5 + 0.15, (z0 + z1) * 0.5), wall, false)
	_box(Vector3(w - 0.3, 0.06, d - 0.3), Vector3(cx, 0.2, (z0 + z1) * 0.5), M.plain(Color(0.82, 0.8, 0.76) if type != "cars" else Color(0.9, 0.9, 0.92), 0.25, 0.1), false)
	_box(Vector3(w - 0.3, 0.1, d - 0.3), Vector3(cx, H + 0.1, (z0 + z1) * 0.5), M.plain(Color(0.95, 0.95, 0.95), 0.9), false)
	for k in 3:
		_box(Vector3(2.4, 0.06, 0.5), Vector3(cx - 5.0 + k * 5.0, H + 0.03, (z0 + z1) * 0.5), M.emissive(Color(1, 0.97, 0.9), 2.5), false)
	# vitrine: pilares, vidro (com colisão) e porta
	for xx in [x0, cx - 1.4, cx + 1.4, x1]:
		_box(Vector3(0.3, H, 0.3), Vector3(xx, H * 0.5 + 0.15, z0), M.plain(Color(0.1, 0.1, 0.11), 0.4, 0.6))
	var glass := M.plain(Color(0.55, 0.7, 0.78), 0.05, 0.3)
	var g2: StandardMaterial3D = glass.duplicate()
	g2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g2.albedo_color = Color(0.55, 0.72, 0.82, 0.22)
	if type != "tuning":
		_box(Vector3(cx - 1.4 - x0, H - 0.6, 0.06), Vector3((x0 + cx - 1.4) * 0.5, H * 0.5 - 0.1, z0), g2)
		_box(Vector3(x1 - cx - 1.4, H - 0.6, 0.06), Vector3((x1 + cx + 1.4) * 0.5, H * 0.5 - 0.1, z0), g2)
		# porta aberta (vão de 2,8 m): dá para entrar andando, sem tela de carregamento
		_box(Vector3(2.8, H - 3.2, 0.3), Vector3(cx, 3.2 + (H - 3.2) * 0.5, z0), M.plain(Color(0.1, 0.1, 0.11), 0.4, 0.6))
	else:
		_box(Vector3(w, 0.8, 0.3), Vector3(cx, H - 0.25, z0), M.plain(Color(0.1, 0.1, 0.11), 0.4, 0.6))
	var nm := Label3D.new()
	nm.text = STORE_NAMES.get(type, "")
	nm.font_size = 96
	nm.pixel_size = 0.0075
	nm.modulate = STORE_COLS.get(type, Color.WHITE).lightened(0.3)
	nm.outline_size = 10
	nm.shaded = false
	nm.rotation.y = PI
	nm.position = Vector3(cx, H + 0.6, z0 - 0.35)
	add_child(nm)
	var cnt := Vector3(cx, 0.3, z1 - 2.2)
	var clerk := Vector3(cx, 0.3, z1 - 1.2)
	match type:
		"clothes":
			_box(Vector3(3.0, 1.05, 0.8), Vector3(cx + 5.0, 0.65, z1 - 2.2), M.wood(), true)
			cnt = Vector3(cx + 5.0, 0.3, z1 - 2.2)
			clerk = Vector3(cx + 5.0, 0.3, z1 - 1.2)
		"cars":
			_box(Vector3(3.0, 1.0, 1.0), Vector3(cx, 0.6, z1 - 2.0), M.plain(Color(0.2, 0.22, 0.25), 0.4, 0.4), true)
			cnt = Vector3(cx, 0.3, z1 - 2.0)
			clerk = Vector3(cx, 0.3, z1 - 1.0)
		"shop24", "shop24b":
			cnt = Vector3(x1 - 2.5, 0.3, z0 + 2.0)
			clerk = Vector3(x1 - 2.5, 0.3, z0 + 3.0)
		"tuning":
			cnt = Vector3(cx, 0.3, (z0 + z1) * 0.5)
			clerk = Vector3(x0 + 2.0, 0.3, z1 - 2.0)
	_store_info[type] = {"door": Vector3(cx, 0.3, z0 - 1.2), "counter": cnt, "clerk": clerk, "center": Vector3(cx, 0.3, (z0 + z1) * 0.5), "x0": x0, "x1": x1, "z0": z0, "z1": z1}
	# negócios que podem ser comprados (Lote 28): cofre no canto dos fundos
	if type in ["food", "shop24", "tuning"]:
		var sp := Vector3(x1 - 1.0, 0.2, z1 - 0.9)
		_box(Vector3(0.9, 1.1, 0.8), sp + Vector3(0, 0.55, 0), M.plain(Color(0.22, 0.24, 0.26), 0.35, 0.8), true)
		_box(Vector3(0.6, 0.6, 0.04), sp + Vector3(0, 0.6, -0.42), M.plain(Color(0.32, 0.34, 0.36), 0.3, 0.9), false)
		_box(Vector3(0.14, 0.14, 0.06), sp + Vector3(0.12, 0.62, -0.46), M.plain(Color(0.85, 0.75, 0.3), 0.3, 0.9), false)
		_store_info[type]["safe"] = sp + Vector3(0, 0.1, -1.1)
	# vitrine por dentro (o que se vê da rua)
	match type:
		"guns":
			for xx in [x0 + 0.5, x1 - 0.5]:
				for yy in [1.3, 2.2, 3.1]:
					_box(Vector3(0.35, 0.05, d - 2.0), Vector3(xx, yy, (z0 + z1) * 0.5), M.wood(), false)
					for zz in range(int(z0 + 2), int(z1 - 1), 2):
						_box(Vector3(0.1, 0.08, 0.9), Vector3(xx, yy + 0.1, zz), M.plain(Color(0.08, 0.08, 0.09), 0.4, 0.8), false)
			_box(Vector3(6.0, 1.05, 0.9), Vector3(cx, 0.65, z1 - 2.2), M.plain(Color(0.25, 0.18, 0.12), 0.5), true)
			_box(Vector3(6.0, 2.0, 0.08), Vector3(cx, 3.3, z1 - 0.25), M.plain(Color(0.6, 0.08, 0.05), 0.6), false)
		"clothes":
			for xx in [cx - 5.0, cx - 2.5, cx + 2.5, cx + 5.0]:
				_box(Vector3(0.05, 1.5, 0.05), Vector3(xx, 0.95, (z0 + z1) * 0.5), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.9), false)
				_box(Vector3(0.05, 0.05, 3.0), Vector3(xx, 1.7, (z0 + z1) * 0.5), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.9), false)
				for k in 6:
					_box(Vector3(0.55, 0.85, 0.08), Vector3(xx, 1.2, (z0 + z1) * 0.5 - 1.2 + k * 0.48), M.plain(Color.from_hsv(fmod(k * 0.17 + xx * 0.03 + 2.0, 1.0), 0.6, 0.8), 0.9), false)
			for xx in [x0 + 2.0, x1 - 2.0]:
				_box(Vector3(0.5, 1.75, 0.35), Vector3(xx, 1.05, z0 + 1.5), M.plain(Color(0.92, 0.85, 0.78), 0.6), false)   # manequins
				_box(Vector3(0.62, 0.7, 0.42), Vector3(xx, 1.5, z0 + 1.5), M.plain(Color(0.8, 0.2, 0.4), 0.8), false)
		"food":
			# lanchonete: balcão, chapa, mesas e banquetas
			_box(Vector3(w - 3.0, 1.05, 0.9), Vector3(cx, 0.65, z1 - 2.4), M.plain(Color(0.75, 0.15, 0.1), 0.5), true)
			_box(Vector3(4.0, 0.9, 0.7), Vector3(cx, 0.6, z1 - 0.9), M.plain(Color(0.6, 0.62, 0.64), 0.3, 0.8), false)
			_box(Vector3(w - 3.0, 0.9, 0.08), Vector3(cx, 4.0, z1 - 0.25), M.emissive(Color(1.0, 0.75, 0.2), 1.2), false)
			for k in 3:
				var tx := cx - 5.0 + k * 5.0
				_box(Vector3(1.4, 0.06, 1.4), Vector3(tx, 0.95, z0 + 3.0), M.plain(Color(0.9, 0.9, 0.88), 0.4), false)
				_box(Vector3(0.12, 0.8, 0.12), Vector3(tx, 0.55, z0 + 3.0), M.plain(Color(0.3, 0.3, 0.3), 0.4, 0.8), false)
		"shop24", "shop24b":
			# loja de conveniência: prateleiras, geladeiras iluminadas e caixa perto da porta
			for k in 3:
				_box(Vector3(0.6, 1.7, d - 5.0), Vector3(cx - 4.0 + k * 4.0, 1.0, (z0 + z1) * 0.5 + 1.0), M.plain(Color(0.85, 0.85, 0.82), 0.5), false)
				for yy in [0.6, 1.1, 1.6]:
					_box(Vector3(0.7, 0.25, d - 5.4), Vector3(cx - 4.0 + k * 4.0, yy + 0.15, (z0 + z1) * 0.5 + 1.0), M.plain(Color.from_hsv(fmod(k * 0.3 + yy, 1.0), 0.6, 0.85), 0.8), false)
			_box(Vector3(w - 1.0, 2.2, 0.6), Vector3(cx, 1.25, z1 - 0.6), M.emissive(Color(0.75, 0.9, 1.0), 0.8), false)
			_box(Vector3(2.4, 1.0, 0.8), Vector3(x1 - 2.5, 0.65, z0 + 2.0), M.plain(Color(0.2, 0.5, 0.25), 0.5), true)
		"tuning":
			# oficina: elevador, pneus, painel de ferramentas
			_box(Vector3(3.0, 0.2, 5.0), Vector3(cx, 0.3, (z0 + z1) * 0.5), M.plain(Color(0.85, 0.7, 0.1), 0.5, 0.4), false)
			for sx in [-1.6, 1.6]:
				_box(Vector3(0.3, 2.2, 0.3), Vector3(cx + sx, 1.2, (z0 + z1) * 0.5 + 2.6), M.plain(Color(0.85, 0.7, 0.1), 0.5, 0.4), false)
			for k in 4:
				_box(Vector3(0.7, 0.7, 0.3), Vector3(x0 + 1.0, 0.5 + k * 0.32, z1 - 2.0), M.plain(Color(0.06, 0.06, 0.06), 0.9), false)
			_box(Vector3(5.0, 2.0, 0.08), Vector3(cx, 2.6, z1 - 0.25), M.plain(Color(0.6, 0.12, 0.12), 0.6), false)
		"cars":
			_store_cars.append([Vector3(cx - 4.0, 0.25, (z0 + z1) * 0.5), 0.7, "sport", Color(0.85, 0.08, 0.05)])
			_store_cars.append([Vector3(cx + 4.0, 0.25, (z0 + z1) * 0.5), -0.7, "suv", Color(0.08, 0.2, 0.5)])
			_box(Vector3(w - 1.0, 0.05, d - 1.0), Vector3(cx, 0.24, (z0 + z1) * 0.5), M.plain(Color(0.95, 0.95, 0.97), 0.1, 0.1), false)
	# luz interna (só desta loja)
	var l := OmniLight3D.new()
	l.omni_range = 12.0
	l.light_energy = 1.6
	l.position = Vector3(cx, H - 0.6, (z0 + z1) * 0.5)
	l.add_to_group("lim_light")
	add_child(l)

var _store_cars: Array = []

func _park(cx: float, cz: float, inner: float) -> void:
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(inner, inner)
	g.mesh = pm
	g.position = Vector3(cx, 0.16, cz)
	g.material_override = M.grass()
	add_child(g)
	_box(Vector3(6, 0.6, 6), Vector3(cx, 0.45, cz), M.concrete(Color(0.7, 0.7, 0.68)))
	_box(Vector3(5, 0.2, 5), Vector3(cx, 0.8, cz), M.plain(Color(0.15, 0.3, 0.38), 0.05, 0.3), false)

## Lote 47: praça (sem sorteio da cidade): gramado, fonte, caminhos em cruz, bancos e canteiros
func _plaza(cx: float, cz: float, inner: float) -> void:
	_park(cx, cz, inner)
	var path := M.concrete(Color(0.72, 0.7, 0.66))
	_box(Vector3(inner, 0.04, 3.2), Vector3(cx, 0.19, cz), path, false)
	_box(Vector3(3.2, 0.04, inner), Vector3(cx, 0.19, cz), path, false)
	var wood := M.plain(Color(0.5, 0.33, 0.2), 0.8)
	var iron := M.plain(Color(0.15, 0.15, 0.16), 0.5, 0.6)
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		for k in [8.0, 15.0]:
			var side := Vector2(-d.y, d.x) * 2.6
			var bp := Vector3(cx + d.x * k + side.x, 0.18, cz + d.y * k + side.y)
			var along_x: bool = absf(d.x) > 0.5
			_box(Vector3(1.8 if along_x else 0.5, 0.08, 0.5 if along_x else 1.8), bp + Vector3(0, 0.45, 0), wood)
			_box(Vector3(0.08, 0.45, 0.08), bp + Vector3(0, 0.22, 0), iron, false)
			_plant(Vector3(cx + d.x * k - side.x * 1.4, 0.18, cz + d.y * k - side.y * 1.4))

var _trees: Array = []
var _lamps: Array = []
var props: Array = []        # postes e árvores quebráveis
var map_houses: Array = []   # plantas das casas fora da grade (minimapa/mapa)
var _fallen: Array = []
var pmm := {}                # pole, head, trunk, crown → {mesh, mat, cells: [MultiMeshInstance3D], map: [[célula, índice]]}
var _pgrid := {}

func _markings() -> void:
	# faixas tracejadas no centro de cada rua e faixas de pedestres nos cruzamentos
	var dash: Array = []
	var zebra: Array = []
	var ext := extent()
	for k in N + 1:
		var p := -ext + k * CELL - (0.0 if k < N + 1 else 0.0)
		var road := (k - N * 0.5) * CELL
		for s in range(int(-ext), int(ext), 6):
			var t := float(s) + 1.5
			var near_x := false
			for q in N + 1:
				if absf(t - ((q - N * 0.5) * CELL)) < ROADW * 0.6:
					near_x = true
			if near_x: continue
			dash.append(Transform3D(Basis(), Vector3(road, 0.012, t)))
			dash.append(Transform3D(Basis().rotated(Vector3.UP, PI * 0.5), Vector3(t, 0.012, road)))
		# rotas de carros (mão dupla, faixa a 2,6 m do centro)
		lanes.append([Vector3(road + 2.6, 0, -ext), Vector3(road + 2.6, 0, ext)])
		lanes.append([Vector3(road - 2.6, 0, ext), Vector3(road - 2.6, 0, -ext)])
		for q in N + 1:
			var cross := (q - N * 0.5) * CELL
			for side in [-1.0, 1.0]:
				# Lote 45: na borda da grade a faixa ficava fora da rua (em cima da grama)
				if absf(cross + side * (ROADW * 0.5 + 1.5)) > ext - ROADW * 0.5:
					continue
				for st in range(-5, 6):
					zebra.append(Transform3D(Basis(), Vector3(road + st * 1.2, 0.012, cross + side * (ROADW * 0.5 + 1.5))))
					zebra.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(cross + side * (ROADW * 0.5 + 1.5), 0.012, road + st * 1.2)))
	# faixas pintadas: plano de 2 triângulos (antes caixa de 12)
	_mm_cells(_mesh_plane(Vector2(0.15, 3.0)), M.plain(Color(0.85, 0.75, 0.2), 0.6), dash, false)
	_mm_cells(_mesh_plane(Vector2(0.6, 2.6)), M.plain(Color(0.86, 0.86, 0.84), 0.6), zebra, false)

func _props() -> void:
	var lamps: Array = []
	var heads: Array = []
	var trunks: Array = []
	var crowns: Array = []
	for i in N:
		for j in N:
			var cx := _center(i)
			var cz := _center(j)
			var r := BLOCK * 0.5 - 0.7
			for s in range(-2, 3):
				var o := s * (BLOCK / 5.0)
				var side_i := -1
				for p in [Vector3(cx + o, 0.15, cz - r), Vector3(cx + o, 0.15, cz + r), Vector3(cx - r, 0.15, cz + o), Vector3(cx + r, 0.15, cz + o)]:
					side_i += 1
					# nada na frente do portão do esconderijo das gangues
					var gate_blocked := false
					for gq in gang_hq.values():
						if Vector2(p.x - gq.gate_out.x, p.z - gq.gate_out.z).length() < 11.0:
							gate_blocked = true
					# nem na frente da porta das lojas (o poste tapava a entrada da oficina)
					for si in _store_info.values():
						if Vector2(p.x - si.door.x, p.z - si.door.z).length() < 9.0:
							gate_blocked = true
					if gate_blocked:
						continue
					# otimização: 1 poste por lado (no meio) e 1 árvore a cada 2 lados (antes 3 postes + 2 árvores)
					if s == 0:
						props.append({"type": "lamp", "pos": p, "idx": lamps.size(), "shape": _prop_shape(p, 0.15, 7.0), "alive": true})
						lamps.append(Transform3D(Basis(), p + Vector3(0, 3.5, 0)))
						heads.append(Transform3D(Basis(), p + Vector3(0, 7.0, 0)))
						_lamps.append(p)
					elif s == (1 if (i + j + side_i) % 2 == 0 else -1) and (side_i + i) % 2 == 0:
						trunks.append(Transform3D(Basis(), p + Vector3(0, 1.5, 0)))
						var sc := rng.randf_range(0.85, 1.25)
						crowns.append(Transform3D(Basis().scaled(Vector3(sc, sc * 0.9, sc)), p + Vector3(0, 4.2, 0)))
						_trees.append(p)
						props.append({"type": "tree", "pos": p, "idx": trunks.size() - 1, "shape": _prop_shape(p, 0.25, 3.0), "alive": true, "sc": sc})
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.11
	pole.height = 7.0
	pole.radial_segments = 8
	pole.rings = 1
	pmm["pole"] = _mm_cells(pole, M.plain(Color(0.18, 0.19, 0.2), 0.4, 0.8), lamps)
	lamp_mat = M.emissive(Color(1.0, 0.86, 0.62), 1.5).duplicate()
	pmm["head"] = _mm_cells(_mesh_box(Vector3(0.5, 0.18, 0.9)), lamp_mat, heads, false)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.14
	trunk.bottom_radius = 0.22
	trunk.height = 3.0
	trunk.radial_segments = 8
	trunk.rings = 1
	pmm["trunk"] = _mm_cells(trunk, M.bark(), trunks)
	var crown := SphereMesh.new()
	crown.radius = 2.2
	crown.height = 3.6
	crown.radial_segments = 8
	crown.rings = 5
	pmm["crown"] = _mm_cells(crown, M.leaves(), crowns)
	for i in props.size():
		var k := _pcell(props[i].pos)
		if not _pgrid.has(k):
			_pgrid[k] = []
		_pgrid[k].append(i)

func _mesh_plane(size: Vector2) -> PlaneMesh:
	var p := PlaneMesh.new()
	p.size = size
	p.center_offset = Vector3(0, 0.012, 0)
	return p

func _mesh_box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

func _prop_shape(p: Vector3, r: float, h: float) -> Node3D:
	# corpo estático próprio (mesma camada/máscara do corpo da cidade): derrubar = apagar só este corpo
	var sb := StaticBody3D.new()
	sb.collision_layer = body.collision_layer
	sb.collision_mask = body.collision_mask
	sb.position = p + Vector3(0, h * 0.5, 0)
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = r
	cy.height = h
	cs.shape = cy
	sb.add_child(cs)
	add_child(sb)
	return sb

func _pcell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / 10.0), floori(p.z / 10.0))

## postes e árvores perto de 'p' (índices em props)
func props_near(p: Vector3) -> Array:
	var c := _pcell(p)
	var out := []
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var k := c + Vector2i(dx, dz)
			if _pgrid.has(k):
				for i in _pgrid[k]:
					if props[i].alive:
						out.append(i)
	return out

## derruba um poste/árvore: some da MultiMesh e vira corpo rígido empurrado pela batida
func break_prop(i: int, vel: Vector3, hitter: PhysicsBody3D = null) -> void:
	var pr: Dictionary = props[i]
	if not pr.alive:
		return
	pr.alive = false
	# a colisão fica num corpo próprio do poste/árvore (ver _prop_shape): tirar uma forma do corpo gigante
	# da cidade (~5.500 formas) refazia a estrutura inteira = 70 ms no PC e quase 2 s numa perseguição
	if is_instance_valid(pr.shape):
		pr.shape.queue_free()
	if not pr.has("xf0"):
		var ka: String = "pole" if pr.type == "lamp" else "trunk"
		var kb: String = "head" if pr.type == "lamp" else "crown"
		pr.xf0 = [_pget(ka, pr.idx), _pget(kb, pr.idx)]
	var zero := Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), Vector3(0, -50, 0))
	var rb := RigidBody3D.new()
	rb.collision_layer = 4
	rb.collision_mask = 1
	var p: Vector3 = pr.pos
	if pr.type == "lamp":
		_pset("pole", pr.idx, zero)
		_pset("head", pr.idx, zero)
		_lamps.erase(p)
		rb.mass = 90.0
		_rb_part(rb, pmm.pole.mesh, pmm.pole.mat, Vector3(0, 3.5, 0), Basis())
		_rb_part(rb, pmm.head.mesh, pmm.head.mat, Vector3(0, 7.0, 0), Basis())
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(0.25, 7.0, 0.25)
		cs.shape = bx
		cs.position = Vector3(0, 3.5, 0)
		rb.add_child(cs)
	else:
		_pset("trunk", pr.idx, zero)
		_pset("crown", pr.idx, zero)
		_trees.erase(p)
		rb.mass = 350.0
		var sc: float = pr.sc
		_rb_part(rb, pmm.trunk.mesh, pmm.trunk.mat, Vector3(0, 1.5, 0), Basis())
		_rb_part(rb, pmm.crown.mesh, pmm.crown.mat, Vector3(0, 4.2, 0), Basis().scaled(Vector3(sc, sc * 0.9, sc)))
		var cs2 := CollisionShape3D.new()
		var bx2 := BoxShape3D.new()
		bx2.size = Vector3(0.45, 3.0, 0.45)
		cs2.shape = bx2
		cs2.position = Vector3(0, 1.5, 0)
		rb.add_child(cs2)
		var cs3 := CollisionShape3D.new()
		var sp := SphereShape3D.new()
		sp.radius = 1.6
		cs3.shape = sp
		cs3.position = Vector3(0, 4.2, 0)
		rb.add_child(cs3)
	rb.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	rb.center_of_mass = Vector3(0, 2.0, 0)
	get_parent().add_child(rb)
	rb.add_to_group("tmp")
	# no máximo 14 postes/árvores caídos com física ao mesmo tempo (o mais antigo some)
	_fallen.append(rb)
	while _fallen.size() > 14:
		var old = _fallen.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	rb.global_position = p + Vector3(0, 0.05, 0)
	# quebra como o semáforo: o poste/tronco parte na base e TOMBA para a frente do carro (antes levava
	# um impulso enorme e saía voando para longe/sumia). Não colide com carros (camada 0), só com o chão.
	rb.collision_layer = 0
	if hitter != null and is_instance_valid(hitter):
		rb.add_collision_exception_with(hitter)      # não cai em cima do capô e vai junto com o carro
	rb.angular_damp = 0.8
	rb.linear_damp = 0.3
	var hv := Vector3(vel.x, 0, vel.z).limit_length(14.0)
	rb.linear_velocity = hv * (0.4 if pr.type == "lamp" else 0.22) + Vector3(0, 0.6, 0)
	rb.angular_velocity = (Vector3(hv.z, 0, -hv.x).normalized() * randf_range(1.4, 2.6)) if hv.length() > 0.1 else Vector3(1.5, 0, 0)
	# toco que fica no chão (tronco lascado / base do poste)
	var stump := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.12 if pr.type == "lamp" else 0.2
	cy.bottom_radius = 0.14 if pr.type == "lamp" else 0.26
	cy.height = 0.45 if pr.type == "lamp" else 0.7
	cy.radial_segments = 6
	stump.mesh = cy
	stump.material_override = pmm.pole.mat if pr.type == "lamp" else pmm.trunk.mat
	get_parent().add_child(stump)
	stump.add_to_group("tmp")
	stump.global_position = p + Vector3(0, cy.height * 0.5, 0)
	stump.rotation = Vector3(randf_range(-0.15, 0.15), randf() * TAU, randf_range(-0.15, 0.15))
	pr.stump = stump
	# parado: congela (não fica rolando); some depois de 60 s
	get_tree().create_timer(8.0).timeout.connect(func():
		if is_instance_valid(rb) and rb.linear_velocity.length() < 0.6:
			rb.freeze = true)
	get_tree().create_timer(60.0).timeout.connect(func():
		if is_instance_valid(rb):
			rb.queue_free())
	rb.get_tree().create_timer(60.0).timeout.connect(rb.queue_free)

## reinício do mundo: postes e árvores derrubados voltam ao lugar
func restore_props() -> void:
	for pr in props:
		if pr.alive:
			continue
		pr.alive = true
		if pr.has("stump") and is_instance_valid(pr.stump):
			pr.stump.queue_free()
		var p: Vector3 = pr.pos
		if pr.type == "lamp":
			_pset("pole", pr.idx, pr.xf0[0])
			_pset("head", pr.idx, pr.xf0[1])
			_lamps.append(p)
			pr.shape = _prop_shape(p, 0.15, 7.0)
		else:
			_pset("trunk", pr.idx, pr.xf0[0])
			_pset("crown", pr.idx, pr.xf0[1])
			_trees.append(p)
			pr.shape = _prop_shape(p, 0.25, 3.0)

func _rb_part(rb: RigidBody3D, mesh: Mesh, mat: Material, pos: Vector3, b: Basis) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(b, pos)
	rb.add_child(mi)

## Lote 46 (otimização): postes, árvores e faixas pintadas em MultiMesh por pedaço do mapa
## (`BATCH_CELL`). Antes cada um era 1 MultiMesh cobrindo o mapa inteiro: a câmera e a sombra
## nunca descartavam nada. Mesmas instâncias, mesmas transformações: visual igual.
func _mm_cells(mesh: Mesh, mat: Material, xf: Array, shadow := true) -> Dictionary:
	var groups := {}
	var map: Array = []
	map.resize(xf.size())
	for k in xf.size():
		var o: Vector3 = xf[k].origin
		var key := Vector2i(floori(o.x / BATCH_CELL), floori(o.z / BATCH_CELL))
		if not groups.has(key):
			groups[key] = []
		map[k] = [key, groups[key].size()]
		groups[key].append(xf[k])
	var cells := {}
	var split := shadow and SH_SPLIT
	for key in groups:
		var mmi := _multimesh(mesh, mat, groups[key])
		if not shadow or split:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cells[key] = mmi
	# Lote 53: sombra em pedaços de SH_CELL m (mesmas instâncias, mesmo material; só a sombra)
	var smap: Array = []
	if split:
		var sg := {}
		smap.resize(xf.size())
		for k in xf.size():
			var o2: Vector3 = xf[k].origin
			var key2 := Vector2i(floori(o2.x / SH_CELL), floori(o2.z / SH_CELL))
			if not sg.has(key2):
				sg[key2] = []
			smap[k] = [key2, sg[key2].size()]
			sg[key2].append(xf[k])
		var scells := {}
		for key2 in sg:
			var smi := _multimesh(mesh, mat, sg[key2])
			smi.name = "shadow"
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			scells[key2] = smi
		for k in smap.size():
			smap[k] = [scells[smap[k][0]], smap[k][1]]
	for k in map.size():
		map[k] = [cells[map[k][0]], map[k][1]]
		if split:
			map[k].append_array(smap[k])
	return {"mesh": mesh, "mat": mat, "cells": cells.values(), "map": map}

func _pget(key: String, idx: int) -> Transform3D:
	var m: Array = pmm[key].map[idx]
	return (m[0] as MultiMeshInstance3D).multimesh.get_instance_transform(m[1])

func _pset(key: String, idx: int, xf: Transform3D) -> void:
	var m: Array = pmm[key].map[idx]
	(m[0] as MultiMeshInstance3D).multimesh.set_instance_transform(m[1], xf)
	if m.size() > 2:
		(m[2] as MultiMeshInstance3D).multimesh.set_instance_transform(m[3], xf)

func _multimesh(mesh: Mesh, mat: Material, xf: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for k in xf.size():
		mm.set_instance_transform(k, xf[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)
	return mmi

## hospital e delegacia: placas grandes na calçada e pontos de reaparecimento
func _landmarks() -> void:
	if hospital_pos == Vector3.ZERO:
		hospital_pos = Vector3(_center(1), 0.3, _center(4) - BLOCK * 0.5 + 1.6)
	police_pos = Vector3(_center(POLICE_BLOCK.x), 0.3, _center(POLICE_BLOCK.y) - BLOCK * 0.5 + 1.6)
	var white := M.emissive(Color(0.95, 0.95, 0.95), 0.6)
	var red := M.emissive(Color(0.9, 0.08, 0.08), 1.4)
	var blue := M.emissive(Color(0.12, 0.3, 0.9), 1.4)
	var pole := M.plain(Color(0.25, 0.25, 0.27), 0.4, 0.7)
	# lojas: a entrada é a própria loja (sem placa/fachada na calçada e sem tela de carregamento)
	shops = []
	for t in _store_info:
		var si: Dictionary = _store_info[t]
		shops.append({"type": t, "pos": si.door, "counter": si.counter, "clerk": si.clerk, "center": si.center, "name": STORE_NAMES[t], "col": STORE_COLS[t], "box": Rect2(si.x0, si.z0, si.x1 - si.x0, si.z1 - si.z0), "safe": si.get("safe", Vector3.INF)})
	for spec in [[police_pos, blue, "P"]]:
		var p: Vector3 = spec[0] + Vector3(2.5, 0, 0)
		_box(Vector3(0.15, 4.0, 0.15), p + Vector3(0, 2.0, 0), pole, true)
		_box(Vector3(2.2, 2.2, 0.2), p + Vector3(0, 5.0, 0), white, false)
		if spec[2] == "H":
			_box(Vector3(1.6, 0.45, 0.25), p + Vector3(0, 5.0, 0), red, false)
			_box(Vector3(0.45, 1.6, 0.25), p + Vector3(0, 5.0, 0), red, false)
		else:
			_box(Vector3(1.7, 1.7, 0.25), p + Vector3(0, 5.0, 0), blue, false)
			_box(Vector3(0.9, 0.9, 0.3), p + Vector3(0, 5.0, 0), white, false)

# ---------------------------------------------------------------- delegacia completa
## Quarteirão inteiro: prédio de 2 andares na frente (sul) com recepção, sala dos policiais, sala de
## armas, corredor, 3 celas com grades, sala de interrogatório e vestiário; heliponto no telhado;
## garagem da polícia atrás (norte, aberta para a rua) com as viaturas; pátio entre os dois.
func _police_station(cx: float, cz: float) -> void:
	var h := (BLOCK - SIDE * 2.0) * 0.5            # 21 m
	var wallm := M.concrete(Color(0.82, 0.83, 0.85))
	var inner_w := M.plain(Color(0.78, 0.8, 0.84), 0.8)
	var floor_m := M.plain(Color(0.55, 0.56, 0.6), 0.4, 0.1)
	var blue := M.plain(Color(0.1, 0.22, 0.55), 0.5)
	var dark := M.plain(Color(0.12, 0.12, 0.14), 0.4, 0.6)
	var bars := M.plain(Color(0.25, 0.26, 0.28), 0.3, 0.9)
	var glass := M.plain(Color(0.15, 0.22, 0.3), 0.05, 0.6)
	var wood := M.plain(Color(0.5, 0.36, 0.22), 0.6)
	var W := 30.0
	var x0 := cx - W * 0.5
	var x1 := cx + W * 0.5
	var bz := cz - 3.0          # fundo do prédio (o pátio e a garagem ficam atrás)
	var fz := bz - 18.0         # frente (rua sul)
	var H := 3.4
	var floors := 2
	var c0 := fz + 7.0          # parede entre a fileira da frente e o corredor
	var c1 := fz + 10.0         # parede entre o corredor e a fileira do fundo
	var sx := x1 - 5.3
	var hole := _stair_core(sx, c1, 0.2, floors, H, wallm, true, Rect2(x0, fz, W, bz - fz),
		[Vector3(cx, 0.3, fz - 3.0), Vector3(cx - 1.0, 0.3, fz + 1.5), Vector3(cx - 1.0, 0.3, c0 + 1.5), Vector3(sx + 2.5, 0.3, c0 + 1.5)])
	_box(Vector3(W, 0.06, bz - fz), Vector3(cx, 0.18, (fz + bz) * 0.5), floor_m, false)
	for f in range(1, floors + 1):
		_slab_hole(x0, x1, fz, bz, 0.2 + f * H, hole, floor_m if f < floors else M.concrete(Color(0.4, 0.41, 0.42)))
	for f in floors:
		var y0 := 0.2 + f * H
		_wall_x(x0, x1, fz, y0, H, [[cx, 3.0]] if f == 0 else [], wallm, 0.3)
		_wall_x(x0, x1, bz, y0, H, [[sx - 2.0, 1.8]] if f == 0 else [], wallm, 0.3)
		_wall_z(fz, bz, x0, y0, H, [], wallm, 0.3)
		_wall_z(fz, bz, x1, y0, H, [], wallm, 0.3)
		for k in 5:
			var wx := x0 + 3.0 + k * 6.0
			if f == 0 and absf(wx - cx) < 2.5:
				continue
			_box(Vector3(3.0, 1.3, 0.06), Vector3(wx, y0 + 1.8, fz - 0.18), glass, false)
		_box(Vector3(W + 0.3, 0.3, 0.32), Vector3(cx, y0 + H, fz - 0.05), blue, false)
		for xx in [x0 + 4.0, x0 + 11.0, x0 + 18.0, x0 + 24.0]:
			for zz in [fz + 3.5, fz + 8.5, fz + 14.0]:
				_box(Vector3(1.2, 0.04, 0.4), Vector3(xx, y0 + H - 0.04, zz), M.emissive(Color(1, 0.98, 0.92), 2.0), false)
	var roof_y := 0.2 + floors * H
	_wall_x(x0, x1, fz, roof_y, 0.9, [], wallm, 0.3)
	_wall_x(x0, x1, bz, roof_y, 0.9, [], wallm, 0.3)
	_wall_z(fz, bz, x0, roof_y, 0.9, [], wallm, 0.3)
	_wall_z(fz, bz, x1, roof_y, 0.9, [], wallm, 0.3)
	_box(Vector3(W + 0.4, 0.8, 0.3), Vector3(cx, roof_y + 0.5, fz - 0.25), blue, false)
	# heliponto no telhado
	var hp := Vector3(x0 + 9.0, roof_y + 0.03, (fz + bz) * 0.5)
	_box(Vector3(12.0, 0.06, 12.0), hp, M.concrete(Color(0.25, 0.26, 0.28)), false)
	_box(Vector3(1.0, 0.03, 6.0), hp + Vector3(-2.0, 0.04, 0), M.plain(Color(0.95, 0.85, 0.1), 0.6), false)
	_box(Vector3(1.0, 0.03, 6.0), hp + Vector3(2.0, 0.04, 0), M.plain(Color(0.95, 0.85, 0.1), 0.6), false)
	_box(Vector3(3.0, 0.03, 1.0), hp + Vector3(0, 0.04, 0), M.plain(Color(0.95, 0.85, 0.1), 0.6), false)
	# marquise, degraus, placa e giroflex
	_box(Vector3(10.0, 0.3, 2.8), Vector3(cx, H - 0.2, fz - 1.5), blue, false)
	_box(Vector3(5.0, 0.12, 1.6), Vector3(cx, 0.21, fz - 0.9), M.concrete(Color(0.85, 0.85, 0.86)), false)
	var lb := Label3D.new()
	lb.text = "DELEGACIA DE POLÍCIA"
	lb.font_size = 100
	lb.pixel_size = 0.01
	lb.modulate = Color(0.85, 0.92, 1.0)
	lb.outline_size = 12
	lb.shaded = false
	lb.rotation.y = PI
	lb.position = Vector3(cx, roof_y + 0.5, fz - 0.45)
	add_child(lb)
	for sgn in [-1.0, 1.0]:
		_box(Vector3(0.35, 0.35, 0.35), Vector3(cx + 4.5 * sgn, H + 0.15, fz - 2.7), M.emissive(Color(0.15, 0.35, 1.0), 3.0), false)
	var y := 0.2
	# ================= TÉRREO =================
	# parede frente/corredor: sala dos policiais (porta), saguão aberto, sala de armas (porta)
	_wall_x(x0, x1, c0, y, H, [[x0 + 5.5, 1.8], [cx, 4.0], [x1 - 4.0, 1.8]], inner_w)
	_wall_z(fz, c0, x0 + 11.0, y, H, [], inner_w)
	_wall_z(fz, c0, x1 - 8.0, y, H, [], inner_w)
	# recepção (saguão): balcão, computador, bancos de espera, bebedouro, quadro de procurados
	_box(Vector3(3.6, 1.1, 0.7), Vector3(cx + 2.6, y + 0.55, fz + 4.2), wood, true)
	_box(Vector3(3.8, 0.06, 0.9), Vector3(cx + 2.6, y + 1.13, fz + 4.2), M.plain(Color(0.2, 0.2, 0.22), 0.4), false)
	_box(Vector3(0.55, 0.38, 0.05), Vector3(cx + 2.6, y + 1.45, fz + 4.45), M.emissive(Color(0.45, 0.75, 1.0), 0.8), false)
	_chair(Vector3(cx + 2.6, y, fz + 5.2), PI, Color(0.1, 0.1, 0.12))
	_sign("RECEPÇÃO", Vector3(cx + 2.6, y + 2.5, fz + 4.2), PI, Color(0.75, 0.85, 1.0), 48)
	for k in 4:
		_chair(Vector3(x0 + 12.0 + k * 0.6, y, fz + 1.0), 0.0, Color(0.15, 0.25, 0.5))
	_cooler(Vector3(x1 - 8.6, y, fz + 0.6))
	_trash(Vector3(x0 + 11.6, y, fz + 6.4))
	_plant(Vector3(x1 - 8.6, y, fz + 6.3))
	_box(Vector3(2.0, 1.2, 0.04), Vector3(x0 + 14.0, y + 1.7, c0 - 0.14), M.plain(Color(0.85, 0.8, 0.65), 0.8), false)
	for k in 6:
		_box(Vector3(0.28, 0.36, 0.01), Vector3(x0 + 13.3 + (k % 3) * 0.7, y + 2.0 - float(k / 3) * 0.5, c0 - 0.16), M.plain(Color(0.95, 0.95, 0.92), 0.8), false)
	_sign("PROCURADOS", Vector3(x0 + 14.0, y + 2.45, c0 - 0.17), PI, Color(0.9, 0.15, 0.15), 30)
	# sala dos policiais (oeste): 4 mesas com computadores, cadeiras, arquivos, café
	_sign("INVESTIGAÇÃO", Vector3(x0 + 5.5, y + 2.55, c0 - 0.12), PI, Color(0.75, 0.85, 1.0), 34)
	for k in 4:
		var dx := x0 + 2.2 + (k % 2) * 5.0
		var dz := fz + 1.8 + float(k / 2) * 2.8
		_table(Vector3(dx, y, dz), Vector2(1.8, 0.9), Color(0.6, 0.48, 0.32))
		_box(Vector3(0.55, 0.38, 0.05), Vector3(dx, y + 1.0, dz + 0.25), M.emissive(Color(0.4, 0.7, 1.0), 0.8), false)
		_box(Vector3(0.3, 0.02, 0.22), Vector3(dx + 0.5, y + 0.8, dz - 0.1), M.plain(Color(0.95, 0.95, 0.92), 0.8), false)
		_chair(Vector3(dx, y, dz - 0.75), 0.0, Color(0.1, 0.1, 0.12))
	for k in 3:
		_box(Vector3(0.5, 1.3, 0.6), Vector3(x0 + 0.5, y + 0.65, fz + 1.0 + k * 0.65), M.plain(Color(0.5, 0.52, 0.55), 0.5, 0.5), true)
	_box(Vector3(0.6, 0.9, 0.5), Vector3(x0 + 10.4, y + 0.45, fz + 0.6), M.plain(Color(0.85, 0.85, 0.85), 0.5), true)
	_box(Vector3(0.25, 0.3, 0.2), Vector3(x0 + 10.4, y + 1.05, fz + 0.6), M.plain(Color(0.1, 0.1, 0.1), 0.4), false)   # cafeteira
	_trash(Vector3(x0 + 10.4, y, fz + 6.4))
	# sala de armas (leste): estantes com fuzis, coletes, bancada com munição
	_sign("SALA DE ARMAS", Vector3(x1 - 4.0, y + 2.55, c0 - 0.12), PI, Color(0.95, 0.85, 0.3), 34)
	for k in 3:
		var ax := x1 - 0.5
		_box(Vector3(0.5, 2.1, 1.6), Vector3(ax, y + 1.05, fz + 1.2 + k * 1.9), M.plain(Color(0.25, 0.27, 0.3), 0.4, 0.7), true)
		for g in 4:
			_box(Vector3(0.08, 0.95, 0.1), Vector3(ax - 0.3, y + 1.3, fz + 0.7 + k * 1.9 + g * 0.35), M.plain(Color(0.06, 0.06, 0.07), 0.4, 0.8), false)
	_box(Vector3(1.8, 0.9, 0.8), Vector3(x1 - 4.5, y + 0.45, fz + 2.5), M.plain(Color(0.2, 0.22, 0.18), 0.6), true)
	for k in 4:
		_box(Vector3(0.3, 0.2, 0.22), Vector3(x1 - 5.1 + k * 0.4, y + 1.0, fz + 2.5), M.plain(Color(0.35, 0.4, 0.2), 0.7), false)
	for k in 3:
		_box(Vector3(0.5, 0.65, 0.22), Vector3(x1 - 7.4, y + 1.6, fz + 1.5 + k * 0.7), M.plain(Color(0.1, 0.12, 0.15), 0.7), false)
	# corredor
	_cooler(Vector3(x0 + 0.6, y, c0 + 1.5))
	_trash(Vector3(x0 + 11.0, y, c0 + 0.4))
	_broom(Vector3(sx - 1.6, y, c0 + 0.4))
	_sign("ESCADA ▶", Vector3(sx - 0.3, y + 2.2, c1 - 0.12), PI, Color(0.95, 0.95, 0.95), 32)
	# carceragem: 3 celas de 4 m com grades e porta de grade aberta (1,4 m)
	var cw := 4.0
	for k in 3:
		var ex := x0 + k * cw
		if k > 0:
			_box(Vector3(0.2, H, bz - c1), Vector3(ex, y + H * 0.5, (c1 + bz) * 0.5), inner_w, true)
		var bx := ex + 0.2
		while bx < ex + cw - 0.1:
			if not (bx > ex + cw * 0.5 - 0.7 and bx < ex + cw * 0.5 + 0.7):
				_box(Vector3(0.05, H - 0.2, 0.05), Vector3(bx, y + (H - 0.2) * 0.5, c1), bars, true)
			bx += 0.22
		_box(Vector3(cw, 0.1, 0.1), Vector3(ex + cw * 0.5, y + H - 0.15, c1), bars, false)
		_box(Vector3(0.1, 2.2, 0.05), Vector3(ex + cw * 0.5 + 0.75, y + 1.15, c1 + 0.6), bars, false)      # porta de grade aberta
		_box(Vector3(cw - 1.2, 0.45, 0.8), Vector3(ex + cw * 0.5 - 0.3, y + 0.32, bz - 0.6), M.plain(Color(0.4, 0.42, 0.45), 0.6), true)
		_box(Vector3(cw - 1.2, 0.08, 0.7), Vector3(ex + cw * 0.5 - 0.3, y + 0.58, bz - 0.6), M.plain(Color(0.55, 0.5, 0.45), 0.9), false)
		_box(Vector3(0.5, 0.45, 0.55), Vector3(ex + cw - 0.45, y + 0.25, c1 + 1.2), M.plain(Color(0.92, 0.92, 0.94), 0.2), false)
	_sign("CARCERAGEM", Vector3(x0 + 6.0, y + 2.9, c1 - 0.12), PI, Color(0.95, 0.95, 0.95), 36)
	# interrogatório
	_wall_z(c1, bz, x0 + 12.0, y, H, [], inner_w)
	_wall_x(x0 + 12.0, x0 + 18.0, c1, y, H, [[x0 + 15.0, 1.6]], inner_w)
	_sign("INTERROGATÓRIO", Vector3(x0 + 15.0, y + 2.6, c1 - 0.12), PI, Color(0.75, 0.85, 1.0), 32)
	_table(Vector3(x0 + 15.0, y, c1 + 4.6), Vector2(1.6, 0.9), Color(0.6, 0.6, 0.62))
	_chair(Vector3(x0 + 15.0, y, c1 + 3.8), 0.0, Color(0.1, 0.1, 0.12))
	_chair(Vector3(x0 + 15.0, y, c1 + 5.4), PI, Color(0.1, 0.1, 0.12))
	_box(Vector3(0.5, 0.06, 0.5), Vector3(x0 + 15.0, y + H - 0.6, c1 + 4.6), M.emissive(Color(1, 0.95, 0.8), 3.0), false)
	_box(Vector3(2.6, 1.2, 0.04), Vector3(x0 + 15.0, y + 1.8, bz - 0.14), M.plain(Color(0.12, 0.13, 0.15), 0.02, 1.0), false)
	# vestiário
	_wall_z(c1, bz, x0 + 18.0, y, H, [], inner_w)
	_wall_x(x0 + 18.0, sx - 0.1, c1, y, H, [[x0 + 20.0, 1.6]], inner_w)
	_sign("VESTIÁRIO", Vector3(x0 + 20.0, y + 2.6, c1 - 0.12), PI, Color(0.75, 0.85, 1.0), 32)
	for k in 5:
		_box(Vector3(0.8, 1.9, 0.5), Vector3(x0 + 18.6 + k * 0.85, y + 0.95, bz - 0.4), M.plain(Color(0.3, 0.4, 0.55), 0.4, 0.6), true)
	_box(Vector3(2.4, 0.42, 0.45), Vector3(x0 + 20.5, y + 0.25, c1 + 4.0), wood, true)
	# ================= 1º ANDAR: delegado, reunião, copa =================
	y = 0.2 + H
	_wall_x(x0, sx - 0.1, c1, y, H, [[x0 + 4.0, 1.6], [x0 + 13.0, 1.6], [x0 + 20.0, 1.6]], inner_w)
	_wall_z(c1, bz, x0 + 9.0, y, H, [], inner_w)
	_wall_z(c1, bz, x0 + 17.0, y, H, [], inner_w)
	_sign("DELEGADO", Vector3(x0 + 4.0, y + 2.6, c1 - 0.12), PI, Color(0.95, 0.85, 0.3), 34)
	_table(Vector3(x0 + 4.5, y, c1 + 4.5), Vector2(2.0, 1.0), Color(0.42, 0.28, 0.16))
	_chair(Vector3(x0 + 4.5, y, c1 + 5.4), PI, Color(0.1, 0.1, 0.12))
	_chair(Vector3(x0 + 4.0, y, c1 + 3.4), 0.0)
	_chair(Vector3(x0 + 5.0, y, c1 + 3.4), 0.0)
	_box(Vector3(0.55, 0.38, 0.05), Vector3(x0 + 4.5, y + 1.0, c1 + 4.8), M.emissive(Color(0.4, 0.7, 1.0), 0.8), false)
	_box(Vector3(1.4, 0.9, 0.04), Vector3(x0 + 4.5, y + 1.8, bz - 0.14), M.plain(Color(0.2, 0.3, 0.6), 0.6), false)   # bandeira
	_plant(Vector3(x0 + 0.6, y, bz - 0.6))
	_sign("REUNIÃO", Vector3(x0 + 13.0, y + 2.6, c1 - 0.12), PI, Color(0.75, 0.85, 1.0), 34)
	_table(Vector3(x0 + 13.0, y, c1 + 4.0), Vector2(3.6, 1.3), Color(0.6, 0.48, 0.32))
	for k in 4:
		_chair(Vector3(x0 + 11.6 + k * 0.95, y, c1 + 3.0), 0.0)
		_chair(Vector3(x0 + 11.6 + k * 0.95, y, c1 + 5.0), PI)
	_box(Vector3(2.4, 1.2, 0.04), Vector3(x0 + 13.0, y + 1.7, bz - 0.14), M.plain(Color(0.95, 0.95, 0.97), 0.4), false)  # lousa
	_sign("COPA", Vector3(x0 + 20.0, y + 2.6, c1 - 0.12), PI, Color(0.75, 0.85, 1.0), 34)
	_box(Vector3(0.8, 1.9, 0.7), Vector3(x0 + 17.6, y + 0.95, bz - 0.5), M.plain(Color(0.9, 0.9, 0.92), 0.3, 0.4), true)   # geladeira
	_box(Vector3(2.0, 0.9, 0.6), Vector3(x0 + 19.6, y + 0.45, bz - 0.4), M.plain(Color(0.7, 0.7, 0.72), 0.4), true)      # pia
	_box(Vector3(0.3, 0.32, 0.25), Vector3(x0 + 20.2, y + 1.06, bz - 0.4), M.plain(Color(0.1, 0.1, 0.1), 0.4), false)
	_table(Vector3(x0 + 20.0, y, c1 + 3.5), Vector2(1.2, 1.2))
	for k in 2:
		_chair(Vector3(x0 + 19.4 + k * 1.2, y, c1 + 3.5), PI * 0.5 + PI * k)
	_trash(Vector3(x0 + 17.6, y, c1 + 0.6))
	# área aberta da frente: mesas, arquivos, bebedouro, sofá
	for k in 3:
		_table(Vector3(x0 + 3.0 + k * 5.0, y, fz + 3.0), Vector2(1.8, 0.9), Color(0.6, 0.48, 0.32))
		_box(Vector3(0.55, 0.38, 0.05), Vector3(x0 + 3.0 + k * 5.0, y + 1.0, fz + 3.25), M.emissive(Color(0.4, 0.7, 1.0), 0.8), false)
		_chair(Vector3(x0 + 3.0 + k * 5.0, y, fz + 2.2), 0.0, Color(0.1, 0.1, 0.12))
	_box(Vector3(2.2, 0.45, 0.8), Vector3(x1 - 3.0, y + 0.3, fz + 1.0), M.plain(Color(0.2, 0.22, 0.35), 0.8), true)
	_box(Vector3(2.2, 0.6, 0.2), Vector3(x1 - 3.0, y + 0.7, fz + 0.6), M.plain(Color(0.2, 0.22, 0.35), 0.8), false)
	_cooler(Vector3(x1 - 0.6, y, fz + 5.0))
	_broom(Vector3(x0 + 0.6, y, c1 - 0.6))
	var li := OmniLight3D.new()
	li.omni_range = 14.0
	li.light_energy = 1.0
	li.position = Vector3(cx, H - 0.5, fz + 5.0)
	li.add_to_group("lim_light")
	add_child(li)
	# pátio (asfalto) entre o prédio e a garagem
	_box(Vector3(2.0 * h, 0.05, 5.0), Vector3(cx, 0.18, cz), M.asphalt(), false)
	# garagem da polícia (norte): 4 vagas cobertas, aberta para a rua norte
	var gz0 := cz + 2.5
	var gz1 := cz + h
	_box(Vector3(2.0 * h, 0.05, gz1 - gz0), Vector3(cx, 0.18, (gz0 + gz1) * 0.5), M.concrete(Color(0.45, 0.45, 0.47)), false)
	_box(Vector3(2.0 * h, 4.2, 0.3), Vector3(cx, 2.25, gz0), wallm, true)
	_box(Vector3(0.3, 4.2, gz1 - gz0), Vector3(cx - h, 2.25, (gz0 + gz1) * 0.5), wallm, true)
	_box(Vector3(0.3, 4.2, gz1 - gz0), Vector3(cx + h, 2.25, (gz0 + gz1) * 0.5), wallm, true)
	_box(Vector3(2.0 * h + 0.6, 0.35, gz1 - gz0 + 0.6), Vector3(cx, 4.5, (gz0 + gz1) * 0.5), M.concrete(Color(0.4, 0.41, 0.42)), true)
	_box(Vector3(2.0 * h, 0.7, 0.3), Vector3(cx, 3.95, gz1), blue, false)
	for k in 5:
		_box(Vector3(0.15, 0.02, gz1 - gz0 - 4.0), Vector3(cx - h + 4.0 + k * 8.5, 0.22, (gz0 + gz1) * 0.5 + 1.0), M.plain(Color(0.95, 0.95, 0.9), 0.6), false)
	var lb5 := Label3D.new()
	lb5.text = "GARAGEM · POLÍCIA"
	lb5.font_size = 80
	lb5.pixel_size = 0.008
	lb5.shaded = false
	lb5.position = Vector3(cx, 3.95, gz1 + 0.2)
	add_child(lb5)
	station_cars = []
	for k in 4:
		station_cars.append([Vector3(cx - h + 8.25 + k * 8.5, 0.7, (gz0 + gz1) * 0.5), 0.0])
	station = {"cell": Vector3(x0 + cw * 0.5, 0.3, (c1 + bz) * 0.5 + 0.6), "door": Vector3(cx, 0.3, fz - 2.5),
		"garage_out": Vector3(cx, 0.7, gz1 + 6.0), "heli": hp + Vector3(0, 0.3, 0), "front": Vector3(cx, 0.3, fz),
		"rect": Rect2(x0, fz, W, bz - fz), "roof_y": 0.2 + 2.0 * 3.4,
		# (Lote 60) policiais de plantão dentro do prédio (rondas curtas no térreo e no 1º andar)
		"staff": [[Vector3(cx + 1.6, 0.3, fz + 5.3), Vector3(cx + 3.6, 0.3, fz + 5.3)],
			[Vector3(cx - 3.0, 0.3, fz + 2.0), Vector3(cx - 3.0, 0.3, fz + 5.6), Vector3(cx - 1.0, 0.3, fz + 5.6)],
			[Vector3(x0 + 3.0, 0.3, fz + 8.5), Vector3(cx + 4.0, 0.3, fz + 8.5)],
			[Vector3(x0 + 3.0, 0.3, fz + 2.5), Vector3(x0 + 8.0, 0.3, fz + 2.5), Vector3(x0 + 8.0, 0.3, fz + 5.0)],
			[Vector3(x0 + 3.0, 3.7, fz + 8.5), Vector3(cx + 2.0, 3.7, fz + 8.5)]]}

# ---------------------------------------------------------------- hospital
## Prédio de 3 andares (pé-direito 4 m) ocupando a frente do quarteirão, entrada ao sul:
## térreo = recepção, sala de espera, 2 consultórios; 1º andar = enfermaria com macas e pacientes;
## 2º andar = centro cirúrgico e quartos; telhado = heliponto. Rampas em zigue-zague no lado leste
## ligam os andares (vão nas lajes com guarda-corpo). hospital_pos = recepção (onde você acorda).
var hospital := {}
## ---- peças de interior reaproveitadas (hospital, delegacia)
## parede ao longo de x (de xa a xb, em z) com vãos de porta [[centro, largura], ...]
func _wall_x(xa: float, xb: float, z: float, y0: float, hh: float, doors: Array, mat: Material, t := 0.2) -> void:
	var cuts: Array = []
	for d in doors:
		cuts.append([d[0] - d[1] * 0.5, d[0] + d[1] * 0.5])
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var x := xa
	for c in cuts:
		if c[0] > x + 0.05:
			_box(Vector3(c[0] - x, hh, t), Vector3((x + c[0]) * 0.5, y0 + hh * 0.5, z), mat, true)
		if hh > 2.45:
			_box(Vector3(c[1] - c[0], hh - 2.35, t), Vector3((c[0] + c[1]) * 0.5, y0 + 2.35 + (hh - 2.35) * 0.5, z), mat, true)
		x = c[1]
	if xb > x + 0.05:
		_box(Vector3(xb - x, hh, t), Vector3((x + xb) * 0.5, y0 + hh * 0.5, z), mat, true)

## parede ao longo de z (de za a zb, em x) com vãos de porta
func _wall_z(za: float, zb: float, x: float, y0: float, hh: float, doors: Array, mat: Material, t := 0.2) -> void:
	var cuts: Array = []
	for d in doors:
		cuts.append([d[0] - d[1] * 0.5, d[0] + d[1] * 0.5])
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var z := za
	for c in cuts:
		if c[0] > z + 0.05:
			_box(Vector3(t, hh, c[0] - z), Vector3(x, y0 + hh * 0.5, (z + c[0]) * 0.5), mat, true)
		if hh > 2.45:
			_box(Vector3(t, hh - 2.35, c[1] - c[0]), Vector3(x, y0 + 2.35 + (hh - 2.35) * 0.5, (c[0] + c[1]) * 0.5), mat, true)
		z = c[1]
	if zb > z + 0.05:
		_box(Vector3(t, hh, zb - z), Vector3(x, y0 + hh * 0.5, (z + zb) * 0.5), mat, true)

## laje retangular com um furo (para a escada)
func _slab_hole(x0: float, x1: float, z0: float, z1: float, y: float, hole: Rect2, mat: Material, t := 0.25) -> void:
	var hx0 := hole.position.x
	var hx1 := hole.end.x
	var hz0 := hole.position.y
	var hz1 := hole.end.y
	for r in [[x0, hx0, z0, z1], [hx1, x1, z0, z1], [hx0, hx1, z0, hz0], [hx0, hx1, hz1, z1]]:
		if r[1] - r[0] > 0.05 and r[3] - r[2] > 0.05:
			_box(Vector3(r[1] - r[0], t, r[3] - r[2]), Vector3((r[0] + r[1]) * 0.5, y - t * 0.5, (r[2] + r[3]) * 0.5), mat, true)

## colisão sem malha (rampa invisível por baixo dos degraus: anda liso, para gente e polícia)
func _col_box(size: Vector3, xf: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.transform = xf
	body.add_child(cs)

## acessos verticais (escadas) para a IA da polícia: [{pts: [Vector3...], top: y, rect: Rect2 (área do prédio)}]
var access: Array = []

## escada em "U" com degraus de verdade, paredes e porta em cada andar.
## Caixa da escada: x de sx a sx+5, z de sz a sz+7; entrada pelo lado sul (z = sz).
## Retorna o furo que as lajes precisam deixar.
func _stair_core(sx: float, sz: float, base_y: float, floors: int, H: float, wallm: Material, roof_hut := true, rect := Rect2(), pre: Array = []) -> Rect2:
	var stepm := M.concrete(Color(0.72, 0.72, 0.7))
	var nose := M.plain(Color(0.85, 0.75, 0.2), 0.6)
	var rail := M.plain(Color(0.55, 0.57, 0.6), 0.3, 0.8)
	var le := sx + 3.8       # faixa leste (sobe para o norte)
	var lw := sx + 1.2       # faixa oeste (sobe para o sul)
	var n := 12
	var run := 3.6
	var pts: Array = pre.duplicate()
	var exits: Array = []
	pts.append(Vector3(sx + 2.5, base_y + 0.1, sz - 1.6))
	pts.append(Vector3(sx + 2.5, base_y + 0.1, sz + 0.6))
	for f in floors:
		var yb := base_y + f * H
		var half := H * 0.5
		for fl in 2:
			var lane := le if fl == 0 else lw
			var ya := yb + fl * half
			for k in n:
				var zz: float = sz + 1.2 + (k + 0.5) * (run / n) if fl == 0 else sz + 4.8 - (k + 0.5) * (run / n)
				var top := ya + (k + 1) * (half / n)
				_box(Vector3(2.3, half / n + 0.02, run / n + 0.02), Vector3(lane, top - (half / n) * 0.5, zz), stepm, false)
				_box(Vector3(2.3, 0.02, 0.04), Vector3(lane, top + 0.005, zz + (run / n) * 0.48 * (1.0 if fl == 0 else -1.0)), nose, false)
				# base maciça embaixo do degrau (sem vão vazado visto de baixo)
				if k % 3 == 0:
					pass
			# rampa invisível de colisão
			var ang := atan2(half, run)
			var ln := sqrt(half * half + run * run)
			var b := Basis(Vector3.RIGHT, -ang if fl == 0 else ang)
			_col_box(Vector3(2.3, 0.1, ln), Transform3D(b, Vector3(lane, ya + half * 0.5 - 0.02, sz + 3.0)))
			# corrimão no lado da parede do meio
			var rx := sx + 2.5 + (0.15 if fl == 0 else -0.15)
			_boxr(Vector3(0.06, 0.06, ln), Transform3D(b, Vector3(rx, ya + half * 0.5 + 0.95, sz + 3.0)), rail, false)
		# patamar no meio do andar (norte)
		_box(Vector3(5.0, 0.2, 2.2), Vector3(sx + 2.5, yb + half - 0.1, sz + 5.9), stepm, true)
		# parede do meio entre os lances
		_box(Vector3(0.2, H, 3.6), Vector3(sx + 2.5, yb + H * 0.5, sz + 3.0), wallm, true)
		pts.append(Vector3(le, yb + 0.1, sz + 1.4))
		pts.append(Vector3(le, yb + half + 0.1, sz + 5.0))
		pts.append(Vector3(sx + 2.5, yb + half + 0.1, sz + 6.0))
		pts.append(Vector3(lw, yb + half + 0.1, sz + 5.0))
		pts.append(Vector3(lw, yb + H + 0.1, sz + 1.4))
		pts.append(Vector3(sx + 2.5, yb + H + 0.1, sz + 0.6))
		exits.append(Vector3(sx + 2.5, yb + H + 0.1, sz - 1.8))
	# paredes da caixa (oeste, norte, sul com porta em cada andar); a leste é a parede do prédio ou própria
	var tot := floors * H + (3.0 if roof_hut else 0.0)
	_wall_z(sz, sz + 7.0, sx - 0.1, base_y, tot, [], wallm)
	_wall_z(sz, sz + 7.0, sx + 5.1, base_y, tot, [], wallm)
	_wall_x(sx - 0.1, sx + 5.1, sz + 7.1, base_y, tot, [], wallm)
	for f in floors + (1 if roof_hut else 0):
		var hh := H if f < floors else 3.0
		_wall_x(sx - 0.1, sx + 5.1, sz - 0.1, base_y + f * H, hh, [[sx + 2.5, 1.8]], wallm)
	if roof_hut:
		# casinha da escada no telhado com laje
		_box(Vector3(5.4, 0.25, 7.4), Vector3(sx + 2.5, base_y + floors * H + 3.0, sz + 3.5), wallm, true)
	access.append({"pts": pts, "top": base_y + floors * H, "rect": rect, "door": pts[0], "exits": exits, "hole": Rect2(sx - 0.2, sz + 0.2, 5.4, 7.0)})
	return Rect2(sx, sz + 1.2, 5.0, 5.8)

## pequenos objetos de interior
func _chair(p: Vector3, yaw: float, col := Color(0.2, 0.35, 0.55)) -> void:
	var cm := M.plain(col, 0.7)
	var bs := Basis(Vector3.UP, yaw)
	_boxr(Vector3(0.48, 0.07, 0.48), Transform3D(bs, p + Vector3(0, 0.46, 0)), cm, false)
	_boxr(Vector3(0.48, 0.5, 0.07), Transform3D(bs, p + bs * Vector3(0, 0.74, -0.22)), cm, false)
	for c in [Vector3(-0.2, 0, -0.2), Vector3(0.2, 0, -0.2), Vector3(-0.2, 0, 0.2), Vector3(0.2, 0, 0.2)]:
		_boxr(Vector3(0.04, 0.44, 0.04), Transform3D(bs, p + bs * c + Vector3(0, 0.22, 0)), M.plain(Color(0.3, 0.3, 0.32), 0.3, 0.8), false)

func _table(p: Vector3, size: Vector2, col := Color(0.75, 0.72, 0.66)) -> void:
	var tm := M.plain(col, 0.6)
	_box(Vector3(size.x, 0.06, size.y), p + Vector3(0, 0.76, 0), tm, true)
	for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		_box(Vector3(0.05, 0.74, 0.05), p + Vector3(c.x * (size.x * 0.5 - 0.06), 0.37, c.y * (size.y * 0.5 - 0.06)), M.plain(Color(0.3, 0.3, 0.32), 0.3, 0.8), false)

func _cooler(p: Vector3) -> void:
	_box(Vector3(0.35, 1.0, 0.35), p + Vector3(0, 0.5, 0), M.plain(Color(0.9, 0.9, 0.92), 0.5), true)
	_box(Vector3(0.3, 0.45, 0.3), p + Vector3(0, 1.23, 0), M.plain(Color(0.45, 0.7, 0.95), 0.1), false)
	_box(Vector3(0.06, 0.05, 0.06), p + Vector3(0, 0.85, 0.2), M.plain(Color(0.2, 0.4, 0.9), 0.4), false)

func _trash(p: Vector3, col := Color(0.25, 0.25, 0.28)) -> void:
	_box(Vector3(0.38, 0.55, 0.38), p + Vector3(0, 0.28, 0), M.plain(col, 0.6), false)
	_box(Vector3(0.12, 0.08, 0.1), p + Vector3(0.05, 0.58, 0.04), M.plain(Color(0.9, 0.9, 0.85), 0.9), false)

func _broom(p: Vector3) -> void:
	var r := Basis(Vector3.FORWARD, 0.2)
	_boxr(Vector3(0.04, 1.3, 0.04), Transform3D(r, p + Vector3(0, 0.8, 0)), M.wood(), false)
	_boxr(Vector3(0.32, 0.2, 0.08), Transform3D(r, p + Vector3(-0.03, 0.1, 0)), M.plain(Color(0.75, 0.6, 0.25), 0.9), false)
	_box(Vector3(0.36, 0.3, 0.3), p + Vector3(0.45, 0.15, 0), M.plain(Color(0.9, 0.75, 0.1), 0.5), false)     # balde

func _plant(p: Vector3) -> void:
	_box(Vector3(0.4, 0.4, 0.4), p + Vector3(0, 0.2, 0), M.plain(Color(0.55, 0.3, 0.2), 0.8), false)
	_box(Vector3(0.6, 0.7, 0.6), p + Vector3(0, 0.75, 0), M.plain(Color(0.2, 0.5, 0.22), 0.9), false)

func _sign(txt: String, p: Vector3, yaw: float, col := Color(1, 1, 1), sz := 38) -> void:
	var l := Label3D.new()
	l.text = txt
	l.font_size = sz
	l.double_sided = false      # por trás não aparece espelhado
	l.pixel_size = 0.006
	l.modulate = col
	l.outline_size = 6
	l.shaded = false
	l.position = p
	l.rotation.y = yaw
	add_child(l)

func _syringes(p: Vector3) -> void:
	_box(Vector3(0.5, 0.03, 0.3), p, M.plain(Color(0.85, 0.88, 0.9), 0.3, 0.6), false)
	for k in 3:
		_box(Vector3(0.18, 0.025, 0.025), p + Vector3(-0.1, 0.03, -0.08 + k * 0.08), M.plain(Color(0.95, 0.95, 1.0), 0.2), false)
		_box(Vector3(0.06, 0.008, 0.008), p + Vector3(0.04, 0.03, -0.08 + k * 0.08), M.plain(Color(0.7, 0.7, 0.75), 0.2, 0.9), false)
	_box(Vector3(0.08, 0.1, 0.08), p + Vector3(0.17, 0.06, 0.05), M.plain(Color(0.6, 0.85, 1.0), 0.1), false)

func _hbed(p: Vector3, yaw := 0.0) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var bedm := M.plain(Color(0.94, 0.95, 0.97), 0.5)
	_boxr(Vector3(0.95, 0.12, 2.0), Transform3D(bs, p + Vector3(0, 0.62, 0)), bedm, true)
	_boxr(Vector3(0.95, 0.5, 2.0), Transform3D(bs, p + Vector3(0, 0.31, 0)), M.plain(Color(0.6, 0.62, 0.65), 0.3, 0.8), false)
	_boxr(Vector3(0.85, 0.12, 0.35), Transform3D(bs, p + bs * Vector3(0, 0.74, -0.78)), M.plain(Color(1, 1, 1), 0.9), false)
	_boxr(Vector3(0.95, 0.45, 0.05), Transform3D(bs, p + bs * Vector3(0, 0.9, -1.0)), M.plain(Color(0.6, 0.62, 0.65), 0.3, 0.8), false)
	_boxr(Vector3(0.9, 0.05, 1.2), Transform3D(bs, p + bs * Vector3(0, 0.7, 0.35)), M.plain(Color(0.55, 0.75, 0.85), 0.8), false)
	# soro e monitor ao lado
	_boxr(Vector3(0.04, 1.7, 0.04), Transform3D(bs, p + bs * Vector3(0.65, 0.85, -0.85)), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.8), false)
	_boxr(Vector3(0.18, 0.28, 0.06), Transform3D(bs, p + bs * Vector3(0.65, 1.6, -0.85)), M.plain(Color(0.8, 0.9, 1.0), 0.15), false)
	_boxr(Vector3(0.42, 0.32, 0.25), Transform3D(bs, p + bs * Vector3(-0.75, 1.05, -0.8)), M.plain(Color(0.2, 0.2, 0.22), 0.4), false)
	_boxr(Vector3(0.34, 0.22, 0.02), Transform3D(bs, p + bs * Vector3(-0.75, 1.07, -0.67)), M.emissive(Color(0.2, 1.0, 0.45), 1.2), false)
	_boxr(Vector3(0.45, 0.6, 0.4), Transform3D(bs, p + bs * Vector3(-0.8, 0.3, 0.3)), M.plain(Color(0.85, 0.85, 0.88), 0.5), false)    # criado-mudo

func _hospital(cx: float, cz: float) -> void:
	var h := (BLOCK - SIDE * 2.0) * 0.5
	var wallm := M.concrete(Color(0.93, 0.94, 0.95))
	var inner_w := M.plain(Color(0.86, 0.91, 0.93), 0.8)
	var floor_m := M.plain(Color(0.8, 0.82, 0.84), 0.35, 0.05)
	var green := M.plain(Color(0.25, 0.6, 0.5), 0.6)
	var red := M.emissive(Color(0.9, 0.08, 0.08), 1.4)
	var glass := M.plain(Color(0.2, 0.3, 0.38), 0.05, 0.6)
	var metal := M.plain(Color(0.6, 0.62, 0.65), 0.3, 0.8)
	var wood := M.plain(Color(0.6, 0.45, 0.3), 0.6)
	var H := 3.6
	var W := 28.0
	var D := 22.0
	var x0 := cx - W * 0.5
	var x1 := cx + W * 0.5
	var fz := cz - h + 6.0              # praça na frente
	var bz := fz + D
	var sx := x1 - 5.3
	var sz := fz + 9.0
	var floors := 3
	# rota da IA: rampa da frente → porta → saguão → porta da escada
	var hole := _stair_core(sx, sz, 0.2, floors, H, wallm, true, Rect2(x0, fz, W, D),
		[Vector3(cx, 0.3, fz - 3.0), Vector3(cx, 0.3, fz + 1.5), Vector3(sx + 2.5, 0.3, fz + 4.0)])
	# pisos e lajes com furo da escada
	_box(Vector3(W, 0.06, D), Vector3(cx, 0.18, (fz + bz) * 0.5), floor_m, false)
	for f in range(1, floors + 1):
		_slab_hole(x0, x1, fz, bz, 0.2 + f * H, hole, floor_m if f < floors else M.concrete(Color(0.5, 0.51, 0.52)))
	# paredes externas (janelas de vidro por fora; porta dupla de 3 m no térreo)
	for f in floors:
		var y0 := 0.2 + f * H
		_wall_x(x0, x1, fz, y0, H, [[cx, 3.0]] if f == 0 else [], wallm, 0.3)
		_wall_x(x0, x1, bz, y0, H, [[cx - 6.0, 2.4]] if f == 0 else [], wallm, 0.3)
		_wall_z(fz, bz, x0, y0, H, [], wallm, 0.3)
		_wall_z(fz, bz, x1, y0, H, [], wallm, 0.3)
		for k in 5:
			var wx := x0 + 3.0 + k * 5.6
			if f == 0 and absf(wx - cx) < 2.5:
				continue
			_box(Vector3(3.2, 1.4, 0.06), Vector3(wx, y0 + 1.9, fz - 0.18), glass, false)
			_box(Vector3(3.2, 1.4, 0.06), Vector3(wx, y0 + 1.9, bz + 0.18), glass, false)
		for k in 3:
			_box(Vector3(0.06, 1.4, 3.2), Vector3(x0 - 0.18, y0 + 1.9, fz + 4.0 + k * 7.0), glass, false)
		_box(Vector3(W + 0.2, 0.3, 0.32), Vector3(cx, y0 + H, fz - 0.05), green, false)
		# luminárias de teto
		for xx in [x0 + 4.0, x0 + 11.0, x0 + 18.0]:
			for zz in [fz + 4.0, fz + 14.0, fz + 19.0]:
				_box(Vector3(1.2, 0.04, 0.4), Vector3(xx, y0 + H - 0.04, zz), M.emissive(Color(1, 0.98, 0.95), 2.0), false)
	var roof_y := 0.2 + floors * H
	# platibanda, cruz, letreiro e heliponto
	_wall_x(x0, x1, fz, roof_y, 1.0, [], wallm, 0.3)
	_wall_x(x0, x1, bz, roof_y, 1.0, [], wallm, 0.3)
	_wall_z(fz, bz, x0, roof_y, 1.0, [], wallm, 0.3)
	_wall_z(fz, bz, x1, roof_y, 1.0, [], wallm, 0.3)
	var hp := Vector3(x0 + 9.5, roof_y + 0.03, fz + 11.0)
	_box(Vector3(13.0, 0.06, 13.0), hp, M.concrete(Color(0.2, 0.42, 0.3)), false)
	for q in [[Vector3(1.0, 0.03, 6.0), Vector3(-2.0, 0.04, 0)], [Vector3(1.0, 0.03, 6.0), Vector3(2.0, 0.04, 0)], [Vector3(3.0, 0.03, 1.0), Vector3(0, 0.04, 0)]]:
		_box(q[0], hp + q[1], M.plain(Color(0.96, 0.96, 0.96), 0.6), false)
	for k in 8:
		var a := float(k) / 8.0 * TAU
		_box(Vector3(0.25, 0.08, 0.25), hp + Vector3(cos(a) * 6.2, 0.05, sin(a) * 6.2), M.emissive(Color(1.0, 0.8, 0.2), 1.6), false)
	_box(Vector3(4.0, 1.2, 0.3), Vector3(cx + 6.0, roof_y + 2.0, fz - 0.2), red, false)
	_box(Vector3(1.2, 4.0, 0.3), Vector3(cx + 6.0, roof_y + 2.0, fz - 0.2), red, false)
	var lb := Label3D.new()
	lb.text = "HOSPITAL"
	lb.font_size = 130
	lb.pixel_size = 0.01
	lb.modulate = Color(0.95, 0.15, 0.15)
	lb.outline_size = 14
	lb.shaded = false
	lb.rotation.y = PI
	lb.position = Vector3(cx - 5.0, roof_y + 1.5, fz - 0.4)
	add_child(lb)
	# marquise, rampa de entrada e praça
	_box(Vector3(9.0, 0.3, 3.5), Vector3(cx, H - 0.4, fz - 1.8), green, false)
	for xm in [cx - 4.2, cx + 4.2]:
		_box(Vector3(0.2, H - 0.6, 0.2), Vector3(xm, (H - 0.6) * 0.5 + 0.15, fz - 3.4), metal, true)
	_box(Vector3(5.0, 0.12, 2.0), Vector3(cx, 0.21, fz - 1.0), M.concrete(Color(0.88, 0.88, 0.88)), false)
	_sign("EMERGÊNCIA 24H", Vector3(cx, H - 0.05, fz - 3.56), PI, Color(1, 0.2, 0.2), 64)
	for k in 4:
		_plant(Vector3(cx - 9.0 + k * 6.0, 0.15, fz - 4.5))
	_box(Vector3(2.2, 0.45, 0.6), Vector3(cx - 7.0, 0.38, fz - 2.5), wood, true)
	_box(Vector3(2.2, 0.45, 0.6), Vector3(cx + 7.0, 0.38, fz - 2.5), wood, true)
	_trash(Vector3(cx - 5.4, 0.15, fz - 2.5), Color(0.2, 0.5, 0.25))
	var y := 0.2
	# ================= TÉRREO =================
	# recepção: balcão em L com computadores
	_box(Vector3(4.2, 1.1, 0.7), Vector3(cx + 3.5, y + 0.55, fz + 5.0), M.plain(Color(0.92, 0.92, 0.94), 0.4), true)
	_box(Vector3(0.7, 1.1, 2.0), Vector3(cx + 5.95, y + 0.55, fz + 4.35), M.plain(Color(0.92, 0.92, 0.94), 0.4), true)
	_box(Vector3(4.4, 0.06, 0.9), Vector3(cx + 3.5, y + 1.13, fz + 5.0), green, false)
	for k in 2:
		_box(Vector3(0.55, 0.38, 0.05), Vector3(cx + 2.5 + k * 1.8, y + 1.45, fz + 5.25), M.emissive(Color(0.45, 0.75, 1.0), 0.8), false)
		_box(Vector3(0.6, 0.42, 0.04), Vector3(cx + 2.5 + k * 1.8, y + 1.45, fz + 5.29), M.plain(Color(0.1, 0.1, 0.12), 0.4), false)
		_chair(Vector3(cx + 2.5 + k * 1.8, y, fz + 6.0), PI, Color(0.15, 0.15, 0.18))
	_sign("RECEPÇÃO", Vector3(cx + 3.5, y + 2.7, fz + 5.0), PI, Color(0.2, 0.55, 0.45), 52)
	# espera: fileiras de cadeiras, TV, bebedouro, revistas, plantas, lixeiras
	for row in 3:
		for k in 5:
			_chair(Vector3(x0 + 2.5 + k * 0.6, y, fz + 2.0 + row * 1.6), PI, Color(0.2, 0.45, 0.6))
	for row in 2:
		for k in 4:
			_chair(Vector3(cx - 5.5 + k * 0.6, y, fz + 2.5 + row * 1.6), PI, Color(0.2, 0.45, 0.6))
	_table(Vector3(x0 + 7.0, y, fz + 3.6), Vector2(0.9, 0.9))
	_box(Vector3(0.3, 0.04, 0.22), Vector3(x0 + 7.0, y + 0.8, fz + 3.6), M.plain(Color(0.9, 0.3, 0.3), 0.8), false)
	_box(Vector3(2.0, 1.1, 0.08), Vector3(x0 + 4.0, y + 2.4, fz + 0.25), M.plain(Color(0.05, 0.05, 0.06), 0.3), false)
	_box(Vector3(1.85, 0.95, 0.02), Vector3(x0 + 4.0, y + 2.4, fz + 0.3), M.emissive(Color(0.35, 0.6, 0.9), 0.7), false)
	_cooler(Vector3(x0 + 0.6, y, fz + 0.6))
	_cooler(Vector3(sx - 0.7, y, fz + 8.3))
	_trash(Vector3(x0 + 1.4, y, fz + 0.5))
	_trash(Vector3(cx - 1.6, y, fz + 0.6), Color(0.2, 0.5, 0.25))
	_plant(Vector3(cx - 1.9, y, fz + 8.2))
	_plant(Vector3(x0 + 0.6, y, fz + 8.3))
	_box(Vector3(0.8, 1.8, 0.7), Vector3(x1 - 0.7, y + 0.9, fz + 0.7), M.plain(Color(0.8, 0.1, 0.12), 0.4), true)   # máquina de lanche
	_box(Vector3(0.65, 1.2, 0.02), Vector3(x1 - 0.7, y + 1.1, fz + 1.06), M.emissive(Color(0.9, 0.9, 0.8), 0.6), false)
	_sign("SAÍDA", Vector3(cx, y + 2.6, fz + 0.2), 0.0, Color(0.2, 1.0, 0.3), 40)
	_sign("ESCADA ▶", Vector3(sx - 0.3, y + 2.2, sz - 0.12), PI, Color(0.95, 0.95, 0.95), 36)
	# corredor dos consultórios (parede em z = fz+11 com portas) e salas
	_wall_x(x0, sx - 0.1, fz + 11.0, y, H, [[x0 + 3.5, 1.4], [x0 + 10.5, 1.4], [x0 + 16.5, 1.6]], inner_w)
	_wall_z(fz + 11.0, bz, x0 + 7.0, y, H, [], inner_w)
	_wall_z(fz + 11.0, bz, x0 + 14.0, y, H, [], inner_w)
	_wall_z(fz + 9.0, fz + 11.0, sx - 0.1, y, H, [], inner_w)
	for k in 2:
		var rx := x0 + 3.5 + k * 7.0
		_sign("CONSULTÓRIO %d" % (k + 1), Vector3(rx, y + 2.55, fz + 10.88), PI, Color(0.15, 0.3, 0.35), 36)
		_hbed(Vector3(rx - 2.2, y, bz - 2.0))
		_table(Vector3(rx + 1.3, y, fz + 14.5), Vector2(1.5, 0.8), Color(0.62, 0.48, 0.32))
		_box(Vector3(0.5, 0.35, 0.04), Vector3(rx + 1.3, y + 1.0, fz + 14.85), M.emissive(Color(0.45, 0.75, 1.0), 0.7), false)
		_chair(Vector3(rx + 1.3, y, fz + 15.4), PI, Color(0.1, 0.1, 0.12))
		_chair(Vector3(rx + 1.3, y, fz + 13.6), 0.0)
		_chair(Vector3(rx + 0.4, y, fz + 13.6), 0.0)
		_box(Vector3(1.2, 0.9, 0.5), Vector3(rx + 2.6, y + 0.45, bz - 0.4), M.plain(Color(0.9, 0.9, 0.92), 0.5), true)   # armário com pia
		_box(Vector3(0.45, 0.06, 0.35), Vector3(rx + 2.4, y + 0.92, bz - 0.45), metal, false)
		_syringes(Vector3(rx + 2.9, y + 0.92, bz - 0.4))
		_trash(Vector3(rx - 0.4, y, bz - 0.4), Color(0.85, 0.15, 0.15))
		_box(Vector3(1.4, 1.0, 0.03), Vector3(rx + 1.3, y + 1.8, fz + 11.14), M.plain(Color(0.95, 0.97, 1.0), 0.5), false)   # quadro
	# emergência (sala do meio): 2 macas, carrinho, cortina
	_sign("EMERGÊNCIA", Vector3(x0 + 16.5, y + 2.55, fz + 10.88), PI, Color(0.9, 0.15, 0.15), 36)
	_hbed(Vector3(x0 + 15.6, y, bz - 2.2))
	_hbed(Vector3(x0 + 18.2, y, bz - 2.2))
	_box(Vector3(0.05, 2.0, 2.6), Vector3(x0 + 16.9, y + 1.1, bz - 2.2), M.plain(Color(0.5, 0.75, 0.8), 0.8), false)
	_box(Vector3(0.9, 0.85, 0.5), Vector3(sx - 1.0, y + 0.43, fz + 13.0), metal, true)
	_syringes(Vector3(sx - 1.0, y + 0.88, fz + 13.0))
	_broom(Vector3(sx - 0.6, y, bz - 0.6))
	_trash(Vector3(x0 + 14.6, y, fz + 11.6), Color(0.85, 0.15, 0.15))
	# ================= 1º ANDAR: enfermaria =================
	y = 0.2 + H
	_wall_z(fz, bz, x0 + 16.0, y, H, [[fz + 4.0, 1.6], [fz + 15.0, 1.6]], inner_w)
	_sign("ENFERMARIA", Vector3(x0 + 16.12, y + 2.6, fz + 4.0), PI * 0.5, Color(0.15, 0.3, 0.35), 40)
	for k in 4:
		for row in 2:
			var bx := x0 + 2.2 + k * 3.6
			var bzz := fz + 3.0 if row == 0 else bz - 3.0
			_hbed(Vector3(bx, y, bzz), 0.0 if row == 0 else PI)
			if k < 3:
				_box(Vector3(0.05, 2.0, 2.2), Vector3(bx + 1.8, y + 1.1, bzz), M.plain(Color(0.5, 0.75, 0.8), 0.8), false)
	_cooler(Vector3(x0 + 0.6, y, fz + 11.0))
	_trash(Vector3(x0 + 0.6, y, fz + 12.0), Color(0.85, 0.15, 0.15))
	_box(Vector3(1.0, 0.9, 0.55), Vector3(x0 + 8.0, y + 0.45, fz + 11.0), metal, true)     # carrinho de medicação
	_syringes(Vector3(x0 + 8.0, y + 0.92, fz + 11.0))
	_box(Vector3(0.2, 0.06, 0.2), Vector3(x0 + 8.3, y + 0.94, fz + 10.85), M.plain(Color(0.95, 0.95, 0.98), 0.3), false)
	# posto de enfermagem (leste, na frente da escada)
	_box(Vector3(4.0, 1.1, 0.7), Vector3(x0 + 20.5, y + 0.55, fz + 5.0), M.plain(Color(0.92, 0.92, 0.94), 0.4), true)
	_box(Vector3(4.2, 0.06, 0.9), Vector3(x0 + 20.5, y + 1.13, fz + 5.0), green, false)
	for k in 2:
		_box(Vector3(0.55, 0.38, 0.05), Vector3(x0 + 19.6 + k * 1.8, y + 1.45, fz + 5.25), M.emissive(Color(0.45, 0.75, 1.0), 0.8), false)
		_chair(Vector3(x0 + 19.6 + k * 1.8, y, fz + 6.0), PI, Color(0.15, 0.15, 0.18))
	_sign("POSTO DE ENFERMAGEM", Vector3(x0 + 20.5, y + 2.6, fz + 5.0), PI, Color(0.2, 0.55, 0.45), 36)
	for k in 4:
		_chair(Vector3(x0 + 17.5 + k * 0.6, y, fz + 0.6), PI, Color(0.2, 0.45, 0.6))
	_plant(Vector3(x1 - 0.7, y, fz + 0.7))
	_broom(Vector3(x0 + 16.6, y, bz - 0.6))
	_trash(Vector3(x0 + 17.0, y, fz + 8.5))
	_box(Vector3(1.6, 1.9, 0.5), Vector3(x0 + 18.0, y + 0.95, bz - 0.4), M.plain(Color(0.85, 0.87, 0.9), 0.5), true)   # armário de remédios
	_box(Vector3(1.5, 0.04, 0.4), Vector3(x0 + 18.0, y + 1.3, bz - 0.62), M.plain(Color(0.9, 0.3, 0.3), 0.6), false)
	# ================= 2º ANDAR: centro cirúrgico, quartos =================
	y = 0.2 + 2.0 * H
	_wall_x(x0, sx - 0.1, fz + 9.0, y, H, [[x0 + 5.0, 1.8], [x0 + 12.5, 1.4], [x0 + 17.5, 1.4]], inner_w)
	_wall_z(fz + 9.0, bz, x0 + 10.0, y, H, [], inner_w)
	_wall_z(fz + 9.0, bz, x0 + 15.0, y, H, [], inner_w)
	_sign("CENTRO CIRÚRGICO", Vector3(x0 + 5.0, y + 2.55, fz + 8.88), PI, Color(0.15, 0.3, 0.35), 38)
	_box(Vector3(0.9, 0.95, 2.1), Vector3(x0 + 5.0, y + 0.48, fz + 15.5), metal, true)
	_box(Vector3(0.85, 0.06, 2.0), Vector3(x0 + 5.0, y + 0.98, fz + 15.5), M.plain(Color(0.3, 0.55, 0.6), 0.6), false)
	_box(Vector3(1.4, 0.1, 1.4), Vector3(x0 + 5.0, y + H - 0.7, fz + 15.5), M.emissive(Color(1, 1, 0.95), 4.0), false)
	_box(Vector3(0.06, 0.7, 0.06), Vector3(x0 + 5.0, y + H - 0.35, fz + 15.5), metal, false)
	for k in 2:
		_box(Vector3(0.9, 0.85, 0.5), Vector3(x0 + 2.0 + k * 6.0, y + 0.43, fz + 13.0), metal, true)
		_syringes(Vector3(x0 + 2.0 + k * 6.0, y + 0.88, fz + 13.0))
	_box(Vector3(0.6, 1.5, 0.5), Vector3(x0 + 8.5, y + 0.75, fz + 18.0), M.plain(Color(0.3, 0.35, 0.4), 0.4, 0.6), true)
	_box(Vector3(0.5, 0.35, 0.03), Vector3(x0 + 8.5, y + 1.35, fz + 17.74), M.emissive(Color(0.2, 1.0, 0.45), 1.2), false)
	_trash(Vector3(x0 + 0.6, y, bz - 0.6), Color(0.85, 0.15, 0.15))
	for k in 2:
		var qx := x0 + 12.5 + k * 5.0
		_sign("QUARTO 2%d" % (k + 1), Vector3(qx, y + 2.55, fz + 8.88), PI, Color(0.15, 0.3, 0.35), 36)
		_hbed(Vector3(qx, y, bz - 2.6))
		_chair(Vector3(qx + 1.6, y, bz - 4.2), PI * 0.8, Color(0.45, 0.35, 0.25))
		_box(Vector3(0.9, 0.55, 0.06), Vector3(qx, y + 2.0, fz + 9.15), M.plain(Color(0.05, 0.05, 0.06), 0.3), false)    # TV
		_box(Vector3(0.8, 0.45, 0.02), Vector3(qx, y + 2.0, fz + 9.2), M.emissive(Color(0.5, 0.7, 0.9), 0.6), false)
	# corredor da frente: banco, bebedouro, carrinho de limpeza
	for k in 6:
		_chair(Vector3(x0 + 3.0 + k * 0.6, y, fz + 0.6), PI, Color(0.2, 0.45, 0.6))
	_cooler(Vector3(x0 + 0.6, y, fz + 0.6))
	_box(Vector3(0.9, 0.8, 0.5), Vector3(x0 + 12.0, y + 0.4, fz + 1.0), M.plain(Color(0.2, 0.4, 0.85), 0.6), true)    # carrinho de limpeza
	_broom(Vector3(x0 + 13.0, y, fz + 1.0))
	_trash(Vector3(x0 + 11.0, y, fz + 0.8))
	_plant(Vector3(sx - 0.8, y, fz + 0.7))
	for f in floors:
		_sign(["TÉRREO", "1º ANDAR · ENFERMARIA", "2º ANDAR · CIRURGIA"][f], Vector3(sx + 2.5, 0.2 + f * H + 2.65, sz - 0.22), PI, Color(0.95, 0.95, 0.95), 34)
	var li := OmniLight3D.new()
	li.omni_range = 16.0
	li.light_energy = 0.9
	li.position = Vector3(cx, H - 0.6, fz + 6.0)
	li.add_to_group("lim_light")
	add_child(li)
	# área de ambulâncias (atrás) e estacionamento
	_box(Vector3(W + 8.0, 0.05, cz + h - bz), Vector3(cx, 0.18, (bz + cz + h) * 0.5), M.asphalt(), false)
	hospital_pos = Vector3(cx + 1.0, 0.3, fz + 2.5)
	hospital = {"beds": [], "reception": Vector3(cx + 3.5, 0.2, fz + 5.9), "heli": hp + Vector3(0, 0.25, 0),
		"staff": [Vector3(x0 + 4.8, 0.2, fz + 14.6), Vector3(x0 + 11.8, 0.2, fz + 14.6), Vector3(x0 + 20.5, H + 0.2, fz + 5.9),
			Vector3(x0 + 9.0, H + 0.2, fz + 10.6), Vector3(x0 + 6.5, 2.0 * H + 0.2, fz + 15.5), Vector3(x0 + 16.0, 0.2, bz - 4.0)],
		"ambulances": [[Vector3(cx - 8.0, 0.7, bz + 4.0), PI * 0.5], [Vector3(cx + 8.0, 0.7, bz + 4.0), PI * 0.5]],
		"rect": Rect2(x0, fz, W, D), "roof_y": roof_y}
	# feridos deitados: macas de consultório/emergência, enfermaria e quartos
	var byaw: Array = []
	for k in 2:
		hospital.beds.append(Vector3(x0 + 1.3 + k * 7.0, 0.2 + 0.72, bz - 2.0)); byaw.append(0.0)
	for k in 4:
		hospital.beds.append(Vector3(x0 + 2.2 + k * 3.6, H + 0.2 + 0.72, fz + 3.0)); byaw.append(0.0)
		hospital.beds.append(Vector3(x0 + 2.2 + k * 3.6, H + 0.2 + 0.72, bz - 3.0)); byaw.append(PI)
	hospital.beds.append(Vector3(x0 + 15.6, 0.2 + 0.72, bz - 2.2)); byaw.append(0.0)
	for k in 2:
		hospital.beds.append(Vector3(x0 + 12.5 + k * 5.0, 2.0 * H + 0.2 + 0.72, bz - 2.6)); byaw.append(0.0)
	hospital["bed_yaw"] = byaw

# ---------------------------------------------------------------- ponto de encontro da corrida
## Estacionamento ao norte (longe do hospital), com carros tunados e gente conversando
var race_lot := {}
var bridges: Array = []       # [início, fim, altura] (rotas de carros que atravessam)
func _race_lot() -> void:
	var c := Vector3(-180.0, 0.0, 262.0)      # a oeste da boca norte do túnel (antes cobria parte dela)
	_box(Vector3(60.0, 0.08, 40.0), c + Vector3(0, 0.04, 0), M.asphalt(), true)
	for k in 9:
		_box(Vector3(0.15, 0.02, 5.0), c + Vector3(-24.0 + k * 6.0, 0.1, -14.0), M.plain(Color(0.95, 0.95, 0.9), 0.6), false)
		_box(Vector3(0.15, 0.02, 5.0), c + Vector3(-24.0 + k * 6.0, 0.1, 14.0), M.plain(Color(0.95, 0.95, 0.9), 0.6), false)
	for k in 2:
		var tp := c + Vector3(-28.0 + k * 56.0, 0, 0)
		_box(Vector3(0.3, 8.0, 0.3), tp + Vector3(0, 4.0, 0), M.plain(Color(0.2, 0.2, 0.22), 0.4, 0.7), true)
		_box(Vector3(2.4, 0.4, 0.8), tp + Vector3(0, 8.0, 0), M.emissive(Color(1, 0.95, 0.8), 3.0), false)
	# faixa de largada pintada e bandeira xadrez
	for k in 12:
		_box(Vector3(1.0, 0.02, 1.0), c + Vector3(-5.5 + k, 0.1, 0), M.plain(Color(0.05, 0.05, 0.05) if k % 2 == 0 else Color(0.95, 0.95, 0.95), 0.6), false)
	_box(Vector3(0.15, 5.0, 0.15), c + Vector3(-7.0, 2.5, 0), M.plain(Color(0.3, 0.3, 0.32), 0.4), true)
	var lb := Label3D.new()
	lb.text = "RACHA · PONTO DE ENCONTRO"
	lb.font_size = 90
	lb.pixel_size = 0.01
	lb.modulate = Color(1, 0.75, 0.1)
	lb.outline_size = 12
	lb.shaded = false
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.position = c + Vector3(0, 6.0, -19.0)
	add_child(lb)
	race_lot = {"giver": c + Vector3(0, 0.15, -10.0), "cars": [[c + Vector3(-18, 0.8, 14), PI], [c + Vector3(-12, 0.8, 14), PI], [c + Vector3(12, 0.8, 14), PI], [c + Vector3(18, 0.8, 14), PI], [c + Vector3(-18, 0.8, -14), 0.0]],
		"people": [[c + Vector3(-15, 0.1, 9), 0.6], [c + Vector3(-14, 0.1, 10.2), PI + 0.6], [c + Vector3(6, 0.1, 9), -0.4], [c + Vector3(7.2, 0.1, 9.8), PI - 0.4], [c + Vector3(16, 0.1, 9), 0.2], [c + Vector3(-8, 0.1, -9), 1.4], [c + Vector3(-6.8, 0.1, -8.6), -1.7]],
		"rent": c + Vector3(3.0, 0.8, -4.0)}

# ---------------------------------------------------------------- utilidades com rotação
func _boxr(size: Vector3, xf: Transform3D, mat: Material, collide := true) -> void:
	_batch_arrays(MCPU.box(size), xf, mat)
	if collide:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.transform = xf
		body.add_child(cs)

## caixa em coordenadas locais de uma "base" (origem + giro em y)
func _lb(base: Transform3D, size: Vector3, lp: Vector3, mat: Material, collide := true) -> void:
	_boxr(size, base * Transform3D(Basis(), lp), mat, collide)

## telhado de duas águas (duas placas inclinadas) em coordenadas locais
func _roof(base: Transform3D, w: float, d: float, y: float, mat: Material, pitch := 0.5, gable_mat: Material = null) -> void:
	var half := d * 0.5 / cos(pitch) + 0.4
	for sg in [-1.0, 1.0]:
		var b := Basis(Vector3.RIGHT, sg * pitch)
		var lp := Vector3(0, y + sin(pitch) * d * 0.25, sg * d * 0.25)
		_boxr(Vector3(w + 0.8, 0.18, half), base * Transform3D(b, lp), mat, true)
	# oitões: um prisma triangular de verdade embaixo das águas (antes eram 3 degraus que
	# saíam para fora do telhado)
	var gh := tan(pitch) * d * 0.5
	var pm := PrismMesh.new()
	pm.size = Vector3(d, gh, w)
	# mesma inclinação das águas, logo abaixo delas (a placa do telhado tem 0,18 de espessura)
	var yb := y + (sin(pitch) - tan(pitch)) * d * 0.25 - 0.12
	_batch_add(pm, base * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, yb + gh * 0.5, 0)), gable_mat if gable_mat else mat)

# ---------------------------------------------------------------- casas (rua só de casas)
const HOUSE_COLS := [Color(0.92, 0.86, 0.72), Color(0.75, 0.82, 0.88), Color(0.9, 0.75, 0.7), Color(0.8, 0.88, 0.75), Color(0.95, 0.93, 0.88), Color(0.85, 0.7, 0.5)]
func _houses_block(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	_box(Vector3(inner, 0.05, inner), Vector3(cx, 0.17, cz), M.grass(), false)
	for a in 2:
		for b in 2:
			var lc := Vector3(cx + (a - 0.5) * h, 0.15, cz + (b - 0.5) * h)
			var yaw := 0.0 if b == 1 else PI          # frente para a rua mais próxima (norte/sul)
			_house(Transform3D(Basis(Vector3.UP, yaw), lc), h, rng.randf() < 0.3)

## casa decorativa num lote quadrado de lado 'L' (frente = +z local)
func _house(base: Transform3D, L: float, pool: bool) -> void:
	var wallm := M.plain(HOUSE_COLS[rng.randi() % HOUSE_COLS.size()], 0.85)
	var roofm := M.plain([Color(0.55, 0.22, 0.15), Color(0.3, 0.3, 0.33), Color(0.45, 0.3, 0.2)][rng.randi() % 3], 0.7)
	var w := rng.randf_range(8.0, 11.0)
	var d := rng.randf_range(7.0, 8.5)
	var H := 3.0
	var hz := -1.5
	_lb(base, Vector3(w, H, d), Vector3(0, H * 0.5 + 0.02, hz), wallm, true)
	_roof(base, w, d, H + 0.05, roofm, 0.5, wallm)
	occ_box(base, Vector3(w, H, d), Vector3(0, H * 0.5 + 0.02, hz))
	# planta da casa para o minimapa/mapa (4 cantos no mundo)
	var corners := PackedVector2Array()
	for cc in [Vector3(-w * 0.5, 0, hz - d * 0.5), Vector3(w * 0.5, 0, hz - d * 0.5), Vector3(w * 0.5, 0, hz + d * 0.5), Vector3(-w * 0.5, 0, hz + d * 0.5)]:
		var wp: Vector3 = base * cc
		corners.append(Vector2(wp.x, wp.z))
	map_houses.append(corners)
	# porta, janelas, degrau e chaminé
	_lb(base, Vector3(1.1, 2.1, 0.08), Vector3(-w * 0.2, 1.07, hz + d * 0.5 + 0.03), M.wood(), false)
	for x in [w * 0.15, w * 0.35, -w * 0.4]:
		_lb(base, Vector3(1.2, 1.0, 0.07), Vector3(x, 1.6, hz + d * 0.5 + 0.03), M.plain(Color(0.2, 0.3, 0.38), 0.05, 0.6), false)
		_lb(base, Vector3(1.4, 0.12, 0.15), Vector3(x, 1.03, hz + d * 0.5 + 0.07), M.plain(Color(0.95, 0.95, 0.95), 0.6), false)
	_lb(base, Vector3(1.6, 0.18, 1.0), Vector3(-w * 0.2, 0.09, hz + d * 0.5 + 0.5), M.concrete(Color(0.7, 0.7, 0.7)), false)
	_lb(base, Vector3(0.7, 1.6, 0.7), Vector3(w * 0.3, H + 1.9, hz - d * 0.15), M.plain(Color(0.45, 0.25, 0.18), 0.8), false)
	# cerca baixa com portão na frente
	var half := L * 0.5 - (1.8 if L > 20.0 else 0.6)     # ruas de casas: cerca recuada (calçada na frente)
	var fence := M.plain(Color(0.95, 0.95, 0.95), 0.6)
	_lb(base, Vector3(0.12, 0.9, 2.0 * half), Vector3(-half, 0.45, 0), fence, true)
	_lb(base, Vector3(0.12, 0.9, 2.0 * half), Vector3(half, 0.45, 0), fence, true)
	_lb(base, Vector3(2.0 * half, 0.9, 0.12), Vector3(0, 0.45, -half), fence, true)
	_lb(base, Vector3(half - 2.0, 0.9, 0.12), Vector3(-(half + 2.0) * 0.5 - 0.0, 0.45, half), fence, true)
	_lb(base, Vector3(half - 2.0, 0.9, 0.12), Vector3((half + 2.0) * 0.5, 0.45, half), fence, true)
	_lb(base, Vector3(2.4, 0.04, half - hz - d * 0.5), Vector3(-w * 0.2, 0.06, (half + hz + d * 0.5) * 0.5), M.concrete(Color(0.65, 0.63, 0.6)), false)
	if pool:
		_lb(base, Vector3(4.0, 0.08, 2.4), Vector3(w * 0.25, 0.08, -half + 2.0), M.plain(Color(0.2, 0.6, 0.85), 0.05, 0.2), false)
		_lb(base, Vector3(4.6, 0.12, 3.0), Vector3(w * 0.25, 0.04, -half + 2.0), M.concrete(Color(0.85, 0.85, 0.82)), false)
	# carro na garagem aberta ao lado (vaga)
	_house_spots.append(base * Vector3(w * 0.5 + 2.2, 0.6, hz + 1.0))

var _house_spots: Array = []      # vagas ao lado das casas (o main estaciona carros/bikes ali)

# ---------------------------------------------------------------- obras
var work_spots: Array = []     # [posição, yaw, roupa] — operários da obra
func _construction(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	work_spots.append([Vector3(cx + 6.0, 0.25, cz - h + 3.0), 0.4, "worker"])
	work_spots.append([Vector3(cx - 8.0, 0.25, cz - h + 5.0), 2.6, "worker"])
	work_spots.append([Vector3(cx + 2.0, 0.25, cz - h - 1.5), PI, "guard"])
	var dirt := M.plain(Color(0.45, 0.36, 0.26), 0.95)
	var conc := M.concrete(Color(0.68, 0.68, 0.66))
	var steel := M.plain(Color(0.85, 0.6, 0.1), 0.5, 0.6)
	var fence := M.plain(Color(0.9, 0.85, 0.2), 0.7)
	_box(Vector3(inner, 0.06, inner), Vector3(cx, 0.18, cz), dirt, false)
	# tapume com portão (sul)
	_box(Vector3(inner, 2.2, 0.15), Vector3(cx, 1.25, cz + h), fence, true)
	_box(Vector3(0.15, 2.2, inner), Vector3(cx - h, 1.25, cz), fence, true)
	_box(Vector3(0.15, 2.2, inner), Vector3(cx + h, 1.25, cz), fence, true)
	_box(Vector3(h - 4.0, 2.2, 0.15), Vector3(cx - h * 0.5 - 2.0, 1.25, cz - h), fence, true)
	_box(Vector3(h - 4.0, 2.2, 0.15), Vector3(cx + h * 0.5 + 2.0, 1.25, cz - h), fence, true)
	# esqueleto de concreto: 5 lajes + pilares (dá para escalar pelos andaimes)
	var bw := 22.0
	var bd := 16.0
	var bc := Vector3(cx - 4.0, 0, cz + 6.0)
	for f in 5:
		var y := 0.2 + f * 3.6
		if f > 0:
			_box(Vector3(bw, 0.35, bd), bc + Vector3(0, y, 0), conc, true)
		if f < 4:
			for ix in 4:
				for iz in 3:
					_box(Vector3(0.45, 3.6, 0.45), bc + Vector3(-bw * 0.5 + 0.5 + ix * (bw - 1.0) / 3.0, y + 1.8, -bd * 0.5 + 0.5 + iz * (bd - 1.0) / 2.0), conc, true)
	# andaime na frente com degraus (subida)
	for f in 4:
		_box(Vector3(bw, 0.1, 1.2), bc + Vector3(0, 3.6 + f * 3.6 - 0.1, -bd * 0.5 - 0.8), M.wood(), true)
		for k in 6:
			_box(Vector3(0.6, 0.15, 1.0), bc + Vector3(bw * 0.5 - 1.0 - k * 0.6, 0.6 + f * 3.6 + k * 0.6, -bd * 0.5 - 2.2), M.wood(), true)
		for ix in 6:
			_box(Vector3(0.06, 3.6, 0.06), bc + Vector3(-bw * 0.5 + ix * bw / 5.0, 1.8 + f * 3.6, -bd * 0.5 - 1.4), steel, false)
	# guindaste
	var gc := Vector3(cx + 13.0, 0, cz - 10.0)
	_box(Vector3(2.0, 1.0, 2.0), gc + Vector3(0, 0.5, 0), conc, true)
	_box(Vector3(1.3, 34.0, 1.3), gc + Vector3(0, 17.5, 0), steel, true)
	_box(Vector3(28.0, 1.0, 1.0), gc + Vector3(-8.0, 34.5, 0), steel, false)
	_box(Vector3(3.0, 2.0, 2.0), gc + Vector3(5.0, 33.5, 0), conc, false)
	_box(Vector3(2.2, 2.0, 2.0), gc + Vector3(0, 33.0, 0), M.plain(Color(0.25, 0.3, 0.35), 0.4), false)
	_box(Vector3(0.05, 18.0, 0.05), gc + Vector3(-18.0, 25.0, 0), M.plain(Color(0.1, 0.1, 0.1), 0.5), false)
	_box(Vector3(2.5, 1.0, 1.2), gc + Vector3(-18.0, 15.5, 0), M.plain(Color(0.55, 0.3, 0.15), 0.8), false)
	# pilhas de material, tubos e caçamba
	for k in 4:
		_box(Vector3(2.4, 0.8, 1.2), Vector3(cx - 15.0, 0.6 + k * 0.8, cz - 14.0), M.plain(Color(0.7, 0.3, 0.2), 0.9), true)
	for k in 5:
		_box(Vector3(6.0, 0.4, 0.4), Vector3(cx + 2.0, 0.4 + (k % 3) * 0.4, cz - 15.0 + k * 0.45), M.plain(Color(0.4, 0.42, 0.45), 0.4, 0.8), true)
	_box(Vector3(5.0, 1.6, 2.4), Vector3(cx + 14.0, 0.95, cz + 14.0), M.plain(Color(0.9, 0.5, 0.1), 0.6), true)
	_house_spots.append(Vector3(cx - 8.0, 0.6, cz - 13.0))

# ---------------------------------------------------------------- galpões e contêineres
func _warehouses(cx: float, cz: float, inner: float) -> void:
	var h := inner * 0.5
	if absf(cx - _center(0)) < 5.0 and gas.is_empty():
		rng.randf()
		for k in 6:
			rng.randi()
		_gas_station(cx, cz, inner)
		return
	if absf(cx - _center(4)) < 5.0 and sports.is_empty():
		rng.randf()
		for k in 6:
			rng.randi()
		_sports(cx, cz, inner)
		return
	if absf(cx) < 5.0 and club.is_empty():
		# boate: gasta os mesmos 7 sorteios do galpão comum (o resto do mapa não muda)
		rng.randf()
		for k in 6:
			rng.randi()
		_club(cx, cz, inner)
		return
	if cx > 150.0 and not estates.has("garage"):
		# galpão-garagem à venda: gasta os mesmos 7 sorteios do galpão comum (o resto do mapa não muda)
		rng.randf()
		for k in 6:
			rng.randi()
		_garage_lot(cx, cz, inner)
		return
	_box(Vector3(inner, 0.06, inner), Vector3(cx, 0.18, cz), M.concrete(Color(0.45, 0.45, 0.46)), false)
	var shed := M.plain(Color.from_hsv(rng.randf_range(0.0, 0.7), 0.25, 0.6), 0.7, 0.3)
	_box(Vector3(inner - 4.0, 8.0, h), Vector3(cx, 4.2, cz + h * 0.5), shed, true)
	_box(Vector3(inner - 3.0, 0.5, h + 1.0), Vector3(cx, 8.45, cz + h * 0.5), M.plain(Color(0.3, 0.3, 0.32), 0.5, 0.6), true)
	for k in 3:
		_box(Vector3(5.0, 5.0, 0.12), Vector3(cx - 12.0 + k * 12.0, 2.7, cz - 0.05), M.plain(Color(0.35, 0.37, 0.4), 0.4, 0.7), false)
	var ccols := [Color(0.75, 0.15, 0.1), Color(0.1, 0.35, 0.65), Color(0.2, 0.55, 0.25), Color(0.85, 0.6, 0.1), Color(0.5, 0.5, 0.52)]
	for k in 6:
		var lvl := k / 3
		_box(Vector3(6.0, 2.6, 2.45), Vector3(cx - 12.0 + (k % 3) * 7.0, 1.5 + lvl * 2.6, cz - h + 5.0 + lvl * 0.3), M.plain(ccols[rng.randi() % ccols.size()], 0.6, 0.3), true)
	_house_spots.append(Vector3(cx + 12.0, 0.6, cz - h + 6.0))

# ---------------------------------------------------------------- esconderijo das gangues
## Complexo murado com portão (frente = +z local), pátio com sacos de areia/barris/contêiner e um
## bunker de concreto: sala da frente (drogas na mesa, caixas de armas) e cofre na sala dos fundos.
## Pontos para o gangs.gd: cofre, drogas, armas, esconderijos da senha, postos dos guardas, portão.
var gang_hq := {}
func _gang_hq(cx: float, cz: float, inner: float, g: String, yaw: float) -> void:
	var base := Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0.15, cz))
	var h := inner * 0.5
	var gcol: Color = Color(0.15, 0.75, 0.3) if g == "g" else Color(0.95, 0.35, 0.7)
	var wallm := M.concrete(Color(0.55, 0.54, 0.52))
	var dark := M.concrete(Color(0.38, 0.38, 0.4))
	var stripe := M.plain(gcol.darkened(0.15), 0.8)
	var steel := M.plain(Color(0.3, 0.31, 0.33), 0.45, 0.7)
	_lb(base, Vector3(inner, 0.06, inner), Vector3(0, 0.03, 0), M.concrete(Color(0.42, 0.42, 0.43)), false)
	# muro de 2,8 m com portão de 7 m na frente, faixa na cor da gangue e arame no topo
	var WH := 2.8
	_lb(base, Vector3(inner, WH, 0.3), Vector3(0, WH * 0.5, -h), wallm, true)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(0.3, WH, inner), Vector3(sx * h, WH * 0.5, 0), wallm, true)
		if sx < 0.0:
			_lb(base, Vector3(h - 3.5, WH, 0.3), Vector3(sx * (h + 3.5) * 0.5, WH * 0.5, h), wallm, true)
		else:
			# do lado direito a frente tem a entrada da viela (x de h−5 a h)
			_lb(base, Vector3(h - 8.5, WH, 0.3), Vector3((3.5 + h - 5.0) * 0.5, WH * 0.5, h), wallm, true)
		_lb(base, Vector3(0.6, WH + 0.6, 0.6), Vector3(sx * 3.8, (WH + 0.6) * 0.5, h), dark, true)
	# viela (canto da frente, lado direito): corredor de 5 m entre o muro de fora e um muro interno,
	# fechado no fundo; lixeiras, caixotes, grafite e luz fraca. É ali que a gangue passa os serviços.
	var al_h := 4.2
	_lb(base, Vector3(0.3, al_h, 14.0), Vector3(h - 5.0, al_h * 0.5, h - 7.0), dark, true)
	_lb(base, Vector3(5.0, al_h, 0.3), Vector3(h - 2.5, al_h * 0.5, h - 14.0), dark, true)
	_lb(base, Vector3(0.3, al_h - WH, 14.0), Vector3(h, WH + (al_h - WH) * 0.5, h - 7.0), dark, true)
	_lb(base, Vector3(5.0, 0.05, 14.0), Vector3(h - 2.5, 0.06, h - 7.0), M.plain(Color(0.2, 0.19, 0.18), 0.95), false)
	_lb(base, Vector3(1.6, 1.2, 1.0), Vector3(h - 1.0, 0.6, h - 12.5), M.plain(Color(0.15, 0.35, 0.18), 0.6, 0.3), true)
	_lb(base, Vector3(1.2, 0.8, 1.2), Vector3(h - 4.0, 0.4, h - 11.0), M.wood(), true)
	_lb(base, Vector3(0.05, 1.8, 4.0), Vector3(h - 4.83, 1.6, h - 8.0), M.emissive(gcol, 0.5), false)
	_lb(base, Vector3(0.05, 1.2, 3.0), Vector3(h - 0.18, 1.5, h - 5.0), M.emissive(gcol.lightened(0.3), 0.4), false)
	_lb(base, Vector3(0.4, 0.1, 0.4), Vector3(h - 2.5, al_h - 0.2, h - 9.0), M.emissive(Color(1.0, 0.75, 0.4), 1.5), false)
	for side in [[Vector3(inner, 0.35, 0.34), Vector3(0, 1.6, -h)], [Vector3(0.34, 0.35, inner), Vector3(-h, 1.6, 0)], [Vector3(0.34, 0.35, inner), Vector3(h, 1.6, 0)]]:
		_lb(base, side[0], side[1], stripe, false)
		_lb(base, side[0] * Vector3(1, 0.3, 1), side[1] + Vector3(0, WH - 1.45, 0), M.plain(Color(0.12, 0.12, 0.12), 0.5, 0.5), false)
	# bunker
	var bw := 15.0
	var bd := 11.0
	var bz := -5.0
	var H := 3.6
	var t := 0.35
	var fz := bz + bd * 0.5        # parede da frente
	var kz := bz - bd * 0.5        # parede do fundo
	var dx := -3.0                 # porta da frente
	_lb(base, Vector3(bw, H, t), Vector3(0, H * 0.5, kz), dark, true)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(t, H, bd), Vector3(sx * bw * 0.5, H * 0.5, bz), dark, true)
	_lb(base, Vector3(dx - 0.9 + bw * 0.5, H, t), Vector3((-bw * 0.5 + dx - 0.9) * 0.5, H * 0.5, fz), dark, true)
	_lb(base, Vector3(bw * 0.5 - dx - 0.9, H, t), Vector3((bw * 0.5 + dx + 0.9) * 0.5, H * 0.5, fz), dark, true)
	_lb(base, Vector3(1.8, H - 2.3, t), Vector3(dx, H - (H - 2.3) * 0.5, fz), dark, true)
	_lb(base, Vector3(bw + 0.6, 0.3, bd + 0.6), Vector3(0, H + 0.15, bz), dark, true)
	_lb(base, Vector3(bw - 0.2, 0.05, bd - 0.2), Vector3(0, 0.08, bz), M.plain(Color(0.3, 0.28, 0.26), 0.9), false)
	# batente de aço, fendas de janela gradeadas, faixa e grafite
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(0.12, 2.3, 0.45), Vector3(dx + sx * 0.95, 1.15, fz), steel, false)
	for wx in [-6.0, 1.0, 4.5]:
		_lb(base, Vector3(1.6, 0.35, 0.4), Vector3(wx, 2.4, fz), M.plain(Color(0.05, 0.05, 0.06), 0.4), false)
	_lb(base, Vector3(bw + 0.1, 0.4, bd + 0.1), Vector3(0, H - 0.4, bz), stripe, false)
	_lb(base, Vector3(0.05, 1.6, 4.0), Vector3(bw * 0.5 + 0.2, 1.4, bz - 1.0), M.emissive(gcol, 0.4), false)
	# divisória: sala da frente × sala do cofre (passagem em x = +4)
	_lb(base, Vector3(10.7, H, 0.25), Vector3(-2.15, H * 0.5, bz), dark, true)
	_lb(base, Vector3(2.7, H, 0.25), Vector3(6.15, H * 0.5, bz), dark, true)
	_lb(base, Vector3(1.6, H - 2.3, 0.25), Vector3(4.0, H - (H - 2.3) * 0.5, bz), dark, true)
	# sala da frente: mesa (drogas), sofá, TV, lâmpadas; sala do cofre: prateleiras e lâmpada
	_lb(base, Vector3(2.6, 0.08, 1.2), Vector3(-4.5, 0.9, -2.4), M.wood(), true)
	for lx in [-5.6, -3.4]:
		for lz in [-2.9, -1.9]:
			_lb(base, Vector3(0.08, 0.86, 0.08), Vector3(lx, 0.43, lz), steel, false)
	_lb(base, Vector3(3.0, 0.5, 0.9), Vector3(1.0, 0.3, -4.2), M.plain(Color(0.3, 0.12, 0.1), 0.9), true)
	_lb(base, Vector3(3.0, 0.5, 0.25), Vector3(1.0, 0.75, -4.6), M.plain(Color(0.3, 0.12, 0.1), 0.9), false)
	_lb(base, Vector3(1.4, 0.8, 0.08), Vector3(1.0, 1.4, 0.25), M.plain(Color(0.02, 0.02, 0.03), 0.2, 0.5), false)
	for lp in [Vector3(-3.0, H - 0.1, -2.5), Vector3(3.0, H - 0.1, -2.5), Vector3(0.0, H - 0.1, -8.0)]:
		_lb(base, Vector3(0.5, 0.06, 0.5), lp, M.emissive(Color(1.0, 0.85, 0.6), 1.5), false)
	for k in 3:
		_lb(base, Vector3(0.5, 0.06, 2.6), Vector3(-6.9, 0.6 + k * 0.7, -8.2), steel, false)
		_lb(base, Vector3(0.4, 0.2, 2.2), Vector3(-6.9, 0.73 + k * 0.7, -8.2), M.plain(Color(0.35, 0.55, 0.3), 0.8), false)
	_lb(base, Vector3(0.06, 2.2, 2.6), Vector3(-7.15, 1.1, -8.2), steel, true)
	# pátio: sacos de areia no portão, barris, contêiner, pilha de caixas (sobe no telhado)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(3.0, 1.0, 0.8), Vector3(sx * 6.5, 0.5, h - 4.0), M.plain(Color(0.6, 0.53, 0.38), 0.95), true)
	for bp in [Vector3(-12.0, 0, 6.0), Vector3(-11.2, 0, 6.6), Vector3(13.0, 0, -15.5), Vector3(12.0, 0, -16.2)]:
		_lb(base, Vector3(0.7, 1.0, 0.7), bp + Vector3(0, 0.5, 0), M.plain(Color(0.2, 0.3, 0.5) if g == "g" else Color(0.6, 0.2, 0.15), 0.6, 0.3), true)
	_lb(base, Vector3(6.0, 2.6, 2.45), Vector3(-14.0, 1.3, 12.0), M.plain(gcol.darkened(0.45), 0.6, 0.3), true)
	_lb(base, Vector3(1.4, 1.2, 1.4), Vector3(8.4, 0.6, -8.5), M.wood(), true)
	_lb(base, Vector3(1.4, 2.4, 1.4), Vector3(8.4, 1.2, -9.9), M.wood(), true)
	_lb(base, Vector3(2.4, 1.2, 2.2), Vector3(14.0, 0.6, 14.0), M.plain(Color(0.25, 0.4, 0.3), 0.7, 0.3), true)
	# planta para o minimapa
	var corners := PackedVector2Array()
	for cc in [Vector3(-bw * 0.5, 0, kz), Vector3(bw * 0.5, 0, kz), Vector3(bw * 0.5, 0, fz), Vector3(-bw * 0.5, 0, fz)]:
		var wp: Vector3 = base * cc
		corners.append(Vector2(wp.x, wp.z))
	map_houses.append(corners)
	var fwd: Vector3 = base.basis * Vector3(0, 0, 1)
	gang_hq[g] = {
		"c": Vector3(cx, 0, cz),
		"yaw": yaw,
		"safe": base * Vector3(0, 0.0, kz + 0.95),
		"drugs": base * Vector3(-4.5, 0.94, -2.4),
		"guns": base * Vector3(4.6, 0.0, -1.2),
		"door": base * Vector3(dx, 0.0, fz + 1.2),
		"inside": [base * Vector3(-1.5, 0, -1.5), base * Vector3(5.5, 0, -3.0), base * Vector3(-3.0, 0, -8.0), base * Vector3(3.0, 0, -8.5)],
		"yard": [base * Vector3(-5.0, 0, h - 5.5), base * Vector3(5.0, 0, h - 5.5), base * Vector3(-12.0, 0, 2.0), base * Vector3(12.0, 0, 3.0), base * Vector3(-13.0, 0, -14.0), base * Vector3(13.0, 0, -12.0), base * Vector3(0.0, 0, 6.0)],
		"roof": base * Vector3(4.0, H + 0.3, -7.0),
		"gate_out": base * Vector3(0, 0, h + 9.0),
		"fwd": fwd,
		"notes": [base * Vector3(-14.0, 2.62, 12.0), base * Vector3(5.5, H + 0.32, -9.5), base * Vector3(0.0, 0.0, kz - 1.0), base * Vector3(14.6, 0.0, 15.6), base * Vector3(-16.5, 0.0, -17.0)],
		"cars": [[base * Vector3(10.0, 0.7, 8.0), yaw + PI * 0.5], [base * Vector3(-8.0, 0.7, -17.5), yaw + PI * 0.5]],
		"alley": base * Vector3(h - 2.5, 0.0, h - 2.0),
		"alley_men": [base * Vector3(h - 2.0, 0.0, h - 8.0), base * Vector3(h - 3.2, 0.0, h - 9.2)],
		"alley_yaw": yaw,
	}

## Lote 54: esconderijo compacto (cabe num quarteirão da Vila do Farol). Mesmo contrato de `_gang_hq`
## (cofre, drogas, armas, postos dentro/pátio/telhado, bilhetes, carros, "viela" = esquina do portão).
## Sem sorteio: não muda o mapa. Frente (portão) virada para local +z.
func _gang_den(cx: float, cz: float, g: String, yaw: float, spots: Array) -> void:
	var base := Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0.15, cz))
	var h := 14.0
	var gcol: Color = Color(0.15, 0.75, 0.3) if g == "g" else Color(0.95, 0.35, 0.7)
	var wallm := M.plaster(Color(0.62, 0.6, 0.55))
	var dark := M.brick()
	var stripe := M.plain(gcol.darkened(0.15), 0.8)
	var steel := M.plain(Color(0.3, 0.31, 0.33), 0.45, 0.7)
	var zinc := M.zinc(Color(0.55, 0.56, 0.58))
	_lb(base, Vector3(h * 2.0, 0.06, h * 2.0), Vector3(0, 0.03, 0), M.plain(Color(0.4, 0.37, 0.32), 0.95), false)
	# muro de tijolo de 2,8 m com portão de 6 m na frente, faixa na cor da gangue
	var WH := 2.8
	_lb(base, Vector3(h * 2.0, WH, 0.3), Vector3(0, WH * 0.5, -h), wallm, true)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(0.3, WH, h * 2.0), Vector3(sx * h, WH * 0.5, 0), wallm, true)
		_lb(base, Vector3(h - 3.0, WH, 0.3), Vector3(sx * (h + 3.0) * 0.5, WH * 0.5, h), wallm, true)
		_lb(base, Vector3(0.6, WH + 0.5, 0.6), Vector3(sx * 3.2, (WH + 0.5) * 0.5, h), dark, true)
	for side in [[Vector3(h * 2.0, 0.35, 0.34), Vector3(0, 1.5, -h)], [Vector3(0.34, 0.35, h * 2.0), Vector3(-h, 1.5, 0)], [Vector3(0.34, 0.35, h * 2.0), Vector3(h, 1.5, 0)]]:
		_lb(base, side[0], side[1], stripe, false)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(h - 3.0, 0.35, 0.34), Vector3(sx * (h + 3.0) * 0.5, 1.5, h), stripe, false)
	# grafite na frente do muro (na rua)
	_lb(base, Vector3(4.0, 1.4, 0.05), Vector3(-8.5, 1.3, h + 0.17), M.emissive(gcol, 0.45), false)
	_lb(base, Vector3(3.0, 1.0, 0.05), Vector3(8.0, 1.5, h + 0.17), M.emissive(gcol.lightened(0.3), 0.35), false)
	# barracão de tijolo (bunker): sala da frente (drogas) e sala do cofre no fundo
	var bw := 11.0
	var bd := 8.0
	var bz := -9.0
	var H := 3.2
	var t := 0.3
	var fz := bz + bd * 0.5
	var kz := bz - bd * 0.5
	var dx := -2.5
	_lb(base, Vector3(bw, H, t), Vector3(0, H * 0.5, kz), dark, true)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(t, H, bd), Vector3(sx * bw * 0.5, H * 0.5, bz), dark, true)
	_lb(base, Vector3(dx - 0.9 + bw * 0.5, H, t), Vector3((-bw * 0.5 + dx - 0.9) * 0.5, H * 0.5, fz), dark, true)
	_lb(base, Vector3(bw * 0.5 - dx - 0.9, H, t), Vector3((bw * 0.5 + dx + 0.9) * 0.5, H * 0.5, fz), dark, true)
	_lb(base, Vector3(1.8, H - 2.3, t), Vector3(dx, H - (H - 2.3) * 0.5, fz), dark, true)
	_lb(base, Vector3(bw + 0.8, 0.12, bd + 0.8), Vector3(0, H + 0.06, bz), zinc, true)
	_lb(base, Vector3(bw - 0.2, 0.05, bd - 0.2), Vector3(0, 0.08, bz), M.plain(Color(0.3, 0.28, 0.26), 0.9), false)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(0.12, 2.3, 0.4), Vector3(dx + sx * 0.95, 1.15, fz), steel, false)
	for wx in [-4.2, 1.5, 4.0]:
		_lb(base, Vector3(1.2, 0.35, 0.36), Vector3(wx, 2.3, fz), M.plain(Color(0.05, 0.05, 0.06), 0.4), false)
	_lb(base, Vector3(bw + 0.05, 0.35, bd + 0.05), Vector3(0, H - 0.35, bz), stripe, false)
	# divisória com passagem (x = +3)
	_lb(base, Vector3(7.6, H, 0.25), Vector3(-1.7, H * 0.5, bz), dark, true)
	_lb(base, Vector3(1.6, H, 0.25), Vector3(4.7, H * 0.5, bz), dark, true)
	_lb(base, Vector3(1.6, H - 2.3, 0.25), Vector3(3.1, H - (H - 2.3) * 0.5, bz), dark, true)
	# sala da frente: mesa com drogas, sofá velho, TV; fundo: prateleiras
	_lb(base, Vector3(2.2, 0.08, 1.0), Vector3(-3.0, 0.9, -6.6), M.wood(), true)
	for lx in [-3.9, -2.1]:
		for lz in [-7.0, -6.2]:
			_lb(base, Vector3(0.08, 0.86, 0.08), Vector3(lx, 0.43, lz), steel, false)
	_lb(base, Vector3(2.6, 0.5, 0.8), Vector3(1.5, 0.3, -7.8), M.plain(Color(0.3, 0.12, 0.1), 0.9), true)
	_lb(base, Vector3(1.2, 0.7, 0.08), Vector3(1.5, 1.4, -5.3), M.plain(Color(0.02, 0.02, 0.03), 0.2, 0.5), false)
	for lp in [Vector3(-2.0, H - 0.1, -7.0), Vector3(0.0, H - 0.1, -11.0)]:
		_lb(base, Vector3(0.4, 0.06, 0.4), lp, M.emissive(Color(1.0, 0.85, 0.6), 1.5), false)
	for k in 3:
		_lb(base, Vector3(0.5, 0.06, 2.4), Vector3(-5.0, 0.6 + k * 0.7, -11.0), steel, false)
		_lb(base, Vector3(0.4, 0.2, 2.0), Vector3(-5.0, 0.73 + k * 0.7, -11.0), M.plain(Color(0.35, 0.55, 0.3), 0.8), false)
	# pátio: sacos de areia no portão, barris, contêiner, caixas (sobem no telhado do barracão)
	for sx in [-1.0, 1.0]:
		_lb(base, Vector3(2.6, 1.0, 0.8), Vector3(sx * 5.5, 0.5, h - 3.5), M.plain(Color(0.6, 0.53, 0.38), 0.95), true)
	for bp in [Vector3(-11.5, 0, 4.0), Vector3(-10.8, 0, 4.6), Vector3(11.5, 0, -12.0), Vector3(10.8, 0, -12.6)]:
		_lb(base, Vector3(0.7, 1.0, 0.7), bp + Vector3(0, 0.5, 0), M.plain(Color(0.2, 0.3, 0.5), 0.6, 0.3), true)
	_lb(base, Vector3(5.5, 2.6, 2.4), Vector3(-9.5, 1.3, 9.5), M.plain(gcol.darkened(0.45), 0.6, 0.3), true)
	_lb(base, Vector3(1.3, 1.1, 1.3), Vector3(7.0, 0.55, -6.0), M.wood(), true)
	_lb(base, Vector3(1.3, 2.2, 1.3), Vector3(6.4, 1.1, -7.3), M.wood(), true)
	# planta para o minimapa
	var corners := PackedVector2Array()
	for cc in [Vector3(-bw * 0.5, 0, kz), Vector3(bw * 0.5, 0, kz), Vector3(bw * 0.5, 0, fz), Vector3(-bw * 0.5, 0, fz)]:
		var wp: Vector3 = base * cc
		corners.append(Vector2(wp.x, wp.z))
	map_houses.append(corners)
	var fwd: Vector3 = base.basis * Vector3(0, 0, 1)
	gang_hq[g] = {
		"c": Vector3(cx, 0, cz),
		"yaw": yaw,
		"safe": base * Vector3(0, 0.0, kz + 0.95),
		"drugs": base * Vector3(-3.0, 0.94, -6.6),
		"guns": base * Vector3(3.6, 0.0, -6.4),
		"door": base * Vector3(dx, 0.0, fz + 1.2),
		"inside": [base * Vector3(-1.0, 0, -6.5), base * Vector3(3.5, 0, -6.8), base * Vector3(-3.0, 0, -11.0), base * Vector3(2.5, 0, -11.2)],
		"yard": [base * Vector3(-4.5, 0, h - 5.0), base * Vector3(4.5, 0, h - 5.0), base * Vector3(-10.5, 0, 1.0), base * Vector3(10.5, 0, 1.0), base * Vector3(-10.5, 0, -11.0), base * Vector3(10.5, 0, -9.0), base * Vector3(0.0, 0, 3.0)],
		"roof": base * Vector3(2.0, H + 0.3, -10.0),
		"gate_out": base * Vector3(0, 0, h + 6.0),
		"fwd": fwd,
		"notes": [base * Vector3(-9.5, 2.62, 9.5), base * Vector3(3.5, H + 0.2, -11.0), base * Vector3(0.0, 0.0, kz - 1.0), base * Vector3(12.6, 0.0, 12.6), base * Vector3(-12.6, 0.0, -12.6)],
		"cars": [[base * Vector3(8.5, 0.7, 6.5), yaw], [base * Vector3(-9.5, 0.7, -3.0), yaw]],
		"alley": base * Vector3(7.5, 0.0, h + 1.6),
		"alley_men": [base * Vector3(6.5, 0.0, h + 1.2), base * Vector3(8.6, 0.0, h + 1.3)],
		"alley_yaw": yaw + PI,
		"spots": spots,
	}

# ---------------------------------------------------------------- casa segura (casa de verdade)
## Casa térrea com porta que abre, sala (sofá, TV, rack), cozinha (geladeira, fogão, pia, mesa),
## banheiro (vaso, pia, box), quarto (cama, guarda-roupa, criado-mudo) e garagem ao lado.
var door_pivot: Node3D
func _safehouse(cx: float, cz: float, inner: float, downtown: float) -> void:
	var hh := inner * 0.5
	_building(Rect2(cx - hh, cz + 2.0, inner, hh - 2.0), downtown * 0.5)
	var fz := cz - hh + 3.0            # frente (sul)
	var x0 := cx - 10.0
	var x1 := cx + 4.0
	var bz := fz + 11.0
	var H := 3.0
	var wallm := M.plain(Color(0.92, 0.88, 0.8), 0.85)
	var inw := M.plain(Color(0.96, 0.95, 0.9), 0.9)
	var tile := M.plain(Color(0.85, 0.88, 0.9), 0.3)
	var roofm := M.plain(Color(0.55, 0.22, 0.15), 0.7)
	_box(Vector3(inner, 0.05, hh - 2.0), Vector3(cx, 0.17, cz - hh * 0.5 - 0.5), M.grass(), false)
	_box(Vector3(1.6, 0.06, 3.0), Vector3(cx - 3.0, 0.2, fz - 1.5), M.concrete(Color(0.7, 0.7, 0.68)), false)
	_box(Vector3(x1 - x0, 0.06, bz - fz), Vector3((x0 + x1) * 0.5, 0.2, (fz + bz) * 0.5), M.wood(), false)
	# paredes externas (porta de 1,2 m em x = cx−3,6..cx−2,4)
	var dx0 := cx - 3.6
	var dx1 := cx - 2.4
	_box(Vector3(dx0 - x0, H, 0.25), Vector3((x0 + dx0) * 0.5, H * 0.5 + 0.15, fz), wallm, true)
	_box(Vector3(x1 - dx1, H, 0.25), Vector3((dx1 + x1) * 0.5, H * 0.5 + 0.15, fz), wallm, true)
	_box(Vector3(dx1 - dx0, H - 2.2, 0.25), Vector3(cx - 3.0, H - 0.4 + 0.15, fz), wallm, true)
	_box(Vector3(x1 - x0, H, 0.25), Vector3((x0 + x1) * 0.5, H * 0.5 + 0.15, bz), wallm, true)
	_box(Vector3(0.25, H, bz - fz), Vector3(x0, H * 0.5 + 0.15, (fz + bz) * 0.5), wallm, true)
	_box(Vector3(0.25, H, bz - fz), Vector3(x1, H * 0.5 + 0.15, (fz + bz) * 0.5), wallm, true)
	# janelas
	for wx in [x0 + 2.0, x1 - 2.0]:
		_box(Vector3(1.4, 1.1, 0.06), Vector3(wx, 1.8, fz - 0.14), M.plain(Color(0.2, 0.3, 0.38), 0.05, 0.6), false)
		_box(Vector3(1.6, 0.1, 0.2), Vector3(wx, 1.2, fz - 0.16), M.plain(Color(0.95, 0.95, 0.95), 0.6), false)
	# telhado de duas águas
	_roof(Transform3D(Basis(), Vector3((x0 + x1) * 0.5, 0.15, (fz + bz) * 0.5)), x1 - x0, bz - fz, H, roofm, 0.45)
	_box(Vector3(x1 - x0 - 0.4, 0.12, bz - fz - 0.4), Vector3((x0 + x1) * 0.5, H + 0.12, (fz + bz) * 0.5), inw, true)    # forro com colisão: a câmera não sai pelo teto
	# paredes internas: sala (frente esq.), cozinha (fundo esq.), banheiro (fundo dir.), quarto (frente dir.)
	var mx := cx - 1.0          # divisória vertical
	var mz := fz + 5.5          # divisória horizontal
	_box(Vector3(0.15, H, 3.0), Vector3(mx, H * 0.5 + 0.15, fz + 1.5), inw, true)
	_box(Vector3(0.15, H, mz - fz - 4.2), Vector3(mx, H * 0.5 + 0.15, mz - (mz - fz - 4.2) * 0.5), inw, true)
	_box(Vector3(0.15, H, bz - mz), Vector3(mx, H * 0.5 + 0.15, (mz + bz) * 0.5), inw, true)
	_box(Vector3(mx - x0 - 2.0, H, 0.15), Vector3(x0 + (mx - x0 - 2.0) * 0.5, H * 0.5 + 0.15, mz), inw, true)
	_box(Vector3(x1 - mx - 1.8, H, 0.15), Vector3(x1 - (x1 - mx - 1.8) * 0.5, H * 0.5 + 0.15, mz), inw, true)
	_box(Vector3(0.15, H, bz - mz - 1.4), Vector3(x1 - 3.0, H * 0.5 + 0.15, (mz + 1.4 + bz) * 0.5), inw, true)   # porta do banheiro junto ao corredor
	# ---- sala: sofá em L, mesa de centro, rack com TV, tapete
	_box(Vector3(3.0, 0.45, 0.9), Vector3(x0 + 2.4, 0.4, mz - 0.7), M.plain(Color(0.25, 0.3, 0.5), 0.9), true)
	_box(Vector3(3.0, 0.5, 0.25), Vector3(x0 + 2.4, 0.85, mz - 0.25), M.plain(Color(0.25, 0.3, 0.5), 0.9), false)
	_box(Vector3(0.9, 0.45, 1.8), Vector3(x0 + 0.75, 0.4, mz - 2.0), M.plain(Color(0.25, 0.3, 0.5), 0.9), true)
	_box(Vector3(1.2, 0.08, 0.7), Vector3(x0 + 2.6, 0.5, mz - 2.3), M.wood(), false)
	_box(Vector3(2.8, 0.02, 2.0), Vector3(x0 + 2.6, 0.22, mz - 2.3), M.plain(Color(0.6, 0.25, 0.2), 1.0), false)
	_box(Vector3(2.2, 0.5, 0.45), Vector3(x0 + 2.6, 0.4, fz + 0.45), M.wood(), true)
	_box(Vector3(1.7, 1.0, 0.08), Vector3(x0 + 2.6, 1.25, fz + 0.4), M.plain(Color(0.02, 0.02, 0.03), 0.15, 0.6), false)
	_box(Vector3(1.55, 0.86, 0.02), Vector3(x0 + 2.6, 1.25, fz + 0.45), M.emissive(Color(0.25, 0.45, 0.7), 0.8), false)
	# ---- cozinha: geladeira, fogão com bocas, balcão com pia, armários, mesa e cadeiras
	_box(Vector3(0.8, 1.9, 0.7), Vector3(x0 + 0.6, 1.1, bz - 0.5), M.plain(Color(0.92, 0.93, 0.95), 0.3, 0.2), true)
	_box(Vector3(0.03, 0.5, 0.05), Vector3(x0 + 0.95, 1.4, bz - 0.86), M.plain(Color(0.6, 0.6, 0.62), 0.3, 0.8), false)
	_box(Vector3(0.75, 0.9, 0.65), Vector3(x0 + 1.6, 0.6, bz - 0.5), M.plain(Color(0.85, 0.85, 0.87), 0.3, 0.4), true)
	for bx in 2:
		for bz2 in 2:
			_box(Vector3(0.18, 0.02, 0.18), Vector3(x0 + 1.43 + bx * 0.34, 1.06, bz - 0.66 + bz2 * 0.3), M.plain(Color(0.08, 0.08, 0.08), 0.4), false)
	_box(Vector3(2.4, 0.9, 0.65), Vector3(x0 + 3.2, 0.6, bz - 0.5), M.plain(Color(0.55, 0.4, 0.28), 0.6), true)
	_box(Vector3(2.4, 0.05, 0.7), Vector3(x0 + 3.2, 1.07, bz - 0.5), M.plain(Color(0.2, 0.2, 0.22), 0.3), false)
	_box(Vector3(0.6, 0.04, 0.4), Vector3(x0 + 3.6, 1.08, bz - 0.5), M.plain(Color(0.7, 0.72, 0.75), 0.2, 0.9), false)
	_box(Vector3(3.4, 0.7, 0.35), Vector3(x0 + 2.5, 2.2, bz - 0.3), M.plain(Color(0.55, 0.4, 0.28), 0.6), false)
	_box(Vector3(1.4, 0.06, 0.9), Vector3(x0 + 2.6, 0.95, mz + 2.0), M.wood(), true)
	for k in 4:
		_box(Vector3(0.42, 0.06, 0.42), Vector3(x0 + 2.0 + (k % 2) * 1.2, 0.6, mz + 1.3 + float(k / 2) * 1.4), M.wood(), false)
	# ---- banheiro: vaso, pia com espelho, box de vidro com chuveiro, azulejo
	var bx0 := x1 - 3.0
	_box(Vector3(2.8, 0.06, bz - mz - 0.2), Vector3(bx0 + 1.5, 0.21, (mz + bz) * 0.5), tile, false)
	_box(Vector3(0.45, 0.45, 0.6), Vector3(bx0 + 0.5, 0.4, bz - 0.5), M.plain(Color(0.97, 0.97, 0.98), 0.15), true)
	_box(Vector3(0.45, 0.45, 0.15), Vector3(bx0 + 0.5, 0.85, bz - 0.2), M.plain(Color(0.97, 0.97, 0.98), 0.15), false)
	_box(Vector3(0.6, 0.15, 0.4), Vector3(bx0 + 1.4, 0.95, bz - 0.3), M.plain(Color(0.97, 0.97, 0.98), 0.15), false)
	_box(Vector3(0.6, 0.7, 0.03), Vector3(bx0 + 1.4, 1.6, bz - 0.12), M.plain(Color(0.7, 0.8, 0.85), 0.02, 1.0), false)
	var gl: StandardMaterial3D = M.plain(Color(0.7, 0.85, 0.95), 0.05, 0.3).duplicate()
	gl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gl.albedo_color.a = 0.3
	_box(Vector3(0.05, 2.0, 1.2), Vector3(x1 - 1.3, 1.15, mz + 0.8), gl, false)
	_box(Vector3(0.3, 0.06, 0.3), Vector3(x1 - 0.5, 2.3, mz + 0.8), M.plain(Color(0.7, 0.72, 0.75), 0.2, 0.9), false)
	# ---- quarto: cama de casal, guarda-roupa, criado-mudo com abajur
	var bed := Vector3(x1 - 2.2, 0.2, fz + 2.3)
	_box(Vector3(2.0, 0.45, 2.4), bed + Vector3(0, 0.28, 0), M.wood(), true)
	_box(Vector3(1.9, 0.2, 2.3), bed + Vector3(0, 0.6, 0), M.plain(Color(0.92, 0.92, 0.95), 0.9), false)
	_box(Vector3(1.9, 0.12, 0.5), bed + Vector3(0, 0.75, -0.9), M.plain(Color(0.95, 0.95, 0.97), 0.9), false)
	_box(Vector3(1.9, 0.22, 1.3), bed + Vector3(0, 0.68, 0.4), M.plain(Color(0.6, 0.15, 0.2), 0.9), false)
	_box(Vector3(2.1, 0.9, 0.12), bed + Vector3(0, 0.9, -1.2), M.wood(), false)
	_box(Vector3(0.5, 0.5, 0.5), bed + Vector3(-1.4, 0.45, -0.9), M.wood(), false)
	_box(Vector3(0.25, 0.3, 0.25), bed + Vector3(-1.4, 0.9, -0.9), M.emissive(Color(1.0, 0.85, 0.5), 1.5), false)
	_box(Vector3(1.8, 2.2, 0.6), Vector3(mx + 1.2, 1.25, mz - 0.45), M.plain(Color(0.45, 0.3, 0.2), 0.6), true)
	_box(Vector3(0.02, 2.0, 0.02), Vector3(mx + 1.2, 1.25, mz - 0.76), M.plain(Color(0.2, 0.15, 0.1), 0.6), false)
	# porta de entrada (abre sozinha quando o jogador chega perto)
	door_pivot = Node3D.new()
	door_pivot.position = Vector3(dx0, 0.15, fz)
	add_child(door_pivot)
	var dm := MeshInstance3D.new()
	var dbm := BoxMesh.new()
	dbm.size = Vector3(1.2, 2.2, 0.08)
	dm.mesh = dbm
	dm.position = Vector3(0.6, 1.1, 0)
	dm.material_override = M.plain(Color(0.4, 0.25, 0.15), 0.6)
	door_pivot.add_child(dm)
	var db := StaticBody3D.new()
	var dcs := CollisionShape3D.new()
	var dsh := BoxShape3D.new()
	dsh.size = Vector3(1.2, 2.2, 0.08)
	dcs.shape = dsh
	dcs.position = Vector3(0.6, 1.1, 0)
	db.add_child(dcs)
	door_pivot.add_child(db)
	# garagem ao lado (portão aberto para a rua)
	_box(Vector3(0.25, 3.0, 9.0), Vector3(x1 + 6.0, 1.65, fz + 4.5), wallm, true)
	_box(Vector3(6.0, 3.0, 0.25), Vector3(x1 + 3.0, 1.65, fz + 9.0), wallm, true)
	_box(Vector3(6.5, 0.3, 9.5), Vector3(x1 + 3.0, 3.2, fz + 4.5), roofm, true)
	_box(Vector3(6.0, 0.05, 9.0), Vector3(x1 + 3.0, 0.2, fz + 4.5), M.concrete(Color(0.5, 0.5, 0.5)), false)
	var li := OmniLight3D.new()
	li.omni_range = 10.0
	li.light_energy = 0.9
	li.position = Vector3((x0 + x1) * 0.5, H - 0.4, (fz + bz) * 0.5)
	li.add_to_group("lim_light")
	add_child(li)
	safehouse = {"spawn": Vector3(x0 + 2.4, 0.3, mz - 1.6), "bed": bed + Vector3(-1.4, 0.1, 0.6), "door": Vector3(cx - 3.0, 0.3, fz - 1.5), "garage": [Vector3(x1 + 3.0, 0.7, fz + 4.5), PI], "door_hinge": Vector3(dx0, 0.15, fz), "rect": [x0, x1, fz, bz, H]}

# ---------------------------------------------------------------- distritos fora da grade
## Norte: bairro residencial (2 ruas só de casas), morros com estrada de terra até um mirante.
## Sul: rua sob um viaduto (rua elevada com rampas), obra grande, galpões, casas e a ponte para a ilha.
## Ilha ao sul: estrada de terra, morro, casas de praia e o farol.
var extra_roads: Array = []      # [a, b, largura, cor] para o minimapa/mapa
var army_bridge: Array = []      # Lote 55: [cabeceira da ilha, cabeceira da base]
var hills: Array = []            # [centro (x,z), raio, altura]
const VILLAGE := preload("res://scripts/village.gd")
const LEISURE := preload("res://scripts/leisure.gd")
const MALL := preload("res://scripts/mall.gd")
var mall := {}                   # Lote 46: {entry, cars, people, rect, elev, jewel}
var leisure := {}                # Lote 35: {bowl, pen, arcade}
var village := {}                # Lote 34: vila do farol (clinic, police, lh)
var village_loops: Array = []    # índices em walk_loops das calçadas da vila

func hill_h(x: float, z: float) -> float:
	var h := 0.0
	for hl in hills:
		var d := Vector2(x, z).distance_to(hl[0])
		if d < hl[1]:
			# relevo irregular (cristas e vales) em cima da forma de sino
			var n := 1.0 + 0.16 * sin(x * 0.11 + z * 0.07) * cos(z * 0.09 - x * 0.03) + 0.09 * sin(x * 0.29 - z * 0.23)
			h = maxf(h, hl[2] * (cos(PI * d / hl[1]) + 1.0) * 0.5 * n)
	return h

func _road(a: Vector3, b: Vector3, w: float, dirt := false) -> void:
	# (Lote 35) as ruas só são desenhadas no fim (_roads_flush): cruzamentos com um piso só, sem faixa
	# tracejada por cima de outra rua e sem duas caixas no mesmo plano (piscavam = "uma em cima da outra")
	_rq.append([a, b, w, dirt])
	extra_roads.append([a, b, w, Color(0.42, 0.33, 0.22) if dirt else Color(0.16, 0.16, 0.18)])

var _rq: Array = []
## desenha todas as ruas extras: pista, cruzamentos (piso único acima das duas) e faixa tracejada
## que para antes de cada cruzamento (também onde a rua encontra a grade da cidade)
func _roads_flush() -> void:
	var ext := extent()
	var segs: Array = []
	for q in _rq:
		segs.append([Vector2(q[0].x, q[0].z), Vector2(q[1].x, q[1].z), float(q[2]), bool(q[3])])
	var juncs: Array = []       # [ponto, largura, yaw, terra]
	var _add_j := func(p: Vector2, w: float, yaw: float, dirt: bool) -> void:
		for j in juncs:
			if (j[0] as Vector2).distance_to(p) < 2.0:
				j[1] = maxf(j[1], w)
				j[3] = j[3] and dirt
				return
		juncs.append([p, w, yaw, dirt])
	for i in segs.size():
		var a1: Vector2 = segs[i][0]
		var b1: Vector2 = segs[i][1]
		var yaw1 := atan2(b1.x - a1.x, b1.y - a1.y)
		for j in range(i + 1, segs.size()):
			var a2: Vector2 = segs[j][0]
			var b2: Vector2 = segs[j][1]
			var w := maxf(segs[i][2], segs[j][2])
			var dirt: bool = segs[i][3] and segs[j][3]
			var ip = Geometry2D.segment_intersects_segment(a1, b1, a2, b2)
			if ip != null:
				_add_j.call(ip, w, yaw1, dirt)
				continue
			for pr in [[a2, b2, a1], [a2, b2, b1], [a1, b1, a2], [a1, b1, b2]]:
				var cp := Geometry2D.get_closest_point_to_segment(pr[2], pr[0], pr[1])
				if cp.distance_to(pr[2]) < w * 0.5 + 1.0:
					_add_j.call(cp, w, yaw1, dirt)
		# encontro com a grade da cidade (pista de 12 m no plano de asfalto)
		for e in [a1, b1]:
			for g in hud_roads():
				if absf(e.x - g) < ROADW * 0.5 + 2.0 and absf(e.y) <= ext + 2.0:
					_add_j.call(Vector2(g, e.y), maxf(ROADW, segs[i][2]), 0.0, false)
				if absf(e.y - g) < ROADW * 0.5 + 2.0 and absf(e.x) <= ext + 2.0:
					_add_j.call(Vector2(e.x, g), maxf(ROADW, segs[i][2]), 0.0, false)
	var dash_m := M.plain(Color(0.95, 0.8, 0.2), 0.6)
	var dirt_m := M.plain(Color(0.42, 0.33, 0.22), 0.95)
	for i in segs.size():
		var a1: Vector2 = segs[i][0]
		var b1: Vector2 = segs[i][1]
		var w: float = segs[i][2]
		var dirt: bool = segs[i][3]
		var L := a1.distance_to(b1)
		if L < 0.5:
			continue
		var yaw := atan2(b1.x - a1.x, b1.y - a1.y)
		var c := (a1 + b1) * 0.5
		# cada rua num degrau de altura próprio (sem dois planos iguais piscando); terra abaixo do asfalto
		var y := (0.026 if dirt else 0.04) + float(i % 4) * 0.003
		_boxr(Vector3(w, 0.06, L), Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, y, c.y)), dirt_m if dirt else M.asphalt(), false)
		if dirt:
			continue
		var n := int(L / 6.0)
		for k in n:
			var p := a1.lerp(b1, (k + 0.5) / n)
			var skip := false
			for jn in juncs:
				if p.distance_to(jn[0]) < jn[1] * 0.5 + 2.2:
					skip = true
					break
			if skip:
				continue
			_boxr(Vector3(0.2, 0.02, 2.5), Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, y + 0.04, p.y)), dash_m, false)
	# piso do cruzamento (acima das duas ruas e da faixa tracejada da grade)
	for jn in juncs:
		var p: Vector2 = jn[0]
		var w: float = jn[1]
		_boxr(Vector3(w + 0.4, 0.06, w + 0.4), Transform3D(Basis(Vector3.UP, jn[2]), Vector3(p.x, 0.062, p.y)), dirt_m if jn[3] else M.asphalt(), false)
	_rq.clear()

## linhas das ruas da grade (as mesmas do minimapa)
func hud_roads() -> Array:
	var out := []
	for k in N + 1:
		out.append((k - N * 0.5) * CELL)
	return out

## estrada de terra que acompanha o relevo (pedaços inclinados sobre o morro)
func _dirt_path(pts: Array, w: float) -> void:
	var mat := M.plain(Color(0.45, 0.35, 0.24), 0.95)
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var n := int(a.distance_to(b) / 3.0) + 1
		for k in n:
			var p0 := a.lerp(b, float(k) / n)
			var p1 := a.lerp(b, float(k + 1) / n)
			p0.y = hill_h(p0.x, p0.z) + 0.08
			p1.y = hill_h(p1.x, p1.z) + 0.08
			var dir := p1 - p0
			var xf := Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), (p0 + p1) * 0.5)
			_boxr(Vector3(w, 0.08, dir.length() + 0.3), xf, mat, false)
		extra_roads.append([a, b, w, Color(0.45, 0.35, 0.24)])

var _hill_mat: StandardMaterial3D
func _hill_mesh(c: Vector2, r: float) -> void:
	var step := 3.0
	var n := int(r * 2.0 / step) + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := c - Vector2(r, r)
	for i in n:
		for j in n:
			var q := []
			for v in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				var px: float = o.x + v.x * step
				var pz: float = o.y + v.y * step
				q.append(Vector3(px, hill_h(px, pz) + 0.01, pz))
			for k in [0, 1, 2, 0, 2, 3]:      # sentido horário visto de cima (antes as faces olhavam para baixo: morro invisível no celular)
				var pv: Vector3 = q[k]
				var nx := hill_h(pv.x - 0.8, pv.z) - hill_h(pv.x + 0.8, pv.z)
				var nz := hill_h(pv.x, pv.z - 0.8) - hill_h(pv.x, pv.z + 0.8)
				var steep := 1.0 - Vector3(nx, 1.6, nz).normalized().y
				# encosta íngreme = pedra; alto = mais seco
				var col := Color(1, 1, 1).lerp(Color(0.62, 0.58, 0.52), clampf(steep * 3.2, 0.0, 1.0))
				col = col.lerp(Color(0.85, 0.82, 0.6), clampf((pv.y - 12.0) * 0.06, 0.0, 0.4))
				st.set_color(col)
				st.set_uv(Vector2(q[k].x, q[k].z) * 0.1)
				st.add_vertex(q[k])
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if _hill_mat == null:
		_hill_mat = M.grass().duplicate()
		_hill_mat.vertex_color_use_as_albedo = true
	mi.material_override = _hill_mat
	add_child(mi)
	var cs := CollisionShape3D.new()
	var tri: ConcavePolygonShape3D = mesh.create_trimesh_shape()
	tri.backface_collision = true      # o personagem atravessava o morro (só um lado das faces colidia)
	cs.shape = tri
	body.add_child(cs)

func _districts() -> void:
	var e := extent()           # 224
	# ---- NORTE: ruas só de casas
	# (Lote 35) sem pontas soltas: a rua z=300 começa na saída do túnel (x −128), a z=378 numa travessa
	# em x −52, e as duas terminam no travessa da praia (x 246)
	# (Lote 45) terminam na rua x=224 (que segue até z=378): a travessa em x=246 ficava debaixo da areia
	# da praia (aparecia no minimapa, mas não no jogo)
	_road(Vector3(-128, 0, 300), Vector3(224, 0, 300), 12.0)
	_road(Vector3(-52, 0, 378), Vector3(224, 0, 378), 12.0)
	_road(Vector3(-52, 0, 300), Vector3(-52, 0, 378), 11.0)
	for x in [-96.0, 224.0]:
		_road(Vector3(x, 0, e), Vector3(x, 0, 378.0 if x > 0.0 else 300.0), 12.0)
	# x = 96: a rampa da via expressa ocupa o trecho até z = 284; a rua continua depois da rua de casas
	_road(Vector3(96.0, 0, 300.0), Vector3(96.0, 0, 378.0), 12.0)
	# (Lote 55) acesso à base do exército: a x=96 segue até a beira-mar, vira para oeste e a ponte
	# (com a blitz na cabeceira da ilha) atravessa o mar até o portão da base
	var bgx: float = W2.BASE.end.x - 22.0
	_road(Vector3(96.0, 0, 378.0), Vector3(96.0, 0, 422.0), 12.0)
	_road(Vector3(96.0, 0, 422.0), Vector3(bgx, 0, 422.0), 12.0)
	_bridge(Vector3(bgx, 0, 422.0), Vector3(bgx, 0, W2.BASE.position.y + 1.5), 4.0)
	army_bridge = [Vector3(bgx, 0, 422.0), Vector3(bgx, 0, W2.BASE.position.y + 1.5)]
	for street in [[300.0, -30.0, 232.0, true, true], [378.0, -20.0, 232.0, true, true]]:
		var zz: float = street[0]
		var xx: float = street[1]
		while xx < street[2]:
			var near_cross := false
			for cxr in [-96.0, 96.0, 200.0, 224.0, TUN_X]:
				if absf(xx - cxr) < 13.0:
					near_cross = true
			if not near_cross:
				for sg in [-1.0, 1.0]:
					var lc := Vector3(xx, 0.0, zz + sg * 17.0)
					if lc.z > 432.0 or (lc.z < e + 12.0):
						continue
					_box(Vector3(22.0, 0.05, 22.0), lc + Vector3(0, 0.07, 0), M.grass(), false)
					_house(Transform3D(Basis(Vector3.UP, PI if sg > 0.0 else 0.0), lc), 22.0, rng.randf() < 0.25)
			xx += 24.0
	# (ilhotas só pelo mar: sem ponte norte — pedido do usuário no Lote 24)
	# pedestres nas ruas de casas (norte e sul): percursos pela beira da rua, em trechos de ~70 m
	for st in [[300.0, -30.0, 240.0], [378.0, -20.0, 240.0], [-400.0, -150.0, 160.0]]:
		var x0: float = st[1]
		while x0 < st[2] - 20.0:
			var x1: float = minf(x0 + 70.0, st[2])
			var zz2: float = st[0]
			house_loops.append(walk_loops.size())
			# na beira da rua, por fora das cercas (antes o percurso passava 1 m dentro dos quintais)
			walk_loops.append([Vector3(x0, 0.1, zz2 - 6.7), Vector3(x1, 0.1, zz2 - 6.7), Vector3(x1, 0.1, zz2 + 6.7), Vector3(x0, 0.1, zz2 + 6.7)])
			x0 = x1
	# morros com estrada de terra até o mirante (noroeste)
	hills = [[Vector2(-165, 385), 62.0, 24.0], [Vector2(-80, 418), 34.0, 11.0], [Vector2(-215, 330), 26.0, 8.0]]
	for hl in hills:
		_hill_mesh(hl[0], hl[1])
	_serra()
	# ---- SUL: rua sob o viaduto, viaduto com rampas, obra, galpões, casas
	# (Lote 35) as duas ruas do sul vão de x −160 até a rua da ponte (x 210): sem pontas soltas
	_road(Vector3(-160, 0, -330), Vector3(210, 0, -330), 12.0)
	for x in [-160.0, 210.0]:      # (Lote 57) sem a x=32: atravessava a obra (Uber batia na parede)
		_road(Vector3(x, 0, -e), Vector3(x, 0, -436.0 if x == 210.0 else -330.0), 12.0)
	_road(Vector3(-160, 0, -400), Vector3(210, 0, -400), 11.0)      # chega até a ponte (acesso pelos dois lados)
	_road(Vector3(-160, 0, -330), Vector3(-160, 0, -400), 11.0)
	_expressway()
	_tunnel()
	_construction(40.0, -282.0, 42.0)
	# Lote 47: a Gangue Verde saiu (ficava colada no Shopping): no lugar do esconderijo, uma praça
	_plaza(-90.0, -282.0, 42.0)
	_warehouses(150.0, -282.0, 42.0)
	var xx2 := -190.0
	while xx2 < 160.0:
		if absf(xx2 + 160.0) > 13.0 and xx2 > -170.0:
			for sg in [-1.0, 1.0]:
				var lc2 := Vector3(xx2, 0.0, -400.0 + sg * 16.0)
				if lc2.z < -432.0 or lc2.z > -348.0:
					continue
				_box(Vector3(20.0, 0.05, 20.0), lc2 + Vector3(0, 0.07, 0), M.grass(), false)
				_house(Transform3D(Basis(Vector3.UP, PI if sg > 0.0 else 0.0), lc2), 20.0, rng.randf() < 0.2)
		xx2 += 24.0
	# ---- PONTE para a ilha (Lote 34: ponte velha de vila, sem o concreto branco)
	_bridge(Vector3(210, 0, -414), Vector3(210, 0, -516), 3.2, true)
	# ---- ILHA: VILA DO FAROL (village.gd). (Lote 35: sem as 3 casas brancas; a casa de praia foi
	# para a areia, ao lado do quiosque de praia)
	_beach_house(Transform3D(Basis(Vector3.UP, PI * 0.5), W2.BEACH_HOUSE))
	village = VILLAGE.new().build(self)
	# Lote 45: o novo jogo começa na casinha da vila (de graça); a casa segura antiga vira imóvel à venda
	if village.has("home_info"):
		var hi: Dictionary = village.home_info
		estates["vila"] = {"name": "Casa na Vila", "price": 0, "door": hi.door, "sign": hi.sign, "sign_yaw": hi.sign_yaw,
			"bed": hi.bed, "spawn": hi.spawn, "garage": hi.garage, "icon": "home"}
	if not safehouse.is_empty():
		var sd: Vector3 = safehouse.door
		estates["safe"] = {"name": "Casa Segura", "price": 9000, "door": sd, "sign": sd + Vector3(1.6, 2.2, 1.3), "sign_yaw": PI,
			"bed": safehouse.bed, "spawn": safehouse.spawn, "garage": [[safehouse.garage[0], safehouse.garage[1]]], "icon": "home"}
	# ---- CENTRO DE LAZER (Lote 35): boliche, campinho de pênalti e fliperama do posto (sem sorteio)
	leisure = LEISURE.new().build(self)
	# ---- SHOPPING (Lote 46): o boliche e o pênalti ficam no 1º andar (sem sorteio)
	mall = MALL.build(self)

## SERRA (noroeste): trilhas (faixa de terra pintada sobre o relevo, sem caixas), um riacho que nasce
## num laguinho e desce até o mar ao norte (a leste da base do exército), com margens de terra e água
## na altura do joelho (correnteza empurra), pontes de madeira retas e elevadas onde as trilhas cruzam
## (a trilha termina nas cabeceiras), pinheiros e pedras nas encostas e o mirante no alto
var stream_pts: Array = []
var _stream_s: Array = []        # amostras do riacho: [ponto, direção, meia-largura]
const STREAM_WATER := 0.62       # altura da água acima do leito
func _serra() -> void:
	var paths := [[Vector3(-140, 0, 306), Vector3(-120, 0, 345), Vector3(-150, 0, 372), Vector3(-165, 0, 385)],
		[Vector3(-60, 0, 306), Vector3(-75, 0, 395), Vector3(-80, 0, 418)],
		[Vector3(-65, 0, 335), Vector3(-104, 0, 345), Vector3(-128, 0, 352)],          # trilha que liga as duas (cruza o riacho)
		[Vector3(-150, 0, 372), Vector3(-130, 0, 405), Vector3(-96, 0, 428)]]
	# riacho: do laguinho (−103, 330) para nordeste e depois norte até o mar (longe da base, x < −94)
	stream_pts = [Vector3(-103, 0, 330), Vector3(-90, 0, 349), Vector3(-72, 0, 366), Vector3(-60, 0, 385), Vector3(-56, 0, 405), Vector3(-57, 0, 425), Vector3(-58, 0, 449)]
	# cruzamentos trilha × riacho (ponte)
	var crossings: Array = []
	for pth in paths:
		for i in pth.size() - 1:
			for j in stream_pts.size() - 1:
				var ip = Geometry2D.segment_intersects_segment(Vector2(pth[i].x, pth[i].z), Vector2(pth[i + 1].x, pth[i + 1].z), Vector2(stream_pts[j].x, stream_pts[j].z), Vector2(stream_pts[j + 1].x, stream_pts[j + 1].z))
				if ip != null:
					var dir2: Vector3 = (pth[i + 1] - pth[i])
					dir2.y = 0
					crossings.append([Vector3(ip.x, 0, ip.y), dir2.normalized()])
	for pth in paths:
		_trail(pth, 4.2, crossings)
	_stream()
	for cr in crossings:
		_footbridge(cr[0], cr[1])
	# pinheiros e pedras nas encostas (longe das trilhas e do riacho)
	var trng := RandomNumberGenerator.new()
	trng.seed = 909
	var pine := M.plain(Color(0.13, 0.3, 0.14), 0.9)
	var pine2 := M.plain(Color(0.17, 0.36, 0.16), 0.9)
	var bark := M.plain(Color(0.33, 0.22, 0.13), 0.9)
	var placed := 0
	var tries := 0
	while placed < 150 and tries < 900:
		tries += 1
		var hl: Array = hills[trng.randi() % mini(3, hills.size())]
		var c: Vector2 = hl[0]
		var a3 := trng.randf() * TAU
		var rr: float = sqrt(trng.randf()) * float(hl[1]) * 0.92
		var p := Vector3(c.x + cos(a3) * rr, 0, c.y + sin(a3) * rr)
		if p.z > 436.0 or p.z < 306.0 or p.x < -238.0:
			continue
		if _near_lines(p, paths, 4.0) or _near_lines(p, [stream_pts], 7.0) or Vector2(p.x, p.z).distance_to(Vector2(-165, 385)) < 9.0:
			continue
		p.y = hill_h(p.x, p.z)
		var th := trng.randf_range(2.0, 3.2)
		var sc := trng.randf_range(0.8, 1.35)
		_box(Vector3(0.45, th, 0.45) * Vector3(sc, 1, sc), p + Vector3(0, th * 0.5, 0), bark, true)
		for t in 3:
			var tw := (3.4 - t * 0.9) * sc
			var ty: float = th + t * 1.5 * sc
			_boxr(Vector3(tw, 1.6 * sc, tw), Transform3D(Basis(Vector3.UP, PI * 0.25 + t * 0.4), p + Vector3(0, ty, 0)), pine if t % 2 == 0 else pine2, false)
		placed += 1
	for k in 34:
		var hl2: Array = hills[k % mini(3, hills.size())]
		var c2: Vector2 = hl2[0]
		var a4 := trng.randf() * TAU
		var p2 := Vector3(c2.x + cos(a4) * trng.randf_range(0.2, 0.9) * float(hl2[1]), 0, c2.y + sin(a4) * trng.randf_range(0.2, 0.9) * float(hl2[1]))
		if p2.z > 436.0 or _near_lines(p2, paths, 3.0) or _near_lines(p2, [stream_pts], 6.5):
			continue
		p2.y = hill_h(p2.x, p2.z)
		var rs := trng.randf_range(1.0, 3.2)
		_boxr(Vector3(rs, rs * 0.65, rs * 0.85), Transform3D(Basis(Vector3.UP, trng.randf() * PI) * Basis(Vector3.RIGHT, trng.randf_range(-0.3, 0.3)), p2 + Vector3(0, rs * 0.15, 0)), M.rock(), rs > 1.8)
	_lookout(Vector3(-165, hill_h(-165, 385), 385))

## trilha: faixa de terra mais escura colada no relevo (malha fina, sem colisão — o chão/morro é que
## segura); some perto das pontes (a cabeceira da ponte é o fim da trilha)
var _trail_mat: StandardMaterial3D
func _trail(pts: Array, w: float, crossings: Array) -> void:
	if _trail_mat == null:
		_trail_mat = M.plain(Color(0.56, 0.44, 0.3), 0.97).duplicate()
		_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_q := 0
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d := b - a
		d.y = 0
		var side := Vector3(-d.z, 0, d.x).normalized()
		var n := int(d.length() / 1.5) + 1
		for k in n:
			var p0 := a.lerp(b, float(k) / n)
			var p1 := a.lerp(b, float(k + 1) / n)
			var skip := false
			for cr in crossings:
				var cp: Vector3 = cr[0]
				if Vector2(p0.x - cp.x, p0.z - cp.z).length() < 5.8 or Vector2(p1.x - cp.x, p1.z - cp.z).length() < 5.8:
					skip = true
			if skip:
				continue
			# bordas um pouco mais estreitas no começo/fim de cada trecho = curva sem "dente"
			var q := []
			for v in [p0 - side * w * 0.5, p0 + side * w * 0.5, p1 + side * w * 0.5, p1 - side * w * 0.5]:
				q.append(Vector3(v.x, hill_h(v.x, v.z) + 0.07, v.z))
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(q[idx].x, q[idx].z) * 0.2)
				st.add_vertex(q[idx])
			n_q += 1
		# junta de curva: disco simples no vértice (sem buraco no "cotovelo")
		if i > 0:
			var jc: Vector3 = pts[i]
			var near_b := false
			for cr in crossings:
				if Vector2(jc.x - cr[0].x, jc.z - cr[0].z).length() < 6.0:
					near_b = true
			if not near_b:
				for k in 8:
					var a0 := TAU * k / 8.0
					var a1 := TAU * (k + 1) / 8.0
					var r := w * 0.5
					var v0 := Vector3(jc.x, hill_h(jc.x, jc.z) + 0.075, jc.z)
					var v1 := Vector3(jc.x + cos(a0) * r, 0, jc.z + sin(a0) * r)
					var v2 := Vector3(jc.x + cos(a1) * r, 0, jc.z + sin(a1) * r)
					v1.y = hill_h(v1.x, v1.z) + 0.075
					v2.y = hill_h(v2.x, v2.z) + 0.075
					for vv in [v0, v1, v2]:
						st.set_normal(Vector3.UP)
						st.set_uv(Vector2(vv.x, vv.z) * 0.2)
						st.add_vertex(vv)
		extra_roads.append([a, b, w, Color(0.45, 0.35, 0.24)])
	if n_q == 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _trail_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## riacho com margens: leito no chão, barranco de terra dos dois lados (com colisão) e a água na
## altura do joelho entre eles; laguinho na nascente
func _stream() -> void:
	# reamostra a linha a cada 2,5 m com direção suavizada
	_stream_s.clear()
	for i in stream_pts.size() - 1:
		var a: Vector3 = stream_pts[i]
		var b: Vector3 = stream_pts[i + 1]
		var n := int(a.distance_to(b) / 2.5) + 1
		for k in n:
			_stream_s.append([a.lerp(b, float(k) / n), Vector3.ZERO, 0.0])
	_stream_s.append([stream_pts[-1], Vector3.ZERO, 0.0])
	var ns := _stream_s.size()
	for i in ns:
		var pa: Vector3 = _stream_s[maxi(0, i - 1)][0]
		var pb: Vector3 = _stream_s[mini(ns - 1, i + 1)][0]
		var d := pb - pa
		d.y = 0
		_stream_s[i][1] = d.normalized()
		var pp: Vector3 = _stream_s[i][0]
		_stream_s[i][2] = 2.3 + sin(pp.z * 0.21 + pp.x * 0.1) * 0.45
	var bank := SurfaceTool.new()
	bank.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bed := SurfaceTool.new()
	bed.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wst := SurfaceTool.new()
	wst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grass_c := Color(1, 1, 1)
	var mud_c := Color(0.62, 0.5, 0.36)
	# perfil do barranco (distância do centro, altura, cor): do leito para fora
	for i in ns - 1:
		var s0: Array = _stream_s[i]
		var s1: Array = _stream_s[i + 1]
		var rows := []
		for s in [s0, s1]:
			var c: Vector3 = s[0]
			var sd := Vector3(-s[1].z, 0, s[1].x)
			var w: float = s[2]
			var gy := hill_h(c.x, c.z)
			var row := {}
			for side in [-1.0, 1.0]:
				var prof := [[w - 0.35, -0.02, mud_c], [w + 0.3, 0.92, mud_c], [w + 0.65, 0.95, grass_c], [w + 2.1, -0.04, grass_c]]
				var pts2 := []
				for pr in prof:
					var v: Vector3 = c + sd * side * float(pr[0])
					v.y = maxf(gy, hill_h(v.x, v.z)) + float(pr[1])
					pts2.append([v, pr[2]])
				row[side] = pts2
			row["c"] = c
			row["sd"] = sd
			row["w"] = w
			row["gy"] = gy
			rows.append(row)
		for side in [-1.0, 1.0]:
			for k in 3:
				var q := [rows[0][side][k], rows[0][side][k + 1], rows[1][side][k + 1], rows[1][side][k]]
				for idx in [0, 1, 2, 0, 2, 3]:
					bank.set_color(q[idx][1])
					bank.set_uv(Vector2(q[idx][0].x, q[idx][0].z) * 0.1)
					bank.add_vertex(q[idx][0])
		# leito (lama/pedrisco) e água
		var b0 := []
		var w0 := []
		for r in rows:
			var c2: Vector3 = r.c
			var sd2: Vector3 = r.sd
			var ww: float = r.w
			b0.append([c2 - sd2 * (ww - 0.2) + Vector3(0, r.gy + 0.015, 0), c2 + sd2 * (ww - 0.2) + Vector3(0, r.gy + 0.015, 0)])
			w0.append([c2 - sd2 * (ww + 0.25) + Vector3(0, r.gy + STREAM_WATER, 0), c2 + sd2 * (ww + 0.25) + Vector3(0, r.gy + STREAM_WATER, 0)])
		for arr in [[bed, b0], [wst, w0]]:
			var tool: SurfaceTool = arr[0]
			var e: Array = arr[1]
			var q2 := [e[0][0], e[0][1], e[1][1], e[1][0]]
			for idx in [0, 1, 2, 0, 2, 3]:
				tool.set_normal(Vector3.UP)
				tool.set_uv(Vector2(q2[idx].x, q2[idx].z) * 0.15)
				tool.add_vertex(q2[idx])
		# pedrinhas no leito e na beira
		if i % 3 == 0:
			var rp: Vector3 = rows[0].c + rows[0].sd * (0.6 if i % 2 == 0 else -0.9) + Vector3(0, rows[0].gy + 0.12, 0)
			_boxr(Vector3(0.6, 0.3, 0.5), Transform3D(Basis(Vector3.UP, rp.z * 0.7), rp), M.rock(), false)
	bank.generate_normals()
	var bmesh := bank.commit()
	var bmi := MeshInstance3D.new()
	bmi.mesh = bmesh
	var bmat: StandardMaterial3D = M.grass().duplicate()
	bmat.vertex_color_use_as_albedo = true
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bmi.material_override = bmat
	add_child(bmi)
	var bcs := CollisionShape3D.new()
	var btri: ConcavePolygonShape3D = bmesh.create_trimesh_shape()
	btri.backface_collision = true
	bcs.shape = btri
	body.add_child(bcs)
	var bedm := MeshInstance3D.new()
	bedm.mesh = bed.commit()
	var bedmat := M.plain(Color(0.33, 0.28, 0.2), 0.95).duplicate()
	bedmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bedm.material_override = bedmat
	bedm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bedm)
	var wm := MeshInstance3D.new()
	wm.mesh = wst.commit()
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.22, 0.45, 0.55, 0.78)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.roughness = 0.06
	wmat.metallic_specular = 0.9
	wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wm.material_override = wmat
	wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wm)
	# laguinho da nascente: água no mesmo nível, cercado de pedras (o riacho sai pelo lado do vale)
	var src: Vector3 = stream_pts[0] - (_stream_s[0][1] as Vector3) * 3.0
	var pond := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 4.6
	cm.bottom_radius = 4.6
	cm.height = 0.05
	cm.radial_segments = 20
	pond.mesh = cm
	pond.material_override = wmat
	pond.position = src + Vector3(0, hill_h(src.x, src.z) + STREAM_WATER, 0)
	add_child(pond)
	var pbed := MeshInstance3D.new()
	var cm2 := CylinderMesh.new()
	cm2.top_radius = 4.7
	cm2.bottom_radius = 4.7
	cm2.height = 0.03
	cm2.radial_segments = 20
	pbed.mesh = cm2
	pbed.material_override = bedmat
	pbed.position = src + Vector3(0, hill_h(src.x, src.z) + 0.02, 0)
	add_child(pbed)
	var outa: float = atan2((_stream_s[0][1] as Vector3).z, (_stream_s[0][1] as Vector3).x)
	for k in 16:
		var a2 := TAU * k / 16.0
		if absf(wrapf(a2 - outa, -PI, PI)) < 0.45:
			continue          # saída do riacho
		var rp2 := src + Vector3(cos(a2) * 5.1, 0.0, sin(a2) * 5.1)
		rp2.y = hill_h(rp2.x, rp2.z) + 0.35
		_boxr(Vector3(1.6, 1.05, 1.2), Transform3D(Basis(Vector3.UP, a2), rp2), M.rock(), true)

## correnteza: devolve a velocidade da água (m/s) no ponto, ou ZERO fora do riacho
func stream_flow(p: Vector3) -> Vector3:
	if _stream_s.is_empty() or p.z < 300.0 or p.x > -20.0 or p.x < -130.0:
		return Vector3.ZERO
	var best := 1e9
	var bi := -1
	for i in _stream_s.size():
		var c: Vector3 = _stream_s[i][0]
		var dd := Vector2(p.x - c.x, p.z - c.z).length_squared()
		if dd < best:
			best = dd
			bi = i
	if bi < 0 or sqrt(best) > float(_stream_s[bi][2]) - 0.1:
		return Vector3.ZERO
	if p.y > hill_h(p.x, p.z) + STREAM_WATER + 0.4:
		return Vector3.ZERO      # em cima da ponte
	return (_stream_s[bi][1] as Vector3) * 1.3

func _near_lines(p: Vector3, lines: Array, r: float) -> bool:
	for ln in lines:
		for i in ln.size() - 1:
			var a: Vector3 = ln[i]
			var b: Vector3 = ln[i + 1]
			var cp := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z))
			if cp.distance_to(Vector2(p.x, p.z)) < r:
				return true
	return false

## caixa entre dois pontos (eixo z do comprimento), largura w e altura h
func _seg(p0: Vector3, p1: Vector3, w: float, h: float, mat: Material, collide: bool) -> void:
	var d := p1 - p0
	if d.length() < 0.01:
		return
	_boxr(Vector3(w, h, d.length()), Transform3D(Basis.looking_at(-d.normalized(), Vector3.UP), (p0 + p1) * 0.5), mat, collide)

## ponte de madeira reta sobre o riacho: vão plano acima das margens, rampas até a trilha dos dois
## lados, longarinas, tábuas, pilares de pedra nas margens e guarda-corpo dos dois lados
func _footbridge(c: Vector3, dir: Vector3) -> void:
	var wd := M.wood()
	var dark := M.plain(Color(0.3, 0.2, 0.12), 0.9)
	var yaw := atan2(dir.x, dir.z)
	var b := Basis(Vector3.UP, yaw)
	var half := 3.0          # meio vão plano
	var reach := 7.0         # até onde vão as rampas
	var ea := c - dir * reach
	var eb := c + dir * reach
	ea.y = hill_h(ea.x, ea.z) + 0.02
	eb.y = hill_h(eb.x, eb.z) + 0.02
	var top := maxf(maxf(ea.y, eb.y), hill_h(c.x, c.z)) + 1.45
	var ma := c - dir * half
	var mb := c + dir * half
	ma.y = top
	mb.y = top
	var deck := [[ea, ma], [ma, mb], [mb, eb]]
	var side := b * Vector3(1, 0, 0)
	for sg in deck:
		var p0: Vector3 = sg[0]
		var p1: Vector3 = sg[1]
		# tablado (colisão) + longarinas escuras embaixo
		_seg(p0 + Vector3(0, -0.1, 0), p1 + Vector3(0, -0.1, 0), 2.7, 0.14, wd, true)
		for sx in [-1.0, 1.0]:
			_seg(p0 + side * sx * 1.2 + Vector3(0, -0.3, 0), p1 + side * sx * 1.2 + Vector3(0, -0.3, 0), 0.18, 0.3, dark, false)
		# tábuas transversais (frestas)
		var L := p0.distance_to(p1)
		var n := int(L / 0.42)
		var dd := (p1 - p0).normalized()
		for k in n:
			var pk := p0.lerp(p1, (k + 0.5) / n)
			_boxr(Vector3(2.8, 0.05, 0.34), Transform3D(Basis.looking_at(-dd, Vector3.UP), pk + Vector3(0, 0.0, 0)), wd, false)
		# guarda-corpo: postes e corrimão
		for sx in [-1.0, 1.0]:
			var q0: Vector3 = p0 + side * sx * 1.32
			var q1: Vector3 = p1 + side * sx * 1.32
			var np := maxi(1, int(L / 1.7))
			for k in np + 1:
				var pp := q0.lerp(q1, float(k) / np)
				_box(Vector3(0.12, 1.0, 0.12), pp + Vector3(0, 0.45, 0), dark, false)
			_seg(q0 + Vector3(0, 0.95, 0), q1 + Vector3(0, 0.95, 0), 0.1, 0.1, wd, true)
			_seg(q0 + Vector3(0, 0.5, 0), q1 + Vector3(0, 0.5, 0), 0.06, 0.06, wd, false)
	# pilares de pedra nas margens (seguram o vão)
	for m in [ma, mb]:
		var gy := hill_h(m.x, m.z)
		var hh: float = m.y - 0.2 - gy + 0.3
		_boxr(Vector3(3.0, hh, 0.8), Transform3D(b, Vector3(m.x, gy - 0.3 + hh * 0.5, m.z)), M.rock(), true)

## MIRANTE no alto do morro maior: deque com guarda-corpo, quiosque coberto, bancos, luneta e placa
var banana_spot := Vector3.INF
func _lookout(top: Vector3) -> void:
	var wd := M.wood()
	_box(Vector3(12.0, 0.35, 12.0), top + Vector3(0, 0.2, 0), wd, true)
	# pilares até o chão (a encosta cai em volta do topo)
	for px in [-5.7, 0.0, 5.7]:
		for pz in [-5.7, 0.0, 5.7]:
			var gy := hill_h(top.x + px, top.z + pz)
			var hh := top.y + 0.1 - gy + 0.6
			if hh > 0.3:
				_box(Vector3(0.35, hh, 0.35), Vector3(top.x + px, gy - 0.6 + hh * 0.5, top.z + pz), wd, false)
	# guarda-corpo nos 4 lados, com a entrada (3 m) no lado leste, por onde chega a trilha
	for sz in [-1.0, 1.0]:
		_box(Vector3(12.0, 1.0, 0.15), top + Vector3(0, 0.85, 6.0 * sz), wd, true)
		_box(Vector3(0.15, 1.0, 4.5), top + Vector3(6.0, 0.85, 3.75 * sz), wd, true)
	_box(Vector3(0.15, 1.0, 12.0), top + Vector3(-6.0, 0.85, 0.0), wd, true)
	# quiosque coberto
	for p in [Vector3(-3.5, 0, -3.5), Vector3(3.5, 0, -3.5), Vector3(-3.5, 0, 3.5), Vector3(3.5, 0, 3.5)]:
		_box(Vector3(0.25, 3.0, 0.25), top + p + Vector3(0, 1.85, 0), wd, true)
	var roofm := M.plain(Color(0.45, 0.22, 0.14), 0.8)
	_roof(Transform3D(Basis(), top + Vector3(0, 0.35, 0)), 8.0, 8.0, 3.2, roofm, 0.45, wd)
	# bancos e luneta virada para a cidade (sul)
	for sx in [-1.0, 1.0]:
		_box(Vector3(2.4, 0.12, 0.5), top + Vector3(sx * 2.0, 0.85, 1.5), wd, false)
		_box(Vector3(2.4, 0.5, 0.1), top + Vector3(sx * 2.0, 1.15, 1.75), wd, false)
	_box(Vector3(0.12, 1.2, 0.12), top + Vector3(0, 0.95, -4.6), M.plain(Color(0.2, 0.2, 0.22), 0.4, 0.8), false)
	_boxr(Vector3(0.18, 0.18, 0.7), Transform3D(Basis(Vector3.RIGHT, 0.2), top + Vector3(0, 1.6, -4.7)), M.plain(Color(0.15, 0.3, 0.6), 0.3, 0.7), false)
	_sign("MIRANTE DA SERRA", top + Vector3(0, 4.6, -4.2), PI, Color(1.0, 0.85, 0.3), 90)
	banana_spot = top + Vector3(-2.0, 1.15, 1.5)      # arma secreta em cima do banco da cabana (main._banana_tick)

## VIA EXPRESSA: avenida elevada que atravessa a cidade inteira de norte a sul por cima da rua x = 96
## (pilares no canteiro central, fora dos cruzamentos), com rampas que descem até as ruas de casas
## (norte, z = 300) e até a avenida do sul (z = −330). Substitui o viaduto curto que não ia a lugar nenhum.
func _expressway() -> void:
	var conc := M.concrete(Color(0.64, 0.64, 0.62))
	var deck := M.asphalt()
	var w := 12.0
	var h := EXP_H
	var z0 := -224.0
	var z1 := 224.0
	var x := EXP_X
	_box(Vector3(w, 0.7, z1 - z0), Vector3(x, h - 0.35, 0.0), conc, true)
	_box(Vector3(w - 0.6, 0.06, z1 - z0), Vector3(x, h + 0.03, 0.0), deck, false)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.3, 1.1, z1 - z0), Vector3(x + sx * (w * 0.5 - 0.15), h + 0.55, 0.0), conc, true)
	# faixa central tracejada e luminárias no canteiro
	var zz := z0 + 6.0
	while zz < z1:
		_box(Vector3(0.2, 0.02, 2.6), Vector3(x, h + 0.08, zz), M.plain(Color(0.95, 0.8, 0.2), 0.6), false)
		zz += 7.0
	# pilares duplos no canteiro, longe dos cruzamentos (os carros passam dos dois lados)
	var zp := z0 + 16.0
	while zp < z1 - 8.0:
		var near_x := false
		for k in N + 1:
			if absf(zp - (k - N * 0.5) * CELL) < 14.0:
				near_x = true
		if not near_x:
			_box(Vector3(1.0, h - 0.7, 1.6), Vector3(x, (h - 0.7) * 0.5, zp), conc, true)
			pillars.append(Vector2(x, zp))
			_box(Vector3(w, 0.8, 1.8), Vector3(x, h - 1.1, zp), conc, false)       # travessa embaixo do tabuleiro
		zp += 16.0
	# rampas nas duas pontas (descem 60 m) e um trecho de rua até a avenida do sul
	for sg in [-1.0, 1.0]:
		var za: float = z1 if sg > 0 else z0
		var zb: float = za + sg * 60.0
		var a := Vector3(x, h, za)
		var b := Vector3(x, 0.12, zb)
		var dir := b - a
		var xf := Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), (a + b) * 0.5 + Vector3(0, -0.3, 0))
		_boxr(Vector3(w, 0.6, dir.length()), xf, conc, true)
		_boxr(Vector3(w - 0.6, 0.05, dir.length()), xf * Transform3D(Basis(), Vector3(0, 0.32, 0)), deck, false)
		for sx in [-1.0, 1.0]:
			_boxr(Vector3(0.3, 1.0, dir.length()), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.15), 0.8, 0)), conc, true)
	_road(Vector3(x, 0, -284.0), Vector3(x, 0, -324.0), 12.0)
	_road(Vector3(x, 0, 284.0), Vector3(x, 0, 296.0), 12.0)       # pé da rampa norte → rua de casas (esquerda/direita)
	# placas
	for sg in [-1.0, 1.0]:
		_sign("VIA EXPRESSA", Vector3(x + 7.5, 4.2, (232.0 if sg > 0 else -232.0) + sg * 30.0), 0.0 if sg < 0 else PI, Color(0.2, 0.9, 0.4), 120)
	# GPS: a via só se liga às ruas nas pontas (passa por cima dos cruzamentos)
	extra_roads.append([Vector3(x, 0, -284.0), Vector3(x, 0, 284.0), 10.0, Color(0.5, 0.5, 0.52), true])

## altura da pista da via expressa / do túnel no ponto (0 fora delas) — usada no spawn dos carros
## (no carregamento a física ainda não enxerga o tabuleiro recém-criado)
func road_y(p: Vector3) -> float:
	if absf(p.x - EXP_X) < 7.0:
		var az := absf(p.z)
		if az <= 224.0:
			return EXP_H + 0.06
		if az < 284.0:
			return lerpf(EXP_H, 0.12, (az - 224.0) / 60.0)
	if absf(p.x - TUN_X) < 7.0:
		if p.z < TUN_N0 and p.z > TUN_S1:
			return -TUN_D + 0.05
		if p.z >= TUN_N0 and p.z < TUN_N1:
			return lerpf(-TUN_D, 0.02, (p.z - TUN_N0) / (TUN_N1 - TUN_N0))
		if p.z <= TUN_S1 and p.z > TUN_S0:
			return lerpf(-TUN_D, 0.02, (TUN_S1 - p.z) / (TUN_S1 - TUN_S0))
	return 0.0

## TÚNEL norte–sul por baixo da cidade: bocas com rampa nas duas pontas (norte nas ruas de casas,
## sul perto da avenida do sul), paredes, teto com luzes, faixas; o chão do mundo tem um corte só
## nas bocas (o resto do túnel fica coberto pelo "teto" = chão da cidade)
func _tunnel() -> void:
	var conc := M.concrete(Color(0.55, 0.55, 0.53))
	var dark := M.concrete(Color(0.32, 0.32, 0.31))
	var deck := M.asphalt()
	var x := TUN_X
	var w := TUN_W
	var d := TUN_D
	var L := TUN_N0 - TUN_S1
	# piso
	_box(Vector3(w, 1.0, L), Vector3(x, -d - 0.5, (TUN_N0 + TUN_S1) * 0.5), conc, true)
	_box(Vector3(w - 1.0, 0.05, L), Vector3(x, -d + 0.03, (TUN_N0 + TUN_S1) * 0.5), deck, false)
	# teto (é o chão da cidade por cima) e luzes no teto
	# topo 5 cm abaixo do chão: antes ficava na mesma altura do asfalto e "piscava" (faixa clara na rua)
	_box(Vector3(w, 1.35, L), Vector3(x, -0.725, (TUN_N0 + TUN_S1) * 0.5), dark, true)
	var lamp := M.emissive(Color(1.0, 0.85, 0.55), 3.0)
	var zl := TUN_S1 + 5.0
	while zl < TUN_N0:
		_box(Vector3(0.4, 0.08, 2.0), Vector3(x - 3.0, -1.45, zl), lamp, false)
		_box(Vector3(0.4, 0.08, 2.0), Vector3(x + 3.0, -1.45, zl), lamp, false)
		_box(Vector3(0.2, 0.02, 2.6), Vector3(x, -d + 0.08, zl), M.plain(Color(0.95, 0.8, 0.2), 0.6), false)
		zl += 9.0
	# paredes do túnel e das bocas (do piso até a rua)
	for sx in [-1.0, 1.0]:
		# topo rente ao chão (antes saía 0,6 m acima em todo o comprimento = "lombada" atravessando as ruas)
		_box(Vector3(0.6, d - 0.02, TUN_N1 - TUN_S0), Vector3(x + sx * (w * 0.5 + 0.3), -d * 0.5 - 0.02, (TUN_N1 + TUN_S0) * 0.5), conc, true)
		# faixa amarela de segurança na parede
		_box(Vector3(0.05, 0.3, L), Vector3(x + sx * (w * 0.5 - 0.02), -d + 0.8, (TUN_N0 + TUN_S1) * 0.5), M.plain(Color(0.95, 0.75, 0.1), 0.6), false)
	# rampas das bocas
	for sg in [-1.0, 1.0]:
		var za: float = TUN_N0 if sg > 0 else TUN_S1
		var zb: float = TUN_N1 if sg > 0 else TUN_S0
		var a := Vector3(x, -d, za)
		var b := Vector3(x, 0.02, zb)
		var dir := b - a
		var xf := Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), (a + b) * 0.5 + Vector3(0, -0.5, 0))
		_boxr(Vector3(w, 1.0, dir.length() + 0.6), xf, conc, true)
		_boxr(Vector3(w - 1.0, 0.05, dir.length()), xf * Transform3D(Basis(), Vector3(0, 0.53, 0)), deck, false)
		# fachada da boca (moldura de concreto por cima da entrada)
		_box(Vector3(w + 1.8, 1.6, 0.8), Vector3(x, -0.2, za + sg * 0.4), conc, true)
		_box(Vector3(w + 1.8, 0.5, 0.8), Vector3(x, 0.85, za + sg * 0.4), M.plain(Color(0.95, 0.75, 0.1), 0.6), false)
		# mureta em volta da boca (ninguém cai sem querer)
		for sx in [-1.0, 1.0]:
			_box(Vector3(0.4, 1.0, absf(zb - za)), Vector3(x + sx * (w * 0.5 + 0.8), 0.5, (za + zb) * 0.5), conc, true)
		_box(Vector3(w + 2.0, 1.0, 0.4), Vector3(x, 0.5, za - sg * 0.6), conc, true)
		_sign("TÚNEL", Vector3(x, 2.6, za + sg * 0.85), 0.0 if sg < 0 else PI, Color(1.0, 0.85, 0.2), 140)
	# trechos de rua até as avenidas (norte: rua de casas z = 300; sul: avenida z = −330)
	_road(Vector3(x, 0, TUN_N1), Vector3(x, 0, 296.0), 12.0)
	_road(Vector3(x, 0, TUN_S0), Vector3(x, 0, -324.0), 12.0)
	extra_roads.append([Vector3(x, 0, TUN_S0), Vector3(x, 0, TUN_N1), 10.0, Color(0.38, 0.36, 0.33), true])

## rua elevada: tabuleiro a 'h' m de altura entre x0 e x1 (sobre a rua z), rampas de 60 m nas pontas
func _viaduct(x0: float, x1: float, z: float, h: float) -> void:
	var conc := M.concrete(Color(0.62, 0.62, 0.6))
	var deck := M.asphalt()
	var w := 12.0
	_box(Vector3(x1 - x0, 0.6, w), Vector3((x0 + x1) * 0.5, h - 0.3, z), conc, true)
	_box(Vector3(x1 - x0, 0.06, w - 0.6), Vector3((x0 + x1) * 0.5, h + 0.03, z), deck, false)
	for sz in [-1.0, 1.0]:
		_box(Vector3(x1 - x0, 1.0, 0.3), Vector3((x0 + x1) * 0.5, h + 0.5, z + sz * (w * 0.5 - 0.15)), conc, true)
	var x := x0 + 10.0
	while x < x1:
		_box(Vector3(1.6, h - 0.6, 1.6), Vector3(x, (h - 0.6) * 0.5, z - 3.5), conc, true)
		_box(Vector3(1.6, h - 0.6, 1.6), Vector3(x, (h - 0.6) * 0.5, z + 3.5), conc, true)
		x += 24.0
	for side in [-1.0, 1.0]:
		var xa: float = x0 if side < 0 else x1
		var xb: float = xa + side * 60.0
		var a := Vector3(xa, h, z)
		var b := Vector3(xb, 0.1, z)
		var dir := b - a
		var xf := Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), (a + b) * 0.5 + Vector3(0, -0.3, 0))
		_boxr(Vector3(w, 0.6, dir.length()), xf, conc, true)
		for sz in [-1.0, 1.0]:
			_boxr(Vector3(0.3, 1.0, dir.length()), xf * Transform3D(Basis(), Vector3(sz * (w * 0.5 - 0.15), 0.7, 0)), conc, true)
	extra_roads.append([Vector3(x0 - 60.0, 0, z), Vector3(x1 + 60.0, 0, z), 10.0, Color(0.5, 0.5, 0.52)])

## ponte sobre o mar: rampas nas duas pontas, tabuleiro, pilares até o fundo, guarda-corpo e arco
func _bridge(a: Vector3, b: Vector3, h: float, rustic := false) -> void:
	if rustic:
		_bridge_old(a, b, h)
		return
	var conc := M.concrete(Color(0.7, 0.7, 0.68))
	var steel := M.plain(Color(0.75, 0.2, 0.15), 0.5, 0.6)
	var w := 10.0
	var r0 := a + (b - a).normalized() * 22.0
	var r1 := b - (b - a).normalized() * 22.0
	for seg in [[a, r0, 0.1, h], [r0, r1, h, h], [r1, b, h, 0.1]]:
		var p0: Vector3 = seg[0] + Vector3(0, seg[2], 0)
		var p1: Vector3 = seg[1] + Vector3(0, seg[3], 0)
		var dir := p1 - p0
		var xf := Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), (p0 + p1) * 0.5 + Vector3(0, -0.3, 0))
		_boxr(Vector3(w, 0.6, dir.length()), xf, conc, true)
		for sx in [-1.0, 1.0]:
			_boxr(Vector3(0.25, 1.1, dir.length()), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.12), 0.8, 0)), steel, true)
	var L := r0.distance_to(r1)
	var perp := Vector3((b - a).z, 0, -(b - a).x).normalized()    # lado da ponte (qualquer direção)
	for k in 4:
		var p := r0.lerp(r1, (k + 0.5) / 4.0)
		_box(Vector3(2.0, h + 12.0, 2.0), Vector3(p.x, (h - 12.0) * 0.5, p.z), conc, true)
	# arco metálico decorativo
	for k in 12:
		var t0 := float(k) / 12.0
		var t1 := float(k + 1) / 12.0
		for sx in [-1.0, 1.0]:
			var q0: Vector3 = r0.lerp(r1, t0) + perp * sx * (w * 0.5 + 0.3) + Vector3(0, h + sin(t0 * PI) * 9.0, 0)
			var q1: Vector3 = r0.lerp(r1, t1) + perp * sx * (w * 0.5 + 0.3) + Vector3(0, h + sin(t1 * PI) * 9.0, 0)
			var d: Vector3 = q1 - q0
			_boxr(Vector3(0.5, 0.5, d.length()), Transform3D(Basis.looking_at(-d.normalized(), Vector3.UP), (q0 + q1) * 0.5), steel, false)
			if k % 2 == 1:
				_box(Vector3(0.12, sin(t1 * PI) * 9.0, 0.12), Vector3(q1.x, h + sin(t1 * PI) * 4.5, q1.z), steel, false)
	extra_roads.append([a, b, w, Color(0.6, 0.6, 0.6)])
	bridges.append([a, b, h])

## ponte da vila (Lote 34): tabuleiro de asfalto gasto com remendos, guarda-corpo de madeira e
## treliça de ferro enferrujado, pilares de pedra escura (antes: concreto quase branco)
func _bridge_old(a: Vector3, b: Vector3, h: float) -> void:
	var deck := M.asphalt()
	var side_m := M.concrete(Color(0.34, 0.33, 0.31))
	var rust := M.plain(Color(0.42, 0.2, 0.12), 0.75, 0.3)
	var wood := M.wood()
	var stone := M.rock(Color(0.33, 0.31, 0.29))
	var w := 10.0
	var u := (b - a).normalized()
	var r0 := a + u * 22.0
	var r1 := b - u * 22.0
	var perp := Vector3(u.z, 0, -u.x)
	for seg in [[a, r0, 0.1, h], [r0, r1, h, h], [r1, b, h, 0.1]]:
		var p0: Vector3 = seg[0] + Vector3(0, seg[2], 0)
		var p1: Vector3 = seg[1] + Vector3(0, seg[3], 0)
		var dir := p1 - p0
		var xf := Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), (p0 + p1) * 0.5 + Vector3(0, -0.3, 0))
		_boxr(Vector3(w, 0.6, dir.length()), xf, deck, true)
		_boxr(Vector3(w + 0.4, 0.5, dir.length()), xf * Transform3D(Basis(), Vector3(0, -0.5, 0)), side_m, false)
		# meio-fio e guarda-corpo de madeira (tábuas + postes)
		for sx in [-1.0, 1.0]:
			_boxr(Vector3(0.5, 0.35, dir.length()), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.25), 0.45, 0)), side_m, true)
			_boxr(Vector3(0.12, 0.15, dir.length()), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.2), 1.35, 0)), wood, false)
			_boxr(Vector3(0.1, 0.12, dir.length()), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.2), 0.95, 0)), wood, false)
			_col_box(Vector3(0.2, 1.3, dir.length()), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.2), 0.95, 0)))
			var n := int(dir.length() / 2.5)
			for k in n + 1:
				var t := -dir.length() * 0.5 + k * dir.length() / maxf(1.0, n)
				_boxr(Vector3(0.18, 1.1, 0.18), xf * Transform3D(Basis(), Vector3(sx * (w * 0.5 - 0.2), 0.85, t)), wood, false)
	# remendos no asfalto
	for k in 10:
		var p := a.lerp(b, 0.25 + 0.5 * k / 10.0) + perp * ((k % 3) - 1) * 2.2
		_boxr(Vector3(1.2, 0.02, 0.9), Transform3D(Basis(Vector3.UP, k * 0.7), Vector3(p.x, h + 0.02, p.z)), M.plain(Color(0.26, 0.25, 0.23), 0.95), false)
	# pilares de pedra e treliça de ferro enferrujado dos dois lados
	for k in 4:
		var p := r0.lerp(r1, (k + 0.5) / 4.0)
		_box(Vector3(2.6, h + 12.0, 2.6), Vector3(p.x, (h - 12.0) * 0.5 - 0.6, p.z), stone, true)
	var L := r0.distance_to(r1)
	var nseg := int(L / 6.0)
	for sx in [-1.0, 1.0]:
		var off: Vector3 = perp * sx * (w * 0.5 + 0.25)
		var top0 := r0 + off + Vector3(0, h + 3.2, 0)
		var top1 := r1 + off + Vector3(0, h + 3.2, 0)
		var dd := top1 - top0
		_boxr(Vector3(0.3, 0.3, dd.length()), Transform3D(Basis.looking_at(-dd.normalized(), Vector3.UP), (top0 + top1) * 0.5), rust, false)
		for k in nseg + 1:
			var q := r0.lerp(r1, float(k) / nseg) + off
			_box(Vector3(0.25, 3.2, 0.25), q + Vector3(0, h + 1.6, 0), rust, false)
			if k < nseg:
				var q2 := r0.lerp(r1, float(k + 1) / nseg) + off
				var d0 := (q2 + Vector3(0, h + 3.2, 0)) - (q + Vector3(0, h + 0.2, 0))
				_boxr(Vector3(0.14, 0.14, d0.length()), Transform3D(Basis.looking_at(-d0.normalized(), Vector3.UP), q + Vector3(0, h + 0.2, 0) + d0 * 0.5), rust, false)
	# placa na entrada
	_sign("VILA DO FAROL", b - u * 3.0 + perp * 6.5 + Vector3(0, 2.6, 0), atan2(u.x, u.z) + PI, Color(1, 0.95, 0.8), 52)
	_box(Vector3(0.15, 2.4, 0.15), b - u * 3.0 + perp * 6.5 + Vector3(0, 1.2, 0), wood, false)
	extra_roads.append([a, b, w, Color(0.3, 0.3, 0.3)])
	bridges.append([a, b, h])
