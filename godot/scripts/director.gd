extends CanvasLayer
## Lote 45: Modo Diretor (código) — câmera livre voando pelo mapa só com o joystick, sem HUD,
## jogador escondido e o mundo continuando. Também o menu de spawn (veículos, armas, objetos,
## construções, animais e inimigos) e a opção "ignorado pela IA" (inimigos e animais não atacam
## o jogador, mas continuam brigando entre si).

const Cop := preload("res://scripts/cop.gd")

var main: Node
var active := false
var joy_alpha := 0.8
## Lote 55: velocidade de voo do Modo Diretor (escolhida nos códigos)
const SPEEDS := [1.0, 2.5, 5.0]
const SPEED_NAMES := ["NORMAL", "RÁPIDA", "MUITO RÁPIDA"]
var speed_i := 0
var spawned: Array = []          # nós criados pelo menu de spawn
var _ui: Control
var _pos := Vector3.ZERO
var _yaw := 0.0
var _pitch := -0.25
var _jid := -1
var _jc := Vector2.ZERO
var jv := Vector2.ZERO           # joystick (-1..1); y < 0 = para frente
var _lid := -1
var _hint_t := 0.0
var _saved := {}
var _prev_ignore := false
var _follow_t := 0.0
var _foe_t := 0.0
# ---- posicionar (objetos, construções, animais, inimigos): o joystick move um marcador no chão
var placing := false
var _pl := {}                    # {cat, id, name}
var _mpos := Vector3.ZERO
var _myaw := 0.0
var _marker: Node3D = null
var _pl_hud := {}                # estado do HUD antes de posicionar
var _rot_held := 0.0
const PLACE_R := 60.0            # longe do personagem (fora do Modo Diretor)

# ---- catálogo do menu de spawn: [rótulo, id]
const CARS := [["Sedã", "sedan"], ["Hatch", "hatch"], ["SUV", "suv"], ["Picape", "pickup"], ["Esportivo", "sport"],
	["Supercarro", "super"], ["Van", "van"], ["Jipe", "offroad"], ["Táxi", "taxi"], ["Viatura", "police"],
	["Moto", "moto"], ["Moto esportiva", "sportbike"], ["Bicicleta", "bike"], ["Ônibus", "bus"], ["Caminhão", "truck"],
	["Avião", "a:plane"], ["Caça", "a:jet"], ["Helicóptero", "a:heli"], ["Helicóptero de ataque", "a:attack"],
	["Barco", "a:boat"], ["Jet ski", "a:jetski"]]
const WEAPONS := [["Pistola", "pistol"], ["Submetralhadora", "smg"], ["Espingarda", "shotgun"], ["Fuzil", "rifle"],
	["Sniper", "sniper"], ["Bazuca", "rpg"], ["Granadas", "grenade"], ["Molotov", "molotov"], ["Arpão", "harpoon"],
	["Todas as armas", "all"]]
const OBJECTS := [["Caixa de madeira", "crate"], ["Barril", "barrel"], ["Cone", "cone"], ["Bola grande", "ball"],
	["Pilha de caixas", "stack"], ["Rampa", "ramp"], ["Rampa grande", "ramp2"]]
const BUILDINGS := [["Casinha", "hut"], ["Torre de vigia", "tower"], ["Muro", "wall"], ["Plataforma alta", "deck"],
	["Bunker de sacos", "bunker"]]
const ANIMALS := [["Javali (bravo)", "javali"], ["Caranguejo", "caranguejo"], ["Tartaruga", "tartaruga"]]
const ENEMIES := [["Gangue Verde", "gang_g"], ["Gangue Rosa", "gang_p"], ["Capanga", "thug"], ["Policial", "cop"],
	["SWAT", "swat"], ["Soldado", "soldier"], ["Segurança", "guard"]]

func setup(m: Node) -> void:
	main = m
	layer = 30
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.visible = false
	_ui.draw.connect(_draw_ui)
	add_child(_ui)

func catalog() -> Array:
	return [["VEÍCULOS", "veh", CARS], ["ARMAS", "wpn", WEAPONS], ["OBJETOS", "obj", OBJECTS],
		["CONSTRUÇÕES", "bld", BUILDINGS], ["ANIMAIS", "ani", ANIMALS], ["INIMIGOS", "ene", ENEMIES]]

