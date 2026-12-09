## Minijogos (Lote 35): boliche, pênalti (batedor ou goleiro), fliperama no posto, pesca e corrida
## de jet ski. Os prédios vêm de leisure.gd (city.leisure). Ações "mg_*" passam por places.gd
## (action_at/label/hint/do_action) e o toque rápido usa o botão de ação do HUD.
extends Node

const PL := preload("res://scripts/places.gd")
const M := preload("res://scripts/mats.gd")
const Humanoid := preload("res://scripts/humanoid.gd")

var main: Node3D
var rng := RandomNumberGenerator.new()
var game := ""               # "", bowl, pen, arcade, fish, boat
var g := {}                  # estado do jogo em andamento
var _cl: CanvasLayer
var _cv: Control             # desenho das barras/placar
var _ui: Control             # botões próprios (goleiro, fliperama)
var _arc: Control            # tela do fliperama
var fish_spots: Array = []   # [pos, yaw, bom]
var boat_spot := Vector3.ZERO

func setup(m: Node3D) -> void:
	main = m
	rng.randomize()
	_cl = CanvasLayer.new()
	_cl.layer = 6
	main.add_child(_cl)
	_cv = Control.new()
	_cv.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cv.draw.connect(_draw)
	_cl.add_child(_cv)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cl.add_child(_ui)
	# pesca: ao lado dos pescadores dos deques e na ponta do píer
	for fs in main.world2.fish_spots:
		var yaw: float = fs[1]
		var side := Vector3(cos(yaw), 0, -sin(yaw))
		fish_spots.append([fs[0] + side * 1.3, yaw, false])
	var sx: float = main.world2.SHORE_X
	fish_spots.append([Vector3(sx + 62.4, 1.75, 52.0), PI * 0.5, true])
	fish_spots.append([Vector3(sx + 62.4, 1.75, 44.0), PI * 0.5, true])
	# corrida de jet ski: balcão no píer
	boat_spot = Vector3(sx + 34.0, 1.75, 41.4)
	var lb := Label3D.new()
	lb.text = "CORRIDA DE JET SKI · $100"
	lb.font_size = 64
	lb.pixel_size = 0.01
	lb.outline_size = 10
	lb.modulate = Color(0.3, 0.9, 1.0)
	lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lb.position = boat_spot + Vector3(0, 2.4, 0)
	main.add_child(lb)
	var post := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.9, 1.1, 0.5)
	post.mesh = bm
	post.material_override = M.plain(Color(0.1, 0.4, 0.75), 0.5)
	post.position = boat_spot + Vector3(0, 0.55 - 0.02, 1.2)
	main.add_child(post)
	var fl := Label3D.new()
	fl.text = "PESCA"
	fl.font_size = 56
	fl.pixel_size = 0.01
	fl.outline_size = 10
	fl.modulate = Color(0.6, 1.0, 0.7)
	fl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	fl.position = Vector3(sx + 62.4, 4.0, 48.0)
	main.add_child(fl)

func busy() -> bool:
	if game == "fish":
		return g.get("ph", "ready") != "ready"
	return game in ["bowl", "pen", "arcade"]

func reset() -> void:
	_end(false)

# ---------------------------------------------------------------- ações
func _lz() -> Dictionary:
	return main.city.leisure

func action_at(p: Vector3) -> String:
	match game:
		"bowl":
			return "mg_tap" if g.ph in ["aim", "power"] else ""
		"pen":
			return "mg_tap" if g.ph in ["ax", "ay"] else ""
		"fish":
			if g.ph in ["ready", "bite"]:
				return "mg_tap"
			return "mg_tap" if g.ph == "reel" else ""
		"arcade", "boat":
			return ""
	var lz := _lz()
	if lz.is_empty():
		return ""
	for ln in lz.bowl.lanes:
		if p.distance_to(ln.start) < 1.3:
			return "mg_bowl"
	if p.distance_to(lz.pen.spot) < 2.0:
		return "mg_pen"
	for a in lz.arcade:
		if p.distance_to(a.pos) < 1.1 and absf(p.y - a.pos.y) < 1.0:
			return "mg_arc_" + str(a.game)
	for fs in fish_spots:
		var q: Vector3 = fs[0]
		if Vector2(p.x - q.x, p.z - q.z).length() < 1.6 and absf(p.y - q.y) < 1.2:
			return "mg_fish"
	if Vector2(p.x - boat_spot.x, p.z - boat_spot.z).length() < 2.2 and absf(p.y - boat_spot.y) < 1.2:
		return "mg_boat"
	return ""

func label(a: String) -> String:
	if a == "mg_tap":
		match game:
			"bowl": return "JOGAR" if g.ph == "aim" else "FORÇA"
			"pen": return "MIRAR" if g.ph == "ax" else "CHUTAR"
			"fish": return {"ready": "LANÇAR", "bite": "PUXAR!", "reel": "PUXAR"}.get(g.ph, "")
	return {"mg_bowl": "BOLICHE $15", "mg_pen": "PÊNALTI $10", "mg_arc_meteor": "JOGAR $5", "mg_arc_race": "JOGAR $5", "mg_fish": "PESCAR", "mg_boat": "CORRIDA $100"}.get(a, "")

func hint(a: String) -> String:
	if a == "mg_tap":
		match game:
			"bowl": return "Frame %d/5 · bola %d · toque quando o marcador passar no verde" % [int(g.frame) + 1, int(g.ball) + 1]
			"pen": return "Escolha o canto e depois a altura (acima do travessão = fora)"
			"fish":
				match g.ph:
					"ready": return "Toque para lançar a linha · ande para longe para parar"
					"bite": return "Fisgou! Toque AGORA!"
					"reel": return "Puxe quando o marcador passar no verde (3 erros = linha arrebenta)"
	return {"mg_bowl": "Boliche Strike · 5 frames, $2 por ponto", "mg_pen": "Pênalti · 5 cobranças como batedor ou goleiro", "mg_arc_meteor": "Fliperama METEOROS · desvie e destrua", "mg_arc_race": "Fliperama CORRIDA RETRÔ · desvie dos carros", "mg_fish": "Pesca · grátis, venda o peixe na hora", "mg_boat": "Corrida de jet ski · 2 voltas pelas boias · 1º $600, 2º $250, 3º $100"}.get(a, "")

func do_action(a: String) -> void:
	match a:
		"mg_tap": _tap()
		"mg_bowl": _bowl_start()
		"mg_pen": _pen_choose()
		"mg_arc_meteor": _arc_start("meteor")
		"mg_arc_race": _arc_start("race")
		"mg_fish": _fish_start()
		"mg_boat": _boat_start()

func _pay(cost: int) -> bool:
	if main.money < cost:
		main._msg("Você precisa de $%d" % cost, true)
		return false
	main.money -= cost
	main.audio.play("cash")
	return true

func _tap() -> void:
	match game:
		"bowl": _bowl_tap()
		"pen": _pen_tap()
		"fish": _fish_tap()

func _face(to: Vector3) -> void:
	var pl = main.player
	var d: Vector3 = to - pl.global_position
	pl.body.rotation.y = atan2(d.x, d.z)
	main.cam_yaw = atan2(d.x, d.z) + PI
	main.cam_pitch = 0.08

func tick(dt: float) -> void:
	if game == "":
		return
	if main.combat.dead or (main.wanted > 0 and game != "boat"):
		_end(false)
		return
	match game:
		"bowl": _bowl_tick(dt)
		"pen": _pen_tick(dt)
		"arcade": _arc_tick(dt)
		"fish": _fish_tick(dt)
		"boat": _boat_tick(dt)
	_cv.queue_redraw()

func _end(pay: bool) -> void:
	match game:
		"bowl": _bowl_end(pay)
		"pen": _pen_end(pay)
		"arcade": _arc_end(pay)
		"fish": _fish_end()
		"boat": _boat_end(pay)
	game = ""
	g = {}
	for c in _ui.get_children():
		c.queue_free()
	if is_instance_valid(main.player) and main.player.body:
		main.player.body.hide_gun = false
		main.player.body.arm_pose = ""
		main.player.body.rotation.z = 0.0
		main.player.body.position = Vector3.ZERO
		main.player.body.crouching = false
	_cv.queue_redraw()

