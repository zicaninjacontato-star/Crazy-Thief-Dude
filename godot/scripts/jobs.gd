## Serviços (Lote 35): POLICIAL e SOCORRISTA.
## Com a farda policial (loja de roupas) e dentro de uma viatura: botão PATRULHA liga o serviço.
## Com o jaleco de médico e dentro de uma ambulância (ou do helicóptero do hospital): botão PLANTÃO.
## Chamados aleatórios a cada 15–40 s; pagamento por chamado. Crime fora do chamado = exonerado.
extends Node

const Ped := preload("res://scripts/ped.gd")
const Cop := preload("res://scripts/cop.gd")
const Humanoid := preload("res://scripts/humanoid.gd")
const M := preload("res://scripts/mats.gd")

var main: Node3D
var rng := RandomNumberGenerator.new()
var duty := ""            # "", cop, medic
var veh = null            # veículo do serviço
var task := {}            # chamado em andamento
var next_t := 0.0
var earned := 0
var done_n := 0
var _cv: Control
var prisoners := 0        # presos dentro da viatura
var patients := 0         # feridos/corpos dentro da ambulância/helicóptero
var _hold := 0.0          # segurar ação (socorrer/resgatar)

func setup(m: Node3D) -> void:
	main = m
	rng.randomize()
	var cl := CanvasLayer.new()
	cl.layer = 5
	add_child(cl)
	_cv = Control.new()
	_cv.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cv.draw.connect(_draw)
	cl.add_child(_cv)

func uniform() -> String:
	return str(main.player.outfit.get("style", ""))

func _is_duty_veh(c, kind: String) -> bool:
	if c == null or not is_instance_valid(c) or c.get("dead"):
		return false
	if kind == "cop":
		return c.get("police") == true or c.has_meta("rural")
	return c.has_meta("amb") or c.has_meta("medical") or c.has_meta("medic_v") or c.get("variant") == "ambulancia" or c.get("kind") == "ambulancia"

## roubar viatura de farda (sem estrela) não é crime
func cop_ok(c) -> bool:
	return uniform() == "cop" and main.wanted == 0 and _is_duty_veh(c, "cop")

## crimes durante o chamado (tiro no suspeito, briga) não dão estrela
func excuse_crime() -> bool:
	if duty == "" or task.is_empty():
		return false
	var p: Vector3 = task.get("pos", Vector3.INF)
	return p != Vector3.INF and main.player.global_position.distance_to(p) < 70.0

func reset() -> void:
	_end_task(false, "")
	duty = ""
	veh = null
	prisoners = 0
	patients = 0

# ---------------------------------------------------------------- botões
func action_at() -> String:
	var pv = main.player.vehicle
	if duty == "":
		if pv != null:
			if uniform() == "cop" and _is_duty_veh(pv, "cop"):
				return "job_cop"
			if uniform() == "medic" and _is_duty_veh(pv, "medic"):
				return "job_med"
		return ""
	if task.is_empty() or pv != null:
		if pv != null and pv == veh and task.is_empty():
			return "job_off"
		return ""
	# a pé, no chamado
	var p: Vector3 = main.player.global_position
	match task.kind:
		"carchase", "footchase", "fight", "homicide", "hostage", "robbery":
			var s = _cuff_target(p)
			if s != null:
				return "job_cuff"
		"animal":
			if p.distance_to(task.pos) < 3.2:
				return "job_hold"
		"injured", "accident":
			for v in task.victims:
				if not v.loaded and is_instance_valid(v.node) and p.distance_to(v.node.global_position) < 2.6:
					return "job_hold"
		"suicide":
			if task.state == "edge" and is_instance_valid(task.npc) and p.distance_to(task.npc.global_position) < 3.5 and absf(p.y - task.npc.global_position.y) < 1.5:
				return "job_talk"
			if task.state == "talk":
				return "job_talk"
	return ""

func label(a: String) -> String:
	if a == "job_hold":
		var t: String = {"animal": "RESGATAR", "accident": "SOCORRER", "injured": "SOCORRER"}.get(task.get("kind", ""), "SOCORRER")
		if task.get("kind", "") == "accident":
			var v = _near_victim(main.player.global_position)
			if v != null and v.dead:
				t = "RECOLHER"
		return t + (" %d%%" % int(_hold / 2.2 * 100.0) if _hold > 0.0 else "")
	return {"job_cop": "PATRULHA", "job_med": "PLANTÃO", "job_off": "ENCERRAR", "job_cuff": "ALGEMAR", "job_talk": "CONVERSAR"}.get(a, "")

func hint(a: String) -> String:
	match a:
		"job_cop": return "Serviço de policial · chamados pelo rádio, prender paga mais que matar"
		"job_med": return "Serviço de socorrista · " + ("resgate no mar com o helicóptero" if veh_is_heli(main.player.vehicle) else "feridos, acidentes e emergências")
		"job_off": return "Encerrar o serviço · ganhos de hoje $%d (%d chamados)" % [earned, done_n]
		"job_cuff": return "Suspeito rendido · algeme e leve para a delegacia"
		"job_hold": return "Segure o botão (a ambulância precisa estar perto)" if task.get("kind", "") != "animal" else "Segure o botão para pegar o bichinho"
		"job_talk": return "Acerte o momento no verde para acalmar (3 acertos)"
	return ""

func veh_is_heli(c) -> bool:
	return c != null and is_instance_valid(c) and c.get("kind") == "heli"

