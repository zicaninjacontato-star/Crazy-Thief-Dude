extends Node
## Lote 45: eventos aleatórios na cidade e na vila (main.events)
## No máximo 2 ao mesmo tempo, um novo a cada 60–150 s, só sem estrela, sem missão/serviço e fora do
## Modo Diretor. Tudo nasce longe (60–150 m) e fora da vista; o que sobra some sozinho fora da vista
## (incidents._leave). `force(kind)` dispara um na hora (teste: --view=l45 L45=ev EV=kind).
##   race      racha de NPCs (2 carros tunados correndo pelas ruas)
##   chase     polícia persegue um carro do trânsito (prende e leva à delegacia: incidents)
##   rob       NPC assalta NPC (vítima de mãos para cima, ladrão foge; matar o ladrão = recompensa)
##   mug       NPC assalta o jogador a pé (pagar ou reagir)
##   fight     briga de rua entre dois pedestres
##   accident  batida entre 2 carros (motorista bravo, ferido no chão, ambulância vem socorrer)
##   medic     pessoa passando mal na calçada → ambulância socorre
##   meet      encontro de carros tunados (gente conversando em volta)
##   theft     roubo de carro no semáforo (dono sai correndo, o ladrão foge)
##   gangwar   gangue verde × gangue rosa
##   gangcops  gangue × polícia
##   arrest    polícia prende um criminoso e leva para a delegacia

const Ped := preload("res://scripts/ped.gd")
const Cop := preload("res://scripts/cop.gd")
const VILLAGE := preload("res://scripts/village.gd")
const TUNING := preload("res://scripts/tuning.gd")

const KINDS := ["race", "chase", "rob", "mug", "fight", "accident", "medic", "meet", "theft", "gangwar", "gangcops", "arrest"]
const VILA_OK := ["chase", "rob", "mug", "fight", "accident", "medic", "theft", "arrest", "gangwar"]

var main: Node3D
var rng := RandomNumberGenerator.new()
var list: Array = []
var _next := 45.0
var _chk := 0.0
var _last := ""

func setup(m: Node3D) -> void:
	main = m
	rng.randomize()

func reset() -> void:
	for ev in list:
		_cleanup(ev, true)
	list.clear()
	_next = rng.randf_range(40.0, 80.0)

func _pp() -> Vector3:
	return main.player.global_position

func _vila() -> bool:
	return main.city.village.has("clinic") and VILLAGE.in_village(_pp())

func _ok() -> bool:
	if main.wanted > 0 or main.combat.dead or main.get_tree().paused:
		return false
	if main.missions and main.missions.active != "":
		return false
	if main.jobs and not main.jobs.task.is_empty():
		return false
	if main.director and main.director.active:
		return false
	if main.interior != "":
		return false
	return true

func tick(dt: float) -> void:
	# eventos com carro dirigindo rodam todo quadro (o volante precisa disso); o resto 4×/s
	for ev in list.duplicate():
		ev.acc = float(ev.get("acc", 0.0)) + dt
		var drive: bool = ev.kind in ["race", "medic", "gangcops", "arrest"]
		if drive or ev.acc >= 0.25:
			var edt: float = ev.acc
			ev.acc = 0.0
			ev.t += edt
			_ev_tick(ev, edt)
		if ev.get("done", false):
			_cleanup(ev, false)
			list.erase(ev)
	_chk -= dt
	if _chk > 0.0:
		return
	_chk = 0.25
	dt = 0.25
	_next -= dt
	if _next <= 0.0 and list.size() < 2:
		_next = rng.randf_range(60.0, 150.0)
		if _ok():
			var pool: Array = VILA_OK if _vila() else KINDS
			pool = pool.filter(func(k): return k != _last)
			if main.player.vehicle != null:
				pool.erase("mug")
			for k in 4:
				var kd: String = pool[rng.randi() % pool.size()]
				if force(kd):
					break

## dispara um evento na hora (true se conseguiu montar)
func force(kind: String) -> bool:
	var ev := {"kind": kind, "t": 0.0, "state": "", "nodes": [], "cars": []}
	var ok := false
	match kind:
		"race": ok = _start_race(ev)
		"chase": ok = _start_chase(ev)
		"rob": ok = _start_rob(ev)
		"mug": ok = _start_mug(ev)
		"fight": ok = _start_fight(ev)
		"accident": ok = _start_accident(ev)
		"medic": ok = _start_medic(ev, null)
		"meet": ok = _start_meet(ev)
		"theft": ok = _start_theft(ev)
		"gangwar": ok = _start_gangwar(ev)
		"gangcops": ok = _start_gangcops(ev)
		"arrest": ok = _start_arrest(ev)
	if ok:
		_last = kind
		if not ev.get("instant", false):
			list.append(ev)
		if main.shot != "":
			print("EVT start ", kind, " pos=", ev.get("pos", Vector3.ZERO).snapped(Vector3.ONE))
	return ok

func _ev_tick(ev: Dictionary, dt: float) -> void:
	match ev.kind:
		"race": _race_tick(ev, dt)
		"rob": _rob_tick(ev, dt)
		"mug": _mug_tick(ev, dt)
		"fight": _fight_tick(ev, dt)
		"accident": _accident_tick(ev, dt)
		"medic": _medic_tick(ev, dt)
		"meet": _meet_tick(ev, dt)
		"gangwar": _gangwar_tick(ev, dt)
		"gangcops": _gangcops_tick(ev, dt)
		"arrest": _arrest_tick(ev, dt)
	if ev.t > 300.0:
		ev.done = true