func blips() -> Array:
	var out := []
	var lz := _lz()
	if not lz.is_empty():
		out.append({"pos": lz.bowl.door, "col": Color(0.9, 0.35, 0.85), "icon": "bowl"})
		out.append({"pos": lz.pen.spot, "col": Color(0.3, 0.85, 0.35), "icon": "goal"})
		if not lz.arcade.is_empty():
			out.append({"pos": lz.arcade[0].pos, "col": Color(0.3, 0.8, 1.0), "icon": "arcade", "near": true})
	out.append({"pos": fish_spots[fish_spots.size() - 1][0], "col": Color(0.4, 0.9, 0.6), "icon": "fish"})
	out.append({"pos": boat_spot, "col": Color(0.2, 0.75, 1.0), "icon": "jetski"})
	if game == "boat" and g.has("buoys"):
		var me: Dictionary = g.racers[0]
		if int(me.cp) < int(g.total):
			out.append({"pos": g.buoys[int(me.cp) % g.buoys.size()], "col": Color(1.0, 0.85, 0.1), "icon": "cp"})
	return out

## ponto de navegação (GPS) da corrida
func target():
	if game == "boat" and g.has("buoys"):
		var me: Dictionary = g.racers[0]
		return g.buoys[int(me.cp) % g.buoys.size()]
	return null

func _osc(t: float, sp: float) -> float:
	return 0.5 - 0.5 * cos(t * sp)

# ================================================================= BOLICHE
const PIN_R := 0.065
const PIN_H := 0.38

func _bowl_start() -> void:
	var lz := _lz()
	var p: Vector3 = main.player.global_position
	var lane: Dictionary = {}
	for ln in lz.bowl.lanes:
		if p.distance_to(ln.start) < 1.3:
			lane = ln
	if lane.is_empty() or not _pay(15):
		return
	game = "bowl"
	g = {"lane": lane, "frame": 0, "ball": 0, "ph": "aim", "t": 0.0, "pw": 0.0, "score": 0, "pins": [], "frames": [], "first": 0, "zc": 0.5}
	var pl = main.player
	pl.global_position = lane.start
	pl.velocity = Vector3.ZERO
	pl.body.hide_gun = true
	_face(lane.pins)
	_rack(true)

static var _pin_mesh: Mesh
static var _pin_mat: StandardMaterial3D
static var _ball_mat: StandardMaterial3D
func _rack(full: bool) -> void:
	if full:
		for pn in g.pins:
			if is_instance_valid(pn.node):
				pn.node.queue_free()
		g.pins = []
	if _pin_mesh == null:
		var cm := CylinderMesh.new()
		cm.top_radius = PIN_R * 0.55
		cm.bottom_radius = PIN_R * 0.8
		cm.height = PIN_H
		cm.radial_segments = 10
		cm.rings = 1
		_pin_mesh = cm
		_pin_mat = M.plain(Color(0.97, 0.97, 0.95), 0.3)
		_ball_mat = M.plain(Color(0.15, 0.25, 0.75), 0.15, 0.2)
	var lane: Dictionary = g.lane
	if full:
		for r in 4:
			for k in r + 1:
				var pos: Vector3 = lane.pins + Vector3((k - r * 0.5) * 0.29, PIN_H * 0.5 + 0.005, -r * 0.264)
				var b := RigidBody3D.new()
				b.mass = 1.5
				b.collision_layer = 4
				b.collision_mask = 1 | 4
				b.continuous_cd = true
				b.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
				b.center_of_mass = Vector3(0, -0.07, 0)
				var pm := PhysicsMaterial.new()
				pm.bounce = 0.35
				pm.friction = 0.5
				b.physics_material_override = pm
				var cs := CollisionShape3D.new()
				var sh := CylinderShape3D.new()
				sh.radius = PIN_R
				sh.height = PIN_H
				cs.shape = sh
				b.add_child(cs)
				var mi := MeshInstance3D.new()
				mi.mesh = _pin_mesh
				mi.material_override = _pin_mat
				b.add_child(mi)
				var st := MeshInstance3D.new()
				var sb := BoxMesh.new()
				sb.size = Vector3(PIN_R * 1.4, 0.03, PIN_R * 1.4)
				st.mesh = sb
				st.material_override = M.plain(Color(0.85, 0.1, 0.1), 0.4)
				st.position.y = PIN_H * 0.28
				b.add_child(st)
				b.add_to_group("tmp")
				main.add_child(b)
				b.global_position = pos
				g.pins.append({"node": b, "home": pos, "down": false})

func _pin_down(pn: Dictionary) -> bool:
	var b = pn.node
	if not is_instance_valid(b):
		return true
	var hp: Vector3 = pn.home
	return b.global_basis.y.y < 0.8 or Vector2(b.global_position.x - hp.x, b.global_position.z - hp.z).length() > 0.1 or b.global_position.y < hp.y - 0.1

func _bowl_tap() -> void:
	if g.ph == "aim":
		g.aim = g.pw
		g.ph = "power"
		g.t = 0.0
		g.zc = 0.75
	elif g.ph == "power":
		_roll(float(g.aim), float(g.pw))

func _roll(aim: float, pw: float) -> void:
	var lane: Dictionary = g.lane
	var x0: float = lane.x + (aim - 0.5) * 0.32
	var xt: float = lane.x + (aim - 0.5) * 1.1
	var from := Vector3(x0, lane.foul.y + 0.115, lane.foul.z - 0.25)
	var to := Vector3(xt, from.y, lane.pins.z)
	var dir := (to - from).normalized()
	dir = dir.rotated(Vector3.UP, (pw - 0.75) * 0.06 * (1.0 if rng.randf() < 0.5 else -1.0))
	var sp := 6.0 + 4.5 * clampf(pw, 0.0, 1.0)
	var ball := RigidBody3D.new()
	ball.mass = 6.0
	ball.collision_layer = 4
	ball.collision_mask = 1 | 4
	ball.continuous_cd = true
	ball.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.linear_damp = 0.02
	ball.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.angular_damp = 0.0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.2
	pm.bounce = 0.1
	ball.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var ss := SphereShape3D.new()
	ss.radius = 0.11
	cs.shape = ss
	ball.add_child(cs)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	sm.radial_segments = 12
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = _ball_mat
	ball.add_child(mi)
	ball.add_to_group("tmp")
	main.add_child(ball)
	ball.global_position = from
	ball.linear_velocity = dir * sp
	ball.angular_velocity = Vector3(-sp / 0.11, 0, 0)
	g.bnode = ball
	g.ph = "roll"
	g.t = 0.0
	var pl = main.player
	pl.body.punch_kind = 0
	pl.body.punch_t = 0.35
	main.audio.play("swoosh", from, -6.0)

func _bowl_tick(dt: float) -> void:
	var pl = main.player
	pl.velocity = Vector3.ZERO
	g.t += dt
	match g.ph:
		"aim":
			g.pw = _osc(g.t, 2.6)
		"power":
			g.pw = _osc(g.t, 3.4)
		"roll":
			var b = g.get("bnode")
			if not is_instance_valid(b) or b.global_position.z < g.lane.pins.z - 2.2 or b.global_position.y < 0.0 or g.t > 6.0:
				if is_instance_valid(b) and b.global_position.z < g.lane.pins.z - 2.2:
					b.linear_velocity *= 0.2
				g.ph = "settle"
				g.t = 0.0
			elif g.t > 0.4 and not g.get("snd", false) and b.global_position.z < g.lane.pins.z + 0.4:
				g.snd = true
				main.audio.play("hit", b.global_position, -2.0)
		"settle":
			if g.t > 1.8:
				_bowl_count()
		"show":
			if g.t > 1.4:
				if int(g.frame) >= 5:
					_end(true)
				else:
					g.ph = "aim"
					g.t = 0.0
					g.zc = 0.5
					pl.global_position = g.lane.start
					_face(g.lane.pins)

