extends Node3D
static var prof_on := false
static var prof_us := 0
## Ilhas pequenas no mar (Lote 23): coqueiros, uma caverna de pedra com baú de tesouro dentro,
## um baú afundado no leito ao lado de cada ilha (precisa mergulhar), animais na ilha (javali hostil,
## caranguejos e tartarugas amigáveis) e no fundo (moreias e barracudas hostis — só o arpão as atinge).
## Também o quiosque "MERGULHO & PRAIA" na praia principal (roupa de praia, roupa de mergulho, arpão).

const M := preload("res://scripts/mats.gd")
const CM := preload("res://scripts/carmodel.gd")
const FX := preload("res://scripts/fx.gd")
const W2 := preload("res://scripts/world2.gd")

var main: Node3D
var body: StaticBody3D
var chests: Array = []      # {node, lid, pos, cash, open, t, under}
var animals: Array = []
var shop_pos := Vector3.ZERO
var rng := RandomNumberGenerator.new()

func setup(m: Node3D) -> void:
	main = m
	rng.seed = 2323
	body = StaticBody3D.new()
	add_child(body)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in W2.ISLETS:
		_islet(st, r)
	_kiosk(st)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	add_child(mi)
	_seabed()
	spawn_animals()

func _solid(st: SurfaceTool, size: Vector3, pos: Vector3, col: Color, collide := true, rot := 0.0) -> void:
	if rot == 0.0:
		CM._box(st, size, pos, col)
	else:
		var bm := BoxMesh.new()
		bm.size = size
		CM._prim(st, bm, Transform3D(Basis(Vector3.UP, rot), pos), col)
	if collide:
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = size
		cs.shape = bx
		cs.transform = Transform3D(Basis(Vector3.UP, rot), pos)
		body.add_child(cs)

## morros das ilhotas: [centro (x,z), raio, altura, fase do relevo, retângulo do buraco da caverna]
var hills: Array = []
var caves: Array = []        # [centro, yaw] (testes)

func _hill_raw(hl: Array, x: float, z: float) -> float:
	var c: Vector2 = hl[0]
	var d := Vector2(x, z).distance_to(c)
	var R: float = hl[1]
	if d >= R:
		return 0.0
	var env := (cos(PI * d / R) + 1.0) * 0.5
	var ph: float = hl[3]
	var n := 1.0 + 0.12 * sin(x * 0.23 + ph) * cos(z * 0.19 - ph) + 0.05 * sin(x * 0.51 - z * 0.37 + ph * 2.0)
	return float(hl[2]) * env * n

func _in_hole(hl: Array, x: float, z: float) -> bool:
	for hr in hl[4]:
		if (hr as Rect2).has_point(Vector2(x, z)):
			return true
	return false

## retângulo (alinhado aos eixos) de um retângulo local da caverna girado por yaw (múltiplo de 90°)
func _lrect(c: Vector2, yaw: float, x0: float, x1: float, z0: float, z1: float) -> Rect2:
	var b := Basis(Vector3.UP, yaw)
	var out := Rect2()
	var first := true
	for lp in [Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1)]:
		var w: Vector3 = b * lp
		var p := Vector2(c.x + w.x, c.y + w.z)
		if first:
			out = Rect2(p, Vector2.ZERO)
			first = false
		else:
			out = out.expand(p)
	return out

## altura do chão das ilhotas (morro); dentro do buraco da caverna o chão é 0
func ground_h(x: float, z: float) -> float:
	var h := 0.0
	for hl in hills:
		if _in_hole(hl, x, z):
			continue
		var hr := _hill_raw(hl, x, z)
		# por cima da câmara/corredor a terra nunca fica abaixo do teto de pedra (não atravessa a caverna)
		if hl.size() > 5 and hr > 0.0:
			var inner: Array = hl[5]
			if inner.size() > 1:
				if (inner[0] as Rect2).grow(0.8).has_point(Vector2(x, z)):
					hr = maxf(hr, 4.35)
				elif (inner[1] as Rect2).grow(0.8).has_point(Vector2(x, z)):
					hr = maxf(hr, 3.25)
		h = maxf(h, hr)
	return h

