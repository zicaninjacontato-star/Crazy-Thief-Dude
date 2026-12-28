extends CharacterBody3D
static var prof_on := false
static var prof_us := 0
## Veículos "arcade" (sem rodas físicas): barco, avião e helicóptero.
## Mesma interface do car.gd (throttle, brake_in, steer_in, seat, body_size, take_damage, explode...),
## então entrar/sair, dano, explosão e câmera funcionam igual. 'stick' recebe o joystick (x = lado, y = frente).

const CM := preload("res://scripts/carmodel.gd")
const M := preload("res://scripts/mats.gd")
const FX := preload("res://scripts/fx.gd")

signal crashed(car, dv)
signal destroyed(car)

const WATER_Y := 0.9

var kind := "boat"          # boat, plane, heli
var throttle := 0.0
var brake_in := 0.0
var steer_in := 0.0
var handbrake := false
var stick := Vector2.ZERO
var max_engine := 1.0
var police := false
var ai_target: Node3D = null
var ai_mode := ""           # "" ou "follow" (helicóptero da polícia)
var ai_speed := 24.0
var _far_chk := 0.0
var _far := false        # velocidade máxima seguindo o alvo
var driver: Node = null
var wheels: Array = []
var lean: Node3D = null
var body_size := Vector3(2, 1.5, 6)
var seat := Vector3(0, 0.6, 0)
var model_root: Node3D
var hp := 100.0
var dead := false
var _had_driver := false
var _abandoned := false
var parked := false
var linear_velocity := Vector3.ZERO
var engine_on := false
var world2: Node = null      # para saber onde é água
var v := 0.0                 # velocidade escalar para a frente
var _rot_main: Node3D
var _rot_tail: Node3D
var _prop: Node3D
var _t := 0.0
var _fire: CPUParticles3D
var _smoke: CPUParticles3D
var _fall := false
var yaw := 0.0
var sinking := false
const MAX_ALT := 260.0
const MAX_DIST := 1600.0
var pitch := 0.0
var roll := 0.0
var vy := 0.0

var _spl_t := 0.0
var armed := false           # caça / helicóptero de ataque: metralhadora + mísseis
var subkind := ""           # boat / jetski / ship (todos usam a física de barco)
var ai_path: Array = []      # patrulha em volta da ilha (barcos com piloto NPC)
var ai_i := 0
var npc_drv: Node3D = null

func setup(k: String, paint: Color) -> void:
	subkind = k
	if k in ["jetski", "ship"]:
		k = "boat"
	elif k == "jet":
		k = "plane"
		armed = true
	elif k == "attack":
		k = "heli"
		armed = true
	elif k == "tank":
		armed = true          # Lote 55: tanque roubável (canhão = botão do foguete, metralhadora = ATIRAR)
	kind = k
	collision_layer = 1
	collision_mask = 1
	model_root = Node3D.new()
	add_child(model_root)
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	match kind:
		"boat":
			if subkind == "jetski":
				_jetski(paint)
				body_size = Vector3(1.2, 1.1, 3.2)
				seat = Vector3(0, 0.75, -0.3)
				hp = 70.0
			elif subkind == "ship":
				_ship(paint)
				body_size = Vector3(9.0, 9.0, 42.0)
				seat = Vector3(0, 9.2, -12.5)
				hp = 900.0
			else:
				_boat(paint)
				body_size = Vector3(2.2, 1.4, 6.0)
				seat = Vector3(0.35, 1.08, -0.4)      # sobre o banco (antes afundava no piso)
				hp = 120.0
		"plane":
			if armed:
				_fighter(paint)
				body_size = Vector3(9.6, 3.0, 13.0)
				seat = Vector3(0, 1.25, 2.2)
				hp = 320.0
			else:
				_plane(paint)
				body_size = Vector3(10.5, 2.6, 8.4)
				seat = Vector3(0, 0.95, 0.6)
				hp = 140.0
		"tank":
			_tank_model(paint)
			body_size = Vector3(3.6, 2.6, 7.0)
			seat = Vector3(0, 2.05, -0.3)
			hp = 700.0
		"heli":
			_heli(paint, police)
			body_size = Vector3(2.4, 2.8, 9.0)
			seat = Vector3(0.35, 0.65, 0.9)
			hp = 160.0
			if armed:
				_attack_kit()
				hp = 300.0
	bx.size = Vector3(minf(body_size.x, 2.4), 1.2, body_size.z * 0.8) if subkind != "ship" else Vector3(8.6, 4.0, 40.0)
	cs.shape = bx
	cs.position = Vector3(0, 0.8, 0)
	if kind == "tank":
		bx.size = Vector3(3.4, 1.8, 6.6)
		cs.position = Vector3(0, 0.95, 0)
	if kind == "heli":
		# só a cabine + cauda fina (antes uma caixa de 7 m que barrava quem andava ao lado da cauda)
		bx.size = Vector3(2.1, 1.7, 4.0)
		cs.position = Vector3(0, 1.15, 0.4)
		var tl := CollisionShape3D.new()
		var tb := BoxShape3D.new()
		tb.size = Vector3(0.4, 0.5, 4.6)
		tl.shape = tb
		tl.position = Vector3(0, 1.75, -3.6)
		add_child(tl)
	add_child(cs)
	preload("res://scripts/car.gd").optimize_visuals(model_root, 0.0)

func door_world() -> Vector3:
	return global_transform * Vector3(body_size.x * 0.5 + 0.9 if kind != "plane" else 1.6, 0, seat.z)

func set_door(_a: float) -> void:
	pass

func speed_kmh() -> float:
	return linear_velocity.length() * 3.6

func forward_speed() -> float:
	return v

func take_damage(d: float) -> void:
	if dead:
		return
	hp -= d
	if hp < 40.0 and _smoke == null:
		_smoke = FX.smoke_emitter(model_root, Vector3(0, 1.2, -0.5))
	if hp < 15.0 and _fire == null:
		_fire = FX.fire_emitter(model_root, Vector3(0, 1.0, -0.5))
		if kind != "boat" and global_position.y > 2.0 and not is_on_floor():
			_fall = true     # motor falha: cai girando (parado num telhado/heliponto não gira)
	if hp <= 0.0:
		if kind == "boat":
			_sink()      # barco destruído no mar afunda (o jogador cai na água)
		else:
			explode()

func _sink() -> void:
	if sinking:
		return
	sinking = true
	dead = true
	engine_on = false
	FX.splash(get_tree().current_scene, global_position + Vector3(0, 0.8, 0), 2.0)
	destroyed_water.emit(self)
	FX.extinguish(self)
	get_tree().create_timer(40.0).timeout.connect(queue_free)

signal destroyed_water(car)