func _cleanup(ev: Dictionary, hard: bool) -> void:
	for n in ev.nodes + ev.cars:
		if n == null or not is_instance_valid(n):
			continue
		if hard:
			if n in main.cars:
				main.cars.erase(n)
			if n in main.peds:
				main.peds.erase(n)
			if n != main.player.vehicle:
				n.queue_free()
			continue
		if n is Cop:
			n.target = null
			n.alt_target = null
			n.patrol = []
		main.incidents._leave(n)

# ---------------------------------------------------------------- lugares
func _loops() -> Array:
	var ls: Array = []
	if _vila() and main.city.village_loops.size() > 0:
		for i in main.city.village_loops:
			ls.append(main.city.walk_loops[i])
	else:
		ls = main.city.walk_loops
	return ls

## ponto de calçada a rmin..rmax do jogador, de preferência fora da vista
func _walk_spot(rmin: float, rmax: float) -> Vector3:
	var ls := _loops()
	var pp := _pp()
	var best := Vector3.INF
	for k in 50:
		var loop: Array = ls[rng.randi() % ls.size()]
		if loop.size() < 2:
			continue
		var k0 := rng.randi() % loop.size()
		var pt: Vector3 = loop[k0].lerp(loop[(k0 + 1) % loop.size()], rng.randf())
		var d := pt.distance_to(pp)
		if d < rmin or d > rmax:
			continue
		best = pt
		if not main._seen(pt + Vector3(0, 1, 0)):
			return pt
	return best

func _loop_near(p: Vector3) -> Array:
	var best: Array = []
	var bd := INF
	for l in main.city.walk_loops:
		for q in l:
			var d: float = q.distance_to(p)
			if d < bd:
				bd = d
				best = l
	return best

func _ground(p: Vector3) -> Vector3:
	p.y = main.ground_at(p + Vector3(0, 2.0, 0), [], 3.0) + 0.05
	return p

## rota pelas ruas de `a` até um ponto a ~`len` m dali (faixa da direita)
func _route(a: Vector3, length: float) -> PackedVector3Array:
	var ra: Vector3 = main.road_snap(a)
	for k in 8:
		var b: Vector3 = _walk_spot(length * 0.7, length * 1.4) if k < 4 else ra + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * length
		var p: PackedVector3Array = main.route_path(ra, main.road_snap(b))
		if p.size() >= 3:
			return main.missions.lane_path(p)
	return PackedVector3Array()

func _yaw(a: Vector3, b: Vector3) -> float:
	var d := b - a
	return atan2(d.x, d.z)

func _mk_ped(pos: Vector3, cols := []) -> Ped:
	var p := Ped.new()
	main.add_child(p)
	var loop := _loop_near(pos)
	if loop.is_empty():
		loop = [pos, pos + Vector3(0.01, 0, 0), pos, pos]
	p.setup(loop, 0, rng)
	if not cols.is_empty():
		for k in mini(cols.size(), 4):
			p._cols[k] = cols[k]
		p.body.queue_free()
		p._make_body()
	p.global_position = _ground(pos)
	p.nav_safe = true
	p.died.connect(main._on_ped_died)
	main.peds.append(p)
	return p

func _hold(p, pose := "") -> void:
	p.flee = 0.0
	p.mode = "hostage"
	p.mode_t = 9999.0
	if p.body:
		p.body.arm_pose = pose

func _free(p) -> void:
	if p == null or not is_instance_valid(p) or p.down:
		return
	if p.body:
		p.body.arm_pose = ""
	if p.mode in ["hostage", "clerk"]:
		p.mode = ""

func _face(n, to: Vector3) -> void:
	if n == null or not is_instance_valid(n) or n.body == null:
		return
	var d: Vector3 = to - n.global_position
	if Vector2(d.x, d.z).length() > 0.05:
		n.body.rotation.y = atan2(d.x, d.z)

func _mk_cop(pos: Vector3, kind: String, gang := "") -> Cop:
	var cp := Cop.new()
	main.add_child(cp)
	cp.setup(rng.randi(), kind)
	if gang != "":
		cp.gang = gang
		cp.set_weapon(["pistol", "smg", "pistol"][rng.randi() % 3])
	cp.global_position = _ground(pos) + Vector3(0, 0.25, 0)
	cp.shot_player.connect(main.combat._on_cop_shot)
	main.police.patrol_cops.append(cp)     # o jogador consegue atingir
	cp.set_meta("event", true)
	return cp

func _alive(n) -> bool:
	return n != null and is_instance_valid(n) and not n.down and float(n.get("hp")) > 0.0

func _agent_car(rmin: float, rmax: float, slow := false):
	var pp := _pp()
	var cands: Array = []
	for a in main.traffic_sys.agents:
		var c = a.car
		if not is_instance_valid(c) or c.dead or a.get("bus", false) or c == main.player.vehicle:
			continue
		if c.kind in ["bike", "bus", "truck", "moto", "sportbike"] or c.has_meta("event") or c.has_meta("suspect"):
			continue
		var d: float = c.global_position.distance_to(pp)
		if d < rmin or d > rmax:
			continue
		if slow and c.linear_velocity.length() > 2.5:
			continue
		cands.append(c)
	if cands.is_empty():
		return null
	return cands[rng.randi() % cands.size()]

