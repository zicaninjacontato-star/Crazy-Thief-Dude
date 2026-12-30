extends Node
## Animações de entrar e sair de TODOS os veículos.
## Entrar num carro: anda até a porta → (trancado e vazio: quebra o vidro com o cotovelo OU mixa na
## maçaneta, sorteado) → a porta de verdade (recortada da carroceria) abre → se houver motorista, o
## jogador o puxa para fora (ele cai/foge; morto vira corpo) → entra deslizando para o banco → fecha.
## Moto: derruba o piloto (se houver) e monta com um pulo. Barco: pula para dentro. Avião/heli: sobe.
## Sair: o inverso. Os controles ficam travados durante a animação.

const Ped := preload("res://scripts/ped.gd")
const FX := preload("res://scripts/fx.gd")

var main: Node3D
var state := ""
var car = null
var t := 0.0
var dur := 0.0
var seated: Node3D
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _walk_t := 0.0
var drv_info := {}         # motorista a ser retirado {drv, cols, dead}
var _drv_from := Vector3.ZERO
var _drv_to := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var pside := false          # (Lote 63) entrando pela porta do passageiro
var _slide_to_x := 0.0        # x do banco do motorista (entrada pelo passageiro)

## porta usada na entrada (motorista ou passageiro)
func _edoor() -> Vector3:
	return car.pdoor_world() if pside else car.door_world()

func _eset(a: float) -> void:
	if pside:
		car.set_pdoor(a)
	else:
		car.set_door(a)

func busy() -> bool:
	return state != ""

func _has_door(c) -> bool:
	return c.get("door_node") != null

func _kind(c) -> String:
	return str(c.get("kind"))

func _local_door(c) -> Vector3:
	return c.global_transform.affine_inverse() * c.door_world()

# ---------------------------------------------------------------- entrar
func start_enter(c, info := {}) -> void:
	car = c
	drv_info = info
	state = "walk"
	t = 0.0
	_walk_t = 0.0
	# porta do passageiro: carro com as duas portas, sem motorista para puxar e o jogador mais
	# perto dela (do lado de lá do carro)
	pside = false
	if c is VehicleBody3D and c.has_method("has_pdoor") and c.has_pdoor() and _kind(c) not in ["moto", "bus"] \
			and (info.is_empty() or not is_instance_valid(info.get("drv"))):
		var pp: Vector3 = main.player.global_position
		pside = pp.distance_squared_to(c.pdoor_world()) < pp.distance_squared_to(c.door_world())
	main.player.velocity = Vector3.ZERO

func start_exit(c) -> void:
	car = c
	seated = main.seated
	t = 0.0
	state = "x_open"
	dur = 0.3 if _has_door(c) else 0.01
	# carro afundado: chuta a porta ou quebra o vidro para sair nadando
	if c.has_meta("sink_t") and c.global_position.y + 0.8 < main.world2.WATER_Y:
		state = "x_kick"
		dur = 1.2
		seated.pose = "kick"
		return
	_flip_exit(c)

## Lote 45: carro capotado. De lado com a porta do motorista no chão = passa para o banco do
## passageiro e sai por cima; de cabeça para baixo (as duas portas presas) = sai pelo para-brisa,
## chutando até quebrar se ainda estiver inteiro.
var _kicks := 0
func _flip_exit(c) -> void:
	if not (c is VehicleBody3D) or _kind(c) in ["moto", "bus"]:
		return
	var up: Vector3 = c.global_transform.basis.y
	if up.y > 0.4:
		return
	var sd: Vector3 = c.global_transform.basis.x       # lado da porta do motorista
	if up.y < -0.45:
		_kicks = 0
		if seated:
			seated.pose = "kick"
		_go("x_wkick", 1.9 if _windshield_ok(c) else 0.3)
	elif sd.y < -0.45:
		_from = seated.position if seated else Vector3.ZERO
		_to = _from + Vector3(-c.seat.x * 2.0 - 0.1, 0.25, 0.0)
		_go("x_pass", 0.9)
	else:
		_go("x_up", 0.6)