# ---------------------------------------------------------------- helicóptero da polícia: atiradores, piloto e hélices
var gunners: Array = []       # [{h: Humanoid, hp, side, cool}]
var pilot_hp := 260.0      # (Lote 60) mais resistente: antes ~5 tiros de fuzil na hélice derrubavam
var rotor_hp := 420.0
var crew_dead := false
func add_gunners() -> void:
	var Hum := preload("res://scripts/humanoid.gd")
	var Wp := preload("res://scripts/weapons.gd")
	for side in [-1.0, 1.0]:
		var h = Hum.new()
		h.build(Color(0.1, 0.1, 0.12), Color(0.08, 0.08, 0.1), Color(0.78, 0.56, 0.38), Color(0.05, 0.05, 0.06), {"hat": 2, "hat_c": Color(0.08, 0.08, 0.1), "glasses": true, "jacket": Color(0.12, 0.13, 0.15)})
		model_root.add_child(h)
		h.sitting = true
		h.scale = Vector3.ONE * 0.85
		h.position = Vector3(1.0 * side, 0.55 - 0.98 * 0.85 + 0.4, 0.2)
		h.rotation.y = PI * 0.5 * side         # virado para fora (porta aberta)
		h.give_gun(Wp.gun_mesh("rifle"))
		h.gun_kind = "rifle"
		h.aiming = true
		h.animate(0, 0)
		gunners.append({"h": h, "hp": 200.0, "side": side, "cool": randf_range(0.5, 1.5)})
	# hélice com colisão (tiro na hélice derruba)
	# fica num corpo próprio na camada 16 (só os raios de tiro enxergam): antes o disco da hélice
	# e a caixa da cabine eram colisão do helicóptero e barravam quem andava perto dele
	var hb := StaticBody3D.new()
	hb.collision_layer = 16
	hb.collision_mask = 0
	hb.set_meta("veh", self)
	add_child(hb)
	var rs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 4.6
	cyl.height = 0.35
	rs.shape = cyl
	rs.position = Vector3(0, 2.85, 0.2)
	hb.add_child(rs)
	var cab := CollisionShape3D.new()
	var cb := BoxShape3D.new()
	cb.size = Vector3(2.2, 1.2, 3.0)
	cab.shape = cb
	cab.position = Vector3(0, 1.9, 0.6)
	hb.add_child(cab)

## tiro acertou o helicóptero em pos: atirador da porta, piloto (pelo vidro) ou hélice
func hit_at(pos: Vector3, dmg: float) -> String:
	var lp: Vector3 = global_transform.affine_inverse() * pos
	for g in gunners:
		if g.hp > 0.0 and is_instance_valid(g.h) and lp.distance_to(g.h.position + Vector3(0, 0.95, 0)) < 0.75:
			g.hp -= dmg
			if g.hp <= 0.0:
				_gunner_down(g)
			return "gunner"
	if lp.y > 2.55 and kind == "heli":
		rotor_hp -= dmg
		if rotor_hp <= 0.0 and not _fall:
			_fall = true
			FX.sparks(get_tree().current_scene, pos)
		return "rotor"
	if kind == "heli" and driver == null and lp.z > 0.6 and lp.y > 1.0:
		pilot_hp -= dmg * 0.55
		if pilot_hp <= 0.0 and not _fall:
			_fall = true                 # piloto atingido: perde o controle, cai e explode
			ai_mode = ""
			FX.blood_burst(get_tree().current_scene, pos, Vector3.UP, 16)
		return "pilot"
	return ""

## peça atingida numa batida: avião — asa (rola para o lado e perde sustentação), cauda (sem leme:
## gira e embica), hélice/nariz (perde força); helicóptero — rotor de cauda (gira sem parar), rotor
## principal (cai)
var wing_broken := 0.0        # -1 esquerda / +1 direita
var _wings := {}               # lado → malha da meia-asa
var _wing_box := {}            # lado → [centro local, tamanho] (sonda de colisão com prédios)
var _wing_probe_t := 0.0

## a asa entrou num prédio/poste: quebra, vira destroço com física e cai; o avião perde sustentação
## e rola para o lado sem asa (antes a asa atravessava as paredes: a colisão era só da fuselagem)
func _wing_probe(dt: float) -> void:
	_wing_probe_t -= dt
	if _wing_probe_t > 0.0 or _wings.is_empty():
		return
	_wing_probe_t = 0.03
	var space := get_world_3d().direct_space_state
	for sd in _wings.keys():
		var wb: Array = _wing_box[sd]
		var q := PhysicsShapeQueryParameters3D.new()
		var bs := BoxShape3D.new()
		bs.size = wb[1]
		q.shape = bs
		q.transform = global_transform * Transform3D(Basis(), wb[0])
		q.collision_mask = 1
		q.exclude = [get_rid()]
		for r in space.intersect_shape(q, 4):
			var col = r.collider
			if col is StaticBody3D or (col is PhysicsBody3D and col.get("kind") == null and not (col is CharacterBody3D)):
				_break_wing(sd, global_transform * wb[0])
				break

func _break_wing(sd: float, wp: Vector3) -> void:
	if not _wings.has(sd):
		return
	var w: MeshInstance3D = _wings[sd]
	_wings.erase(sd)
	wing_broken = sd
	var sc := get_tree().current_scene
	var xf: Transform3D = w.global_transform
	var rb := RigidBody3D.new()
	rb.mass = 120.0
	rb.collision_layer = 0
	rb.collision_mask = 1
	sc.add_child(rb)
	rb.add_to_group("tmp")
	rb.global_transform = Transform3D(xf.basis, global_transform * (_wing_box[sd][0] as Vector3))
	w.get_parent().remove_child(w)
	rb.add_child(w)
	w.transform = Transform3D(Basis(), -(_wing_box[sd][0] as Vector3))
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3((_wing_box[sd][1] as Vector3).x, 0.2, (_wing_box[sd][1] as Vector3).z)
	cs.shape = bx
	rb.add_child(cs)
	rb.linear_velocity = velocity * 0.5 + Vector3(0, 2.0, 0)
	rb.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-2, 2), randf_range(-3, 3))
	sc.get_tree().create_timer(30.0).timeout.connect(func(): if is_instance_valid(rb): rb.queue_free())
	FX.sparks(sc, wp)
	sc.audio.play("crash", wp, 3.0)
	if _smoke == null:
		_smoke = FX.smoke_emitter(model_root, Vector3(sd * 1.2, 1.6, 0.4))
	v *= 0.85
	take_damage(35.0)
	if driver != null and sc.has_method("_msg"):
		sc._msg("ASA ARRANCADA!", true)
var tail_broken := false
var prop_broken := false
func _part_hit(wp: Vector3) -> void:
	var lp: Vector3 = global_transform.affine_inverse() * wp
	var hs: Vector3 = body_size * 0.5
	var sc := get_tree().current_scene
	var what := ""
	if kind == "plane":
		if absf(lp.x) > hs.x * 0.45 and wing_broken == 0.0:
			_break_wing(signf(lp.x), wp)
			return
		elif lp.z < -hs.z * 0.45 and not tail_broken:
			tail_broken = true
			what = "CAUDA"
		elif lp.z > hs.z * 0.55 and not prop_broken:
			prop_broken = true
			what = "HÉLICE"
	else:
		if lp.z < -hs.z * 0.4 and not tail_broken:
			tail_broken = true
			what = "ROTOR DE CAUDA"
		elif lp.y > hs.y * 1.3 and not _fall:
			_fall = true
			rotor_hp = 0.0
			what = "HÉLICE"
	if what == "":
		return
	FX.sparks(sc, wp)
	sc.audio.play("crash", wp, 2.0)
	if _smoke == null:
		_smoke = FX.smoke_emitter(model_root, Vector3(lp.x * 0.6, 1.0, lp.z * 0.6))
	if driver != null and sc.has_method("_msg"):
		sc._msg(what + " DANIFICADA!", true)

