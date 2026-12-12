extends Node3D
static var prof_on := false
static var prof_us := 0
## Áreas fora da grade da cidade: praia + mar + píer (leste), aeroporto com heliponto (oeste),
## delegacia, interiores das lojas (salas afastadas do mapa, entradas por teleporte) e marcadores.

const M := preload("res://scripts/mats.gd")
const MCPU := preload("res://scripts/meshcpu.gd")
const CM := preload("res://scripts/carmodel.gd")
const Humanoid := preload("res://scripts/humanoid.gd")

const SHORE_X := 300.0        # a partir daqui é mar
const WATER_Y := 0.9
const SEA_FLOOR := -12.0      # mar fundo (dá para mergulhar)
const BEACH_X0 := 236.0
const AIR_X := -394.0         # centro da pista

var main: Node3D
var body: StaticBody3D
var _batch := {}              # zona -> {material -> SurfaceTool}
var water: MeshInstance3D
var boat_spots: Array = []    # [Vector3, yaw]
var plane_spots: Array = []
var heli_spots: Array = []
var interiors := {}           # tipo -> {origin, exit, counter, door_out}
var beach_loop: Array = []
var tank_parked: Array = []   # Lote 55: [pos, yaw] do tanque roubável
var tank_spots: Array = []    # base do exército: [pos, yaw]
var jet_spots: Array = []
var base_gate := Vector3.ZERO
var base_heli := Vector3.ZERO
var base_hq := Vector3.ZERO
var mil_vehicles: Array = []   # [pos, yaw, tipo] veículos militares estacionados
var _wt := 0.0

func build(m: Node3D) -> void:
	main = m
	body = StaticBody3D.new()
	body.name = "ColisaoExtra"
	add_child(body)
	_beach()
	_airfield()
	_army_base()
	_blitz()
	for z in _batch:
		_flush(z)

var wave_k := 0.0
var _wo := Vector2.ZERO
var _wq := -1.0
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	_wt += dt
	if water:
		var wm: StandardMaterial3D = water.material_override
		# clima (1e): mar agitado = ondas maiores, mais rápidas e água mais cinza
		var spd := 1.0 + wave_k * 3.0
		_wo += Vector2(0.004, 0.0025) * spd * dt
		wm.uv1_offset = Vector3(_wo.x, _wo.y, 0)
		var wq := roundf(wave_k * 20.0) / 20.0
		if wq != _wq:
			_wq = wq
			wm.normal_scale = lerpf(0.7, 1.9, wq)
			wm.albedo_color = Color(0.05, 0.2, 0.3, 0.86).lerp(Color(0.12, 0.16, 0.19, 0.9), wq)

const ISL_X0 := -244.0       # ilha: cidade + distritos norte/sul + praia (x de ISL_X0 até SHORE_X, z de ISL_Z0 até ISL_Z1)
const ISL_Z0 := -440.0
const ISL_Z1 := 440.0
const PEN_X0 := -584.0       # península estreita a oeste só com o aeroporto (z de −PEN_Z a PEN_Z)
const PEN_Z := 50.0
var fish_spots: Array = []   # [pos do pescador, yaw]

const BASE := Rect2(-80.0, 560.0, 150.0, 110.0)  # base do exército (Lote 55): ilha própria ao norte, ligada por uma ponte com blitz (x=48)
const ISLAND := Rect2(40.0, -760.0, 300.0, 270.0)  # ilha ao sul (Vila do Farol, Lote 34), ligada por ponte
const ISLETS := [Rect2(430.0, -575.0, 95.0, 80.0), Rect2(140.0, 524.0, 95.0, 80.0), Rect2(-860.0, 250.0, 90.0, 80.0)]   # leste (ponte), norte (ponte) e oeste (só de barco)   # ilhas pequenas (islets.gd)
const RIM_W := 7.0                                  # o mar começa logo depois do costão rochoso

## a terra que termina na praia leste (linha SHORE_X): só a ilha principal/ilha do sul, não as ilhotas do mar
static func beach_rect(r: Rect2) -> bool:
	# (Lote 35: a ilha da vila, ao sul, tem costão em volta toda — não é praia)
	return r.position.x < SHORE_X - 1.0 and r.end.x >= SHORE_X - 1.0 and r.position.y >= ISL_Z0 - 1.0

## a faixa de areia da praia leste continua além da ilha principal (norte e sul) até estas pontas
const BEACH_HOUSE := Vector3(262.0, 1.1, 114.0)     # casa de praia à venda (na areia, perto do quiosque)
const BEACH_N := ISL_Z1 + 120.0
const BEACH_S := ISL_Z0 - 28.0     # ao sul ela termina antes do canal da ilha da vila (antes entrava na vila)

## retângulos de terra (o resto é mar)
static func land_rects() -> Array:
	return [Rect2(ISL_X0, ISL_Z0, SHORE_X - ISL_X0, ISL_Z1 - ISL_Z0), Rect2(PEN_X0, -PEN_Z, ISL_X0 - PEN_X0 + 2.0, PEN_Z * 2.0), BASE, ISLAND] + ISLETS

static func _on_land(p: Vector2) -> bool:
	for r in land_rects():
		if r.has_point(p):
			return true
	return false

## bordas de costão calculadas a partir dos retângulos de terra (trechos de borda que dão para o mar):
## [início, fim, normal para o mar, estende no início, estende no fim] — a praia (leste) fica de fora
static func rim_edges() -> Array:
	var out := []
	for r in land_rects():
		var x0: float = r.position.x
		var z0: float = r.position.y
		var x1: float = r.end.x
		var z1: float = r.end.y
		var sides := [[Vector2(x0, z1), Vector2(x1, z1), Vector2(0, 1)], [Vector2(x0, z0), Vector2(x1, z0), Vector2(0, -1)], [Vector2(x0, z0), Vector2(x0, z1), Vector2(-1, 0)]]
		var bch := beach_rect(r)
		if not bch:
			sides.append([Vector2(x1, z0), Vector2(x1, z1), Vector2(1, 0)])
		for sd in sides:
			var a: Vector2 = sd[0]
			var b: Vector2 = sd[1]
			var n: Vector2 = sd[2]
			# a duna do costão (norte/sul da ilha) termina onde a faixa da praia começa: a faixa continua
			# além da ilha e as duas areias se cruzavam (areia por cima de areia, Lote 45)
			if bch and n.y != 0.0 and b.x > BEACH_X0:
				b.x = BEACH_X0
			var L := a.distance_to(b)
			var t := (b - a).normalized()
			var seg_s := -1.0
			var s := 0.0
			while s <= L + 0.01:
				var coast := not _on_land(a + t * s + n * 1.0)
				if coast and seg_s < 0.0:
					seg_s = s
				if (not coast or s + 2.0 > L + 0.01) and seg_s >= 0.0:
					var e := s if coast else s - 2.0
					if e - seg_s > 3.0:
						var pa := a + t * seg_s
						var pb := a + t * e
						# extremidade convexa (depois dela é mar): a rampa se estende para fechar o canto
						var xa := not _on_land(pa - t * 1.5 - n * 1.0)
						var xb := not _on_land(pb + t * 1.5 - n * 1.0)
						out.append([Vector3(pa.x, 0, pa.y), Vector3(pb.x, 0, pb.y), Vector3(n.x, 0, n.y), xa, xb])
					seg_s = -1.0
				s += 2.0
	return out