# ------------------------------------------------------------------ modo diretor
func start() -> bool:
	if active:
		return true
	var p = main.player
	if p.vehicle != null or main.combat.dead or main.interior != "":
		return false
	active = true
	_prev_ignore = main.ai_ignore
	main.ai_ignore = true
	_saved = {"pos": p.global_position, "layer": p.collision_layer, "mask": p.collision_mask}
	p.visible = false
	p.process_mode = Node.PROCESS_MODE_DISABLED
	p.collision_layer = 0
	p.collision_mask = 0
	_pos = main.cam.global_position + Vector3(0, 3.0, 0)
	var f: Vector3 = -main.cam.global_basis.z
	_yaw = atan2(-f.x, -f.z)
	_pitch = -0.3
	main.cine_cam = true
	main.hud.visible = false
	main.hud.input_block = true
	_ui.visible = true
	_hint_t = 4.0
	_jid = -1
	_lid = -1
	jv = Vector2.ZERO
	return true

func stop() -> void:
	if not active:
		return
	active = false
	var p = main.player
	p.global_position = _saved.get("pos", p.global_position)
	p.velocity = Vector3.ZERO
	p.collision_layer = _saved.get("layer", 2)
	p.collision_mask = _saved.get("mask", 1)
	p.process_mode = Node.PROCESS_MODE_INHERIT
	p.visible = true
	main.ai_ignore = _prev_ignore
	main.cine_cam = false
	main.hud.visible = true
	main.hud.input_block = false
	_ui.visible = false

func _exit_rect() -> Rect2:
	var s := _ui.get_viewport_rect().size
	return Rect2(s.x - 78, 14, 62, 62)

func _joy_home() -> Vector2:
	var s := _ui.get_viewport_rect().size
	return Vector2(170, s.y - 170)

func _input(e: InputEvent) -> void:
	if placing:
		_place_input(e)
		return
	if not active:
		return
	if (e is InputEventMouseButton or e is InputEventMouseMotion) and e.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var s := _ui.get_viewport_rect().size
	if e is InputEventScreenTouch or e is InputEventMouseButton:
		var idx: int = e.index if e is InputEventScreenTouch else 99
		if e is InputEventMouseButton and e.button_index != MOUSE_BUTTON_LEFT:
			return
		if e.pressed:
			if _exit_rect().grow(10).has_point(e.position):
				stop()
				get_viewport().set_input_as_handled()
				return
			if _jid == -1 and e.position.x < s.x * 0.42 and e.position.y > s.y * 0.35:
				_jid = idx
				_jc = e.position
				jv = Vector2.ZERO
			elif _lid == -1:
				_lid = idx
		else:
			if idx == _jid:
				_jid = -1
				jv = Vector2.ZERO
			if idx == _lid:
				_lid = -1
		_ui.queue_redraw()
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag or e is InputEventMouseMotion:
		var idx2: int = e.index if e is InputEventScreenDrag else 99
		if idx2 == _jid:
			jv = ((e.position - _jc) / 90.0).limit_length(1.0)
		elif idx2 == _lid:
			_yaw -= e.relative.x * 0.005
			_pitch = clampf(_pitch - e.relative.y * 0.004, -1.45, 1.2)
		_ui.queue_redraw()
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	_foe_t -= dt
	if _foe_t <= 0.0:
		_foe_t = 0.5
		_foes_tick()
	if placing:
		_place_tick(dt)
	if not active:
		return
	if main.combat.dead or main.get_tree().paused:
		return
	_hint_t -= dt
	var kj := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): kj.y -= 1.0
	if Input.is_key_pressed(KEY_S): kj.y += 1.0
	if Input.is_key_pressed(KEY_A): kj.x -= 1.0
	if Input.is_key_pressed(KEY_D): kj.x += 1.0
	var j := jv if kj == Vector2.ZERO else kj.limit_length(1.0)
	var b := Basis.from_euler(Vector3(_pitch, _yaw, 0))
	var fwd := -b.z
	var right := b.x
	# mais alto = mais rápido (atravessar o mapa sem demorar; perto do chão dá para filmar devagar)
	var gy := _ground(_pos)
	var spd: float = (8.0 + clampf(_pos.y - gy, 0.0, 200.0) * 0.35) * SPEEDS[speed_i]
	_pos += (fwd * -j.y + right * j.x) * spd * dt
	_pos.y = clampf(_pos.y, gy + 0.8, 420.0)
	_pos.x = clampf(_pos.x, -3000.0, 3000.0)
	_pos.z = clampf(_pos.z, -3000.0, 3000.0)
	main.cine_cam = true
	main.cam.global_transform = Transform3D(b, _pos)
	# o jogador (escondido e parado) acompanha a câmera no chão: a cidade continua povoada onde você olha
	_follow_t -= dt
	if _follow_t <= 0.0:
		_follow_t = 0.5
		var w2 = main.world2
		# procurado: o personagem fica onde estava (a polícia procura a última posição, não a câmera)
		if main.wanted <= 0 and (w2 == null or w2.sea_dist(_pos.x, _pos.z) < 0.0):
			main.player.global_position = Vector3(_pos.x, gy + 0.05, _pos.z)
	_ui.queue_redraw()

