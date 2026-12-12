extends Node
## Lote 29b — lugares novos:
##  · POSTO: bombas com vida (tiro/explosão) → explodem em cadeia e pegam fogo; loja de conveniência
##    assaltável (tipo "gas" em city.shops, mesmo fluxo da loja 24h). Tudo volta ao reiniciar o mundo.
##  · ACADEMIA: TREINAR ($10, meia hora de jogo) em esteira (fôlego = corrida mais rápida), saco de
##    pancada e halteres (força = soco mais forte). Força/fôlego 0–100 no save.
##  · QUADRA: ARREMESSO ($10, 5 bolas): barra de força que vai e volta; a bola sai com física de
##    verdade (bate no aro/tabela) e vale quando atravessa o aro descendo. $20 por cesta, 5/5 +$100.
##  · TREM elevado: 3 estações com elevador; EMBARCAR ($5) com o trem parado, viaja vendo de fora e
##    DESCER na próxima parada.

const Ped := preload("res://scripts/ped.gd")
const FX := preload("res://scripts/fx.gd")

var main: Node3D
var rng := RandomNumberGenerator.new()
# ---- academia
var strength := 0.0
var stamina := 0.0
var train := {}           # treino em andamento {kind, t, st}
# ---- posto
var pumps: Array = []     # {node, pos, hp, dead, boom_t}
# ---- quadra
var bb := {}              # jogo de basquete {balls, made, ball, t, phase, pw}
var _bar: Control
# ---- trem
var train_node: Node3D
var tr_x := 0.0
var tr_v := 0.0
var tr_dir := 1.0
var tr_stop := 0.0
var tr_at := -1            # estação onde está parado (-1 = andando)
var tr_next := 1
var riding := false
var _cars: Array = []

func setup(m: Node3D) -> void:
	main = m
	rng.randomize()
	for p in main.city.gas.get("pumps", []):
		pumps.append({"node": p.node, "pos": p.pos, "hp": 60.0, "dead": false, "boom_t": -1.0})
	_build_train()
	_build_elevators()
	_build_ride_ui()
	_bar = Control.new()
	_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	main.hud.add_child(_bar)
	apply_stats()

# ---------------------------------------------------------------- save
func to_dict() -> Dictionary:
	return {"str": strength, "sta": stamina}

func from_dict(d: Dictionary) -> void:
	strength = clampf(float(d.get("str", 0.0)), 0.0, 100.0)
	stamina = clampf(float(d.get("sta", 0.0)), 0.0, 100.0)
	apply_stats()

func apply_stats() -> void:
	main.player.run_speed = 6.5 * (1.0 + stamina / 100.0 * 0.35)     # esteira: até +35% na corrida (Lote 38)

func punch_mult() -> float:
	return 1.0 + strength / 100.0 * 0.7

func busy() -> bool:
	if main.get("minis") and main.minis.busy():
		return true
	return not train.is_empty() or riding or (not bb.is_empty() and bb.phase != "done")

## minijogo em andamento (HUD só com ação e sair): academia, basquete, boliche, pênalti, pesca
func in_minigame() -> bool:
	if not train.is_empty() or (not bb.is_empty() and bb.phase != "done"):
		return true
	return main.get("minis") != null and main.minis.game in ["bowl", "pen", "fish"]

## botão SAIR do minijogo: termina sem cobrar de novo (basquete paga as cestas já feitas)
func quit_minigame() -> void:
	if not train.is_empty():
		_end_train(false)
	if not bb.is_empty():
		_end_bb(true)
	if main.get("minis") != null and main.minis.game in ["bowl", "pen", "fish"]:
		main.minis._end(false)

## mundo reiniciado (morte/prisão): bombas novas, sem jogo de basquete, fora do trem
func reset() -> void:
	for p in pumps:
		p.hp = 60.0
		p.dead = false
		p.boom_t = -1.0
		if is_instance_valid(p.node):
			p.node.visible = true
			for c in p.node.get_children():
				if c is CollisionShape3D:
					c.disabled = false
	_end_bb(false)
	_end_train(false)
	if riding:
		_get_off(0)

# ---------------------------------------------------------------- ações
func action_at(p: Vector3) -> String:
	if main.get("minis") and not riding and train.is_empty() and bb.is_empty():
		var ma: String = main.minis.action_at(p)
		if ma != "" or main.minis.game != "":
			return ma
	if riding:
		return "rail_off" if tr_at >= 0 else ""
	if not train.is_empty():
		return "gym_hit" if int(train.get("rep", 0)) < GYM_REPS else ""
	if not bb.is_empty():
		return "bb_shoot" if bb.phase == "aim" else ""
	var sp: Dictionary = main.city.sports
	if not sp.is_empty():
		for st in sp.stations:
			if p.distance_to(st.pos) < 1.2:
				return "gym"
		if p.distance_to(sp.spot) < 1.6:
			return "bb_start"
	var rl: Dictionary = main.city.rail
	if not rl.is_empty():
		var ea := _elev_action(p)
		if ea != "":
			return ea
		for i in rl.stations.size():
			var s: Dictionary = rl.stations[i]
			if tr_at == i and absf(p.y - s.board.y) < 1.5 and Vector2(p.x - s.board.x, p.z - s.board.z).length() < 14.0:
				return "rail_on"
	return ""

func label(act: String) -> String:
	if act.begins_with("mg_"):
		return main.minis.label(act)
	return {"gym": "TREINAR $10", "gym_hit": "AGORA!", "bb_start": "ARREMESSAR", "bb_shoot": "ARREMESSAR", "elev_up": "SUBIR", "elev_down": "DESCER", "elev_call": "CHAMAR ELEVADOR", "rail_on": "EMBARCAR $5", "rail_off": "DESCER"}.get(act, "")