func do_action(a: String) -> void:
	match a:
		"job_cop":
			_start("cop")
		"job_med":
			_start("medic")
		"job_off":
			_stop("SERVIÇO ENCERRADO · $%d" % earned)
		"job_cuff":
			_cuff()
		"job_hold":
			_hold += 0.22         # um toque adianta; segurar o botão completa (hold_tick)
			_hold_check()
		"job_talk":
			_talk_tap()

func _start(kind: String) -> void:
	duty = kind
	veh = main.player.vehicle
	earned = 0
	done_n = 0
	next_t = 4.0
	prisoners = 0
	patients = 0
	main.hud.banner("EM SERVIÇO · " + ("POLÍCIA" if kind == "cop" else "SOCORRO"), Color(0.35, 0.6, 1.0) if kind == "cop" else Color(1.0, 0.35, 0.35), 2.5)
	if "siren_on" in veh:
		veh.siren_on = false

func _stop(msg: String) -> void:
	_end_task(false, "")
	if msg != "":
		main.hud.banner(msg, Color(1, 1, 1), 2.5)
	duty = ""
	veh = null

# ---------------------------------------------------------------- laço
func tick(dt: float) -> void:
	_cv.queue_redraw()
	if duty == "":
		return
	if uniform() != ("cop" if duty == "cop" else "medic"):
		_stop("SERVIÇO ENCERRADO (sem uniforme)")
		return
	if main.wanted > 0:
		_stop("VOCÊ FOI EXONERADO!" if duty == "cop" else "PLANTÃO CANCELADO (procurado)")
		return
	if main.combat.dead:
		_stop("")
		return
	if veh == null or not is_instance_valid(veh) or veh.get("dead"):
		_stop("SERVIÇO ENCERRADO (veículo perdido)")
		return
	# segurar o botão de ação (socorrer, resgatar)
	if main.hud.get("act_held") == true and main.shop_action == "job_hold":
		_hold += dt
		_hold_check()
	if task.is_empty():
		next_t -= dt
		if next_t <= 0.0:
			_new_task()
		return
	task.t = float(task.t) + dt
	match task.kind:
		"carchase": _carchase_tick(dt)
		"footchase": _footchase_tick(dt)
		"fight": _fight_tick(dt)
		"homicide", "hostage", "robbery": _shoot_tick(dt)
		"animal": _animal_tick(dt)
		"injured", "accident": _injured_tick(dt)
		"suicide": _suicide_tick(dt)
		"drowning": _drown_tick(dt)
	if not task.is_empty() and task.has("limit") and float(task.t) > float(task.limit):
		_end_task(false, task.get("fail", "TEMPO ESGOTADO"))
	# entrega na delegacia / hospital
	if not task.is_empty() and task.get("deliver", false):
		_deliver_tick()

func _new_task() -> void:
	var pp: Vector3 = main.player.global_position
	if duty == "cop":
		var opts := ["carchase", "carchase", "footchase", "footchase", "fight", "homicide", "hostage", "robbery", "animal"]
		match opts[rng.randi() % opts.size()]:
			"carchase": _t_carchase()
			"footchase": _t_footchase(rng.randf() < 0.4)
			"fight": _t_fight()
			"homicide": _t_shoot("homicide")
			"hostage": _t_shoot("hostage")
			"robbery": _t_shoot("robbery")
			"animal": _t_animal()
	else:
		if veh_is_heli(veh):
			_t_drowning()
		else:
			var r := rng.randf()
			if r < 0.45:
				_t_injured(false)
			elif r < 0.8:
				_t_injured(true)
			else:
				_t_suicide()
	if task.is_empty():
		next_t = 5.0
		return
	main.audio.play("beep")
	var vo = main.get("voices")
	main.hud.banner(task.title, Color(1.0, 0.85, 0.3), 3.0)
	main.hud.alert(task.desc, Color(1.0, 0.9, 0.5), 6.0)
	if vo and vo.has_method("speak_line") and duty == "cop":
		vo.speak_line("Central para viatura: " + str(task.desc), false)

func _pay(v: int, msg: String) -> void:
	main.money += v
	earned += v
	done_n += 1
	if v > 0:
		main.audio.play("cash")
	main.hud.banner("%s · +$%d" % [msg, v], Color(0.4, 1.0, 0.5), 3.0)

func _end_task(ok: bool, msg: String) -> void:
	if task.is_empty():
		return
	if not ok and msg != "":
		main.hud.banner(msg, Color(1.0, 0.45, 0.35), 2.5)
	for n in task.get("nodes", []):
		if n != null and is_instance_valid(n):
			if n in main.peds:
				main.peds.erase(n)
			if n in main.police.patrol_cops:
				main.police.patrol_cops.erase(n)
			if main.incidents and n.global_position.distance_to(main.player.global_position) < 200.0 and not (n is MeshInstance3D):
				main.incidents._leave(n)      # some quando ninguém estiver olhando
			else:
				n.queue_free()
	if task.get("car") != null and is_instance_valid(task.car):
		if task.car.has_meta("suspect"):
			task.car.remove_meta("suspect")
	task = {}
	_hold = 0.0
	next_t = rng.randf_range(15.0, 40.0)

## ponto na calçada longe o bastante (fora da vista de preferência)
func _spot(rmin: float, rmax: float) -> Vector3:
	var pp: Vector3 = main.player.global_position
	for k in 12:
		var p: Vector3 = main.missions._far_sidewalk(pp, rmin, rmax)
		if not main._seen(p + Vector3(0, 1, 0)) or k > 8:
			return p
	return main.missions._far_sidewalk(pp, rmin, rmax)