func _islet(st: SurfaceTool, r: Rect2) -> void:
	var c := Vector3(r.get_center().x, 0, r.get_center().y)
	var sand := Color(0.86, 0.78, 0.55)
	# faixa de areia em volta (o chão de grama vem da cidade; a borda de costão vem do world2)
	_solid(st, Vector3(r.size.x, 0.06, 6.0), Vector3(c.x, 0.01, r.position.y + 3.0), sand, false)
	_solid(st, Vector3(r.size.x, 0.06, 6.0), Vector3(c.x, 0.01, r.end.y - 3.0), sand, false)
	_solid(st, Vector3(6.0, 0.06, r.size.y), Vector3(r.position.x + 3.0, 0.01, c.z), sand, false)
	_solid(st, Vector3(6.0, 0.06, r.size.y), Vector3(r.end.x - 3.0, 0.01, c.z), sand, false)
	# ---- morro no meio da ilha (relevo irregular) com a caverna escondida na encosta
	var hc := Vector2(c.x + rng.randf_range(-6.0, 6.0), c.z + rng.randf_range(-5.0, 5.0))
	# morro mais largo e mais baixo (encosta ~17–30°: dá para subir a pé e de carro)
	var R: float = minf(r.size.x, r.size.y) * 0.46
	var H := rng.randf_range(9.0, 12.5) * 0.6
	var hl := [hc, R, H, rng.randf() * TAU, [], []]
	# caverna na encosta, boca virada para fora (para o mar aberto), longe do centro do mapa
	var out := Vector2(c.x, c.z).normalized()
	var ed := Vector2(signf(out.x), 0.0) if absf(out.x) > absf(out.y) else Vector2(0.0, signf(out.y))
	if rng.randf() < 0.5:
		ed = Vector2(-ed.y, ed.x)          # às vezes de lado (ainda mais escondida)
	var cc2: Vector2 = hc + ed * R * 0.32
	var yaw := atan2(-ed.x, -ed.y)          # local −z = direção da boca
	# buraco no morro só onde ficam a câmara e o corredor (as paredes de pedra cobrem a borda)
	# o morro cobre a caverna (só a boca fica aberta, entre pedras); a câmara e o corredor ficam
	# dentro do morro, com paredes e teto próprios
	var inner := [_lrect(cc2, yaw, -6.1, 6.1, -5.6, 5.6), _lrect(cc2, yaw, -2.4, 2.4, -13.1, -5.4)]
	var hole: Rect2 = (inner[0] as Rect2).merge(inner[1])
	var top_h := 0.0
	hl[4] = [_lrect(cc2, yaw, -1.4, 1.4, -13.6, -10.2)]
	hl[5] = inner
	hills.append(hl)
	_hill_mesh(hl)
	var cave := Vector3(cc2.x, 0, cc2.y)
	_cave(st, cave, yaw, maxf(top_h, 4.4))
	caves.append([cave, yaw])
	# ---- vegetação: mata densa (arbustos sem colisão), árvores de copa no morro, coqueiros na praia
	var bush_c := [Color(0.16, 0.38, 0.14), Color(0.22, 0.45, 0.16), Color(0.12, 0.3, 0.12), Color(0.3, 0.5, 0.2)]
	for k in 70:
		var p := Vector3(rng.randf_range(r.position.x + 7.0, r.end.x - 7.0), 0, rng.randf_range(r.position.y + 7.0, r.end.y - 7.0))
		if _in_hole(hl, p.x, p.z):
			continue
		p.y = ground_h(p.x, p.z)
		var sz := rng.randf_range(1.2, 2.6)
		CM._ell(st, p + Vector3(0, sz * 0.35, 0), Vector3(sz, sz * 0.75, sz * 1.1), bush_c[k % bush_c.size()].lightened(rng.randf_range(-0.05, 0.08)))
	# a boca da caverna fica atrás de uma moita fechada e de uma pedra grande
	var mouth := cave + Vector3(ed.x, 0, ed.y) * 13.5
	for k in 7:
		var bp := mouth + Vector3(rng.randf_range(-3.5, 3.5), 0, rng.randf_range(-3.5, 3.5))
		var bs := rng.randf_range(1.8, 2.8)
		CM._ell(st, bp + Vector3(0, bs * 0.4, 0), Vector3(bs, bs * 0.85, bs), bush_c[k % 3])
	_solid(st, Vector3(3.4, 2.8, 2.4), mouth + Vector3(ed.x, 0, ed.y) * 2.6 + Vector3(ed.y * 2.0, 1.3, -ed.x * 2.0), Color(0.4, 0.38, 0.35), true, yaw + 0.4)
	for k in 16:
		var p2 := Vector3(rng.randf_range(r.position.x + 9.0, r.end.x - 9.0), 0, rng.randf_range(r.position.y + 9.0, r.end.y - 9.0))
		if hole.grow(2.0).has_point(Vector2(p2.x, p2.z)) or Vector2(p2.x, p2.z).distance_to(hc) > R * 0.95:
			continue
		p2.y = ground_h(p2.x, p2.z)
		var th := rng.randf_range(3.5, 5.5)
		_solid(st, Vector3(0.45, th, 0.45), p2 + Vector3(0, th * 0.5, 0), Color(0.36, 0.25, 0.15), true)
		CM._ell(st, p2 + Vector3(0, th + 0.6, 0), Vector3(3.6, 2.4, 3.6), Color(0.18, 0.42, 0.15).lightened(rng.randf_range(-0.05, 0.06)))
		CM._ell(st, p2 + Vector3(0.6, th + 1.6, 0.3), Vector3(2.4, 1.8, 2.4), Color(0.22, 0.48, 0.18))
	for k in 10:
		var p := Vector3(rng.randf_range(r.position.x + 5.0, r.end.x - 5.0), 0, rng.randf_range(r.position.y + 5.0, r.end.y - 5.0))
		if Vector2(p.x, p.z).distance_to(hc) < R * 0.85 or _on_road(p, 2.5):
			continue
		var h := rng.randf_range(5.5, 8.0)
		for q in 5:
			_solid(st, Vector3(0.32 - q * 0.03, h / 5.0, 0.32 - q * 0.03), p + Vector3(q * 0.1, h / 5.0 * (q + 0.5), 0), Color(0.45, 0.33, 0.2), q == 0)
		for a in 6:
			_solid(st, Vector3(3.2, 0.08, 0.6), p + Vector3(0.5 + cos(a * 1.05) * 1.5, h + 0.1, sin(a * 1.05) * 1.5), Color(0.2, 0.5, 0.18), false, -a * 1.05)
	# pedras soltas pelo morro
	for k in 10:
		var p3 := Vector3(hc.x + rng.randf_range(-R, R) * 0.8, 0, hc.y + rng.randf_range(-R, R) * 0.8)
		if hole.grow(2.0).has_point(Vector2(p3.x, p3.z)):
			continue
		p3.y = ground_h(p3.x, p3.z)
		var rs := rng.randf_range(1.0, 2.4)
		_solid(st, Vector3(rs, rs * 0.7, rs * 0.9), p3 + Vector3(0, rs * 0.2, 0), Color(0.45, 0.43, 0.4).lightened(rng.randf_range(-0.06, 0.06)), rs > 1.6, rng.randf() * PI)
	# baú afundado ao lado da ilha (leito a −12 m)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var up := Vector3(c.x + side * (r.size.x * 0.5 + 38.0), W2.SEA_FLOOR, c.z + rng.randf_range(-15.0, 15.0))
	_chest(up, rng.randf() * TAU, true, rng.randi_range(1500, 4200))
	for k in 4:
		_solid(st, Vector3(rng.randf_range(1.5, 4.0), 0.4, rng.randf_range(0.6, 1.4)), up + Vector3(rng.randf_range(-6, 6), 0.2, rng.randf_range(-6, 6)), Color(0.3, 0.22, 0.14), false, rng.randf() * PI)

## malha do morro (cor por vértice: grama embaixo, pedra nas partes íngremes) + colisão
func _hill_mesh(hl: Array) -> void:
	var c: Vector2 = hl[0]
	var R: float = hl[1]
	var step := 2.5
	var n := int(R * 2.0 / step) + 1
	var o := c - Vector2(R, R)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for i in n:
		for j in n:
			var q := []
			var skip := true
			for v in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				var px: float = o.x + v.x * step
				var pz: float = o.y + v.y * step
				var hh := ground_h(px, pz)
				if hh > 0.05:
					skip = false
				q.append(Vector3(px, hh, pz))
			if skip:
				continue
			for k in [0, 1, 2, 0, 2, 3]:
				var pv: Vector3 = q[k]
				var e := 0.6
				var nx := ground_h(pv.x - e, pv.z) - ground_h(pv.x + e, pv.z)
				var nz := ground_h(pv.x, pv.z - e) - ground_h(pv.x, pv.z + e)
				var nrm := Vector3(nx, 2.0 * e, nz).normalized()
				var steep := 1.0 - nrm.y
				var col := Color(0.24, 0.42, 0.17).lerp(Color(0.42, 0.4, 0.36), clampf(steep * 3.0, 0.0, 1.0))
				col = col.lerp(Color(0.46, 0.44, 0.38), clampf((pv.y - float(hl[2]) * 0.85) * 0.3, 0.0, 0.35))
				st.set_color(col)
				st.set_normal(nrm)
				st.add_vertex(pv)
				faces.append(pv)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var hm := StandardMaterial3D.new()
	hm.vertex_color_use_as_albedo = true
	hm.roughness = 1.0
	hm.metallic_specular = 0.08
	mi.material_override = hm
	add_child(mi)
	var cs := CollisionShape3D.new()
	var tri := ConcavePolygonShape3D.new()
	tri.set_faces(faces)
	tri.backface_collision = true
	cs.shape = tri
	body.add_child(cs)