func hint(act: String) -> String:
	if act.begins_with("mg_"):
		return main.minis.hint(act)
	match act:
		"gym":
			var st = _station(main.player.global_position)
			if st != null and st.kind == "tread":
				return "Esteira · fôlego %d/100 (corre mais rápido)" % int(stamina)
			return "%s · força %d/100 (soco mais forte)" % ["Saco de pancada" if st != null and st.kind == "bag" else "Halteres", int(strength)]
		"gym_hit": return "Toque quando o marcador passar no verde (%d/%d)" % [int(train.get("rep", 0)) + 1, GYM_REPS]
		"bb_start": return "Quadra · 5 arremessos grátis, $20 por cesta (5 de 5 = +$100)"
		"bb_shoot": return "Toque quando a barra estiver no verde"
		"elev_up", "elev_down": return ("Elevador do shopping" if _mall_elev() else "Elevador da estação") + " · aperte o botão"
		"elev_call": return "Elevador do shopping · ou use a escada rolante" if _mall_elev() else "Elevador da estação · ou suba pela escada"
		"rail_on": return "Trem parado na estação · passagem $5"
		"rail_off": return "Trem parado: desça nesta estação"
	return ""

func do_action(act: String) -> void:
	if act.begins_with("mg_"):
		main.minis.do_action(act)
		return
	match act:
		"gym": _start_train()
		"gym_hit": gym_hit()
		"bb_start": _start_bb()
		"bb_shoot": _shoot_ball()
		"elev_up", "elev_down", "elev_call":
			_elev_press(main.player.global_position)
		"rail_on": _get_on()
		"rail_off": _get_off(tr_at)

func _station(p: Vector3):
	for st in main.city.sports.get("stations", []):
		if p.distance_to(st.pos) < 1.4:
			return st
	return null