# ---------------------------------------------------------------- racha de NPCs
func _start_race(ev: Dictionary) -> bool:
	var sp := _walk_spot(90.0, 160.0)
	if sp == Vector3.INF:
		return false
	var path := _route(sp, 320.0)
	if path.size() < 3:
		return false
	var yaw := _yaw(path[0], path[1])
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var cols := [Color(0.95, 0.2, 0.05), Color(0.1, 0.5, 0.95), Color(0.95, 0.9, 0.1), Color(0.1, 0.9, 0.4)]
	var kinds := ["sport", "super", "hatch", "sport"]
	for k in 2:
		var pos: Vector3 = path[0] - fwd * (7.0 * k) + Vector3(0, 0.8, 0)
		var col: Color = cols[rng.randi() % cols.size()]
		var c = main._spawn_car(pos, yaw, col, false, kinds[rng.randi() % kinds.size()])
		TUNING.apply(c, {"wheels": 1 + rng.randi() % 5, "sticker": 1 + rng.randi() % 5, "spoiler": 1 + rng.randi() % 3, "susp": 1, "tint": 2, "paint": col.to_html()})
		main.seat_npc(c)
		c.unlocked = false
		c.set_meta("event", true)
		ev.cars.append(c)
	ev.path = path
	ev.idx = [1, 1]
	ev.pos = path[0]
	return true

func _race_tick(ev: Dictionary, dt: float) -> void:
	var path: PackedVector3Array = ev.path
	var all_done := true
	for k in ev.cars.size():
		var c = ev.cars[k]
		if not is_instance_valid(c) or c.dead or c == main.player.vehicle:
			continue
		var i: int = ev.idx[k]
		if i >= path.size():
			c.throttle = 0.0
			c.brake_in = 0.4
			continue
		all_done = false
		var vm: float = 30.0 + 3.0 * float(k)
		c.freeze = false
		main.missions.drive_to(c, path[i], path[mini(i + 1, path.size() - 1)], vm)
		# travou (quina, poste, outro carro) e ninguém está vendo: volta para a pista no próximo ponto
		var pk := "pg%d" % k
		if not ev.has(pk):
			ev[pk] = [c.global_position, ev.t]
		if c.global_position.distance_to(ev[pk][0]) > 4.0:
			ev[pk] = [c.global_position, ev.t]
		elif ev.t - float(ev[pk][1]) > 5.0 and not main._seen(c.global_position + Vector3(0, 1, 0)):
			var nx: Vector3 = path[mini(i + 1, path.size() - 1)]
			c.global_transform = Transform3D(Basis(Vector3.UP, _yaw(path[i], nx)), path[i] + Vector3(0, 0.8, 0))
			c.linear_velocity = Vector3.ZERO
			c.angular_velocity = Vector3.ZERO
			ev[pk] = [c.global_position, ev.t]
		if Vector2(c.global_position.x - path[i].x, c.global_position.z - path[i].z).length() < 8.0:
			ev.idx[k] = i + 1
	ev.pos = ev.cars[0].global_position if is_instance_valid(ev.cars[0]) else ev.pos
	if all_done or ev.t > 90.0:
		ev.done = true

# ---------------------------------------------------------------- polícia × carro do trânsito
func _start_chase(ev: Dictionary) -> bool:
	if main.incidents == null or main.incidents.cases.size() >= 2:
		return false
	var c = _agent_car(60.0, 140.0)
	if c == null:
		return false
	main.incidents._new_case(c)
	ev.instant = true          # o resto é com o incidents (perseguição, prisão, delegacia)
	ev.pos = c.global_position
	return true

# ---------------------------------------------------------------- NPC assalta NPC
func _start_rob(ev: Dictionary) -> bool:
	var sp := _walk_spot(45.0, 110.0)
	if sp == Vector3.INF:
		return false
	var v := _mk_ped(sp)
	_hold(v, "handsup")
	var dir := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
	var r := _mk_cop(sp + dir * 2.4, "thug")
	r.set_weapon("pistol")
	r.target = null
	ev.victim = v
	ev.robber = r
	ev.nodes = [v, r]
	ev.pos = sp
	ev.state = "rob"
	return true

func _rob_tick(ev: Dictionary, dt: float) -> void:
	var v = ev.victim
	var r = ev.robber
	ev.pos = v.global_position if is_instance_valid(v) else ev.pos
	if not _alive(r):
		if ev.state != "dead":
			ev.state = "dead"
			if is_instance_valid(r):
				main.combat.drop_cash(r.global_position + Vector3(0.6, 0, 0))
				main.combat.drop_cash(r.global_position + Vector3(-0.4, 0, 0.5))
			if _alive(v):
				_free(v)
				if main.voices: main.voices.say(v, "witness", 1.0)
				v.flee = 4.0
		ev.done = ev.t > 8.0 or ev.state == "dead" and ev.t > 3.0
		return
	if r.target == main.player:
		ev.state = "fight"
		_free(v)
		if _alive(v): v.scare()
		return
	match ev.state:
		"rob":
			if _alive(v):
				_face(v, r.global_position)
				_face(r, v.global_position)
				r.body.aiming = true
			if ev.t > 1.0 and ev.t - dt <= 1.0 and main.voices:
				main.voices.say(v, "handsup", 1.0)
			if ev.t > 7.0:
				ev.state = "run"
				if _alive(v):
					_free(v)
					v.scare()
					main.audio.play("scream", v.global_position, -4.0)
				var away: Vector3 = r.global_position + (r.global_position - _pp()).normalized() * 60.0
				r.patrol = [_walk_spot(60.0, 120.0) if rng.randf() < 0.5 else away]
		"run":
			if ev.t > 40.0:
				ev.done = true

