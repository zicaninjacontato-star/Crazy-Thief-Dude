extends CharacterBody3D
static var prof_on := false
static var prof_us := 0
## Policial a pé (também usado para capangas de missão com 'hostile_skin').
## Corpo físico (não atravessa paredes), mantém distância preferida do alvo, anda de lado (strafe),
## só atira com linha de visão. Com 'arrest_only' corre para prender sem atirar.
## O dano ao jogador é aplicado pelo main/combat (sinal shot_player).

const Humanoid := preload("res://scripts/humanoid.gd")
const W := preload("res://scripts/weapons.gd")
const FX := preload("res://scripts/fx.gd")

signal shot_player(dmg: float, from: Vector3)

const LAW_KINDS := ["cop", "swat", "heavy", "rural", "soldier", "ally", "army"]
func is_law() -> bool:
	return kind in LAW_KINDS
signal died(cop)
signal hurt(cop)
var gang := ""             # "g" verde / "p" rosa (membro de gangue)

var target: Node3D
var _alt_on := false
var _main_target = null
var alt_target: Node3D = null   # alvo que tem prioridade (gangster × policial em tiroteio)
var searching := false
var _idle_skip := 0.0     # a polícia ainda não sabe onde o jogador está (zona amarela): não atira
var body: Node3D
var hp := 170.0
var _base_speed := -1.0
var down := false
var cool := 1.0
var speed := 4.4
var accuracy := 0.45
var dmg := 8.0
var rate := 1.3
var arrest_only := false
var pref := 10.0
var unit = null              # viatura de origem
var patrol: Array = []       # patrulha a pé: laço da calçada (sem alvo)
var _pi := 0
var weapon := "pistol"
var _strafe := 1.0
var _strafe_t := 0.0
var _los := false
var _los_t := 0.0
var _t := 0.0
var rng := RandomNumberGenerator.new()

var kind := "cop"
var swimming := false
func setup(seed: int, kind := "cop") -> void:
	self.kind = kind
	rng.seed = seed
	add_to_group("tmp")
	collision_layer = 0
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.88
	add_child(cs)
	_skin = [Color(0.92, 0.75, 0.6), Color(0.55, 0.36, 0.22), Color(0.78, 0.56, 0.38)][rng.randi() % 3]
	_rebuild_body(true)
	cool = rng.randf_range(0.8, 1.8)
	pref = rng.randf_range(7.0, 14.0)
	_strafe = 1.0 if rng.randf() < 0.5 else -1.0

var _skin := Color.WHITE
var look: Array = []          # [camisa, calça, pele, cabelo, ex] (Humanoid.build_args); vazio = roupa do tipo
func _rebuild_body(first := false) -> void:
	body = Humanoid.new()
	var skin := _skin
	match kind:
		"swat":
			body.build(Color(0.1, 0.1, 0.12), Color(0.08, 0.08, 0.1), skin, Color(0.05, 0.05, 0.06), {"hat": 2, "hat_c": Color(0.08, 0.08, 0.1), "glasses": true, "jacket": Color(0.12, 0.13, 0.15)})
			if first:
				hp = 240.0
				weapon = "rifle"
				dmg = 9.0
				rate = 0.55
		"heavy":
			# policial de armadura (5 estrelas): colete pesado, capacete, fuzil potente, aguenta muito
			body.build(Color(0.16, 0.17, 0.14), Color(0.1, 0.1, 0.09), skin, Color(0.05, 0.05, 0.05), {"hat": 2, "hat_c": Color(0.12, 0.13, 0.11), "glasses": true, "jacket": Color(0.22, 0.24, 0.18)})
			body.scale = Vector3(1.1, 1.06, 1.15)
			if first:
				hp = 420.0
				weapon = "rifle"
				dmg = 13.0
				rate = 0.38
		"gang_g", "gang_p":
			# gangue: camiseta/bandana na cor da gangue
			var gc: Color = Color(0.1, 0.62, 0.22) if kind == "gang_g" else Color(0.95, 0.32, 0.68)
			body.build(gc, Color(0.12, 0.12, 0.14), skin, Color(0.04, 0.03, 0.02), {"hat": 2 if rng.randf() < 0.5 else 1, "hat_c": gc.darkened(0.2), "jacket": Color(0.06, 0.06, 0.07) if rng.randf() < 0.4 else Color(0, 0, 0, 0)})
			if first:
				hp = 120.0
				speed = 4.8
		"soldier":
			# soldado do exército: farda verde-oliva, colete, capacete, fuzil
			body.build(Color(0.3, 0.33, 0.2), Color(0.26, 0.28, 0.18), skin, Color(0.05, 0.04, 0.03), {"hat": 2, "hat_c": Color(0.22, 0.25, 0.15), "jacket": Color(0.2, 0.22, 0.14), "jk": 1, "shoes": 1, "shoe_c": Color(0.08, 0.07, 0.06), "glasses": 1 if rng.randf() < 0.3 else 0})
			if first:
				hp = 220.0
				weapon = "rifle"
				dmg = 10.0
				rate = 0.5
		"guard":
			# segurança do aeroporto: camisa cinza, calça preta, boné preto
			body.build(Color(0.55, 0.57, 0.6), Color(0.06, 0.06, 0.07), skin, Color(0.05, 0.04, 0.03), {"hat": 1, "hat_c": Color(0.06, 0.06, 0.07), "glasses": rng.randf() < 0.4})
			if first:
				hp = 150.0
		"rural":
			# polícia da vila (roça): camisa cáqui, calça marrom, boné marrom, colete
			body.build(Color(0.72, 0.62, 0.42), Color(0.32, 0.24, 0.15), skin, Color(0.12, 0.08, 0.05), {"hat": 1, "hat_c": Color(0.35, 0.26, 0.15), "jacket": Color(0.25, 0.22, 0.16), "jk": 1, "shoes": 1, "shoe_c": Color(0.2, 0.13, 0.07)})
		"thug":
			body.build(Color(0.15, 0.15, 0.15), Color(0.1, 0.1, 0.32), skin, Color(0.05, 0.04, 0.03), {"hat": 1, "hat_c": Color(0.7, 0.1, 0.1), "jacket": Color(0.6, 0.05, 0.05)})
			if first:
				weapon = "smg" if rng.randf() < 0.5 else "pistol"
				rate = 0.5 if weapon == "smg" else 1.1
				dmg = 6.0 if weapon == "smg" else 8.0
		_:
			body.build(Color(0.12, 0.2, 0.42), Color(0.08, 0.1, 0.2), skin, Color(0.05, 0.06, 0.12), {"hat": 1, "hat_c": Color(0.08, 0.1, 0.22)})
	# Lote 47: NPC comum que ficou hostil (motorista que sai atirando, caixa que reage, segurança)
	# mantém a MESMA roupa — antes virava o "capanga" de jaqueta vermelha
	if look.size() >= 5:
		body.free()
		body = Humanoid.new()
		var ex: Dictionary = (look[4] as Dictionary).duplicate()
		ex.erase("prop")
		body.build(look[0], look[1], look[2], look[3], ex)
	add_child(body)
	body.set_far(80.0)
	body.give_gun(W.gun_mesh(weapon))
	body.gun_kind = weapon