func _nearest_station(p: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var bd := 1e9
	for s in main.city.rail.stations:
		var d: float = minf(p.distance_to(s.ground), p.distance_to(s.plat))
		if d < bd:
			bd = d
			best = s
	return best

# ---------------------------------------------------------------- academia
func _start_train() -> void:
	var st = _station(main.player.global_position)
	if st == null:
		return
	if main.money < 10:
		main._msg("Treino custa $10", true)
		return
	main.money -= 10
	main.audio.play("cash")
	train = {"kind": st.kind, "t": 0.0, "st": st, "hit": 0.0, "rep": 0, "good": 0.0, "zc": rng.randf_range(0.3, 0.75), "ph": 0.0, "pw": 0.0}
	var pl = main.player
	pl.global_position = st.pos
	pl.velocity = Vector3.ZERO
	pl.body.rotation.y = st.yaw
	pl.body.hide_gun = true
	if st.kind == "curl":
		pl.body.arm_pose = "curl"

## Lote 35: cada aparelho é um minijogo de timing (igual ao basquete): 8 repetições, toque em AGORA!
## quando o marcador passa na faixa verde (que muda de lugar a cada repetição). O ganho depende dos acertos.
const GYM := {"tread": [4.2, 0.17], "bag": [3.7, 0.15], "curl": [3.1, 0.13]}   # velocidade, largura da faixa
const GYM_REPS := 8

func _train_tick(dt: float) -> void:
	var pl = main.player
	train.t += dt
	pl.velocity = Vector3.ZERO
	pl.global_position = Vector3(train.st.pos.x, pl.global_position.y, train.st.pos.z)
	pl.body.rotation.y = train.st.yaw
	if main.combat.dead or main.wanted > 0:
		_end_train(false)
		return
	var g: Array = GYM[train.kind]
	train.ph = float(train.get("ph", 0.0)) + dt * float(g[0]) * (1.0 + float(train.get("rep", 0)) * 0.06)
	train.pw = 0.5 - 0.5 * cos(train.ph)
	train.fb = maxf(0.0, float(train.get("fb", 0.0)) - dt)
	_bar.queue_redraw()
	# animação: só se mexe quando acerta (a esteira acelera, o saco apanha, o halter sobe)
	train.anim = maxf(0.0, float(train.get("anim", 0.0)) - dt)
	match train.kind:
		"tread":
			pl.force_anim = 5.5 if train.anim > 0.0 else 2.2
		"bag":
			if train.anim > 0.0:
				train.hit -= dt
				if train.hit <= 0.0:
					train.hit = 0.3
					pl.body.punch_t = 0.3
					pl.body.punch_kind = int(train.t / 0.3) % 2
	if int(train.get("rep", 0)) >= GYM_REPS and train.fb <= 0.0:
		_end_train(true)

func gym_hit() -> void:
	if train.is_empty() or int(train.get("rep", 0)) >= GYM_REPS:
		return
	var g: Array = GYM[train.kind]
	var zc: float = train.get("zc", 0.6)
	var ok: bool = absf(float(train.pw) - zc) < float(g[1]) * 0.5
	var near: bool = absf(float(train.pw) - zc) < float(g[1])
	train.rep = int(train.get("rep", 0)) + 1
	var pl = main.player
	if ok:
		train.good = float(train.get("good", 0.0)) + 1.0
		train.anim = 0.9
		train.hit = 0.0
		train.msg = "PERFEITO!"
		main.pvoice.minigame(true)
		main.audio.play("punch" if train.kind == "bag" else "step_road", pl.global_position, -2.0)
	elif near:
		train.good = float(train.get("good", 0.0)) + 0.5
		train.anim = 0.45
		train.msg = "QUASE"
	else:
		train.msg = "ERROU"
		main.pvoice.minigame(false)
		main.audio.play("click", pl.global_position, -6.0)
	if train.kind == "curl" and train.anim > 0.0:
		pl.body.arm_pose = "curl"
		pl.body.pose_t = 0.0
	train.fb = 0.55 if int(train.rep) < GYM_REPS else 1.0
	train.zc = rng.randf_range(0.25, 0.8)

func _end_train(done: bool) -> void:
	if train.is_empty():
		return
	var pl = main.player
	var k: String = train.kind
	var good: float = float(train.get("good", 0.0))
	pl.force_anim = 0.0
	pl.body.arm_pose = ""
	pl.body.hide_gun = false
	train = {}
	_bar.queue_redraw()
	if not done:
		return
	main.tod = fmod(main.tod + 0.5, 24.0)
	var gain := snappedf(good * 0.6, 0.1)
	if k == "tread":
		stamina = minf(100.0, stamina + gain)
		main.hud.banner("%d/%d · FÔLEGO %d/100" % [int(good), GYM_REPS, int(stamina)], Color(0.4, 0.9, 1.0), 2.2)
	else:
		strength = minf(100.0, strength + gain)
		main.hud.banner("%d/%d · FORÇA %d/100" % [int(good), GYM_REPS, int(strength)], Color(1.0, 0.6, 0.2), 2.2)
	apply_stats()
	main.hp = minf(100.0, main.hp + 5.0)

# ---------------------------------------------------------------- posto: bombas explodem
func hit_pump(node, dmg: float) -> void:
	for p in pumps:
		if p.node == node and not p.dead:
			p.hp -= dmg
			if p.hp <= 0.0 and p.boom_t < 0.0:
				p.boom_t = 0.05
			return

func on_explosion(pos: Vector3, radius: float) -> void:
	for p in pumps:
		if not p.dead and p.boom_t < 0.0 and (p.pos as Vector3).distance_to(pos) < radius + 1.5:
			p.boom_t = rng.randf_range(0.2, 0.6)

var _pc_t := 0.0
## carro batendo na bomba também estoura (10×/s; só carros andando perto do posto)
func _pump_cars(dt: float) -> void:
	_pc_t -= dt
	if _pc_t > 0.0 or pumps.is_empty():
		return
	_pc_t = 0.1
	var gc: Vector3 = main.city.gas.get("canopy", Vector3.INF)
	for c in main.cars:
		if not is_instance_valid(c) or not (c is VehicleBody3D):
			continue
		var cpos: Vector3 = c.global_position
		if absf(cpos.x - gc.x) > 18.0 or absf(cpos.z - gc.z) > 14.0:
			continue
		var spd: float = c.linear_velocity.length()
		if spd < 4.0:
			continue
		var reach: float = maxf(c.body_size.x, c.body_size.z) * 0.5 + 0.5
		for p in pumps:
			if not p.dead and p.boom_t < 0.0 and Vector2(cpos.x - p.pos.x, cpos.z - p.pos.z).length() < reach:
				p.hp -= spd * 9.0
				if p.hp <= 0.0:
					p.boom_t = 0.15
				if c.has_method("take_damage"):
					c.take_damage(spd * 1.5)

func _pumps_tick(dt: float) -> void:
	_pump_cars(dt)
	for p in pumps:
		if p.boom_t >= 0.0 and not p.dead:
			p.boom_t -= dt
			if p.boom_t <= 0.0:
				p.dead = true
				p.boom_t = -1.0
				if is_instance_valid(p.node):
					p.node.visible = false
					for c in p.node.get_children():
						if c is CollisionShape3D:
							c.disabled = true
				var at: Vector3 = p.pos + Vector3(0, 1.0, 0)
				main.explode_at(at, 9.0, 320.0)
				# fogo na base por ~25 s
				var holder := Node3D.new()
				main.add_child(holder)
				holder.global_position = p.pos + Vector3(0, 0.3, 0)
				FX.tmp(holder)
				FX.fire_emitter(holder, Vector3.ZERO)
				main.get_tree().create_timer(25.0).timeout.connect(func(): if is_instance_valid(holder): holder.queue_free())
				# bombas vizinhas vão junto (em cadeia)
				for q in pumps:
					if not q.dead and q.boom_t < 0.0 and (q.pos as Vector3).distance_to(p.pos) < 11.0:
						q.boom_t = rng.randf_range(0.5, 1.3)

# ---------------------------------------------------------------- quadra de basquete
func _start_bb() -> void:
	var sp: Dictionary = main.city.sports
	main.player.global_position = sp.spot
	main.player.velocity = Vector3.ZERO
	bb = {"balls": 5, "made": 0, "ball": null, "t": 0.0, "phase": "aim", "pw": 0.0, "prev_y": 0.0, "scored": false}
	main.player.body.hide_gun = true
	_face_hoop()

func _face_hoop() -> void:
	var sp: Dictionary = main.city.sports
	var to: Vector3 = sp.hoop - main.player.global_position
	main.player.body.rotation.y = atan2(to.x, to.z)
	main.cam_yaw = atan2(to.x, to.z) + PI
	main.cam_pitch = 0.05

func _shoot_ball() -> void:
	if bb.is_empty() or bb.phase != "aim":
		return
	var sp: Dictionary = main.city.sports
	var pl = main.player
	var pw: float = bb.pw
	var from: Vector3 = pl.global_position + Vector3(0, 2.1, 0) + (sp.hoop - pl.global_position).normalized() * Vector3(1, 0, 1) * 0.35
	var to: Vector3 = sp.hoop
	var flat := Vector3(to.x - from.x, 0, to.z - from.z)
	var d := flat.length()
	var dy := to.y - from.y
	var th := deg_to_rad(52.0)
	var g := 9.8
	var v := sqrt(g * d * d / (2.0 * cos(th) * cos(th) * maxf(0.1, d * tan(th) - dy)))
	# força errada = curto/longo; um pouco de desvio lateral
	var err := pw - 0.62
	v *= 1.0 + err * 0.32
	var side := Vector3(-flat.z, 0, flat.x).normalized() * err * rng.randf_range(-0.5, 0.5)
	var dir := (flat.normalized() * cos(th) + Vector3.UP * sin(th)).normalized()
	var ball := RigidBody3D.new()
	ball.collision_layer = 4
	ball.collision_mask = 1
	ball.mass = 0.6
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.62
	pm.friction = 0.6
	ball.physics_material_override = pm
	ball.continuous_cd = true
	# sem amortecimento do projeto (a bola ficava curta)
	ball.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.linear_damp = 0.0
	ball.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.angular_damp = 0.0
	var cs := CollisionShape3D.new()
	var ss := SphereShape3D.new()
	ss.radius = 0.12
	cs.shape = ss
	ball.add_child(cs)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	sm.radial_segments = 10
	sm.rings = 5
	mi.mesh = sm
	mi.material_override = M_ball()
	ball.add_child(mi)
	ball.add_to_group("tmp")
	main.add_child(ball)
	ball.global_position = from
	ball.linear_velocity = dir * v + side
	ball.angular_velocity = Vector3(-6, 0, 0)
	bb.ball = ball
	bb.phase = "fly"
	bb.t = 0.0
	bb.prev_y = from.y
	bb.scored = false
	pl.body.arm_pose = "cheer"
	pl.body.pose_t = 0.0
	main.audio.play("swoosh", from, -4.0)

static var _ball_mat: StandardMaterial3D
static func M_ball() -> StandardMaterial3D:
	if _ball_mat == null:
		_ball_mat = StandardMaterial3D.new()
		_ball_mat.albedo_color = Color(0.9, 0.42, 0.1)
		_ball_mat.roughness = 0.8
	return _ball_mat

func _bb_tick(dt: float) -> void:
	var sp: Dictionary = main.city.sports
	var pl = main.player
	pl.velocity = Vector3.ZERO
	if pl.global_position.distance_to(sp.spot) > 3.0 or main.combat.dead or main.wanted > 0:
		_end_bb(false)
		return
	if bb.phase == "aim":
		bb.t += dt
		bb.pw = 0.5 - 0.5 * cos(bb.t * 3.4)         # vai e volta (0..1)
		_bar.queue_redraw()
		return
	if bb.phase == "fly":
		bb.t += dt
		var ball = bb.ball
		if is_instance_valid(ball):
			var y: float = ball.global_position.y
			var hz: Vector3 = sp.hoop
			# cesta: atravessa o plano do aro descendo, perto do centro
			if not bb.scored and bb.prev_y >= hz.y and y < hz.y and Vector2(ball.global_position.x - hz.x, ball.global_position.z - hz.z).length() < 0.2:
				bb.scored = true
				bb.made += 1
				main.audio.play("cash", hz, -2.0)
				main.hud.banner("CESTA! (%d)" % bb.made, Color(1.0, 0.7, 0.2), 1.2)
				main.pvoice.minigame(true)
			bb.prev_y = y
			bb.mind = minf(bb.get("mind", 99.0), ball.global_position.distance_to(hz))
		if bb.t > 3.2:
			if not bb.scored:
				main.pvoice.minigame(false)
			bb.mind = 99.0
			if is_instance_valid(ball):
				ball.queue_free()
			bb.ball = null
			bb.balls -= 1
			pl.body.arm_pose = ""
			if bb.balls <= 0:
				_end_bb(true)
			else:
				bb.phase = "aim"
				bb.t = 0.0
				_face_hoop()

func _end_bb(pay: bool) -> void:
	if bb.is_empty():
		return
	if pay:
		var prize: int = int(bb.made) * 20 + (100 if bb.made >= 5 else 0)
		main.money += prize
		if prize > 0:
			main.audio.play("cash")
		main.hud.banner("%d DE 5 · +$%d" % [int(bb.made), prize], Color(1.0, 0.75, 0.2), 2.5)
	if bb.get("ball") != null and is_instance_valid(bb.ball):
		bb.ball.queue_free()
	main.player.body.arm_pose = ""
	main.player.body.hide_gun = false
	bb = {}
	_bar.queue_redraw()

func _draw_bar() -> void:
	if not train.is_empty():
		var g: Array = GYM[train.kind]
		var ttl := "ESTEIRA" if train.kind == "tread" else ("SACO DE PANCADA" if train.kind == "bag" else "HALTERES")
		timing_bar(_bar, float(train.pw), float(train.get("zc", 0.6)), float(g[1]), "%s · %d/%d · acertos: %s" % [ttl, mini(int(train.rep) + 1, GYM_REPS), GYM_REPS, str(snappedf(float(train.get("good", 0.0)), 0.5))], str(train.get("msg", "")) if float(train.get("fb", 0.0)) > 0.0 else "")
		return
	if bb.is_empty() or bb.phase != "aim":
		return
	var s := _bar.size
	var w := 360.0
	var r := Rect2(s.x * 0.5 - w * 0.5, s.y * 0.72, w, 26)
	_bar.draw_rect(r.grow(3), Color(0, 0, 0, 0.7))
	_bar.draw_rect(r, Color(0.25, 0.25, 0.28))
	var gz := Rect2(r.position.x + w * (0.62 - 0.07), r.position.y, w * 0.14, r.size.y)
	_bar.draw_rect(Rect2(r.position.x + w * (0.62 - 0.16), r.position.y, w * 0.32, r.size.y), Color(0.9, 0.75, 0.2, 0.6))
	_bar.draw_rect(gz, Color(0.2, 0.85, 0.3))
	var mx: float = r.position.x + w * float(bb.pw)
	_bar.draw_rect(Rect2(mx - 3, r.position.y - 6, 6, r.size.y + 12), Color(1, 1, 1))
	_bar.draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.position.y - 12), "FORÇA · bolas: %d · cestas: %d" % [int(bb.balls), int(bb.made)], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1))