# ---------------------------------------------------------------- assalto ao jogador
func _start_mug(ev: Dictionary) -> bool:
	if main.player.vehicle != null:
		return false
	var pp := _pp()
	var sp := Vector3.INF
	for k in 30:
		var q := _walk_spot(22.0, 40.0)
		if q != Vector3.INF and not main._seen(q + Vector3(0, 1, 0)):
			sp = q
			break
	if sp == Vector3.INF:
		return false
	var r := _mk_cop(sp, "thug")
	r.target = null
	r.patrol = [pp]
	ev.robber = r
	ev.nodes = [r]
	ev.pos = sp
	ev.state = "come"
	ev.price = clampi(int(main.money * 0.15), 40, 900)
	return true

func _mug_tick(ev: Dictionary, dt: float) -> void:
	var r = ev.robber
	if not _alive(r):
		if ev.state != "dead" and ev.state != "paid":
			main.hud.alert("O assaltante caiu!", Color(0.6, 1.0, 0.6), 2.0)
		ev.state = "dead"
		ev.done = true
		return
	ev.pos = r.global_position
	var pp := _pp()
	var d: float = r.global_position.distance_to(pp)
	match ev.state:
		"come":
			r.patrol = [pp]
			if main.player.vehicle != null or ev.t > 60.0:
				ev.done = true
				return
			if r.target == main.player:
				ev.state = "fight"
				return
			if d < 3.5:
				r.patrol = []
				_face(r, pp)
				ev.state = "offer"
				if main.voices: main.voices.say(r, "angry", 1.0)
				var price: int = ev.price
				main.ui.show_mission_offer("ASSALTO!", "Um assaltante aponta a arma para você:\n\"Perdeu! Passa a grana, $%d, e ninguém se machuca!\"" % price, [
					["PAGAR $%d" % price, main.money >= price, func(): _mug_pay(ev)],
					["REAGIR", true, func(): _mug_react(ev)]])
		"offer":
			# fechou a tela sem escolher (AGORA NÃO) = reagiu
			_mug_react(ev)
		"paid":
			if ev.t > 40.0 or d > 70.0:
				ev.done = true
		"fight":
			if r.target == null:
				r.target = main.player
			if ev.t > 120.0 or main.wanted > 0 and ev.t > 30.0:
				ev.done = true

func _mug_pay(ev: Dictionary) -> void:
	var r = ev.robber
	main.money -= int(ev.price)
	main.audio.play("cash", null, -6.0)
	main.hud.alert("Você entregou $%d" % int(ev.price), Color(1.0, 0.6, 0.5), 2.5)
	ev.state = "paid"
	ev.t = 0.0
	if _alive(r):
		r.patrol = [_walk_spot(60.0, 120.0)]

func _mug_react(ev: Dictionary) -> void:
	var r = ev.robber
	ev.state = "fight"
	ev.t = 0.0
	if _alive(r):
		r.target = main.player
		r.cool = 0.9

# ---------------------------------------------------------------- briga de rua
func _start_fight(ev: Dictionary) -> bool:
	var sp := _walk_spot(40.0, 110.0)
	if sp == Vector3.INF:
		return false
	var a := _mk_ped(sp)
	var b := _mk_ped(sp + Vector3(1.1, 0, 0.3))
	_hold(a)
	_hold(b)
	ev.a = a
	ev.b = b
	ev.nodes = [a, b]
	ev.pos = sp
	ev.hits = 0
	return true

func _fight_tick(ev: Dictionary, dt: float) -> void:
	var a = ev.a
	var b = ev.b
	if not _alive(a) or not _alive(b) or ev.t > 24.0:
		for p in [a, b]:
			if _alive(p):
				_free(p)
				p.flee = 3.0
		ev.done = true
		return
	ev.pos = a.global_position
	_face(a, b.global_position)
	_face(b, a.global_position)
	# chegam perto e trocam socos; de vez em quando um cai e levanta
	var to: Vector3 = b.global_position - a.global_position
	to.y = 0
	if to.length() > 1.3:
		a.global_position += to.normalized() * 1.6 * dt
	if rng.randf() < 0.75:
		var w = a if rng.randf() < 0.5 else b
		var o = b if w == a else a
		w.body.punch_kind = rng.randi() % 4
		w.body.punch_t = 0.3
		main.audio.play("punch", w.global_position, -8.0)
		ev.hits += 1
		if ev.hits % 7 == 0 and o.knocked <= 0.0:
			o.knock((o.global_position - w.global_position).normalized() * 2.0, 4.0)
			o.mode = "hostage"
		if ev.hits == 3 and main.voices:
			main.voices.say(w, "brawl", 1.0)
	# gente em volta olhando
	if main.combat.aiming_at(a) or main.combat.aiming_at(b):
		ev.t = 99.0