func _windshield_ok(c) -> bool:
	return c.get("_glass_hits") != null and int(c._glass_hits) < 2

## ponto no chão ao lado do carro capotado (dir = direção no mundo para onde sai)
func _flip_out_pos(c, dir: Vector3, dist: float) -> Vector3:
	dir.y = 0.0
	if dir.length() < 0.1:
		dir = Vector3.RIGHT
	var p: Vector3 = c.global_position + dir.normalized() * dist
	p.y = main.ground_at(p, [c.get_rid()], 2.0) + 0.6
	return p

## pular do carro em movimento: abre a porta, se joga para fora e rola no chão
func start_jump(c) -> void:
	car = c
	seated = main.seated
	t = 0.0
	state = "x_jump"
	dur = 0.5
	_from = seated.position
	_to = _local_door(c) + Vector3(0.35, 0.15, 0)
	_to.y = seated.position.y + 0.15

func _go(s: String, d: float) -> void:
	state = s
	t = 0.0
	dur = d

func tick(dt: float) -> void:
	if state == "":
		return
	if car == null or not is_instance_valid(car):
		state = ""
		if main.player.body:
			main.player.body.pose = ""
		return
	t += dt
	var p = main.player
	var k := clampf(t / maxf(dur, 0.001), 0.0, 1.0)
	match state:
		"walk":
			var dp: Vector3 = _edoor()
			# do outro lado do carro (ex.: motorista para puxar): contorna pela frente/traseira
			# em vez de atravessar a lataria e "teleportar" para a porta
			var lp: Vector3 = car.global_transform.affine_inverse() * p.global_position
			var ld: Vector3 = car.global_transform.affine_inverse() * dp
			var hw: float = car.body_size.x * 0.5 + 0.75 if car.get("body_size") != null else 1.6
			var hl: float = car.body_size.z * 0.5 + 0.8 if car.get("body_size") != null else 3.0
			if signf(lp.x) != signf(ld.x) and absf(lp.x) > 0.25:
				var cz: float = hl if lp.z > 0.0 else -hl
				# ao lado do carro: vai até a quina do próprio lado; já na frente/atrás: quina do lado da porta
				var cx: float = signf(lp.x) * hw if absf(lp.z) < hl - 0.3 else signf(ld.x) * hw
				dp = car.global_transform * Vector3(cx, 0.0, cz)
			var to: Vector3 = dp - p.global_position
			to.y = 0
			_walk_t += dt
			if (to.length() < 0.35 and dp.distance_to(_edoor()) < 0.5) or _walk_t > 4.0:
				_at_door()
				return
			var v := to.normalized() * minf(4.5, to.length() * 6.0)
			p.velocity = Vector3(v.x, p.velocity.y - 18.0 * dt, v.z)
			p.move_and_slide()
			p.body.rotation.y = atan2(to.x, to.z)
			p.body.animate(v.length(), dt)
		"force":
			# quebrando o vidro (cotovelo) ou mixa na maçaneta
			p.body.pose_t = k
			p.body.animate(0, dt)
			if p.body.pose == "break" and t >= dur * 0.5 and not car.unlocked:
				car.unlocked = true
				FX.sparks(main, car.global_transform * Vector3(car.body_size.x * (-0.5 if pside else 0.5), 1.15, car.seat.z))
				main.audio.play("crash", car.global_position, -4.0)
				if main.police.seen_by_cop(car.global_position):
					main._add_wanted(1)
			if t >= dur:
				car.unlocked = true
				p.body.pose = ""
				_open_door()
		"open0":
			_eset(k)
			p.body.animate(0, dt)
			if t >= dur:
				if not drv_info.is_empty() and is_instance_valid(drv_info.get("drv")):
					_begin_pull()
				else:
					_begin_in()
		"pull":
			p.body.pose = "pull"
			p.body.pose_t = k
			p.body.animate(0, dt)
			var h: Node3D = drv_info.drv
			if is_instance_valid(h):
				h.global_position = _drv_from.lerp(_drv_to, k) + Vector3(0, sin(k * PI) * 0.25, 0)
				if k > 0.35 and h.sitting:
					h.sitting = false
					h.slumped = false
				h.animate(0.5 if k < 0.8 else 0.0, dt)
			if t >= dur:
				p.body.pose = ""
				_drop_driver()
				_begin_in()
		"in":
			var e := k * k * (3.0 - 2.0 * k)
			var pos := _from.lerp(_to, e)
			var kind := _kind(car)
			if kind in ["moto", "boat"]:
				pos.y += sin(k * PI) * (0.55 if kind == "moto" else 0.9)
			elif kind in ["plane", "heli"]:
				pos.y = lerpf(_from.y, _to.y, minf(1.0, k * 1.5))
			seated.position = pos
			if k > 0.45 and not seated.sitting:
				seated.sitting = true
				seated.animate(0, 0)
			if t >= dur:
				seated.position = _to
				if pside:
					_go("slide", 0.75)
				else:
					_go("close", 0.3 if _has_door(car) else 0.01)
		"slide":
			# (Lote 63) entrou pelo passageiro: fecha a porta e passa por cima do console para o volante
			car.set_pdoor(maxf(0.0, 1.0 - k * 2.5))
			var e2 := k * k * (3.0 - 2.0 * k)
			var drv: Vector3 = _to
			drv.x = _slide_to_x
			seated.position = _to.lerp(drv, e2) + Vector3(0, sin(k * PI) * 0.12, 0)
			if t >= dur:
				car.set_pdoor(0.0)
				seated.position = drv
				pside = false
				state = ""
				main.anim_done()
		"close":
			_eset(1.0 - k)
			if t >= dur:
				_eset(0.0)
				pside = false
				state = ""
				main.anim_done()
		"x_jump":
			car.set_door(minf(1.0, k * 2.2))
			var e3 := clampf((k - 0.3) / 0.7, 0.0, 1.0)
			seated.position = _from.lerp(_to, e3)
			seated.rotation.y = PI * 0.5 * minf(1.0, k * 1.6)
			if k > 0.35 and seated.sitting:
				seated.sitting = false
				seated.crouching = true
				seated.animate(0.0, 0.0)
			if t >= dur:
				var vel: Vector3 = car.linear_velocity
				var side: Vector3 = car.global_transform.basis.x
				var c2 = car
				state = ""
				main.finish_exit(car, car.door_world() + side * 0.6 + Vector3(0, 0.5, 0))
				if main.player.body:
					main.player.body.crouching = false
				main.combat.knockdown(vel * 0.75 + side * 3.0 + Vector3(0, 2.2, 0), 2.6)
				main.audio.play("door", c2.global_position, 2.0)
				main.get_tree().create_timer(1.6).timeout.connect(func(): if is_instance_valid(c2) and c2 != main.player.vehicle: c2.set_door(0.0))
		"x_wkick":
			if seated:
				seated.pose_t = fmod(k * 3.0, 1.0)
				seated.animate(0, dt)
			if _windshield_ok(car) and t > 0.55 * (_kicks + 1):
				_kicks += 1
				main.audio.play("kick", car.global_position, 4.0)
				car.break_glass()
			if t >= dur:
				if seated:
					seated.pose = ""
				if _windshield_ok(car):
					car.break_glass()
					car.break_glass()
				# rasteja pelo para-brisa para a frente do carro
				var fw: Vector3 = car.global_transform.basis.z
				main.finish_exit(car, _flip_out_pos(car, fw, car.body_size.z * 0.5 + 1.0))
				if main.player.body:
					main.player.body.crouching = true
					main.get_tree().create_timer(0.7).timeout.connect(func(): if main.player.body: main.player.body.crouching = false)
				state = ""
		"x_pass":
			if seated:
				seated.position = _from.lerp(_to, k * k * (3.0 - 2.0 * k))
			if t >= dur:
				# porta do passageiro (virada para cima): sai por ela e desce do lado
				main.audio.play("door", car.global_position, 2.0)
				var sd2: Vector3 = -car.global_transform.basis.x
				main.finish_exit(car, _flip_out_pos(car, car.global_transform.basis.y * -1.0 + sd2 * 0.2, car.body_size.y * 0.6 + 1.2))
				state = ""
		"x_up":
			if t >= dur:
				main.audio.play("door", car.global_position, 2.0)
				main.finish_exit(car, _flip_out_pos(car, -car.global_transform.basis.y, car.body_size.y * 0.6 + 1.2))
				state = ""
		"x_kick":
			seated.pose_t = k
			seated.animate(0, dt)
			if t >= dur:
				seated.pose = ""
				if _has_door(car) and rng.randf() < 0.6:
					car.set_door(1.0)
					main.audio.play("kick", car.global_position, 4.0)
				else:
					main.audio.play("glass", car.global_position, 2.0)
					FX.sparks(main, car.global_transform * Vector3(car.body_size.x * 0.5, 1.1, car.seat.z))
				FX.splash(main, car.global_position + Vector3(0, 1.2, 0), 0.6)
				main.finish_exit(car, car.door_world() + Vector3(0, 0.6, 0))
				state = ""
		"x_open":
			car.set_door(k)
			if t >= dur:
				_from = seated.position
				_to = _local_door(car)
				if _kind(car) == "boat":
					_to = Vector3(0.0, seated.position.y + 0.2, -car.body_size.z * 0.28)   # fica em pé no barco
				_go("x_out", 0.5 if _kind(car) not in ["plane", "heli"] else 0.75)
		"x_out":
			var e2 := k * k * (3.0 - 2.0 * k)
			var pos2 := _from.lerp(_to, e2)
			if _kind(car) in ["moto", "boat"]:
				pos2.y += sin(k * PI) * 0.5
			seated.position = pos2
			if k > 0.4 and seated.sitting:
				seated.sitting = false
				seated.animate(0.1, 0.0)
			if t >= dur:
				if _kind(car) == "boat" and car.get("subkind") != "jetski":
					# sair do barco = ficar em pé no convés (não pula mais na água)
					var deck: Vector3 = main.boat_deck(car)
					main.finish_exit(car, deck)
					main.player.start_ride(car, deck)
					if main.shot_view != "": print("DECK ", deck, " boat=", car.global_position, " ride=", main.player.ride != null)
				else:
					main.finish_exit(car, car.door_world())
				_go("x_close", 0.3 if _has_door(car) else 0.01)
		"x_close":
			car.set_door(1.0 - k)
			if t >= dur:
				car.set_door(0.0)
				state = ""

