extends VehicleBody3D
static var prof_on := false
static var prof_us := 0
## Lote 52: partes do tempo dos carros (só com prof_on): LOD médio (assinatura+montagem), montagem, amassado
static var prof_mid := 0
static var prof_midb := 0
static var prof_def := 0
static var mid_builds := 0
## Carro com física real do Godot (suspensão por roda, atrito, transferência de peso).
## Modelo gerado por código (carmodel.gd).

const M := preload("res://scripts/mats.gd")
const CarModel := preload("res://scripts/carmodel.gd")
const MCPU := preload("res://scripts/meshcpu.gd")
const VehModel := preload("res://scripts/vehmodel.gd")
const FX := preload("res://scripts/fx.gd")

var throttle := 0.0     # -1..1 (negativo = ré)
var brake_in := 0.0     # 0..1
var steer_in := 0.0     # -1..1 (positivo = esquerda)
var handbrake := false
var max_engine := 5200.0
var max_brake := 60.0
var max_steer := 0.52
var police := false
var ai_target: Node3D = null
var driver: Node = null
var _lights: Array = []
var beacon := false        # só o giroflex (equipe desceu: sem som)
var siren_on := false      # sirene + giroflex (viaturas da polícia ligam; o jogador liga/desliga)
var _t := 0.0
var wheels: Array = []
var body_size := Vector3(1.8, 1.4, 4.6)
var seat := Vector3(0.38, 0.5, 0.0)
var seat_floor := -9.0          # altura do assoalho (pernas de quem senta cabem nele)
var _flip_t := 0.0
var kind := "sedan"
var spin: Array = []        # rodas visuais que giram sozinhas (moto)
var fork: Node3D            # garfo da moto (esterça)
var lean: Node3D            # inclinação visual da moto
var wheel_r := 0.33
# dano / batidas / destruição
signal crashed(car, dv)
signal destroyed(car)
var hp := 100.0
var dead := false
var _lastv := Vector3.ZERO
var _crash_cd := 0.0
var _fire_t := -1.0
# Evita recalcular todas as malhas em batidas repetidas de carros controlados pela IA.
# O carro do jogador continua recebendo deformação imediata em toda colisão.
var _npc_deform_cd := 0.0
var model_root: Node3D
var _smoke: CPUParticles3D
var _fire: CPUParticles3D
var paint_c := Color.WHITE
# porta do motorista (abre na animação de entrar/sair)
var door_info := {}
var door_node: Node3D
var pdoor_node: Node3D        # (Lote 63) porta do passageiro
var pdoor_open := 0.0
var door_cover: MeshInstance3D
var trunk_node: Node3D
var trunk_open := 0.0
var cargo := 0              # corpos no porta-malas
var unlocked := false       # vidro quebrado / tiro no vidro / carro próprio
var engine_hp := 100.0      # motor: batidas de frente estragam; 0 = motor morto
var burst: Array = []       # rodas com pneu estourado
var down := false           # moto caída (piloto derrubado)
signal engine_died(car)
var door_open := 0.0
var parked := false
var broken_wheels: Array = []
var lights_broken := false
const VMAX := {"hatch": 150.0, "sedan": 165.0, "suv": 155.0, "pickup": 150.0, "sport": 230.0, "police": 190.0, "taxi": 160.0, "moto": 175.0, "bus": 90.0,
	"van": 140.0, "bike": 30.0, "sportbike": 215.0, "offroad": 150.0, "super": 265.0, "truck": 105.0}

## kind: sedan, hatch, suv, pickup, sport ou police (modelo gerado por carmodel.gd).
var stick := Vector2.ZERO    # joystick do jogador (moto: puxar para trás + acelerar = empinar)
var wheelie_key := false
var wheelie := 0.0            # ângulo do empinado (rad)
signal wheelie_fall(car)
signal flipped(car)          # capotou e parou de cabeça para baixo/de lado (chama o guincho)
var _flip_sent := false
var mods := {}             # oficina tuning (tuning.gd)
var eng_mult := 1.0
var hold := false          # largada do racha: preso até o "VAI!"
var nitro_t := 0.0         # nitro (s restantes)
var draft := 0.0           # vácuo atrás de outro carro (0..1)
var vmax_mult := 1.0
var dmg_mult := 1.0
var variant := ""          # modelo real (bike/sportbike usam o comportamento de "moto")
## modelos prontos por tipo+cor: o 1º é gerado (caro: malhas montadas em GDScript), os seguintes são
## cópias do nó com as malhas compartilhadas (o amassado cria malha nova, então não vaza para os outros)
static var _model_cache := {}
## carros do carmodel: 1 modelo por tipo (cor de referência) e a tinta é trocada no clone; a cor só vai
## no material (antes a chave incluía a cor, e como cada carro tem cor sorteada o cache quase nunca acertava)
const REF_PAINT := Color(0.5, 0.5, 0.5)
func _built_model(kind: String, paint: Color) -> Dictionary:
	var vm: bool = variant in ["moto", "bus", "truck", "bike", "sportbike"]
	var key: String = variant + "|" + (paint.to_html() if vm else "ref")
	if not _model_cache.has(key):
		var b0: Dictionary = VehModel.build(variant, paint) if vm else CarModel.build(kind, REF_PAINT)
		if _model_cache.size() > 80:
			_model_cache.clear()
		_model_cache[key] = b0
	var b: Dictionary = _clone_built(_model_cache[key])
	if not vm and kind != "police" and kind != "taxi":
		var old: Material = M.car_paint(REF_PAINT)
		var nm: Material = M.car_paint(paint)
		if old != nm:
			for n in (b.root as Node).find_children("*", "MeshInstance3D", true, false):
				if n.material_override == old:
					n.material_override = nm
		b["paint"] = paint
	return b

static func _idx_path(root: Node, n: Node) -> Array:
	var out := []
	var cur := n
	while cur != root and cur != null:
		out.push_front(cur.get_index())
		cur = cur.get_parent()
	return out if cur == root else []

static func _follow(root: Node, path: Array) -> Node:
	var cur := root
	for i in path:
		cur = cur.get_child(i)
	return cur

static func _clone_val(v, root: Node, nroot: Node):
	if v is Node:
		if v == root:
			return nroot
		var pth := _idx_path(root, v)
		return _follow(nroot, pth) if not pth.is_empty() else (v as Node).duplicate()
	if v is Array:
		var a := []
		for x in v:
			a.append(_clone_val(x, root, nroot))
		return a
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _clone_val(v[k], root, nroot)
		return d
	return v

static func _clone_built(b: Dictionary) -> Dictionary:
	var root: Node = b.root
	var nroot: Node = root.duplicate()
	return _clone_val(b, root, nroot)

func setup(kind: String, paint: Color) -> void:
	police = kind == "police"
	variant = kind
	if kind in ["bike", "sportbike"]:
		kind = "moto"
	self.kind = kind
	var built: Dictionary = _built_model(kind, paint)
	var size: Vector3 = built.size
	mass = 1350.0 if size.z < 4.8 else 1700.0
	spin = built.get("spin", [])
	fork = built.get("fork")
	lean = built.get("lean")
	wheel_r = built.wr
	if kind == "moto":
		mass = 260.0
		max_engine = 1350.0
		max_brake = 14.0
		max_steer = 0.42
		if variant == "bike":
			mass = 95.0
			max_engine = 170.0       # pedalada: arranca devagar (antes 260 = parecia moto)
			max_brake = 6.0
		elif variant == "sportbike":
			max_engine = 1900.0
	elif kind == "truck":
		mass = 7200.0
		max_engine = 17000.0
		max_brake = 280.0
		max_steer = 0.48
	elif kind == "super":
		max_engine *= 1.45
	elif kind == "offroad":
		max_engine *= 1.15
	elif kind == "bus":
		mass = 9000.0
		max_engine = 26000.0
		max_brake = 380.0
		max_steer = 0.5
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	# centro de massa abaixo do eixo das rodas: o carro inclina mas não capota em curva normal
	center_of_mass = Vector3(0, 0.05, 0.05)
	angular_damp = 0.8
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(size.x - 0.1, 0.7, size.z - 0.1)
	cs.shape = bx
	cs.position = Vector3(0, 0.7, 0)
	add_child(cs)
	var cs2 := CollisionShape3D.new()
	var bx2 := BoxShape3D.new()
	bx2.size = Vector3(size.x * 0.78, maxf(0.3, size.y - 1.05), size.z * 0.42)
	cs2.shape = bx2
	cs2.position = Vector3(0, 1.05 + bx2.size.y * 0.5, -0.1)
	add_child(cs2)
	body_size = size
	seat = built.seat
	seat_floor = float(built.get("floor", -9.0))
	add_child(built.root)
	model_root = built.root
	paint_c = built.get("paint", paint)
	door_info = built.get("door", {})
	if not door_info.is_empty():
		_make_door()
	var wr: float = built.wr
	for wd in built.wheels:
		var w := VehicleWheel3D.new()
		var p: Vector3 = wd.pos
		w.position = Vector3(p.x, p.y + 0.14, p.z)
		w.wheel_radius = wr
		w.wheel_rest_length = 0.14
		w.suspension_travel = 0.2
		w.suspension_stiffness = 48.0
		w.suspension_max_force = 12000.0 * (mass / 1350.0) if mass > 1350.0 else 12000.0
		if kind == "bus":
			w.suspension_stiffness = 70.0
		elif kind == "moto":
			w.suspension_stiffness = 30.0
		w.damping_compression = 0.4
		w.damping_relaxation = 0.6
		w.wheel_friction_slip = 2.4
		w.wheel_roll_influence = 0.0
		w.use_as_steering = wd.front
		w.use_as_traction = not wd.front
		add_child(w)
		w.add_child(wd.node)
		wheels.append(w)
	if police:
		_light_bar()
	optimize_visuals(model_root)
	for w in wheels:
		for n in w.get_children():
			if n is MeshInstance3D:
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				n.visibility_range_end = 110.0
	_make_lod()