func _gunner_down(g: Dictionary) -> void:
	# (Lote 60) atirador baleado morre caído no banco (não sai voando em ragdoll do helicóptero)
	var h = g.h
	var gp: Vector3 = h.global_position
	var sc := get_tree().current_scene
	FX.blood_burst(sc, gp + Vector3(0, 1.0, 0), Vector3.UP, 18)
	sc.audio.play("scream", gp, 0.0)
	if h.gun and is_instance_valid(h.gun):
		h.gun.queue_free()
		h.gun = null
	h.gun_kind = ""
	h.aiming = false
	h.slumped = true
	h.rotation.y = 0.0
	h.animate(0, 0)
	gunners.erase(g)
	if gunners.is_empty():
		crew_dead = true

func explode() -> void:
	if dead:
		return
	dead = true
	engine_on = false
	if "siren_on" in self:
		set("siren_on", false)
	var burnt := M.plain(Color(0.06, 0.055, 0.05), 0.95)
	for n in model_root.find_children("*", "MeshInstance3D", true, false):
		n.material_override = burnt
	if _fire == null:
		_fire = FX.fire_emitter(model_root, Vector3(0, 1.0, 0))
	destroyed.emit(self)

var _inited := false
var _fdt := 0.0
var _fk := 0
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _physics_process(dt: float) -> void:
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _physics_process_body(dt: float) -> void:
	if not _inited:
		_inited = true
		yaw = rotation.y
	_t += dt
	if _rot_main:
		_rot_main.rotate_y(dt * (28.0 if engine_on or _fall else 0.0))
	if _rot_tail:
		_rot_tail.rotate_x(dt * (40.0 if engine_on else 0.0))
	if _prop:
		_prop.rotate_z(dt * (30.0 * clampf(v / 10.0 + (0.4 if engine_on else 0.0), 0.0, 1.5)))
	# otimização (Lote 36): barco de patrulha com piloto NPC longe do jogador anda "no trilho"
	# (sem move_and_slide, 1 a cada 4 passos com o tempo somado; não há onde bater no mar aberto)
	if kind == "boat" and driver == null and npc_drv != null and not ai_path.is_empty() and not dead and not sinking and not has_meta("race_thr"):
		_far_chk -= dt
		if _far_chk <= 0.0:
			_far_chk = 0.5
			var pl2 = world2.main.player if world2 and world2.main else null
			_far = pl2 != null and global_position.distance_squared_to(pl2.global_position) > 200.0 * 200.0
		if _far:
			_fdt += dt
			_fk += 1
			if _fk % 4 != 0:
				return
			var fd := _fdt
			_fdt = 0.0
			var tp: Vector3 = ai_path[ai_i]
			var to := tp - global_position
			to.y = 0
			if to.length() < 25.0:
				ai_i = (ai_i + 1) % ai_path.size()
			steer_in = clampf(wrapf(atan2(to.x, to.z) - yaw, -PI, PI) * 1.5, -1.0, 1.0)
			throttle = 0.6
			engine_on = true
			var vmax2 := 30.0 if subkind == "jetski" else (10.0 if subkind == "ship" else 26.0)
			v = clampf(v + throttle * (14.0 if subkind == "jetski" else (2.5 if subkind == "ship" else 11.0)) * fd - v * 0.35 * fd * (0.3 if subkind == "ship" else 1.0), -6.0, vmax2)
			yaw += steer_in * (1.6 if subkind == "jetski" else (0.18 if subkind == "ship" else 1.1)) * clampf(absf(v) / 5.0, 0.0, 1.0) * fd
			var fwd2 := Vector3(sin(yaw), 0, cos(yaw))
			velocity = fwd2 * v
			linear_velocity = velocity
			global_position = Vector3(global_position.x, WATER_Y - (0.55 if subkind != "ship" else 3.2), global_position.z) + fwd2 * v * fd
			rotation = Vector3(0, yaw, 0)
			return
	# otimização: veículo parado, sem piloto e longe do jogador não roda física
	if not dead and driver == null and ai_mode == "" and (npc_drv == null or ai_path.is_empty()) and not sinking and not _fall and absf(v) < 0.05 and velocity.length_squared() < 0.01 and absf(throttle) < 0.01:
		_far_chk -= dt
		if _far_chk <= 0.0:
			_far_chk = 0.5
			var pl = world2.main.player if world2 and world2.main else null
			_far = pl != null and global_position.distance_squared_to(pl.global_position) > 90.0 * 90.0
		if _far:
			return
	else:
		_far = false
	if sinking:
		velocity = velocity.lerp(Vector3(0, -1.4, 0), dt * 1.5)
		move_and_slide()
		model_root.rotation.x = lerpf(model_root.rotation.x, 0.5, dt * 0.3)
		return
	# limites: alto demais ou longe demais = o motor falha e a aeronave cai
	if kind in ["plane", "heli"] and not dead and not _fall and (global_position.y > MAX_ALT or Vector2(global_position.x, global_position.z).length() > MAX_DIST):
		_fall = true
		if _smoke == null:
			_smoke = FX.smoke_emitter(model_root, Vector3(0, 1.2, -0.5))
	# na água: afunda (avião/helicóptero que cai no mar, barco destruído)
	if world2 and world2.is_water(global_position.x, global_position.z) and global_position.y < world2.WATER_Y + (0.6 if kind != "boat" else -0.2) and (kind != "boat" or dead):
		_sink()
		return
	# destroços de avião/helicóptero: caem, deslizam um pouco pelo impacto e PARAM; depois de ~30 s
	# afundam devagar no chão e somem (antes o "motor" morto continuava empurrando a carcaça)
	if dead and kind in ["plane", "heli"]:
		_wreck_phys(dt)
		return
	var before := velocity
	# piloto pulou com a aeronave no ar: ela perde o controle, cai girando e explode no que bater
	if kind in ["plane", "heli"] and not dead:
		if driver == null and _had_driver and ai_mode == "" and npc_drv == null and global_position.y > 3.0:
			# pousado (telhado, heliponto, chão): só sair não estraga nada
			var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.5, 0), global_position + Vector3(0, -2.5, 0), 1)
			q.exclude = [get_rid()]
			var landed: bool = not get_world_3d().direct_space_state.intersect_ray(q).is_empty() and absf(velocity.y) < 3.0 and absf(v) < 6.0
			if not landed:
				_fall = true
				_abandoned = true
		_had_driver = driver != null
	match kind:
		"boat": _boat_phys(dt)
		"plane": _plane_phys(dt)
		"heli": _heli_phys(dt)
		"tank": _tank_phys(dt)
	if _abandoned and not dead and (get_slide_collision_count() > 0 or global_position.y <= 0.05):
		explode()
	linear_velocity = velocity
	# barco/jet-ski andando: respingos na popa e nas laterais
	if kind == "boat" and not sinking and absf(v) > 4.0:
		_spl_t -= dt
		if _spl_t <= 0.0:
			_spl_t = 0.22 if subkind == "jetski" else 0.32
			var sc := get_tree().current_scene
			if sc.cam.global_position.distance_to(global_position) < 70.0:
				var back := -global_transform.basis.z * body_size.z * 0.45
				FX.splash(sc, Vector3(global_position.x, WATER_Y, global_position.z) + back, 0.2 + absf(v) / 70.0)
	# avião/helicóptero raspando a ponta: quebra a peça que bateu (asa, cauda, hélice, rotor)
	if kind in ["plane", "heli"] and get_slide_collision_count() > 0 and (before - velocity).length() > 2.5:
		for ci in get_slide_collision_count():
			var kc := get_slide_collision(ci)
			if kc.get_normal().y < 0.7:          # chão/pouso não conta, só parede/prédio/muro
				_part_hit(kc.get_position())
	# batida em parede/prédio
	if get_slide_collision_count() > 0:
		var dv := (before - velocity).length()
		if dv > 7.0:
			take_damage((dv - 7.0) * (6.0 if kind != "boat" else 3.0))
			crashed.emit(self, dv)
			if kind == "plane" and dv > 14.0:
				explode()