## na porta: moto com piloto = derruba; carro vazio trancado = força a entrada; senão abre
func _at_door() -> void:
	var p = main.player
	p.velocity = Vector3.ZERO
	var dp: Vector3 = car.global_position - p.global_position
	p.body.rotation.y = atan2(dp.x, dp.z)
	# Lote 47: fala do roubo (carro raro / com gente dentro / vazio trancado)
	# Lote 55: só na 1ª vez em cada veículo (entrar de novo no mesmo carro não repete a fala) e
	# "com gente dentro" também quando o motorista não é do trânsito (carro parado no meio da rua
	# com alguém sentado: eventos, batidas, carros de missão)
	if main.pvoice and not car.has_meta("pv_said"):
		car.set_meta("pv_said", true)
		var dn = car.get_meta("drv_node") if car.has_meta("drv_node") else null
		var occupied: bool = (not drv_info.is_empty() and is_instance_valid(drv_info.get("drv"))) \
			or (dn != null and is_instance_valid(dn) and dn.is_visible_in_tree())
		if car.has_meta("rare"):
			main.pvoice.say("steal_rare")
		elif occupied:
			main.pvoice.say("steal_npc")
		elif not car.get("unlocked") and car.get("police") != true:
			main.pvoice.say("steal_empty")
	var kind := _kind(car)
	if kind == "moto":
		if not drv_info.is_empty():
			var fake := {"car": car, "drv": drv_info.drv, "cols": drv_info.cols}
			main.traffic_sys.eject_rider_agent(fake, drv_info.dead)
			drv_info = {}
		if car.get("down"):
			car.down = false
			car.global_transform = Transform3D(Basis(Vector3.UP, car.rotation.y), car.global_position + Vector3(0, 0.4, 0))
		_begin_in()
		return
	if not _has_door(car):
		# ônibus/caminhão (sem porta animada): o motorista é puxado para fora do mesmo jeito
		# (antes ficava sentado no banco para sempre)
		if not drv_info.is_empty() and is_instance_valid(drv_info.get("drv")):
			_begin_pull()
		else:
			_begin_in()
		return
	if drv_info.is_empty() and not car.get("unlocked"):
		p.body.pose = "break" if rng.randf() < 0.5 else "lockpick"
		_go("force", 0.7 if p.body.pose == "break" else 1.3)
		return
	_open_door()