## peças pequenas não projetam sombra e somem de longe (vidro, faróis, detalhes); a carroceria fica
static func optimize_visuals(root: Node, far := 150.0) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if mi.visibility_range_end > 0.0:
			continue          # motorista/ocupante (já tem distância própria)
		var sz: Vector3 = mi.get_aabb().size
		var longest := maxf(sz.x, maxf(sz.y, sz.z))
		var mat = mi.material_override
		var glass: bool = mat is BaseMaterial3D and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		if glass or longest < 1.6 or (mat is BaseMaterial3D and mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if longest < 1.2:
			mi.visibility_range_end = 90.0
		elif far > 0.0:
			mi.visibility_range_end = far       # carroceria some longe (mapa grande = muitos carros)
			mi.visibility_range_end_margin = 10.0

## veículo visto de longe: o modelo detalhado some e aparece um modelo simples (caixas coloridas,
## ~100 triângulos, 1 malha) — antes cada carro desenhava milhares de triângulos em 15–20 malhas
var lod_proxy: MeshInstance3D
func _make_lod() -> void:
	if model_root == null:
		return
	if lod_proxy and is_instance_valid(lod_proxy):
		lod_proxy.queue_free()
	var d: float = M.lod_vehicle()
	var s := body_size
	var col: Color = paint_c if not police else Color(0.05, 0.05, 0.06)
	var dark := Color(0.06, 0.06, 0.07)
	var glass := Color(0.1, 0.13, 0.17)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == "moto":
		CarModel._box(st, Vector3(0.36, 0.5, s.z * 0.75), Vector3(0, 0.7, 0), col)
		CarModel._box(st, Vector3(0.12, wheel_r * 2.0, wheel_r * 2.0), Vector3(0, wheel_r, s.z * 0.38), dark)
		CarModel._box(st, Vector3(0.12, wheel_r * 2.0, wheel_r * 2.0), Vector3(0, wheel_r, -s.z * 0.38), dark)
	elif s.y > 2.6:
		# ônibus/caminhão: caixa + faixa de janelas
		CarModel._box(st, Vector3(s.x, s.y - 0.45, s.z), Vector3(0, 0.45 + (s.y - 0.45) * 0.5, 0), col)
		CarModel._box(st, Vector3(s.x + 0.03, 0.9, s.z * 0.86), Vector3(0, s.y * 0.68, 0), glass)
	else:
		var low := s.y * 0.5
		CarModel._box(st, Vector3(s.x, low - 0.25, s.z), Vector3(0, 0.25 + (low - 0.25) * 0.5, 0), col)
		CarModel._box(st, Vector3(s.x * 0.86, s.y - low, s.z * 0.5), Vector3(0, low + (s.y - low) * 0.5, -0.1), glass)
		CarModel._box(st, Vector3(s.x * 0.8, 0.06, s.z * 0.46), Vector3(0, s.y, -0.1), col)
	if kind != "moto":
		for w in wheels:
			CarModel._box(st, Vector3(0.28, wheel_r * 2.0, wheel_r * 2.0), Vector3(w.position.x, wheel_r, w.position.z), dark)
	lod_proxy = MeshInstance3D.new()
	lod_proxy.name = "lod"
	lod_proxy.mesh = MCPU.commit(st)
	lod_proxy.material_override = CarModel.vc_mat()
	lod_proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lod_proxy.visibility_range_begin = d
	lod_proxy.visibility_range_begin_margin = 4.0       # histerese: não fica trocando na borda
	lod_proxy.visibility_range_end = 220.0 * M.lod_k
	model_root.add_child(lod_proxy)
	# o detalhado só até a distância do LOD
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		if mi == lod_proxy or mi.get_parent().get_parent() is Node3D and mi.get_parent().get_parent().has_method("set_far") or (mi.visibility_range_end > 0.0 and mi.visibility_range_end < d):
			continue
		mi.visibility_range_end = d
		mi.visibility_range_end_margin = 4.0
	for w in wheels:
		for n in w.get_children():
			if n is MeshInstance3D:
				n.visibility_range_end = d

## ---------------------------------------------------------------------------------------------
## LOD intermediário (Lote 36): de MID_D até o LOD de caixas, as peças da carroceria (≈21 malhas =
## ≈21 draw calls) são desenhadas por UMA malha com uma superfície por material (≈6 draw calls),
## montada com as mesmas malhas/materiais/posições = visual idêntico. As peças originais continuam
## na cena (física, dano, portas, oficina…) e só saem da câmera pela camada MID_LAYER (a sombra
## continua vindo delas). A cada 0,25 s uma assinatura (malha, material, visível, posição local de
## cada peça) é conferida; mudou (porta, amassado, pintura, sangue, tiro, vidro) = malha refeita.
const MID_LAYER := 1 << 19
const MID_D := 11.0
static var _SPK := OS.get_environment("SPIKE") != ""
static var _mid_cache := {}          # assinatura -> ArrayMesh (carros iguais dividem a malha)
static var _mid_budget_f := -1
static var _mid_budget := 0
var _mid: MeshInstance3D
var _mid_on := false
var _mid_sig := 0
var _mid_chk := randf() * 0.25
var _mid_parts: Array = []
var _mid_rc := 0.0

static var mid_disabled := false
func _mid_ok() -> bool:
	if mid_disabled:
		_mid_off()
		return false
	return model_root != null and kind != "moto" and kind != "bus" and is_inside_tree()

func _mid_local(n: Node3D) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent()
	while p != null and p != model_root:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf

func _mid_collect() -> Array:
	var out: Array = []
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		if mi == lod_proxy or mi == _mid or mi == _mid_sh or mi in _lights or mi.mesh == null:
			continue
		# motorista/ocupante (humanoide) fica de fora
		var q: Node = mi.get_parent()
		var skip := false
		while q != null and q != model_root:
			if q.has_method("set_far") or q is Skeleton3D:
				skip = true
				break
			q = q.get_parent()
		if skip:
			continue
		out.append(mi)
	return out

## Lote 50: o material entra na assinatura como "papel" (ordem em que aparece), não pelo RID —
## carros do mesmo modelo com cores diferentes dividem a malha unida; a cor vai por material de superfície
var _mid_mats: Array = []
func _mid_mat_of(mi, si: int) -> Material:
	var m: Material = mi.material_override
	if m == null:
		m = mi.get_surface_override_material(si)
	if m == null:
		m = mi.mesh.surface_get_material(si)
	return m

func _mid_signature(parts: Array) -> int:
	var a: Array = []
	var mats: Array = []
	var mrid := {}
	for mi in parts:
		if not is_instance_valid(mi):
			a.append(-1)
			continue
		var vis: bool = mi.is_visible_in_tree()
		a.append(vis)
		if not vis:
			continue
		a.append(mi.mesh.get_rid())
		for si in mi.mesh.get_surface_count():
			var m := _mid_mat_of(mi, si)
			var r: RID = m.get_rid() if m else RID()
			if not mrid.has(r):
				mrid[r] = mats.size()
				mats.append(m)
			a.append(mrid[r])
		var xf := _mid_local(mi)
		a.append(xf.origin.snapped(Vector3.ONE * 0.001))
		a.append(xf.basis.x.snapped(Vector3.ONE * 0.001))
		a.append(xf.basis.y.snapped(Vector3.ONE * 0.001))
		a.append(xf.basis.z.snapped(Vector3.ONE * 0.001))
	_mid_mats = mats
	return hash(a)

func _mid_build(parts: Array, sig: int) -> void:
	var am: ArrayMesh = _mid_cache.get(sig)
	var _bt0 := Time.get_ticks_usec()
	if am == null:
		mid_builds += 1
		var sts := {}
		var keys := []
		var mrid := {}
		# (Lote 57) sombra do LOD médio: as peças que projetam sombra viram UMA malha só de posições
		# (mesma geometria = mesma sombra), em vez de 6–8 malhas no passo de sombra
		var shv := PackedVector3Array()
		var shi := PackedInt32Array()
		for mi in parts:
			if not is_instance_valid(mi) or not mi.is_visible_in_tree():
				continue
			var xf := _mid_local(mi)
			var casts: bool = mi.has_meta("cs0") or mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for si in mi.mesh.get_surface_count():
				if casts:
					var sa: Array = MCPU.surf(mi.mesh, si)
					var sv: PackedVector3Array = sa[Mesh.ARRAY_VERTEX]
					var base := shv.size()
					shv.append_array(xf * sv)
					var six = sa[Mesh.ARRAY_INDEX]
					if six == null or (six as PackedInt32Array).is_empty():
						for k in sv.size():
							shi.append(base + k)
					else:
						for k in six:
							shi.append(base + k)
				var m := _mid_mat_of(mi, si)
				var r: RID = m.get_rid() if m else RID()
				if not mrid.has(r):
					mrid[r] = mrid.size()
				# mesma superfície só com mesmo material E mesmo formato de vértice (misturar peça com e sem
				# cor/tangente/UV estragava as normais: para-choque branco, traseira escura)
				var fm: int = mi.mesh.surface_get_format(si) & (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2)
				# com e sem índice também não podem se misturar (o SurfaceTool perde os triângulos sem índice)
				var ix: bool = (mi.mesh.surface_get_format(si) & Mesh.ARRAY_FORMAT_INDEX) != 0
				var key := [mrid[r], fm, ix]
				if not sts.has(key):
					sts[key] = MCPU.acc_new()
					keys.append(key)
				MCPU.acc_add(sts[key], MCPU.surf(mi.mesh, si), xf)      # Lote 53: arrays inteiros, sem laço por vértice
		am = ArrayMesh.new()
		if OS.get_environment("MIDORD") == "1":
			keys.reverse()
		var roles := PackedInt32Array()
		for key2 in keys:
			if MCPU.acc_commit(sts[key2], am):
				roles.append(key2[0])
		am.set_meta("roles", roles)
		if shi.size() >= 3:
			var sh := ArrayMesh.new()
			var sarr := []
			sarr.resize(Mesh.ARRAY_MAX)
			sarr[Mesh.ARRAY_VERTEX] = shv
			sarr[Mesh.ARRAY_INDEX] = shi
			sh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sarr)
			am.set_meta("sh", sh)
		if _mid_cache.size() > 96:
			_mid_cache.clear()
		_mid_cache[sig] = am
		if prof_on:
			prof_midb += Time.get_ticks_usec() - _bt0
	if _mid == null or not is_instance_valid(_mid):
		_mid = MeshInstance3D.new()
		_mid.name = "mid"
		_mid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model_root.add_child(_mid)
	_mid.mesh = am
	_mid_apply_mats()
	_mid.visibility_range_end = M.lod_vehicle()
	_mid.visibility_range_end_margin = 4.0
	_mid_sig = sig
	var shm: Mesh = am.get_meta("sh", null)
	if shm != null and (_mid_sh == null or not is_instance_valid(_mid_sh)):
		_mid_sh = MeshInstance3D.new()
		_mid_sh.name = "mid_sh"
		_mid_sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if _sh_mat == null:
			_sh_mat = StandardMaterial3D.new()
		_mid_sh.material_override = _sh_mat
		model_root.add_child(_mid_sh)
	if _mid_sh and is_instance_valid(_mid_sh):
		_mid_sh.mesh = shm
		_mid_sh.visibility_range_end = M.lod_vehicle()