# ---------------------------------------------------------------- acidente (+ ambulância)
func _start_accident(ev: Dictionary) -> bool:
	var sp := _walk_spot(70.0, 140.0)
	if sp == Vector3.INF:
		return false
	var path := _route(sp, 120.0)
	if path.size() < 2:
		return false
	var yaw := _yaw(path[0], path[1])
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var right := Vector3(fwd.z, 0, -fwd.x)
	var p0: Vector3 = path[0] + Vector3(0, 0.8, 0)
	var c1 = main._spawn_car(p0, yaw + 0.35, Color.from_hsv(rng.randf(), 0.55, 0.7), false, ["sedan", "hatch", "suv"][rng.randi() % 3])
	var c2 = main._spawn_car(p0 + fwd * 4.6 + right * 1.2, yaw + PI - 0.5, Color.from_hsv(rng.randf(), 0.5, 0.6), false, ["sedan", "pickup", "van"][rng.randi() % 3])
	for c in [c1, c2]:
		c.parked = true
		c.set_meta("event", true)
		c.throttle = 0.0
		c.brake_in = 1.0
		ev.cars.append(c)
	c1.bump_dent(c1.global_position + fwd * 2.2, 14.0)
	c2.bump_dent(c2.global_position + fwd * -2.2, 14.0)
	c1.take_damage(55.0)
	c2.take_damage(40.0)
	var side: Vector3 = sp - p0
	side.y = 0
	var dpos: Vector3 = p0 + side.normalized() * 3.4
	var drv := _mk_ped(dpos)
	_hold(drv, "talk")
	var hurt := _mk_ped(p0 + fwd * 2.3 + side.normalized() * 2.0)
	ev.drv = drv
	ev.hurt = hurt
	ev.nodes = [drv, hurt]
	ev.pos = p0
	ev.amb_t = rng.randf_range(10.0, 18.0)
	main.get_tree().create_timer(0.3).timeout.connect(func():
		if is_instance_valid(hurt) and not hurt.down:
			hurt.knock(Vector3(0, -1, 0), 0.0)
			hurt.knocked = 9999.0)
	return true

func _accident_tick(ev: Dictionary, dt: float) -> void:
	var drv = ev.drv
	if _alive(drv):
		_face(drv, ev.cars[0].global_position if is_instance_valid(ev.cars[0]) else ev.pos)
		if int(ev.t) % 6 == 0 and int(ev.t - dt) % 6 != 0 and main.voices:
			main.voices.say(drv, "crash", 0.7)
		drv.body.arm_pose = "phone" if ev.t > 6.0 else "talk"
	if ev.t > ev.amb_t and not ev.has("medic"):
		var m := {"kind": "medic", "t": 0.0, "state": "", "nodes": [], "cars": []}
		if _start_medic(m, ev.hurt):
			ev.medic = m
			list.append(m)
		else:
			ev.medic = {}
	var m2: Dictionary = ev.get("medic", {})
	if ev.has("medic") and (m2.is_empty() or m2.get("done", false)):
		if _alive(drv):
			_free(drv)
		ev.done = ev.t > 30.0

# ---------------------------------------------------------------- ambulância socorre um ferido
func _start_medic(ev: Dictionary, victim) -> bool:
	if victim == null:
		var sp := _walk_spot(60.0, 120.0)
		if sp == Vector3.INF:
			return false
		victim = _mk_ped(sp)
		victim.knock(Vector3(0, -1, 0), 0.0)
		victim.knocked = 9999.0
		ev.nodes.append(victim)
	if not is_instance_valid(victim):
		return false
	var vp: Vector3 = victim.global_position
	var vila: bool = main.city.village.has("clinic") and VILLAGE.in_village(vp)
	var origin: Vector3 = main.police._spawn_point(vp, 110.0)[0]
	var path: PackedVector3Array = main.route_path(main.road_snap(origin), main.road_snap(vp))
	if path.size() < 2:
		return false
	path = main.missions.lane_path(path)
	var yaw := _yaw(path[0], path[1])
	var van
	if vila:
		van = main._spawn_car(path[0] + Vector3(0, 0.8, 0), yaw, Color(0.88, 0.86, 0.76), false, "van")
		van._light_bar()
		van.set_meta("medic_v", true)
		VILLAGE.make_old(van, rng)
	else:
		van = main._spawn_car(path[0] + Vector3(0, 0.8, 0), yaw, Color(0.97, 0.97, 0.97), false, "van")
		van._light_bar()
		van.set_meta("amb", true)
	van.siren_on = true
	van.unlocked = false
	van.set_meta("event", true)
	main.seat_npc(van)
	ev.cars.append(van)
	ev.van = van
	ev.victim = victim
	ev.path = path
	ev.i = 1
	ev.state = "coming"
	ev.crew = []
	ev.pos = vp
	if main.shot != "":
		print("EVT medic van from ", path[0].snapped(Vector3.ONE), " to ", vp.snapped(Vector3.ONE))
	return true

