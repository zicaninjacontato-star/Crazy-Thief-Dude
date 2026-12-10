extends CharacterBody3D
static var prof_on := false
static var prof_us := 0
## Jogador a pé: movimento relativo à câmera com aceleração progressiva, pulo e gravidade.

const Humanoid := preload("res://scripts/humanoid.gd")

var body: Node3D
var move_input := Vector2.ZERO   # x = lado, y = frente (-1..1)
var cam_yaw := 0.0
var sprint := false
var crouch := false          # agachado (botão AGACHAR)
var force_anim := 0.0      # academia: corre no lugar (esteira)
var walk_speed := 2.2
var run_speed := 6.5
var accel := 9.0
var gravity := 18.0
var jump_v := 6.2
var vehicle: Node = null
var swimming := false
var in_stream := false      # andando dentro do riacho (som de água nos passos)
var world2: Node = null
var aim_yaw := NAN          # mira: corpo virado para onde a câmera olha
var diving := false         # segurando MERGULHAR (botão PULO na água)
var rising := false         # segurando SUBIR (debaixo d'água)
var underwater := false
var pk_t := -1.0            # parkour em andamento (tempo)
var pk_dur := 0.0
var pk_pts: Array = []
var pk_kind := ""

func _ready() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.78
	cs.shape = cap
	cs.position.y = 0.89
	add_child(cs)
	rebuild_body()
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(52.0)   # encostas dos morros
	collision_layer = 2
	collision_mask = 1

const OUTFIT0 := {"shirt": "216b42", "pants": "1f2945", "hair": "291a0f", "jacket": "", "hat": 0, "hat_c": "1a1a1f", "glasses": 0,
	"top": 0, "jk": 0, "legs": 0, "shoes": 0, "shoe_c": "141416", "mask": 0, "mask_on": true, "style": "", "bought_beach": false, "bought_dive": false}
const INT_KEYS := ["hat", "glasses", "top", "jk", "legs", "shoes", "mask"]
var outfit: Dictionary = OUTFIT0.duplicate()

func rebuild_body(keep_wounds := true) -> void:
	var wd: Array = []
	if body and is_instance_valid(body):
		if keep_wounds:
			wd = body.wound_data.duplicate()
		body.queue_free()
	body = make_body()
	add_child(body)
	if not wd.is_empty():
		body.apply_wounds(wd)

## corpo com a roupa atual (também usado para o jogador sentado no veículo)
func make_body():
	var h := Humanoid.new()
	h.skinned = true          # item 1 do plano: corpo de pele contínua com esqueleto (só o jogador por enquanto)
	var o := outfit
	var st: String = str(o.get("style", ""))
	h.build(Color.html(o.shirt), Color.html(o.pants), Color(0.86, 0.66, 0.5), Color.html(o.hair),
		{"jacket": Color.html(o.jacket) if o.jacket != "" else Color(0, 0, 0, 0), "hat": int(o.hat), "hat_c": Color.html(o.hat_c), "glasses": int(o.glasses),
		"top": int(o.get("top", 0)), "jk": int(o.get("jk", 0)), "legs": int(o.get("legs", 0)), "shoes": int(o.get("shoes", 0)), "shoe_c": Color.html(str(o.get("shoe_c", "141416"))),
		"mask": int(o.get("mask", 0)) if bool(o.get("mask_on", true)) else 0, "beach": st == "beach", "dive": st == "dive",
		"work": {"cop": "police", "medic": "doctor"}.get(st, "")})
	return h

## Lote 55: códigos (super pulo / super velocidade)
func _cheat(fn: String) -> float:
	var mn = get_tree().current_scene
	if mn and mn.get("cheats") != null:
		return mn.cheats.call(fn)
	return 1.0