func _bowl_count() -> void:
	var down := 0
	for pn in g.pins:
		if not pn.down and _pin_down(pn):
			pn.down = true
			down += 1
	if is_instance_valid(g.get("bnode")):
		g.bnode.queue_free()
	g.snd = false
	var msg := ""
	var pts := down
	if int(g.ball) == 0:
		g.first = down
		if down == 10:
			msg = "STRIKE!"
			pts += 10
		elif down == 0:
			msg = "CANALETA..." if true else ""
		else:
			msg = "%d PINOS" % down
	else:
		if int(g.first) + down == 10:
			msg = "SPARE!"
			pts += 5
		else:
			msg = "%d PINOS" % down
	g.score = int(g.score) + pts
	main.hud.banner(msg, Color(1.0, 0.5, 0.9) if msg.ends_with("!") else Color(1, 1, 1), 1.3)
	if msg.ends_with("!") or down == 0:
		main.pvoice.minigame(msg.ends_with("!"))
	# tira os pinos derrubados; frame acaba no strike ou na 2ª bola
	if int(g.ball) == 0 and down < 10:
		for pn in g.pins:
			if pn.down and is_instance_valid(pn.node):
				pn.node.queue_free()
			elif is_instance_valid(pn.node):
				# o que ficou em pé volta para o lugar exato
				pn.node.linear_velocity = Vector3.ZERO
				pn.node.angular_velocity = Vector3.ZERO
				pn.node.global_transform = Transform3D(Basis(), pn.home)
		g.ball = 1
	else:
		g.frames.append([int(g.first), down if int(g.ball) == 1 else 0])
		g.frame = int(g.frame) + 1
		g.ball = 0
		if int(g.frame) < 5:
			_rack(true)
	g.ph = "show"
	g.t = 0.0

func _bowl_end(pay: bool) -> void:
	for pn in g.get("pins", []):
		if is_instance_valid(pn.node):
			pn.node.queue_free()
	if is_instance_valid(g.get("bnode")):
		g.bnode.queue_free()
	if pay:
		var prize: int = int(g.score) * 2
		main.money += prize
		main.audio.play("cash")
		main.hud.banner("BOLICHE · %d PONTOS · +$%d" % [int(g.score), prize], Color(1.0, 0.5, 0.9), 3.0)

# ================================================================= PÊNALTI
func _pen_choose() -> void:
	var b1 := _btn("CHUTAR", Vector2(-230, -190), func(): _pen_start(false))
	var b2 := _btn("GOLEIRO", Vector2(-230, -120), func(): _pen_start(true))
	var b3 := _btn("SAIR", Vector2(-230, -50), func(): _clear_ui())
	for b in [b1, b2, b3]:
		b.set_meta("choose", true)

func _clear_ui() -> void:
	for c in _ui.get_children():
		c.queue_free()

func _btn(t: String, off: Vector2, cb: Callable, size := Vector2(200, 60)) -> Button:
	var b := Button.new()
	b.text = t
	b.add_theme_font_size_override("font_size", 26)
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.anchor_top = 1.0
	b.anchor_bottom = 1.0
	b.offset_left = off.x
	b.offset_top = off.y
	b.offset_right = off.x + size.x
	b.offset_bottom = off.y + size.y
	b.pressed.connect(cb)
	_ui.add_child(b)
	return b

func _pen_start(keeper: bool) -> void:
	_clear_ui()
	if game != "" or not _pay(10):
		return
	var pen: Dictionary = _lz().pen
	game = "pen"
	g = {"keeper": keeper, "kick": 0, "score": 0, "ph": "", "t": 0.0}
	var pl = main.player
	pl.body.hide_gun = true
	# goleiro NPC (você bate) ou batedor NPC (você defende)
	var gl: Vector3 = pen.goal + Vector3(0, 0, 0.5)
	if keeper:
		g.npc = main._static_ped(pen.spot + Vector3(0, 0, 2.5), PI, [Color(0.1, 0.35, 0.85), Color(0.95, 0.95, 0.95)])
		# (Lote 38) sem botões: arrastar o dedo para um lado = pula para lá; sem arrastar = fica no meio
		main.hud.banner("ARRASTE O DEDO PARA O LADO DO PULO", Color(1, 1, 1), 2.5)
	else:
		g.npc = main._static_ped(gl, 0.0, [Color(0.95, 0.85, 0.1), Color(0.1, 0.1, 0.12)])
	_pen_next()

func _pen_next() -> void:
	var pen: Dictionary = _lz().pen
	var pl = main.player
	var gl: Vector3 = pen.goal + Vector3(0, 0, 0.5)
	if is_instance_valid(g.get("ball")):
		g.ball.queue_free()
	g.ball = _ball_node(pen.spot + Vector3(0, 0.11, 0))
	g.t = 0.0
	g.dive = 0
	g.dive_t = -1.0
	g.catch = false
	g.drag = null
	pl.body.rotation.z = 0.0
	pl.body.position = Vector3.ZERO
	pl.body.arm_pose = ""
	if is_instance_valid(g.get("npc")):
		g.npc.body.rotation.z = 0.0
		g.npc.body.position = Vector3.ZERO
		g.npc.body.arm_pose = ""
	if g.keeper:
		pl.global_position = gl
		pl.velocity = Vector3.ZERO
		_face(pen.spot)
		var n = g.npc
		if is_instance_valid(n):
			n.global_position = pen.spot + Vector3(rng.randf_range(-0.6, 0.6), 0, 2.6)
			n.body.rotation.y = PI
		g.ph = "wait"
		g.tk = rng.randf_range(1.6, 2.6)
		g.side = [-1, 0, 1][rng.randi() % 3]
		g.ty = rng.randf_range(0.25, 1.8)
		g.press = -99.0
		g.fake = false
	else:
		pl.global_position = pen.spot + Vector3(0.9, 0, 1.2)      # de lado: a câmera vê o goleiro
		pl.velocity = Vector3.ZERO
		_face(pen.goal + Vector3(0, 0, 1.0))
		main.cam_pitch = 0.02
		var n = g.npc
		if is_instance_valid(n):
			n.global_position = gl
			n.body.rotation.y = 0.0
			n.body.rotation.z = 0.0
		g.ph = "ax"

func _ball_node(p: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	sm.radial_segments = 10
	sm.rings = 5
	mi.mesh = sm
	mi.material_override = M.plain(Color(0.97, 0.97, 0.97), 0.5)
	mi.add_to_group("tmp")
	main.add_child(mi)
	mi.global_position = p
	return mi

func _pen_tap() -> void:
	if g.ph == "ax":
		g.ux = g.pw
		g.ph = "ay"
		g.t = 0.0
	elif g.ph == "ay":
		g.uy = g.pw
		g.ph = "run"
		g.t = 0.0

## goleiro: o lado é o da TELA (câmera olhando para +z: direita da tela = −x do mundo)
## goleiro (você): arrastar o dedo/mouse para um lado = pula para esse lado; sem arrastar fica no meio
func _input(e: InputEvent) -> void:
	if game != "pen" or g.is_empty() or not g.get("keeper", false) or g.ph not in ["wait", "run"] or float(g.get("dive_t", -1.0)) >= 0.0:
		return
	if (e is InputEventScreenTouch) or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT):
		if e.pressed:
			g.drag = e.position
		else:
			g.drag = null
	elif (e is InputEventScreenDrag or e is InputEventMouseMotion) and g.get("drag") != null:
		var dx: float = e.position.x - (g.drag as Vector2).x
		if absf(dx) > 55.0:
			g.drag = null
			_keeper_dive(1 if dx > 0.0 else -1)

func _keeper_dive(screen_side: int) -> void:
	if game != "pen" or not g.keeper or g.ph not in ["wait", "run"] or g.dive_t >= 0.0:
		return
	g.dive = -screen_side
	g.dive_t = 0.0
	g.press = g.t
	# cedo demais: o batedor percebe e troca de canto
	if g.t < float(g.tk) - 0.45 and g.dive != 0:
		g.side = -int(g.dive)
		g.fake = true