func _ground(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, p.y + 1.0, p.z), Vector3(p.x, -30.0, p.z), 1)
	var r: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
	var y: float = r.position.y if not r.is_empty() else 0.0
	if main.world2:
		y = maxf(y, main.world2.WATER_Y if main.world2.sea_dist(p.x, p.z) > 0.0 else -100.0)
	return y

func _draw_ui() -> void:
	if placing:
		_draw_place()
		return
	if not active:
		return
	var a := clampf(joy_alpha, 0.0, 1.0)
	var c := _jc if _jid != -1 else _joy_home()
	if a > 0.01:
		_ui.draw_circle(c, 92.0, Color(0, 0, 0, 0.28 * a))
		_ui.draw_arc(c, 92.0, 0, TAU, 48, Color(1, 1, 1, 0.55 * a), 3.0, true)
		_ui.draw_circle(c + jv * 70.0, 40.0, Color(1, 1, 1, 0.6 * a))
	var r := _exit_rect()
	_ui.draw_circle(r.get_center(), 28.0, Color(0, 0, 0, 0.35))
	var k := r.get_center()
	_ui.draw_line(k + Vector2(-11, -11), k + Vector2(11, 11), Color(1, 1, 1, 0.8), 4.0, true)
	_ui.draw_line(k + Vector2(11, -11), k + Vector2(-11, 11), Color(1, 1, 1, 0.8), 4.0, true)
	if _hint_t > 0.0:
		var f := ThemeDB.fallback_font
		var s := _ui.get_viewport_rect().size
		var t := "MODO DIRETOR — joystick voa, arraste para olhar, X para sair"
		_ui.draw_string(f, Vector2(s.x * 0.5 - 330, 60), t, HORIZONTAL_ALIGNMENT_CENTER, 660, 24, Color(1, 1, 1, clampf(_hint_t, 0.0, 1.0)))

# ------------------------------------------------------------------ spawn
func _spawn_spot() -> Array:
	var pos: Vector3
	var yaw: float
	if active:
		var b := Basis.from_euler(Vector3(_pitch, _yaw, 0))
		var q := PhysicsRayQueryParameters3D.create(_pos, _pos - b.z * 220.0, 1)
		var r: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
		pos = r.position if not r.is_empty() else _pos - b.z * 14.0
		if r.is_empty():
			pos.y = _ground(pos)
		yaw = _yaw
	else:
		var p = main.player
		var f: Vector3 = -main.cam.global_basis.z
		f.y = 0
		f = f.normalized() if f.length() > 0.01 else Vector3(0, 0, 1)
		pos = p.global_position + f * 7.0
		pos.y = main.ground_at(pos + Vector3(0, 2.0, 0), [], 4.0)
		yaw = atan2(-f.x, -f.z)
	return [pos, yaw]

## veículos e armas: na hora, na frente do personagem. O resto: escolhe o lugar com o joystick.
func spawn(cat: String, id: String, label := "") -> String:
	if cat in ["obj", "bld", "ani", "ene"]:
		if cat == "ani" and main.get("islets") == null:
			return "Indisponível"
		var sp0 := _spawn_spot()
		start_place(cat, id, label, sp0[0], sp0[1])
		return ""
	var sp := _spawn_spot()
	return _spawn_at(cat, id, sp[0], sp[1])