func jump() -> void:
	if crouch:
		crouch = false               # agachado: PULAR só levanta
		return
	if ride != null:
		jump_off_ride()
		return
	if swimming:
		# nadando ao lado de um barco: sobe nele (sem roubar)
		var mn = get_tree().current_scene
		if mn and mn.has_method("climb_boat") and mn.climb_boat():
			return
	if is_on_floor() and not swimming:
		# de frente para um muro/obstáculo (até 3,1 m): pula por cima ou escala; senão pulo normal
		# Lote 54: direção = para onde o analógico manda (encostado no muro, a velocidade "escorrega"
		# ao longo da parede e o raio nunca batia no muro: só funcionava parado). Tenta o analógico,
		# depois a frente do corpo e por último a velocidade.
		var dirs: Array = []
		if move_input.length() > 0.2:
			var f := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
			var r := Vector3(-f.z, 0, f.x)
			var want := (f * move_input.y + r * move_input.x)
			if want.length() > 0.05:
				dirs.append(want.normalized())
		dirs.append(Vector3(sin(body.rotation.y), 0, cos(body.rotation.y)))
		var hv := Vector3(velocity.x, 0, velocity.z)
		if hv.length() > 0.5:
			dirs.append(hv.normalized())
		for fwd in dirs:
			if _try_parkour(fwd):
				return
		velocity.y = jump_v * _cheat("jump_mult")

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _physics_process(dt: float) -> void:
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _physics_process_body(dt: float) -> void:
	if vehicle != null or body.ragdolled:
		return
	if pk_t >= 0.0:
		_parkour_tick(dt)
		return
	if chute:
		_chute_tick(dt)
		return
	if ride != null:
		if swimming:
			swimming = false      # em pé no convés do barco/teto do carro: nunca "nadando"
		body.swimming = false
		_ride_tick(dt)
		return
	if body.pose == "getup":
		# levantando: fica parado até terminar a animação
		velocity = Vector3(0, velocity.y - gravity * dt if not is_on_floor() else 0.0, 0)
		move_and_slide()
		body.animate(0.0, dt)
		return
	var f := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var r := Vector3(-f.z, 0, f.x)
	var want := (f * move_input.y + r * move_input.x)
	var mag := minf(1.0, want.length())
	# (Lote 38) só corre com o botão CORRER: sem ele anda (joystick todo = passo apressado)
	if sprint and crouch:
		crouch = false               # correr levanta
	var walk_top := walk_speed * (1.95 if mag > 0.85 else 1.6)
	var target_speed := lerpf(0.0, (run_speed if sprint else walk_top) * _cheat("speed_mult"), mag)
	if crouch:
		target_speed = lerpf(0.0, walk_speed * 0.75, mag)
	body.crouching = crouch and not swimming
	# nado: no mar, na altura da água (no píer, a 1,6 m, anda normal)
	var wy: float = world2.WATER_Y if world2 else 0.9
	var swim_now: bool = world2 != null and world2.is_swim(global_position.x, global_position.z) and global_position.y < wy - 0.15 + (0.6 if swimming else 0.0)
	# com o pé no chão e a água abaixo do peito, anda (só nada com o corpo todo na água)
	if swim_now and is_on_floor() and wy - global_position.y < 1.25:
		swim_now = false
	if swim_now and is_on_floor() and global_position.y > wy - 0.3:
		swim_now = false      # pisando em algo acima da água (convés, píer, rampa)
	if swim_now != swimming:
		swimming = swim_now
		body.swimming = swimming
		if swimming and get_tree().current_scene.has_method("splash_at"):
			get_tree().current_scene.splash_at(global_position)
	body.swimming = swimming     # todo quadro (o corpo pode ter sido recriado na água)
	if swimming:
		target_speed = lerpf(0.0, 5.0 if sprint else 3.3, mag)
	# riacho da serra: água no joelho (anda mais devagar) e a correnteza empurra rio abaixo
	var cur := Vector3.ZERO
	if not swimming and is_on_floor():
		var sc := get_tree().current_scene
		var cty = sc.get("city") if sc else null
		if cty and cty.has_method("stream_flow"):
			cur = cty.stream_flow(global_position)
			if cur != Vector3.ZERO:
				target_speed *= 0.6
	in_stream = cur != Vector3.ZERO
	var hv := Vector3(velocity.x, 0, velocity.z)
	var tv := want.normalized() * target_speed if mag > 0.05 else Vector3.ZERO
	tv += cur
	hv = hv.move_toward(tv, accel * dt * (1.6 if tv == Vector3.ZERO else 1.0))
	velocity.x = hv.x
	velocity.z = hv.z
	underwater = false
	if swimming:
		# superfície: cabeça para fora; MERGULHAR (segurar PULO) desce até o fundo
		# debaixo d'água fica na profundidade em que está (flutuação neutra): MERGULHAR desce, SUBIR sobe
		var surf := wy - 0.78
		var under := global_position.y < surf - 0.35
		if diving:
			velocity.y = move_toward(velocity.y, -2.6, dt * 6.0)
		elif rising:
			velocity.y = move_toward(velocity.y, 2.4, dt * 6.0)
			if global_position.y > surf - 0.1:
				velocity.y = clampf((surf - global_position.y) * 3.0, -2.5, 2.8)
		elif under:
			velocity.y = move_toward(velocity.y, 0.0, dt * 4.0)
		else:
			velocity.y = clampf((surf - global_position.y) * 3.0, -2.5, 2.8)
		underwater = global_position.y < surf - 0.5
		body.dive = diving or underwater
		body.swim_vy = velocity.y
	elif not is_on_floor():
		velocity.y -= gravity * dt
	move_and_slide()
	_step_up(tv)
	_check_ride()
	if hv.length() > 0.2:
		var ang := atan2(hv.x, hv.z)
		body.rotation.y = lerp_angle(body.rotation.y, ang, minf(1.0, dt * 10.0))
	if not is_nan(aim_yaw):
		body.rotation.y = aim_yaw
	# animação de pulo: só no ar de verdade (degrau/calçada não conta)
	var in_air: bool = not is_on_floor() and not swimming and (velocity.y > 1.0 or velocity.y < -2.5 or body.airborne)
	if is_on_floor() or swimming:
		in_air = false
	body.airborne = in_air
	body.air_vy = velocity.y
	body.animate(force_anim if force_anim > 0.0 else hv.length(), dt)
	if body.dodge_t > 0.0:
		# esquiva: agacha e inclina o corpo para o lado do pulo
		body.dodge_t -= dt
		var dk := sin(PI * clampf(1.0 - body.dodge_t / 0.45, 0.0, 1.0))
		body.bones.hips.position.y -= 0.32 * dk
		body.bones.hips.rotation.z += body.dodge_side * 0.55 * dk
		body.bones.chest.rotation.x += 0.35 * dk
	# parkour agora é manual (botão PULAR de frente para o muro) — o automático atrapalhava