## polícia aguenta mais (hp maior), mas também sente: perna = manca e anda devagar, braço = mira
## pior por um tempo, tronco = cambaleia e para de atirar um instante, cabeça = muito dano
var limp_t := 0.0
var arm_t := 0.0
func damage(amount: float, dir: Vector3, gore: bool, src: PhysicsBody3D = null, zone := "torso") -> bool:
	if down:
		return false
	hurt.emit(self)
	amount *= {"head": 2.4 if kind != "heavy" else 1.5, "leg": 0.6, "arm": 0.5}.get(zone, 1.0)
	hp -= amount
	if hp > 0.0:
		match zone:
			"leg":
				limp_t = 12.0
				body.limp = 1.0
			"arm":
				arm_t = 8.0
				body.arm_hurt = 8.0
			_:
				body.hurt_t = 0.35
				cool = maxf(cool, 0.6)
				velocity += Vector3(dir.x, 0, dir.z).normalized() * 2.0
	FX.blood_burst(get_tree().current_scene, global_position + Vector3(0, 1.3, 0), dir, 10)
	if hp <= 0.0:
		var hd := Vector3(dir.x, 0, dir.z).normalized()
		var mn0 = get_tree().current_scene
		var w0: String = mn0.combat.weapon if (src == null and mn0.get("combat")) else "pistol"
		var push: float = body.shot_push(w0)
		_die(hd * push * 0.5, src, gore and amount > 60.0)
		if body.ragdolled:
			body.shot_physics(hd, push, zone)      # cai pesado (antes voava para trás)
		return true
	pref = maxf(5.0, pref - 2.0)    # ferido: avança
	return false

## atropelado / explosão
func hit(from_body: PhysicsBody3D, vel: Vector3, gore: bool) -> void:
	if down:
		return
	FX.blood_burst(get_tree().current_scene, global_position + Vector3(0, 1.2, 0), vel.normalized(), 24)
	_die(vel * 0.85 + Vector3(0, 2.5 + vel.length() * 0.18, 0), from_body, gore)

## derrubado (queda da moto, empurrão): ragdoll e levanta com animação depois de ~3 s
var knocked := 0.0
func knock(vel: Vector3, _dmg := 0.0, src: PhysicsBody3D = null) -> void:
	if down or knocked > 0.0:
		return
	knocked = 3.0
	if _fall_y < -1e8:
		_fall_y = global_position.y
	collision_mask = 0
	body.rag_alive = true
	body.ragdoll(vel, src, false)

## troca a arma (gangue sobe de nível: pistola → submetralhadora/escopeta)
func set_weapon(w: String) -> void:
	weapon = w
	rate = {"pistol": 1.1, "smg": 0.45, "shotgun": 1.4, "rifle": 0.6}.get(w, 1.0)
	dmg = {"pistol": 8.0, "smg": 6.0, "shotgun": 16.0, "rifle": 9.0}.get(w, 8.0)
	if body and is_instance_valid(body) and not body.ragdolled:
		body.give_gun(W.gun_mesh(w))
		body.gun_kind = w

var _air_y := -1e9
var _fall_y := -1e9
func _drop_weapon() -> void:
	var mn = get_tree().current_scene
	if mn == null or mn.get("combat") == null or swimming:
		return
	var pos := global_position
	if body and body.parts.size() > 0 and is_instance_valid(body.parts[0]):
		pos = body.parts[0].global_position
	mn.combat.drop_gun(pos, weapon)