func _spawn_at(cat: String, id: String, pos: Vector3, yaw: float) -> String:
	match cat:
		"veh":
			var col := Color.from_hsv(randf(), randf_range(0.3, 0.9), randf_range(0.35, 0.95))
			var v
			if id.begins_with("a:"):
				v = main._spawn_arcade(id.substr(2), pos + Vector3(0, 1.2, 0), yaw + PI * 0.5, col)
			else:
				v = main._spawn_car(pos + Vector3(0, 0.8, 0), yaw + PI * 0.5, col, id == "police", "" if id == "police" else id)
				v.unlocked = true
			spawned.append(v)
		"wpn":
			var list: Array = ["pistol", "smg", "shotgun", "rifle", "sniper", "rpg", "grenade", "molotov", "harpoon"] if id == "all" else [id]
			for w in list:
				main.combat.owned[w] = true
				main.combat.add_ammo(w, 300)
			main.combat.weapon = list[0]
			main.combat._equip()
			main.audio.play("cash")
			return "Arma recebida"
		"obj":
			_object(id, pos, yaw)
		"bld":
			_building(id, pos, yaw)
		"ani":
			var isl = main.get("islets")
			if isl == null:
				return "Indisponível"
			var area := Rect2(pos.x - 14.0, pos.z - 14.0, 28.0, 28.0)
			var hp: float = {"javali": 90.0, "caranguejo": 15.0, "tartaruga": 40.0}[id]
			var spd: float = {"javali": 2.2, "caranguejo": 1.0, "tartaruga": 0.4}[id]
			isl._add_animal(id, id == "javali", hp, spd, area, false)
			var a = isl.animals[isl.animals.size() - 1]
			a.global_position = pos + Vector3(0, 0.05, 0)
			a.set_meta("gy", pos.y + 0.02)
			a.set_meta("fac", "animal_" + id)
			spawned.append(a)
		"ene":
			_enemy(id, pos)
	return "Criado"

func _body(rigid: bool, size: Vector3, col: Color, pos: Vector3, yaw: float, mass := 40.0, shape: Shape3D = null, mesh: Mesh = null) -> Node3D:
	var b: CollisionObject3D
	if rigid:
		var rb := RigidBody3D.new()
		rb.mass = mass
		b = rb
	else:
		b = StaticBody3D.new()
	b.add_to_group("tmp")
	main.add_child(b)
	b.global_position = pos
	b.rotation.y = yaw
	var cs := CollisionShape3D.new()
	if shape == null:
		var bs := BoxShape3D.new()
		bs.size = size
		shape = bs
	cs.shape = shape
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	if mesh == null:
		var bm := BoxMesh.new()
		bm.size = size
		mesh = bm
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.85
	mi.material_override = m
	b.add_child(mi)
	spawned.append(b)
	return b