var _mid_applied: Array = []
func _mid_apply_mats() -> void:
	if _mid == null or not is_instance_valid(_mid) or _mid.mesh == null:
		return
	_mid_applied = _mid_mats.duplicate()
	var rl: PackedInt32Array = _mid.mesh.get_meta("roles", PackedInt32Array())
	for i in rl.size():
		_mid.set_surface_override_material(i, _mid_mats[rl[i]] if rl[i] < _mid_mats.size() else null)

var _mid_sh: MeshInstance3D
static var _sh_mat: StandardMaterial3D
func _mid_set_layers(parts: Array, hide: bool) -> void:
	# a sombra passa para a malha única (_mid_sh) enquanto o LOD médio está ligado
	var sh_ok: bool = hide and _mid_sh != null and is_instance_valid(_mid_sh) and _mid_sh.mesh != null
	for mi in parts:
		if is_instance_valid(mi):
			mi.layers = MID_LAYER if hide else 1
			if sh_ok:
				if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					mi.set_meta("cs0", mi.cast_shadow)
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif mi.has_meta("cs0"):
				mi.cast_shadow = mi.get_meta("cs0")
				mi.remove_meta("cs0")
	if _mid_sh != null and is_instance_valid(_mid_sh):
		_mid_sh.visible = sh_ok

func _mid_off() -> void:
	if _mid_on:
		_mid_on = false
		_mid_set_layers(_mid_parts, false)
		if _mid and is_instance_valid(_mid):
			_mid.visible = false
		if _mid_sh and is_instance_valid(_mid_sh):
			_mid_sh.visible = false

func _mid_tick(dt: float) -> void:
	_mid_chk -= dt
	if _mid_chk > 0.0:
		return
	_mid_chk = 0.25
	if not _mid_ok():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var d: float = cam.global_position.distance_to(model_root.global_position)
	var lod_d: float = M.lod_vehicle()
	if d > lod_d + 8.0:
		return                        # longe: só as caixas do LOD aparecem; deixa como está
	var want: bool = d > (MID_D if _mid_on else MID_D + 1.5)
	if not want:
		_mid_off()
		return
	# orçamento: no máximo 1 malha montada por quadro (8–9 ms cada no PC) (no resto, fica com o modelo completo)
	var f := Engine.get_physics_frames()
	if f != _mid_budget_f:
		_mid_budget_f = f
		_mid_budget = 1
	# Lote 50: a lista de peças (busca recursiva no modelo) só é refeita a cada 2 s; a assinatura
	# continua a cada 0,25 s (porta abrindo, amassado, pintura etc. refazem a malha como antes)
	_mid_rc -= 0.25
	var parts: Array = _mid_parts
	if _mid_rc <= 0.0 or parts.is_empty():
		_mid_rc = 2.0
		parts = _mid_collect()
	if parts.size() < 8:
		_mid_off()
		return
	var sig := _mid_signature(parts)
	if _mid_on and sig == _mid_sig and _mid_mats != _mid_applied:
		_mid_apply_mats()          # só a pintura mudou: a malha é a mesma
	if not _mid_on or sig != _mid_sig or parts.size() != _mid_parts.size():
		if sig != _mid_sig and not _mid_cache.has(sig):
			if _mid_budget <= 0:
				_mid_off()
				_mid_chk = 0.05
				return
			_mid_budget -= 1
		_mid_set_layers(_mid_parts, false)
		var _mt0 := Time.get_ticks_usec()
		_mid_build(parts, sig)
		if _SPK and Time.get_ticks_usec() - _mt0 > 8000:
			print("SPKD mid ms=", (Time.get_ticks_usec() - _mt0) / 1000)
		_mid_parts = parts
	_mid_set_layers(_mid_parts, true)
	_mid.visible = true
	_mid_on = true

func make_police() -> void:
	police = true
	_light_bar()

## oficina: nova pintura (troca o material da tinta da carroceria e da porta)
func repaint(c: Color) -> void:
	var old: Material = M.car_paint(paint_c)
	var nm: Material = M.car_paint(c)
	for n in model_root.find_children("*", "MeshInstance3D", true, false):
		if n.material_override == old:
			n.material_override = nm
	if door_node:
		for n in door_node.find_children("*", "MeshInstance3D", true, false):
			if n.material_override == old:
				n.material_override = nm
	paint_c = c
	_make_lod()

## tiro no vidro: 1º trinca (branco leitoso), 2º estilhaça (some) — devolve true se acertou vidro
var _glass_hits := 0
func break_glass() -> bool:
	var gl: Array = []
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		var m = mi.material_override
		if m is StandardMaterial3D and m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and not m.vertex_color_use_as_albedo and mi.visible and mi.name != "mods":
			gl.append(mi)
	if gl.is_empty():
		return false
	_glass_hits += 1
	unlocked = true
	var sc := get_tree().current_scene
	if _glass_hits == 1:
		var cr := StandardMaterial3D.new()
		cr.albedo_color = Color(0.82, 0.86, 0.88, 0.72)
		cr.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cr.roughness = 0.6
		for mi in gl:
			if not mi.has_meta("glass_orig"):
				mi.set_meta("glass_orig", mi.material_override)
			mi.material_override = cr
		sc.audio.play("glass" if sc.audio.sounds.has("glass") else "hit", global_position, -4.0)
	else:
		for mi in gl:
			mi.visible = false
		sc.audio.play("glass" if sc.audio.sounds.has("glass") else "hit", global_position, 2.0)
		FX.sparks(sc, global_position + Vector3(0, body_size.y * 0.75, 0))
	return true

## oficina: conserto (vida, motor, fumaça/fogo e pneus)
func repair() -> void:
	down = false
	hp = 100.0
	_glass_hits = 0
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("glass_orig"):
			mi.material_override = mi.get_meta("glass_orig")
			mi.remove_meta("glass_orig")
			mi.visible = true
	engine_hp = 100.0
	burn_t = 0.0
	if _burn_fire and is_instance_valid(_burn_fire):
		_burn_fire.queue_free()
	_burn_fire = null
	if _smoke and is_instance_valid(_smoke):
		_smoke.queue_free()
	_smoke = null
	if _fire and is_instance_valid(_fire):
		_fire.queue_free()
	_fire = null
	for w in wheels:
		w.wheel_friction_slip = 2.4
		w.suspension_stiffness = maxf(w.suspension_stiffness, 30.0)
	unbend()

## viatura toda preta (3 estrelas ou mais)
func paint_black() -> void:
	var blk := M.car_paint(Color(0.03, 0.03, 0.035))
	for n in model_root.find_children("*", "MeshInstance3D", true, false):
		var m = n.material_override
		if m is StandardMaterial3D and m.albedo_color.r > 0.85 and m.albedo_color.g > 0.85 and not m.transparency:
			n.material_override = blk