func _medic_tick(ev: Dictionary, dt: float) -> void:
	var van = ev.van
	var victim = ev.victim
	if not is_instance_valid(van) or van.dead or van == main.player.vehicle:
		for cr in ev.crew:
			if _alive(cr):
				_free(cr)
				cr.scare()
		if _alive(victim) and victim.knocked > 100.0:
			victim.knocked = 0.05
		ev.done = true
		return
	match ev.state:
		"coming":
			if ev.path.size() > 0:
				main.missions.replan(van, ev, ev.path[ev.path.size() - 1])
			var path: PackedVector3Array = ev.path
			van.freeze = false
			if ev.i < path.size():
				main.missions.drive_to(van, path[ev.i], path[mini(ev.i + 1, path.size() - 1)], 15.0)
				if Vector2(van.global_position.x - path[ev.i].x, van.global_position.z - path[ev.i].z).length() < 7.0:
					ev.i += 1
				_van_unstick(ev, van, path)
			var dv: float = van.global_position.distance_to(ev.pos)
			if ev.i >= path.size() or dv < 14.0 or ev.t > 100.0:
				van.throttle = 0.0
				van.brake_in = 1.0
				if van.linear_velocity.length() < 1.0:
					_medic_arrive(ev)
		"there":
			var done := 0
			for cr in ev.crew:
				if not _alive(cr):
					done += 1
					continue
				var st: String = cr.get_meta("vst", "go")
				var goal: Vector3 = victim.global_position if is_instance_valid(victim) else ev.pos
				if st == "back":
					goal = van.global_position + van.global_transform.basis.x * (van.body_size.x * 0.5 + 0.6) * float(cr.get_meta("side", 1.0))
				var to: Vector3 = goal - cr.global_position
				to.y = 0
				if st == "treat":
					cr.set_meta("tt", float(cr.get_meta("tt", 0.0)) + dt)
					cr.body.arm_pose = "talk"
					_face(cr, goal)
					if float(cr.get_meta("tt")) > 4.5:
						cr.body.arm_pose = ""
						cr.set_meta("vst", "back")
						if _alive(victim) and victim.knocked > 100.0:
							victim.knocked = 0.05       # levanta
				elif to.length() > (1.2 if st != "back" else 0.7):
					cr.global_position += to.normalized() * minf(2.4 * dt, to.length())
					cr.global_position.y = main.ground_at(cr.global_position + Vector3(0, 1, 0), [van.get_rid()], 2.0) + 0.02
					_face(cr, goal)
					cr.body.animate(2.4, dt)
				elif st == "go":
					cr.set_meta("vst", "treat")
				elif st == "back":
					cr.visible = false
					done += 1
			if done >= ev.crew.size():
				for cr in ev.crew:
					if is_instance_valid(cr):
						main.peds.erase(cr)
						cr.queue_free()
				ev.crew = []
				var dn = van.get_meta("drv_node", null)
				if not is_instance_valid(dn):
					main.seat_npc(van)
				van.set_door(0.0)
				van.siren_on = false
				van.beacon = false
				ev.state = "leave"
				ev.t = 0.0
				# Lote 55: sai pela rua — 1º volta para o ponto da rua mais perto (a van parou junto à
				# calçada) e depois segue o GPS; o 1º ponto do caminho não é pulado
				var rs: Vector3 = main.road_snap(van.global_position)
				var dest: Vector3 = _walk_spot(150.0, 260.0)
				if dest == Vector3.INF:
					dest = ev.path[0]
				var lp2: PackedVector3Array = main.missions.lane_path(main.route_path(rs, main.road_snap(dest)))
				if lp2.size() < 2:
					lp2 = PackedVector3Array([rs, ev.path[0]])
				ev.path = lp2
				ev.i = 0 if Vector2(van.global_position.x - lp2[0].x, van.global_position.z - lp2[0].z).length() > 4.0 else 1
				ev.erase("pg")
		"leave":
			if ev.path.size() > 0:
				main.missions.replan(van, ev, ev.path[ev.path.size() - 1])
			var lp: PackedVector3Array = ev.path
			van.freeze = false
			if ev.i < lp.size():
				main.missions.drive_to(van, lp[ev.i], lp[mini(ev.i + 1, lp.size() - 1)], 13.0)
				if Vector2(van.global_position.x - lp[ev.i].x, van.global_position.z - lp[ev.i].z).length() < 7.0:
					ev.i += 1
				_van_unstick(ev, van, lp)
			else:
				van.throttle = 0.0
				van.brake_in = 1.0
			# Lote 55: segue a rua até o fim do caminho (antes parava aos 30 s onde estivesse, muitas
			# vezes encostada numa parede depois de manobrar na calçada)
			if ev.i >= lp.size() or ev.t > 90.0:
				ev.done = true

## Lote 55: ambulância travada (quina, poste, calçada): depois de manobrar sem sair do lugar, se
## ninguém está vendo ela reaparece no próximo ponto da rua, virada para o seguinte
func _van_unstick(ev: Dictionary, van, path: PackedVector3Array) -> void:
	if not ev.has("pg"):
		ev.pg = [van.global_position, ev.t]
	if van.global_position.distance_to(ev.pg[0]) > 4.0:
		ev.pg = [van.global_position, ev.t]
		return
	var stuck: float = ev.t - float(ev.pg[1])
	if stuck > 6.0 and (not main._seen(van.global_position + Vector3(0, 1, 0)) or stuck > 14.0):
		var i: int = mini(ev.i, path.size() - 1)
		var nx: Vector3 = path[mini(i + 1, path.size() - 1)]
		var yaw: float = _yaw(path[i], nx) if path[i].distance_to(nx) > 0.5 else van.rotation.y
		van.linear_velocity = Vector3.ZERO
		van.angular_velocity = Vector3.ZERO
		van.global_transform = Transform3D(Basis(Vector3.UP, yaw), path[i] + Vector3(0, 0.8, 0))
		van.set_meta("dt_rv", 0.0)
		ev.i = mini(i + 1, path.size())
		ev.pg = [van.global_position, ev.t]

func _medic_arrive(ev: Dictionary) -> void:
	var van = ev.van
	ev.state = "there"
	ev.t = 0.0
	van.set_door(1.0)
	van.siren_on = false
	van.beacon = true
	var dn = van.get_meta("drv_node", null)
	if is_instance_valid(dn):
		dn.queue_free()
	van.remove_meta("drv_node")
	for k in 2:
		var side: float = 1.0 if k == 0 else -1.0
		var pos: Vector3 = van.global_position + van.global_transform.basis.x * (van.body_size.x * 0.5 + 0.8) * side + Vector3(0, 0.2, 0)
		pos.y = main.ground_at(pos, [van.get_rid()]) + 0.05
		var cr = main._static_ped(pos, 0.0, [Color(0.95, 0.95, 0.95), Color(0.95, 0.95, 0.95), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05)], "nurse" if k == 1 else "doctor")
		if van.has_meta("medic_v"):
			cr._cols[0] = Color(0.9, 0.92, 0.88)
			cr._cols[1] = Color(0.2, 0.45, 0.3)
		cr.set_meta("side", side)
		cr.set_meta("vst", "go")
		cr.add_to_group("tmp")
		ev.crew.append(cr)
		ev.nodes.append(cr)