func _object(id: String, pos: Vector3, yaw: float) -> void:
	match id:
		"crate":
			_body(true, Vector3(1.1, 1.1, 1.1), Color(0.55, 0.38, 0.2), pos + Vector3(0, 1.0, 0), yaw, 35.0)
		"stack":
			for i in 6:
				var o := Vector3(float(i % 3) - 1.0, 0.6 + float(i / 3) * 1.12, 0) * Vector3(1.15, 1.0, 1.0)
				_body(true, Vector3(1.1, 1.1, 1.1), Color(0.55, 0.38, 0.2), pos + Basis(Vector3.UP, yaw) * o, yaw, 30.0)
		"barrel":
			var cy := CylinderShape3D.new()
			cy.radius = 0.45
			cy.height = 1.2
			var cm := CylinderMesh.new()
			cm.top_radius = 0.45
			cm.bottom_radius = 0.45
			cm.height = 1.2
			_body(true, Vector3.ONE, Color(0.75, 0.15, 0.1), pos + Vector3(0, 0.9, 0), yaw, 60.0, cy, cm)
		"cone":
			var cy2 := CylinderShape3D.new()
			cy2.radius = 0.25
			cy2.height = 0.75
			var cm2 := CylinderMesh.new()
			cm2.top_radius = 0.03
			cm2.bottom_radius = 0.28
			cm2.height = 0.75
			_body(true, Vector3.ONE, Color(1.0, 0.45, 0.05), pos + Vector3(0, 0.6, 0), yaw, 4.0, cy2, cm2)
		"ball":
			var sp := SphereShape3D.new()
			sp.radius = 0.9
			var sm := SphereMesh.new()
			sm.radius = 0.9
			sm.height = 1.8
			_body(true, Vector3.ONE, Color(0.95, 0.85, 0.2), pos + Vector3(0, 1.5, 0), yaw, 12.0, sp, sm)
		"ramp", "ramp2":
			var big := id == "ramp2"
			var L := 9.0 if big else 6.0
			var H := 3.2 if big else 1.5
			var W := 4.5
			var poly := ConvexPolygonShape3D.new()
			var pts := PackedVector3Array([Vector3(-W * 0.5, 0, -L * 0.5), Vector3(W * 0.5, 0, -L * 0.5), Vector3(-W * 0.5, 0, L * 0.5), Vector3(W * 0.5, 0, L * 0.5), Vector3(-W * 0.5, H, -L * 0.5), Vector3(W * 0.5, H, -L * 0.5)])
			poly.points = pts
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var a0 := Vector3(-W * 0.5, 0, L * 0.5)
			var a1 := Vector3(W * 0.5, 0, L * 0.5)
			var t0 := Vector3(-W * 0.5, H, -L * 0.5)
			var t1 := Vector3(W * 0.5, H, -L * 0.5)
			var b0 := Vector3(-W * 0.5, 0, -L * 0.5)
			var b1 := Vector3(W * 0.5, 0, -L * 0.5)
			for tri in [[a0, t0, t1], [a0, t1, a1], [b0, b1, t1], [b0, t1, t0], [a0, b0, t0], [a1, t1, b1]]:
				for v in tri:
					st.add_vertex(v)
			st.generate_normals()
			var am := st.commit()
			var rb := _body(false, Vector3.ONE, Color(0.5, 0.5, 0.52), pos + Vector3(0, 0.02, 0), yaw, 0.0, poly, am)
			var mi: MeshInstance3D = rb.get_child(1)
			(mi.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED

func _building(id: String, pos: Vector3, yaw: float) -> void:
	var B := Basis(Vector3.UP, yaw)
	match id:
		"hut":
			var col := Color(0.78, 0.7, 0.58)
			for w in [[Vector3(0, 1.4, -2.5), Vector3(5.2, 2.8, 0.2)], [Vector3(-2.5, 1.4, 0), Vector3(0.2, 2.8, 5.0)], [Vector3(2.5, 1.4, 0), Vector3(0.2, 2.8, 5.0)],
					[Vector3(-1.75, 1.4, 2.5), Vector3(1.7, 2.8, 0.2)], [Vector3(1.75, 1.4, 2.5), Vector3(1.7, 2.8, 0.2)], [Vector3(0, 2.45, 2.5), Vector3(1.8, 0.7, 0.2)]]:
				_body(false, w[1], col, pos + B * w[0], yaw)
			_body(false, Vector3(5.8, 0.25, 5.8), Color(0.55, 0.22, 0.15), pos + Vector3(0, 2.92, 0), yaw)
		"tower":
			for o in [Vector3(-1.3, 3.0, -1.3), Vector3(1.3, 3.0, -1.3), Vector3(-1.3, 3.0, 1.3), Vector3(1.3, 3.0, 1.3)]:
				_body(false, Vector3(0.3, 6.0, 0.3), Color(0.4, 0.3, 0.2), pos + B * o, yaw)
			_body(false, Vector3(3.4, 0.25, 3.4), Color(0.5, 0.38, 0.25), pos + Vector3(0, 6.1, 0), yaw)
			for w in [[Vector3(0, 6.75, -1.6), Vector3(3.4, 1.0, 0.12)], [Vector3(0, 6.75, 1.6), Vector3(3.4, 1.0, 0.12)], [Vector3(-1.6, 6.75, 0), Vector3(0.12, 1.0, 3.4)]]:
				_body(false, w[1], Color(0.5, 0.38, 0.25), pos + B * w[0], yaw)
			# escada inclinada até a plataforma (rampa de colisão)
			var rb := _body(false, Vector3(1.0, 0.15, 7.6), Color(0.45, 0.33, 0.2), pos + B * Vector3(2.4, 3.1, 0), yaw)
			rb.global_basis = B * Basis(Vector3(1, 0, 0), 0.95)
		"wall":
			_body(false, Vector3(10.0, 3.0, 0.4), Color(0.62, 0.6, 0.58), pos + Vector3(0, 1.5, 0), yaw)
		"deck":
			for o in [Vector3(-2.6, 2.0, -2.6), Vector3(2.6, 2.0, -2.6), Vector3(-2.6, 2.0, 2.6), Vector3(2.6, 2.0, 2.6)]:
				_body(false, Vector3(0.4, 4.0, 0.4), Color(0.6, 0.6, 0.62), pos + B * o, yaw)
			_body(false, Vector3(6.0, 0.3, 6.0), Color(0.45, 0.45, 0.48), pos + Vector3(0, 4.1, 0), yaw)
		"bunker":
			var sand := Color(0.66, 0.6, 0.42)
			for w in [[Vector3(0, 0.55, -2.2), Vector3(5.0, 1.1, 0.8)], [Vector3(-2.2, 0.55, 0), Vector3(0.8, 1.1, 3.6)], [Vector3(2.2, 0.55, 0), Vector3(0.8, 1.1, 3.6)]]:
				_body(false, w[1], sand, pos + B * w[0], yaw)

func _enemy(id: String, pos: Vector3) -> void:
	var n := 3 if id.begins_with("gang") or id == "thug" else 2
	for i in n:
		var cp := Cop.new()
		main.add_child(cp)
		cp.setup(randi(), id)
		if id.begins_with("gang"):
			cp.gang = id.substr(5, 1)
			if cp.has_method("set_weapon"):
				cp.set_weapon(["pistol", "smg"][randi() % 2])
		elif id == "soldier":
			cp.hp = 220.0
		cp.global_position = pos + Vector3(float(i) * 1.4 - 1.4, 0.3, randf_range(-1.0, 1.0))
		cp.target = main.player
		cp.shot_player.connect(main.combat._on_cop_shot)
		cp.set_meta("fac", _fac(id))
		cp.set_meta("director", true)
		main.missions.thugs.append(cp)
		spawned.append(cp)

static func _fac(id: String) -> String:
	if id in ["cop", "swat"]:
		return "police"
	if id.begins_with("gang"):
		return id
	return id

static func _fac_of(n) -> String:
	if n.has_meta("fac"):
		return n.get_meta("fac")
	var k = n.get("kind")
	if k is String:
		if k in ["cop", "swat", "heavy", "rural"]:
			return "police"
		return k
	return ""

## inimigos e animais criados pelo menu brigam com quem é de outro grupo (e com as gangues/polícia
## que estiverem por perto); "ignorado pela IA" só tira o jogador da lista de alvos
func _foes_tick() -> void:
	spawned = spawned.filter(func(x): return is_instance_valid(x))
	var fighters: Array = spawned.filter(func(x): return x.has_meta("fac") and x.get("down") != true)
	if fighters.is_empty():
		return
	var others: Array = fighters.duplicate()
	if main.gangs:
		others += main.gangs.alive()
	others += main.police.cops.filter(func(x): return is_instance_valid(x) and not x.down)
	var pp: Vector3 = main.player.global_position
	for f in fighters:
		var ff := _fac_of(f)
		var best = null
		var bd := 45.0
		for o in others:
			if o == f or not is_instance_valid(o) or o.get("down") == true:
				continue
			var fo := _fac_of(o)
			if fo == "" or fo == ff:
				continue
			# animais que não são bravos só fogem (não procuram briga)
			if ff.begins_with("animal_") and ff != "animal_javali":
				continue
			var d: float = f.global_position.distance_to(o.global_position)
			if d < bd:
				bd = d
				best = o
		var pl_d: float = f.global_position.distance_to(pp)
		var take: bool = best != null and (main.ai_ignore or bd < pl_d)
		if f is Cop:
			f.alt_target = best if take else null
		elif f.get("foe") != null or "foe" in f:
			f.foe = best if take else null

# ------------------------------------------------------------------ posicionar com o joystick
func start_place(cat: String, id: String, label: String, pos: Vector3, yaw: float) -> void:
	if placing:
		cancel_place()
	placing = true
	_pl = {"cat": cat, "id": id, "name": label}
	_mpos = pos
	_myaw = yaw
	_jid = -1
	_lid = -1
	jv = Vector2.ZERO
	_pl_hud = {"vis": main.hud.visible, "blk": main.hud.input_block}
	main.hud.visible = false
	main.hud.input_block = true
	_ui.visible = true
	_hint_t = 5.0
	_make_marker(4.2 if cat == "bld" else (2.2 if cat == "ene" else 1.3))
	_place_tick(0.0)

func _end_place() -> void:
	placing = false
	if _marker and is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
	jv = Vector2.ZERO
	_jid = -1
	_lid = -1
	if not active:
		main.hud.visible = _pl_hud.get("vis", true)
		main.hud.input_block = _pl_hud.get("blk", false)
		_ui.visible = false
	_ui.queue_redraw()

func confirm_place() -> void:
	if not placing:
		return
	var c: Dictionary = _pl
	var pos := _mpos
	var yaw := _myaw
	_end_place()
	var r := _spawn_at(c.cat, c.id, pos, yaw)
	main.audio.play("click", main.player.global_position, -2.0)
	main._msg(r + ": " + str(c.name), true)

func cancel_place() -> void:
	if placing:
		_end_place()

func _make_marker(r: float) -> void:
	_marker = Node3D.new()
	main.add_child(_marker)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.albedo_color = Color(1.0, 0.85, 0.15, 0.75)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - 0.12
	tm.outer_radius = r + 0.12
	tm.rings = 32
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = m
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(ring)
	# seta mostrando a frente (para onde o objeto vai ficar virado)
	var ar := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.9, 0.9, 0.08)
	ar.mesh = pm
	ar.material_override = m
	ar.rotation = Vector3(-PI * 0.5, 0, 0)
	ar.position = Vector3(0, 0.08, -r - 0.6)
	ar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(ar)
	var pin := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.05
	cm.height = 2.4
	pin.mesh = cm
	pin.material_override = m
	pin.position = Vector3(0, 1.2, 0)
	pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(pin)