func _pen_tick(dt: float) -> void:
	var pen: Dictionary = _lz().pen
	var pl = main.player
	pl.velocity = Vector3.ZERO
	g.t += dt
	var W: float = pen.w
	var H: float = pen.h
	var gx: float = pen.goal.x
	var gz: float = pen.goal.z
	match g.ph:
		"ax":
			g.pw = _osc(g.t, 2.4)
		"ay":
			g.pw = _osc(g.t, 2.9)
		"run":
			# o batedor (você) dá dois passos e chuta
			var kr := minf(g.t / 0.35, 1.0)
			pl.global_position = pen.spot + Vector3(0.9 - kr * 0.6, 0, 1.2 - kr * 0.9)
			if g.t >= 0.35:
				pl.body.punch_kind = 2
				pl.body.punch_t = 0.35
				var tx: float = gx + (float(g.ux) - 0.5) * 2.0 * (W + 0.9)
				var ty: float = float(g.uy) * H * 1.35
				g.tgt = Vector3(tx, float(pen.get("base", 0.2)) + maxf(0.11, ty), gz)
				var r := rng.randf()
				g.dive = -1 if r < 0.35 else (0 if r < 0.65 else 1)
				g.dive_t = 0.0
				_shot_start()
		"wait":
			var n = g.npc
			if g.t >= float(g.tk) - 0.5 and is_instance_valid(n):
				var k := clampf((g.t - (float(g.tk) - 0.5)) / 0.5, 0.0, 1.0)
				n.global_position = pen.spot + Vector3(0, 0, 2.6 - k * 2.4)
			if g.t >= float(g.tk):
				if is_instance_valid(n):
					n.body.punch_kind = 2
					n.body.punch_t = 0.35
				g.tgt = Vector3(gx + float(g.side) * rng.randf_range(1.6, 2.7) if int(g.side) != 0 else gx + rng.randf_range(-0.6, 0.6), float(pen.get("base", 0.2)) + float(g.ty), gz)
				_shot_start()
		"fly":
			var k := clampf(g.t / 0.7, 0.0, 1.0)
			var p: Vector3 = (g.from as Vector3).lerp(g.tgt, k)
			p.y += sin(k * PI) * 0.5
			g.ball.global_position = p
			if k >= 1.0:
				_shot_result()
		"after":
			if g.get("catch", false):
				g.bv = Vector3.ZERO
			g.ball.global_position += g.bv * dt
			g.bv.y -= 9.8 * dt
			var fy: float = float(pen.get("base", 0.2)) + 0.11
			if g.ball.global_position.y < fy:
				g.ball.global_position.y = fy
				g.bv = g.bv * Vector3(0.5, -0.4, 0.5)
			if g.t > 1.8:
				g.kick = int(g.kick) + 1
				if int(g.kick) >= 5:
					_end(true)
					return
				_pen_next()
	# goleiro esperando: balanço de um pé para o outro, agachado e de braços abertos
	var kp = pl if g.keeper else g.npc
	var base := Vector3(gx, pen.goal.y, gz + 0.5)
	if is_instance_valid(kp) and float(g.get("dive_t", -1.0)) < 0.0 and g.ph in ["ax", "ay", "run", "wait", "fly"]:
		var sw := sin(g.get("sway", 0.0)) * 0.32
		g.sway = float(g.get("sway", 0.0)) + dt * 3.2
		kp.global_position = kp.global_position.lerp(base + Vector3(sw, 0, 0), minf(1.0, dt * 8.0))
		kp.body.crouching = true
		kp.body.arm_pose = "keeper"
		kp.body.animate(absf(cos(float(g.sway))) * 0.9, dt)
	# mergulho do goleiro (NPC ou você): impulso para o lado, corpo deitado no ar com os braços
	# esticados, cai no chão de lado e fica até a próxima cobrança
	if float(g.get("dive_t", -1.0)) >= 0.0:
		g.dive_t = float(g.dive_t) + dt
		var t2 := float(g.dive_t)
		if is_instance_valid(kp):
			var d := float(g.dive)
			var face := 0.0 if not g.keeper else PI
			var sgn := -d * (1.0 if face == 0.0 else -1.0)
			kp.body.crouching = false
			if d == 0.0:
				# no meio: pulo vertical com os braços para cima
				var k0 := clampf(t2 / 0.5, 0.0, 1.0)
				kp.global_position = base + Vector3(0, 0.55 * sin(k0 * PI), 0)
				kp.body.arm_pose = "handsup"
			else:
				var k1 := clampf(t2 / 0.45, 0.0, 1.0)
				var ease := 1.0 - pow(1.0 - k1, 2.2)
				var air := 0.62 * sin(minf(k1, 1.0) * PI) if k1 < 1.0 else 0.0
				kp.global_position = base + Vector3(d * 2.0 * ease, air, 0)
				# o corpo gira até ficar deitado (≈80°) e assim fica no chão
				kp.body.rotation.z = sgn * lerpf(0.0, 1.4, clampf(t2 / 0.3, 0.0, 1.0))
				kp.body.position.y = -0.25 * clampf((t2 - 0.4) / 0.15, 0.0, 1.0)
				kp.body.arm_pose = "handsup"
			kp.body.animate(0.0, dt)
		# segurou: a bola fica nas mãos do goleiro
		if g.get("catch", false) and is_instance_valid(kp) and is_instance_valid(g.get("ball")):
			var hand: Vector3 = kp.body.bones.foreR.global_position if kp.body.bones.has("foreR") else kp.global_position + Vector3(0, 1.2, 0)
			g.ball.global_position = hand

func _shot_start() -> void:
	g.from = g.ball.global_position
	g.ph = "fly"
	g.t = 0.0
	main.audio.play("kick", g.from, -2.0)

func _shot_result() -> void:
	var pen: Dictionary = _lz().pen
	var W: float = pen.w
	var H: float = pen.h
	var gx: float = pen.goal.x
	var tx: float = g.tgt.x
	var ty: float = g.tgt.y - float(pen.get("base", 0.2))
	var kx: float = gx + float(g.dive) * 1.5
	var in_goal: bool = absf(tx - gx) < W - 0.1 and ty < H - 0.06
	var post: bool = absf(absf(tx - gx) - W) < 0.14 and ty < H or (absf(ty - H) < 0.12 and absf(tx - gx) < W)
	var kx2: float = gx + float(g.dive) * 2.0
	var saved: bool = in_goal and absf(tx - kx2) < (1.0 if int(g.dive) == 0 else 1.3) and ty < (2.0 if int(g.dive) == 0 else 1.7)
	if g.keeper and g.dive_t < 0.0:
		saved = in_goal and absf(tx - gx) < 0.9 and ty < 1.9     # ficou parado no meio: pega o que vem no meio
	# defesa: bola fraca/no corpo = segura; na ponta dos dedos = espalma para fora
	var catch: bool = saved and absf(tx - (kx2 if g.dive_t >= 0.0 else gx)) < 0.65 and ty > 0.15 and ty < 1.55 and rng.randf() < 0.8
	var goal: bool = in_goal and not saved and not post
	var msg := ""
	var col := Color(1, 1, 1)
	if g.keeper:
		if not goal:
			g.score = int(g.score) + 1
			msg = ("SEGUROU!" if catch else "ESPALMOU!") if saved else ("NA TRAVE!" if post else "PRA FORA!")
			col = Color(0.3, 1.0, 0.4)
		else:
			msg = "GOL DELE..." + (" (ele viu você pular antes)" if g.fake else "")
			col = Color(1.0, 0.4, 0.3)
	else:
		if goal:
			g.score = int(g.score) + 1
			msg = "GOOOL!"
			col = Color(0.3, 1.0, 0.4)
			main.audio.play("cash", g.tgt, -4.0)
		else:
			msg = ("ELE SEGUROU..." if catch else "ELE ESPALMOU...") if saved else ("NA TRAVE!" if post else "PRA FORA...")
			col = Color(1.0, 0.4, 0.3)
	main.hud.banner(msg, col, 1.3)
	main.pvoice.minigame(col.g > col.r)
	var dir: Vector3 = (g.tgt - g.from).normalized()
	if goal:
		g.bv = dir * 4.0 + Vector3(0, -1, 0)
	elif saved and catch:
		g.catch = true
		g.bv = Vector3.ZERO
		main.audio.play("hit", g.tgt, -8.0)
	elif saved:
		# espalmou: a bola sai pela linha de fundo, para o lado do pulo
		var side: float = signf(tx - gx) if absf(tx - gx) > 0.2 else (1.0 if rng.randf() < 0.5 else -1.0)
		g.bv = Vector3(side * rng.randf_range(4.0, 6.5), rng.randf_range(2.5, 4.0), -rng.randf_range(1.0, 2.5))
		main.audio.play("hit", g.tgt, -4.0)
	elif post:
		g.bv = Vector3(-dir.x * 3.0 + rng.randf_range(-2, 2), 2.0, -dir.z * 5.0)
		main.audio.play("hit", g.tgt, -4.0)
	else:
		g.bv = dir * 12.0
	g.ph = "after"
	g.t = 0.0