# ---------------------------------------------------------------- encontro de carros tunados
func _start_meet(ev: Dictionary) -> bool:
	var sp := _walk_spot(80.0, 150.0)
	if sp == Vector3.INF:
		return false
	var road: Vector3 = main.road_snap(sp)
	var off: Vector3 = sp - road
	off.y = 0
	if off.length() < 2.0 or off.length() > 14.0:
		return false
	var n := off.normalized()
	var along := Vector3(n.z, 0, -n.x)
	var base: Vector3 = road + n * maxf(off.length() - 2.6, 3.0)
	var cols := [Color(0.95, 0.2, 0.05), Color(0.6, 0.1, 0.8), Color(0.05, 0.05, 0.06), Color(0.95, 0.9, 0.1), Color(0.1, 0.8, 0.9)]
	var kinds := ["sport", "super", "hatch", "sedan", "sport"]
	var yaw := atan2(along.x, along.z)
	for k in 4:
		var col: Color = cols[(k + rng.randi()) % cols.size()]
		var c = main._spawn_car(_ground(base + along * (float(k) - 1.5) * 6.2) + Vector3(0, 0.7, 0), yaw, col, false, kinds[(k + rng.randi()) % kinds.size()])
		c.parked = true
		c.set_meta("event", true)
		TUNING.apply(c, {"wheels": 1 + rng.randi() % 5, "sticker": 1 + rng.randi() % 5, "spoiler": 1 + rng.randi() % 3, "fbumper": 1 + rng.randi() % 2, "rbumper": 1 + rng.randi() % 2, "susp": 1 + rng.randi() % 2, "tint": 2, "paint": col.to_html()})
		if k == 1 and c.has_method("set_hood"):
			c.set_hood(1.0)
		ev.cars.append(c)
	var shirts := [Color(0.1, 0.1, 0.1), Color(0.85, 0.1, 0.1), Color(0.95, 0.95, 0.95), Color(0.1, 0.3, 0.7), Color(0.95, 0.6, 0.1)]
	for k in 6:
		var pos: Vector3 = base + n * rng.randf_range(2.2, 4.0) + along * rng.randf_range(-9.0, 9.0)
		var q := _mk_ped(pos, [shirts[k % shirts.size()], Color(0.15, 0.17, 0.25), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05)])
		_hold(q, ["talk", "drink", "photo", "talk", "crossed", ""][k])
		_face(q, base)
		ev.nodes.append(q)
	ev.pos = base
	return true

func _meet_tick(ev: Dictionary, dt: float) -> void:
	var d: float = _pp().distance_to(ev.pos)
	# alguém atirando / crime perto: todo mundo foge
	if main.wanted > 0 and d < 60.0 and ev.state == "":
		ev.state = "scatter"
		for q in ev.nodes:
			if _alive(q):
				_free(q)
				q.scare()
	if (ev.t > 180.0 and d > 140.0) or ev.t > 290.0:
		ev.done = true

# ---------------------------------------------------------------- roubo de carro
func _start_theft(ev: Dictionary) -> bool:
	var c = _agent_car(30.0, 120.0, true)
	if c == null:
		return false
	main._spawn_fleeing(c)          # o dono sai correndo e gritando
	var owner = main.peds[-1] if main.peds.size() > 0 else null
	if owner != null and main.voices:
		main.voices.say(owner, "carjack", 1.0)
	main.audio.play("door", c.global_position, -2.0)
	main.traffic_sys.crash_mode(c, "run", 40.0)
	c.set_meta("event", true)
	c.unlocked = false
	ev.instant = true
	ev.pos = c.global_position
	return true

# ---------------------------------------------------------------- gangue × gangue
func _start_gangwar(ev: Dictionary) -> bool:
	var sp := _walk_spot(70.0, 130.0)
	if sp == Vector3.INF:
		return false
	var dir := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
	ev.ga = []
	ev.gb = []
	for k in 3:
		var a := _mk_cop(sp + dir * 7.0 + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2)), "gang_g", "g")
		var b := _mk_cop(sp - dir * 7.0 + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2)), "gang_p", "p")
		ev.ga.append(a)
		ev.gb.append(b)
		ev.nodes += [a, b]
	ev.pos = sp
	return true

func _fight_sides(sa: Array, sb: Array) -> void:
	for f in sa:
		if not _alive(f) or f.target == main.player:
			continue
		f.target = main.incidents._nearest(f.global_position, sb, 70.0)
		f.searching = false

func _gangwar_tick(ev: Dictionary, dt: float) -> void:
	_fight_sides(ev.ga, ev.gb)
	_fight_sides(ev.gb, ev.ga)
	var na: int = ev.ga.filter(func(x): return _alive(x)).size()
	var nb: int = ev.gb.filter(func(x): return _alive(x)).size()
	ev.pos = sp_of(ev.ga + ev.gb, ev.pos)
	if na == 0 or nb == 0 or ev.t > 100.0:
		ev.done = true

func sp_of(arr: Array, dflt: Vector3) -> Vector3:
	for q in arr:
		if _alive(q):
			return q.global_position
	return dflt