## barra de timing genérica (academia e minijogos): marcador em pw (0..1), faixa verde em zc com largura zw
static func timing_bar(cv: Control, pw: float, zc: float, zw: float, title: String, fb := "", y_frac := 0.72) -> void:
	var s := cv.size
	var w := 380.0
	var r := Rect2(s.x * 0.5 - w * 0.5, s.y * y_frac, w, 26)
	cv.draw_rect(r.grow(3), Color(0, 0, 0, 0.7))
	cv.draw_rect(r, Color(0.25, 0.25, 0.28))
	cv.draw_rect(Rect2(r.position.x + w * (zc - zw), r.position.y, w * zw * 2.0, r.size.y), Color(0.9, 0.75, 0.2, 0.6))
	cv.draw_rect(Rect2(r.position.x + w * (zc - zw * 0.5), r.position.y, w * zw, r.size.y), Color(0.2, 0.85, 0.3))
	var mx: float = r.position.x + w * clampf(pw, 0.0, 1.0)
	cv.draw_rect(Rect2(mx - 3, r.position.y - 6, 6, r.size.y + 12), Color(1, 1, 1))
	cv.draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.position.y - 12), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1))
	if fb != "":
		var col := Color(0.3, 1.0, 0.4) if fb.begins_with("PERF") or fb.begins_with("GOL") or fb.begins_with("DEF") else (Color(1.0, 0.85, 0.3) if fb.begins_with("QUASE") else Color(1.0, 0.35, 0.3))
		cv.draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.position.y + 62), fb, HORIZONTAL_ALIGNMENT_CENTER, w, 34, col)