func _place_tick(dt: float) -> void:
	if main.combat.dead:
		cancel_place()
		return
	var kj := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): kj.y -= 1.0
	if Input.is_key_pressed(KEY_S): kj.y += 1.0
	if Input.is_key_pressed(KEY_A): kj.x -= 1.0
	if Input.is_key_pressed(KEY_D): kj.x += 1.0
	if Input.is_key_pressed(KEY_Q): _myaw += dt * 2.2
	if Input.is_key_pressed(KEY_E): _myaw -= dt * 2.2
	var j := jv if kj == Vector2.ZERO else kj.limit_length(1.0)
	var f: Vector3 = -main.cam.global_basis.z
	f.y = 0
	f = f.normalized() if f.length() > 0.01 else Vector3(0, 0, -1)
	var rt := Vector3(-f.z, 0, f.x)
	var spd := 12.0 if _pl.get("cat") == "bld" else 8.0
	if active:
		spd *= 2.0
	_mpos += (f * -j.y + rt * j.x) * spd * dt
	_myaw += _rot_held * dt * 2.2
	# fora do Modo Diretor o marcador fica perto do personagem (a câmera continua nele)
	if not active:
		var pp: Vector3 = main.player.global_position
		var o := Vector3(_mpos.x - pp.x, 0, _mpos.z - pp.z)
		if o.length() > PLACE_R:
			o = o.normalized() * PLACE_R
			_mpos.x = pp.x + o.x
			_mpos.z = pp.z + o.z
	# acompanha o chão (sobe em degrau/calçada, não "pula" para o telhado dos prédios)
	var q := PhysicsRayQueryParameters3D.create(Vector3(_mpos.x, _mpos.y + 3.0, _mpos.z), Vector3(_mpos.x, -30.0, _mpos.z), 1)
	var r: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
	_mpos.y = r.position.y if not r.is_empty() else _ground(Vector3(_mpos.x, _mpos.y + 3.0, _mpos.z))
	if main.world2 and main.world2.sea_dist(_mpos.x, _mpos.z) > 0.0:
		_mpos.y = maxf(_mpos.y, main.world2.WATER_Y)
	if _marker and is_instance_valid(_marker):
		_marker.global_position = _mpos + Vector3(0, 0.06, 0)
		_marker.rotation.y = _myaw
		var pulse := 0.55 + 0.25 * sin(Time.get_ticks_msec() * 0.008)
		for c in _marker.get_children():
			(c.material_override as StandardMaterial3D).albedo_color.a = pulse
	_hint_t -= dt
	_ui.queue_redraw()