func _mk_ped(pos: Vector3, cols := []) -> Ped:
	var p := Ped.new()
	main.add_child(p)
	p.setup([pos, pos + Vector3(0.01, 0, 0), pos, pos], 0, rng)
	if not cols.is_empty():
		for k in mini(cols.size(), 4):
			p._cols[k] = cols[k]
		p.body.queue_free()
		p._make_body()
	p.global_position = pos
	p.died.connect(main._on_ped_died)
	main.peds.append(p)
	return p

func _mk_thug(pos: Vector3, hp := 110.0) -> Cop:
	var t := Cop.new()
	main.add_child(t)
	t.setup(rng.randi(), "thug")
	t.global_position = pos + Vector3(0, 0.2, 0)
	t.hp = hp
	t.shot_player.connect(main.combat._on_cop_shot)
	main.police.patrol_cops.append(t)       # o jogador consegue atingir
	return t

# ================================================================= POLÍCIA
## perseguição de carro: um motorista do trânsito vira fugitivo
func _t_carchase() -> void:
	var pp: Vector3 = main.player.global_position
	var best = null
	for a in main.traffic_sys.agents:
		var c = a.car
		if not is_instance_valid(c) or c.dead or a.bus or c == veh or c.kind in ["bike", "bus", "truck"]:
			continue
		var d: float = c.global_position.distance_to(pp)
		if d > 60.0 and d < 130.0:
			best = c
			break
	if best == null:
		_t_footchase(false)
		return
	best.set_meta("suspect", true)
	main.traffic_sys.crash_mode(best, "flee", 999.0)
	task = {"kind": "carchase", "car": best, "t": 0.0, "pos": best.global_position, "state": "chase", "suspect": null, "slow_t": 0.0, "far_t": 0.0, "nodes": [],
		"title": "PERSEGUIÇÃO", "desc": "Suspeito em fuga num %s · pare o carro e prenda" % main.voices.KIND_NAME.get(best.kind, "carro") if main.get("voices") and "KIND_NAME" in main.voices else "Suspeito em fuga de carro · pare o carro e prenda"}

func _carchase_tick(dt: float) -> void:
	var c = task.car
	if task.state == "chase":
		if not is_instance_valid(c) or c.dead:
			# carro destruído: o motorista sai ferido e se rende (ou morreu junto)
			if is_instance_valid(c):
				_suspect_out(c, 0.0)
			else:
				_end_task(false, "SUSPEITO PERDIDO")
			return
		task.pos = c.global_position
		var a: Dictionary = main.traffic_sys._agent_of(c)
		var d: float = c.global_position.distance_to(main.player.global_position)
		if not a.is_empty() and d < 140.0 and a.mode != "stop":
			a.mode = "flee"
			a.mode_t = 999.0
		task.far_t = float(task.far_t) + dt if d > 200.0 else 0.0
		if float(task.far_t) > 25.0:
			_end_task(false, "O SUSPEITO FUGIU")
			return
		# parado perto do jogador (encurralado/batido) ou carro muito danificado: desce
		var spd: float = c.linear_velocity.length()
		task.slow_t = float(task.slow_t) + dt if (spd < 3.0 and d < 25.0) else 0.0
		if float(task.slow_t) > 1.6 or c.get("hp") != null and float(c.hp) < 35.0:
			_suspect_out(c, 0.35)
		return
	_suspect_tick(dt)

## o motorista desce: se rende ou reage atirando (chance `fight`)
func _suspect_out(c, fight: float) -> void:
	var info: Dictionary = main.traffic_sys.release(c)
	if info.get("drv") != null and is_instance_valid(info.drv):
		info.drv.queue_free()
	c.throttle = 0.0
	c.brake_in = 1.0
	var pos: Vector3 = c.global_position + c.global_transform.basis.x * (c.body_size.x * 0.5 + 0.9)
	pos.y = main.ground_at(pos + Vector3(0, 1.0, 0), [c.get_rid()])
	task.state = "out"
	if rng.randf() < fight:
		var t := _mk_thug(pos)
		t.target = main.player
		task.suspect = t
		task.thug = true
	else:
		var p := _mk_ped(pos)
		_surrender(p)
		task.suspect = p
		task.thug = false
	task.nodes.append(task.suspect)
	task.pos = pos
	main.hud.alert("O suspeito desceu do carro!", Color(1.0, 0.9, 0.5), 3.0)

## rendido: parado de mãos para cima (modo "clerk" = não foge sozinho como o "handsup" comum)
func _surrender(p) -> void:
	p.flee = 0.0
	p.mode = "clerk"
	p.mode_t = 9999.0
	p.speed = 0.0
	p.set_meta("surr", true)
	if p.body:
		p.body.arm_pose = "handsup"

## depois de descer: preso (algemado) → levar à delegacia; morto → paga menos
func _suspect_tick(dt: float) -> void:
	var s = task.suspect
	if task.get("cuffed", false):
		return
	if s == null or not is_instance_valid(s) or s.down or float(s.hp) <= 0.0:
		_pay(150, "SUSPEITO NEUTRALIZADO")
		_end_task(true, "")
		return
	task.pos = s.global_position
	# capanga que perdeu muita vida se rende
	if task.get("thug", false) and float(s.hp) < 45.0:
		var pos: Vector3 = s.global_position
		s.queue_free()
		var p := _mk_ped(pos)
		_surrender(p)
		task.suspect = p
		task.nodes.append(p)
		task.thug = false
		main.hud.alert("Ele se rendeu!", Color(0.5, 1.0, 0.6), 2.0)