func _pen_end(pay: bool) -> void:
	if is_instance_valid(g.get("ball")):
		g.ball.queue_free()
	var n = g.get("npc")
	if is_instance_valid(n):
		main.peds.erase(n)
		n.queue_free()
	if pay:
		var per := 25 if g.keeper else 15
		var prize: int = int(g.score) * per + (100 if int(g.score) >= 5 else 0)
		main.money += prize
		if prize > 0:
			main.audio.play("cash")
		main.hud.banner("%s %d DE 5 · +$%d" % ["DEFESAS" if g.keeper else "GOLS", int(g.score), prize], Color(0.4, 1.0, 0.5), 3.0)

# ================================================================= FLIPERAMA
func _arc_start(kind: String) -> void:
	if not _pay(5):
		return
	game = "arcade"
	g = {"kind": kind, "score": 0, "lives": 3 if kind == "meteor" else 1, "x": 0.5, "lane": 1, "objs": [], "shots": [], "t": 0.0, "spawn": 0.0, "fire": 0.0, "hold": 0, "over": -1.0}
	main.hud.visible = false
	_arc = Control.new()
	_arc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arc.draw.connect(_arc_draw)
	_ui.add_child(_arc)
	var bl := _btn("◀", Vector2(0, 0), func(): pass, Vector2(150, 150))
	bl.anchor_left = 0.0
	bl.anchor_right = 0.0
	bl.offset_left = 40
	bl.offset_right = 190
	bl.offset_top = -190
	bl.offset_bottom = -40
	bl.button_down.connect(func(): _arc_press(-1))
	bl.button_up.connect(func(): if int(g.get("hold", 0)) == -1: g.hold = 0)
	var br := _btn("▶", Vector2(-190, -190), func(): pass, Vector2(150, 150))
	br.button_down.connect(func(): _arc_press(1))
	br.button_up.connect(func(): if int(g.get("hold", 0)) == 1: g.hold = 0)
	for b in [bl, br]:
		b.add_theme_font_size_override("font_size", 64)
	var bq := _btn("SAIR", Vector2(-190, 30), func(): _end(true), Vector2(150, 56))
	bq.anchor_top = 0.0
	bq.anchor_bottom = 0.0
	main.player.velocity = Vector3.ZERO

func _arc_press(d: int) -> void:
	if game != "arcade":
		return
	g.hold = d
	if g.kind == "race":
		g.lane = clampi(int(g.lane) + d, 0, 2)

func _arc_tick(dt: float) -> void:
	main.player.velocity = Vector3.ZERO
	if main.hp < g.get("hp0", main.hp) - 1.0:
		_end(true)         # apanhou enquanto jogava
		return
	g.hp0 = main.hp
	_arc.queue_redraw()
	if float(g.over) >= 0.0:
		g.over = float(g.over) + dt
		if g.over > 2.2:
			_end(true)
		return
	g.t += dt
	var lvl := 1.0 + float(g.t) / 30.0
	if g.kind == "meteor":
		g.x = clampf(float(g.x) + float(g.hold) * dt * 0.9, 0.05, 0.95)
		g.fire = float(g.fire) - dt
		if g.fire <= 0.0:
			g.fire = 0.22
			g.shots.append(Vector2(g.x, 0.86))
		g.spawn = float(g.spawn) - dt
		if g.spawn <= 0.0:
			g.spawn = maxf(0.25, 0.9 / lvl)
			g.objs.append({"p": Vector2(rng.randf_range(0.05, 0.95), -0.05), "v": rng.randf_range(0.18, 0.32) * lvl, "r": rng.randf_range(0.025, 0.05), "hp": 1 if rng.randf() < 0.7 else 2})
		var keep := []
		for s in g.shots:
			s.y -= dt * 1.3
			if s.y > -0.02:
				keep.append(s)
		g.shots = keep
		var ko := []
		for o in g.objs:
			o.p.y += o.v * dt
			var dead := false
			for i in range(g.shots.size() - 1, -1, -1):
				if (g.shots[i] as Vector2).distance_to(o.p) < o.r + 0.01:
					g.shots.remove_at(i)
					o.hp -= 1
					if o.hp <= 0:
						dead = true
						g.score = int(g.score) + 10
						main.audio.play("click", main.player.global_position, -10.0)
					break
			if not dead and o.p.distance_to(Vector2(g.x, 0.9)) < o.r + 0.03:
				dead = true
				g.lives = int(g.lives) - 1
				main.audio.play("hit", main.player.global_position, -6.0)
				if int(g.lives) <= 0:
					g.over = 0.0
			if not dead and o.p.y < 1.05:
				ko.append(o)
		g.objs = ko
	else:
		g.score = int(g.score) + int(dt * 60.0 * lvl)
		g.spawn = float(g.spawn) - dt
		if g.spawn <= 0.0:
			g.spawn = maxf(0.35, 1.1 / lvl)
			var ln := rng.randi() % 3
			g.objs.append({"lane": ln, "y": -0.1, "c": Color.from_hsv(rng.randf(), 0.7, 0.95)})
			if rng.randf() < 0.25 * lvl:
				g.objs.append({"lane": (ln + 1 + rng.randi() % 2) % 3, "y": -0.3, "c": Color.from_hsv(rng.randf(), 0.7, 0.95)})
		var ko := []
		for o in g.objs:
			o.y += dt * 0.55 * lvl
			if int(o.lane) == int(g.lane) and absf(float(o.y) - 0.84) < 0.07:
				g.over = 0.0
				main.audio.play("crash", main.player.global_position, -6.0)
			if o.y < 1.1:
				ko.append(o)
		g.objs = ko