## caverna de verdade dentro do morro: corredor estreito e baixo que leva a uma câmara escura com o baú
## (paredes grossas de pedra da altura do morro; cogumelos que brilham lá dentro)
func _cave(st: SurfaceTool, cc: Vector3, yaw: float, top: float) -> void:
	var rock := Color(0.38, 0.36, 0.33)
	var b := Basis(Vector3.UP, yaw)
	var put := func(size: Vector3, lp: Vector3, col: Color, collide := true) -> void:
		_solid(st, size, cc + b * lp, col, collide, yaw)
	var wh := 4.2
	put.call(Vector3(12.0, wh, 2.0), Vector3(0, wh * 0.5, 4.5), rock)                     # fundo
	put.call(Vector3(2.0, wh, 11.0), Vector3(-5.0, wh * 0.5, 0), rock)                    # lados
	put.call(Vector3(2.0, wh, 11.0), Vector3(5.0, wh * 0.5, 0), rock)
	put.call(Vector3(5.1, wh, 2.0), Vector3(-3.45, wh * 0.5, -4.5), rock)                 # frente com passagem de 1,8 m
	put.call(Vector3(5.1, wh, 2.0), Vector3(3.45, wh * 0.5, -4.5), rock)
	put.call(Vector3(12.0, 1.0, 11.0), Vector3(0, 3.7, 0), rock.darkened(0.15))          # teto
	put.call(Vector3(2.2, 1.2, 2.0), Vector3(0, 3.6, -4.5), rock)                         # verga da passagem
	# corredor estreito e baixo (1,8 m × 2,4 m) até a boca
	put.call(Vector3(1.4, 3.0, 7.6), Vector3(-1.6, 1.5, -9.3), rock)
	put.call(Vector3(1.4, 3.0, 7.6), Vector3(1.6, 1.5, -9.3), rock)
	put.call(Vector3(4.6, 0.7, 7.6), Vector3(0, 2.75, -9.3), rock.darkened(0.12))
	put.call(Vector3(8.0, 0.05, 9.0), Vector3(0, 0.03, 0), Color(0.25, 0.23, 0.2), false)        # chão escuro
	put.call(Vector3(1.8, 0.05, 7.6), Vector3(0, 0.03, -9.3), Color(0.28, 0.26, 0.22), false)
	# boca: fenda entre pedras grandes na encosta
	put.call(Vector3(2.4, 3.6, 2.6), Vector3(-2.5, 1.6, -12.6), rock.lightened(0.04))
	put.call(Vector3(2.4, 3.2, 2.6), Vector3(2.5, 1.4, -12.6), rock.lightened(0.02))
	put.call(Vector3(6.4, 1.8, 2.4), Vector3(0, 3.3, -12.4), rock)
	# cogumelos que brilham (dá para enxergar o baú no escuro)
	var glow := M.emissive(Color(0.35, 1.0, 0.7), 2.2)
	for k in 6:
		var gm := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.12
		sm.is_hemisphere = true
		gm.mesh = sm
		gm.material_override = glow
		add_child(gm)
		gm.global_position = cc + b * Vector3(rng.randf_range(-3.5, 3.5), 0.05, rng.randf_range(-3.5, 3.0))
	var lt := OmniLight3D.new()
	lt.light_color = Color(0.45, 1.0, 0.75)
	lt.light_energy = 0.9
	lt.omni_range = 7.0
	lt.add_to_group("lim_light")
	add_child(lt)
	lt.global_position = cc + Vector3(0, 1.2, 0)
	_chest(cc + b * Vector3(0, 0.0, 2.6), yaw + PI, false, rng.randi_range(900, 2600))