## distância (m) da água até a ilha (0 = na beira); negativo = em terra
func sea_dist(x: float, z: float) -> float:
	# leste: a água começa na linha da praia; nos outros lados, 24 m depois da borda (costão)
	var best := 1e9
	for r in land_rects():
		var x1: float = SHORE_X if beach_rect(r) else r.end.x + RIM_W
		var dx := maxf(x - x1, r.position.x - RIM_W - x)
		var dz := maxf(z - (r.end.y + RIM_W), (r.position.y - RIM_W) - z)
		var d := Vector2(dx, dz).length() if dx > 0.0 and dz > 0.0 else maxf(dx, dz)
		best = minf(best, d)
	# a faixa de areia da praia continua 120 m além da ilha (norte e sul): ali é areia, não mar
	# (antes os carros afundavam na areia perto da ponte)
	if x > BEACH_X0 - 2.0 and x < SHORE_X - 4.0 and z > BEACH_S + 2.0 and z < BEACH_N - 2.0:
		best = minf(best, maxf(x - (SHORE_X - 4.0), maxf((BEACH_S + 2.0) - z, z - (BEACH_N - 2.0))))
	return best

func is_water(x: float, z: float) -> bool:
	if absf(x) > 2950.0 or absf(z) > 3450.0:
		return false               # fora do mundo / salas das lojas (x ~4000)
	return sea_dist(x, z) > 0.0

func is_swim(x: float, z := 0.0) -> bool:
	return is_water(x, z) and sea_dist(x, z) > 4.0

## altura do fundo (rampa da praia e leito)
func floor_y(x: float) -> float:
	if x < SHORE_X - 6.0:
		return 1.1
	if x < SHORE_X + 8.0:
		return lerpf(1.1, 0.0, (x - SHORE_X + 6.0) / 14.0)
	if x < SHORE_X + 70.0:
		return lerpf(0.0, SEA_FLOOR, (x - SHORE_X - 8.0) / 62.0)
	return SEA_FLOOR

# ---------------------------------------------------------------- utilidades (fundem caixas por zona/material)
func _box(zone: String, size: Vector3, pos: Vector3, mat: Material, collide := true, rot_y := 0.0, tilt := Vector3.ZERO) -> void:
	if not _batch.has(zone):
		_batch[zone] = {}
	var zb: Dictionary = _batch[zone]
	if not zb.has(mat):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		zb[mat] = st
	var xf := Transform3D(Basis(Vector3.UP, rot_y) * Basis.from_euler(tilt), pos)
	var arr: Array = MCPU.box(size)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var st: SurfaceTool = zb[mat]
	for i in ix:
		st.set_normal(xf.basis * ns[i])
		st.set_uv(uv[i])
		st.add_vertex(xf * vs[i])
	if collide:
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = size
		cs.shape = bx
		cs.transform = xf
		body.add_child(cs)

func _flush(zone: String) -> void:
	for mat in _batch[zone]:
		var mi := MeshInstance3D.new()
		mi.mesh = _batch[zone][mat].commit()
		mi.material_override = mat
		add_child(mi)
	_batch[zone] = {}

func _label(text: String, pos: Vector3, size := 96, col := Color.WHITE, rot_y := 0.0, px := 0.01) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 12
	l.shaded = false
	l.position = pos
	l.rotation.y = rot_y
	add_child(l)
	return l

## marcador de missão / entrada (cilindro luminoso translúcido)
static func marker(parent: Node, pos: Vector3, col: Color, r := 1.2) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = 1.6
	cm.radial_segments = 20
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, 0.35)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 1.5
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.8, 0)
	return mi