func _arc_draw() -> void:
	if game != "arcade":
		return
	var s := _arc.size
	_arc.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.92))
	var h := s.y * 0.86
	var w := h * 0.78
	var r := Rect2(s.x * 0.5 - w * 0.5, s.y * 0.07, w, h)
	_arc.draw_rect(r, Color(0.02, 0.02, 0.08))
	_arc.draw_rect(r, Color(0.3, 0.8, 1.0) if g.kind == "meteor" else Color(1.0, 0.45, 0.2), false, 4.0)
	var f := ThemeDB.fallback_font
	var P := func(v: Vector2) -> Vector2: return r.position + v * r.size
	if g.kind == "meteor":
		for k in 30:
			var sp := Vector2(fmod(k * 0.379, 1.0), fmod(k * 0.617 + float(g.t) * 0.05 * (1 + k % 3), 1.0))
			_arc.draw_circle(P.call(sp), 1.5, Color(1, 1, 1, 0.5))
		for o in g.objs:
			_arc.draw_circle(P.call(o.p), o.r * w, Color(0.6, 0.45, 0.35) if o.hp > 1 else Color(0.8, 0.55, 0.35))
		for sh in g.shots:
			_arc.draw_rect(Rect2(P.call(sh) - Vector2(2, 8), Vector2(4, 16)), Color(1.0, 1.0, 0.3))
		var sp2: Vector2 = P.call(Vector2(g.x, 0.9))
		_arc.draw_colored_polygon(PackedVector2Array([sp2 + Vector2(0, -26), sp2 + Vector2(-20, 16), sp2 + Vector2(20, 16)]), Color(0.3, 0.9, 1.0))
		_arc.draw_string(f, r.position + Vector2(12, 34), "PONTOS %d   VIDAS %d" % [int(g.score), int(g.lives)], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 1, 1))
		_arc.draw_string(f, r.position + Vector2(0, r.size.y + 30), "METEOROS · segure ◀ ▶ para mover, o tiro é automático", HORIZONTAL_ALIGNMENT_CENTER, w, 20, Color(0.7, 0.7, 0.8))
	else:
		_arc.draw_rect(Rect2(r.position + Vector2(w * 0.12, 0), Vector2(w * 0.76, h)), Color(0.2, 0.2, 0.22))
		for k in 2:
			var lx: float = r.position.x + w * (0.12 + 0.76 * (k + 1) / 3.0)
			for q in 12:
				var yy: float = fmod(q / 12.0 + float(g.t) * 0.9, 1.0)
				_arc.draw_rect(Rect2(Vector2(lx - 3, r.position.y + yy * h), Vector2(6, h * 0.04)), Color(0.9, 0.9, 0.9))
		for o in g.objs:
			var c: Vector2 = P.call(Vector2(0.12 + 0.76 * (int(o.lane) + 0.5) / 3.0, o.y))
			_arc.draw_rect(Rect2(c - Vector2(w * 0.08, h * 0.05), Vector2(w * 0.16, h * 0.1)), o.c)
		var pc: Vector2 = P.call(Vector2(0.12 + 0.76 * (int(g.lane) + 0.5) / 3.0, 0.84))
		_arc.draw_rect(Rect2(pc - Vector2(w * 0.08, h * 0.05), Vector2(w * 0.16, h * 0.1)), Color(1.0, 0.85, 0.1))
		_arc.draw_rect(Rect2(pc - Vector2(w * 0.06, h * 0.03), Vector2(w * 0.12, h * 0.03)), Color(0.2, 0.3, 0.5))
		_arc.draw_string(f, r.position + Vector2(12, 34), "PONTOS %d" % int(g.score), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 1, 1))
		_arc.draw_string(f, r.position + Vector2(0, r.size.y + 30), "CORRIDA RETRÔ · toque ◀ ▶ para trocar de faixa", HORIZONTAL_ALIGNMENT_CENTER, w, 20, Color(0.7, 0.7, 0.8))
	if float(g.over) >= 0.0:
		_arc.draw_string(f, r.position + Vector2(0, h * 0.45), "FIM DE JOGO", HORIZONTAL_ALIGNMENT_CENTER, w, 52, Color(1.0, 0.3, 0.3))
		_arc.draw_string(f, r.position + Vector2(0, h * 0.55), "prêmio $%d" % _arc_prize(), HORIZONTAL_ALIGNMENT_CENTER, w, 32, Color(1.0, 0.9, 0.3))

func _arc_prize() -> int:
	return int(g.score) / (20 if g.kind == "meteor" else 25)

func _arc_end(pay: bool) -> void:
	main.hud.visible = true
	if pay:
		var prize := _arc_prize()
		if prize > 0:
			main.money += prize
			main.audio.play("cash")
		main.hud.banner("%s · %d PONTOS · +$%d" % ["METEOROS" if g.kind == "meteor" else "CORRIDA RETRÔ", int(g.score), prize], Color(0.4, 0.9, 1.0), 2.5)

# ================================================================= PESCA
const FISH := [["sardinha", 15, 30, 2.8], ["tainha", 30, 25, 3.2], ["robalo", 60, 18, 3.7], ["garoupa", 110, 10, 4.2], ["atum", 200, 5, 4.8], ["bota velha", 0, 12, 2.6]]

func _fish_start() -> void:
	var p: Vector3 = main.player.global_position
	var spot: Array = []
	for fs in fish_spots:
		var q: Vector3 = fs[0]
		if Vector2(p.x - q.x, p.z - q.z).length() < 1.6:
			spot = fs
	if spot.is_empty():
		return
	game = "fish"
	g = {"spot": spot, "ph": "ready", "t": 0.0, "caught": 0, "cash": 0}
	var pl = main.player
	pl.global_position = Vector3(spot[0].x, pl.global_position.y, spot[0].z)
	pl.velocity = Vector3.ZERO
	pl.body.hide_gun = true
	pl.body.rotation.y = spot[1]
	main.cam_yaw = float(spot[1]) + PI
	var rod := MeshInstance3D.new()
	var rb := BoxMesh.new()
	rb.size = Vector3(0.03, 0.03, 2.6)
	rod.mesh = rb
	rod.material_override = M.plain(Color(0.15, 0.12, 0.1), 0.5)
	rod.position = Vector3(0.22, 1.2, 1.1)
	rod.rotation.x = -0.6
	pl.body.add_child(rod)
	g.rod = rod
	var im := ImmediateMesh.new()
	var ln := MeshInstance3D.new()
	ln.mesh = im
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(0.95, 0.95, 0.95)
	ln.material_override = lm
	ln.top_level = true
	main.add_child(ln)
	g.line = ln
	var bob := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	sm.radial_segments = 8
	sm.rings = 4
	bob.mesh = sm
	bob.material_override = M.plain(Color(0.95, 0.15, 0.1), 0.4)
	bob.visible = false
	main.add_child(bob)
	g.bob = bob

func _fish_tap() -> void:
	match g.ph:
		"ready":
			g.ph = "cast"
			g.t = 0.0
			main.audio.play("swoosh", main.player.global_position, -6.0)
		"bite":
			var w: Array = []
			var tot := 0.0
			for f in FISH:
				var ww: float = float(f[2]) * (2.0 if g.spot[2] and int(f[1]) >= 100 else 1.0)
				tot += ww
				w.append(ww)
			var r := rng.randf() * tot
			var pick: Array = FISH[0]
			for i in FISH.size():
				r -= w[i]
				if r <= 0.0:
					pick = FISH[i]
					break
			g.fish = pick
			g.ph = "reel"
			g.t = 0.0
			g.hits = 0
			g.miss = 0
			g.zc = rng.randf_range(0.3, 0.75)
			g.pw = 0.0
			g.fb = 0.0
			g.msg = ""
		"reel":
			var ok: bool = absf(float(g.pw) - float(g.zc)) < 0.075
			if ok:
				g.hits = int(g.hits) + 1
				g.msg = "PERFEITO!"
				main.audio.play("click", main.player.global_position, -8.0)
				main.pvoice.minigame(true)
			else:
				g.miss = int(g.miss) + 1
				g.msg = "QUASE" if absf(float(g.pw) - float(g.zc)) < 0.15 else "ERROU"
				if g.msg == "ERROU":
					main.pvoice.minigame(false)
			g.fb = 0.6
			g.zc = rng.randf_range(0.25, 0.8)
			if int(g.hits) >= 4:
				_fish_caught()
			elif int(g.miss) >= 3:
				main.hud.banner("A LINHA ARREBENTOU!", Color(1.0, 0.4, 0.3), 1.6)
				g.ph = "ready"
				g.bob.visible = false

func _fish_caught() -> void:
	var f: Array = g.fish
	var val: int = f[1]
	main.money += val
	g.caught = int(g.caught) + 1
	g.cash = int(g.cash) + val
	if val > 0:
		main.audio.play("cash")
	main.audio.play("splash", g.bob.global_position, -6.0)
	main.hud.banner(("PEGOU UM(A) %s! +$%d" % [str(f[0]).to_upper(), val]) if val > 0 else "PESCOU UMA BOTA VELHA...", Color(0.5, 1.0, 0.7), 2.0)
	g.ph = "ready"
	g.bob.visible = false