func _cuff_target(p: Vector3):
	if task.get("cuffed", false):
		return null
	var cands: Array = task.get("cuffables", [])
	if task.get("suspect") != null:
		cands = cands + [task.suspect]
	for s in cands:
		if s != null and is_instance_valid(s) and s is Ped and not s.down and s.has_meta("surr") and p.distance_to(s.global_position) < 2.2:
			return s
	return null

func _cuff() -> void:
	var s = _cuff_target(main.player.global_position)
	if s == null:
		return
	main.player.body.pose = "pull"
	main.player.body.pose_t = 0.0
	main.audio.play("click", s.global_position, -2.0)
	main.audio.play("door", s.global_position, -10.0)
	main.peds.erase(s)
	s.queue_free()
	if task.kind in ["carchase", "footchase"]:
		task.cuffed = true
		task.deliver = true
		task.state = "deliver"
		prisoners += 1
		var st: Dictionary = main.city.station
		task.pos = st.front if not st.is_empty() else main.city.police_pos
		main.hud.alert("Preso algemado! Leve-o à delegacia na viatura", Color(0.5, 1.0, 0.6), 4.0)
	else:
		_pay(task.get("pay_arrest", 350), "PRESO · LEVADO PELO APOIO")
		_end_task(true, "")

func _deliver_tick() -> void:
	var pv = main.player.vehicle
	if pv == null or pv != veh:
		return
	if pv.global_position.distance_to(task.pos) < 14.0 and pv.linear_velocity.length() < 3.0:
		if duty == "cop":
			_pay(550 + maxi(0, 300 - int(task.t) * 2), "PRESO ENTREGUE NA DELEGACIA")
			prisoners = 0
		else:
			var n: int = int(task.get("saved", 0))
			var dead_n: int = int(task.get("bodies", 0))
			_pay(n * 320 + dead_n * 120 + maxi(0, 200 - int(task.t)), "PACIENTES ENTREGUES (%d)" % (n + dead_n))
			patients = 0
		_end_task(true, "")

## perseguição a pé (ou preso fugido da delegacia)
func _t_footchase(escape: bool) -> void:
	# foge pela calçada em volta de uma quadra (o laço dos pedestres): não atravessa prédio
	var pp: Vector3 = main.player.global_position
	var from: Vector3 = main.city.station.front if escape and not main.city.station.is_empty() else pp
	var best: Array = []
	var bk := 0
	for k in 30:
		var lp: Array = main.city.walk_loops[rng.randi() % main.city.walk_loops.size()]
		var j := rng.randi() % lp.size()
		var d: float = lp[j].distance_to(from)
		var ok: bool = (d < 40.0) if escape else (d > 45.0 and d < 100.0)
		if ok:
			best = lp
			bk = j
			break
	if best.is_empty():
		best = main.city.walk_loops[0]
	var pos: Vector3 = best[bk]
	var cols := [Color(1.0, 0.45, 0.05), Color(1.0, 0.45, 0.05)] if escape else []
	var p := _mk_ped(pos, cols)
	p.loop = best.duplicate()
	p.idx = bk
	p.cross_to = Vector3.INF
	p.speed = 1.75
	task = {"kind": "footchase", "t": 0.0, "pos": pos, "suspect": p, "nodes": [p], "state": "run", "limit": 180.0, "fail": "O FUGITIVO ESCAPOU",
		"title": "FUGA DA DELEGACIA" if escape else "PERSEGUIÇÃO A PÉ", "desc": ("Preso fugiu de macacão laranja" if escape else "Suspeito de assalto correndo") + " · alcance e algeme"}

func _footchase_tick(dt: float) -> void:
	var s = task.suspect
	if task.get("cuffed", false):
		return
	if s == null or not is_instance_valid(s) or s.down:
		_pay(120, "FUGITIVO NEUTRALIZADO")
		_end_task(true, "")
		return
	task.pos = s.global_position
	var d: float = s.global_position.distance_to(main.player.global_position)
	if task.state == "run":
		if d < 45.0:
			s.flee = 5.0       # corre do jogador
			# vira para o outro lado da quadra se estiver correndo na direção do jogador
			task.rev_t = float(task.get("rev_t", 0.0)) - dt
			var n: int = s.loop.size()
			var nxt: Vector3 = s.loop[(s.idx + 1) % n]
			var away: Vector3 = s.global_position - main.player.global_position
			if float(task.rev_t) <= 0.0 and d > 4.0 and (nxt - s.global_position).normalized().dot(away.normalized()) < -0.4:
				task.rev_t = 3.0
				var old: int = s.idx
				var lr: Array = s.loop.duplicate()
				lr.reverse()
				s.loop = lr
				s.idx = posmod(n - 2 - old, n)
		# alcançado (a pé, colado) ou cansou: rende
		if d < 1.8 and main.player.vehicle == null:
			task.state = "caught"
			main.player.body.pose = "tackle"
			main.player.body.pose_t = 0.0
			_surrender(s)
			main.hud.alert("Rendido! Toque em ALGEMAR", Color(0.5, 1.0, 0.6), 2.0)
		elif float(task.t) > 70.0 and d < 20.0:
			task.state = "caught"
			_surrender(s)