var _wreck_t := 0.0
func _wreck_phys(dt: float) -> void:
	_wreck_t += dt
	_fall = false
	v = 0.0
	throttle = 0.0
	if _wreck_t > 32.0:
		global_position.y -= dt * 0.35
		if _wreck_t > 48.0:
			var mn = get_tree().current_scene
			if mn and mn.get("cars") != null:
				mn.cars.erase(self)
			queue_free()
		return
	velocity.y -= 14.0 * dt
	var grounded := is_on_floor() or global_position.y <= 0.02
	var hv := Vector3(velocity.x, 0, velocity.z)
	hv = hv.move_toward(Vector3.ZERO, dt * (14.0 if grounded else 1.5))
	velocity = Vector3(hv.x, velocity.y, hv.z)
	move_and_slide()
	if global_position.y < 0.0:
		global_position.y = 0.0
		velocity.y = 0.0
	if grounded:
		pitch = lerpf(pitch, 0.0, dt * 2.0)
		roll = lerpf(roll, 0.0, dt * 2.0)
	else:
		# caindo: gira e embica (a carcaça não plana nem fica parada no ar)
		roll += dt * (1.4 if kind == "plane" else 2.2)
		pitch = lerpf(pitch, -0.6, dt * 0.8)
		yaw += dt * (0.4 if kind == "plane" else 1.6)
	basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.FORWARD, roll)
	linear_velocity = velocity

# ---------------------------------------------------------------- barco
func _boat_phys(dt: float) -> void:
	# piloto NPC: segue a rota de patrulha em volta da ilha
	if driver == null and npc_drv != null and not ai_path.is_empty() and not dead:
		var tp: Vector3 = ai_path[ai_i]
		var to := tp - global_position
		to.y = 0
		if to.length() < 25.0:
			ai_i = (ai_i + 1) % ai_path.size()
		var want := atan2(to.x, to.z)
		steer_in = clampf(wrapf(want - yaw, -PI, PI) * 1.5, -1.0, 1.0)
		throttle = float(get_meta("race_thr", 0.6))    # corrida de jet ski (minigames.gd)
	var drive := not dead and (driver != null or ai_target != null or throttle != 0.0)
	engine_on = drive
	var vmax := (30.0 if subkind == "jetski" else (10.0 if subkind == "ship" else 26.0)) * float(get_meta("vmax_k", 1.0))
	var acc := throttle * (14.0 if subkind == "jetski" else (2.5 if subkind == "ship" else 11.0)) if drive else 0.0
	v += acc * dt
	v -= v * (0.35 if absf(throttle) > 0.05 else 0.9) * dt * (0.3 if subkind == "ship" else 1.0)
	v = clampf(v, -6.0, vmax)
	yaw += steer_in * (1.6 if subkind == "jetski" else (0.18 if subkind == "ship" else 1.1)) * clampf(absf(v) / 5.0, 0.0, 1.0) * signf(v + 0.01) * dt
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var next := global_position + fwd * v * dt
	# perto da areia: encalha devagar (sem "parede invisível" na linha da água); bem dentro da terra, bate
	if world2:
		var sdn: float = world2.sea_dist(next.x, next.z)
		if sdn < -6.0:
			v = -v * 0.3
			if absf(v) > 4.0:
				take_damage(absf(v) * 2.0)
		elif sdn < 3.0:
			v = move_toward(v, 0.0, dt * (6.0 + absf(v) * 0.8))
	velocity = fwd * v
	var float_y := WATER_Y - (0.55 if subkind != "ship" else 3.2)
	velocity.y = (float_y - global_position.y) * 6.0 if not dead else -0.6
	move_and_slide()
	if dead and global_position.y < -2.5:
		queue_free()
	# balanço nas ondas e empinar com a aceleração
	rotation = Vector3(0, yaw, 0)
	var wk: float = world2.wave_k if world2 else 0.0
	var big := 1.0 + wk * (6.0 if subkind != "ship" else 1.5)
	model_root.rotation.x = -clampf(v / 26.0, 0.0, 1.0) * 0.12 + sin(_t * 1.7) * 0.025 * big
	model_root.rotation.z = sin(_t * 1.1 + 0.7) * 0.02 * big * wk
	model_root.position.y = sin(_t * 0.9) * 0.25 * wk
	model_root.rotation.z = sin(_t * 1.3) * 0.03 - steer_in * clampf(v / 20.0, 0.0, 1.0) * 0.12