func _rod_tip() -> Vector3:
	return (g.rod as Node3D).global_transform * Vector3(0, 0, 1.3)

func _fish_tick(dt: float) -> void:
	var pl = main.player
	var sp: Vector3 = g.spot[0]
	if Vector2(pl.global_position.x - sp.x, pl.global_position.z - sp.z).length() > 3.0 or pl.vehicle != null or pl.swimming:
		_end(false)
		return
	g.t += dt
	g.fb = maxf(0.0, float(g.get("fb", 0.0)) - dt)
	var yaw: float = g.spot[1]
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var water := Vector3(sp.x, main.world2.WATER_Y + 0.02, sp.z) + fwd * 9.5
	match g.ph:
		"ready":
			pl.body.rotation.y = yaw
		"cast":
			pl.velocity = Vector3.ZERO
			g.bob.visible = true
			var k := clampf(g.t / 0.8, 0.0, 1.0)
			var tip := _rod_tip()
			var p := tip.lerp(water, k)
			p.y += sin(k * PI) * 2.0
			g.bob.global_position = p
			if k >= 1.0:
				main.audio.play("splash", water, -12.0)
				g.ph = "wait"
				g.t = 0.0
				g.wt = rng.randf_range(3.0, 9.0)
		"wait":
			pl.velocity = Vector3.ZERO
			g.bob.global_position = water + Vector3(0, sin(g.t * 2.0) * 0.03, 0)
			if g.t > float(g.wt):
				g.ph = "bite"
				g.t = 0.0
				main.audio.play("splash", water, -10.0)
		"bite":
			pl.velocity = Vector3.ZERO
			g.bob.global_position = water + Vector3(0, -0.12 - absf(sin(g.t * 18.0)) * 0.1, 0)
			if g.t > 1.0:
				main.hud.banner("ESCAPOU...", Color(1, 1, 1), 1.0)
				g.ph = "wait"
				g.t = 0.0
				g.wt = rng.randf_range(2.0, 6.0)
		"reel":
			pl.velocity = Vector3.ZERO
			var f: Array = g.fish
			g.pw = _osc(g.t, float(f[3]))
			var pull := float(g.hits) / 4.0
			g.bob.global_position = water.lerp(Vector3(sp.x, water.y, sp.z) + fwd * 2.0, pull) + Vector3(sin(g.t * 9.0) * 0.15, -0.05, 0)
	# linha da ponta da vara até a boia
	var im: ImmediateMesh = g.line.mesh
	im.clear_surfaces()
	if g.bob.visible:
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		im.surface_add_vertex(_rod_tip())
		im.surface_add_vertex(g.bob.global_position)
		im.surface_end()

func _fish_end() -> void:
	for k in ["rod", "line", "bob"]:
		if is_instance_valid(g.get(k)):
			g[k].queue_free()
	if int(g.get("caught", 0)) > 0:
		main.hud.banner("PESCA · %d peixe(s) · $%d" % [int(g.caught), int(g.cash)], Color(0.5, 1.0, 0.7), 2.0)

# ================================================================= CORRIDA DE JET SKI
const BUOYS := [Vector3(420, 0, 60), Vector3(560, 0, 160), Vector3(700, 0, 60), Vector3(660, 0, -120), Vector3(520, 0, -180), Vector3(420, 0, -60)]
const LAPS := 2
const NPC_NAMES := ["Tubarão", "Marquinho", "Dona Rita"]

func _boat_start() -> void:
	if not _pay(100):
		return
	game = "boat"
	var sx: float = main.world2.SHORE_X
	var buoys: Array = []
	var marks: Array = []
	for i in BUOYS.size():
		var b: Vector3 = BUOYS[i]
		b.y = main.world2.WATER_Y
		buoys.append(b)
		var mk := Node3D.new()
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.6
		cm.bottom_radius = 1.0
		cm.height = 2.4
		cm.radial_segments = 10
		mi.mesh = cm
		mi.material_override = M.emissive(Color(1.0, 0.45, 0.05), 1.2)
		mk.add_child(mi)
		var lb := Label3D.new()
		lb.text = str(i + 1)
		lb.font_size = 96
		lb.pixel_size = 0.02
		lb.outline_size = 14
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.position.y = 3.2
		mk.add_child(lb)
		mk.add_to_group("tmp")
		main.add_child(mk)
		mk.global_position = b + Vector3(0, 0.6, 0)
		marks.append(mk)
	g = {"buoys": buoys, "marks": marks, "racers": [], "t": 0.0, "go": false, "total": BUOYS.size() * LAPS + 1, "finished": 0, "done_t": -1.0}
	var cols := [Color(0.95, 0.8, 0.1), Color(0.9, 0.15, 0.2), Color(0.2, 0.85, 0.3), Color(0.6, 0.3, 0.95)]
	var pl = main.player
	for i in 4:
		var pos := Vector3(sx + 82.0, main.world2.WATER_Y - 0.5, 28.0 + i * 7.0)
		var b = main._spawn_arcade("jetski", pos, PI * 0.5, cols[i])
		b.yaw = PI * 0.5
		b.set_meta("race", true)
		b.set_meta("job", true)
		g.racers.append({"boat": b, "cp": 0, "name": "VOCÊ" if i == 0 else NPC_NAMES[i - 1], "fin": -1.0, "start": pos})
		if i > 0:
			b.ai_path = buoys
			b.ai_i = 0
			b.set_meta("race_thr", 0.0)
			b.set_meta("vmax_k", rng.randf_range(0.82, 0.92))
			var dh := Humanoid.new()
			dh.build(Color.from_hsv(rng.randf(), 0.5, 0.8), Color(0.1, 0.12, 0.2), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05))
			dh.sitting = true
			dh.scale = Vector3.ONE * 0.85
			dh.position = Vector3(b.seat.x, b.seat.y + 0.07 - 0.98 * 0.85, b.seat.z)
			b.model_root.add_child(dh)
			dh.animate(0, 0)
			b.npc_drv = dh
	var mine = g.racers[0].boat
	pl.global_position = mine.global_position + Vector3(0, 1.0, 0)
	main.finish_enter(mine)
	main.hud.banner("3", Color(1, 1, 1), 0.9)

func _boat_tick(dt: float) -> void:
	g.t += dt
	var pl = main.player
	var mine = g.racers[0].boat
	if not is_instance_valid(mine) or mine.get("dead") or pl.vehicle != mine:
		main.hud.banner("CORRIDA ABANDONADA", Color(1.0, 0.4, 0.3), 2.0)
		_end(false)
		return
	if not g.go:
		for r in g.racers:
			if is_instance_valid(r.boat):
				r.boat.v = 0.0
				r.boat.global_position = Vector3(r.start.x, r.boat.global_position.y, r.start.z)
				r.boat.yaw = PI * 0.5
		var n := 3 - int(g.t)
		if int(g.t - dt) != int(g.t) and n > 0:
			main.hud.banner(str(n), Color(1, 1, 1), 0.9)
		if g.t >= 3.0:
			g.go = true
			g.t = 0.0
			main.hud.banner("VAI!", Color(0.3, 1.0, 0.4), 1.0)
			for i in range(1, g.racers.size()):
				g.racers[i].boat.set_meta("race_thr", 1.0)
		return
	var nb: int = g.buoys.size()
	for i in g.racers.size():
		var r: Dictionary = g.racers[i]
		var b = r.boat
		if not is_instance_valid(b) or float(r.fin) >= 0.0:
			continue
		var tgt: Vector3 = g.buoys[int(r.cp) % nb]
		var d := Vector2(b.global_position.x - tgt.x, b.global_position.z - tgt.z).length()
		if d < (14.0 if i == 0 else 24.0):
			r.cp = int(r.cp) + 1
			if i > 0:
				b.ai_i = int(r.cp) % nb
			if i == 0:
				main.audio.play("click", b.global_position, -4.0)
			if int(r.cp) >= int(g.total):
				r.fin = g.t
				g.finished = int(g.finished) + 1
				r.place = int(g.finished)
				if i > 0:
					b.set_meta("race_thr", 0.0)
				else:
					var prize: int = [600, 250, 100, 0][int(r.place) - 1]
					main.money += prize
					if prize > 0:
						main.audio.play("cash")
					main.hud.banner("%dº LUGAR · %s · +$%d" % [int(r.place), _tstr(g.t), prize], Color(1.0, 0.85, 0.2), 3.5)
					g.done_t = 0.0
	# boia da vez pisca maior
	for k in g.marks.size():
		var mk: Node3D = g.marks[k]
		var nx: bool = int(g.racers[0].cp) % nb == k
		mk.scale = Vector3.ONE * (1.0 + (0.4 + 0.25 * sin(g.t * 8.0) if nx else 0.0))
	if float(g.done_t) >= 0.0:
		g.done_t = float(g.done_t) + dt
		if g.done_t > 4.0:
			_end(false)
	elif g.t > 300.0:
		main.hud.banner("TEMPO ESGOTADO", Color(1.0, 0.4, 0.3), 2.0)
		_end(false)