func _pbtn() -> Dictionary:
	var s := _ui.get_viewport_rect().size
	return {"ok": Vector2(s.x - 140, s.y - 140), "cancel": Vector2(s.x - 140, 110),
		"rl": Vector2(s.x - 300, s.y - 110), "rr": Vector2(s.x - 430, s.y - 110)}

func _place_input(e: InputEvent) -> void:
	if (e is InputEventMouseButton or e is InputEventMouseMotion) and e.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var s := _ui.get_viewport_rect().size
	var b := _pbtn()
	if e is InputEventScreenTouch or e is InputEventMouseButton:
		var idx: int = e.index if e is InputEventScreenTouch else 99
		if e is InputEventMouseButton and e.button_index != MOUSE_BUTTON_LEFT:
			return
		if e.pressed:
			if e.position.distance_to(b.ok) < 64.0:
				confirm_place()
			elif e.position.distance_to(b.cancel) < 54.0:
				cancel_place()
			elif e.position.distance_to(b.rl) < 50.0:
				_rot_held = -1.0
				_lid = idx
			elif e.position.distance_to(b.rr) < 50.0:
				_rot_held = 1.0
				_lid = idx
			elif _jid == -1 and e.position.x < s.x * 0.45:
				_jid = idx
				_jc = e.position
				jv = Vector2.ZERO
			elif _lid == -1:
				_lid = idx
		else:
			if idx == _jid:
				_jid = -1
				jv = Vector2.ZERO
			if idx == _lid:
				_lid = -1
				_rot_held = 0.0
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag or e is InputEventMouseMotion:
		var idx2: int = e.index if e is InputEventScreenDrag else 99
		if idx2 == _jid:
			jv = ((e.position - _jc) / 90.0).limit_length(1.0)
		elif idx2 == _lid and _rot_held == 0.0:
			if active:
				_yaw -= e.relative.x * 0.005
				_pitch = clampf(_pitch - e.relative.y * 0.004, -1.45, 1.2)
			else:
				_myaw -= e.relative.x * 0.01
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER:
			confirm_place()
		elif e.keycode == KEY_ESCAPE:
			cancel_place()