# ---------------------------------------------------------------- tanque (Lote 55)
var turret: Node3D
var barrel: Node3D
var _tread := 0.0
func _tank_model(paint: Color) -> void:
	var olive := paint
	var dark := Color(0.12, 0.13, 0.1)
	var st := _st()
	CM._box(st, Vector3(3.2, 1.0, 6.6), Vector3(0, 1.15, 0), olive)
	CM._box(st, Vector3(2.6, 0.5, 5.4), Vector3(0, 1.85, -0.2), olive.darkened(0.1))
	CM._box(st, Vector3(3.0, 0.25, 0.5), Vector3(0, 1.2, 3.35), olive.darkened(0.2))
	for sd in [-1.0, 1.0]:
		CM._box(st, Vector3(0.75, 1.0, 7.0), Vector3(1.55 * sd, 0.55, 0), dark)
		CM._box(st, Vector3(0.9, 0.12, 7.0), Vector3(1.55 * sd, 1.1, 0), olive.darkened(0.25))     # para-lama da esteira
		for k in 6:
			CM._box(st, Vector3(0.8, 0.7, 0.7), Vector3(1.55 * sd, 0.45, -2.7 + k * 1.08), Color(0.2, 0.2, 0.18))
	for k in 4:
		CM._box(st, Vector3(0.5, 0.35, 0.35), Vector3(-0.9 + k * 0.6, 2.2, -2.7), Color(0.35, 0.3, 0.2))     # caixas atrás
	_commit(st, model_root)
	turret = Node3D.new()
	turret.position = Vector3(0, 2.1, -0.3)
	model_root.add_child(turret)
	var st2 := _st()
	CM._box(st2, Vector3(2.3, 0.9, 2.8), Vector3(0, 0.45, 0), olive.lightened(0.05))
	CM._box(st2, Vector3(0.7, 0.35, 0.7), Vector3(0.6, 1.05, -0.5), dark)      # escotilha
	CM._box(st2, Vector3(0.12, 0.12, 0.9), Vector3(-0.7, 1.05, 0.2), dark)     # metralhadora de cima
	_commit(st2, turret)
	barrel = Node3D.new()
	barrel.position = Vector3(0, 0.5, 1.3)
	turret.add_child(barrel)
	var st3 := _st()
	CM._box(st3, Vector3(0.28, 0.28, 3.8), Vector3(0, 0, 1.9), dark)
	CM._box(st3, Vector3(0.4, 0.4, 0.6), Vector3(0, 0, 3.7), dark)
	_commit(st3, barrel)

## ponta do cano (canhão sai daqui)
func barrel_tip() -> Vector3:
	if barrel:
		return barrel.global_transform * Vector3(0, 0, 4.1)
	return global_position + global_transform.basis.z * 4.0 + Vector3(0, 2.6, 0)

func _tank_phys(dt: float) -> void:
	var drive := not dead and driver != null
	engine_on = drive
	if drive:
		v += throttle * 6.5 * dt
	v -= v * (0.6 if absf(throttle) > 0.05 else 2.2) * dt
	v = clampf(v, -4.5, 11.0)
	# esteiras: gira até parado (gira no próprio eixo)
	yaw += steer_in * (0.95 if absf(v) < 1.0 else 0.75) * dt * (signf(v) if absf(v) > 0.5 else 1.0) * (1.0 if drive else 0.0)
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var vy0 := velocity.y
	velocity = fwd * v
	velocity.y = -1.0 if is_on_floor() else vy0 - 22.0 * dt
	move_and_slide()
	rotation = Vector3(0, yaw, 0)
	# empurra carros que estão no caminho (o tanque não para por causa de um carro)
	for ci in get_slide_collision_count():
		var col := get_slide_collision(ci).get_collider()
		if col is RigidBody3D and absf(v) > 2.0:
			col.apply_central_impulse(fwd * absf(v) * col.mass * 0.15)
			if col.has_method("take_damage"):
				col.take_damage(absf(v) * 1.5 * dt * 40.0)
			v *= 0.92
	# torre segue a câmera (com o jogador dirigindo)
	if turret and drive:
		var sc := get_tree().current_scene
		if sc and sc.get("cam") != null:
			var cd: Vector3 = -sc.cam.global_transform.basis.z
			var want := atan2(cd.x, cd.z) - yaw
			turret.rotation.y = lerp_angle(turret.rotation.y, want, minf(1.0, dt * 2.5))
			barrel.rotation.x = lerpf(barrel.rotation.x, clampf(-cd.y * 1.2, -0.35, 0.25), minf(1.0, dt * 3.0))
	_tread += absf(v) * dt
	model_root.position.y = sin(_tread * 3.0) * 0.015 * clampf(absf(v), 0.0, 1.0)

# ---------------------------------------------------------------- avião
func _plane_phys(dt: float) -> void:
	var on_ground := global_position.y < 0.15
	engine_on = driver != null and not dead
	var thr := throttle if engine_on else 0.0
	v += (thr * ((26.0 if armed else 16.0) if thr > 0 else 22.0) - v * (0.1 if armed else 0.12)) * dt
	v = clampf(v, 0.0, 98.0 if armed else 62.0)
	if on_ground:
		yaw += steer_in * 0.8 * clampf(v / 8.0, 0.0, 1.0) * dt
		roll = lerpf(roll, 0.0, dt * 4.0)
		var want_pitch := 0.0
		if v > 24.0 and stick.y < -0.2:
			want_pitch = 0.25     # decolagem: puxe o manche (joystick para trás)
		pitch = lerpf(pitch, want_pitch, dt * 2.0)
		vy = 0.0
	else:
		roll = lerpf(roll, -stick.x * 0.95, dt * 2.5)
		pitch = clampf(pitch - stick.y * 1.1 * dt, -0.9, 0.9)
		yaw += roll * 0.9 * dt
	if _fall:
		roll += dt * 2.5
		pitch = lerpf(pitch, -0.7, dt)
	# peças quebradas
	if not on_ground:
		if wing_broken != 0.0:
			roll += wing_broken * dt * 1.4          # rola para o lado sem asa
			pitch -= dt * 0.12
		if tail_broken:
			yaw += sin(_t * 1.7) * dt * 0.9         # sem leme: guinada descontrolada
			pitch = lerpf(pitch, -0.45, dt * 0.35)  # embica
	if prop_broken:
		v = move_toward(v, 0.0, dt * 6.0)          # sem hélice: perde força e plana até cair
	if not on_ground and v > 6.0:
		_wing_probe(dt)
	var fwd := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var vel := fwd * v
	# sustentação: abaixo de 20 m/s o avião afunda (estol)
	var lift := clampf((v - 14.0) / 10.0, 0.0, 1.0) * (0.3 if wing_broken != 0.0 else 1.0)
	if not on_ground or pitch > 0.05:
		vy = lerpf(vy, -9.0 * (1.0 - lift), dt * 1.5)
		vel.y += vy
	if _fall:
		vel.y -= 12.0
	velocity = vel
	move_and_slide()
	# sem asa (ou caindo) e tocou em qualquer coisa: explode (antes "pousava" na calçada sem asas)
	if (wing_broken != 0.0 or _fall) and get_slide_collision_count() > 0 and global_position.y < 40.0:
		explode()
		return
	if global_position.y < 0.0:
		var impact := -vel.y
		global_position.y = 0.0
		if impact > 7.0 or pitch < -0.35 or _fall or absf(roll) > 0.8:
			explode()
			v = 0.0
		pitch = maxf(pitch, 0.0)
	rotation = Vector3(0, 0, 0)
	basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.FORWARD, -roll)