# ---------------------------------------------------------------- carona em cima de veículos
## pisou no teto/caçamba de um carro: passa a andar junto com ele (posição local no carro)
var ride = null
var ride_local := Vector3.ZERO
var _ride_yaw := 0.0
var _ride_v := Vector3.ZERO
var _ride_acc := Vector3.ZERO
func _check_ride() -> void:
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		var o = col.get_collider()
		if col.get_normal().y > 0.7 and (o is VehicleBody3D and o.get("kind") != "moto" or o.get("kind") == "boat"):
			ride = o
			ride_local = o.global_transform.affine_inverse() * global_position
			_ride_yaw = o.global_rotation.y
			_ride_v = o.linear_velocity
			_ride_acc = Vector3.ZERO
			return

func _ride_tick(dt: float) -> void:
	var c = ride
	if not is_instance_valid(c) or c.get("dead") == true and c.linear_velocity.length() < 0.5:
		ride = null
		return
	var half: Vector3 = c.body_size * 0.5
	# anda sobre o carro com o joystick (direção da câmera, convertida para o espaço do carro)
	var f := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var r := Vector3(-f.z, 0, f.x)
	var want := (f * move_input.y + r * move_input.x)
	var lw: Vector3 = c.global_transform.basis.inverse() * want
	lw.y = 0
	ride_local += lw.limit_length(1.0) * walk_speed * 0.9 * dt
	# altura = superfície do veículo embaixo do pé (teto da cabine, caçamba, capô...): antes ficava
	# na altura onde pousou e andava "flutuando" sobre a caçamba
	var top_w: Vector3 = c.global_transform * Vector3(ride_local.x, half.y * 2.0 + 1.5, ride_local.z)
	var bot_w: Vector3 = c.global_transform * Vector3(ride_local.x, -0.3, ride_local.z)
	var rq := PhysicsRayQueryParameters3D.create(top_w, bot_w, 1)
	rq.exclude = [get_rid()]
	var rh := get_world_3d().direct_space_state.intersect_ray(rq)
	if not rh.is_empty() and rh.collider == c:
		var ly: float = (c.global_transform.affine_inverse() * rh.position).y
		ride_local.y = move_toward(ride_local.y, ly + 0.02, dt * 6.0) if ly < ride_local.y - 0.05 else ly + 0.02
	elif rh.is_empty() or rh.collider != c:
		# pisou fora do veículo: cai
		ride = null
		velocity = c.linear_velocity
		return
	global_position = c.global_transform * ride_local
	velocity = c.linear_velocity
	# a câmera gira junto com o carro
	var dyaw: float = angle_difference(_ride_yaw, c.global_rotation.y)
	_ride_yaw = c.global_rotation.y
	body.rotation.y += dyaw
	if want.length() > 0.1:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(want.x, want.z), minf(1.0, dt * 8.0))
	body.animate(want.length() * walk_speed * 0.9, dt)
	# freada/batida forte joga o jogador para fora; saiu da borda = cai
	# só a aceleração horizontal, suavizada (o carro assentando na suspensão não derruba)
	var acc: Vector3 = (c.linear_velocity - _ride_v) / maxf(dt, 0.001)
	acc.y = 0.0
	_ride_v = c.linear_velocity
	_ride_acc = _ride_acc.lerp(acc, minf(1.0, dt * 6.0))
	var main := get_tree().current_scene
	if _ride_acc.length() > 20.0:
		ride = null
		main.combat.knockdown(c.linear_velocity * 0.9 - acc * 0.12 + Vector3(0, 2.5, 0), 2.4)
		return
	if absf(ride_local.x) > half.x + 0.15 or absf(ride_local.z) > half.z + 0.15:
		ride = null
		velocity = c.linear_velocity
		return