func _light_bar() -> void:
	var size := body_size
	if kind == "moto":
		# moto: duas luzes pequenas atrás do banco, presas na inclinação (antes a barra de carro
		# ficava flutuando na altura da cabeça do piloto)
		var host: Node3D = lean if lean != null else model_root
		for s in [-1.0, 1.0]:
			var b2 := MeshInstance3D.new()
			var bm2 := BoxMesh.new()
			bm2.size = Vector3(0.09, 0.09, 0.09)
			b2.mesh = bm2
			b2.position = Vector3(0.13 * s, 1.05, -0.78)
			b2.material_override = M.emissive(Color(1, 0.1, 0.1) if s < 0 else Color(0.1, 0.3, 1), 3.0)
			host.add_child(b2)
			_lights.append(b2)
		return
	if true:
		for s in [-1.0, 1.0]:
			var b := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.5, 0.12, 0.24)
			b.mesh = bm
			b.position = Vector3(0.3 * s, size.y + 0.16, -0.1)
			b.material_override = M.emissive(Color(1, 0.1, 0.1) if s < 0 else Color(0.1, 0.3, 1), 3.0)
			add_child(b)
			_lights.append(b)

func _make_door() -> void:
	door_node = door_info.get("node")
	pdoor_node = door_info.get("pnode")
	trunk_node = door_info.get("trunk")
	hood_node = door_info.get("hood")
	bumpers = door_info.get("bumpers", {})
	for k in bumpers:
		_bump0[k] = bumpers[k].transform
	if hood_node:
		_hood0 = hood_node.transform

## 0 = fechada, 1 = aberta (~70°). A porta é a peça recortada da própria carroceria.
func set_door(a: float) -> void:
	door_open = a
	if door_node:
		door_node.rotation.y = -maxf(a * 1.2, door_ajar)

## porta do passageiro (dobradiça do outro lado: gira ao contrário)
func set_pdoor(a: float) -> void:
	pdoor_open = a
	if pdoor_node:
		pdoor_node.rotation.y = a * 1.2

func has_pdoor() -> bool:
	return pdoor_node != null and not door_info.is_empty()

## ponto na calçada ao lado da porta do passageiro
func pdoor_world() -> Vector3:
	if door_info.is_empty():
		return global_transform * Vector3(-body_size.x * 0.5 - 0.7, 0, seat.z)
	return global_transform * Vector3(-door_info.x - 0.75, 0, (door_info.zf + door_info.zb) * 0.5 - 0.3)

func set_trunk(a: float) -> void:
	trunk_open = a
	if trunk_node:
		trunk_node.rotation.x = maxf(a * 1.15, trunk_pop)

func trunk_world() -> Vector3:
	return global_transform * Vector3(0, 0, -body_size.z * 0.5 - 0.8)

func door_world() -> Vector3:
	## ponto na calçada ao lado da porta do motorista
	if door_info.is_empty():
		return global_transform * Vector3(body_size.x * 0.5 + 0.7, 0, seat.z)
	return global_transform * Vector3(door_info.x + 0.75, 0, (door_info.zf + door_info.zb) * 0.5 - 0.3)

func take_damage(d: float) -> void:
	freeze = false
	if dead or d <= 0.0:
		return
	d *= dmg_mult
	hp -= d
	if variant == "bike":
		# Lote 40: bicicleta não tem motor nem tanque — não solta fumaça nem pega fogo, só quebra
		if hp <= 0.0:
			explode()
		return
	if hp < 35.0 and _smoke == null:
		_smoke = FX.smoke_emitter(model_root, Vector3(0, body_size.y * 0.6, body_size.z * 0.38))
	if hp < 12.0 and _fire == null:
		_fire = FX.fire_emitter(model_root, Vector3(0, body_size.y * 0.55, body_size.z * 0.38))
		_fire_t = 6.0
		burn_t = maxf(burn_t, 6.0)
	if hp <= -30.0:
		explode()

## fogo (molotov, poça em chamas): o carro queima por um tempo — a lataria escurece aos poucos,
## pneus estouram, vidros quebram e ele perde vida (pode chegar a explodir)
var burn_t := 0.0
var _burn_fx_t := 0.0
var _soot := 0
var _burn_fire: CPUParticles3D
func ignite(t := 12.0) -> void:
	if dead or variant == "bike":
		return
	freeze = false
	hold_far = false
	if _fire == null and (_burn_fire == null or not is_instance_valid(_burn_fire)):
		_burn_fire = FX.fire_emitter(model_root, Vector3(0, body_size.y * 0.5, 0))
	burn_t = maxf(burn_t, t)

func _burn_tick(dt: float) -> void:
	burn_t -= dt
	take_damage(dt * 3.2)
	_burn_fx_t -= dt
	if _burn_fx_t <= 0.0:
		_burn_fx_t = randf_range(1.2, 2.2)
		var r := randf()
		if r < 0.4:
			var ok: Array = wheels.filter(func(w): return not (w in burst) and not (w in broken_wheels))
			if not ok.is_empty():
				burst_tire(ok[randi() % ok.size()])
				get_tree().current_scene.audio.play("hit", global_position, -2.0)
		elif r < 0.75:
			break_glass()
		if _soot < 6:
			_soot += 1
			repaint(paint_c.darkened(0.2))         # a tinta vai ficando chamuscada
	if burn_t <= 0.0 and _burn_fire and is_instance_valid(_burn_fire):
		_burn_fire.emitting = false
		var bf := _burn_fire
		get_tree().create_timer(1.5).timeout.connect(func(): if is_instance_valid(bf): bf.queue_free())
		_burn_fire = null

func explode() -> void:
	if dead:
		return
	if variant == "bike":
		_wreck_bike()
		return
	dead = true
	siren_on = false      # Lote 45: viatura explodida não continua tocando a sirene
	beacon = false
	hp = 0.0
	throttle = 0.0
	ai_target = null
	engine_force = 0.0
	brake = 4.0
	var burnt := M.plain(Color(0.06, 0.055, 0.05), 0.95)
	for n in model_root.find_children("*", "MeshInstance3D", true, false):
		n.material_override = burnt
	for w in wheels:
		for n in w.find_children("*", "MeshInstance3D", true, false):
			n.material_override = burnt
	if _fire == null:
		_fire = FX.fire_emitter(model_root, Vector3(0, body_size.y * 0.55, 0))
	apply_central_impulse(Vector3(randf_range(-1, 1), 6.0, randf_range(-1, 1)) * mass)
	apply_torque_impulse(Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * mass * 1.5)
	destroyed.emit(self)
	get_tree().create_timer(14.0).timeout.connect(func(): if is_instance_valid(_fire): _fire.emitting = false)

## bicicleta destruída: fica torta e largada no chão (sem explosão, fogo ou fumaça)
func _wreck_bike() -> void:
	dead = true
	hp = 0.0
	throttle = 0.0
	ai_target = null
	engine_force = 0.0
	brake = 3.0
	var mn = get_tree().current_scene
	for k in 3:
		FX.debris(mn, global_position + Vector3(0, 0.6, 0), Color(0.15, 0.15, 0.16), linear_velocity * 0.5 + Vector3(randf_range(-2, 2), 2.5, randf_range(-2, 2)), Vector3(0.05, 0.05, 0.5))
	if fork:
		fork.rotation.y = randf_range(-0.9, 0.9)
	for n in model_root.find_children("*", "MeshInstance3D", true, false):
		if n.position.length() > 0.4 and randf() < 0.25:
			n.rotation += Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), randf_range(-0.4, 0.4))
	apply_torque_impulse(global_transform.basis.z * mass * randf_range(-2.0, 2.0))
	if mn and mn.get("player") and mn.player.vehicle == self:
		var vel := linear_velocity
		mn.eject_player(Vector3.ZERO)
		mn.combat.knockdown(vel + Vector3(0, 3.0, 0), 1.5)
	if mn and mn.get("audio"):
		mn.audio.play("hit", global_position, 0.0)

var _lastv_prev := Vector3.INF
var _dv_local := Vector3.ZERO

## batida: amassa a peça do lado do impacto (para-choque, capô, porta, porta-malas, roda)
func _impact(dv: float) -> void:
	_impact_at(Vector3(-_dv_local.x, 0, -_dv_local.z), dv * 0.9)

func _dent(dv: float) -> void:
	if model_root == null:
		return
	var k := clampf((dv - 6.0) * 0.004, 0.0, 0.05)
	model_root.scale.z = maxf(0.88, model_root.scale.z - k)
	model_root.scale.y = maxf(0.9, model_root.scale.y - k * 0.4)
	model_root.rotation.z = clampf(model_root.rotation.z + randf_range(-k, k), -0.05, 0.05)

## batida com outro veículo: os dois levam dano pela velocidade relativa (antes só quem freava bruscamente)
var _hit_cd := {}
func _on_body_entered(other: Node) -> void:
	if not _SPK:
		_on_body_entered2(other)
		return
	var t0 := Time.get_ticks_usec()
	_on_body_entered2(other)
	if Time.get_ticks_usec() - t0 > 20000:
		print("SPKD body_entered ms=", (Time.get_ticks_usec() - t0) / 1000, " ", name, " other=", other.name, " ", other.get_class())