# ---------------------------------------------------------------- helicóptero
var _av_t := 0.0
var _av_y := 0.0
var _av_slow := 1.0
var _av_floor := -100.0
func _heli_phys(dt: float) -> void:
	engine_on = (driver != null or ai_mode != "") and not dead
	var target_v := Vector3.ZERO
	var climb := 0.0
	if ai_mode == "follow" and ai_target and is_instance_valid(ai_target):
		# polícia: circula o alvo a 22 m de altura
		var c := ai_target.global_position + Vector3(cos(_t * 0.35) * 18.0, 0, sin(_t * 0.35) * 18.0)
		var to := c - global_position
		to.y = 0
		# longe do alvo vem a toda (senão demorava minutos para chegar); perto segue a velocidade da estrela
		# Lote 46: mais lento (era 36 m/s longe)
		target_v = to.limit_length(ai_speed if to.length() < 80.0 else maxf(ai_speed, 26.0))
		# Lote 40: longe voa ALTO (acima dos prédios) e só desce perto; sondas à frente e embaixo
		# sobem por cima do que estiver no caminho (antes batia em prédio e caía antes de chegar)
		var hd := to.length()
		var want_y: float = ai_target.global_position.y + (22.0 if hd < 70.0 else lerpf(22.0, 58.0, clampf((hd - 70.0) / 60.0, 0.0, 1.0)))
		# Lote 46: o jogador voando (helicóptero/avião): acompanha a altura dele em vez de ficar por cima
		var mn = get_tree().current_scene
		var pv = mn.player.vehicle if mn and mn.get("player") else null
		var air_t: bool = pv != null and pv != self and pv.get("kind") in ["heli", "plane"] and pv.global_position.y > 6.0
		if air_t:
			want_y = pv.global_position.y + 1.5
		_av_t -= dt
		if _av_t <= 0.0:
			_av_t = 0.2
			_av_y = 0.0
			var ss := get_world_3d().direct_space_state
			var hv0 := Vector3(velocity.x, 0, velocity.z)
			var dirv: Vector3 = hv0.normalized() if hv0.length() > 1.0 else to.normalized()
			for k in 3:
				var o: Vector3 = global_position + Vector3(0, -2.0 + k * 1.5, 0)
				var q := PhysicsRayQueryParameters3D.create(o, o + dirv * clampf(10.0 + hv0.length() * 1.6, 12.0, 60.0), 1)
				q.exclude = [get_rid()]
				var r := ss.intersect_ray(q)
				if not r.is_empty() and r.collider != ai_target and r.collider != pv:
					_av_y = maxf(_av_y, 14.0)
					_av_slow = 0.35
			var qd := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3(0, -60, 0), 1)
			qd.exclude = [get_rid()]
			var rd := ss.intersect_ray(qd)
			_av_floor = rd.position.y if not rd.is_empty() and rd.collider != ai_target and rd.collider != pv else -100.0
		if _av_floor > -99.0:
			want_y = maxf(want_y, _av_floor + 12.0)
		if _av_y > 0.0:
			want_y = maxf(want_y, global_position.y + _av_y)
			target_v *= _av_slow
		_av_slow = minf(1.0, _av_slow + dt * 0.6)
		climb = clampf((want_y - global_position.y) * 0.9, -6.0, 12.0)
		var face := ai_target.global_position - global_position
		yaw = lerp_angle(yaw, atan2(face.x, face.z), dt * 1.5)
	elif ai_mode == "leave":
		target_v = Vector3(sin(yaw), 0, cos(yaw)) * 25.0
		climb = 4.0
	elif engine_on:
		yaw -= stick.x * 1.4 * dt
		var fwd := Vector3(sin(yaw), 0, cos(yaw))
		target_v = fwd * stick.y * (38.0 if armed else 30.0)
		climb = (throttle * 7.0) if absf(throttle) > 0.05 else 0.0
	var hv := Vector3(velocity.x, 0, velocity.z).lerp(target_v, dt * 1.2)
	var vyy := lerpf(velocity.y, climb, dt * 2.0)
	if not engine_on:
		vyy = velocity.y - 14.0 * dt
		hv = hv.lerp(Vector3.ZERO, dt * 0.5)
	var on_gnd := is_on_floor()
	if tail_broken and not _fall and not (on_gnd and v < 1.0 and not engine_on):
		yaw += dt * 3.2                             # sem rotor de cauda: gira sem parar
		vyy -= dt * 1.5
	if _fall:
		yaw += dt * 4.0
		vyy = velocity.y - 10.0 * dt
	var vy_before := vyy
	velocity = Vector3(hv.x, vyy, hv.z)
	move_and_slide()
	# (Lote 60) caindo e tocou num chão/telhado: forte explode; devagar (ex.: parado no heliponto
	# e pegando fogo) para de girar e fica no chão, queimando
	if _fall and is_on_floor():
		if vy_before < -9.0:
			explode()
			return
		_fall = false
		engine_on = false
		ai_mode = ""
		velocity = Vector3.ZERO
	if global_position.y < 0.0:
		if velocity.y < -9.0 or _fall:
			explode()
		global_position.y = 0.0
		velocity.y = 0.0
	# inclina para onde acelera
	var local := Basis(Vector3.UP, yaw).inverse() * hv
	pitch = lerpf(pitch, -clampf(local.z / 30.0, -1, 1) * 0.25, dt * 3.0)
	roll = lerpf(roll, clampf(local.x / 30.0, -1, 1) * 0.25, dt * 3.0)
	basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.FORWARD, roll)
	v = hv.length()