## paraquedas: cai devagar, guia com o analógico (para onde a câmera olha), fecha ao tocar o chão/água
var chute := false
var _chute_n: Node3D
var _chute_lines: Array = []      # [MeshInstance3D, ponto na asa (local do _chute_n), mão "L"/"R"/""]
var _chute_bank := 0.0
var chute_shooting := 0.0         # atirando: uma mão solta o freio e segura a arma
## paraquedas tipo asa (retangular, células com listras), linhas até os ombros e os freios nas mãos
func open_chute() -> void:
	if chute:
		return
	chute = true
	velocity.y = maxf(velocity.y, -9.0)
	_chute_n = Node3D.new()
	add_child(_chute_n)
	_chute_n.position = Vector3(0, 5.2, 0)
	var cols := [Color(0.95, 0.42, 0.08), Color(0.98, 0.85, 0.15), Color(0.95, 0.42, 0.08), Color(0.12, 0.35, 0.85), Color(0.95, 0.42, 0.08), Color(0.98, 0.85, 0.15), Color(0.95, 0.42, 0.08)]
	var cells := 7
	var span := 6.6
	var arc := 0.85                      # a asa curva para baixo nas pontas
	for k in cells:
		var t := (k + 0.5) / cells - 0.5
		var ang := t * arc * 2.0
		var cell := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(span / cells + 0.02, 0.38, 2.4)
		cell.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = cols[k]
		mat.roughness = 0.8
		cell.material_override = mat
		var r := span * 0.75
		cell.position = Vector3(sin(ang) * r, cos(ang) * r - r, 0)
		cell.rotation.z = -ang
		_chute_n.add_child(cell)
	# linhas: das bordas da asa até os ombros (tirantes) e os freios até as mãos
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.92, 0.92, 0.9)
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chute_lines.clear()
	for k in 8:
		var side := -1.0 if k < 4 else 1.0
		var j := k % 4
		var ang2: float = side * (0.15 + j * 0.22) * arc
		var r2 := span * 0.75
		var top := Vector3(sin(ang2) * r2, cos(ang2) * r2 - r2 - 0.2, -0.9 + (j % 2) * 1.6)
		var ln := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.018, 0.018, 1.0)
		ln.mesh = lb
		ln.material_override = lm
		_chute_n.add_child(ln)
		_chute_lines.append([ln, top, "S" + ("L" if side < 0 else "R")])
	for side in [-1.0, 1.0]:
		var ln2 := MeshInstance3D.new()
		var lb2 := BoxMesh.new()
		lb2.size = Vector3(0.016, 0.016, 1.0)
		ln2.mesh = lb2
		ln2.material_override = lm
		_chute_n.add_child(ln2)
		_chute_lines.append([ln2, Vector3(side * span * 0.42, -0.6, 1.15), "L" if side < 0 else "R"])
	body.arm_pose = "chute"
	var mn = get_tree().current_scene
	if mn.get("audio"):
		mn.audio.play("whoosh", global_position, 4.0)