## briga de rua: dois NPCs se batendo; ao chegar, os dois se rendem (algeme um)
func _t_fight() -> void:
	var pos := _spot(50.0, 110.0)
	var a := _mk_ped(pos)
	var b := _mk_ped(pos + Vector3(1.1, 0, 0.2))
	for p in [a, b]:
		p.speed = 0.0
		p.mode = "clerk"
		p.mode_t = 9999.0
	task = {"kind": "fight", "t": 0.0, "pos": pos, "nodes": [a, b], "a": a, "b": b, "state": "fight", "limit": 160.0, "fail": "A BRIGA ACABOU SEM VOCÊ", "pay_arrest": 320,
		"title": "BRIGA DE RUA", "desc": "Dois homens brigando na calçada · separe e prenda", "cuffables": []}

func _fight_tick(dt: float) -> void:
	var a = task.a
	var b = task.b
	if not is_instance_valid(a) or not is_instance_valid(b) or a.down or b.down:
		_pay(100, "BRIGA ENCERRADA")
		_end_task(true, "")
		return
	if task.state == "fight":
		# se batendo: viram um para o outro e trocam socos
		var to: Vector3 = b.global_position - a.global_position
		a.body.rotation.y = atan2(to.x, to.z)
		b.body.rotation.y = atan2(-to.x, -to.z)
		if int(task.t * 2.5) != int((task.t - dt) * 2.5):
			var w = a if rng.randf() < 0.5 else b
			w.body.punch_kind = rng.randi() % 3
			w.body.punch_t = 0.3
			main.audio.play("punch", w.global_position, -6.0)
		if a.global_position.distance_to(main.player.global_position) < 7.0:
			task.state = "stop"
			_surrender(a)
			_surrender(b)
			task.cuffables = [a, b]
			main.hud.alert("POLÍCIA! Os dois se renderam · algeme um deles", Color(0.5, 1.0, 0.6), 3.0)

## tiroteios: tentativa de homicídio, refém e assalto (com policiais de apoio no assalto)
func _t_shoot(kind: String) -> void:
	var pos: Vector3
	var title := ""
	var desc := ""
	var nodes := []
	var thugs := []
	var victim = null
	if kind == "robbery":
		var shops: Array = main.city.shops.filter(func(s): return s.type in ["gas", "shop24", "shop24b"])
		if shops.is_empty():
			_t_footchase(false)
			return
		var sh: Dictionary = shops[rng.randi() % shops.size()]
		pos = sh.pos
		title = "ASSALTO EM ANDAMENTO"
		desc = "Bandidos armados na %s · o apoio já está indo" % ("conveniência do posto" if sh.type == "gas" else "loja 24h")
		var fwd: Vector3 = (sh.pos - sh.get("center", sh.pos + Vector3(0, 0, 1))).normalized()
		for k in 3:
			var t := _mk_thug(sh.pos + fwd * rng.randf_range(1.5, 5.0) + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-1, 1)), 95.0)
			thugs.append(t)
		# 2 policiais de apoio chegam pela rua e trocam tiro com eles
		for k in 2:
			var cp := Cop.new()
			main.add_child(cp)
			cp.setup(rng.randi(), "cop")
			cp.global_position = sh.pos + fwd * 16.0 + Vector3(-3.0 + k * 6.0, 0.3, 0)
			cp.shot_player.connect(main.combat._on_cop_shot)
			main.police.patrol_cops.append(cp)
			cp.set_meta("ally", true)
			cp.hp = 300.0
			nodes.append(cp)
	else:
		pos = _spot(50.0, 110.0)
		victim = _mk_ped(pos + Vector3(1.6, 0, 0))
		victim.speed = 0.0
		victim.mode = "clerk"
		victim.mode_t = 9999.0
		victim.body.arm_pose = "handsup" if kind == "hostage" else "cower"
		nodes.append(victim)
		var t := _mk_thug(pos, 120.0)
		thugs.append(t)
		title = "REFÉM" if kind == "hostage" else "TENTATIVA DE HOMICÍDIO"
		desc = "Homem armado com um refém · cuidado com o tiro" if kind == "hostage" else "Homem armado ameaçando um morador"
	nodes.append_array(thugs)
	task = {"kind": kind, "t": 0.0, "pos": pos, "nodes": nodes, "thugs": thugs, "victim": victim, "state": "go", "limit": 240.0, "fail": "A OCORRÊNCIA TERMINOU SEM VOCÊ", "pay_arrest": 450,
		"title": title, "desc": desc, "cuffables": [], "dead_n": 0}

func _shoot_tick(dt: float) -> void:
	var near: bool = main.player.global_position.distance_to(task.pos) < 45.0
	var alive := []
	for t in task.thugs:
		if is_instance_valid(t) and not t.down and float(t.hp) > 0.0:
			alive.append(t)
	var victim = task.victim
	var allies: Array = task.nodes.filter(func(n): return is_instance_valid(n) and n is Cop and n.has_meta("ally") and not n.down)
	for t in alive:
		if near or not allies.is_empty():
			t.target = main.player if (allies.is_empty() or int(task.t * 0.5 + t.get_instance_id()) % 2 == 0) and near else (allies[0] if not allies.is_empty() else null)
		# rende com pouca vida (vira preso a algemar)
		if float(t.hp) < 40.0 and task.kind != "robbery":
			var pos: Vector3 = t.global_position
			t.queue_free()
			var p := _mk_ped(pos)
			_surrender(p)
			task.nodes.append(p)
			task.cuffables.append(p)
			alive.erase(t)
			main.hud.alert("Ele largou a arma e se rendeu!", Color(0.5, 1.0, 0.6), 2.0)
	for cp in allies:
		cp.target = alive[0] if not alive.is_empty() else null
		cp.alt_target = cp.target
	if victim != null:
		if not is_instance_valid(victim) or victim.down:
			_end_task(false, "A VÍTIMA MORREU")
			return
		if task.kind == "homicide" and not alive.is_empty() and not near:
			alive[0].target = victim       # sem a polícia por perto ele vai matar
	var cuff_left: bool = task.cuffables.any(func(p): return is_instance_valid(p) and not p.down)
	if alive.is_empty() and not cuff_left:
		var base: int = {"robbery": 700, "hostage": 650, "homicide": 450}[task.kind]
		_pay(base, {"robbery": "ASSALTO CONTIDO", "hostage": "REFÉM SALVO", "homicide": "MORADOR SALVO"}[task.kind])
		_end_task(true, "")