# ---------------------------------------------------------------- modelos
func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _commit(st: SurfaceTool, parent: Node3D, mat: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat if mat else CM.vc_mat()
	parent.add_child(mi)
	return mi

func _glass() -> StandardMaterial3D:
	var g := StandardMaterial3D.new()
	g.albedo_color = Color(0.1, 0.16, 0.22, 0.55)
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g.metallic = 0.8
	g.roughness = 0.05
	return g

func _cyl(r: float, h: float, seg := 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

func _boat(paint: Color) -> void:
	var st := _st()
	var white := Color(0.93, 0.93, 0.92)
	# casco: fatias que afinam na proa
	for i in 12:
		var z := lerpf(-2.9, 2.2, i / 11.0)
		var w := 2.1 * (1.0 - pow(clampf((z - 0.2) / 2.2, 0.0, 1.0), 1.6) * 0.85)
		CM._box(st, Vector3(w, 0.9, 0.46), Vector3(0, 0.45 + clampf((z - 0.8) * 0.15, 0, 0.25), z), white)
		CM._box(st, Vector3(w + 0.02, 0.22, 0.46), Vector3(0, 0.25, z), paint)
	CM._ell(st, Vector3(0, 0.62, 2.55), Vector3(0.55, 0.62, 1.2), white)
	CM._box(st, Vector3(1.7, 0.1, 3.6), Vector3(0, 0.88, -0.6), Color(0.55, 0.42, 0.28))    # piso
	CM._box(st, Vector3(0.6, 0.85, 0.6), Vector3(0.35, 1.2, 0.35), Color(0.85, 0.85, 0.84))  # console
	CM._box(st, Vector3(0.5, 0.15, 0.5), Vector3(0.35, 1.0, -0.4), Color(0.1, 0.1, 0.12))    # banco
	CM._box(st, Vector3(0.5, 0.55, 0.1), Vector3(0.35, 1.3, -0.62), Color(0.1, 0.1, 0.12))
	CM._box(st, Vector3(1.6, 0.4, 0.5), Vector3(0, 1.08, -2.3), Color(0.1, 0.1, 0.12))       # banco de trás
	CM._box(st, Vector3(0.45, 1.0, 0.45), Vector3(0, 0.9, -3.05), Color(0.12, 0.12, 0.13))   # motor de popa
	CM._box(st, Vector3(0.15, 0.7, 0.15), Vector3(0, 0.3, -3.1), Color(0.3, 0.3, 0.32))
	_commit(st, model_root)
	var g := _st()
	CM._box(g, Vector3(0.9, 0.45, 0.04), Vector3(0.35, 1.82, 0.7), Color(1, 1, 1))
	var gm := _commit(g, model_root, _glass())
	gm.rotation.x = -0.4

func _plane(paint: Color) -> void:
	var st := _st()
	var white := Color(0.93, 0.93, 0.92)
	CM._ell(st, Vector3(0, 1.3, 0.2), Vector3(1.3, 1.35, 7.6), white)                   # fuselagem
	CM._ell(st, Vector3(0, 1.32, 0.0), Vector3(1.32, 0.3, 7.4), paint)                  # faixa
	CM._box(st, Vector3(1.3, 0.14, 1.6), Vector3(0, 1.85, 0.6), white)                  # raiz da asa (sobre a fuselagem)
	for s in [-1.0, 1.0]:
		# cada meia-asa é uma malha própria: bateu num prédio, quebra e cai
		var ws := _st()
		CM._box(ws, Vector3(4.6, 0.14, 1.6), Vector3(2.95 * s, 1.85, 0.6), white)
		CM._box(ws, Vector3(0.6, 0.16, 1.62), Vector3(4.9 * s, 1.85, 0.6), paint)       # pontas
		CM._prim(ws, _cyl(0.04, 1.3, 6), Transform3D(Basis(Vector3.FORWARD, 0.5 * s), Vector3(1.2 * s, 1.25, 0.6)), Color(0.3, 0.3, 0.32))
		_wings[s] = _commit(ws, model_root)
		_wing_box[s] = [Vector3(2.95 * s, 1.85, 0.6), Vector3(4.6, 0.5, 1.6)]
	CM._box(st, Vector3(3.6, 0.1, 0.9), Vector3(0, 1.5, -3.4), white)                  # estabilizador
	CM._box(st, Vector3(0.1, 1.4, 1.1), Vector3(0, 2.1, -3.45), paint)                 # leme
	# trem de pouso
	for p in [Vector3(1.2, 0.35, 0.9), Vector3(-1.2, 0.35, 0.9), Vector3(0, 0.3, 3.0)]:
		CM._prim(st, _cyl(0.32, 0.18, 12), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), p), Color(0.05, 0.05, 0.05))
		CM._box(st, Vector3(0.08, 0.7, 0.08), p + Vector3(0, 0.4, 0), Color(0.3, 0.3, 0.32))
	CM._box(st, Vector3(0.7, 0.1, 0.8), Vector3(0, 0.95, 0.6), Color(0.12, 0.12, 0.13))  # banco
	CM._box(st, Vector3(0.8, 0.35, 0.15), Vector3(0, 1.45, 1.55), Color(0.1, 0.1, 0.1)) # painel
	_commit(st, model_root)
	var g := _st()
	CM._ell(g, Vector3(0, 1.95, 1.0), Vector3(0.95, 0.7, 2.0), Color(1, 1, 1))
	_commit(g, model_root, _glass())
	_prop = Node3D.new()
	_prop.position = Vector3(0, 1.3, 4.0)
	model_root.add_child(_prop)
	var ps := _st()
	CM._box(ps, Vector3(0.18, 2.3, 0.06), Vector3.ZERO, Color(0.08, 0.08, 0.08))
	CM._ell(ps, Vector3(0, 0, 0.1), Vector3(0.35, 0.35, 0.4), paint)
	_commit(ps, _prop)

func _heli(paint: Color, pol: bool) -> void:
	var st := _st()
	var c2 := Color(0.12, 0.12, 0.14) if pol else Color(0.9, 0.9, 0.9)
	CM._ell(st, Vector3(0, 1.5, 0.4), Vector3(2.1, 1.9, 4.0), paint)
	CM._box(st, Vector3(0.35, 0.4, 4.6), Vector3(0, 1.75, -3.6), paint)
	CM._box(st, Vector3(0.12, 1.1, 0.7), Vector3(0, 2.3, -5.7), c2)
	CM._box(st, Vector3(1.4, 0.08, 0.5), Vector3(0, 1.8, -5.4), c2)
	CM._box(st, Vector3(0.6, 0.4, 0.8), Vector3(0, 2.55, 0.2), c2)                       # motor
	for s in [-1.0, 1.0]:
		CM._box(st, Vector3(0.1, 0.1, 3.4), Vector3(1.0 * s, 0.08, 0.3), Color(0.15, 0.15, 0.16))   # esquis
		CM._box(st, Vector3(0.08, 0.6, 0.08), Vector3(0.9 * s, 0.4, 1.0), Color(0.15, 0.15, 0.16))
		CM._box(st, Vector3(0.08, 0.6, 0.08), Vector3(0.9 * s, 0.4, -0.5), Color(0.15, 0.15, 0.16))
	CM._box(st, Vector3(1.4, 0.12, 0.6), Vector3(0, 0.75, 0.2), Color(0.1, 0.1, 0.12))
	if pol:
		CM._box(st, Vector3(2.12, 0.25, 2.0), Vector3(0, 1.4, 0.0), Color(0.95, 0.95, 0.95))
	_commit(st, model_root)
	var g := _st()
	CM._ell(g, Vector3(0, 1.7, 1.55), Vector3(1.8, 1.5, 1.8), Color(1, 1, 1))
	_commit(g, model_root, _glass())
	_rot_main = Node3D.new()
	_rot_main.position = Vector3(0, 2.85, 0.2)
	model_root.add_child(_rot_main)
	var rs := _st()
	for q in 2:
		CM._prim(rs, _blade(), Transform3D(Basis(Vector3.UP, q * PI * 0.5), Vector3.ZERO), Color(0.1, 0.1, 0.1))
	_commit(rs, _rot_main)
	_rot_tail = Node3D.new()
	_rot_tail.position = Vector3(0.25, 2.3, -5.7)
	model_root.add_child(_rot_tail)
	var ts := _st()
	CM._box(ts, Vector3(0.04, 1.3, 0.14), Vector3.ZERO, Color(0.1, 0.1, 0.1))
	CM._box(ts, Vector3(0.04, 0.14, 1.3), Vector3.ZERO, Color(0.1, 0.1, 0.1))
	_commit(ts, _rot_tail)

func _blade() -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(0.28, 0.04, 10.4)
	return b