func close_chute() -> void:
	chute = false
	if _chute_n and is_instance_valid(_chute_n):
		_chute_n.queue_free()
	_chute_n = null
	_chute_lines.clear()
	if body:
		body.arm_pose = ""
		body.rotation.z = 0.0

## linhas acompanham os ombros e as mãos (que puxam o freio do lado da curva)
func _chute_lines_tick() -> void:
	if _chute_n == null or body == null:
		return
	var inv := _chute_n.global_transform.affine_inverse()
	var bn: Dictionary = body.bones
	var pts := {}
	for s2 in ["L", "R"]:
		var up: Node3D = bn.get("upper" + s2)
		var fo: Node3D = bn.get("fore" + s2)
		pts["S" + s2] = inv * (up.global_position if up else global_position + Vector3(0, 1.5, 0))
		pts[s2] = inv * ((fo.global_transform * Vector3(0, -0.3, 0)) if fo else global_position + Vector3(0, 2.0, 0))
	for l in _chute_lines:
		var mi: MeshInstance3D = l[0]
		var a: Vector3 = l[1]
		var b: Vector3 = pts[l[2]]
		var L := a.distance_to(b)
		if L < 0.01:
			continue
		mi.position = (a + b) * 0.5
		mi.basis = Basis.looking_at((b - a) / L, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.FORWARD) * Basis.from_scale(Vector3(1, 1, L))