# ---------------------------------------------------------------- gangue × polícia
func _start_gangcops(ev: Dictionary) -> bool:
	var sp := _walk_spot(70.0, 130.0)
	if sp == Vector3.INF:
		return false
	var g := "p"   # Lote 47: só existe a Gangue Rosa
	ev.gs = []
	for k in 3:
		var q := _mk_cop(sp + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3)), "gang_" + g, g)
		ev.gs.append(q)
		ev.nodes.append(q)
	var u = main.incidents._spawn_unit(sp)
	u.set_meta("event", true)
	ev.unit = u
	ev.cars.append(u)
	ev.cops = []
	ev.nav = {}
	ev.state = "coming"
	ev.pos = sp
	return true

func _gangcops_tick(ev: Dictionary, dt: float) -> void:
	var u = ev.unit
	match ev.state:
		"coming":
			if not is_instance_valid(u) or u.dead:
				ev.done = true
				return
			var d: float = u.global_position.distance_to(ev.pos)
			main.incidents._drive(u, ev.pos, ev.nav, dt, 24.0 if d > 30.0 else clampf(d - 10.0, 0.0, 16.0))
			if (d < 18.0 and u.linear_velocity.length() < 2.0) or ev.t > 70.0:
				main.incidents._stop(u)
				ev.cops = main.incidents._crew(u, 2)
				ev.nodes += ev.cops
				ev.state = "fight"
				if main.voices:
					main.voices.say(ev.cops[0], "angry", 1.0)
		"fight":
			_fight_sides(ev.gs, ev.cops)
			_fight_sides(ev.cops, ev.gs)
			var ng: int = ev.gs.filter(func(x): return _alive(x)).size()
			var nc: int = ev.cops.filter(func(x): return _alive(x)).size()
			if ng == 0 or nc == 0 or ev.t > 150.0:
				ev.done = true
		_:
			pass

# ---------------------------------------------------------------- polícia prende criminoso
func _start_arrest(ev: Dictionary) -> bool:
	var sp := _walk_spot(60.0, 120.0)
	if sp == Vector3.INF:
		return false
	var s := _mk_ped(sp, [Color(0.95, 0.5, 0.1), Color(0.95, 0.5, 0.1), Color(0.6, 0.42, 0.3), Color(0.08, 0.06, 0.05)])
	_hold(s, "handsup")
	var u = main.incidents._spawn_unit(sp)
	u.set_meta("event", true)
	ev.unit = u
	ev.s = s
	ev.cars.append(u)
	ev.nodes.append(s)
	ev.cops = []
	ev.nav = {}
	ev.state = "coming"
	ev.pos = sp
	ev.at = 0.0
	return true

func _arrest_tick(ev: Dictionary, dt: float) -> void:
	var u = ev.unit
	var s = ev.s
	if not is_instance_valid(u) or u.dead:
		if _alive(s):
			_free(s)
			s.scare()
		ev.done = true
		return
	match ev.state:
		"coming":
			if _alive(s):
				_face(s, u.global_position)
			var d: float = u.global_position.distance_to(ev.pos)
			main.incidents._drive(u, ev.pos, ev.nav, dt, 22.0 if d > 30.0 else clampf(d - 7.0, 0.0, 14.0))
			if (d < 14.0 and u.linear_velocity.length() < 1.5) or ev.t > 70.0:
				main.incidents._stop(u)
				ev.cops = main.incidents._crew(u, 2)
				ev.nodes += ev.cops
				ev.state = "cuff"
				ev.t = 0.0
		"cuff":
			if not _alive(s):
				ev.state = "leave"
				ev.t = 0.0
				return
			var cp0 = ev.cops[0] if ev.cops.size() > 0 else null
			if not _alive(cp0):
				_free(s)
				s.scare()
				ev.done = true
				return
			cp0.target = null
			var to: Vector3 = s.global_position - cp0.global_position
			to.y = 0
			if to.length() > 1.4:
				cp0.patrol = [s.global_position]
				if ev.t > 20.0 and not main._seen(cp0.global_position + Vector3(0, 1, 0)):
					cp0.global_position = s.global_position - to.normalized() * 1.2
			else:
				cp0.patrol = []
				_face(cp0, s.global_position)
				s.body.arm_pose = "cuffed"
				ev.at += dt
				if ev.at > 2.0:
					# algemado: preso e policiais entram na viatura
					main.audio.play("door", s.global_position)
					main.peds.erase(s)
					s.queue_free()
					for cp in ev.cops:
						if is_instance_valid(cp):
							main.police.patrol_cops.erase(cp)
							cp.queue_free()
					ev.cops = []
					main.traffic_sys._driver({"car": u})
					u.siren_on = false
					u.beacon = false
					ev.state = "leave"
					ev.t = 0.0
		"leave":
			var st: Dictionary = main.city.station
			var goal: Vector3 = st.garage_out if not st.is_empty() else ev.pos + Vector3(200, 0, 0)
			main.incidents._drive(u, goal, ev.nav, dt, 18.0)
			if ev.t > 50.0 or u.global_position.distance_to(_pp()) > 120.0:
				ev.done = true

# ---------------------------------------------------------------- minimapa (pontinho amarelo)
func blips() -> Array:
	var out: Array = []
	for ev in list:
		if ev.kind in ["gangwar", "gangcops", "race", "accident"]:
			out.append({"pos": ev.get("pos", Vector3.ZERO), "col": Color(1.0, 0.8, 0.2)})
	return out