func _jetski(paint: Color) -> void:
	var st := _st()
	CM._ell(st, Vector3(0, 0.45, 0.1), Vector3(1.1, 0.55, 3.2), paint)
	CM._ell(st, Vector3(0, 0.32, 0.0), Vector3(1.15, 0.3, 3.1), Color(0.95, 0.95, 0.95))
	CM._ell(st, Vector3(0, 0.82, -0.45), Vector3(0.45, 0.22, 1.2), Color(0.08, 0.08, 0.1))   # banco
	CM._box(st, Vector3(0.5, 0.35, 0.3), Vector3(0, 0.95, 0.55), paint.darkened(0.3))        # console
	CM._box(st, Vector3(0.75, 0.05, 0.05), Vector3(0, 1.15, 0.5), Color(0.1, 0.1, 0.1))      # guidão
	_commit(st, model_root)

## navio de carga: casco, ponte de comando na popa e contêineres no convés
func _ship(paint: Color) -> void:
	var st := _st()
	var hull := Color(0.15, 0.2, 0.3)
	for i in 21:
		var z := lerpf(-21.0, 21.0, i / 20.0)
		var w := 9.0 * (1.0 - pow(clampf((z - 10.0) / 11.0, 0.0, 1.0), 1.5) * 0.8)
		CM._box(st, Vector3(w, 5.0, 2.1), Vector3(0, 2.5, z), hull)
		CM._box(st, Vector3(w + 0.05, 1.0, 2.1), Vector3(0, 0.5, z), Color(0.6, 0.1, 0.08))
	CM._box(st, Vector3(8.6, 0.2, 40.0), Vector3(0, 5.1, 0), Color(0.45, 0.45, 0.42))
	CM._box(st, Vector3(8.0, 6.0, 6.0), Vector3(0, 8.0, -15.5), Color(0.92, 0.92, 0.9))     # ponte
	CM._box(st, Vector3(8.4, 0.3, 6.4), Vector3(0, 11.1, -15.5), Color(0.3, 0.3, 0.32))
	CM._box(st, Vector3(1.2, 4.0, 1.2), Vector3(0, 13.0, -17.0), Color(0.75, 0.12, 0.1))   # chaminé
	var cc := [Color(0.75, 0.2, 0.1), Color(0.1, 0.35, 0.6), Color(0.85, 0.6, 0.1), Color(0.2, 0.5, 0.3)]
	for r in 6:
		for c in 3:
			for h in 2:
				CM._box(st, Vector3(2.4, 2.5, 5.8), Vector3(-2.7 + c * 2.7, 6.45 + h * 2.55, -8.0 + r * 4.6 + 2.0), cc[(r + c + h) % 4])
	_commit(st, model_root)

# ---------------------------------------------------------------- caça (asa delta, cockpit, mísseis sob as asas)
func _fighter(paint: Color) -> void:
	var st := _st()
	var dark := paint.darkened(0.35)
	CM._ell(st, Vector3(0, 1.5, 0), Vector3(1.5, 1.35, 13.0), paint)                  # fuselagem
	CM._ell(st, Vector3(0, 1.5, 6.1), Vector3(0.5, 0.5, 1.6), Color(0.2, 0.2, 0.22))    # cone do nariz
	for s in [-1.0, 1.0]:
		var main_st := st
		st = _st()
		# asa delta: triângulo grosso (quadriláteros em cima e embaixo)
		var a := Vector3(0.6 * s, 1.35, 2.0)
		var bb := Vector3(4.8 * s, 1.3, -3.2)
		var cc := Vector3(0.6 * s, 1.35, -4.4)
		# faces dos dois lados (cima e baixo), com cor e normal explícitas
		for y in [0.0, -0.14]:
			st.set_color(paint)
			st.set_normal(Vector3.UP if y == 0.0 else Vector3.DOWN)
			var p0: Vector3 = a + Vector3(0, y, 0)
			var p1: Vector3 = bb + Vector3(0, y, 0)
			var p2: Vector3 = cc + Vector3(0, y, 0)
			CM._tri(st, p0, p1, p2)
			CM._tri(st, p0, p2, p1)
		CM._box(st, Vector3(0.12, 0.2, 1.4), bb + Vector3(0, -0.05, 0.4), dark)
		CM._prim(st, _cyl(0.13, 2.0, 8), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(2.6 * s, 1.08, -1.0)), Color(0.85, 0.85, 0.82))
		CM._ell(st, Vector3(2.6 * s, 1.08, 0.05), Vector3(0.26, 0.26, 0.4), Color(0.75, 0.1, 0.1))
		_wings[s] = _commit(st, model_root)
		_wing_box[s] = [Vector3(2.7 * s, 1.35, -1.4), Vector3(3.8, 0.6, 4.4)]
		st = main_st
		CM._box(st, Vector3(1.8, 0.1, 1.2), Vector3(1.3 * s, 1.5, -5.6), paint)             # profundor
		CM._box(st, Vector3(0.12, 2.2, 1.7), Vector3(0.75 * s, 2.7, -5.2), dark)           # deriva dupla
		CM._ell(st, Vector3(0.95 * s, 1.15, 1.6), Vector3(0.55, 0.7, 2.4), dark)           # entradas de ar
		CM._prim(st, _cyl(0.22, 0.16, 10), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(1.2 * s, 0.25, -1.0)), Color(0.05, 0.05, 0.05))
		CM._box(st, Vector3(0.08, 0.9, 0.08), Vector3(1.2 * s, 0.7, -1.0), Color(0.3, 0.3, 0.32))
	CM._prim(st, _cyl(0.55, 0.6, 14), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.45, -6.4)), Color(0.12, 0.12, 0.12))
	CM._prim(st, _cyl(0.2, 0.16, 10), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, 0.25, 4.0)), Color(0.05, 0.05, 0.05))
	CM._box(st, Vector3(0.08, 0.9, 0.08), Vector3(0, 0.7, 4.0), Color(0.3, 0.3, 0.32))
	CM._box(st, Vector3(0.62, 0.1, 0.8), Vector3(0, 1.25, 2.2), Color(0.1, 0.1, 0.1))     # banco
	CM._box(st, Vector3(0.7, 0.3, 0.2), Vector3(0, 1.75, 3.1), Color(0.08, 0.08, 0.09))    # painel
	_commit(st, model_root)
	var g := _st()
	CM._ell(g, Vector3(0, 2.15, 2.4), Vector3(0.95, 0.75, 2.8), Color(1, 1, 1))
	_commit(g, model_root, _glass())

## helicóptero de ataque: casulos de foguete e metralhadora no nariz
func _attack_kit() -> void:
	var st := _st()
	var dark := Color(0.12, 0.13, 0.12)
	for s in [-1.0, 1.0]:
		CM._box(st, Vector3(1.6, 0.12, 0.5), Vector3(1.4 * s, 1.15, 0.3), dark)
		CM._prim(st, _cyl(0.22, 1.4, 10), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(2.1 * s, 0.95, 0.4)), Color(0.25, 0.28, 0.22))
		CM._ell(st, Vector3(2.1 * s, 0.95, 1.12), Vector3(0.4, 0.4, 0.12), Color(0.06, 0.06, 0.06))
	CM._prim(st, _cyl(0.06, 1.2, 8), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.7, 2.6)), dark)
	CM._ell(st, Vector3(0, 0.75, 2.0), Vector3(0.45, 0.45, 0.45), dark)
	_commit(st, model_root)