func _on_body_entered2(other: Node) -> void:
	if not (other is VehicleBody3D or other is CharacterBody3D) or not other.has_method("take_damage"):
		return
	var t := Time.get_ticks_msec()
	if _hit_cd.get(other.get_instance_id(), 0) > t:
		return
	_hit_cd[other.get_instance_id()] = t + 400
	var ov: Vector3 = other.linear_velocity if "linear_velocity" in other else Vector3.ZERO
	var rel := (linear_velocity - ov).length()
	# Lote 47: o jogador bateu na viatura (com policial dentro) → procurado e perseguição
	if police and rel > 2.5 and not dead and _mainn != null and _mainn.get("player") != null and other == _mainn.player.vehicle:
		_mainn.police.bumped(self)
	# Lote 47: fala do jogador (batida em outro veículo) — antes do sinal de batida, que fala "parede"
	if _mainn != null and _mainn.get("pvoice") != null and _mainn.get("player") != null and _mainn.player.vehicle != null \
			and (self == _mainn.player.vehicle or other == _mainn.player.vehicle) and other is VehicleBody3D:
		_mainn.pvoice.car_hit_vehicle(rel)
	if rel < 6.0:
		return
	var dir: Vector3 = (other.global_position - global_position)
	dir.y = 0
	var local := global_transform.basis.inverse() * dir.normalized()
	var my_share := 0.5 + 0.5 * clampf((ov.length() - linear_velocity.length()) / maxf(rel, 1.0), -1.0, 1.0)
	var sev := rel * (0.6 + my_share * 0.8)
	_impact_at(local, sev)
	take_damage(maxf(0.0, sev - 6.0) * 2.6)
	set_meta("last_crash", sev)
	var tc := Time.get_ticks_usec()
	crashed.emit(self, sev)
	if _SPK and Time.get_ticks_usec() - tc > 20000:
		print("SPKD crashed_signal ms=", (Time.get_ticks_usec() - tc) / 1000, " conns=", crashed.get_connections().map(func(c): return str(c.callable)))

# ---------------------------------------------------------------- dano por peça
var hood_node: Node3D
var bumpers := {}             # 1.0 = dianteiro, -1.0 = traseiro (nós "pc_d"/"pc_t" do carmodel)
var _bump0 := {}
var _hood0 := Transform3D.IDENTITY
var part_dmg := {}            # peça -> dano acumulado
var door_ajar := 0.0          # porta entortada pela batida (fica entreaberta)
var trunk_pop := 0.0          # tampa do porta-malas estourada
var hood_pop := 0.0           # capô levantado/dobrado
var bent: Array = []          # rodas entortadas

## deforma a lataria de verdade: a peça atingida afunda, enruga, solta ou abre conforme a força
## atropelou alguém: amassado pequeno no ponto do impacto (mais fundo quanto mais rápido); acima de
## ~15 m/s o corpo bate no para-brisa e trinca o vidro
func bump_dent(world_pos: Vector3, spd: float) -> void:
	if model_root == null or kind in ["moto"]:
		return
	var lp: Vector3 = global_transform.affine_inverse() * world_pos
	var ld := Vector3(lp.x, 0, lp.z)
	if ld.length() < 0.01:
		ld = Vector3(0, 0, 1)
	ld = ld.normalized()
	var hx: float = body_size.x * 0.5
	var hz: float = body_size.z * 0.5
	var k := 1.0 / maxf(absf(ld.x) / hx, absf(ld.z) / hz)
	var pt := ld * k + Vector3(0, 0.75, 0)
	var depth := clampf((spd - 6.0) * 0.009, 0.02, 0.13)
	_deform(model_root, pt, ld, depth, 0.45 + depth, Vector3.ONE)
	if spd > 15.0 and ld.z > 0.6 and _glass_hits == 0:
		break_glass()          # o corpo bate no para-brisa: trinca

func _impact_at(local_dir: Vector3, sev: float) -> void:
	if model_root == null or sev < 7.0:
		return
	var hx: float = body_size.x * 0.5
	var hz: float = body_size.z * 0.5
	var ld := Vector3(local_dir.x, 0, local_dir.z)
	if ld.length() < 0.01:
		ld = Vector3(0, 0, 1)
	ld = ld.normalized()
	var k := 1.0 / maxf(absf(ld.x) / hx, absf(ld.z) / hz)
	var pt := ld * k + Vector3(0, 0.65, 0)
	var depth := clampf((sev - 7.0) * 0.028, 0.03, 0.5)
	var big: float = 1.7 if body_size.z > 6.5 else 1.0      # ônibus/caminhão: amassado maior
	# frente/trás: a batida enruga a largura toda; lateral: um trecho mais comprido da porta
	var stretch := Vector3(0.5, 1.0, 1.0) if absf(ld.z) > 0.6 else Vector3(1.0, 1.0, 0.7)
	# A busca das peças e a preparação da malha são caras em GDScript.
	# Em carros NPC, agrupa batidas próximas e limita a deformação visual a 1 a cada 0,45 s.
	# Dano, física, quebra de peças e efeitos continuam funcionando normalmente.
	var player_car: bool = _mainn != null and is_instance_valid(_mainn.player) and _mainn.player.vehicle == self
	if player_car or _npc_deform_cd <= 0.0:
		var _dt0 := Time.get_ticks_usec()
		_deform(model_root, pt, ld, depth * (1.3 if big > 1.0 else 1.0), (0.75 + depth) * big, stretch)
		_npc_deform_cd = 0.45
		if _SPK and Time.get_ticks_usec() - _dt0 > 8000:
			print("SPKD deform ms=", (Time.get_ticks_usec() - _dt0) / 1000, " ", name)
	var e := sev - 7.0
	var front := ld.z > 0.6
	var rear := ld.z < -0.6
	if front or rear:
		var bk: float = 1.0 if front else -1.0
		_bumper_hit(bk, e, ld)
		if front:
			_add_part("hood", e)
			if hood_node and part_dmg.hood > 6.0:
				hood_pop = minf(0.75, hood_pop + e * 0.02)
				hood_node.transform = _hood0 * Transform3D(Basis(Vector3.RIGHT, -hood_pop * (0.35 if part_dmg.hood < 22.0 else 1.0)), Vector3.ZERO)
			if part_dmg.hood > 16.0 and _glass_hits == 0:
				break_glass()          # para-brisa trinca
		else:
			_add_part("trunk", e)
			if trunk_node and part_dmg.trunk > 8.0:
				trunk_pop = minf(0.6, trunk_pop + e * 0.03)
				set_trunk(trunk_open)
	else:
		var side: float = signf(ld.x)
		_add_part("door_%d" % int(side), e)
		if side > 0.0 and door_node and part_dmg["door_1"] > 10.0:
			door_ajar = minf(0.13, door_ajar + e * 0.006)
			set_door(door_open)
	# roda perto do ponto de impacto: pneu murcha e a roda entorta (cambagem)
	if e > 6.0 and kind != "moto":
		for w in wheels:
			var wp: Vector3 = w.position
			if Vector2(wp.x - pt.x, wp.z - pt.z).length() < 1.35 and not (w in bent):
				bent.append(w)
				burst_tire(w)
				for n in w.get_children():
					if n is Node3D:
						n.rotation.z = signf(wp.x) * randf_range(0.12, 0.28)
				break
	# batida de frente estraga o motor e quebra os faróis
	if front:
		engine_hp -= e * 5.5
		if engine_hp < 35.0 and _smoke == null and variant != "bike":
			_smoke = FX.smoke_emitter(model_root, Vector3(0, body_size.y * 0.6, hz * 0.75))
		if engine_hp <= 0.0 and engine_hp + e * 5.5 > 0.0:
			engine_died.emit(self)
		if sev > 11.0 and not lights_broken:
			lights_broken = true
			var lf := model_root.find_child("lights_front", true, false)
			if lf:
				lf.visible = false
			FX.sparks(get_tree().current_scene, global_transform * Vector3(0, 0.7, hz))
	# roda arrancada (batida muito forte)
	if sev > 17.0 and randf() < 0.4 and wheels.size() >= 4 and broken_wheels.size() < 2:
		var sd := signf(ld.x) if absf(ld.x) > 0.3 else (1.0 if randf() < 0.5 else -1.0)
		var best: VehicleWheel3D = null
		for w in wheels:
			if w in broken_wheels:
				continue
			if signf(w.position.x) == sd and ((w.position.z > 0.0) == (not rear)):
				best = w
		if best:
			broken_wheels.append(best)
			for n in best.get_children():
				if n is Node3D:
					n.visible = false
			best.wheel_friction_slip = 0.45
			best.suspension_stiffness *= 0.35
			FX.debris(get_tree().current_scene, best.global_position, Color(0.06, 0.06, 0.06), linear_velocity * 0.6 + Vector3(sd * 3.0, 4.0, 0), Vector3(0.24, wheel_r * 2.0, wheel_r * 2.0))

func _add_part(p: String, e: float) -> void:
	part_dmg[p] = part_dmg.get(p, 0.0) + e

## para-choque: afunda → fica pendurado de um lado → cai (vira destroço)
func _bumper_hit(bk: float, e: float, ld: Vector3) -> void:
	var key := "pc_d" if bk > 0.0 else "pc_t"
	_add_part(key, e)
	var bn = bumpers.get(bk)
	if bn == null or not is_instance_valid(bn) or not bn.visible:
		return
	var d: float = part_dmg[key]
	var t0: Transform3D = _bump0[bk]
	var push := minf(0.22, d * 0.008)
	var hang := 0.0 if d < 14.0 else minf(0.5, (d - 14.0) * 0.025)
	var sd := -1.0 if ld.x > 0.0 else 1.0
	bn.transform = t0 * Transform3D(Basis(Vector3.FORWARD, sd * hang) * Basis(Vector3.RIGHT, bk * hang * 0.4), Vector3(0, -hang * 0.25, -bk * push))
	if d > 30.0:
		# solta: o para-choque cai como destroço
		bn.visible = false
		FX.debris(get_tree().current_scene, bn.global_position, paint_c, linear_velocity * 0.5 + Vector3(randf_range(-2, 2), 2.5, 0), Vector3(body_size.x * 0.85, 0.24, 0.26))
		FX.sparks(get_tree().current_scene, bn.global_position)