func _tstr(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]

func _boat_pos() -> int:
	# posição do jogador: mais boias passadas e menor distância até a próxima
	var me: Dictionary = g.racers[0]
	if float(me.fin) >= 0.0:
		return int(me.place)
	var nb: int = g.buoys.size()
	var pos := 1
	var md := (me.boat.global_position as Vector3).distance_to(g.buoys[int(me.cp) % nb])
	for i in range(1, g.racers.size()):
		var r: Dictionary = g.racers[i]
		if not is_instance_valid(r.boat):
			continue
		if float(r.fin) >= 0.0 or int(r.cp) > int(me.cp) or (int(r.cp) == int(me.cp) and (r.boat.global_position as Vector3).distance_to(g.buoys[int(r.cp) % nb]) < md):
			pos += 1
	return pos

func _boat_end(_pay: bool) -> void:
	for mk in g.get("marks", []):
		if is_instance_valid(mk):
			mk.queue_free()
	for i in range(1, g.get("racers", []).size()):
		var b = g.racers[i].boat
		if is_instance_valid(b):
			main.cars.erase(b)
			b.queue_free()

# ================================================================= desenho
func _draw() -> void:
	match game:
		"bowl":
			if g.ph in ["aim", "power"]:
				PL.timing_bar(_cv, float(g.pw), float(g.zc), 0.12 if g.ph == "aim" else 0.14, ("MIRA" if g.ph == "aim" else "FORÇA") + " · frame %d/5 · bola %d · pontos %d" % [int(g.frame) + 1, int(g.ball) + 1, int(g.score)])
			_bowl_card()
		"pen":
			_pen_draw()
		"fish":
			if g.ph == "reel":
				var f: Array = g.fish
				PL.timing_bar(_cv, float(g.pw), float(g.zc), 0.15, "PUXANDO · %d/4 · erros %d/3" % [int(g.hits), int(g.miss)], str(g.msg) if float(g.fb) > 0.0 else "")
			elif g.ph == "bite":
				_cv.draw_string(ThemeDB.fallback_font, Vector2(0, _cv.size.y * 0.62), "PUXA!", HORIZONTAL_ALIGNMENT_CENTER, _cv.size.x, 64, Color(1.0, 0.85, 0.2))
		"boat":
			var s := _cv.size
			var f := ThemeDB.fallback_font
			var me: Dictionary = g.racers[0]
			var lap: int = mini(LAPS, int(me.cp) / g.buoys.size() + 1)
			var txt := "VOLTA %d/%d · BOIA %d · %dº LUGAR · %s" % [lap, LAPS, int(me.cp) % g.buoys.size() + 1, _boat_pos(), _tstr(g.t if g.go else 0.0)]
			_cv.draw_rect(Rect2(s.x * 0.5 - 300, 108, 600, 42), Color(0, 0, 0, 0.55))
			_cv.draw_string(f, Vector2(s.x * 0.5 - 300, 138), txt, HORIZONTAL_ALIGNMENT_CENTER, 600, 24, Color(1, 1, 1))

func _bowl_card() -> void:
	var f := ThemeDB.fallback_font
	var x := _cv.size.x * 0.5 - 250.0
	var y := 108.0
	_cv.draw_rect(Rect2(x, y, 500, 56), Color(0, 0, 0, 0.6))
	for i in 5:
		var r := Rect2(x + 6 + i * 82, y + 6, 78, 44)
		_cv.draw_rect(r, Color(1, 1, 1, 0.25), false, 2.0)
		if i < g.frames.size():
			var fr: Array = g.frames[i]
			var t := "X" if int(fr[0]) == 10 else (str(fr[0]) + " " + ("/" if int(fr[0]) + int(fr[1]) == 10 else str(fr[1])))
			_cv.draw_string(f, r.position + Vector2(0, 32), t, HORIZONTAL_ALIGNMENT_CENTER, 78, 24, Color(1, 1, 1))
	_cv.draw_string(f, Vector2(x + 420, y + 38), str(int(g.score)), HORIZONTAL_ALIGNMENT_CENTER, 76, 30, Color(1.0, 0.85, 0.3))

## mira do pênalti: um gol desenhado com o marcador correndo (primeiro de lado, depois de altura)
func _pen_draw() -> void:
	var s := _cv.size
	var f := ThemeDB.fallback_font
	var title := "%s · %d/5 · %s %d" % ["GOLEIRO" if g.keeper else "BATEDOR", mini(int(g.kick) + 1, 5), "defesas" if g.keeper else "gols", int(g.score)]
	_cv.draw_rect(Rect2(s.x * 0.5 - 250, 108, 500, 40), Color(0, 0, 0, 0.55))
	_cv.draw_string(f, Vector2(s.x * 0.5 - 250, 137), title, HORIZONTAL_ALIGNMENT_CENTER, 500, 24, Color(1, 1, 1))
	if g.keeper:
		if g.ph == "wait":
			_cv.draw_string(f, Vector2(0, s.y * 0.6), "pule na hora do chute!", HORIZONTAL_ALIGNMENT_CENTER, s.x, 26, Color(1, 1, 1, 0.8))
		return
	if g.ph not in ["ax", "ay"]:
		return
	var gw := 360.0
	var gh := gw * 2.2 / 6.0
	var o := Vector2(s.x * 0.5 - gw * 0.5, s.y * 0.66)
	var ext := (3.0 + 0.9) / 3.0
	_cv.draw_rect(Rect2(o - Vector2(gw * (ext - 1.0) * 0.5, gh * 0.35), Vector2(gw * ext, gh * 1.35)), Color(0, 0, 0, 0.45))
	_cv.draw_rect(Rect2(o, Vector2(gw, gh)), Color(1, 1, 1, 0.12))
	_cv.draw_line(o + Vector2(0, gh), o, Color(1, 1, 1), 5)
	_cv.draw_line(o, o + Vector2(gw, 0), Color(1, 1, 1), 5)
	_cv.draw_line(o + Vector2(gw, 0), o + Vector2(gw, gh), Color(1, 1, 1), 5)
	var ux: float = g.pw if g.ph == "ax" else g.ux
	var mx: float = o.x + gw * 0.5 + (ux - 0.5) * gw * ext
	if g.ph == "ax":
		_cv.draw_rect(Rect2(mx - 3, o.y - gh * 0.3, 6, gh * 1.3), Color(1.0, 0.85, 0.2))
	else:
		var my: float = o.y + gh - float(g.pw) * gh * 1.35
		_cv.draw_rect(Rect2(mx - 3, o.y - gh * 0.3, 6, gh * 1.3), Color(1.0, 0.85, 0.2, 0.4))
		_cv.draw_circle(Vector2(mx, my), 12, Color(1.0, 0.85, 0.2))
	_cv.draw_string(f, Vector2(o.x, o.y + gh + 34), "toque para escolher o %s" % ("canto" if g.ph == "ax" else "altura"), HORIZONTAL_ALIGNMENT_CENTER, gw, 22, Color(1, 1, 1))