# ---------------------------------------------------------------- praia, mar e píer
func _beach() -> void:
	# ilha: praia larga a leste e faixas de areia com rampa até o leito nos outros 3 lados
	var east := [[BEACH_X0, 0.0], [BEACH_X0 + 22.0, 1.1], [SHORE_X - 6.0, 1.1], [SHORE_X + 8.0, 0.0], [SHORE_X + 70.0, SEA_FLOOR], [SHORE_X + 110.0, SEA_FLOOR]]
	# costão rochoso nos outros lados: paredão de rocha que cai direto no mar (sem pedrinhas no chão)
	# a borda sobe numa duna baixa acima do nível do mar e depois desce: a água encosta na areia
	# (antes a rampa ficava toda abaixo da água e a superfície só começava 6 m depois = "buraco")
	var rim := [[0.0, 0.0], [2.0, 0.55], [4.5, 1.05], [7.0, 0.6], [11.0, -1.5], [24.0, SEA_FLOOR], [60.0, SEA_FLOOR]]
	_strip("x", 1.0, 0.0, east, BEACH_S, BEACH_N)
	for re in rim_edges():
		var pa: Vector3 = re[0]
		var pb: Vector3 = re[1]
		var n: Vector3 = re[2]
		# rampa reta só ao longo da borda; nos cantos convexos uma peça em leque com o mesmo perfil
		# pela distância ao canto (antes as duas rampas se estendiam 60 m e se cruzavam: "buraco" em V)
		if n.x != 0.0:
			_strip("x", n.x, pa.x, rim, minf(pa.z, pb.z), maxf(pa.z, pb.z))
		else:
			_strip("z", n.z, pa.z, rim, minf(pa.x, pb.x), maxf(pa.x, pb.x))
		var t: Vector3 = (pb - pa).normalized()
		if re[3]:
			_corner(pa, n, -t, rim)
		if re[4]:
			_corner(pb, n, t, rim)
	_rocks()
	# pontas da faixa da praia: rampa de areia até o fundo (antes ficava um "buraco" no fim da faixa)
	for sg in [-1.0, 1.0]:
		var zend: float = BEACH_N if sg > 0.0 else BEACH_S
		var cap := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = Vector3(SHORE_X + 8.0 - BEACH_X0 + 10.0, 0.6, 27.0)
		cap.mesh = cbm
		cap.material_override = M.sand()
		cap.position = Vector3((BEACH_X0 - 10.0 + SHORE_X + 8.0) * 0.5, (1.1 + SEA_FLOOR) * 0.5 - 0.2, zend + sg * 10.5)
		cap.rotation.x = sg * 0.55
		add_child(cap)
		var ccs := CollisionShape3D.new()
		var cbx := BoxShape3D.new()
		cbx.size = cbm.size
		ccs.shape = cbx
		ccs.transform = cap.transform
		body.add_child(ccs)
	# leito do mar em volta de tudo (−12 m)
	var fl := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(7000.0, 4.0, 7000.0)
	fl.shape = fb
	fl.position = Vector3(0, SEA_FLOOR - 2.0, 0)
	body.add_child(fl)
	var bed := MeshInstance3D.new()
	var bpm := PlaneMesh.new()
	bpm.size = Vector2(7000.0, 7000.0)
	bed.mesh = bpm
	# um pouco abaixo do fim das rampas (antes ficava no mesmo plano: z-fighting piscando preto/amarelo)
	bed.material_override = M.plain(Color(0.36, 0.34, 0.27), 0.95)
	bed.position = Vector3(0, SEA_FLOOR - 0.25, 0)
	add_child(bed)
	_water_mesh()
	# guarda-sóis, toalhas, posto de salva-vidas, coqueiros
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var cols := [Color(0.9, 0.2, 0.15), Color(0.15, 0.45, 0.85), Color(0.95, 0.8, 0.1), Color(0.2, 0.7, 0.4)]
	for k in 40:
		var x := rng.randf_range(BEACH_X0 + 26.0, SHORE_X - 9.0)
		var z := rng.randf_range(-400.0, 400.0)
		if Vector2(x - BEACH_HOUSE.x, z - BEACH_HOUSE.z).length() < 17.0:
			continue            # (casa de praia)
		var c: Color = cols[k % cols.size()]
		_box("beach", Vector3(0.06, 2.4, 0.06), Vector3(x, 2.3, z), M.plain(Color(0.9, 0.9, 0.9), 0.5), false)
		_box("beach", Vector3(2.6, 0.12, 2.6), Vector3(x, 3.45, z), M.plain(c, 0.6), false, rng.randf() * PI)
		_box("beach", Vector3(1.8, 0.03, 0.9), Vector3(x + 1.2, 1.13, z + 0.6), M.plain(cols[(k + 1) % cols.size()], 0.8), false, rng.randf() * PI)
	for k in 50:
		var x := rng.randf_range(BEACH_X0 + 6.0, BEACH_X0 + 24.0)
		var z := rng.randf_range(-420.0, 420.0)
		if Vector2(x - BEACH_HOUSE.x, z - BEACH_HOUSE.z).length() < 15.0:
			continue
		var y := clampf((x - BEACH_X0) / 22.0, 0.0, 1.0) * 1.1
		var h := rng.randf_range(6.0, 8.5)
		for q in 6:
			_box("beach", Vector3(0.32 - q * 0.02, h / 6.0, 0.32 - q * 0.02), Vector3(x + q * 0.12, y + h / 6.0 * (q + 0.5), z), M.bark(), q == 0)
		for a in 6:
			_box("beach", Vector3(3.6, 0.08, 0.7), Vector3(x + 0.7 + cos(a * 1.05) * 1.6, y + h + 0.1, z + sin(a * 1.05) * 1.6), M.leaves(), false, -a * 1.05)
	for z in [-330.0, -150.0, 60.0, 260.0, 380.0]:
		var x := SHORE_X - 14.0
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_box("beach", Vector3(0.15, 2.6, 0.15), Vector3(x + sx, 2.4, z + sz), M.wood(), true)
		_box("beach", Vector3(2.6, 0.15, 2.6), Vector3(x, 3.7, z), M.wood(), true)
		_box("beach", Vector3(2.2, 1.4, 2.2), Vector3(x, 4.5, z), M.plain(Color(0.9, 0.2, 0.15), 0.6), true)
		_box("beach", Vector3(2.8, 0.12, 2.8), Vector3(x, 5.25, z), M.plain(Color(0.95, 0.95, 0.95), 0.6), false)
	# píer de madeira com barcos
	var pz := 40.0
	_box("beach", Vector3(70.0, 0.25, 4.0), Vector3(SHORE_X + 28.0, 1.6, pz), M.wood(), true)
	for x in range(int(SHORE_X - 4), int(SHORE_X + 63), 6):
		for s in [-1.0, 1.0]:
			_box("beach", Vector3(0.3, 3.0, 0.3), Vector3(x, 0.3, pz + 1.8 * s), M.wood(), false)
	_box("beach", Vector3(4.0, 0.25, 16.0), Vector3(SHORE_X + 61.0, 1.6, pz + 8.0), M.wood(), true)
	boat_spots = [[Vector3(SHORE_X + 52.0, 0.4, pz + 6.5), PI * 0.5], [Vector3(SHORE_X + 52.0, 0.4, pz - 5.0), PI * 0.5], [Vector3(SHORE_X + 70.0, 0.4, pz + 12.0), 0.0]]
	beach_loop = [Vector3(BEACH_X0 + 30.0, 1.1, -380.0), Vector3(SHORE_X - 8.0, 1.1, -380.0), Vector3(SHORE_X - 8.0, 1.1, 380.0), Vector3(BEACH_X0 + 30.0, 1.1, 380.0)]

# ---------------------------------------------------------------- aeroporto
func _airfield() -> void:
	var asph := M.asphalt()
	_box("air", Vector3(340.0, 0.06, 24.0), Vector3(AIR_X, 0.03, 0), asph, false)
	for k in 24:
		_box("air", Vector3(6.0, 0.02, 0.5), Vector3(AIR_X - 160.0 + k * 14.0, 0.07, 0), M.plain(Color(0.92, 0.92, 0.9), 0.6), false)
	for s in [-1.0, 1.0]:
		_box("air", Vector3(340.0, 0.02, 0.35), Vector3(AIR_X, 0.07, 11.0 * s), M.plain(Color(0.92, 0.92, 0.9), 0.6), false)
	# pátio de concreto entre a pista e o hangar
	_box("air", Vector3(60.0, 0.05, 20.0), Vector3(-364.0, 0.025, -22.0), M.concrete(Color(0.5, 0.5, 0.5)), false)
	# hangar (ao sul da pista, porta virada para ela)
	var hx := -364.0
	var hz := -30.0
	_box("air", Vector3(40.0, 12.0, 0.6), Vector3(hx, 6.0, hz - 14.0), M.concrete(Color(0.55, 0.57, 0.6)), true)
	for s in [-1.0, 1.0]:
		_box("air", Vector3(0.6, 12.0, 28.0), Vector3(hx + 20.0 * s, 6.0, hz), M.concrete(Color(0.55, 0.57, 0.6)), true)
	_box("air", Vector3(41.0, 0.8, 29.0), Vector3(hx, 12.3, hz), M.plain(Color(0.35, 0.38, 0.42), 0.4, 0.6), true)
	_box("air", Vector3(40.0, 0.06, 28.0), Vector3(hx, 0.03, hz), M.concrete(Color(0.5, 0.5, 0.5)), false)
	_label("HANGAR", Vector3(hx, 10.5, hz + 14.4), 160, Color(1, 0.85, 0.2), 0.0)
	# torre de controle
	var tx := -279.0
	var tz := 32.0
	_box("air", Vector3(5.0, 18.0, 5.0), Vector3(tx, 9.0, tz), M.concrete(Color(0.82, 0.82, 0.8)), true)
	_box("air", Vector3(8.0, 3.5, 8.0), Vector3(tx, 19.8, tz), M.plain(Color(0.15, 0.25, 0.3), 0.05, 0.8), true)
	_box("air", Vector3(8.6, 0.5, 8.6), Vector3(tx, 21.8, tz), M.concrete(Color(0.82, 0.82, 0.8)), false)
	# heliponto
	var px := -484.0
	var pz := 2.0
	_box("air", Vector3(18.0, 0.12, 18.0), Vector3(px, 0.06, pz + 30.0), M.concrete(Color(0.35, 0.36, 0.38)), false)
	_box("air", Vector3(1.2, 0.03, 8.0), Vector3(px - 2.5, 0.13, pz + 30.0), M.plain(Color(0.95, 0.85, 0.1), 0.6), false)
	_box("air", Vector3(1.2, 0.03, 8.0), Vector3(px + 2.5, 0.13, pz + 30.0), M.plain(Color(0.95, 0.85, 0.1), 0.6), false)
	_box("air", Vector3(4.0, 0.03, 1.2), Vector3(px, 0.13, pz + 30.0), M.plain(Color(0.95, 0.85, 0.1), 0.6), false)
	plane_spots = [[Vector3(-259.0, 0.0, 0.0), -PI * 0.5], [Vector3(hx, 0.0, hz), 0.0]]
	heli_spots = [[Vector3(px, 0.15, pz + 30.0), -PI * 0.5]]
	_label("AEROPORTO", Vector3(-249.0, 6.0, 20.0), 200, Color(0.9, 0.95, 1.0), PI * 0.5, 0.012)