func _draw_place() -> void:
	var a := clampf(joy_alpha, 0.25, 1.0)
	var c := _jc if _jid != -1 else _joy_home()
	_ui.draw_circle(c, 92.0, Color(0, 0, 0, 0.28 * a))
	_ui.draw_arc(c, 92.0, 0, TAU, 48, Color(1, 1, 1, 0.55 * a), 3.0, true)
	_ui.draw_circle(c + jv * 70.0, 40.0, Color(1, 1, 1, 0.6 * a))
	var b := _pbtn()
	var f := ThemeDB.fallback_font
	# criar
	_ui.draw_circle(b.ok, 60.0, Color(0.1, 0.65, 0.25, 0.85))
	_ui.draw_arc(b.ok, 60.0, 0, TAU, 48, Color(1, 1, 1, 0.8), 3.0, true)
	var k: Vector2 = b.ok
	_ui.draw_polyline(PackedVector2Array([k + Vector2(-24, 2), k + Vector2(-6, 20), k + Vector2(26, -18)]), Color.WHITE, 8.0, true)
	_ui.draw_string(f, k + Vector2(-60, 86), "CRIAR", HORIZONTAL_ALIGNMENT_CENTER, 120, 22, Color.WHITE)
	# cancelar
	_ui.draw_circle(b.cancel, 46.0, Color(0.8, 0.12, 0.12, 0.8))
	var x: Vector2 = b.cancel
	_ui.draw_line(x + Vector2(-15, -15), x + Vector2(15, 15), Color.WHITE, 6.0, true)
	_ui.draw_line(x + Vector2(15, -15), x + Vector2(-15, 15), Color.WHITE, 6.0, true)
	# girar
	for key in ["rl", "rr"]:
		var g: Vector2 = b[key]
		_ui.draw_circle(g, 42.0, Color(0, 0, 0, 0.45))
		_ui.draw_arc(g, 42.0, 0, TAU, 40, Color(1, 1, 1, 0.7), 2.5, true)
		var sg := 1.0 if key == "rl" else -1.0
		var pts := PackedVector2Array()
		for i in 17:
			var an := lerpf(-PI * 0.9, PI * 0.4, float(i) / 16.0)
			pts.append(g + Vector2(cos(an) * 18.0 * sg, sin(an) * 18.0))
		_ui.draw_polyline(pts, Color.WHITE, 5.0, true)
		var tip := pts[pts.size() - 1]
		_ui.draw_colored_polygon(PackedVector2Array([tip + Vector2(-9, -3), tip + Vector2(9, -3), tip + Vector2(0, 10)]), Color.WHITE)
	_ui.draw_string(f, b.rr + Vector2(-80, -58), "GIRAR", HORIZONTAL_ALIGNMENT_CENTER, 290, 20, Color.WHITE)
	var s := _ui.get_viewport_rect().size
	var al := 1.0 if _hint_t > 0.0 else 0.75
	_ui.draw_string(f, Vector2(s.x * 0.5 - 500, 50), str(_pl.get("name", "")).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 1000, 28, Color(1, 0.88, 0.3, al))
	_ui.draw_string(f, Vector2(s.x * 0.5 - 500, 84), "Joystick move o marcador · GIRAR vira · CRIAR confirma", HORIZONTAL_ALIGNMENT_CENTER, 1000, 21, Color(1, 1, 1, al))
