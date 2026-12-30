extends Node
## Lote 28b — BOATE NEON (city.club): segurança na porta (ENTRAR $30; de graça se a boate é sua;
## procurado não entra), pista com piso e luzes no ritmo (128 bpm), gente dançando/bebendo,
## DJ, fila na porta, DANÇAR na pista (pose de dança até mexer o joystick), BEBER no bar ($15,
## +10 de vida e a câmera balança um tempo). Música própria lá dentro (music.gd, "club_0").

const Ped := preload("res://scripts/ped.gd")
const BPM := 128.0

var main: Node3D
var c: Dictionary
var inside := false
var people: Array = []
var dancing := 0.0
var drunk := 0.0
var _beat := 0.0
var _bi := 0
var rng := RandomNumberGenerator.new()
var _pt := 0.0

func setup(m: Node3D) -> void:
	main = m
	c = main.city.club
	rng.seed = 4242

func owned() -> bool:
	return main.estate != null and main.estate.biz.has("club") and main.estate.biz.club.owned

func in_rect(p: Vector3) -> bool:
	return not c.is_empty() and c.rect.has_point(Vector2(p.x, p.z)) and p.y < 6.0

func action_at(p: Vector3) -> String:
	if c.is_empty():
		return ""
	if p.distance_to(c.entry) < 2.3:
		return "club_in"
	if in_rect(p):
		if p.distance_to(c.exit) < 1.9:
			return "club_out"
		if dancing <= 0.0 and c.floor.has_point(Vector2(p.x, p.z)):
			return "dance"
	return ""

func label(act: String) -> String:
	match act:
		"club_in": return "ENTRAR" if owned() else "ENTRAR $%d" % int(c.fee)
		"club_out": return "SAIR"
		"dance": return "DANÇAR"
		"drink": return "BEBER $15"
	return ""

func hint(act: String) -> String:
	match act:
		"club_in": return "Boate Neon · o segurança libera a entrada" + ("" if owned() else " ($%d)" % int(c.fee))
		"dance": return "Pista de dança · mexa o joystick para parar"
		"drink": return "Bar da boate · drink $15 (+10 de vida, a cabeça gira)"
	return ""

func do_action(act: String) -> void:
	match act:
		"club_in":
			if main.wanted > 0:
				main._msg("Segurança: \"Procurado aqui não entra!\"", true)
				return
			if not owned():
				if main.money < int(c.fee):
					main._msg("A entrada da boate custa $%d" % int(c.fee), true)
					return
				main.money -= int(c.fee)
				main.audio.play("cash")
			main.ui.cinematic("BOATE NEON", "entrando...", func():
				main.player.global_position = c["in"]
				main.player.velocity = Vector3.ZERO
				main.cam_yaw = PI)
		"club_out":
			main.ui.cinematic("BOATE NEON", "saindo...", func():
				main.player.global_position = c.entry + Vector3(2.0, 0, -1.0)
				main.player.velocity = Vector3.ZERO
				main.cam_yaw = 0.0)
		"dance":
			dancing = 30.0
			main.player.body.arm_pose = "dance"
			main.player.body.hide_gun = true
		"drink":
			if main.money < 15:
				main._msg("Dinheiro insuficiente", true)
				return
			main.money -= 15
			main.hp = minf(100.0, main.hp + 10.0)
			drunk = minf(drunk + 22.0, 70.0)
			main.audio.play("cash")
			_give_bottle()

## garrafa na mão do jogador: segura e dá goles (pose "drink") até sair da boate, mexer na arma ou 45 s
var bottle: Node3D = null
var bottle_t := 0.0
func _give_bottle() -> void:
	var b = main.player.body
	if b == null or not b.bones.has("foreR"):
		return
	if bottle == null or not is_instance_valid(bottle):
		bottle = MeshInstance3D.new()
		bottle.mesh = Ped.bottle_mesh()
		b.bones.foreR.add_child(bottle)
		bottle.position = Vector3(0, -0.33, 0.06)
		bottle.rotation.x = PI * 0.5      # em pé na mão (o antebraço aponta para baixo no osso)
	bottle_t = 45.0
	dancing = 0.0
	b.arm_pose = "drink"
	b.hide_gun = true

func _drop_bottle() -> void:
	if bottle != null and is_instance_valid(bottle):
		bottle.queue_free()
	bottle = null
	bottle_t = 0.0
	var b = main.player.body
	if b and is_instance_valid(b) and b.arm_pose == "drink":
		b.arm_pose = ""
		b.hide_gun = false