## Amassado: o carro do jogador amassa na hora; os outros (polícia/trânsito batendo sem parar numa
## perseguição) entram numa fila e são amassados 1 por quadro de física — antes várias batidas no mesmo
## quadro somavam 10–15 ms cada (no celular, engasgos de 50–150 ms). Enquanto isso o carro mostra o
## modelo completo (sem a malha unida do LOD médio) e só volta a unir ~1 s depois da última batida.
static var _dq: Array = []
static var _dq_f := -1
func _deform(root: Node, pt: Vector3, dir: Vector3, depth: float, radius: float, stretch := Vector3.ONE) -> void:
	_mid_off()
	_mid_chk = 1.0
	var mn = get_tree().current_scene if is_inside_tree() else null
	if mn != null and mn.get("player") != null and mn.player.vehicle == self:
		_deform_now(root, pt, dir, depth, radius, stretch)
		return
	while _dq.size() > 60:
		_dq.pop_front()
	_deform_split(root, pt, dir, depth, radius, stretch)

static func _deform_queue() -> void:
	var f := Engine.get_physics_frames()
	if f == _dq_f:
		return
	_dq_f = f
	while not _dq.is_empty():
		var j: Array = _dq.pop_front()
		if is_instance_valid(j[0]) and is_instance_valid(j[1]):
			j[0]._mid_off()
			j[0]._mid_chk = maxf(j[0]._mid_chk, 1.0)
			var t0 := Time.get_ticks_usec()
			if j[1] is MeshInstance3D and is_instance_valid(j[7]):
				j[0]._deform_mesh(j[1], j[7], j[2], j[3], j[4], j[5], j[6])
			if _SPK and Time.get_ticks_usec() - t0 > 8000:
				print("SPKD deformq ms=", (Time.get_ticks_usec() - t0) / 1000, " fila=", _dq.size())
			return

func _deform_now(root: Node, pt: Vector3, dir: Vector3, depth: float, radius: float, stretch := Vector3.ONE) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		_deform_mesh(n as MeshInstance3D, root, pt, dir, depth, radius, stretch)

## Lote 53: fila por PEÇA (não por carro): cada passo de física amassa uma malha só. Antes uma batida
## amassava todas as peças do carro no mesmo quadro (12–20 ms no celular).
func _deform_split(root: Node, pt: Vector3, dir: Vector3, depth: float, radius: float, stretch := Vector3.ONE) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not (mi.mesh is ArrayMesh) or mi.get_parent() is VehicleWheel3D or mi.name == "lod" or mi.name == "mid" or not mi.visible:
			continue
		var xf: Transform3D = (model_root.global_transform.affine_inverse() * mi.global_transform)
		var lp: Vector3 = xf.affine_inverse() * pt
		if not mi.mesh.get_aabb().grow(radius / minf(stretch.x, minf(stretch.y, stretch.z))).has_point(lp):
			continue
		_dq.append([self, mi, pt, dir, depth, radius, stretch, root])

func _deform_mesh(mi: MeshInstance3D, root: Node, pt: Vector3, dir: Vector3, depth: float, radius: float, stretch := Vector3.ONE) -> void:
	if mi.mesh == null or not (mi.mesh is ArrayMesh) or mi.get_parent() is VehicleWheel3D or mi.name == "lod" or not mi.visible:
		return
	# a malha unida do LOD médio NÃO se amassa: ela é refeita das peças (que amassam) pela assinatura.
	# Amassar ela custava muito (10–20 mil vértices em GDScript a cada batida = engasgo na perseguição)
	# e dava erro de índice quando ela era refeita com outro número de vértices.
	if mi == _mid or mi.name == "mid":
		return
	# não amassa o motorista/piloto (moto: ele fica dentro do modelo)
	var anc: Node = mi.get_parent()
	var person := false
	while anc != null and anc != root:
		if anc.has_method("set_far"):
			person = true
			break
		anc = anc.get_parent()
	if person:
		return
	var mesh := mi.mesh as ArrayMesh
	var xf: Transform3D = (model_root.global_transform.affine_inverse() * mi.global_transform)
	var inv := xf.affine_inverse()
	var lp: Vector3 = inv * pt
	var ldir: Vector3 = (inv.basis * dir).normalized()
	var pa: Vector3 = ldir.cross(Vector3.UP).normalized() if absf(ldir.y) < 0.9 else Vector3.RIGHT
	var pb: Vector3 = ldir.cross(pa).normalized()
	var aabb := mesh.get_aabb().grow(radius / minf(stretch.x, minf(stretch.y, stretch.z)))
	if not aabb.has_point(lp):
		return
	var m0: ArrayMesh = mi.get_meta("mesh0") if mi.has_meta("mesh0") else mesh
	var maxd: float = 0.42 if body_size.z > 6.5 else 0.2      # amassado máximo por ponto
	# vértices guardados na própria malha (meta "vc"): sem copiar todos os arrays de cada superfície só
	# para descobrir que a batida não chega nela
	var vc: Array = _vcache(mesh)
	var hit_s := {}
	for si in vc.size():
		var vv: PackedVector3Array = vc[si]
		for v in vv:
			if ((v - lp) * stretch).length_squared() < radius * radius:
				hit_s[si] = true
				break
	if hit_s.is_empty():
		return
	var v0c: Array = _vcache(m0)
	var out := ArrayMesh.new()
	var changed := false
	var out_vc: Array = []
	for si in mesh.get_surface_count():
		var arr: Array = MCPU.surf(mesh, si)
		if not hit_s.has(si):
			out_vc.append(vc[si])
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			MCPU.remember(out, si, arr)
			out.surface_set_material(si, mesh.surface_get_material(si))
			return
		arr = arr.duplicate()           # os arrays guardados são compartilhados: amassar numa cópia
		var vs: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		var v0s: PackedVector3Array = v0c[si] if si < v0c.size() and (v0c[si] as PackedVector3Array).size() == vs.size() else vs.duplicate()
		var any := false
		for vi in vs.size():
			var v: Vector3 = vs[vi]
			var dd := ((v - lp) * stretch).length()
			if dd < radius:
				var f := 1.0 - dd / radius
				# afunda + vincos (enrugado) para a lataria não ficar "lisa" depois da batida
				# vinco calculado só nas coordenadas da superfície (perpendiculares à batida): a chapa e a
				# face interna amassam juntas (antes a face interna escura atravessava a porta)
				var crease := sin(v.dot(pa) * 21.0) * sin(v.dot(pb) * 17.0)
				var nv: Vector3 = v - ldir * (depth * f * f + crease * depth * 0.16 * f)
				var off: Vector3 = nv - v0s[vi]
				if off.length() > maxd:
					nv = v0s[vi] + off.normalized() * maxd
				vs[vi] = nv
				any = true
		if any:
			changed = true
			arr[Mesh.ARRAY_VERTEX] = vs
			arr[Mesh.ARRAY_NORMAL] = _normals(vs, arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array())
			if arr[Mesh.ARRAY_TANGENT] != null:
				arr[Mesh.ARRAY_TANGENT] = null
		out_vc.append(vs)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		MCPU.remember(out, si, arr)
		out.surface_set_material(si, mesh.surface_get_material(si))
	if false:
		print("DEF porta mesh=", mi.material_override.resource_name if mi.material_override else "-", " col=", mi.material_override.albedo_color if mi.material_override is StandardMaterial3D else "", " changed=", changed, " lp=", lp.snapped(Vector3.ONE * 0.01), " aabb=", mesh.get_aabb())
	if changed:
		if not mi.has_meta("mesh0"):
			mi.set_meta("mesh0", mesh)
		out.set_meta("vc", out_vc)
		mi.mesh = out

## vértices de cada superfície de uma malha, guardados nela (malhas de modelo são compartilhadas entre
## carros iguais: a leitura vale para todos; malha amassada é só deste carro)
static func _vcache(m: ArrayMesh) -> Array:
	if m.has_meta("vc"):
		return m.get_meta("vc")
	var vc: Array = []
	for si in m.get_surface_count():
		vc.append(MCPU.surf(m, si)[Mesh.ARRAY_VERTEX])
	m.set_meta("vc", vc)
	return vc

## normais recalculadas depois de amassar (com as antigas o amassado quase não aparecia na luz)
static func _normals(vs: PackedVector3Array, ix: PackedInt32Array) -> PackedVector3Array:
	var ns := PackedVector3Array()
	ns.resize(vs.size())
	if ix.size() > 0:
		for t in range(0, ix.size() - 2, 3):
			var a := ix[t]
			var b := ix[t + 1]
			var c := ix[t + 2]
			var fn := (vs[c] - vs[a]).cross(vs[b] - vs[a])      # Godot: frente = sentido horário
			ns[a] += fn
			ns[b] += fn
			ns[c] += fn
	else:
		for t in range(0, vs.size() - 2, 3):
			var fn2 := (vs[t + 2] - vs[t]).cross(vs[t + 1] - vs[t])
			ns[t] = fn2
			ns[t + 1] = fn2
			ns[t + 2] = fn2
	for i in ns.size():
		ns[i] = ns[i].normalized() if ns[i].length_squared() > 1e-12 else Vector3.UP
	return ns