# ---------------------------------------------------------------- trem
const MCPU := preload("res://scripts/meshcpu.gd")
func _build_train() -> void:
	var rl: Dictionary = main.city.rail
	if rl.is_empty():
		return
	train_node = Node3D.new()
	main.add_child(train_node)
	var body := M_plain(Color(0.88, 0.9, 0.92))
	var stripe := M_plain(Color(0.1, 0.45, 0.85))
	var win := StandardMaterial3D.new()
	win.albedo_color = Color(0.15, 0.22, 0.3)
	win.metallic = 0.6
	win.roughness = 0.1
	win.emission_enabled = true
	win.emission = Color(0.9, 0.85, 0.6)
	win.emission_energy_multiplier = 0.25
	var vcm := M_plain(Color.WHITE)
	vcm.vertex_color_use_as_albedo = true
	vcm.vertex_color_is_srgb = true
	for k in 3:
		var car := AnimatableBody3D.new()
		car.sync_to_physics = false
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(3.0, 3.4, 13.4)
		cs.shape = bx
		cs.position = Vector3(0, 2.0, 0)
		car.add_child(cs)
		# (Lote 57) o vagão era ~10 malhas (10 draw calls); agora 2 superfícies: peças lisas com cor por
		# vértice (mesma cor/aspereza) + janelas (material próprio, brilho)
		var plain_parts: Array = [[Vector3(3.0, 3.0, 13.4), Vector3(0, 2.0, 0), Color(0.88, 0.9, 0.92)],
			[Vector3(3.02, 0.35, 13.42), Vector3(0, 1.0, 0), Color(0.1, 0.45, 0.85)],
			[Vector3(2.6, 0.4, 13.0), Vector3(0, 0.45, 0), Color(0.12, 0.12, 0.13)],
			[Vector3(2.8, 0.3, 13.4), Vector3(0, 3.6, 0), Color(0.7, 0.72, 0.75)]]
		for sx in [-1.0, 1.0]:
			for dk in 2:
				plain_parts.append([Vector3(0.06, 2.3, 1.3), Vector3(sx * 1.52, 1.75, -3.3 + dk * 6.6), Color(0.5, 0.55, 0.6)])
		if k == 0:
			plain_parts.append([Vector3(2.8, 2.4, 1.2), Vector3(0, 1.7, 7.2), Color(0.1, 0.45, 0.85)])
		var am := ArrayMesh.new()
		var acc: Dictionary = MCPU.acc_new()
		for pp in plain_parts:
			var a: Array = MCPU.box(pp[0])
			var cc := PackedColorArray()
			cc.resize((a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
			cc.fill(pp[2])
			a[Mesh.ARRAY_COLOR] = cc
			MCPU.acc_add(acc, a, Transform3D(Basis(), pp[1]))
		MCPU.acc_commit(acc, am)
		am.surface_set_material(0, vcm)
		var acw: Dictionary = MCPU.acc_new()
		MCPU.acc_add(acw, MCPU.box(Vector3(3.04, 1.0, 12.0)), Transform3D(Basis(), Vector3(0, 2.4, 0)))
		MCPU.acc_commit(acw, am)
		am.surface_set_material(1, win)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		car.add_child(mi)
		main.add_child(car)
		_cars.append(car)
	tr_x = rl.stations[0].s
	tr_at = 0
	tr_stop = 6.0
	tr_next = 1
	_place_train()

static func M_plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.5
	return m

## posição e direção no anel (tr_x = distância percorrida)
func _rail_pos(s: float) -> Vector3:
	var rl: Dictionary = main.city.rail
	return main.city._rail_at(rl.path, rl.cum, s)

func _place_train() -> void:
	var rl: Dictionary = main.city.rail
	for k in _cars.size():
		var s: float = tr_x - k * 13.8
		var a := _rail_pos(s - 6.0)
		var b := _rail_pos(s + 6.0)
		var mid := (a + b) * 0.5
		var fwd := (b - a)
		fwd.y = 0
		if fwd.length() < 0.01:
			continue
		var t := Transform3D(Basis.looking_at(-fwd.normalized(), Vector3.UP), mid + Vector3(0, rl.y + 0.15, 0))
		_cars[k].global_transform = t
	train_node.global_position = _rail_pos(tr_x) + Vector3(0, rl.y + 0.15, 0)

func _train_move(dt: float) -> void:
	var rl: Dictionary = main.city.rail
	if rl.is_empty() or train_node == null:
		return
	_train_sound()
	if tr_stop > 0.0:
		tr_stop -= dt
		if tr_stop <= 0.0:
			tr_at = -1
		return
	var st: Array = rl.stations
	var L: float = rl.len
	var goal: float = st[tr_next].s
	var dist: float = fposmod(goal - tr_x, L)
	# acelera até 16 m/s e freia antes da estação (v² = 2·a·d)
	var vmax := minf(16.0, sqrt(maxf(0.0, 2.0 * 1.6 * dist)) + 0.3)
	tr_v = move_toward(tr_v, vmax, 2.2 * dt)
	var step := tr_v * dt
	if step >= dist or dist < 0.3:
		tr_x = goal
		tr_v = 0.0
		tr_at = tr_next
		tr_stop = 9.0
		tr_next = (tr_next + 1) % st.size()
		if riding:
			main.hud.banner("ESTAÇÃO " + st[tr_at].name.to_upper(), Color(0.3, 0.75, 1.0), 2.0)
	else:
		tr_x = fposmod(tr_x + step, L)
	_place_train()

## Lote 54: som do trem (laço 3D preso à composição; mais alto e "de dentro" quando você está nele)
var _tsnd: AudioStreamPlayer3D
func _train_sound() -> void:
	if _tsnd == null:
		if not main.audio.sounds.has("train_loop"):
			return
		_tsnd = main.audio.attach_loop(train_node, "train_loop", -60.0, 260.0)
		if _tsnd == null:
			return
		_tsnd.unit_size = 18.0
	var k := clampf(tr_v / 16.0, 0.0, 1.0)
	var vol := linear_to_db(maxf(0.0008, 0.12 + k * 0.88)) - (2.0 if riding else 6.0)
	_tsnd.volume_db = vol
	_tsnd.pitch_scale = 0.7 + k * 0.45
	if riding:
		_tsnd.global_position = main.cam.global_position
	else:
		_tsnd.position = Vector3.ZERO

func _get_on() -> void:
	if main.money < 5:
		main._msg("Passagem do trem: $5", true)
		return
	main.money -= 5
	main.audio.play("cash")
	riding = true
	var pl = main.player
	pl.visible = false
	pl.process_mode = Node.PROCESS_MODE_DISABLED
	pl.collision_layer = 0
	pl.collision_mask = 0
	main.cine_cam = true
	main.hud.visible = false          # viagem: sem HUD, só os botões do trem

func _get_off(i: int) -> void:
	riding = false
	var pl = main.player
	var rl: Dictionary = main.city.rail
	pl.process_mode = Node.PROCESS_MODE_INHERIT
	pl.visible = true
	pl.collision_layer = 2
	pl.collision_mask = 1
	if i >= 0 and i < rl.stations.size():
		pl.global_position = rl.stations[i].board
	pl.velocity = Vector3.ZERO
	main.cine_cam = false
	main.hud.visible = true

func _ride_cam() -> void:
	var cam: Camera3D = main.cam
	var c0: Node3D = _cars[1]
	var b := c0.global_transform.basis
	var p := c0.global_position
	# atrás e do lado de fora do anel, olhando a composição
	var outv := Vector3(p.x, 0, p.z).normalized()
	cam.global_position = p - b.z * 18.0 + outv * 12.0 + Vector3(0, 7.0, 0)
	cam.look_at(p + b.z * 6.0 + Vector3(0, 2.0, 0))

# ---------------------------------------------------------------- tick
func tick(dt: float) -> void:
	_train_move(dt)
	_elev_tick(dt)
	if riding:
		main.player.global_position = train_node.global_position + Vector3(0, 1.0, 0)
		_ride_cam()
	else:
		_train_hits()
	_ride_ui_tick()
	_pumps_tick(dt)
	if not train.is_empty():
		_train_tick(dt)
	if not bb.is_empty():
		_bb_tick(dt)

func blips() -> Array:
	var out := []
	var sp: Dictionary = main.city.sports
	if not sp.is_empty():
		out.append({"pos": sp.gym_door, "col": Color(0.95, 0.75, 0.15), "icon": "gym"})
		out.append({"pos": sp.court_door, "col": Color(0.95, 0.5, 0.15), "icon": "court"})
	var rl: Dictionary = main.city.rail
	for s in rl.get("stations", []):
		out.append({"pos": s.ground, "col": Color(0.25, 0.6, 1.0), "icon": "train"})
	if not _cars.is_empty():
		out.append({"pos": _cars[0].global_position, "col": Color(0.4, 0.75, 1.0), "near": true})
	return out

# ---------------------------------------------------------------- elevadores das estações
## cabine de verdade (AnimatableBody3D) dentro do poço: SUBIR/DESCER dentro dela, CHAMAR nas
## portas. As portas do poço (painéis com colisão) só abrem com a cabine parada naquele andar.
var elevs: Array = []
func _build_elevators() -> void:
	var rl: Dictionary = main.city.rail
	if rl.is_empty():
		return
	var cm := M_plain(Color(0.72, 0.74, 0.78))
	var dm := M_plain(Color(0.42, 0.46, 0.52))
	for s in rl.stations:
		var base: Transform3D = s.elev
		var cab := AnimatableBody3D.new()
		cab.sync_to_physics = false
		main.add_child(cab)
		for part in [[Vector3(2.7, 0.14, 2.7), Vector3(0, -0.07, 0), true], [Vector3(0.08, 2.4, 2.7), Vector3(1.32, 1.2, 0), true],
				[Vector3(2.7, 2.4, 0.08), Vector3(0, 1.2, -1.32), true], [Vector3(2.7, 0.1, 2.7), Vector3(0, 2.45, 0), false]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[0]
			mi.mesh = bm
			mi.material_override = cm
			mi.position = part[1]
			cab.add_child(mi)
			if part[2]:
				var cs := CollisionShape3D.new()
				var bx := BoxShape3D.new()
				bx.size = part[0]
				cs.shape = bx
				cs.position = part[1]
				cab.add_child(cs)
		# painel com botões
		var pn := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.05, 0.5, 0.25)
		pn.mesh = pb
		pn.material_override = M_plain(Color(0.15, 0.15, 0.17))
		pn.position = Vector3(1.26, 1.3, 0.9)
		cab.add_child(pn)
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.95, 0.85)
		lamp.light_energy = 0.8
		lamp.omni_range = 3.0
		lamp.position = Vector3(0, 2.2, 0)
		lamp.shadow_enabled = false
		lamp.add_to_group("lim_light")
		cab.add_child(lamp)
		var y0: float = s.ground.y
		var y1: float = rl.y
		cab.global_transform = base * Transform3D(Basis(), Vector3(0, y0, 0))
		var doors := []
		for d in 2:
			var db := StaticBody3D.new()
			main.add_child(db)
			var dmi := MeshInstance3D.new()
			var dsz := Vector3(1.5, 2.4, 0.06) if d == 0 else Vector3(0.06, 2.4, 1.5)
			var dbm := BoxMesh.new()
			dbm.size = dsz
			dmi.mesh = dbm
			dmi.material_override = dm
			db.add_child(dmi)
			var dcs := CollisionShape3D.new()
			var dbx := BoxShape3D.new()
			dbx.size = dsz
			dcs.shape = dbx
			db.add_child(dcs)
			doors.append({"b": db, "cs": dcs, "c": (Vector3(0, y0 + 1.2, 1.5) if d == 0 else Vector3(-1.5, y1 + 1.2, 0)), "sl": (Vector3(1.2, 0, 0) if d == 0 else Vector3(0, 0, 1.2)), "o": 0.0})
		elevs.append({"st": s, "base": base, "cab": cab, "y0": y0, "y1": y1, "y": y0, "to": y0, "wait": 0.0, "doors": doors, "lamp": lamp})
	_elev_tick(0.0)

## Lote 46: elevador avulso (Shopping): cabine com as duas portas na face +z (embaixo e em cima)
func add_elevator(base: Transform3D, y0: float, y1: float, glass := false) -> void:
	var cm := M_plain(Color(0.78, 0.8, 0.84))
	var gm := M_plain(Color(0.55, 0.75, 0.85))
	if glass:
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.albedo_color = Color(0.6, 0.8, 0.9, 0.35)
	var dm := M_plain(Color(0.62, 0.64, 0.68))
	var cab := AnimatableBody3D.new()
	cab.sync_to_physics = false
	main.add_child(cab)
	for part in [[Vector3(2.7, 0.14, 2.7), Vector3(0, -0.07, 0), true, cm], [Vector3(0.08, 2.4, 2.7), Vector3(1.32, 1.2, 0), true, gm],
			[Vector3(0.08, 2.4, 2.7), Vector3(-1.32, 1.2, 0), true, gm], [Vector3(2.7, 2.4, 0.08), Vector3(0, 1.2, -1.32), true, gm],
			[Vector3(2.7, 0.1, 2.7), Vector3(0, 2.45, 0), false, cm], [Vector3(2.66, 0.06, 0.06), Vector3(0, 1.0, -1.26), false, cm]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		mi.mesh = bm
		mi.material_override = part[3]
		mi.position = part[1]
		cab.add_child(mi)
		if part[2]:
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = part[0]
			cs.shape = bx
			cs.position = part[1]
			cab.add_child(cs)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.95, 0.85)
	lamp.light_energy = 0.8
	lamp.omni_range = 3.0
	lamp.position = Vector3(0, 2.2, 0)
	lamp.shadow_enabled = false
	lamp.add_to_group("lim_light")
	cab.add_child(lamp)
	cab.global_transform = base * Transform3D(Basis(), Vector3(0, y0, 0))
	var doors := []
	for d in 2:
		var db := StaticBody3D.new()
		main.add_child(db)
		var dmi := MeshInstance3D.new()
		var dsz := Vector3(1.5, 2.4, 0.06)
		var dbm := BoxMesh.new()
		dbm.size = dsz
		dmi.mesh = dbm
		dmi.material_override = dm
		db.add_child(dmi)
		var dcs := CollisionShape3D.new()
		var dbx := BoxShape3D.new()
		dbx.size = dsz
		dcs.shape = dbx
		db.add_child(dcs)
		doors.append({"b": db, "cs": dcs, "c": Vector3(0, (y0 if d == 0 else y1) + 1.2, 1.5), "sl": Vector3(1.2, 0, 0), "o": 0.0})
	elevs.append({"st": {}, "base": base, "cab": cab, "y0": y0, "y1": y1, "y": y0, "to": y0, "wait": 0.0, "doors": doors, "lamp": lamp, "bl": Vector3(0, 0, 2.4), "tl": Vector3(0, 0, 2.4)})
	_elev_tick(0.0)

## o elevador mais perto é o do shopping (sem estação)?
func _mall_elev() -> bool:
	var p: Vector3 = main.player.global_position
	var bd := 1e9
	var res := false
	for e in elevs:
		var d: float = (e.base.origin * Vector3(1, 0, 1)).distance_to(p * Vector3(1, 0, 1))
		if d < bd:
			bd = d
			res = e.st.is_empty()
	return res

## jogador dentro da cabine?
func _in_cab(e: Dictionary, p: Vector3) -> bool:
	var lp: Vector3 = e.base.affine_inverse() * p
	return absf(lp.x) < 1.3 and absf(lp.z) < 1.3 and absf(p.y - e.y) < 1.2

func _elev_action(p: Vector3) -> String:
	for e in elevs:
		var moving: bool = e.to != e.y
		if _in_cab(e, p):
			if moving:
				return ""
			return "elev_down" if e.y > (e.y0 + e.y1) * 0.5 else "elev_up"
		var bot: Vector3 = e.base * (e.get("bl", Vector3(0, 0, 2.4)) + Vector3(0, e.y0, 0))
		var top: Vector3 = e.base * (e.get("tl", Vector3(-2.3, 0, 0)) + Vector3(0, e.y1, 0))
		if p.distance_to(bot) < 1.8 and (e.y != e.y0 or moving):
			return "elev_call"
		if p.distance_to(top) < 1.8 and (e.y != e.y1 or moving):
			return "elev_call"
	return ""

func _elev_press(p: Vector3) -> void:
	for e in elevs:
		if _in_cab(e, p):
			e.to = e.y0 if e.y > (e.y0 + e.y1) * 0.5 else e.y1
			e.wait = 1.0          # fecha a porta antes de andar
			main.audio.play("click")
			return
		var bot: Vector3 = e.base * (e.get("bl", Vector3(0, 0, 2.4)) + Vector3(0, e.y0, 0))
		var top: Vector3 = e.base * (e.get("tl", Vector3(-2.3, 0, 0)) + Vector3(0, e.y1, 0))
		if p.distance_to(bot) < 2.0:
			e.to = e.y0
			e.wait = 0.6
			main.audio.play("click")
			return
		if p.distance_to(top) < 2.0:
			e.to = e.y1
			e.wait = 0.6
			main.audio.play("click")
			return

func _elev_tick(dt: float) -> void:
	var pl = main.player
	var pp: Vector3 = pl.global_position
	for e in elevs:
		var near: bool = pp.distance_squared_to(e.base.origin) < 60.0 * 60.0
		e.lamp.visible = near
		if not near and e.to == e.y:
			continue
		var carry: bool = _in_cab(e, pp) and pl.vehicle == null
		var moving: bool = e.to != e.y
		if moving:
			if e.wait > 0.0:
				e.wait -= dt
			else:
				# sobe/desce a 2,4 m/s com rampa nas pontas
				var dist: float = absf(e.to - e.y)
				var v := minf(2.4, 0.6 + dist * 1.2)
				var ny: float = move_toward(e.y, e.to, v * dt)
				var dy: float = ny - e.y
				e.y = ny
				if carry:
					pl.global_position.y += dy
					if pl.velocity.y < 0.0:
						pl.velocity.y = 0.0
				if e.y == e.to:
					main.audio.play("click")
		e.cab.global_transform = e.base * Transform3D(Basis(), Vector3(0, e.y, 0))
		# portas: abrem com a cabine parada no andar delas
		for d in 2:
			var dr: Dictionary = e.doors[d]
			var lvl: float = e.y0 if d == 0 else e.y1
			var want: float = 1.0 if (e.to == e.y and absf(e.y - lvl) < 0.01 and e.wait <= 0.0) else 0.0
			if e.to != e.y and e.wait > 0.0:
				want = 0.0
			dr.o = move_toward(dr.o, want, dt * 1.6)
			dr.b.global_transform = e.base * Transform3D(Basis(), dr.c + dr.sl * dr.o)
			dr.cs.disabled = dr.o > 0.9

# ---------------------------------------------------------------- viagem de trem: botões próprios
var _ride_ui: Control
var _btn_off: Button
var _btn_skip: Button
var _ride_lbl: Label
func _build_ride_ui() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 6
	main.add_child(cl)
	_ride_ui = Control.new()
	_ride_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ride_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ride_ui.visible = false
	cl.add_child(_ride_ui)
	_ride_lbl = Label.new()
	_ride_lbl.add_theme_font_size_override("font_size", 26)
	_ride_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_ride_lbl.add_theme_constant_override("outline_size", 8)
	_ride_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_ride_lbl.position = Vector2(-300, 24)
	_ride_lbl.size = Vector2(600, 40)
	_ride_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ride_ui.add_child(_ride_lbl)
	_btn_skip = _mk_btn("PULAR VIAGEM $30", Vector2(-420, -110))
	_btn_skip.pressed.connect(_skip_trip)
	_btn_off = _mk_btn("DESCER", Vector2(-420, -200))
	_btn_off.pressed.connect(func(): if riding and tr_at >= 0: _get_off(tr_at))

func _mk_btn(t: String, off: Vector2) -> Button:
	var b := Button.new()
	b.text = t
	b.add_theme_font_size_override("font_size", 26)
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.position = off
	b.size = Vector2(380, 74)
	b.custom_minimum_size = Vector2(380, 74)
	b.focus_mode = Control.FOCUS_NONE
	_ride_ui.add_child(b)
	return b

func _ride_ui_tick() -> void:
	if _ride_ui == null:
		return
	_ride_ui.visible = riding
	if not riding:
		return
	var rl: Dictionary = main.city.rail
	var vs: Vector2 = _ride_ui.get_viewport_rect().size
	_btn_skip.position = Vector2(vs.x - 410, vs.y - 100)
	_btn_off.position = Vector2(vs.x - 410, vs.y - 190)
	_btn_off.visible = tr_at >= 0
	_btn_skip.visible = tr_at < 0 or tr_stop > 1.5
	if tr_at >= 0:
		_ride_lbl.text = "ESTAÇÃO %s · próxima: %s" % [rl.stations[tr_at].name.to_upper(), rl.stations[tr_next].name.to_upper()]
	else:
		_ride_lbl.text = "Próxima estação: " + rl.stations[tr_next].name.to_upper()

## pula a viagem: o trem chega na próxima estação e você desce
func _skip_trip() -> void:
	if not riding:
		return
	if main.money < 30:
		main._msg("Pular a viagem custa $30", true)
		return
	if main.ui.get("_cine") != null:
		return            # já está numa transição (toque duplo)
	var rl: Dictionary = main.city.rail
	var dest: int = tr_next
	main.ui.cinematic("ESTAÇÃO " + rl.stations[dest].name.to_upper(), "chegando...", func():
		if not riding:
			return
		main.money -= 30
		main.audio.play("cash")
		tr_x = rl.stations[dest].s
		tr_v = 0.0
		tr_at = dest
		tr_stop = 9.0
		tr_next = (dest + 1) % rl.stations.size()
		_place_train()
		_get_off(dest))

## o trem atropela: jogador (e pedestres) nos trilhos na frente/do lado da composição em movimento
func _train_hits() -> void:
	if tr_v < 1.5 or _cars.is_empty():
		return
	var pl = main.player
	if main.combat.dead or pl.vehicle != null:
		return
	var pp: Vector3 = pl.global_position
	var rl: Dictionary = main.city.rail
	if absf(pp.y - rl.y) > 4.0:
		return
	for c in _cars:
		var lp: Vector3 = c.global_transform.affine_inverse() * pp
		if absf(lp.x) < 1.9 and absf(lp.z) < 7.3 and lp.y > -0.6 and lp.y < 3.6:
			var fwd: Vector3 = _cars[0].global_transform.basis.z
			var side := Vector3(lp.x, 0, 0).normalized() if absf(lp.x) > 0.05 else Vector3.RIGHT
			main.audio.play("hit")
			FX.blood_burst(main, pp + Vector3(0, 1.0, 0), fwd, 30)
			main.combat.knockdown(fwd * (tr_v * 1.3) + c.global_transform.basis * side * 3.0 + Vector3(0, 4.0, 0), 4.0)
			main.combat.kill_now()
			return