# ---------------------------------------------------------------- interiores das lojas
func _interior(type: String, o: Vector3) -> void:
	var zone := "int_" + type
	var W := 20.0
	var D := 16.0
	var H := 5.0
	var floor_m := M.concrete(Color(0.78, 0.76, 0.72)) if type != "cars" else M.plain(Color(0.85, 0.86, 0.88), 0.15, 0.2)
	var wall_c: Color = {"guns": Color(0.32, 0.3, 0.28), "clothes": Color(0.92, 0.88, 0.86), "cars": Color(0.9, 0.92, 0.95)}[type]
	var wall := M.plain(wall_c, 0.8)
	_box(zone, Vector3(W, 0.2, D), o + Vector3(0, 0.1, 0), floor_m, true)
	_box(zone, Vector3(W, 0.2, D), o + Vector3(0, H, 0), M.plain(Color(0.95, 0.95, 0.95), 0.9), true)
	_box(zone, Vector3(W, H, 0.3), o + Vector3(0, H * 0.5, D * 0.5), wall, true)
	_box(zone, Vector3(0.3, H, D), o + Vector3(W * 0.5, H * 0.5, 0), wall, true)
	_box(zone, Vector3(0.3, H, D), o + Vector3(-W * 0.5, H * 0.5, 0), wall, true)
	_box(zone, Vector3(W * 0.5 - 1.5, H, 0.3), o + Vector3(-W * 0.25 - 0.75, H * 0.5, -D * 0.5), wall, true)
	_box(zone, Vector3(W * 0.5 - 1.5, H, 0.3), o + Vector3(W * 0.25 + 0.75, H * 0.5, -D * 0.5), wall, true)
	_box(zone, Vector3(3.0, 1.6, 0.3), o + Vector3(0, H - 0.8, -D * 0.5), wall, true)
	_box(zone, Vector3(2.9, 3.3, 0.1), o + Vector3(0, 1.75, -D * 0.5 - 0.1), M.plain(Color(0.25, 0.35, 0.4), 0.05, 0.7), true)
	for x in [-6.0, 0.0, 6.0]:
		for z in [-4.0, 3.0]:
			_box(zone, Vector3(3.0, 0.08, 0.6), o + Vector3(x, H - 0.12, z), M.emissive(Color(1, 0.97, 0.9), 2.5), false)
	var light := OmniLight3D.new()
	light.omni_range = 22.0
	light.light_energy = 2.2
	light.light_color = Color(1.0, 0.96, 0.9)
	light.position = o + Vector3(0, H - 0.6, 0)
	light.add_to_group("lim_light")
	add_child(light)
	# balcão + atendente
	var counter := o + Vector3(0, 0, D * 0.5 - 3.2)
	_box(zone, Vector3(6.0, 1.05, 0.9), counter + Vector3(0, 0.62, 0.8), M.plain(Color(0.25, 0.18, 0.12), 0.5), true)
	_box(zone, Vector3(6.2, 0.08, 1.1), counter + Vector3(0, 1.17, 0.8), M.plain(Color(0.1, 0.1, 0.1), 0.2, 0.3), false)
	var clerk := Humanoid.new()
	var shirt: Color = {"guns": Color(0.2, 0.25, 0.15), "clothes": Color(0.85, 0.3, 0.6), "cars": Color(0.12, 0.14, 0.2)}[type]
	clerk.build(shirt, Color(0.1, 0.1, 0.12), Color(0.78, 0.56, 0.38), Color(0.1, 0.07, 0.05))
	add_child(clerk)
	clerk.position = counter + Vector3(0, 0.15, 1.8)
	clerk.rotation.y = PI
	clerk.animate(0, 0)
	match type:
		"guns":
			for x in [-8.0, 8.0]:
				for y in [1.4, 2.4, 3.4]:
					_box(zone, Vector3(0.4, 0.06, 10.0), o + Vector3(x, y, 0), M.wood(), false)
					for z in range(-4, 5, 2):
						_box(zone, Vector3(0.12, 0.08, 0.9), o + Vector3(x - 0.05 * signf(x), y + 0.12, z), M.plain(Color(0.08, 0.08, 0.09), 0.4, 0.8), false, PI * 0.5)
			_box(zone, Vector3(8.0, 2.2, 0.15), o + Vector3(0, 3.2, D * 0.5 - 0.2), M.plain(Color(0.6, 0.08, 0.05), 0.6), false)
			_label("AMMU★NATION", o + Vector3(0, 3.2, D * 0.5 - 0.35), 120, Color(1, 0.9, 0.85), PI)
		"clothes":
			for x in [-7.0, -3.5, 3.5, 7.0]:
				_box(zone, Vector3(0.06, 1.6, 0.06), o + Vector3(x, 0.9, -2.0), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.9), false)
				_box(zone, Vector3(0.06, 0.06, 3.0), o + Vector3(x, 1.7, -0.5), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.9), false)
				for k in 7:
					var cc := Color.from_hsv(fmod(k * 0.13 + x * 0.05 + 1.0, 1.0), 0.6, 0.8)
					_box(zone, Vector3(0.6, 0.9, 0.08), o + Vector3(x, 1.2, -1.8 + k * 0.42), M.plain(cc, 0.9), false, PI * 0.5)
			_box(zone, Vector3(0.1, 2.4, 1.4), o + Vector3(-W * 0.5 + 0.2, 1.4, 3.0), M.plain(Color(0.7, 0.8, 0.85), 0.02, 1.0), false)
			_label("ROUPAS", o + Vector3(0, 3.6, D * 0.5 - 0.2), 140, Color(0.95, 0.45, 0.85), PI)
		"cars":
			var kinds := ["hatch", "sedan", "pickup", "suv", "moto", "sport"]
			var colors := [Color(0.6, 0.04, 0.04), Color(0.92, 0.92, 0.93), Color(0.06, 0.2, 0.55), Color(0.45, 0.47, 0.5), Color(0.05, 0.05, 0.06), Color(0.85, 0.55, 0.05)]
			var spots := [Vector3(-7.5, 0, -3.2), Vector3(7.5, 0, -3.2), Vector3(-7.5, 0, 1.8), Vector3(7.5, 0, 1.8), Vector3(-3.2, 0, 1.6), Vector3(3.2, 0, 1.6)]
			for k in kinds.size():
				var b: Dictionary = (load("res://scripts/vehmodel.gd").build("moto", colors[k]) if kinds[k] == "moto" else CM.build(kinds[k], colors[k]))
				var root: Node3D = b.root
				add_child(root)
				root.position = o + spots[k] + Vector3(0, 0.2, 0)
				root.rotation.y = 0.6 if spots[k].x < 0 else -0.6
				if k >= 4:
					root.rotation.y = PI * 0.5
				for wd in b.wheels:
					var n: Node3D = wd.node
					root.add_child(n)
					n.position = wd.pos
			_label("CONCESSIONÁRIA", o + Vector3(0, 3.8, D * 0.5 - 0.2), 120, Color(0.3, 0.8, 1.0), PI)
	interiors[type] = {"origin": o, "spawn": o + Vector3(0, 0.3, -D * 0.5 + 3.6), "exit": o + Vector3(0, 0.2, -D * 0.5 + 0.8), "counter": counter + Vector3(0, 0.2, -0.3)}