func _get_up() -> void:
	var hips := global_position
	if body.parts.size() > 0 and is_instance_valid(body.parts[0]):
		hips = body.parts[0].global_position
	# dano de queda: >3,5 m machuca e manca, >11 m (ou sem vida) morre
	if _fall_y > -1e8:
		var drop := _fall_y - hips.y
		_fall_y = -1e9
		if drop > 3.5:
			hp -= (drop - 3.5) * 22.0
			limp_t = 10.0
			var mn = get_tree().current_scene
			if mn.get("audio"):
				mn.audio.play("bones", hips, 0.0)
		if drop > 11.0 or hp <= 0.0:
			global_position = Vector3(hips.x, maxf(hips.y - 0.9, 0.05), hips.z)
			down = true
			died.emit(self)
			_drop_weapon()
			if kind in ["cop", "swat", "heavy", "rural"]:
				var mk = get_tree().current_scene
				if mk.get("cop_kills") != null and mk.wanted > 0:
					mk.cop_kills += 1
			get_tree().create_timer(30.0).timeout.connect(_cleanup)
			return
	var fd: bool = body.rag_face_down()
	var wd: Array = body.wound_data.duplicate()
	var col_parts: Array = body.parts.duplicate()
	for p in col_parts:
		if is_instance_valid(p):
			p.queue_free()
	body.queue_free()
	global_position = Vector3(hips.x, maxf(hips.y - 0.9, 0.05), hips.z)
	_rebuild_body()
	body.apply_wounds(wd)
	body.start_getup(fd)
	collision_mask = 1
	knocked = -body.GETUP_T

func _die(imp: Vector3, src, gore: bool) -> void:
	down = true
	collision_mask = 0
	body.ragdoll(imp, src, gore)
	died.emit(self)
	_drop_weapon()
	if kind in ["cop", "swat", "heavy", "rural"]:
		var mn = get_tree().current_scene
		if mn.get("cop_kills") != null and mn.wanted > 0:
			mn.cop_kills += 1
	get_tree().create_timer(30.0).timeout.connect(_cleanup)

var _stuck_t := 0.0
var _side_t := 0.0
var _side_dir := 1.0
var cover_pos := Vector3.INF
var _cover_t := 0.0
var _peek := 0.0
var _cover_total := 0.0
var rescue_rb: RigidBody3D = null
var rescue_dest := Vector3.ZERO
var _rescue_t := 0.0
var anim := ""            # "tackle" / "pull" (prisão a 1 estrela)
var anim_t := 0.0
var anim_cb: Callable

# rastro do jogador (compartilhado por todos os policiais): um ponto a cada 1,2 m andados
static var trail: Array = []
static var _trail_frame := -1
static var trail_base := 0       # quantos pontos já saíram do começo (índice absoluto = base + i)
var _trail_abs := -1             # ponto do rastro que este policial está seguindo (índice absoluto)
var _trail_t := 0.0
var _trail_goal := Vector3.INF
var _steer_t := 0.0
var _steer_a := 0.0

static func trail_add(p: Vector3) -> void:
	var f := Engine.get_physics_frames()
	if f == _trail_frame:
		return
	_trail_frame = f
	if trail.is_empty() or (trail.back() as Vector3).distance_to(p) > 1.2:
		trail.append(p)
		if trail.size() > 70:
			trail.pop_front()
			trail_base += 1
	# teleporte (renascer, entrar em loja): o rastro antigo não serve mais
	if trail.size() > 1 and (trail[trail.size() - 2] as Vector3).distance_to(p) > 25.0:
		trail_base += trail.size()
		trail = [p]

func _trail_pick(tp: Vector3) -> Vector3:
	trail_add(tp)
	var n := trail.size()
	var ss := get_world_3d().direct_space_state
	var eye := global_position + Vector3(0, 1.1, 0)
	var i := _trail_abs - trail_base
	if i >= 0 and i < n and (trail[i] as Vector3).distance_to(global_position) < 45.0:
		# já seguindo: chegou no ponto → o próximo (o jogador andou por ali, o caminho é livre)
		while i < n - 1 and Vector2(trail[i].x - global_position.x, trail[i].z - global_position.z).length() < 1.3:
			i += 1
		# atalho: algum ponto mais novo já está à vista? (até 6 testes, do mais novo para trás)
		var step := maxi(1, (n - 1 - i) / 6)
		var k := n - 1
		while k > i + 1:
			var p: Vector3 = trail[k]
			if absf(p.y - global_position.y) < 2.0 and p.distance_to(global_position) < 30.0 and _see(ss, eye, p):
				i = k
				break
			k -= step
		_trail_abs = trail_base + i
		return trail[i]
	# ainda não segue: o ponto mais novo que enxerga (amostrado ao longo do rastro todo)
	_trail_abs = -1
	var step2 := maxi(1, n / 16)
	var k2 := n - 1
	while k2 >= 0:
		var p2: Vector3 = trail[k2]
		if absf(p2.y - global_position.y) <= 2.0 and p2.distance_to(global_position) <= 45.0 and _see(ss, eye, p2):
			_trail_abs = trail_base + k2
			return p2
		k2 -= step2
	return Vector3.INF