## voo: o joystick dá a direção (relativa à câmera) e a força: solto = planeio lento e macio,
## empurrado = voo normal; CORRER = mergulho (bem mais rápido — pousar assim machuca)
func _chute_tick(dt: float) -> void:
	var f := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var r := Vector3(-f.z, 0, f.x)
	var want := (f * move_input.y + r * move_input.x).limit_length(1.0)
	var yaw: float = body.rotation.y
	if want.length() > 0.15:
		yaw = lerp_angle(yaw, atan2(want.x, want.z), minf(1.0, dt * 2.6))
	var turn := wrapf(yaw - body.rotation.y, -PI, PI) / maxf(dt, 0.001)
	body.rotation.y = yaw
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var m := want.length()
	var dive: bool = sprint
	var spd := 5.5 + m * 5.5 + (5.0 if dive else 0.0)          # 5,5 .. 11 (16 mergulhando)
	var fall := 4.4 + m * 1.6 + (6.5 if dive else 0.0)         # 4,4 .. 6 (12,5 mergulhando)
	var hv := Vector3(velocity.x, 0, velocity.z).move_toward(fwd * spd, dt * 9.0)
	velocity = Vector3(hv.x, move_toward(velocity.y, -fall, dt * 12.0), hv.z)
	var push := 1.0 if dive else m - 0.5
	var vy_before := velocity.y
	var hs_before := hv.length()
	move_and_slide()
	_chute_bank = lerpf(_chute_bank, clampf(turn * 0.25, -0.5, 0.5), minf(1.0, dt * 4.0))
	if _chute_n:
		_chute_n.rotation.z = -_chute_bank * 0.6
		_chute_n.rotation.x = -push * 0.18
	body.rotation.z = -_chute_bank * 0.35
	chute_shooting = maxf(0.0, chute_shooting - dt)
	body.arm_pose = "" if chute_shooting > 0.0 else "chute"
	body.chute_pull = clampf(_chute_bank * 2.2, -1.0, 1.0)
	body.airborne = false           # pendurado no paraquedas: sem a pose de queda
	body.animate(0.0, dt)
	_chute_lines_tick()
	var wy: float = world2.WATER_Y if world2 else 0.9
	var in_water: bool = world2 and world2.is_water(global_position.x, global_position.z) and global_position.y < wy + 0.2
	if is_on_floor() or in_water or get_slide_collision_count() > 0:
		close_chute()
		# pouso rápido demais (mergulhando até o chão): machuca e vira ragdoll
		var impact := sqrt(vy_before * vy_before + hs_before * hs_before * 0.35)
		var mn = get_tree().current_scene
		if not in_water and impact > 8.5 and mn.get("combat"):
			mn.hp -= (impact - 8.5) * 9.0
			mn.audio.play("bones" if mn.audio.sounds.has("bones") else "hit", global_position, 2.0)
			mn.combat.knockdown(Vector3(hv.x, 1.0, hv.z) * 0.8, 2.6)

## soltar o paraquedas no ar: cai em ragdoll (a queda conta dano)
func cut_chute() -> void:
	if not chute:
		return
	var v := velocity
	close_chute()
	var mn = get_tree().current_scene
	if mn.get("combat"):
		mn.combat.knockdown(v + Vector3(0, -1.0, 0), 3.0)

func start_ride(c, pos: Vector3) -> void:
	global_position = pos
	ride = c
	ride_local = c.global_transform.affine_inverse() * pos
	_ride_yaw = c.global_rotation.y
	_ride_v = c.linear_velocity
	_ride_acc = Vector3.ZERO
	velocity = Vector3.ZERO

func jump_off_ride() -> void:
	if ride != null:
		var v: Vector3 = ride.linear_velocity
		ride = null
		velocity = v + Vector3(0, jump_v, 0)

## degrau automático: meio-fio/calçada (até 0,4 m) é subido andando, sem pular
func _step_up(tv: Vector3) -> void:
	if swimming or tv.length() < 0.3 or not (is_on_floor() or velocity.y <= 0.1):
		return
	var fwd := tv.normalized()
	var p := global_position
	var low := _ray(p + Vector3(0, 0.05, 0), p + Vector3(0, 0.05, 0) + fwd * 0.55)
	if low.is_empty() or absf(low.normal.y) > 0.6:
		return
	if not _ray(p + Vector3(0, 0.45, 0), p + Vector3(0, 0.45, 0) + fwd * 0.6).is_empty():
		return
	var probe: Vector3 = low.position + fwd * 0.12
	var top := _ray(Vector3(probe.x, p.y + 0.5, probe.z), Vector3(probe.x, p.y - 0.05, probe.z))
	if top.is_empty():
		return
	var dh: float = top.position.y - p.y
	if dh > 0.02 and dh < 0.42:
		global_position = Vector3(p.x, top.position.y + 0.02, p.z) + fwd * 0.06
		velocity.y = 0.0

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)