## conserto (oficina): desamassa a lataria e devolve capô, para-choques, porta, porta-malas e rodas
func unbend() -> void:
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("mesh0"):
			mi.mesh = mi.get_meta("mesh0")
			mi.remove_meta("mesh0")
	for kb in bumpers:
		if is_instance_valid(bumpers[kb]):
			bumpers[kb].transform = _bump0[kb]
			bumpers[kb].visible = true
	if hood_node:
		hood_node.transform = _hood0
	part_dmg.clear()
	hood_pop = 0.0
	door_ajar = 0.0
	trunk_pop = 0.0
	set_door(0.0)
	set_pdoor(0.0)
	set_trunk(0.0)
	for w in wheels:
		for n in w.get_children():
			if n is Node3D:
				n.rotation.z = 0.0
				n.scale = Vector3.ONE
				if w in broken_wheels:
					n.visible = true
		w.wheel_friction_slip = 2.4
	bent.clear()
	burst.clear()
	broken_wheels.clear()
	lights_broken = false
	var lf := model_root.find_child("lights_front", true, false)
	if lf:
		lf.visible = true
	model_root.position = Vector3(0, model_root.position.y, 0)
	model_root.scale = Vector3.ONE
	model_root.rotation = Vector3.ZERO

## estoura o pneu de uma roda (tiro): perde aderência, o carro puxa; se estiver rápido, roda/derrapa
func burst_tire(w: VehicleWheel3D) -> void:
	if w in burst:
		return
	burst.append(w)
	w.wheel_friction_slip = 0.7
	w.suspension_stiffness *= 0.55
	for n in w.get_children():
		if n is Node3D:
			n.scale = Vector3(1.0, 0.82, 0.82)
	FX.sparks(get_tree().current_scene, w.global_position)
	var spd := linear_velocity.length()
	if spd > 8.0:
		apply_torque_impulse(Vector3.UP * mass * randf_range(-1.0, 1.0) * spd * 0.25)

## Lote 45: moto levantada (o piloto montou de novo / voltou ao checkpoint): antes `down` ficava true
## para sempre e o jogador era derrubado 0,5 s depois de sentar
func stand_up() -> void:
	if not down:
		return
	down = false
	var f: Vector3 = global_transform.basis.z
	f.y = 0.0
	if f.length() < 0.1:
		f = Vector3.FORWARD
	global_transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.z)), global_position + Vector3(0, 0.35, 0))
	angular_velocity = Vector3.ZERO
	linear_velocity = Vector3.ZERO

## moto: piloto caiu → a moto tomba e desliza
func fall_over() -> void:
	if down:
		return
	down = true
	throttle = 0.0
	ai_target = null
	apply_torque_impulse(global_transform.basis.z * mass * (2.2 if randf() < 0.5 else -2.2))

func _paint(n: Node, name: String, mat: Material) -> void:
	var t := _find(n, name)
	if t is MeshInstance3D:
		t.material_override = mat

func _find(n: Node, name: String) -> Node:
	if n.name == name:
		return n
	for c in n.get_children():
		var r := _find(c, name)
		if r != null:
			return r
	return null

func speed_kmh() -> float:
	return linear_velocity.length() * 3.6

func forward_speed() -> float:
	return linear_velocity.dot(global_transform.basis.z)

var _idle_chk := 0.0
var _mainn: Node = null
var hold_far := false       # OTIMIZAÇÃO: trânsito longe e fora da vista fica congelado (sem física) até chegar perto
## com roda no chão e sem cair/pular (Lote 54: só assim pode ser congelado)
## (Lote 60) carro congelado (dormindo/fila da polícia/trânsito longe) guarda a altura sobre o chão;
## se o apoio sumir (carro de baixo removido, carcaça que afundou, poste que caiu), ele volta a ter
## física e cai — antes ficava parado no ar ("viatura nascendo no ar")
var _rest_h := 0.0
var _sup_t := 0.0
func _ground_gap() -> float:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.3, 0), global_position + Vector3(0, -8.0, 0), 1)
	q.exclude = [get_rid()]
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return 99.0 if r.is_empty() else global_position.y - r.position.y

func _freeze_here() -> void:
	_rest_h = _ground_gap()
	_sup_t = 0.5
	freeze = true

func _lost_support(dt: float) -> bool:
	_sup_t -= dt
	if _sup_t > 0.0:
		return false
	_sup_t = 0.5
	var g := _ground_gap()
	return g > maxf(_rest_h, 0.4) + 0.45 or _rest_h > 2.5

func resting() -> bool:
	if absf(linear_velocity.y) > 1.2:
		return false
	for w in wheels:
		if is_instance_valid(w) and w.is_in_contact():
			return true
	return false

var hold_pol := false       # Lote 49: viatura na fila da perseguição (só as 4 mais perto têm física; ver police._phys_cap)
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _physics_process(dt: float) -> void:
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _physics_process_body(dt: float) -> void:
	_t += dt
	_npc_deform_cd = maxf(0.0, _npc_deform_cd - dt)
	if not _dq.is_empty():
		if prof_on:
			var _dt0 := Time.get_ticks_usec()
			_deform_queue()
			prof_def += Time.get_ticks_usec() - _dt0
		else:
			_deform_queue()
	if _mainn == null:
		_mainn = get_tree().current_scene
	if hold_pol:
		if dead or (_mainn.player != null and _mainn.player.vehicle == self) or _lost_support(dt):
			hold_pol = false
			freeze = false
		else:
			if not freeze:
				_freeze_here()
			return
	if hold_far:
		if dead or hp < 100.0 or (_mainn.player != null and _mainn.player.vehicle == self) or _lost_support(dt):
			hold_far = false
			freeze = false
		else:
			if not freeze:
				_freeze_here()
			return
	if police:
		for k in _lights.size():
			_lights[k].visible = (siren_on or beacon) and int(_t * 6.0 + k) % 2 == 0
	if prof_on:
		var _mt := Time.get_ticks_usec()
		_mid_tick(dt)
		prof_mid += Time.get_ticks_usec() - _mt
	else:
		_mid_tick(dt)
	# otimização: carro parado longe do jogador "dorme" (sem física) até alguém mexer nele
	if freeze and (absf(throttle) > 0.01 or driver != null):
		freeze = false
	_idle_chk -= dt
	if freeze and _idle_chk > 0.0:
		return          # (Lote 36) dormindo: nada a fazer até a próxima checagem de distância
	if _idle_chk <= 0.0:
		_idle_chk = 0.5
		var pl = _mainn.get("player")
		var far: bool = pl != null and global_position.distance_squared_to(pl.global_position) > 35.0 * 35.0
		if freeze and (not far or _lost_support(0.5)):
			freeze = false
		# a suspensão deixa um tremor de poucos cm/s: antes nenhum carro estacionado chegava a "dormir"
		elif not freeze and far and linear_velocity.length_squared() < 0.06 and absf(throttle) < 0.01 and driver == null and _t > 3.0 and ai_target == null and resting():
			_freeze_here()
	if freeze:
		return
	if kind == "moto":
		_ride_height(dt)
	# batida: variação brusca de velocidade
	var dvv := (linear_velocity - _lastv).length()
	_dv_local = global_transform.basis.inverse() * (linear_velocity - _lastv)
	_lastv = linear_velocity
	_crash_cd -= dt
	if dvv > 9.0 and _crash_cd <= 0.0 and _t > 1.0:
		_crash_cd = 0.35
		take_damage((dvv - 9.0) * (0.9 if kind == "bus" else 2.3))
		_impact(dvv)
		set_meta("last_crash", dvv)
		crashed.emit(self, dvv)
	_lastv_prev = linear_velocity
	if burn_t > 0.0 and not dead:
		_burn_tick(dt)
	if _fire_t > 0.0 and not dead:
		_fire_t -= dt
		if _fire_t <= 0.0:
			explode()
	if dead:
		engine_force = 0.0
		brake = 6.0
		steering = 0.0
		_anti_flip(dt)
		return
	if ai_target != null:
		_ai(dt)
	var fs := forward_speed()
	var eng := 0.0
	var brk := 0.0
	if throttle > 0.05:
		eng = throttle * max_engine * (1.0 - clampf(fs / 48.0, 0.0, 0.85))
	elif throttle < -0.05:
		if fs > 1.5:
			brk = -throttle * max_brake
		else:
			eng = throttle * max_engine * 0.45
	brk = maxf(brk, brake_in * max_brake)
	# limite de velocidade por modelo (e ré até 30 km/h)
	var vmax: float = VMAX.get(variant, VMAX.get(kind, 160.0)) / 3.6 * vmax_mult
	eng *= eng_mult
	# vácuo e nitro (racha)
	if draft > 0.01:
		eng *= 1.0 + 0.45 * draft
		vmax *= 1.0 + 0.1 * draft
	if nitro_t > 0.0:
		nitro_t -= dt
		if throttle > 0.05:
			eng = maxf(eng, max_engine * eng_mult) * 1.6
			apply_central_force(global_transform.basis.z * mass * 2.5)
		vmax *= 1.3
	if hold:
		eng = 0.0
		brk = maxf(brk, max_brake)
	if fs > vmax and eng > 0.0:
		eng = 0.0
		brk = maxf(brk, max_brake * 0.05)
	if fs < -8.0 and eng < 0.0:
		eng = 0.0
	if handbrake:
		brk = max_brake * 0.6
	if engine_hp <= 0.0:
		eng = 0.0
	elif engine_hp < 35.0:
		eng *= 0.5
	if down:
		eng = 0.0
	engine_force = eng
	brake = brk
	# esterço progressivo e menor em alta velocidade
	var lim := max_steer * lerpf(1.0, 0.18, clampf(absf(fs) / 28.0, 0.0, 1.0))
	steering = move_toward(steering, steer_in * lim, dt * 2.2)
	_anti_flip(dt)
	if kind == "moto" and not down and not dead:
		_moto_grip(dt, fs)
	if spin.size() > 0:
		for n in spin:
			n.rotate_x(fs * dt / wheel_r)
		if variant == "bike" and lean:
			# pedala com a roda (relação ~2:1) e só enquanto acelera ou anda
			if throttle > 0.05 or absf(fs) > 0.5:
				pedal_phase += (fs / wheel_r * 0.5 + throttle * 2.5) * dt
			for h in lean.get_children():
				if h.get("moto_pose") != null:
					h.pedal = pedal_phase
		if fork:
			fork.rotation.y = steering * 1.1
		if lean:
			lean.rotation.z = lerpf(lean.rotation.z, -steering * clampf(absf(fs) / 12.0, 0.0, 1.0) * 0.9, minf(1.0, dt * 5.0))
			_wheelie_tick(dt, fs)
	_hop_cd -= dt
	# freio (ré) em alta velocidade: a traseira escorrega um pouco e ajuda a contornar (pedido do usuário)
	# (Lote 38) vale também para o botão FREIO (brake_in) e começa mais cedo; virando + freando a
	# traseira solta de verdade e o carro escorrega de lado
	var braking: bool = (throttle < -0.05 or brake_in > 0.3) and not hold
	var bdrift: bool = kind == "car" and braking and fs > 7.0 and not down
	var turning: bool = bdrift and absf(steer_in) > 0.1
	# Lote 40: escorrega bem mais freando na curva (antes quase não saía de traseira)
	if turning:
		apply_torque(Vector3.UP * steer_in * mass * clampf(fs / 16.0, 0.8, 2.2) * 2.4)
	for w in wheels:
		if w.use_as_traction and not (w in broken_wheels) and not (w in burst):
			w.wheel_friction_slip = 1.6 if handbrake else (0.72 if turning else (1.35 if bdrift else 2.6))