func _see(ss: PhysicsDirectSpaceState3D, eye: Vector3, p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(eye, p + Vector3(0, 1.0, 0), 1)
	q.exclude = [get_rid()]
	var r := ss.intersect_ray(q)
	return r.is_empty() or not (r.collider is StaticBody3D)

func _steer(want: Vector3, dt: float) -> Vector3:
	_steer_t -= dt
	if _steer_t <= 0.0:
		_steer_t = 0.12
		var ss := get_world_3d().direct_space_state
		var dir := Vector3(want.x, 0, want.z).normalized()
		var from := global_position + Vector3(0, 0.8, 0)
		var best := 0.0
		var found := false
		# o último desvio vem primeiro (não fica trocando de lado a cada quadro)
		var angs: Array = [0.0, _steer_a, 0.45, -0.45, 0.9, -0.9, 1.35, -1.35, 1.75, -1.75]
		if _steer_a < 0.0:
			angs = [0.0, _steer_a, -0.45, 0.45, -0.9, 0.9, -1.35, 1.35, -1.75, 1.75]
		for a in angs:
			var dv := dir.rotated(Vector3.UP, a)
			# 3 raios (centro e as duas laterais do corpo): o do meio passa pelo vão da porta,
			# mas o ombro engancha na quina
			var side := Vector3(-dv.z, 0, dv.x) * 0.36
			var free := true
			for o in [Vector3.ZERO, side, -side]:
				var q := PhysicsRayQueryParameters3D.create(from + o, from + o + dv * 1.6, 1)
				q.exclude = [get_rid()]
				if not ss.intersect_ray(q).is_empty():
					free = false
					break
			if free:
				best = a
				found = true
				break
		_steer_a = best if found else _steer_a
	if absf(_steer_a) < 0.01:
		return want
	return want.rotated(Vector3.UP, _steer_a)

func _find_cover(tp: Vector3) -> Vector3:
	var main := get_tree().current_scene
	var best := Vector3.INF
	var bs := 1e9
	for c in main.cars:
		if not is_instance_valid(c) or c.linear_velocity.length() > 2.0 or c == main.player.vehicle:
			continue
		var cp: Vector3 = c.global_position
		if cp.distance_to(global_position) > 22.0:
			continue
		var away := cp - tp
		away.y = 0
		if away.length() < 5.0:
			continue
		var pt: Vector3 = cp + away.normalized() * (c.body_size.x * 0.5 + 0.9)
		pt.y = global_position.y
		var dt_ := pt.distance_to(tp)
		if dt_ < 6.0 or dt_ > 32.0:
			continue
		var taken := false
		for o in main.police.cops:
			if o != self and is_instance_valid(o) and o.cover_pos.distance_to(pt) < 1.4:
				taken = true
		if taken:
			continue
		var sc := pt.distance_to(global_position)
		if sc < bs:
			bs = sc
			best = pt
	return best

## arrasta um colega caído para um lugar seguro
func start_rescue(rb: RigidBody3D, dest: Vector3) -> void:
	rescue_rb = rb
	rescue_dest = dest
	_rescue_t = 0.0

func _rescue_tick(dt: float) -> void:
	_rescue_t += dt
	if not is_instance_valid(rescue_rb) or _rescue_t > 9.0:
		rescue_rb = null
		body.pose = ""
		return
	if not is_on_floor():
		velocity.y -= 18.0 * dt
	var bp: Vector3 = rescue_rb.global_position
	var to_b := bp - global_position
	to_b.y = 0
	if to_b.length() > 1.3 and body.pose != "drag":
		velocity = Vector3(to_b.normalized().x * speed, velocity.y, to_b.normalized().z * speed)
		body.rotation.y = atan2(to_b.x, to_b.z)
		_mslide()
		body.animate(speed, dt)
		return
	body.pose = "drag"
	var to_d := rescue_dest - global_position
	to_d.y = 0
	if to_d.length() < 1.0:
		rescue_rb = null
		body.pose = ""
		return
	var mv := to_d.normalized() * 1.7
	velocity = Vector3(mv.x, velocity.y, mv.z)
	_mslide()
	# anda de costas, de frente para o corpo, e puxa o corpo junto
	body.rotation.y = atan2(-mv.x, -mv.z)
	var hand: Vector3 = global_position - mv.normalized() * 0.9 + Vector3(0, 0.5, 0)
	rescue_rb.linear_velocity = (hand - rescue_rb.global_position) * 6.0
	body.animate(1.7, dt)

## animação curta de prisão; 'cb' roda no fim
func play_anim(a: String, dur: float, cb: Callable) -> void:
	anim = a
	anim_t = 0.0
	_anim_dur = dur
	anim_cb = cb
	body.pose = a

var _anim_dur := 1.0
func _anim_tick(dt: float) -> void:
	anim_t += dt
	body.pose_t = clampf(anim_t / _anim_dur, 0.0, 1.0)
	if anim == "tackle" and target and is_instance_valid(target):
		var to := target.global_position - global_position
		to.y = 0
		if to.length() > 0.5:
			global_position += to.normalized() * minf(to.length(), 7.0 * dt)
	body.animate(0.0, dt)
	if anim_t >= _anim_dur:
		anim = ""
		body.pose = ""
		if anim_cb.is_valid():
			anim_cb.call()

func _cleanup() -> void:
	for p in body.parts:
		if is_instance_valid(p):
			p.queue_free()
	queue_free()

## degrau (meio-fio, soleira, degrau solto): sobe até 0,45 m se a frente estiver livre lá em cima
func _step_up(want: Vector3) -> void:
	if not is_on_wall() or want.length() < 0.5 or swimming:
		return
	var fwd := Vector3(want.x, 0, want.z).normalized() * 0.35
	var up := Transform3D(global_transform.basis, global_position + Vector3(0, 0.46, 0))
	if not test_move(global_transform, Vector3(0, 0.46, 0)) and not test_move(up, fwd):
		global_position += Vector3(0, 0.46, 0) + fwd
		velocity.y = 0.0

# ---------------------------------------------------------------- subir atrás do jogador
var _route: Array = []        # pontos da escada (ou [entrada, "tp", saída] da portaria do terraço)
var _ri := 0
var _route_t := 0.0
var _noroute_t := 0.0
var _wp_t := 0.0
var _edge_t := 0.0
var _edge := false
func _pick_route(tp: Vector3) -> void:
	var c = get_tree().current_scene.city
	_route = []
	_ri = 0
	var best := 1e9
	for ac in c.access:
		var rc: Rect2 = ac.rect.grow(3.0)
		if ac.rect.size.x > 0.0 and not rc.has_point(Vector2(tp.x, tp.z)):
			continue
		if ac.top + 1.5 < tp.y - 1.0:
			continue
		var dd: float = Vector2(ac.door.x - global_position.x, ac.door.z - global_position.z).length()
		if dd < best and dd < 120.0:
			best = dd
			# só até o andar do jogador
			var pts: Array = []
			# até o andar do jogador e depois sai pela porta da caixa da escada
			for i in ac.pts.size():
				pts.append(ac.pts[i])
				if ac.pts[i].y >= tp.y - 0.6 and i + 1 < ac.pts.size() and absf(ac.pts[i + 1].y - ac.pts[i].y) < 0.3 and pts.size() > 2:
					pts.append(ac.pts[i + 1])
					break
			var lastp: Vector3 = pts[-1]
			for ex in ac.get("exits", []):
				if absf(ex.y - lastp.y) < 0.3:
					pts.append(ex)
			_route = pts
			# já está no meio da escada (caiu, ou recomeçou): segue do ponto mais perto
			var bd := 1e9
			for i in pts.size():
				var q: Vector3 = pts[i]
				var dd3 := Vector2(q.x - global_position.x, q.z - global_position.z).length() + absf(q.y - global_position.y) * 3.0
				if dd3 < bd:
					bd = dd3
					_ri = i
	for rt in c.rooftops:
		if Vector2(rt.top.x - tp.x, rt.top.z - tp.z).length() < 16.0 and absf(rt.top.y - tp.y) < 2.5:
			var dd2: float = Vector2(rt.entry.x - global_position.x, rt.entry.z - global_position.z).length()
			if dd2 < best:
				best = dd2
				_route = [rt.entry, "tp", rt.exit]
				_ri = 0

func _climb_dir(tp: Vector3, dt: float) -> Vector3:
	_route_t -= dt
	if _route.is_empty() and _route_t <= 0.0:
		_route_t = 2.0
		_pick_route(tp)
	if _route.is_empty():
		# sem escada conhecida: depois de um tempo (fora da vista) aparece lá em cima, perto do jogador
		_noroute_t += dt
		var sc = get_tree().current_scene
		if _noroute_t > 10.0 and not sc._seen(global_position + Vector3(0, 1, 0)):
			_noroute_t = 0.0
			var space := get_world_3d().direct_space_state
			for k in 8:
				var a := rng.randf() * TAU
				var p := tp + Vector3(cos(a), 0, sin(a)) * rng.randf_range(5.0, 9.0)
				var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 2.5, 0), p + Vector3(0, -3.0, 0), 1)
				var r := space.intersect_ray(q)
				if not r.is_empty() and absf(r.position.y - tp.y) < 1.2 and not sc._seen(r.position + Vector3(0, 1, 0)):
					global_position = r.position + Vector3(0, 0.1, 0)
					velocity = Vector3.ZERO
					break
		return Vector3.INF
	if _ri >= _route.size():
		if OS.get_environment("CLBDBG") != "": print("CLB end route size=", _route.size(), " y=", global_position.y)
		_route = []
		return Vector3.INF
	var wp = _route[_ri]
	if wp is String:            # portaria do terraço: entra e sai lá em cima
		global_position = _route[_ri + 1] + Vector3(0, 0.2, 0)
		velocity = Vector3.ZERO
		_route = []
		return Vector3.INF
	var tw: Vector3 = wp - global_position
	var flat := Vector2(tw.x, tw.z)
	if flat.length() < 0.8 and absf(tw.y) < 1.9:
		_ri += 1
		_wp_t = 0.0
		return Vector3.ZERO
	# sem progresso no ponto por muito tempo: desiste dessa rota (vai pelo plano B)
	_wp_t += dt
	# enroscou numa quina da escada: passa para o ponto (fora da vista, ou já na porta de saída)
	if _wp_t > 3.0 and (_ri >= _route.size() - 2 or not get_tree().current_scene._seen(global_position + Vector3(0, 1, 0))):
		global_position = wp + Vector3(0, 0.15, 0)
		velocity = Vector3.ZERO
		_wp_t = 0.0
		_ri += 1
		return Vector3.ZERO
	if _wp_t > 9.0:
		if OS.get_environment("CLBDBG") != "": print("CLB timeout ri=", _ri)
		_wp_t = 0.0
		_route = []
		_route_t = 12.0
		_noroute_t = 6.0
		return Vector3.INF
	# travou na escada por muito tempo: refaz a rota
	var v := Vector3(tw.x, 0, tw.z).normalized() * speed * 0.9
	body.rotation.y = lerp_angle(body.rotation.y, atan2(v.x, v.z), 0.3)
	return v

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
## Lote 49: policial (ou capanga/soldado) longe da câmera (>30 m) ou fora da tela (>12 m) pensa e anda
## a ~13 Hz (1 passo de física em 3, com o dt somado; a velocidade é multiplicada na hora do
## move_and_slide para andar a mesma distância). Perto e na tela continua a 40 Hz (sem tremer).
var _slow_acc := 0.0
var _slow_n := -1
var _mk := 1.0
# Em perseguições com muitos policiais, distribui o trabalho de IA em dois grupos.
# Cada agente acumula o delta perdido e mantém a mesma distância percorrida em 20 Hz.
var _crowd_acc := 0.0
func _mslide() -> void:
	if _mk == 1.0:
		move_and_slide()
		return
	velocity *= _mk
	move_and_slide()
	velocity /= _mk