## gatinho preso no alto de uma árvore
func _t_animal() -> void:
	var pp: Vector3 = main.player.global_position
	var trees: Array = main.city.props.filter(func(pr): return pr.type == "tree" and pr.alive and pr.pos.distance_to(pp) > 50.0 and pr.pos.distance_to(pp) < 180.0)
	if trees.is_empty():
		_t_footchase(false)
		return
	var tr: Dictionary = trees[rng.randi() % trees.size()]
	var cat := Node3D.new()
	var col := Color(0.95, 0.6, 0.2) if rng.randf() < 0.5 else Color(0.2, 0.2, 0.22)
	for b in [[Vector3(0.18, 0.16, 0.34), Vector3(0, 0, 0)], [Vector3(0.16, 0.15, 0.15), Vector3(0, 0.1, 0.2)], [Vector3(0.04, 0.05, 0.03), Vector3(-0.05, 0.2, 0.22)], [Vector3(0.04, 0.05, 0.03), Vector3(0.05, 0.2, 0.22)], [Vector3(0.03, 0.03, 0.26), Vector3(0, 0.08, -0.26)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b[0]
		mi.mesh = bm
		mi.position = b[1]
		mi.material_override = M.plain(col, 0.8)
		cat.add_child(mi)
	main.add_child(cat)
	cat.global_position = tr.pos + Vector3(0.4, 3.6 * float(tr.get("sc", 1.0)), 0)
	task = {"kind": "animal", "t": 0.0, "pos": Vector3(tr.pos.x, 0.3, tr.pos.z), "nodes": [cat], "cat": cat, "limit": 200.0, "fail": "A DONA DESISTIU DE ESPERAR",
		"title": "ANIMAL PRESO", "desc": "Gatinho preso no alto de uma árvore · resgate"}

func _animal_tick(dt: float) -> void:
	var cat: Node3D = task.cat
	if is_instance_valid(cat):
		cat.rotation.y = sin(task.t * 1.3) * 0.6
		if int(task.t) % 3 == 0 and int(task.t - dt) % 3 != 0 and cat.global_position.distance_to(main.player.global_position) < 40.0:
			main.audio.play("whine", cat.global_position, -6.0)

func _hold_check() -> void:
	if _hold < 2.2:
		return
	_hold = 0.0
	match task.get("kind", ""):
		"animal":
			_pay(260, "GATINHO RESGATADO")
			_end_task(true, "")
		"injured", "accident":
			_load_victim()

# ================================================================= SOCORRISTA
func _victim_node(pos: Vector3, dead: bool) -> Humanoid:
	var h := Humanoid.new()
	var skins := [Color(0.86, 0.66, 0.5), Color(0.55, 0.38, 0.25), Color(0.95, 0.8, 0.68)]
	h.build(Color.from_hsv(rng.randf(), 0.5, 0.7), Color(0.15, 0.17, 0.25), skins[rng.randi() % 3], Color(0.08, 0.06, 0.05), {})
	main.add_child(h)
	h.add_to_group("tmp")
	var yaw := rng.randf() * TAU
	h.global_position = pos + Vector3(0, 0.12, 0)
	h.rotation = Vector3(-PI * 0.5, yaw, 0)
	h.set_far(60.0)
	if dead:
		var FX = preload("res://scripts/fx.gd")
		FX.blood_pool(main, pos + Vector3(0, 0.05, 0))
	return h

## ferido na calçada (ou acidente: 2 carros batidos com feridos e mortos)
func _t_injured(accident: bool) -> void:
	var pos := _spot(70.0, 170.0)
	var victims := []
	var nodes := []
	if accident:
		var rp: Vector3 = main.road_snap(pos)
		for k in 2:
			var c = main._spawn_car(rp + Vector3(k * 3.2 - 1.6, 0.8, k * 1.2), rng.randf() * TAU, Color.from_hsv(rng.randf(), 0.6, 0.7))
			c.parked = true
			c.take_damage(c.hp * 0.6)
			c.call_deferred("bump_dent", rp + Vector3(0, 0.6, 0.6 - k * 1.2), 14.0)
			c.call_deferred("break_glass")
			nodes.append(c)
		var n_alive := 1 + rng.randi() % 2
		var n_dead := rng.randi() % 3
		for k in n_alive + n_dead:
			var ang := rng.randf() * TAU
			var vp := rp + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(4.5, 7.0) + Vector3(0, 0.2, 0)
			vp.y = main.ground_at(vp + Vector3(0, 1.5, 0))
			var h := _victim_node(vp, k >= n_alive)
			victims.append({"node": h, "dead": k >= n_alive, "loaded": false})
			nodes.append(h)
		pos = rp
	else:
		var h := _victim_node(pos, false)
		victims.append({"node": h, "dead": false, "loaded": false})
		nodes.append(h)
	task = {"kind": "accident" if accident else "injured", "t": 0.0, "pos": pos, "nodes": nodes, "victims": victims, "limit": 210.0 if accident else 160.0, "fail": "O PACIENTE NÃO RESISTIU",
		"saved": 0, "bodies": 0, "title": "ACIDENTE DE TRÂNSITO" if accident else "PESSOA FERIDA",
		"desc": ("Batida com vítimas · socorra os feridos e recolha os corpos" if accident else "Pedestre ferido na calçada · leve ao hospital")}

func _near_victim(p: Vector3):
	if task.is_empty():
		return null
	for v in task.get("victims", []):
		if not v.loaded and is_instance_valid(v.node) and p.distance_to(v.node.global_position) < 2.6:
			return v
	return null

func _load_victim() -> void:
	var v = _near_victim(main.player.global_position)
	if v == null:
		return
	if veh.global_position.distance_to(main.player.global_position) > 18.0:
		main.hud.alert("Traga a ambulância para mais perto", Color(1.0, 0.6, 0.4), 2.5)
		return
	v.loaded = true
	v.node.queue_free()
	patients += 1
	if v.dead:
		task.bodies = int(task.bodies) + 1
	else:
		task.saved = int(task.saved) + 1
	main.audio.play("door", veh.global_position, -4.0)
	var left: int = task.victims.filter(func(q): return not q.loaded).size()
	if left == 0:
		var hs: Dictionary = main.city.hospital
		task.pos = hs.ambulances[0][0] if not hs.is_empty() and hs.ambulances.size() > 0 else main.city.hospital_pos
		task.deliver = true
		task.limit = float(task.t) + 150.0
		main.hud.alert("Todos na ambulância! Vá para o hospital", Color(0.5, 1.0, 0.6), 3.5)
	else:
		main.hud.alert("Falta(m) %d" % left, Color(1, 1, 1), 2.0)

func _injured_tick(dt: float) -> void:
	# gemendo
	if int(task.t) % 4 == 0 and int(task.t - dt) % 4 != 0:
		for v in task.victims:
			if not v.loaded and not v.dead and is_instance_valid(v.node) and v.node.global_position.distance_to(main.player.global_position) < 30.0:
				main.audio.play("scream", v.node.global_position, -14.0)
				break

## tentativa de suicídio: alguém na beira de um terraço; chegar a tempo e conversar
func _t_suicide() -> void:
	var pp: Vector3 = main.player.global_position
	var roofs: Array = main.city.rooftops.filter(func(r): return r.entry.distance_to(pp) > 50.0 and r.entry.distance_to(pp) < 260.0)
	if roofs.is_empty():
		_t_injured(false)
		return
	var rt: Dictionary = roofs[rng.randi() % roofs.size()]
	var rc: Rect2 = rt.rect
	# beira do terraço do lado da rua (onde fica a portaria)
	var e: Vector3 = rt.entry
	var edge := Vector3(clampf(e.x, rc.position.x + 1.0, rc.end.x - 1.0), rt.top.y, clampf(e.z, rc.position.y + 1.0, rc.end.y - 1.0))
	var p := _mk_ped(edge + Vector3(0, 0.4, 0))
	p.speed = 0.0
	p.mode = "clerk"
	p.mode_t = 9999.0
	var out: Vector3 = Vector3(e.x - rt.top.x, 0, e.z - rt.top.z).normalized()
	p.body.rotation.y = atan2(out.x, out.z)
	task = {"kind": "suicide", "t": 0.0, "pos": rt.entry, "roof": rt, "npc": p, "nodes": [p], "state": "edge", "limit": 120.0, "fail": "", "hits": 0, "miss": 0, "pw": 0.0, "zc": 0.5,
		"title": "TENTATIVA DE SUICÍDIO", "desc": "Pessoa na beira de um terraço · suba (portaria) e converse"}

func _suicide_tick(dt: float) -> void:
	var p = task.npc
	if not is_instance_valid(p):
		_end_task(false, "")
		return
	var rt: Dictionary = task.roof
	var on_roof: bool = main.player.global_position.y > rt.top.y - 1.0 and rt.rect.grow(1.0).has_point(Vector2(main.player.global_position.x, main.player.global_position.z))
	task.pos = p.global_position if on_roof else rt.entry
	if task.state == "talk":
		task.pw = 0.5 - 0.5 * cos(task.t * 3.1)
	if float(task.t) > float(task.limit) - 0.5 and task.state != "jump":
		# atrasou: pula
		task.state = "jump"
		task.limit = float(task.t) + 6.0
		task.fail = "VOCÊ CHEGOU TARDE DEMAIS..."
		p.mode = ""
		var out: Vector3 = Vector3(rt.entry.x - rt.top.x, 0, rt.entry.z - rt.top.z).normalized()
		p.global_position += out * 1.6
		p.knock(out * 3.0 + Vector3(0, 1.0, 0), 0.0)
		main.audio.play("scream", p.global_position, 0.0)

func _talk_tap() -> void:
	if task.get("kind", "") != "suicide":
		return
	if task.state == "edge":
		task.state = "talk"
		task.t0 = task.t
		return
	var ok: bool = absf(float(task.pw) - float(task.zc)) < 0.08
	if ok:
		task.hits = int(task.hits) + 1
		if main.get("voices"):
			main.voices.say(task.npc, "scared", 1.0)
	else:
		task.miss = int(task.miss) + 1
	task.zc = rng.randf_range(0.25, 0.8)
	if int(task.hits) >= 3:
		var p = task.npc
		p.body.arm_pose = ""
		_pay(600, "VIDA SALVA")
		_end_task(true, "")
	elif int(task.miss) >= 3:
		task.limit = float(task.t) + 0.6      # piorou: ele pula

## afogamento no mar: resgate com o helicóptero do hospital
func _t_drowning() -> void:
	var w2 = main.world2
	var z := rng.randf_range(-300.0, 300.0)
	var pos := Vector3(w2.SHORE_X + rng.randf_range(160.0, 360.0), w2.WATER_Y - 0.3, z)
	var p := _mk_ped(pos)
	p.mode = "swim"
	p.speed = 0.2
	p.swim_y = pos.y
	p.loop = [pos, pos + Vector3(0.6, 0, 0)]
	p.global_position = pos
	task = {"kind": "drowning", "t": 0.0, "pos": pos, "npc": p, "nodes": [p], "state": "sea", "limit": 150.0, "fail": "A VÍTIMA SE AFOGOU",
		"saved": 0, "bodies": 0, "title": "AFOGAMENTO", "desc": "Banhista se afogando no mar · voe baixo sobre ele"}

func _drown_tick(dt: float) -> void:
	var p = task.npc
	if task.state == "sea":
		if not is_instance_valid(p):
			_end_task(false, "A VÍTIMA SE AFOGOU")
			return
		task.pos = p.global_position
		p.swim_y = main.world2.WATER_Y - 0.55 - absf(sin(task.t * 2.0)) * 0.45     # afunda e volta
		if int(task.t * 2.0) % 3 == 0 and int((task.t - dt) * 2.0) % 3 != 0:
			main.audio.play("splash", p.global_position, -10.0)
		var hv = main.player.vehicle
		if hv == veh and hv != null:
			var d := Vector2(hv.global_position.x - p.global_position.x, hv.global_position.z - p.global_position.z).length()
			var h: float = hv.global_position.y - main.world2.WATER_Y
			task.rope = d < 14.0 and h < 16.0
			if task.rope:
				task.rope_t = float(task.get("rope_t", 0.0)) + dt
				if float(task.rope_t) > 2.0:
					main.peds.erase(p)
					p.queue_free()
					task.npc = null
					task.saved = 1
					patients += 1
					task.state = "fly"
					task.deliver = true
					var hs: Dictionary = main.city.hospital
					task.pos = hs.heli if not hs.is_empty() else main.city.hospital_pos
					task.limit = float(task.t) + 160.0
					main.hud.alert("Vítima a bordo! Pouse no heliponto do hospital", Color(0.5, 1.0, 0.6), 3.5)
			else:
				task.rope_t = 0.0

# ================================================================= navegação / HUD
func target():
	if task.is_empty():
		return null
	return task.pos

func blips() -> Array:
	var out := []
	if task.is_empty():
		return out
	var col := Color(1.0, 0.2, 0.2) if duty == "cop" else Color(1.0, 0.95, 0.95)
	out.append({"pos": task.pos, "col": col, "icon": "cp"})
	return out

func _draw() -> void:
	if duty == "":
		return
	var s := _cv.size
	var f := ThemeDB.fallback_font
	var head := ("POLÍCIA" if duty == "cop" else "SOCORRO") + " · $%d" % earned
	var line := "aguardando chamado..." if task.is_empty() else str(task.title)
	if not task.is_empty() and task.has("limit"):
		line += " · %ds" % maxi(0, int(float(task.limit) - float(task.t)))
	if not task.is_empty() and task.get("deliver", false):
		line += " · " + ("leve à DELEGACIA" if duty == "cop" else "leve ao HOSPITAL")
	_cv.draw_rect(Rect2(s.x * 0.5 - 280, 156, 560, 58), Color(0.05, 0.1, 0.25, 0.75) if duty == "cop" else Color(0.3, 0.05, 0.05, 0.75))
	_cv.draw_string(f, Vector2(s.x * 0.5 - 280, 180), head, HORIZONTAL_ALIGNMENT_CENTER, 560, 20, Color(1, 1, 1))
	_cv.draw_string(f, Vector2(s.x * 0.5 - 280, 206), line, HORIZONTAL_ALIGNMENT_CENTER, 560, 20, Color(1.0, 0.9, 0.5))
	if not task.is_empty() and task.kind == "suicide" and task.state == "talk":
		var PL := preload("res://scripts/places.gd")
		PL.timing_bar(_cv, float(task.pw), float(task.zc), 0.16, "CONVERSANDO · %d/3 · erros %d/3" % [int(task.hits), int(task.miss)])
	if _hold > 0.0:
		var w := 300.0
		var r := Rect2(s.x * 0.5 - w * 0.5, s.y * 0.7, w, 18)
		_cv.draw_rect(r, Color(0, 0, 0, 0.6))
		_cv.draw_rect(Rect2(r.position, Vector2(w * clampf(_hold / 2.2, 0, 1), 18)), Color(0.4, 1.0, 0.5))
	# corda do helicóptero
	if not task.is_empty() and task.kind == "drowning" and task.get("rope", false):
		_cv.draw_string(f, Vector2(0, s.y * 0.66), "SEGURE A POSIÇÃO · içando...", HORIZONTAL_ALIGNMENT_CENTER, s.x, 28, Color(0.5, 1.0, 0.6))