func _try_parkour(fwd: Vector3) -> bool:
	var p := global_position
	# procura o obstáculo em 3 alturas (cerca baixa, muro, muro alto)
	var hit := {}
	for hy in [0.45, 1.1, 1.9]:
		hit = _ray(p + Vector3(0, hy, 0), p + Vector3(0, hy, 0) + fwd * 1.1)
		if not hit.is_empty() and absf(hit.normal.y) < 0.5:
			break
		hit = {}
	if hit.is_empty():
		return false
	var wallp: Vector3 = hit.position
	# árvore/poste não se escala: o obstáculo tem que ser largo (raios 0,45 m para cada lado)
	var side := Vector3(-fwd.z, 0, fwd.x)
	var hy2: float = wallp.y
	for sg in [-1.0, 1.0]:
		var o: Vector3 = Vector3(p.x, hy2, p.z) + side * sg * 0.45
		if _ray(o, o + fwd * 1.3).is_empty():
			return false
	var probe := wallp + fwd * 0.05      # dentro do muro (cerca de 12 cm também conta)
	var top_hit := _ray(probe + Vector3(0, 3.4, 0), probe + Vector3(0, -0.2, 0))
	if top_hit.is_empty():
		return false
	var top: float = top_hit.position.y
	var h := top - p.y
	if h < 0.35 or h > 3.1:
		return false
	# precisa de espaço em cima do obstáculo
	if not _ray(Vector3(probe.x, top + 0.15, probe.z), Vector3(probe.x, top + 1.9, probe.z)).is_empty():
		return false
	# e nada por cima do jogador até lá (dentro de casa o forro/teto bloqueia: antes ele escalava a
	# parede e atravessava o telhado)
	if not _ray(p + Vector3(0, 1.0, 0), Vector3(p.x, top + 1.9, p.z)).is_empty():
		return false
	if not _ray(Vector3(wallp.x, p.y + 1.0, wallp.z) - fwd * 0.25, Vector3(wallp.x, top + 1.9, wallp.z) - fwd * 0.25).is_empty():
		return false
	pk_pts = [p]
	if h <= 1.3:
		# salto por cima: se do outro lado for livre e baixo, passa; senão sobe e fica em cima
		var land := wallp + fwd * 1.9
		var land_hit := _ray(Vector3(land.x, top + 0.5, land.z), Vector3(land.x, p.y - 3.0, land.z))
		var land_y: float = land_hit.position.y if not land_hit.is_empty() else p.y
		pk_kind = "vault"
		pk_pts.append(Vector3(probe.x, top + 0.35, probe.z))
		if land_y < top - 0.3:
			pk_pts.append(Vector3(land.x, land_y, land.z))
		else:
			pk_pts.append(Vector3(probe.x, top, probe.z) + fwd * 0.4)
		pk_dur = 0.55
	else:
		pk_kind = "climb"
		pk_pts.append(Vector3(wallp.x, top - 1.5, wallp.z) - fwd * 0.3)
		pk_pts.append(Vector3(probe.x, top, probe.z) + fwd * 0.35)
		pk_dur = 1.0
	pk_t = 0.0
	collision_mask = 0
	velocity = Vector3.ZERO
	body.rotation.y = atan2(fwd.x, fwd.z)
	body.pose = pk_kind
	return true

func _parkour_tick(dt: float) -> void:
	pk_t += dt
	var k := clampf(pk_t / pk_dur, 0.0, 1.0)
	body.pose_t = k
	var pos: Vector3
	if pk_kind == "vault":
		# curva suave pelo ponto de apoio
		var a: Vector3 = pk_pts[0]
		var b: Vector3 = pk_pts[1]
		var c: Vector3 = pk_pts[2]
		pos = a.lerp(b, k).lerp(b.lerp(c, k), k)
	else:
		var a2: Vector3 = pk_pts[0]
		var b2: Vector3 = pk_pts[1]
		var c2: Vector3 = pk_pts[2]
		# 0-45%: sobe pendurado; 45-100%: passa o corpo por cima
		if k < 0.45:
			pos = a2.lerp(b2, smoothstep(0.0, 1.0, k / 0.45))
		else:
			var kk := (k - 0.45) / 0.55
			pos = b2.lerp(c2, smoothstep(0.0, 1.0, kk))
			pos.y = lerpf(b2.y, c2.y, minf(1.0, kk * 1.6))
	global_position = pos
	body.animate(0.0, dt)
	if k >= 1.0:
		pk_t = -1.0
		body.pose = ""
		collision_mask = 1
		velocity = Vector3.ZERO