func _on_road(p: Vector3, margin: float) -> bool:
	for rd in main.city.extra_roads:
		var a: Vector3 = rd[0]
		var b: Vector3 = rd[1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var t := clampf(Vector2(p.x - a.x, p.z - a.z).dot(ab) / maxf(ab.length_squared(), 0.01), 0.0, 1.0)
		if Vector2(p.x, p.z).distance_to(Vector2(a.x, a.z) + ab * t) < float(rd[2]) * 0.5 + margin:
			return true
	return false

func _chest(pos: Vector3, yaw: float, under: bool, cash: int) -> void:
	var n := Node3D.new()
	add_child(n)
	n.position = pos
	n.rotation.y = yaw
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	CM._box(st, Vector3(1.1, 0.55, 0.7), Vector3(0, 0.28, 0), Color(0.42, 0.26, 0.12))
	for x in [-0.45, 0.45]:
		CM._box(st, Vector3(0.06, 0.57, 0.72), Vector3(x, 0.28, 0), Color(0.75, 0.6, 0.2))
	CM._box(st, Vector3(0.9, 0.08, 0.5), Vector3(0, 0.56, 0), Color(1.0, 0.82, 0.25))      # ouro aparecendo
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	n.add_child(mi)
	var lid := Node3D.new()
	lid.position = Vector3(0, 0.56, -0.35)
	n.add_child(lid)
	var lst := SurfaceTool.new()
	lst.begin(Mesh.PRIMITIVE_TRIANGLES)
	CM._box(lst, Vector3(1.12, 0.22, 0.72), Vector3(0, 0.11, 0.35), Color(0.38, 0.23, 0.1))
	CM._box(lst, Vector3(0.14, 0.14, 0.05), Vector3(0, 0.02, 0.72), Color(0.85, 0.7, 0.25))
	var lm := MeshInstance3D.new()
	lm.mesh = lst.commit()
	lm.material_override = CM.vc_mat()
	lid.add_child(lm)
	chests.append({"node": n, "lid": lid, "pos": pos, "cash": cash, "base": cash, "open": false, "t": 0.0, "under": under})

## loja de praia na areia, perto do píer
func _kiosk(st: SurfaceTool) -> void:
	var p := Vector3(W2.SHORE_X - 24.0, 1.1, 74.0)
	shop_pos = p + Vector3(0, 0, -3.2)
	_solid(st, Vector3(6.0, 2.6, 4.0), p + Vector3(0, 1.3, 0.6), Color(0.15, 0.55, 0.75))
	_solid(st, Vector3(6.6, 0.25, 5.2), p + Vector3(0, 2.75, 0), Color(0.95, 0.95, 0.9), false)
	_solid(st, Vector3(6.0, 1.0, 0.5), p + Vector3(0, 0.5, -1.6), Color(0.9, 0.85, 0.7))       # balcão
	for x in [-2.5, 0.0, 2.5]:
		_solid(st, Vector3(0.6, 1.0, 0.1), p + Vector3(x, 1.8, -1.45), Color(0.05, 0.07, 0.12), false)   # roupas de mergulho penduradas
	_solid(st, Vector3(0.1, 0.1, 1.4), p + Vector3(1.2, 1.15, -1.7), Color(0.75, 0.75, 0.78), false)    # arpão no balcão
	var lb := Label3D.new()
	lb.text = "MERGULHO & PRAIA"
	lb.font_size = 110
	lb.pixel_size = 0.01
	lb.outline_size = 12
	lb.modulate = Color(1, 0.9, 0.3)
	lb.position = p + Vector3(0, 3.3, -2.0)
	lb.rotation.y = PI
	add_child(lb)

# ---------------------------------------------------------------- fundo do mar (Lote 55)
## Naufrágios, esqueletos e corpos decompostos, animais mortos (esqueleto de baleia, tubarão,
## tartaruga, peixes), ruínas com colunas e algas, e baús de tesouro (ABRIR mergulhando).
## Cada lugar é 1 malha (cor por vértice) que só aparece a <110 m; sorteio próprio (não mexe no
## resto das ilhotas). sea_sites = [{pos, kind}] para os testes.
var sea_sites: Array = []
var _sr := RandomNumberGenerator.new()
const BONE := Color(0.8, 0.76, 0.62)
const WRECK_W := Color(0.26, 0.2, 0.14)
const ALGAE := Color(0.18, 0.42, 0.2)

func _sea_spot(min_sd: float, max_sd: float) -> Vector3:
	var w2 = main.world2
	for _i in 200:
		var x := _sr.randf_range(-1300.0, 1300.0)
		var z := _sr.randf_range(-1300.0, 1300.0)
		if not w2.is_water(x, z):
			continue
		var sd: float = w2.sea_dist(x, z)
		if sd < min_sd or sd > max_sd:
			continue
		# longe da ponte da base e de outros lugares
		if absf(x - (W2.BASE.end.x - 22.0)) < 30.0 and z > 410.0 and z < W2.BASE.position.y + 10.0:
			continue
		var ok := true
		for ss in sea_sites:
			if Vector2(ss.pos.x - x, ss.pos.z - z).length() < 60.0:
				ok = false
				break
		if ok:
			var fy: float = w2.floor_y(x) if x > W2.SHORE_X else W2.SEA_FLOOR
			return Vector3(x, minf(fy, W2.SEA_FLOOR) if sd > 30.0 else fy, z)
	return Vector3.INF

func _sea_mesh(st: SurfaceTool, at: Vector3, kind: String) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 110.0
	add_child(mi)
	sea_sites.append({"pos": at, "kind": kind})
	if OS.get_environment("SEADBG") != "":
		print("SEAM ", kind, " ", mi.mesh.get_aabb() if mi.mesh else "null")

## peça girada/inclinada (caixa) no espaço do lugar
func _pc(st: SurfaceTool, base: Transform3D, size: Vector3, pos: Vector3, rot: Vector3, col: Color) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	CM._prim(st, bm, base * Transform3D(Basis.from_euler(rot), pos), col)

func _seabed() -> void:
	_sr.seed = 5511
	for k in 5:
		var p := _sea_spot(90.0, 800.0)
		if p != Vector3.INF:
			_wreck(p, _sr.randf() * TAU, k)
	for k in 3:
		var p := _sea_spot(70.0, 600.0)
		if p != Vector3.INF:
			_ruins(p, _sr.randf() * TAU)
	for k in 2:
		var p := _sea_spot(120.0, 900.0)
		if p != Vector3.INF:
			_whale_bones(p, _sr.randf() * TAU)
	for k in 9:
		var p := _sea_spot(40.0, 700.0)
		if p != Vector3.INF:
			_remains(p, _sr.randf() * TAU, k)
	for k in 6:
		var p := _sea_spot(40.0, 700.0)
		if p != Vector3.INF:
			_dead_animal(p, _sr.randf() * TAU, k % 3)
	for k in 4:
		var p := _sea_spot(60.0, 850.0)
		if p != Vector3.INF:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_kelp(st, Transform3D(Basis(), p), 6)
			_sea_mesh(st, p, "bau")
			_chest(p + Vector3(0, 0.02, 0), _sr.randf() * TAU, true, _sr.randi_range(1200, 4500))
	if OS.get_environment("SEADBG") != "":
		for ss in sea_sites:
			print("SEA ", ss.kind, " ", ss.pos.snapped(Vector3.ONE * 0.1))

func _kelp(st: SurfaceTool, base: Transform3D, n: int) -> void:
	for i in n:
		var a := _sr.randf() * TAU
		var r := _sr.randf_range(2.0, 6.0)
		var h := _sr.randf_range(1.5, 4.5)
		_pc(st, base, Vector3(0.12, h, 0.05), Vector3(cos(a) * r, h * 0.5, sin(a) * r), Vector3(_sr.randf_range(-0.2, 0.2), a, _sr.randf_range(-0.2, 0.2)), ALGAE.darkened(_sr.randf() * 0.3))

## barco naufragado: casco inclinado e partido, mastro caído, tábuas, cabine; às vezes um baú dentro
func _wreck(p: Vector3, yaw: float, k: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, 0.32), p + Vector3(0, 0.6, 0))
	var L := _sr.randf_range(12.0, 18.0)
	var W := L * 0.28
	var wc := WRECK_W.lerp(Color(0.35, 0.3, 0.22), _sr.randf())
	_pc(st, base, Vector3(0.8, 0.7, L), Vector3.ZERO, Vector3.ZERO, wc.darkened(0.3))                      # quilha
	for sx in [-1.0, 1.0]:
		# costado em 3 tábuas largas, a de trás quebrada
		for j in 3:
			var zz := (j - 1) * L / 3.0
			var hh := 2.6 if j < 2 or sx > 0.0 else 1.2
			_pc(st, base, Vector3(0.3, hh, L / 3.0 - 0.2), Vector3(sx * W * 0.5, hh * 0.5, zz), Vector3(0, 0, -sx * 0.25), wc)
	_pc(st, base, Vector3(W * 0.8, 2.4, 1.6), Vector3(0, 1.2, L * 0.5 + 0.4), Vector3(0.5, PI * 0.25, 0), wc)          # proa
	for j in 7:
		if _sr.randf() < 0.35:
			continue            # convés com buracos
		_pc(st, base, Vector3(W - 0.2, 0.12, 0.9), Vector3(0, 2.3, -L * 0.4 + j * L * 0.13), Vector3(_sr.randf_range(-0.1, 0.1), 0, 0), wc.lightened(0.1))
	_pc(st, base, Vector3(W * 0.6, 1.8, 3.0), Vector3(0, 3.2, -L * 0.25), Vector3.ZERO, wc.lightened(0.05))           # cabine
	_pc(st, base, Vector3(W * 0.62, 0.5, 0.06), Vector3(0, 3.4, -L * 0.25 + 1.52), Vector3.ZERO, Color(0.06, 0.08, 0.1)) # janela
	# mastro caído na areia ao lado
	var mt := Transform3D(Basis(Vector3.UP, yaw), p)
	_pc(st, mt, Vector3(0.35, 0.35, L * 0.7), Vector3(W * 1.2, 0.2, 0), Vector3(0, 0.4, 0.15), wc.darkened(0.15))
	_pc(st, mt, Vector3(0.2, 0.2, 4.0), Vector3(W * 1.2 + 1.0, 0.15, -2.0), Vector3(0, 1.4, 0), wc.darkened(0.15))
	for j in 6:
		_pc(st, mt, Vector3(0.6, 0.1, _sr.randf_range(1.2, 2.6)), Vector3(_sr.randf_range(-9.0, 9.0), 0.06, _sr.randf_range(-9.0, 9.0)), Vector3(0, _sr.randf() * TAU, 0), wc)
	# âncora
	_pc(st, mt, Vector3(0.18, 2.0, 0.18), Vector3(-W * 1.3, 0.2, L * 0.3), Vector3(PI * 0.5, 0.6, 0), Color(0.25, 0.22, 0.2))
	_pc(st, mt, Vector3(1.4, 0.18, 0.18), Vector3(-W * 1.3 - 0.6, 0.2, L * 0.3 + 0.8), Vector3(0, 0.6, 0), Color(0.25, 0.22, 0.2))
	_kelp(st, mt, 8)
	if k % 2 == 0:
		_remains_st(st, mt * Transform3D(Basis(), Vector3(-W * 0.9, 0, -L * 0.4)), 0.0, true)
	_sea_mesh(st, p, "naufragio")
	# colisão aproximada do casco (só giro no eixo Y)
	_solid_noview(Vector3(W, 2.2, L), p + Vector3(0, 1.2, 0), yaw)
	if k < 3:
		_chest(p + Basis(Vector3.UP, yaw) * Vector3(W * 1.4, 0.02, -L * 0.2), yaw, true, _sr.randi_range(2500, 6000))