func tick(dt: float) -> void:
	if c.is_empty():
		return
	if bottle_t > 0.0:
		bottle_t -= dt
		var b = main.player.body
		if bottle_t <= 0.0 or main.player.vehicle != null or main.combat.dead or not is_instance_valid(bottle) or b == null or b.arm_pose != "drink" or main.combat.fire_held:
			_drop_bottle()
	var pp: Vector3 = main.player.global_position
	inside = in_rect(pp) and main.player.vehicle == null
	var d: float = Vector2(pp.x - c.entry.x, pp.z - c.entry.z).length()
	# luzes coloridas só existem com o jogador perto (economiza luz por pixel no resto do mapa)
	var lon: bool = d < 90.0
	if c.lights.size() > 0 and c.lights[0].get_meta("want", true) != lon:
		for li in c.lights:
			li.set_meta("want", lon)   # o limitador de luzes (daynight) decide quais acendem
	# ritmo: piso e luzes trocam de cor a cada batida (só perto)
	if d < 80.0:
		_beat += dt
		var per := 60.0 / BPM
		if _beat >= per:
			_beat -= per
			_bi += 1
			for k in main.city.club_tiles.size():
				var tm: StandardMaterial3D = main.city.club_tiles[k]
				tm.emission = Color.from_hsv(fposmod(k * 0.25 + _bi * 0.13, 1.0), 0.9, 1.0)
				tm.emission_energy_multiplier = 1.8 if (k + _bi) % 2 == 0 else 0.5
			for k in c.lights.size():
				c.lights[k].light_color = Color.from_hsv(fposmod(_bi * 0.11 + k * 0.5, 1.0), 0.85, 1.0)
		if is_instance_valid(c.ball):
			c.ball.rotation.y += dt * 0.8
	# dançando: para ao mexer, sair da pista, sacar arma ou levar dano
	if dancing > 0.0:
		dancing -= dt
		var moving: bool = main.hud.joy.length() > 0.25
		if dancing <= 0.0 or moving or not c.floor.has_point(Vector2(pp.x, pp.z)) or main.combat.dead:
			dancing = 0.0
			if main.player.body and main.player.body.arm_pose == "dance":
				main.player.body.arm_pose = ""
				main.player.body.hide_gun = false
	if drunk > 0.0:
		drunk = maxf(0.0, drunk - dt)
	# gente: aparece com o jogador perto, some longe (só quem está calmo)
	_pt -= dt
	if _pt > 0.0:
		return
	_pt = 0.5
	people = people.filter(func(q): return is_instance_valid(q))
	if people.is_empty() and d < 60.0:
		_spawn()
	elif not people.is_empty() and d > 95.0:
		for q in people:
			if is_instance_valid(q) and not q.down and q.mode in ["party", "clerk"]:
				main.peds.erase(q)
				q.queue_free()
		people.clear()

## sem vassoura/bengala/uniforme de trabalho na balada
func _clean(q) -> void:
	if q.vex.has("prop") or q.vex.has("old") or q.vex.has("work"):
		q.vex.erase("prop")
		q.vex.erase("old")
		q.vex.erase("work")
		var y: float = q.body.rotation.y
		q.body.queue_free()
		q._make_body()
		q.body.rotation.y = y

func _spawn() -> void:
	var shirts := [Color(0.95, 0.2, 0.6), Color(0.15, 0.8, 0.95), Color(0.95, 0.9, 0.2), Color(0.9, 0.9, 0.92), Color(0.08, 0.08, 0.1), Color(0.6, 0.2, 0.9), Color(0.95, 0.45, 0.1)]
	var skin := [Color(0.78, 0.56, 0.38), Color(0.45, 0.3, 0.2), Color(0.92, 0.75, 0.6)]
	var hair := [Color(0.08, 0.06, 0.05), Color(0.35, 0.2, 0.1), Color(0.8, 0.7, 0.4)]
	var fl: Rect2 = c.floor
	var n := 14 if main.tod > 19.0 or main.tod < 5.0 else 9      # de noite enche
	for k in n:
		var p := Vector3(fl.position.x + 1.0 + rng.randf() * (fl.size.x - 2.0), 0.3, fl.position.y + 1.0 + rng.randf() * (fl.size.y - 2.0))
		var q = main._static_ped(p, rng.randf() * TAU, [shirts[k % shirts.size()], Color.from_hsv(rng.randf(), 0.4, 0.35), skin[k % 3], hair[(k + 1) % 3]])
		_clean(q)
		q.start_party(fl)
		q.party_acts = ["dance"]
		people.append(q)
	var br: Rect2 = c.bar
	for k in 4:
		var p2 := Vector3(br.position.x + 0.8, 0.3, br.position.y + 1.0 + k * 2.6)
		var q2 = main._static_ped(p2, -PI * 0.5, [shirts[(k + 3) % shirts.size()], Color(0.12, 0.12, 0.15), skin[(k + 1) % 3], hair[k % 3]])
		_clean(q2)
		q2.set_meta("bottle", true)
		q2.start_party(Rect2(br.position.x + 0.4, br.position.y, 1.4, br.size.y))
		q2.party_acts = ["drink", "talk"]
		people.append(q2)
	# DJ, segurança e fila na porta
	var dj = main._static_ped(c.dj, PI, [Color(0.05, 0.05, 0.06), Color(0.1, 0.1, 0.12), skin[1], hair[0]])
	_clean(dj)
	dj.body.arm_pose = "dance"
	people.append(dj)
	var bo = main._static_ped(c.bouncer, PI, [Color(0.05, 0.05, 0.06), Color(0.08, 0.08, 0.1), skin[1], hair[0]], "guard")
	people.append(bo)
	for k in 3:
		var qp: Vector3 = c.entry + Vector3(-2.5 - k * 0.9, 0, -0.6 - k * 0.5)
		var qq = main._static_ped(qp, 0.4, [shirts[(k + 5) % shirts.size()], Color(0.15, 0.15, 0.2), skin[k % 3], hair[k % 3]])
		_clean(qq)
		qq.body.arm_pose = "talk" if k != 1 else ""
		people.append(qq)