func _physics_process(dt: float) -> void:
	if _slow_n < 0:
		_slow_n = get_instance_id() % 3
	_mk = 1.0
	if not down and anim == "" and rescue_rb == null:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			var dc: float = cam.global_position.distance_squared_to(global_position)
			if dc > 30.0 * 30.0 or (dc > 12.0 * 12.0 and (cam.is_position_behind(global_position) or not cam.is_position_in_frustum(global_position + Vector3(0, 1, 0)))):
				_slow_acc += dt
				_slow_n += 1
				if _slow_n % 3 != 0:
					return
				_mk = _slow_acc / dt
				dt = _slow_acc
		_slow_acc = 0.0
	# Perseguições geram vários CharacterBody3D com raycasts, navegação e animação.
	# Com 5+ policiais ativos, alterna os agentes entre passos físicos para reduzir
	# pela metade o custo de IA próxima sem remover unidades nem simplificar os modelos.
	var scene = get_tree().current_scene
	var police_sys = scene.get("police") if scene != null else null
	if not down and anim == "" and rescue_rb == null and target != null and police_sys != null and police_sys.cops.size() >= 5:
		_crowd_acc += dt
		if (Engine.get_physics_frames() + int(get_instance_id())) % 2 != 0:
			return
		dt += _crowd_acc - dt
		_crowd_acc = 0.0
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _physics_process_body(dt: float) -> void:
	if down:
		return
	if knocked > 0.0:
		knocked -= dt
		if knocked <= 0.0:
			_get_up()
		return
	if knocked < 0.0:
		knocked = minf(0.0, knocked + dt)
		body.animate(0.0, dt)
		return
	# sem alvo (gangue parada, patrulha) e longe do jogador: pensa só 4×/s e não move a física
	if target == null:
		_idle_skip -= dt
		if _idle_skip > 0.0:
			return
		var pl = get_tree().current_scene.get("player")
		if pl and global_position.distance_squared_to(pl.global_position) > 55.0 * 55.0:
			_idle_skip = 0.25
			return
	_t += dt
	if _base_speed < 0.0:
		_base_speed = speed
	if limp_t > 0.0:
		limp_t -= dt
		body.limp = clampf(limp_t / 4.0, 0.0, 1.0)
	arm_t -= dt
	speed = _base_speed * (1.0 - 0.55 * body.limp)
	if not is_on_floor():
		velocity.y -= 18.0 * dt
		if _air_y < -1e8:
			_air_y = global_position.y
		# caindo de verdade (beirada, telhado): vira ragdoll e a queda dá dano ao levantar
		# (só com queda alta: escorregando num carro capotado/rampa ele ficava caindo e levantando)
		if velocity.y < -8.5 and not swimming and _air_y - global_position.y > 2.2:
			_fall_y = _air_y
			_air_y = -1e9
			knock(Vector3(velocity.x, velocity.y, velocity.z))
			return
	else:
		velocity.y = -0.5
		_air_y = -1e9
	# no mar: nada na superfície (mais devagar e sem atirar)
	var w2 = get_tree().current_scene.get("world2")
	swimming = w2 != null and w2.is_swim(global_position.x, global_position.z) and global_position.y < w2.WATER_Y - 0.2
	body.swimming = swimming
	if swimming:
		velocity.y = clampf((w2.WATER_Y - 0.9 - global_position.y) * 3.0, -3.0, 3.0)
		speed = _base_speed * 0.5
		cool = maxf(cool, 0.3)
	if anim != "":
		_anim_tick(dt)
		return
	if rescue_rb != null:
		_rescue_tick(dt)
		return
	if target == null or not is_instance_valid(target):
		body.pose = ""
		body.aiming = false
		if not patrol.is_empty():
			# patrulha: anda pela calçada em volta da quadra
			var wp: Vector3 = patrol[_pi % patrol.size()]
			var tw := wp - global_position
			tw.y = 0
			if tw.length() < 0.6:
				_pi += 1
			var v := tw.normalized() * 1.35
			velocity.x = v.x
			velocity.z = v.z
			body.rotation.y = lerp_angle(body.rotation.y, atan2(v.x, v.z), minf(1.0, dt * 6.0))
			_mslide()
			body.animate(1.35, dt)
			return
		velocity.x = 0
		velocity.z = 0
		_mslide()
		body.animate(0.0, dt)
		return
	if alt_target != null and (not is_instance_valid(alt_target) or alt_target.get("down") == true):
		alt_target = null
	# alvo prioritário temporário: guarda o alvo normal e volta para ele quando o outro sai
	if alt_target != null:
		if not _alt_on:
			_alt_on = true
			_main_target = target
		target = alt_target
	elif _alt_on:
		_alt_on = false
		target = _main_target if (_main_target != null and is_instance_valid(_main_target)) else target
		_main_target = null
	if target == null or not is_instance_valid(target):
		return
	# Lote 45: "ignorado pela IA" (códigos/Modo Diretor): fica parado em guarda em vez de vir atrás do jogador
	# (Lote 46: vale para TODOS — polícia, exército, gangues, seguranças)
	if not _alt_on and target is CharacterBody3D and target.get("crouch") != null and get_tree().current_scene.get("ai_ignore") == true:
		velocity.x = 0
		velocity.z = 0
		_mslide()
		body.animate(0.0, dt)
		return
	var tp: Vector3 = target.global_position
	if kind != "thug" and kind.begins_with("gang") == false:
		trail_add(get_tree().current_scene.player.global_position)
	var to := tp - global_position
	to.y = 0
	var d := to.length()
	var dirv := to / maxf(d, 0.01)
	var face := atan2(to.x, to.z)
	body.rotation.y = lerp_angle(body.rotation.y, face, minf(1.0, dt * 8.0))
	# linha de visão (2x por segundo)
	_los_t -= dt
	if _los_t <= 0.0:
		_los_t = 0.5
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.5, 0), tp + Vector3(0, 1.2, 0), 1)
		q.exclude = [get_rid()]
		var r := get_world_3d().direct_space_state.intersect_ray(q)
		_los = r.is_empty() or r.collider == target or (r.collider is Node and (r.collider as Node).get_meta("player", false))
	var want := Vector3.ZERO
	var goal := 1.1 if arrest_only else pref
	var in_cover := false
	# jogador lá em cima (telhado/andar de cima): procura uma escada/acesso e sobe atrás dele
	var climb := Vector3.INF
	var dyp := tp.y - global_position.y
	# rota começada vai até o fim (sair da caixa da escada), mesmo já quase no nível do jogador
	if (dyp > 1.3 or (not _route.is_empty() and dyp > -1.0)) and not swimming and kind != "thug":
		climb = _climb_dir(tp, dt)
	else:
		if not _route.is_empty() and OS.get_environment("CLBDBG") != "": print("CLB else dyp=", dyp, " tp=", tp, " y=", global_position.y)
		_route = []
		_noroute_t = 0.0
	# cobertura: corre para trás de um veículo entre ele e o alvo, abaixa e levanta para atirar
	if not arrest_only:
		_cover_t -= dt
		if _cover_t <= 0.0:
			_cover_t = rng.randf_range(2.5, 4.0)
			cover_pos = _find_cover(tp)
			# cobertura longe demais ou em outro nível: ignora
			if cover_pos != Vector3.INF and (absf(cover_pos.y - global_position.y) > 1.2 or cover_pos.distance_to(global_position) > 16.0):
				cover_pos = Vector3.INF
	if climb != Vector3.INF:
		want = climb
		body.pose = ""
	elif cover_pos != Vector3.INF and not arrest_only:
		var tc := cover_pos - global_position
		tc.y = 0
		if tc.length() > 0.7:
			want = tc.normalized() * speed
			body.pose = ""
		else:
			in_cover = true
			_peek += dt
			# não fica escondido para sempre: depois de ~7 s sai e avança/troca de lugar por um tempo
			_cover_total += dt
			if _cover_total > rng.randf_range(6.0, 9.0):
				_cover_total = 0.0
				cover_pos = Vector3.INF
				_cover_t = rng.randf_range(7.0, 11.0)
			var cyc := fmod(_peek, 3.0)
			body.pose = "cover" if cyc < 1.6 else ""
			if body.pose == "cover":
				cool = maxf(cool, 0.25)
	elif arrest_only and d > 1.0:
		want = dirv * speed * 1.1
	elif d > goal + 1.5 or not _los:
		want = dirv * speed
	elif d < goal - 3.0 and not arrest_only:
		want = -dirv * speed * 0.6
	elif not arrest_only:
		_strafe_t -= dt
		if _strafe_t <= 0.0:
			_strafe_t = rng.randf_range(1.2, 2.8)
			_strafe = -_strafe if rng.randf() < 0.6 else _strafe
		want = Vector3(-dirv.z, 0, dirv.x) * _strafe * 2.0
	# (Lote 38) sem ver o jogador: segue o rastro dele (os últimos lugares por onde passou, o mais
	# recente que este policial enxerga) — entra pela mesma porta em vez de empurrar a parede
	if climb == Vector3.INF and not in_cover and not _los and want.length() > 0.5 and target == get_tree().current_scene.player:
		_trail_t -= dt
		if _trail_t <= 0.0:
			_trail_t = 0.4
			_trail_goal = _trail_pick(tp)
		if _trail_goal != Vector3.INF:
			var tg := _trail_goal - global_position
			tg.y = 0
			if tg.length() < 0.8:
				_trail_t = 0.0
			else:
				want = tg.normalized() * speed
	else:
		_trail_goal = Vector3.INF
		_trail_abs = -1
	# desvia do que está na frente (parede, quina, viatura, poste): procura o rumo livre mais
	# parecido com o desejado, em leque de até 100° para cada lado
	if want.length() > 0.5 and climb == Vector3.INF:
		want = _steer(want, dt)
	# preso num obstáculo (viatura, poste, quina): contorna pelo lado por um instante
	if _side_t > 0.0:
		_side_t -= dt
		want = Vector3(-want.z, 0, want.x).normalized() * speed * _side_dir + want * 0.3
	elif want.length() > 1.0 and Vector2(velocity.x, velocity.z).length() < 0.5:
		_stuck_t += dt
		if _stuck_t > 0.5:
			_stuck_t = 0.0
			_side_t = 0.9
			_side_dir = -_side_dir if rng.randf() < 0.5 else _side_dir
	else:
		_stuck_t = 0.0
	# beirada (telhado, laje, escada): não anda para o vazio (só se estiver seguindo a escada)
	if climb == Vector3.INF and want.length() > 0.3 and is_on_floor():
		_edge_t -= dt
		if _edge_t <= 0.0:
			_edge_t = 0.15
			var ahead := global_position + Vector3(want.x, 0, want.z).normalized() * 0.9
			var qd := PhysicsRayQueryParameters3D.create(ahead + Vector3(0, 0.6, 0), ahead + Vector3(0, -1.6, 0), 1)
			qd.exclude = [get_rid()]
			_edge = get_world_3d().direct_space_state.intersect_ray(qd).is_empty()
			# caixa da escada (fora da rota): não entra (descia e caía de volta lá embaixo)
			if not _edge and global_position.y > 1.0:
				for ac in get_tree().current_scene.city.access:
					if ac.hole.has_point(Vector2(ahead.x, ahead.z)):
						_edge = true
		if _edge:
			want = Vector3.ZERO
			_strafe = -_strafe
			# a cobertura estava do outro lado do vão/beirada: esquece e vai direto
			if cover_pos != Vector3.INF:
				cover_pos = Vector3.INF
				_cover_t = 4.0
				_edge = false
				want = dirv * speed
	var hv := Vector3(velocity.x, 0, velocity.z).move_toward(want, 18.0 * dt)
	velocity.x = hv.x
	velocity.z = hv.z
	_mslide()
	_step_up(want)
	if not in_cover and body.pose == "cover":
		body.pose = ""
	body.aiming = not arrest_only and d < 30.0 and body.pose == ""
	body.animate(hv.length(), dt)
	if arrest_only:
		return
	cool -= dt
	if get_tree().current_scene.combat.hostage != null and d < 40.0:
		return     # refém: a polícia não atira
	if cool <= 0.0 and d < 34.0 and _los and not searching:
		cool = rng.randf_range(rate * 0.7, rate * 1.3)
		var muzzle := global_position + Vector3(0, 1.4, 0) + dirv * 0.6
		if body and body.has_method("muzzle_pos"):
			muzzle = body.muzzle_pos(muzzle)
		var hitp: bool = rng.randf() < clampf(accuracy * (0.45 if arm_t > 0.0 else 1.0) - d * 0.01, 0.06, 0.85)
		var aim := tp + Vector3(0, 1.2, 0)
		if not hitp:
			aim += Vector3(rng.randf_range(-1.5, 1.5), rng.randf_range(-0.5, 1.0), rng.randf_range(-1.5, 1.5))
		# bala com física: parede/carro no caminho segura o tiro (antes atravessava)
		var sc := get_tree().current_scene
		var q := PhysicsRayQueryParameters3D.create(muzzle, aim + (aim - muzzle).normalized() * 0.5, 1)
		q.exclude = [get_rid()]
		var pv = sc.player.vehicle
		var r := get_world_3d().direct_space_state.intersect_ray(q)
		if not r.is_empty() and r.collider != pv:
			var col = r.collider
			W.tracer(sc, muzzle, r.position)
			if col != null and col.has_method("take_damage"):
				col.take_damage(dmg * 0.3)
			sc.bullet_mark(r.position, r.normal, col)
		else:
			W.tracer(sc, muzzle, aim)
			var is_pl: bool = target == sc.player or target == sc.player.vehicle
			if is_pl:
				shot_player.emit(dmg if hitp else 0.0, global_position)
			else:
				# atirando em outro NPC (gangster × policial, suspeito)
				sc.audio.play("shot_pistol", global_position, -4.0)
				if hitp and is_instance_valid(target):
					if target.has_method("damage"):
						target.damage(dmg * 1.2, (tp - global_position).normalized(), sc.gore, null, "torso")
					elif target.has_method("take_damage"):
						target.take_damage(dmg * 0.3)
