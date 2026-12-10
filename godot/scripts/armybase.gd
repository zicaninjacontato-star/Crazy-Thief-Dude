extends Node3D
## Base militar (Lote 24): soldados de guarda e patrulhando. Entrar = aviso pelo rádio; ficar lá dentro
## ou atirar = fogo. ROUBAR um veículo militar ou MATAR alguém lá dentro = 5 estrelas na hora (exército).

const Cop := preload("res://scripts/cop.gd")
const W2 := preload("res://scripts/world2.gd")

var main: Node3D
var soldiers: Array = []
var state := "calm"         # calm / warn / hostile
var warn_t := 0.0
var _out_t := 0.0
var rng := RandomNumberGenerator.new()

func setup(m: Node3D) -> void:
	main = m
	rng.randomize()
	spawn_soldiers()

func _posts() -> Array:
	var r: Rect2 = W2.BASE
	var x0: float = r.position.x + 4.0
	var x1: float = r.end.x - 4.0
	var z0: float = r.position.y + 4.0
	var z1: float = r.end.y - 4.0
	var gx: float = main.world2.base_gate.x
	var hq: Vector3 = main.world2.base_hq
	var bz: Vector3 = main.world2.blitz_pos
	# [posto, ponto de patrulha]
	return [
		[Vector3(gx - 4.0, 0.3, z0 + 3.0), Vector3(gx - 4.0, 0.3, z0 + 3.5)],          # portão
		[Vector3(gx + 4.0, 0.3, z0 + 3.0), Vector3(gx + 4.0, 0.3, z0 + 3.5)],
		[Vector3(hq.x, 0.3, hq.z - 9.0), Vector3(hq.x + 2.0, 0.3, hq.z - 9.0)],         # porta do comando
		[Vector3(hq.x - 6.0, 0.3, hq.z + 3.0), Vector3(hq.x - 3.0, 0.3, hq.z + 3.0)],   # dentro (operações)
		[Vector3(x1 - 16.0, 0.3, z1 - 22.0), Vector3(x1 - 24.0, 0.3, z1 - 22.0)],       # hangar
		[Vector3(x0 + 18.0, 0.3, z0 + 26.0), Vector3(x0 + 30.0, 0.3, z0 + 26.0)],       # heliponto
		[Vector3(x0 + 40.0, 0.3, z0 + 40.0), Vector3(x1 - 30.0, 0.3, z0 + 40.0)],       # patrulha no pátio
		[Vector3(x0 + 36.0, 0.3, z1 - 20.0), Vector3(x0 + 80.0, 0.3, z1 - 20.0)],       # barracas
		[Vector3(x0 + 2.0, 7.4, z0 + 2.0), Vector3(x0 + 2.2, 7.4, z0 + 2.0)],           # torres
		[Vector3(x1 - 2.0, 7.4, z1 - 2.0), Vector3(x1 - 2.2, 7.4, z1 - 2.0)],
		# Lote 55: blitz na cabeceira da ponte
		[bz + Vector3(-7.0, 0, -4.0), bz + Vector3(-7.0, 0, -9.0)],
		[bz + Vector3(7.0, 0, -5.0), bz + Vector3(10.0, 0, -5.0)],
		[bz + Vector3(-3.0, 0, -8.0), bz + Vector3(4.0, 0, -8.0)],
	]

func spawn_soldiers() -> void:
	for s in soldiers:
		if is_instance_valid(s):
			s.queue_free()
	soldiers.clear()
	state = "calm"
	for pp in _posts():
		var sd := Cop.new()
		main.add_child(sd)
		sd.setup(rng.randi(), "soldier")
		sd.global_position = pp[0]
		sd.patrol = [pp[0], pp[1]]
		sd.accuracy = 0.55
		sd.shot_player.connect(main.combat._on_cop_shot)
		sd.died.connect(_on_soldier_died)
		sd.remove_from_group("tmp")
		soldiers.append(sd)

func inside(p: Vector3) -> bool:
	return W2.BASE.grow(-1.0).has_point(Vector2(p.x, p.z)) and p.y < 20.0

func _sees(from: Vector3, to: Vector3, r: float) -> bool:
	if main.ai_ignore:
		return false
	if from.distance_to(to) > r * main.stealth_k():
		return false
	var q := PhysicsRayQueryParameters3D.create(from + Vector3(0, 1.6, 0), to + Vector3(0, minf(1.2, main.eye_h()), 0), 1)
	q.exclude = [main.player.get_rid()]
	if main.player.vehicle:
		q.exclude.append(main.player.vehicle.get_rid())
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## 5 estrelas direto: o exército vem atrás (sem precisar de testemunha nem de matar policiais)
func army_alert(why: String) -> void:
	if main.ai_ignore:
		return
	main.cop_kills = maxi(main.cop_kills, main.ARMY_COP_KILLS)
	main.wanted = 5
	main.heat = main.HEAT[5]
	main.police.on_crime()
	main.police.knows = true
	main.police.last_known = main.player.global_position
	state = "hostile"
	main.hud.alert("BASE MILITAR: " + why + "!  ★★★★★", Color(1, 0.2, 0.15), 3.0)