## empinar: acelerando e puxando o joystick para trás a roda da frente sobe; passou do ponto = cai
## moto: as rodas visuais ficam no modelo (presas ao chassi) e a suspensão mole abaixa o chassi —
## as rodas atravessavam a rua. O modelo é apoiado no ponto real de contato das rodas físicas.
var _ride_y := 0.0
var _ride_t := 0.0
func _ride_height(dt: float) -> void:
	_ride_t -= dt
	if _ride_t > 0.0:
		return
	# longe da câmera ninguém vê: mede 4×/s em vez de todo passo
	var cam := get_viewport().get_camera_3d()
	var far: bool = cam != null and cam.global_position.distance_squared_to(global_position) > 3600.0
	_ride_t = 0.25 if far else 0.0
	# chão medido de verdade (raio de cada roda física até o asfalto), em coordenadas do chassi
	var ss := get_world_3d().direct_space_state
	var sum := 0.0
	var n := 0
	for i in range(0, wheels.size(), 2):
		var w: VehicleWheel3D = wheels[i]
		var top: Vector3 = w.global_position + global_transform.basis.y * 0.3
		var q := PhysicsRayQueryParameters3D.create(top, top - global_transform.basis.y * 1.6, 1)
		q.exclude = [get_rid()]
		var r := ss.intersect_ray(q)
		if not r.is_empty():
			sum += to_local(r.position).y
			n += 1
	var want := sum / n if n > 0 else 0.0
	_ride_y = lerpf(_ride_y, clampf(want, -0.1, 0.35), minf(1.0, maxf(dt, _ride_t) * 12.0))
	if model_root:
		model_root.position.y = _ride_y

var _lean_z := 0.0
var pedal_phase := 0.0
var _hop_cd := 0.0
## bicicleta: pulo (bunny hop) com o botão PULAR
func hop() -> void:
	if _hop_cd > 0.0 or down:
		return
	var on_ground := false
	for w in wheels:
		if w.is_in_contact():
			on_ground = true
	if not on_ground:
		return
	_hop_cd = 0.8
	apply_central_impulse(global_transform.basis.y * mass * 4.6 + global_transform.basis.z * mass * 0.6)
	apply_torque_impulse(global_transform.basis.x * -mass * 0.25)

func _wheelie_tick(dt: float, fs: float) -> void:
	var want := driver != null and throttle > 0.5 and fs > 3.0 and (stick.y < -0.35 or wheelie_key) and not down
	if want:
		# puxar um pouco = equilibra num ângulo; puxar tudo (ou segurar a tecla) = continua subindo e cai
		var pull := clampf((-stick.y - 0.35) / 0.5, 0.0, 1.0)
		var goal: float = 1.35 if (stick.y < -0.9 or wheelie_key) else lerpf(0.2, 0.75, pull)
		wheelie = move_toward(wheelie, goal, dt * 0.7)
	else:
		wheelie = maxf(0.0, wheelie - dt * (0.35 + wheelie * 0.45))     # solta o analógico: desce aos poucos
		if wheelie > 0.0 and wheelie < 0.04:
			wheelie = 0.0
	# segurando o equilíbrio: perto de 0,85 rad ainda dá para voltar; passou de 1,15 = tomba para trás
	if wheelie > 1.15:
		wheelie = 0.0
		fall_over()
		apply_central_impulse(-global_transform.basis.z * mass * 1.5 + Vector3(0, mass * 2.0, 0))
		wheelie_fall.emit(self)
	# gira o conjunto (moto + piloto) em volta do eixo da roda traseira
	var zr := -body_size.z * 0.3
	var piv := Vector3(0, 0.05, zr)
	var rz: float = lean.rotation.z
	var b := Basis(Vector3.RIGHT, -wheelie) * Basis(Vector3.FORWARD, -rz)
	lean.transform = Transform3D(b, piv - b * piv)
	if wheelie > 0.05:
		engine_force *= 1.08

func _ai(dt: float) -> void:
	var to := ai_target.global_position - global_position
	var local := global_transform.basis.inverse() * to
	var ang := atan2(local.x, local.z)
	var dist := to.length()
	steer_in = clampf(ang * 1.6, -1.0, 1.0)
	if local.z < -2.0 and dist < 14.0:
		throttle = -0.8
		steer_in = -steer_in
	elif dist > 9.0:
		throttle = 0.85 if absf(ang) < 1.2 else 0.45
	else:
		throttle = 0.0
		brake_in = 0.6
		return
	brake_in = 0.0

## Estabilidade estilo jogo de mundo aberto: torque que endireita o carro quando ele inclina demais
## e, se mesmo assim virar e ficar parado, ele é recolocado de pé depois de 2,5 s.
## Lote 45: moto não escorrega de lado na curva (escorregava e não voltava). A velocidade lateral e a
## guinada além da que o guidão pede são amortecidas — só com a roda da frente quebrada/estourada/torta
## a moto escorrega de verdade.
func _moto_grip(dt: float, fs: float) -> void:
	var front_bad := false
	for w in wheels:
		if w.use_as_steering and (w in broken_wheels or w in burst or bent.has(w)):
			front_bad = true
	var k := 0.6 if front_bad else 7.0
	if get_meta("wet", 0.0) > 0.5:
		k *= 0.7
	# Lote 47: por IMPULSO. Antes escrevia linear_velocity/angular_velocity direto dentro do
	# _physics_process: isso apagava a força das rodas (o VehicleBody3D aplica tração no estado do
	# corpo) e TODAS as motos/bicicletas ficavam paradas com o motor ligado.
	var bx: Vector3 = global_transform.basis.x
	var lat := linear_velocity.dot(bx)
	if absf(lat) > 0.02:
		apply_central_impulse(-bx * lat * mass * minf(1.0, k * dt))
	# guinada desejada pela geometria do guidão (entre-eixos ~1,5 m)
	var want := fs * tan(steering) / 1.5
	var up: Vector3 = global_transform.basis.y
	var yr := angular_velocity.dot(up)
	if absf(fs) > 1.0:
		var dw: Vector3 = up * (want - yr) * minf(1.0, (0.8 if front_bad else 5.0) * dt)
		var inv: Basis = get_inverse_inertia_tensor()
		if absf(inv.determinant()) > 1e-9:
			apply_torque_impulse(inv.inverse() * dw)

func _anti_flip(dt: float) -> void:
	if down:
		return
	var up := global_transform.basis.y
	var tilt := up.angle_to(Vector3.UP)
	# só endireita o ROLAMENTO (capotar de lado). Inclinação para frente/trás em morro, rampa ou
	# no ar é livre — antes o torque nivelava o carro e ele "grudava" no chão em vez de voar
	var roll := asin(clampf(global_transform.basis.x.y, -1.0, 1.0))
	var pitch := asin(clampf(global_transform.basis.z.y, -1.0, 1.0))
	if kind == "moto":
		# moto: a inclinação na curva é só visual (lean); o corpo físico fica de pé com mola forte +
		# amortecimento (antes rolava e tombava a cada curva)
		var fz: Vector3 = global_transform.basis.z
		var rv: float = angular_velocity.dot(fz)
		if tilt < 1.3:
			apply_torque(fz * (-roll * mass * 60.0 - rv * mass * 9.0))
	elif absf(roll) > 0.3 and tilt < 2.0:
		apply_torque(global_transform.basis.z * roll * mass * 9.0)
	if absf(pitch) > 1.0 and tilt < 2.0:
		apply_torque(-global_transform.basis.x * pitch * mass * 4.0)
	if up.y < 0.35 and linear_velocity.length() < 3.0:
		_flip_t += dt
		if _flip_t > 2.5 and not _flip_sent:
			# não "teletransporta" mais de pé: o motorista sai e chama o guincho (main._on_flipped)
			_flip_sent = true
			flipped.emit(self)
	else:
		_flip_t = 0.0