func _solid_noview(size: Vector3, pos: Vector3, rot: float) -> void:
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	cs.shape = bx
	cs.transform = Transform3D(Basis(Vector3.UP, rot), pos)
	body.add_child(cs)

## ruínas: piso de pedra, colunas inteiras e quebradas, coluna caída, arco, cabeça de estátua
func _ruins(p: Vector3, yaw: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := Transform3D(Basis(Vector3.UP, yaw), p)
	var stone := Color(0.55, 0.55, 0.5)
	_pc(st, b, Vector3(14.0, 0.4, 10.0), Vector3(0, 0.2, 0), Vector3(0, 0, 0.03), stone.darkened(0.15))
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.45
	cyl.bottom_radius = 0.5
	cyl.radial_segments = 8
	for i in 6:
		var x := -5.5 + (i % 3) * 5.5
		var z := -3.5 if i < 3 else 3.5
		var h := 5.0 if (i * 7) % 3 != 0 else _sr.randf_range(1.2, 2.8)
		cyl.height = h
		CM._prim(st, cyl, b * Transform3D(Basis(), Vector3(x, 0.4 + h * 0.5, z)), stone.lerp(ALGAE, _sr.randf() * 0.25))
		if h > 4.0:
			_pc(st, b, Vector3(1.3, 0.35, 1.3), Vector3(x, 0.4 + h + 0.18, z), Vector3.ZERO, stone)
	cyl.height = 5.0
	CM._prim(st, cyl, b * Transform3D(Basis(Vector3.FORWARD, PI * 0.5) * Basis(Vector3.UP, 0.3), Vector3(2.0, 0.9, 7.5)), stone.darkened(0.1))   # caída
	_pc(st, b, Vector3(12.4, 0.8, 1.4), Vector3(0, 5.8, -3.5), Vector3(0, 0, 0.06), stone)       # viga ainda de pé
	# muro partido e arco
	for j in 4:
		_pc(st, b, Vector3(2.0, _sr.randf_range(1.0, 3.2), 0.6), Vector3(-8.0, 1.0, -4.0 + j * 2.1), Vector3(0, PI * 0.5, _sr.randf_range(-0.1, 0.1)), stone.darkened(0.2))
	_pc(st, b, Vector3(0.8, 4.0, 0.8), Vector3(8.5, 2.0, -1.5), Vector3.ZERO, stone)
	_pc(st, b, Vector3(0.8, 4.0, 0.8), Vector3(8.5, 2.0, 1.5), Vector3.ZERO, stone)
	_pc(st, b, Vector3(0.8, 0.8, 3.8), Vector3(8.5, 4.3, 0), Vector3.ZERO, stone)
	# cabeça de estátua tombada
	CM._ell(st, b * Vector3(4.0, 1.2, 6.5), Vector3(1.2, 1.4, 1.1), stone.lightened(0.05))
	_pc(st, b, Vector3(0.5, 0.3, 0.25), Vector3(4.0, 1.3, 7.55), Vector3(0, 0, 0.3), stone.darkened(0.3))
	_kelp(st, b, 14)
	_sea_mesh(st, p, "ruinas")
	_solid_noview(Vector3(14.0, 0.5, 10.0), p + Vector3(0, 0.25, 0), yaw)
	_chest(b * Vector3(0, 0.42, 0), yaw, true, _sr.randi_range(3000, 7000))

## esqueleto de baleia: coluna de vértebras, costelas em arco, crânio e mandíbulas
func _whale_bones(p: Vector3, yaw: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := Transform3D(Basis(Vector3.UP, yaw), p)
	for i in 22:
		var z := -10.0 + i * 0.9
		var sz := 0.75 - absf(i - 8.0) * 0.025
		_pc(st, b, Vector3(sz, sz, 0.6), Vector3(0, 1.6 - i * 0.04, z), Vector3(0, 0, _sr.randf_range(-0.1, 0.1)), BONE.darkened(_sr.randf() * 0.15))
	for i in 11:
		var z := -7.0 + i * 1.0
		var r := 2.4 - absf(i - 4.0) * 0.12
		for sx in [-1.0, 1.0]:
			for seg in 4:
				var a0 := 0.2 + seg * 0.42
				var c := Vector3(sx * sin(a0) * r, 1.5 - (1.0 - cos(a0)) * r, z)
				_pc(st, b, Vector3(0.16, 0.95, 0.18), c, Vector3(0, 0, sx * (a0 + 0.2)), BONE)
	CM._ell(st, b * Vector3(0, 1.0, 11.5), Vector3(1.6, 0.9, 2.8), BONE.lightened(0.05))
	for sx in [-1.0, 1.0]:
		_pc(st, b, Vector3(0.3, 0.3, 6.0), Vector3(sx * 1.4, 0.2, 14.0), Vector3(0, sx * -0.12, 0), BONE)
	_kelp(st, b, 6)
	_sea_mesh(st, p, "baleia")

## restos humanos: esqueleto deitado ou corpo decomposto (carne cinza-esverdeada e trapos)
func _remains(p: Vector3, yaw: float, k: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := Transform3D(Basis(Vector3.UP, yaw), p)
	_remains_st(st, b, yaw, k % 3 != 0)
	if k % 4 == 1:
		_remains_st(st, b * Transform3D(Basis(Vector3.UP, 1.9), Vector3(2.2, 0, 1.4)), 0.0, true)
	_kelp(st, b, 3)
	_sea_mesh(st, p, "corpo")

func _remains_st(st: SurfaceTool, b: Transform3D, _yaw: float, bones: bool) -> void:
	var rot := Color(0.42, 0.46, 0.36)
	var rag: Color = [Color(0.2, 0.22, 0.3), Color(0.35, 0.18, 0.15), Color(0.28, 0.28, 0.24)][_sr.randi() % 3]
	var c := BONE if bones else rot
	CM._ell(st, b * Vector3(0, 0.14, 0.95), Vector3(0.2, 0.2, 0.24), BONE)                    # crânio
	_pc(st, b, Vector3(0.12, 0.06, 0.06), Vector3(0.06, 0.2, 1.1), Vector3.ZERO, Color(0.1, 0.1, 0.08))   # órbita
	_pc(st, b, Vector3(0.08, 0.08, 0.6), Vector3(0, 0.08, 0.45), Vector3.ZERO, BONE)          # coluna
	for i in 5:
		for sx in [-1.0, 1.0]:
			_pc(st, b, Vector3(0.22, 0.05, 0.05), Vector3(sx * 0.12, 0.12, 0.65 - i * 0.08), Vector3(0, 0, sx * 0.5), c)
	if not bones:
		_pc(st, b, Vector3(0.42, 0.16, 0.55), Vector3(0, 0.1, 0.45), Vector3.ZERO, rot.darkened(0.2))       # o que sobrou da carne
		_pc(st, b, Vector3(0.48, 0.1, 0.4), Vector3(0.02, 0.18, 0.5), Vector3(0, 0.2, 0), rag)            # trapos da roupa
	_pc(st, b, Vector3(0.4, 0.1, 0.15), Vector3(0, 0.08, 0.12), Vector3.ZERO, BONE)          # bacia
	for sx in [-1.0, 1.0]:
		_pc(st, b, Vector3(0.06, 0.06, 0.85), Vector3(sx * 0.13, 0.05, -0.35), Vector3(0, sx * 0.08, 0), c)     # pernas
		_pc(st, b, Vector3(0.05, 0.05, 0.65), Vector3(sx * 0.32, 0.05, 0.55), Vector3(0, sx * -0.4, 0), c)     # braços
	if not bones:
		_pc(st, b, Vector3(0.3, 0.12, 0.5), Vector3(0.12, 0.08, -0.4), Vector3.ZERO, rag.darkened(0.2))

## animais mortos: tubarão de barriga para cima, tartaruga, cardume de esqueletos de peixe
func _dead_animal(p: Vector3, yaw: float, k: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := Transform3D(Basis(Vector3.UP, yaw), p)
	match k:
		0:
			CM._ell(st, b * Vector3(0, 0.6, 0), Vector3(0.8, 0.7, 3.4), Color(0.78, 0.78, 0.74))       # barriga
			CM._ell(st, b * Vector3(0, 0.45, 0), Vector3(0.85, 0.5, 3.3), Color(0.32, 0.35, 0.38))
			_pc(st, b, Vector3(0.08, 0.8, 0.6), Vector3(0, 0.1, 0.1), Vector3(PI, 0, 0), Color(0.3, 0.33, 0.37))
			_pc(st, b, Vector3(0.08, 0.7, 0.5), Vector3(0, 0.7, -1.9), Vector3(0, 0, 0.3), Color(0.3, 0.33, 0.37))
			_pc(st, b, Vector3(0.5, 0.15, 0.6), Vector3(0.4, 1.05, 1.2), Vector3.ZERO, Color(0.4, 0.08, 0.08))   # mordida
		1:
			CM._ell(st, b * Vector3(0, 0.3, 0), Vector3(0.9, 0.35, 1.1), Color(0.3, 0.36, 0.22))     # casco
			CM._ell(st, b * Vector3(0, 0.25, 1.15), Vector3(0.22, 0.2, 0.3), BONE.darkened(0.2))
			for sx in [-1.0, 1.0]:
				_pc(st, b, Vector3(0.5, 0.08, 0.25), Vector3(sx * 0.9, 0.12, 0.5), Vector3(0, sx * 0.4, 0), BONE.darkened(0.25))
		_:
			for i in 7:
				var q := Vector3(_sr.randf_range(-3.0, 3.0), 0.06, _sr.randf_range(-3.0, 3.0))
				var t := Transform3D(Basis(Vector3.UP, _sr.randf() * TAU), q)
				_pc(st, b * t, Vector3(0.04, 0.04, 0.55), Vector3.ZERO, Vector3.ZERO, BONE)
				for j in 4:
					_pc(st, b * t, Vector3(0.18, 0.02, 0.02), Vector3(0, 0, -0.15 + j * 0.1), Vector3.ZERO, BONE)
				CM._ell(st, b * t * Vector3(0, 0.04, 0.32), Vector3(0.06, 0.06, 0.09), BONE)
	_kelp(st, b, 3)
	_sea_mesh(st, p, ["tubarao", "tartaruga", "peixes"][k])

# ---------------------------------------------------------------- baús
func chest_near(pp: Vector3):
	for ch in chests:
		if not ch.open and ch.pos.distance_to(pp) < (2.8 if ch.under else 2.2):
			return ch
	return null

func open_chest(ch) -> void:
	if ch == null or ch.open:
		return
	ch.open = true
	ch.t = 0.0
	ch.lid.rotation.x = -1.6
	main.money += ch.cash
	main.audio.play("cash")
	main.hud.banner("TESOURO!  +$%d" % ch.cash, Color(1, 0.85, 0.2), 3.0)
	FX.sparks(main, ch.pos + Vector3(0, 0.7, 0))

# ---------------------------------------------------------------- animais
class Animal extends Node3D:
	var kind := ""
	var hostile := false
	var water := false
	var hp := 60.0
	var down := false
	var is_animal := true
	var area := Rect2()
	var spd := 1.6
	var goal := Vector3.INF
	var cd := 0.0
	var flee_t := 0.0
	var dead_t := 0.0
	var mn: Node3D
	var mdl: Node3D
	var foe: Node3D = null      # Lote 45 (menu de spawn): outro bicho/inimigo para brigar
	var _lph := 0.0

	func damage(amount: float, dir: Vector3, _gore := false, _src = null, _zone := "torso") -> bool:
		if down:
			return false
		hp -= amount
		FX.blood_burst(mn, global_position + Vector3(0, 0.4, 0), dir, 14)
		if hp <= 0.0:
			down = true
			mdl.rotation.z = PI * 0.5
			mdl.position.y = 0.2
			return true
		if not hostile:
			flee_t = 6.0
		else:
			cd = minf(cd, 0.3)
		return false

	func tick(dt: float, pl: Node3D) -> void:
		if down:
			dead_t += dt
			if water:
				global_position.y = minf(global_position.y + dt * 0.6, mn.world2.WATER_Y - 0.3)   # boia
			return
		cd -= dt
		flee_t -= dt
		var pp: Vector3 = pl.global_position
		var to := pp - global_position
		var d := to.length()
		var want := Vector3.ZERO
		if water:
			# no fundo: só ataca quem está mergulhando perto
			var under: bool = pl.get("underwater") == true
			if hostile and under and d < 13.0 and not mn.combat.dead:
				want = to.normalized() * spd * 2.6
				if d < 1.4 and cd <= 0.0:
					cd = 1.4
					_bite(pl, 14.0 if kind == "moreia" else 10.0)
			else:
				if goal == Vector3.INF or global_position.distance_to(goal) < 1.5:
					goal = Vector3(randf_range(area.position.x, area.end.x), randf_range(mn.world2.SEA_FLOOR + 1.0, mn.world2.WATER_Y - 3.0), randf_range(area.position.y, area.end.y))
				want = (goal - global_position).normalized() * spd
			global_position += want * dt
			global_position.y = clampf(global_position.y, mn.world2.SEA_FLOOR + 0.6, mn.world2.WATER_Y - 1.2)
		else:
			var on_foot: bool = pl.vehicle == null and not pl.swimming and not mn.ai_ignore
			if foe != null and is_instance_valid(foe) and foe.get("down") != true and global_position.distance_to(foe.global_position) < 40.0:
				var tf: Vector3 = foe.global_position - global_position
				want = Vector3(tf.x, 0, tf.z).normalized() * spd * 2.4
				if tf.length() < 1.6 and cd <= 0.0:
					cd = 1.3
					foe.damage(12.0, tf.normalized(), false, null, "leg")
					mn.audio.play("boar" if mn.audio.sounds.has("boar") else "punch", global_position, 0.0)
			elif hostile and on_foot and d < 15.0 and not mn.combat.dead:
				want = Vector3(to.x, 0, to.z).normalized() * spd * 2.4
				if d < 1.5 and cd <= 0.0:
					cd = 1.3
					_bite(pl, 12.0)
			elif flee_t > 0.0 or (not hostile and on_foot and d < 4.5 and Vector2(pl.velocity.x, pl.velocity.z).length() > 3.0):
				flee_t = maxf(flee_t, 0.5)
				want = -Vector3(to.x, 0, to.z).normalized() * spd * 2.2
			else:
				if goal == Vector3.INF or Vector2(global_position.x - goal.x, global_position.z - goal.z).length() < 0.8:
					goal = Vector3(randf_range(area.position.x, area.end.x), 0, randf_range(area.position.y, area.end.y))
					cd = randf_range(0.0, 2.5)
				if cd < 0.0 or hostile:
					want = Vector3(goal.x - global_position.x, 0, goal.z - global_position.z).normalized() * spd
			var np := global_position + want * dt
			np.x = clampf(np.x, area.position.x, area.end.x)
			np.z = clampf(np.z, area.position.y, area.end.y)
			np.y = get_meta("gy") if has_meta("gy") else (mn.islets.ground_h(np.x, np.z) if mn.get("islets") else 0.0) + 0.02
			global_position = np
		# Lote 54: pernas do javali balançam em pares diagonais conforme a velocidade
		if mdl.has_meta("legs"):
			var sp := want.length()
			_lph += dt * (3.0 + sp * 3.2) if sp > 0.1 else 0.0
			var amp := clampf(sp * 0.22, 0.0, 0.6)
			var lgs: Array = mdl.get_meta("legs")
			for i in lgs.size():
				var ph := _lph + (PI if i == 1 or i == 2 else 0.0)
				lgs[i].rotation.x = lerpf(lgs[i].rotation.x, sin(ph) * amp, minf(1.0, dt * 10.0))
		if want.length() > 0.1:
			rotation.y = lerp_angle(rotation.y, atan2(want.x, want.z), minf(1.0, dt * 6.0))
			if water:
				mdl.position.y = sin(Time.get_ticks_msec() * 0.004) * 0.05
			else:
				mdl.position.y = absf(sin(Time.get_ticks_msec() * 0.012)) * 0.04

	func _bite(pl: Node3D, dmg: float) -> void:
		if water:
			mn.hp -= dmg
			mn.hud.flash = 0.25
			mn.audio.play("hit", global_position, -2.0)
			FX.blood_burst(mn, pl.global_position + Vector3(0, 0.6, 0), Vector3.UP, 10)
		else:
			mn.combat.melee_hit_player(dmg, global_position)
		mn.audio.play("boar" if mn.audio.sounds.has("boar") else "punch", global_position, 0.0)

func _model(kind: String) -> Node3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"javali":
			return _boar()
		"caranguejo":
			var rd := Color(0.85, 0.25, 0.12)
			CM._ell(st, Vector3(0, 0.12, 0), Vector3(0.22, 0.08, 0.16), rd)
			for x in [-0.28, 0.28]:
				CM._ell(st, Vector3(x, 0.12, 0.16), Vector3(0.09, 0.05, 0.07), rd.lightened(0.1))
			for k in 3:
				for x in [-0.22, 0.22]:
					CM._box(st, Vector3(0.18, 0.025, 0.025), Vector3(x, 0.06, -0.08 + k * 0.08), rd.darkened(0.2))
		"tartaruga":
			CM._ell(st, Vector3(0, 0.22, 0), Vector3(0.45, 0.2, 0.55), Color(0.3, 0.45, 0.22))
			CM._ell(st, Vector3(0, 0.2, 0.62), Vector3(0.12, 0.1, 0.16), Color(0.55, 0.6, 0.35))
			for p in [Vector3(-0.38, 0.1, 0.35), Vector3(0.38, 0.1, 0.35), Vector3(-0.38, 0.1, -0.35), Vector3(0.38, 0.1, -0.35)]:
				CM._ell(st, p, Vector3(0.14, 0.05, 0.1), Color(0.55, 0.6, 0.35))
		"moreia":
			for k in 7:
				CM._ell(st, Vector3(sin(k * 0.9) * 0.08, 0, 0.9 - k * 0.3), Vector3(0.12, 0.14, 0.2), Color(0.32, 0.36, 0.15).darkened(k * 0.03))
			CM._box(st, Vector3(0.1, 0.04, 0.12), Vector3(0, -0.06, 1.05), Color(0.9, 0.85, 0.7))
		"barracuda":
			CM._ell(st, Vector3(0, 0, 0), Vector3(0.14, 0.18, 0.9), Color(0.7, 0.74, 0.78))
			CM._box(st, Vector3(0.02, 0.3, 0.25), Vector3(0, 0.0, -0.95), Color(0.45, 0.5, 0.55))
			CM._box(st, Vector3(0.02, 0.18, 0.15), Vector3(0, 0.2, 0.0), Color(0.45, 0.5, 0.55))
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	n.add_child(mi)
	return n

## Lote 54: javali refeito — corpo pesado na frente (ombros altos), crina escura no lombo, focinho
## comprido com disco rosado e narinas, presas curvas, orelhas pontudas, olhos pequenos, rabo com
## tufo e 4 pernas articuladas (nós próprios, balançam ao andar). Malhas em cache (todos iguais).
static var _boar_body: Mesh
static var _boar_leg: Array = []
static var _hsph: SphereMesh
static func _ellr(st: SurfaceTool, pos: Vector3, size: Vector3, rot: Vector3, col: Color) -> void:
	if _hsph == null:
		_hsph = SphereMesh.new()
		_hsph.radius = 0.5
		_hsph.height = 1.0
		_hsph.radial_segments = 14
		_hsph.rings = 8
	var b := Basis.from_euler(rot) * Basis().scaled(size)
	CM._prim(st, _hsph, Transform3D(b, pos), col)

static func _boar_meshes() -> void:
	if _boar_body != null:
		return
	var fur := Color(0.23, 0.18, 0.14)
	var fur2 := Color(0.3, 0.24, 0.19)
	var mane := Color(0.13, 0.1, 0.08)
	var snout := Color(0.45, 0.33, 0.3)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# tronco: traseira mais baixa, ombros altos e largos, barriga mais clara
	_ellr(st, Vector3(0, 0.56, -0.28), Vector3(0.5, 0.5, 0.78), Vector3(0.08, 0, 0), fur)
	_ellr(st, Vector3(0, 0.62, 0.12), Vector3(0.56, 0.58, 0.76), Vector3(-0.06, 0, 0), fur)
	_ellr(st, Vector3(0, 0.46, -0.06), Vector3(0.46, 0.34, 0.95), Vector3.ZERO, fur2)
	# crina eriçada no lombo (da nuca ao meio das costas)
	for k in 12:
		var z := 0.42 - k * 0.07
		var y := 0.89 - k * 0.014
		_ellr(st, Vector3(0, y, z), Vector3(0.12, 0.12 - k * 0.005, 0.18), Vector3(-0.3, 0, 0), mane)
	# pescoço grosso e cabeça em cunha (testa alta, focinho descendo)
	_ellr(st, Vector3(0, 0.62, 0.46), Vector3(0.44, 0.5, 0.42), Vector3(0.2, 0, 0), fur)
	_ellr(st, Vector3(0, 0.56, 0.72), Vector3(0.32, 0.38, 0.52), Vector3(0.42, 0, 0), fur)
	_ellr(st, Vector3(0, 0.45, 0.94), Vector3(0.19, 0.19, 0.34), Vector3(0.38, 0, 0), snout.darkened(0.15))
	# disco do focinho e narinas
	_ellr(st, Vector3(0, 0.39, 1.09), Vector3(0.15, 0.13, 0.05), Vector3(0.3, 0, 0), snout)
	for x in [-0.035, 0.035]:
		_ellr(st, Vector3(x, 0.39, 1.115), Vector3(0.03, 0.035, 0.02), Vector3(0.3, 0, 0), Color(0.12, 0.08, 0.07))
	# boca escura e presas curvas para cima
	_ellr(st, Vector3(0, 0.34, 0.98), Vector3(0.14, 0.04, 0.16), Vector3(0.3, 0, 0), Color(0.15, 0.1, 0.09))
	for x in [-1.0, 1.0]:
		_ellr(st, Vector3(x * 0.085, 0.37, 1.0), Vector3(0.028, 0.05, 0.028), Vector3(0.2, 0, x * 0.3), Color(0.93, 0.9, 0.8))
		_ellr(st, Vector3(x * 0.1, 0.42, 1.01), Vector3(0.024, 0.07, 0.024), Vector3(-0.35, 0, x * 0.55), Color(0.95, 0.92, 0.84))
		# olhos pequenos e brilhantes
		_ellr(st, Vector3(x * 0.12, 0.62, 0.8), Vector3(0.045, 0.04, 0.03), Vector3.ZERO, Color(0.05, 0.03, 0.02))
		_ellr(st, Vector3(x * 0.125, 0.625, 0.812), Vector3(0.015, 0.015, 0.01), Vector3.ZERO, Color(0.75, 0.7, 0.6))
		# orelhas pontudas e peludas
		_ellr(st, Vector3(x * 0.14, 0.78, 0.6), Vector3(0.07, 0.19, 0.11), Vector3(-0.3, 0, -x * 0.45), mane)
		_ellr(st, Vector3(x * 0.145, 0.77, 0.615), Vector3(0.04, 0.12, 0.05), Vector3(-0.3, 0, -x * 0.45), snout.darkened(0.3))
		# bochecha/barba
		_ellr(st, Vector3(x * 0.13, 0.5, 0.7), Vector3(0.12, 0.22, 0.22), Vector3(0.3, 0, 0), fur2.darkened(0.1))
	# rabo fino com tufo
	_ellr(st, Vector3(0, 0.62, -0.68), Vector3(0.04, 0.24, 0.04), Vector3(-0.5, 0, 0), fur)
	_ellr(st, Vector3(0, 0.5, -0.76), Vector3(0.07, 0.1, 0.07), Vector3(-0.5, 0, 0), mane)
	_boar_body = st.commit()
	# pernas: dianteira e traseira (coxa grossa, canela fina, casco escuro) — pivô no quadril/ombro
	for back in [false, true]:
		var ls := SurfaceTool.new()
		ls.begin(Mesh.PRIMITIVE_TRIANGLES)
		var th := 0.17 if back else 0.15
		_ellr(ls, Vector3(0, -0.1, 0.0), Vector3(th, 0.42, th * 1.3), Vector3(0.1 if back else -0.04, 0, 0), fur)
		_ellr(ls, Vector3(0, -0.33, -0.01 if back else 0.01), Vector3(0.1, 0.36, 0.11), Vector3.ZERO, fur.darkened(0.12))
		_ellr(ls, Vector3(0, -0.5, 0.025), Vector3(0.095, 0.08, 0.12), Vector3.ZERO, Color(0.08, 0.07, 0.06))
		_boar_leg.append(ls.commit())

## pelo fosco (o material de cor por vértice padrão é liso e brilhava como plástico)
static var _bmat: StandardMaterial3D
static func _boar_mat() -> StandardMaterial3D:
	if _bmat == null:
		_bmat = StandardMaterial3D.new()
		_bmat.vertex_color_use_as_albedo = true
		_bmat.roughness = 1.0
		_bmat.metallic_specular = 0.05
		_bmat.rim_enabled = true
		_bmat.rim = 0.35
		_bmat.rim_tint = 0.6
	return _bmat

func _boar() -> Node3D:
	_boar_meshes()
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _boar_body
	mi.material_override = _boar_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	n.add_child(mi)
	var legs: Array = []
	for lp in [[Vector3(-0.15, 0.54, 0.3), false], [Vector3(0.15, 0.54, 0.3), false], [Vector3(-0.15, 0.53, -0.42), true], [Vector3(0.15, 0.53, -0.42), true]]:
		var lg := MeshInstance3D.new()
		lg.mesh = _boar_leg[1 if lp[1] else 0]
		lg.material_override = mi.material_override
		lg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lg.visibility_range_end = 90.0
		lg.position = lp[0]
		n.add_child(lg)
		legs.append(lg)
	n.set_meta("legs", legs)
	return n

func spawn_animals() -> void:
	for a in animals:
		if is_instance_valid(a):
			a.queue_free()
	animals.clear()
	for r in W2.ISLETS:
		var inner: Rect2 = r.grow(-7.0)
		for spec in [["javali", 2, true, 90.0, 2.2], ["caranguejo", 4, false, 15.0, 1.0], ["tartaruga", 2, false, 40.0, 0.4]]:
			for i in spec[1]:
				_add_animal(spec[0], spec[2], spec[3], spec[4], inner, false)
		# fundo: perto do baú afundado desta ilha
		for ch in chests:
			if ch.under and ch.pos.distance_to(Vector3(r.get_center().x, ch.pos.y, r.get_center().y)) < 130.0:
				var ar := Rect2(ch.pos.x - 16.0, ch.pos.z - 16.0, 32.0, 32.0)
				_add_animal("moreia", true, 70.0, 1.6, ar, true, ch.pos)
				_add_animal("barracuda", true, 55.0, 2.6, ar, true, ch.pos)

func _add_animal(kind: String, hostile: bool, hp: float, spd: float, area: Rect2, water: bool, at := Vector3.INF) -> void:
	var a := Animal.new()
	a.kind = kind
	a.hostile = hostile
	a.hp = hp
	a.spd = spd
	a.area = area
	a.water = water
	a.mn = main
	a.mdl = _model(kind)
	a.add_child(a.mdl)
	add_child(a)
	if at != Vector3.INF:
		a.global_position = at + Vector3(randf_range(-6, 6), 2.0, randf_range(-6, 6))
	else:
		a.global_position = Vector3(randf_range(area.position.x, area.end.x), 0.02, randf_range(area.position.y, area.end.y))
	animals.append(a)

func alive_animals() -> Array:
	return animals.filter(func(a): return is_instance_valid(a) and not a.down)

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _physics_process(dt: float) -> void:
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _physics_process_body(dt: float) -> void:
	if main == null or main.combat == null:
		return
	var pl: Node3D = main.player
	var pp := pl.global_position
	for a in animals:
		if is_instance_valid(a) and a.global_position.distance_squared_to(pp) < 140.0 * 140.0:
			a.tick(dt, pl)
	# baús voltam a ter tesouro depois de 20 min
	for ch in chests:
		if ch.open:
			ch.t += dt
			if ch.t > 1200.0 and ch.pos.distance_to(pp) > 80.0:
				ch.open = false
				ch.lid.rotation.x = 0.0
				ch.cash = int(ch.base * rng.randf_range(0.7, 1.3))
	# animais mortos somem e voltam quando o jogador está longe
	var any_dead := false
	for a in animals:
		if is_instance_valid(a) and a.down and a.dead_t > 40.0:
			any_dead = true
	if any_dead and _far_from_islets(pp):
		spawn_animals()

func _far_from_islets(pp: Vector3) -> bool:
	for r in W2.ISLETS:
		if Vector2(pp.x, pp.z).distance_to(r.get_center()) < 220.0:
			return false
	return true