func _on_soldier_died(_s) -> void:
	army_alert("SOLDADO ABATIDO")

func tick(dt: float) -> void:
	if main == null or main.combat.dead:
		return
	var pl = main.player
	var pp: Vector3 = pl.vehicle.global_position if pl.vehicle else pl.global_position
	var in_now: bool = inside(pp)
	soldiers = soldiers.filter(func(s): return is_instance_valid(s))
	_sleep_far(dt, pp)
	_blitz_tick(pp)
	# qualquer pessoa morta lá dentro (civil, policial) também conta
	if in_now and state != "hostile" and Time.get_ticks_msec() / 1000.0 - main.combat.last_shot_t < 0.3:
		state = "hostile"
		main.hud.alert("BASE MILITAR: TIROS! FOGO À VONTADE", Color(1, 0.2, 0.15), 2.5)
	match state:
		"calm":
			if in_now:
				for s in soldiers:
					if not s.down and _sees(s.global_position, pp, 45.0):
						state = "warn"
						warn_t = 8.0
						_out_t = 0.0
						main.audio.play("radio" if main.audio.sounds.has("radio") else "click", s.global_position, 2.0)
						main.hud.alert("EXÉRCITO: ÁREA MILITAR! SAIA AGORA", Color(1, 0.8, 0.2), 4.0)
						break
		"warn":
			for s in soldiers:
				if s.down:
					continue
				s.target = pl.vehicle if pl.vehicle else pl
				s.searching = true
				s.pref = 8.0
				s.cool = maxf(s.cool, 0.5)
			if in_now:
				_out_t = 0.0
				warn_t -= dt
				if warn_t <= 0.0:
					state = "hostile"
					main.hud.alert("EXÉRCITO: FOGO!", Color(1, 0.2, 0.15), 2.0)
			else:
				_out_t += dt
				if _out_t > 5.0:
					_calm()
		"hostile":
			for s in soldiers:
				if s.down:
					continue
				s.target = pl.vehicle if pl.vehicle else pl
				s.searching = false
			if not in_now and main.wanted < 5:
				_out_t += dt
				if _out_t > 10.0:
					_calm()
			else:
				_out_t = 0.0
	# reposição quando o jogador está longe e sem procurado
	if state == "calm" and main.wanted == 0 and pp.distance_to(Vector3(W2.BASE.get_center().x, 0, W2.BASE.get_center().y)) > 260.0 and soldiers.filter(func(s): return not s.down).size() < 5:
		spawn_soldiers()

## Lote 55: passou da cancela da blitz (na ponte, rumo à base) = 5 estrelas na hora
var _blitz_crossed := false
func _blitz_tick(pp: Vector3) -> void:
	var bz: Vector3 = main.world2.blitz_pos
	var on_bridge: bool = absf(pp.x - bz.x) < 7.0 and pp.z > bz.z + 13.0 and pp.z < W2.BASE.position.y and pp.y < 20.0
	if on_bridge and not _blitz_crossed:
		_blitz_crossed = true
		if main.wanted < 5:
			army_alert("BLITZ FURADA")
	elif not on_bridge and (pp.z < bz.z - 6.0 or absf(pp.x - bz.x) > 40.0):
		_blitz_crossed = false

func _calm() -> void:
	state = "calm"
	_out_t = 0.0
	for s in soldiers:
		if is_instance_valid(s) and not s.down:
			s.target = null
			s.searching = false

## OTIMIZAÇÃO (lote 30): longe (>{220 m}) e calmos, os guardas dormem (sem física nem IA)
var _slp_t := 0.0
func _sleep_far(dt: float, pp: Vector3) -> void:
	_slp_t -= dt
	if _slp_t > 0.0:
		return
	_slp_t = 0.5
	var far: bool = state == "calm" and _rect_d(W2.BASE, pp) > 160.0 and pp.distance_to(main.world2.blitz_pos) > 120.0
	for w in soldiers:
		if not is_instance_valid(w) or w.down:
			continue
		var pm: int = Node.PROCESS_MODE_DISABLED if far else Node.PROCESS_MODE_INHERIT
		if w.process_mode != pm:
			w.process_mode = pm

func _rect_d(r: Rect2, pp: Vector3) -> float:
	var q := Vector2(clampf(pp.x, r.position.x, r.end.x), clampf(pp.z, r.position.y, r.end.y))
	return q.distance_to(Vector2(pp.x, pp.z))