## faixa de areia com rampa: eixo "x" (perfil em x, extensão em z) ou "z"; sign = para fora da ilha
## canto convexo do costão: um quarto de "cone" entre as direções u e v (as duas para o mar)
func _corner(c: Vector3, u: Vector3, v: Vector3, prof: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 12
	for i in seg:
		var a0 := float(i) / seg * PI * 0.5
		var a1 := float(i + 1) / seg * PI * 0.5
		var d0: Vector3 = u * cos(a0) + v * sin(a0)
		var d1: Vector3 = u * cos(a1) + v * sin(a1)
		for k in prof.size() - 1:
			var r0: float = prof[k][0]
			var r1: float = prof[k + 1][0]
			var y0: float = prof[k][1]
			var y1: float = prof[k + 1][1]
			var q := [c + d0 * r0 + Vector3(0, y0, 0), c + d0 * r1 + Vector3(0, y1, 0), c + d1 * r1 + Vector3(0, y1, 0), c + d1 * r0 + Vector3(0, y0, 0)]
			# as duas faces (o sentido do leque muda com o canto): nunca fica invisível
			for tri in [[q[0], q[1], q[2], q[0], q[2], q[3]], [q[0], q[2], q[1], q[0], q[3], q[2]]]:
				for vv in tri:
					st.set_uv(Vector2(vv.x, vv.z) * 0.2)
					st.add_vertex(vv)
	st.generate_normals()
	var sm := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = M.sand()
	add_child(mi)
	var cs := CollisionShape3D.new()
	var shp := sm.create_trimesh_shape()
	shp.backface_collision = true
	cs.shape = shp
	body.add_child(cs)

func _strip(axis: String, sgn: float, edge: float, prof: Array, a0: float, a1: float, mat: Material = null) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in prof.size() - 1:
		var pa: Array = prof[i]
		var pb: Array = prof[i + 1]
		var d0: float = pa[0] if axis == "x" and sgn > 0 and prof[0][0] > 100.0 else edge + sgn * pa[0]
		var d1: float = pb[0] if axis == "x" and sgn > 0 and prof[0][0] > 100.0 else edge + sgn * pb[0]
		var q := []
		if axis == "x":
			q = [Vector3(d0, pa[1], a0), Vector3(d1, pb[1], a0), Vector3(d1, pb[1], a1), Vector3(d0, pa[1], a1)]
		else:
			q = [Vector3(a0, pa[1], d0), Vector3(a0, pb[1], d1), Vector3(a1, pb[1], d1), Vector3(a1, pa[1], d0)]
		var tri := [q[0], q[1], q[2], q[0], q[2], q[3]]
		var flip := (sgn < 0) == (axis == "x")
		if flip:
			tri = [q[0], q[2], q[1], q[0], q[3], q[2]]
		for v in tri:
			st.set_uv(Vector2(v.x, v.z) * 0.2)
			st.add_vertex(v)
	st.generate_normals()
	var sm := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = mat if mat else M.sand()
	add_child(mi)
	var cs := CollisionShape3D.new()
	var shp := sm.create_trimesh_shape()
	shp.backface_collision = true
	cs.shape = shp
	body.add_child(cs)

# ---------------------------------------------------------------- costão: pedras, pontos de pesca e farol
func _rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 515
	# pontos de pesca (o paredão de rocha abre espaço para o deque)
	var spots := fish_defs()
	# (otimização, pedido do usuário: sem costão de pedras — só praia e água em volta)
	# pontos de pesca: deque de madeira saindo do costão, banco, balde e pescador com vara
	for sp in spots:
		var o: Vector3 = sp[0]
		var out: Vector3 = sp[1]
		var yaw := atan2(out.x, out.z)
		var len_ := 34.0
		var mid := o + out * (len_ * 0.5 - 2.0)
		var dims := Vector3(3.0, 0.25, len_) if absf(out.z) > 0.5 else Vector3(len_, 0.25, 3.0)
		_box("rocks", dims, mid + Vector3(0, 1.6, 0), M.wood(), true)
		# degraus do chão até o deque
		for st2 in 3:
			var sd := Vector3(3.0, 0.5, 1.0) if absf(out.z) > 0.5 else Vector3(1.0, 0.5, 3.0)
			_box("rocks", sd, o - out * (2.5 + st2 * 1.0) + Vector3(0, 1.25 - st2 * 0.45, 0), M.wood(), true)
		var tip := o + out * (len_ - 3.0)
		for t in range(0, int(len_), 5):
			for s2 in [-1.0, 1.0]:
				var side: Vector3 = Vector3(out.z, 0, -out.x) * 1.4 * s2
				_box("rocks", Vector3(0.25, 3.4, 0.25), o + out * (8.0 + t) + side + Vector3(0, 0.0, 0), M.wood(), false)
		_box("rocks", Vector3(1.6, 0.5, 0.5), tip - out * 1.5 + Vector3(0, 2.0, 0), M.wood(), false, yaw + PI * 0.5)
		_box("rocks", Vector3(0.4, 0.45, 0.4), tip - out * 1.0 + Vector3(0.9, 1.95, 0), M.plain(Color(0.2, 0.45, 0.8), 0.5), false)
		fish_spots.append([tip - out * 1.2 + Vector3(0, 1.75, 0), yaw])
	# (o farol da ilha do sul agora é construído pela vila: village.gd)

# ---------------------------------------------------------------- blitz do exército (Lote 55)
## Na cabeceira da ponte que leva à base (lado da ilha, x = BASE.end.x − 22, de z 422 para o norte):
## cancela, cones, sacos de areia em zigue-zague (dá para passar devagar ou furar), placa e um jipe.
## Passar da blitz = 5 estrelas (armybase.gd).
var blitz_pos := Vector3.ZERO
const BLITZ_Z0 := 422.0
func _ramp_y(z: float) -> float:
	return clampf((z - BLITZ_Z0) / 22.0, 0.0, 1.0) * 4.0 + 0.1

func _blitz() -> void:
	var gx: float = BASE.end.x - 22.0
	blitz_pos = Vector3(gx, 0.3, BLITZ_Z0 + 2.0)
	var sand := M.plain(Color(0.55, 0.5, 0.36), 0.95)
	var red := M.plain(Color(0.9, 0.12, 0.1), 0.6)
	var white := M.plain(Color(0.95, 0.95, 0.92), 0.6)
	var olive := M.plain(Color(0.3, 0.34, 0.2), 0.8)
	var dark := M.plain(Color(0.14, 0.15, 0.13), 0.6)
	# postes da cancela (fora do tabuleiro) e braço listrado (visual: dá para furar)
	var zc := BLITZ_Z0 + 3.0
	for sx in [-5.6, 5.6]:
		_box("base", Vector3(0.6, 1.6, 0.6), Vector3(gx + sx, _ramp_y(zc) + 0.7, zc), dark, true)
	for k in 5:
		_box("base", Vector3(2.0, 0.16, 0.16), Vector3(gx - 4.0 + k * 2.0, _ramp_y(zc) + 1.15, zc), red if k % 2 == 0 else white, false)
	# sacos de areia em zigue-zague no tabuleiro
	for b in [[gx - 2.6, BLITZ_Z0 + 7.0], [gx + 2.6, BLITZ_Z0 + 12.0]]:
		var bz: float = b[1]
		_box("base", Vector3(4.6, 0.9, 1.1), Vector3(b[0], _ramp_y(bz) + 0.4, bz), sand, true)
		_box("base", Vector3(3.6, 0.45, 0.9), Vector3(b[0], _ramp_y(bz) + 1.05, bz), sand, false)
	# cones
	for k in 6:
		var cz := BLITZ_Z0 - 4.0 + k * 1.6
		_box("base", Vector3(0.36, 0.6, 0.36), Vector3(gx + (3.4 if k % 2 == 0 else -3.4), _ramp_y(cz) + 0.3, cz), M.plain(Color(1.0, 0.45, 0.05), 0.6), false)
	# barraca de lona, placa (a oeste da cabeceira: a rua chega pelo leste) e o jipe
	_box("base", Vector3(3.0, 2.4, 3.0), Vector3(gx - 11.0, 1.2, BLITZ_Z0 + 8.0), olive, true)
	_box("base", Vector3(3.4, 0.2, 3.4), Vector3(gx - 11.0, 2.5, BLITZ_Z0 + 8.0), olive, false)
	var sp := Vector3(gx - 7.0, 0, BLITZ_Z0 - 2.0)
	_box("base", Vector3(0.2, 2.6, 0.2), sp + Vector3(0, 1.3, 0), dark, true)
	_box("base", Vector3(3.4, 1.4, 0.12), sp + Vector3(0, 3.0, 0), M.plain(Color(0.12, 0.14, 0.1), 0.7), false)
	for sd in [[-0.08, PI], [0.08, 0.0]]:
		_label("BLITZ DO EXÉRCITO", sp + Vector3(0, 3.35, sd[0]), 64, Color(1.0, 0.85, 0.2), sd[1], 0.01).double_sided = false
		_label("PARE · ÁREA MILITAR", sp + Vector3(0, 2.75, sd[0]), 52, Color(1.0, 0.3, 0.2), sd[1], 0.01).double_sided = false
	mil_vehicles.append([Vector3(gx - 10.0, 0.8, BLITZ_Z0 - 9.0), PI * 0.5, "offroad"])

# ---------------------------------------------------------------- base do exército (canto isolado)
## muro com portão, quartéis, hangar dos caças com pista curta, garagem dos tanques, torres de vigia,
## heliponto e mastro. É de lá que saem os tanques e os caças a 5 estrelas.
func _army_base() -> void:
	var r := BASE
	var x0: float = r.position.x + 4.0
	var x1: float = r.end.x - 4.0
	var z0: float = r.position.y + 4.0
	var z1: float = r.end.y - 4.0
	var cx := (x0 + x1) * 0.5
	var olive := M.concrete(Color(0.36, 0.38, 0.28))
	var sand_c := M.concrete(Color(0.58, 0.54, 0.44))
	var dark := M.plain(Color(0.16, 0.17, 0.14), 0.6)
	var asph := M.asphalt()
	var canvas := M.plain(Color(0.33, 0.36, 0.22), 0.9)
	var wood := M.wood()
	var metal := M.plain(Color(0.5, 0.52, 0.5), 0.4, 0.7)
	var screen := M.emissive(Color(0.2, 0.9, 0.4), 1.2)
	# pátio de asfalto
	_box("base", Vector3(x1 - x0, 0.06, z1 - z0), Vector3(cx, 0.03, (z0 + z1) * 0.5), asph, false)
	# muro ALTO (3,6 m: o parkour não sobe) com arame no topo; portão ao sul com cancela e guarita
	var WH := 3.6
	var gate_x := x1 - 18.0
	_box("base", Vector3(x1 - x0, WH, 0.5), Vector3(cx, WH * 0.5, z1), sand_c, true)
	_box("base", Vector3(0.5, WH, z1 - z0), Vector3(x0, WH * 0.5, (z0 + z1) * 0.5), sand_c, true)
	_box("base", Vector3(0.5, WH, z1 - z0), Vector3(x1, WH * 0.5, (z0 + z1) * 0.5), sand_c, true)
	_box("base", Vector3(gate_x - 6.0 - x0, WH, 0.5), Vector3((x0 + gate_x - 6.0) * 0.5, WH * 0.5, z0), sand_c, true)
	_box("base", Vector3(x1 - gate_x - 6.0, WH, 0.5), Vector3((gate_x + 6.0 + x1) * 0.5, WH * 0.5, z0), sand_c, true)
	for wseg in [[Vector3(cx, WH + 0.25, z1), Vector3(x1 - x0, 0.3, 0.1)], [Vector3(x0, WH + 0.25, (z0 + z1) * 0.5), Vector3(0.1, 0.3, z1 - z0)], [Vector3(x1, WH + 0.25, (z0 + z1) * 0.5), Vector3(0.1, 0.3, z1 - z0)]]:
		_box("base", wseg[1], wseg[0], metal, false)        # arame farpado (visual)
	for sx in [-6.0, 6.0]:
		_box("base", Vector3(0.8, 4.4, 0.8), Vector3(gate_x + sx, 2.2, z0), dark, true)
	_box("base", Vector3(11.0, 0.2, 0.2), Vector3(gate_x, 1.1, z0 - 0.6), M.plain(Color(0.9, 0.15, 0.1), 0.6), false)    # cancela
	_box("base", Vector3(3.0, 2.8, 3.0), Vector3(gate_x + 9.0, 1.4, z0 + 3.0), olive, true)      # guarita
	_box("base", Vector3(3.4, 0.3, 3.4), Vector3(gate_x + 9.0, 2.95, z0 + 3.0), dark, false)
	_box("base", Vector3(2.0, 0.9, 0.06), Vector3(gate_x + 9.0, 1.9, z0 + 1.47), M.plain(Color(0.15, 0.22, 0.28), 0.1, 0.6), false)
	base_gate = Vector3(gate_x, 0.3, z0 - 3.0)
	# ---- CENTRO DE COMANDO (pequeno e detalhado): recepção, sala de operações e sala do comandante
	var cc := Vector3(x0 + 16.0, 0.0, z1 - 12.0)
	var cw := 22.0
	var cd := 14.0
	var ch := 4.0
	var bx0 := cc.x - cw * 0.5
	var bx1 := cc.x + cw * 0.5
	var bz0 := cc.z - cd * 0.5
	var bz1 := cc.z + cd * 0.5
	_box("base", Vector3(cw, 0.12, cd), Vector3(cc.x, 0.06, cc.z), M.concrete(Color(0.5, 0.5, 0.48)), true)     # piso
	_box("base", Vector3(cw, ch, 0.35), Vector3(cc.x, ch * 0.5, bz1), olive, true)                                     # fundo
	_box("base", Vector3(0.35, ch, cd), Vector3(bx0, ch * 0.5, cc.z), olive, true)
	_box("base", Vector3(0.35, ch, cd), Vector3(bx1, ch * 0.5, cc.z), olive, true)
	# frente com porta de 2,4 m no meio e janelas
	_box("base", Vector3(cw * 0.5 - 1.2, ch, 0.35), Vector3(bx0 + (cw * 0.5 - 1.2) * 0.5, ch * 0.5, bz0), olive, true)
	_box("base", Vector3(cw * 0.5 - 1.2, ch, 0.35), Vector3(bx1 - (cw * 0.5 - 1.2) * 0.5, ch * 0.5, bz0), olive, true)
	_box("base", Vector3(2.4, ch - 2.5, 0.35), Vector3(cc.x, 2.5 + (ch - 2.5) * 0.5, bz0), olive, true)
	for wx in [bx0 + 3.0, bx0 + 7.0, bx1 - 3.0, bx1 - 7.0]:
		_box("base", Vector3(2.0, 1.0, 0.05), Vector3(wx, 2.2, bz0 - 0.2), M.plain(Color(0.15, 0.22, 0.28), 0.1, 0.6), false)
	_box("base", Vector3(cw + 0.8, 0.4, cd + 0.8), Vector3(cc.x, ch + 0.2, cc.z), dark, true)      # laje
	_box("base", Vector3(0.12, 6.0, 0.12), Vector3(bx1 - 2.0, ch + 3.2, bz1 - 2.0), metal, false)  # antena
	_box("base", Vector3(1.6, 0.1, 1.6), Vector3(bx1 - 2.0, ch + 1.0, bz1 - 2.0), metal, false)
	_label("CENTRO DE COMANDO", Vector3(cc.x, ch - 0.6, bz0 - 0.25), 120, Color(1, 0.85, 0.3), PI, 0.01)
	# paredes internas: recepção na frente; ao fundo operações (esquerda) e comandante (direita)
	var mz := cc.z + 0.5
	_box("base", Vector3(cw * 0.5 - 1.0, ch, 0.2), Vector3(bx0 + (cw * 0.5 - 1.0) * 0.5, ch * 0.5, mz), olive, true)
	_box("base", Vector3(cw * 0.5 - 1.0, ch, 0.2), Vector3(bx1 - (cw * 0.5 - 1.0) * 0.5, ch * 0.5, mz), olive, true)
	_box("base", Vector3(0.2, ch, bz1 - mz), Vector3(cc.x + 1.5, ch * 0.5, (mz + bz1) * 0.5), olive, true)
	# recepção: balcão, cadeiras, quadro de avisos, bandeira
	_box("base", Vector3(4.0, 1.1, 0.8), Vector3(cc.x - 4.0, 0.55, bz0 + 3.0), wood, true)
	_box("base", Vector3(0.6, 0.9, 0.6), Vector3(cc.x - 4.0, 0.45, bz0 + 4.2), dark, true)
	for k in 3:
		_box("base", Vector3(0.6, 0.5, 0.6), Vector3(cc.x + 3.0 + k * 1.2, 0.25, bz0 + 1.6), dark, true)
	_box("base", Vector3(2.4, 1.4, 0.06), Vector3(bx1 - 2.5, 2.0, mz - 0.15), M.plain(Color(0.6, 0.45, 0.3), 0.9), false)
	_box("base", Vector3(0.06, 2.6, 0.06), Vector3(bx0 + 1.0, 1.3, mz - 0.8), metal, false)
	_box("base", Vector3(0.04, 0.9, 1.4), Vector3(bx0 + 1.0, 2.2, mz - 1.5), M.plain(Color(0.1, 0.45, 0.2), 0.8), false)
	# operações: mesa com mapa, rádios e telas, armário de armas
	_box("base", Vector3(3.6, 0.9, 2.2), Vector3(cc.x - 5.0, 0.45, (mz + bz1) * 0.5), wood, true)
	_box("base", Vector3(3.2, 0.03, 1.8), Vector3(cc.x - 5.0, 0.92, (mz + bz1) * 0.5), M.plain(Color(0.75, 0.72, 0.55), 0.9), false)
	_box("base", Vector3(5.0, 0.9, 0.7), Vector3(bx0 + 3.0, 0.45, bz1 - 0.7), dark, true)
	for k in 3:
		_box("base", Vector3(1.1, 0.7, 0.08), Vector3(bx0 + 1.4 + k * 1.4, 1.45, bz1 - 0.6), screen, false)
	_box("base", Vector3(0.8, 2.0, 2.4), Vector3(cc.x + 1.0, 1.0, (mz + bz1) * 0.5), metal, true)          # armário de armas
	# comandante: mesa, cadeira, arquivo, bandeira e mapa na parede
	_box("base", Vector3(2.2, 0.8, 1.0), Vector3(bx1 - 4.0, 0.4, (mz + bz1) * 0.5 - 0.5), wood, true)
	_box("base", Vector3(0.6, 1.1, 0.6), Vector3(bx1 - 4.0, 0.55, (mz + bz1) * 0.5 + 0.7), dark, true)
	_box("base", Vector3(0.8, 1.4, 0.6), Vector3(bx1 - 1.0, 0.7, bz1 - 0.6), metal, true)
	_box("base", Vector3(2.2, 1.3, 0.05), Vector3(bx1 - 4.0, 2.2, bz1 - 0.25), M.plain(Color(0.45, 0.55, 0.4), 0.9), false)
	base_hq = cc
	# ---- BARRACAS (cabanas de lona) com camas de campanha
	for k in 4:
		var tp := Vector3(x0 + 40.0 + k * 11.0, 0.0, z1 - 10.0)
		_box("base", Vector3(4.0, 0.1, 6.0), tp + Vector3(1.25, 1.3, 0), canvas, true, 0.0, Vector3(0, 0, -0.85))
		_box("base", Vector3(4.0, 0.1, 6.0), tp + Vector3(-1.25, 1.3, 0), canvas, true, 0.0, Vector3(0, 0, 0.85))
		_box("base", Vector3(0.12, 2.5, 0.12), tp + Vector3(0, 1.25, -3.0), wood, false)
		_box("base", Vector3(0.12, 2.5, 0.12), tp + Vector3(0, 1.25, 3.0), wood, false)
		_box("base", Vector3(0.8, 0.4, 2.0), tp + Vector3(-0.8, 0.2, 0.8), M.plain(Color(0.3, 0.32, 0.22), 0.9), false)
		_box("base", Vector3(0.8, 0.4, 2.0), tp + Vector3(0.8, 0.2, 0.8), M.plain(Color(0.3, 0.32, 0.22), 0.9), false)
	# ---- HANGAR menor (aberto para o sul) com o caça
	var hx := x1 - 16.0
	var hz := z1 - 11.0
	_box("base", Vector3(24.0, 7.5, 0.5), Vector3(hx, 3.75, hz + 8.0), olive, true)
	_box("base", Vector3(0.5, 7.5, 16.0), Vector3(hx - 12.0, 3.75, hz), olive, true)
	_box("base", Vector3(0.5, 7.5, 16.0), Vector3(hx + 12.0, 3.75, hz), olive, true)
	_box("base", Vector3(25.0, 0.7, 17.0), Vector3(hx, 7.8, hz), dark, true)
	_label("HANGAR", Vector3(hx, 6.6, hz - 8.2), 140, Color(1, 0.85, 0.3), PI, 0.012)
	jet_spots = [[Vector3(hx, 2.0, hz), PI]]
	# ---- garagem dos tanques (aberta para o sul) e pátio de veículos
	var gx := cx + 4.0
	var gz := z0 + 22.0
	_box("base", Vector3(20.0, 5.0, 0.5), Vector3(gx, 2.5, gz + 6.0), olive, true)
	for sx in [-10.0, 10.0]:
		_box("base", Vector3(0.5, 5.0, 12.0), Vector3(gx + sx, 2.5, gz), olive, true)
	_box("base", Vector3(21.0, 0.5, 13.0), Vector3(gx, 5.2, gz), dark, true)
	tank_spots = [[Vector3(gx - 5.0, 0.6, gz), PI], [Vector3(gx + 5.0, 0.6, gz), PI]]
	# Lote 55: tanque estacionado ao lado da garagem — agora é um veículo de verdade (dá para roubar)
	tank_parked = [Vector3(gx + 18.0, 0.3, gz + 2.0), PI]
	mil_vehicles = [[Vector3(x1 - 6.0, 0.8, z0 + 14.0), PI, "offroad"], [Vector3(x1 - 6.0, 0.8, z0 + 22.0), PI, "offroad"], [Vector3(x1 - 8.0, 0.9, z0 + 34.0), PI, "truck"], [Vector3(cx - 22.0, 0.8, z0 + 12.0), PI * 0.5, "offroad"]]
	# torres de vigia nos cantos (com plataforma em que soldados ficam)
	for c in [Vector3(x0 + 2.0, 0, z0 + 2.0), Vector3(x1 - 2.0, 0, z0 + 2.0), Vector3(x0 + 2.0, 0, z1 - 2.0), Vector3(x1 - 2.0, 0, z1 - 2.0)]:
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_box("base", Vector3(0.3, 7.0, 0.3), c + Vector3(sx * 1.4, 3.5, sz * 1.4), dark, true)
		_box("base", Vector3(3.6, 0.3, 3.6), c + Vector3(0, 7.0, 0), dark, true)
		_box("base", Vector3(3.6, 1.0, 0.1), c + Vector3(0, 7.6, 1.75), olive, false)
		_box("base", Vector3(3.6, 0.2, 3.6), c + Vector3(0, 9.3, 0), olive, false)
	# heliponto e mastro
	var hp := Vector3(x0 + 18.0, 0.07, z0 + 16.0)
	base_heli = hp
	_box("base", Vector3(16.0, 0.08, 16.0), hp, M.concrete(Color(0.3, 0.31, 0.3)), false)
	_box("base", Vector3(1.2, 0.03, 7.0), hp + Vector3(-2.3, 0.06, 0), M.plain(Color(0.95, 0.95, 0.9), 0.6), false)
	_box("base", Vector3(1.2, 0.03, 7.0), hp + Vector3(2.3, 0.06, 0), M.plain(Color(0.95, 0.95, 0.9), 0.6), false)
	_box("base", Vector3(3.4, 0.03, 1.2), hp + Vector3(0, 0.06, 0), M.plain(Color(0.95, 0.95, 0.9), 0.6), false)
	_box("base", Vector3(0.15, 12.0, 0.15), Vector3(cx - 4.0, 6.0, z0 + 6.0), M.plain(Color(0.8, 0.8, 0.82), 0.3, 0.8), true)
	_box("base", Vector3(0.05, 1.6, 2.6), Vector3(cx - 4.0, 11.0, z0 + 7.4), M.plain(Color(0.1, 0.45, 0.2), 0.8), false)
	# caixas de munição, sacos de areia e barris
	for k in 8:
		_box("base", Vector3(1.4, 1.0, 1.0), Vector3(cx - 24.0 + (k % 4) * 1.6, 0.5 + float(k / 4) * 1.0, z0 + 32.0), M.plain(Color(0.3, 0.33, 0.2), 0.8), true)
	for k in 6:
		_box("base", Vector3(2.0, 0.9, 1.0), Vector3(gate_x - 4.0 - k * 2.2, 0.45, z0 + 4.0), M.plain(Color(0.6, 0.55, 0.4), 0.9), true)
	for k in 5:
		_box("base", Vector3(0.7, 1.0, 0.7), Vector3(x1 - 3.0, 0.5, z0 + 44.0 + k * 0.9), M.plain(Color(0.2, 0.3, 0.18), 0.6), true)
	_label("BASE MILITAR · ACESSO RESTRITO", Vector3(gate_x, 4.9, z0 - 0.4), 140, Color(1.0, 0.3, 0.2), PI, 0.012)

static func fish_defs() -> Array:
	return [[Vector3(-30.0, 0, ISL_Z1), Vector3(0, 0, 1)], [Vector3(120.0, 0, ISL_Z1), Vector3(0, 0, 1)],
			[Vector3(-120.0, 0, ISL_Z0), Vector3(0, 0, -1)], [Vector3(40.0, 0, ISL_Z0), Vector3(0, 0, -1)], [Vector3(ISL_X0, 0, 200.0), Vector3(-1, 0, 0)],
			[Vector3(ISLAND.position.x, 0, -600.0), Vector3(-1, 0, 0)]]     # (sem os 2 deques da península do aeroporto)

## mar: uma malha só (1 draw call) cobrindo tudo menos a terra (+ faixa do costão), em faixas de z
func _water_mesh() -> void:
	var holes := []
	for r in land_rects():
		var g := 5.0          # a água começa onde a duna da borda ainda está acima dela
		var x0: float = r.position.x - g
		var x1: float = SHORE_X - 4.0 if beach_rect(r) else r.end.x + g
		holes.append(Rect2(x0, r.position.y - g, x1 - x0, r.size.y + 2.0 * g))
	var X0 := -3200.0
	var X1 := 3200.0
	var zs := [-3200.0, 3200.0]
	for h in holes:
		zs.append(h.position.y)
		zs.append(h.end.y)
	zs.sort()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in zs.size() - 1:
		var za: float = zs[i]
		var zb: float = zs[i + 1]
		if zb - za < 0.01:
			continue
		var zm := (za + zb) * 0.5
		var ivs := [[X0, X1]]
		for h in holes:
			if zm < h.position.y or zm > h.end.y:
				continue
			var nv := []
			for iv in ivs:
				if h.end.x <= iv[0] or h.position.x >= iv[1]:
					nv.append(iv)
				else:
					if h.position.x > iv[0]:
						nv.append([iv[0], h.position.x])
					if h.end.x < iv[1]:
						nv.append([h.end.x, iv[1]])
			ivs = nv
		for iv in ivs:
			var q := [Vector3(iv[0], WATER_Y, za), Vector3(iv[1], WATER_Y, za), Vector3(iv[1], WATER_Y, zb), Vector3(iv[0], WATER_Y, zb)]
			for k in [0, 2, 1, 0, 3, 2]:
				st.set_uv(Vector2(q[k].x, q[k].z) / 50.0)
				st.add_vertex(q[k])
	var wmi := MeshInstance3D.new()
	wmi.mesh = st.commit()
	var wm: StandardMaterial3D = M.water().duplicate()
	wm.uv1_scale = Vector3(1, 1, 1)
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	wmi.material_override = wm
	wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wmi)
	water = wmi