func _open_door() -> void:
	main.audio.play("door", car.global_position)
	_go("open0", 0.35)

func _begin_pull() -> void:
	var h: Node3D = drv_info.drv
	var gt := h.global_transform
	h.get_parent().remove_child(h)
	main.add_child(h)
	h.global_transform = gt
	_drv_from = h.global_position
	var out: Vector3 = car.global_transform.basis.x
	_drv_to = car.door_world() + out * 1.0 + car.global_transform.basis.z * 0.6
	_drv_to.y = main.player.global_position.y
	h.rotation.y = atan2(out.x, out.z)
	main.audio.play("scream", h.global_position, -4.0)
	if main.get("voices"): main.voices.say(h, "carjack")
	_go("pull", 1.0)

## motorista retirado: cai no chão (vivo foge depois; morto vira corpo)
func _drop_driver() -> void:
	var h: Node3D = drv_info.get("drv")
	if not is_instance_valid(h):
		drv_info = {}
		return
	var pos := h.global_position
	pos.y = main.ground_at(pos, [car.get_rid()])
	# viatura: o policial puxado levanta e reage atirando
	if car.get("police") == true and not drv_info.dead:
		main.police.angry_cop(pos, car.global_transform.basis.x * 2.5 + Vector3(0, 1.0, 0))
		h.queue_free()
		drv_info = {}
		return
	var q = Ped.new()
	main.add_child(q)
	var loop: Array = main.city.walk_loops[0]
	for l in main.city.walk_loops:
		if l[0].distance_to(pos) < loop[0].distance_to(pos):
			loop = l
	q.setup(loop, 0, rng)
	q._cols = drv_info.cols.duplicate()
	q.body.queue_free()
	q._make_body()
	q.global_position = pos
	q.died.connect(main._on_ped_died)
	main.peds.append(q)
	var push: Vector3 = car.global_transform.basis.x * 2.5 + Vector3(0, 1.0, 0)
	if drv_info.dead:
		q.hit(null, push, false)
	else:
		q.knock(push, 5.0)
		q.flee = 12.0
	h.queue_free()
	drv_info = {}

func _begin_in() -> void:
	var p = main.player
	p.body.pose = ""
	seated = main.finish_enter(car)
	_from = _local_door(car)
	if _kind(car) == "boat":
		_from.y = 0.6
	_to = seated.position
	if pside:
		_from = car.global_transform.affine_inverse() * car.pdoor_world()
		_slide_to_x = _to.x
		_to.x = -_to.x          # primeiro senta no banco do passageiro
	seated.position = _from
	seated.sitting = false
	seated.rotation.y = 0.0
	seated.animate(0, 0)
	if pside:
		if car.pdoor_open < 0.5:
			car.set_pdoor(1.0)
	elif _has_door(car) and car.door_open < 0.5:
		car.set_door(1.0)
	_go("in", 0.55 if _kind(car) not in ["plane", "heli"] else 0.8)

## sai na hora (morte, derrubada, missão): sem animação
func cancel() -> void:
	state = ""
	if pside and car and is_instance_valid(car) and car.has_method("set_pdoor"):
		car.set_pdoor(0.0)
	pside = false
	if main.player.body:
		main.player.body.pose = ""
	if car and is_instance_valid(car):
		car.set_door(0.0)
