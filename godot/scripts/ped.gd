extends Node3D
static var prof_on := false
static var prof_us := 0
const M := preload("res://scripts/mats.gd")
## Pedestre: caminha pela calçada em volta da quadra e às vezes atravessa na faixa (só quando o
## semáforo fecha para os carros daquela rua). Colisão estilo "Euphoria": encostar andando empurra
## e ele cambaleia; passar correndo ou bater de leve com carro derruba (ragdoll) e ele levanta depois.
## Atropelado forte / morto → ragdoll definitivo, sangue e (opcional) gore.

const Humanoid := preload("res://scripts/humanoid.gd")
const FX := preload("res://scripts/fx.gd")
const Traffic := preload("res://scripts/traffic.gd")

var loop: Array = []
var idx := 0
var speed := 1.3
var body: Node3D
var down := false
var flee := 0.0
var _rag: Array = []
var _t := 0.0
var hp := 100.0
var knocked := 0.0           # >0: caído, vai levantar
var stagger := 0.0
var cross_to := Vector3.INF  # atravessando a rua
var cross_axis := ""
var _cross_loop: Array = []
var _cross_idx := 0
var _look := Vector3.ZERO
var _cols := []
var _rng := RandomNumberGenerator.new()
signal died(ped)
# reações: "" normal · "handsup" rendido · "call" ligando para a polícia · "brawl" brigando · "hostage" refém
var mode := ""
var mode_t := 0.0
var reacted := false
var robbed := false
var blocking := false
var _atk_cd := 0.8
var _atk_hit := -1.0
var _hear_t := 0.0
var _heard_gunshot_id := 0
var panic_dir := Vector3.ZERO
var _panic_restore_speed := -1.0

## Reação barata a tiros: consulta em intervalos, não em todo quadro.
func _hear_gunshots(dt: float) -> void:
	_hear_t -= dt
	if _hear_t > 0.0:
		return
	_hear_t = 0.28 + _rng.randf() * 0.12
	var m = get_tree().current_scene
	if m == null or not m.get("gunshot_id"):
		return
	var sid: int = m.gunshot_id
	if sid == _heard_gunshot_id:
		return
	_heard_gunshot_id = sid
	if Time.get_ticks_msec() - int(m.gunshot_msec) > 1300:
		return
	var source: Vector3 = m.gunshot_pos
	var delta := global_position - source
	delta.y = 0.0
	var d2 := delta.length_squared()
	if d2 > 32.0 * 32.0 or d2 < 0.01 or down or knocked > 0.0:
		return
	# A multidão não entra em pânico por tiros abafados/distantes; quem está perto foge.
	if panic_dir.length_squared() < 0.01:
		_panic_restore_speed = speed
	panic_dir = delta.normalized()
	if _rng.randf() < 0.18:
		panic_dir = panic_dir.rotated(Vector3.UP, _rng.randf_range(-0.8, 0.8))
	_end_mode()
	mode = ""
	speed = maxf(speed, 1.3)   # funcionários parados também conseguem sair do balcão.
	flee = maxf(flee, _rng.randf_range(5.0, 8.0))
	stagger = 0.0

func setup(path: Array, start: int, rng: RandomNumberGenerator) -> void:
	add_to_group("tmp")
	loop = path
	idx = start % path.size()
	position = path[idx]
	speed = rng.randf_range(1.1, 1.6)
	_rng.seed = rng.randi()
	var shirts := [Color(0.7, 0.2, 0.2), Color(0.2, 0.35, 0.65), Color(0.85, 0.75, 0.3), Color(0.9, 0.9, 0.88), Color(0.2, 0.2, 0.22), Color(0.45, 0.6, 0.35), Color(0.55, 0.35, 0.6)]
	var skins := [Color(0.92, 0.75, 0.6), Color(0.55, 0.36, 0.22), Color(0.78, 0.56, 0.38), Color(0.35, 0.22, 0.14)]
	beach = path.size() > 0 and path[0].x > 170.0     # laço da praia
	vila = path.size() > 0 and preload("res://scripts/village.gd").in_village(path[0])
	if vila:
		beach = false
	# cores em degraus (mesmo número de sorteios): roupas iguais reaproveitam a malha pronta do corpo
	_cols = [shirts[rng.randi() % shirts.size()], Color(0.15, 0.16, 0.2).lightened(float(rng.randi() % 4) * 0.1), skins[rng.randi() % skins.size()], Color(0.1, 0.07, 0.05).lightened(float(rng.randi() % 5) * 0.1)]
	if beach:
		_cols[1] = Color.from_hsv(float(rng.randi() % 10) / 10.0, 0.65, 0.75)
	_variety()
	if vila:
		_simple()
	_make_body()

## Vila do Farol: gente simples — regata/camiseta gasta, bermuda, chinelo, roupa desbotada
var vila := false
func _simple() -> void:
	var r := _rng
	var fade := Color(0.62, 0.6, 0.55)
	_cols[0] = (_cols[0] as Color).lerp(fade, 0.45)
	_cols[1] = [Color(0.3, 0.32, 0.4), Color(0.45, 0.4, 0.3), Color(0.25, 0.25, 0.27), Color(0.5, 0.45, 0.38)][r.randi() % 4]
	vex["top"] = 1 if r.randf() < 0.4 else 0
	if r.randf() < 0.6:
		vex["legs"] = 1
	vex["shoes"] = 2 if r.randf() < 0.65 else 0
	if r.randf() < 0.25 and int(vex.get("body", 0)) in [0, 2, 3]:
		vex["hat"] = 1
		vex["hat_c"] = Color(0.55, 0.5, 0.4)
	vex.erase("work")
	if vex.get("prop", "") == "broom":
		vex.erase("prop")

## variedade (sorteio próprio do pedestre: não muda o mapa nem o trânsito): mulher/homem, corpo
## forte ou magro, idoso (cabelo grisalho, costas curvadas, devagar, às vezes de bengala), penteados
var vex := {}
func _variety() -> void:
	var r := _rng
	var fem := r.randf() < 0.48
	var bt := 1 if fem else 0
	var k := r.randf()
	if k < 0.18:
		bt = 4 if fem else 2
	elif k < 0.32 and not fem:
		bt = 3
	vex = {"body": bt, "hair_style": (r.randi() % 3 + (1 if r.randf() < 0.5 else 0)) if fem else ([0, 0, 0, 3][r.randi() % 4])}
	if fem and int(vex.hair_style) == 3:
		vex.hair_style = 1
	if not beach and r.randf() < 0.13:
		vex["old"] = true
		_cols[3] = Color(0.78, 0.78, 0.76) if r.randf() < 0.7 else Color(0.9, 0.9, 0.9)
		speed *= 0.62
		if r.randf() < 0.45:
			vex["prop"] = "cane"
	if not beach and not vex.has("old") and r.randf() < 0.05:
		vex["work"] = "gari"
		vex["prop"] = "broom"
		speed *= 0.7
	if fem and not beach and r.randf() < 0.35:
		_cols[1] = [Color(0.55, 0.2, 0.35), Color(0.75, 0.68, 0.55), Color(0.2, 0.3, 0.55), Color(0.12, 0.12, 0.14)][r.randi() % 4]

## roupa de trabalho (gari, médico, segurança...) — chamado por quem cria o pedestre
func set_work(w: String, prop := "") -> void:
	vex["work"] = w
	vex.erase("old")
	if prop != "":
		vex["prop"] = prop
	else:
		vex.erase("prop")
	if body:
		body.queue_free()
		_make_body()

var beach := false
var talk_t := 0.0
var talk_to = null
var talk_stop := false
## comentário com o jogador (voices): para e vira, ou segue devagar só virando a cabeça
func start_talk(who: Node3D) -> void:
	talk_to = who
	talk_stop = _rng.randf() < 0.55
	talk_t = 3.4 if talk_stop else 2.6
var swim_y := 0.0           # altura no mar (modo "swim")
var swim_area := Rect2()    # piscina: nunca sai dela (antes fugia nadando no ar, fora do prédio)
func _make_body() -> void:
	body = Humanoid.new()
	var ex := vex.duplicate()
	ex["beach"] = beach
	body.build(_cols[0], _cols[1], _cols[2], _cols[3], ex)
	add_child(body)
	body.set_far(55.0)

func hit(from_body: PhysicsBody3D, vel: Vector3, gore: bool) -> void:
	if down:
		return
	down = true
	knocked = 0.0
	died.emit(self)
	if body.ragdolled:
		FX.blood_burst(get_tree().current_scene, global_position + Vector3(0, 0.5, 0), vel.normalized(), 16)
		for p in body.parts:
			if is_instance_valid(p):
				p.apply_central_impulse(vel * p.mass * 0.5)
		_rag = body.parts
		return
	body.crawling = false
	var shot := _hit_w != "" and from_body == null
	var v := vel * 0.85 + Vector3(0, 2.5 + vel.length() * 0.18, 0)
	var hd := Vector3(vel.x, 0, vel.z).normalized()
	var push := 1.7
	if shot:
		# morte por tiro: o corpo é pesado e CAI (antes subia e voava para trás). Espingarda empurra
		# mais forte; tiro na cabeça joga a cabeça/tronco para trás e as pernas cedem no lugar
		push = body.shot_push(_hit_w)
		v = hd * push * 0.5
	var r: Array = body.ragdoll(v, from_body, gore)
	if r.is_empty():
		return
	_rag = body.parts
	if shot:
		body.shot_physics(hd, push, _hit_zone)
	_hit_w = ""
	var chest: RigidBody3D = r[0]["chest"]
	FX.blood_burst(get_tree().current_scene, chest.global_position, vel.normalized(), 30 if vel.length() > 8.0 else 16)
	if r[1] != "":
		var torn: RigidBody3D = r[0][r[1]]
		FX.blood_burst(get_tree().current_scene, torn.global_position, Vector3.UP, 40)
		FX.blood_trail(torn)

## derruba sem matar (empurrão forte, carro devagar). Se a vida acabar, vira morte.
func knock(vel: Vector3, dmg: float, src: PhysicsBody3D = null) -> void:
	if down:
		return
	hp -= dmg
	if hp <= 0.0:
		hit(null, vel, false)
		return
	if knocked > 0.0:
		return
	knocked = 3.2
	flee = 0.0
	var _vo = get_tree().current_scene.get("voices")
	if _vo: _vo.say(self, "angry", 0.6)
	_fall_y = global_position.y       # se cair de um prédio durante a derrubada, a queda conta
	body.rag_alive = true
	body.ragdoll(vel + Vector3(0, 1.5, 0), src, false)
	_rag = body.parts

## nocaute: cai desacordado (corpo mole) por ~12 s; apanhando no chão pode morrer
var ko := false
func knockout(vel: Vector3) -> void:
	if down:
		return
	ko = true
	_end_mode()
	knocked = 12.0
	flee = 0.0
	_fall_y = global_position.y
	body.rag_alive = false
	if not body.ragdolled:
		body.ragdoll(vel, null, false)
	_rag = body.parts

func _get_up() -> void:
	ko = false
	var hips := global_position
	if body.parts.size() > 0 and is_instance_valid(body.parts[0]):
		hips = body.parts[0].global_position
	# caiu de um prédio: queda alta mata (acima de ~7 m)
	if _fall_y > -99.0:
		var drop := _fall_y - hips.y
		_fall_y = -100.0
		if drop > 7.0 or hp <= 0.0:
			hit(null, Vector3(0, -6.0, 0), false)
			get_tree().current_scene.audio.play("bones", hips, 0.0)
			return
	var fd: bool = body.rag_face_down()
	var yaw := body.rotation.y
	if body.parts.size() > 1 and is_instance_valid(body.parts[1]):
		var up: Vector3 = body.parts[1].global_transform.basis.y      # cabeça → pés virados para onde o corpo caiu
		yaw = atan2(-up.x, -up.z) if not fd else atan2(up.x, up.z)
	var wd: Array = body.wound_data.duplicate()
	for p in body.parts:
		if is_instance_valid(p):
			p.queue_free()
	body.queue_free()
	# levanta no chão de verdade embaixo do quadril (antes ficava na altura antiga = "flutuando")
	var gy := global_position.y
	var sp := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(hips + Vector3(0, 0.6, 0), hips + Vector3(0, -40.0, 0), 1)
	var r := sp.intersect_ray(q)
	if not r.is_empty():
		gy = r.position.y + 0.02
	global_position = Vector3(hips.x, gy, hips.z)
	_make_body()
	body.rotation.y = yaw
	body.apply_wounds(wd)
	body.start_getup(fd)
	knocked = -body.GETUP_T
	_rag = []
	flee = 6.0
	cross_to = Vector3.INF

## dano de arma/soco; true se morreu. zone = parte atingida (cabeça mata quase sempre; perna faz
## mancar e às vezes cair; braço faz segurar o braço; tronco faz cambalear para trás)
var limp_t := 0.0
func damage(amount: float, dir: Vector3, gore: bool, src: PhysicsBody3D = null, zone := "torso") -> bool:
	if down:
		return false
	amount *= {"head": 3.2, "leg": 0.55, "arm": 0.45}.get(zone, 1.0)
	hp -= amount
	var main0 := get_tree().current_scene
	_hit_w = main0.combat.weapon if (main0.get("combat") and src == null) else ""
	if _hit_w == "fist":
		_hit_w = ""
	_hit_zone = zone
	if mode == "crawl":
		FX.blood_burst(main0, global_position + Vector3(0, 0.3, 0), dir, 10)
		if hp <= 0.0:
			hit(src, dir * 5.0, gore and amount > 60.0)
			return true
		return false
	if hp > 0.0 and amount > 5.0:
		match zone:
			"leg":
				limp_t = 14.0
				body.limp = 1.0
				var rr := _rng.randf()
				if rr < 0.45 and mode in ["", "call", "brawl", "handsup"]:
					FX.blood_burst(main0, global_position + Vector3(0, 0.6, 0), dir, 12)
					start_crawl()               # cai e se arrasta pelo chão deixando rastro de sangue
					return false
				if rr < 0.65:
					knock(dir * 1.2, 0.0)       # a perna cede
					return false
			"arm":
				body.arm_hurt = 10.0
			"torso":
				position += Vector3(dir.x, 0, dir.z).normalized() * 0.35   # empurrão do impacto
			"head":
				knock(dir * 1.4 - Vector3(0, 1.2, 0), 0.0)     # cai para trás (sem "pulo")
				return false
	FX.blood_burst(get_tree().current_scene, global_position + Vector3(0, 1.3, 0), dir, 10)
	if hp <= 0.0:
		hit(src, dir * (5.0 if amount < 60.0 else 9.0), gore and amount > 60.0)
		return true
	stagger = 0.35
	if mode == "brawl":
		stagger = 0.18
		return false
	if mode == "hostage":
		return false
	# soco: alguns revidam e começam uma briga
	if amount < 40.0 and _rng.randf() < 0.45 and not beach and get_tree().current_scene.combat.weapon == "fist":
		start_brawl()
		return false
	_end_mode()
	flee = 8.0
	return false

## ferido na perna: cai de bruços e se arrasta para longe do jogador, sangrando (rastro no chão).
## Morre se continuar sangrando; tiro/soco nele no chão termina o serviço.
var _hit_w := ""
var _hit_zone := ""
var _crawl_d := 0.0
func start_crawl() -> void:
	_end_mode()
	mode = "crawl"
	mode_t = _rng.randf_range(14.0, 26.0)
	flee = 0.0
	stagger = 0.0
	body.crawling = true
	var _vo = get_tree().current_scene.get("voices")
	if _vo: _vo.say(self, "scared", 0.7)

func _crawl_tick(dt: float, main: Node, pl: Node3D) -> void:
	body.crawling = true
	mode_t -= dt
	hp -= dt * (0.6 if mode_t > 0.0 else 1.6)      # sangrando (parado no fim, mais rápido)
	if hp <= 0.0:
		_hit_w = ""
		body.crawling = false
		hit(null, Vector3.ZERO, false)
		return
	var aw: Vector3 = position - pl.global_position
	aw.y = 0.0
	var dn: Vector3 = aw.normalized() if aw.length() > 0.1 else Vector3(sin(body.rotation.y), 0, cos(body.rotation.y))
	var sp := 0.0 if mode_t <= 0.0 else 0.38
	if sp > 0.0:
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.3, 0), global_position + Vector3(0, 0.3, 0) + dn * 0.9, 1)
		if not main.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			dn = Vector3(-dn.z, 0, dn.x)           # parede: vira de lado
		position += dn * sp * dt
		body.rotation.y = lerp_angle(body.rotation.y, atan2(dn.x, dn.z), minf(1.0, dt * 2.0))
		_crawl_d += sp * dt
		if _crawl_d > 0.5:
			_crawl_d = 0.0
			var mi = FX.splat(main, global_position - dn * 0.35, randf_range(0.32, 0.55))
			if mi:
				FX._capped("trail", mi, 60)
	body.animate(sp, dt)

## testemunha: liga para a polícia enquanto se afasta (se morrer antes, ninguém avisa)
func start_call(t: float) -> void:
	_end_mode()
	var _vo = get_tree().current_scene.get("voices")
	if _vo: _vo.say(self, "call", 0.8)
	mode = "call"
	mode_t = t
	body.arm_pose = "phone"
	flee = 0.0

func scare() -> void:
	if mode == "swim":
		flee = 6.0
		return
	if mode == "party" and not down:
		_party_react()
		return
	if mode in ["cower", "leap", "crawl"]:
		return
	if mode == "clerk" and has_meta("shopper") and not down:
		_shopper_react()
		return
	if not down and mode != "hostage" and mode != "handsup" and mode != "clerk" and mode != "call":
		_end_mode()
		if flee <= 0.0:
			var _vo = get_tree().current_scene.get("voices")
			if _vo: _vo.say(self, "scared", 0.35)
		flee = 6.0

# ---------------------------------------------------------------- gravidade (telhados, andares)
## gente em lugar alto: se não há chão embaixo (empurrado da beirada, chão sumiu), cai de verdade
var _gchk := 0.0
func _ground_tick(dt: float) -> bool:
	if mode in ["swim", "fish", "hostage"] or global_position.y < 0.6 or (body and body.pose == "carried"):
		return false
	_gchk -= dt
	if _gchk > 0.0:
		return false
	_gchk = 0.15
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.5, 0), global_position + Vector3(0, -2.0, 0), 1)
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	var gap: float = 99.0 if r.is_empty() else global_position.y - r.position.y
	if gap > 0.9:
		# caiu da beirada: vira ragdoll e despenca (morre se for alto)
		var fall_v := Vector3(sin(body.rotation.y), 0, cos(body.rotation.y)) * (3.0 if mode == "leap" else 1.2)
		if roof.size.x > 0.0:
			# para fora do prédio (empurrado / pulando da beirada)
			var out := global_position - Vector3(roof.get_center().x, global_position.y, roof.get_center().y)
			fall_v = out.normalized() * (3.2 if mode == "leap" else 2.4)
		if mode == "leap" or mode == "party" or mode == "cower":
			mode = ""
			body.arm_pose = ""
		knock(fall_v, 0.0)
		return true
	if gap > 0.04:
		global_position.y = r.position.y + 0.02
	return false

var _fall_y := -100.0

# ---------------------------------------------------------------- festa no terraço
var roof := Rect2()          # área do terraço (correr sem cair)
var party_acts: Array = ["dance", "talk", "drink", "photo", "talk", "dance"]
var _act_t := 0.0
var leap_to := Vector3.ZERO
var _prop: Node3D = null
func start_party(r: Rect2) -> void:
	roof = r
	mode = "party"
	_act_t = 0.0

## garrafa (vidro verde, rótulo e tampinha) — compartilhada por todos
static var _bottle: ArrayMesh
static func bottle_mesh() -> ArrayMesh:
	if _bottle != null:
		return _bottle
	var am := ArrayMesh.new()
	var parts := [[0.035, 0.035, 0.17, 0.0, Color(0.12, 0.38, 0.15)], [0.036, 0.036, 0.06, 0.0, Color(0.92, 0.85, 0.55)], [0.035, 0.014, 0.05, 0.11, Color(0.12, 0.38, 0.15)], [0.014, 0.014, 0.07, 0.17, Color(0.12, 0.38, 0.15)], [0.016, 0.016, 0.015, 0.21, Color(0.8, 0.75, 0.2)]]
	for pt in parts:
		var cm := CylinderMesh.new()
		cm.top_radius = pt[1]
		cm.bottom_radius = pt[0]
		cm.height = pt[2]
		cm.radial_segments = 8
		cm.rings = 1
		var arr: Array = cm.get_mesh_arrays()
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var off := Vector3(0, pt[3] + pt[2] * 0.5 - 0.1, 0)
		for i in vs.size():
			vs[i] += off
		arr[Mesh.ARRAY_VERTEX] = vs
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = pt[4]
		mat.roughness = 0.15
		am.surface_set_material(am.get_surface_count() - 1, mat)
	_bottle = am
	return am

func _set_prop(kind: String) -> void:
	if _prop and is_instance_valid(_prop):
		_prop.queue_free()
	_prop = null
	if kind == "" or body == null or not body.bones.has("foreR"):
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	if kind == "drink" and has_meta("bottle"):
		# boate: garrafa long neck (corpo + gargalo)
		mi.queue_free()
		var bt := MeshInstance3D.new()
		bt.mesh = bottle_mesh()
		body.bones.foreR.add_child(bt)
		bt.position = Vector3(0, -0.33, 0.06)
		bt.rotation.x = PI * 0.5      # em pé na mão (o antebraço aponta para baixo no osso)
		_prop = bt
		return
	if kind == "drink":
		bm.size = Vector3(0.07, 0.12, 0.07)
		mi.material_override = M.plain(Color(0.95, 0.4, 0.1) if _rng.randf() < 0.5 else Color(0.85, 0.8, 0.2), 0.3)
	else:
		bm.size = Vector3(0.08, 0.15, 0.015)
		mi.material_override = M.plain(Color(0.08, 0.08, 0.1), 0.3)
	mi.mesh = bm
	body.bones.foreR.add_child(mi)
	mi.position = Vector3(0, -0.3, 0.06)
	_prop = mi

func _party_tick(dt: float) -> void:
	_act_t -= dt
	if _act_t <= 0.0:
		_act_t = _rng.randf_range(6.0, 13.0)
		var a: String = party_acts[_rng.randi() % party_acts.size()]
		body.arm_pose = a
		_set_prop("drink" if a == "drink" else ("phone" if a == "photo" else ""))
	var pl = get_tree().current_scene.player
	var tp: Vector3 = pl.global_position - global_position
	if tp.length() < 4.0 and body.arm_pose != "dance":
		body.rotation.y = lerp_angle(body.rotation.y, atan2(tp.x, tp.z), minf(1.0, dt * 3.0))
	body.animate(0.0, dt)

## crime perto: corre pelo terraço, parte para cima, se abaixa com medo ou (raro) pula lá de cima
## Lote 47: cliente do shopping (parado olhando vitrine/comendo) reage a briga/tiro: corre pelo
## hall, se encolhe com medo ou, raramente, parte para cima
func _shopper_react() -> void:
	var main := get_tree().current_scene
	var pl = main.player
	var near_pl: bool = pl.global_position.distance_to(global_position) < 6.0
	var r := _rng.randf()
	body.arm_pose = ""
	if r < 0.5:
		mode = ""
		var y := global_position.y
		var rr: Rect2 = get_meta("shopper")
		loop = [Vector3(rr.position.x, y, rr.position.y), Vector3(rr.end.x, y, rr.position.y), Vector3(rr.end.x, y, rr.end.y), Vector3(rr.position.x, y, rr.end.y)]
		idx = _rng.randi() % 4
		speed = 1.2
		flee = 12.0
		cross_to = Vector3.INF
		main.audio.play("scream", global_position, -6.0)
	elif r < 0.62 and near_pl:
		mode = ""
		start_brawl()
	else:
		mode = "cower"
		mode_t = _rng.randf_range(10.0, 16.0)
		body.arm_pose = "cower"
		main.audio.play("scream", global_position, -8.0)

func _party_react() -> void:
	_set_prop("")
	body.arm_pose = ""
	var r := _rng.randf()
	var main := get_tree().current_scene
	var pl = main.player
	var near_pl: bool = pl.global_position.distance_to(global_position) < 9.0 and absf(pl.global_position.y - global_position.y) < 2.0
	if r < 0.4 or (r < 0.6 and not near_pl):
		# corre em volta do terraço (por dentro da beirada)
		mode = ""
		var y := global_position.y
		var rr := roof.grow(-1.6)
		loop = [Vector3(rr.position.x, y, rr.position.y), Vector3(rr.end.x, y, rr.position.y), Vector3(rr.end.x, y, rr.end.y), Vector3(rr.position.x, y, rr.end.y)]
		idx = _rng.randi() % 4
		flee = 12.0
		cross_to = Vector3.INF
		main.audio.play("scream", global_position, -6.0)
	elif r < 0.6:
		start_brawl()
	elif r < 0.93:
		mode = "cower"
		mode_t = _rng.randf_range(10.0, 16.0)
		body.arm_pose = "cower"
		main.audio.play("scream", global_position, -8.0)
	else:
		# pula: vai até a beirada mais próxima e passa dela
		mode = "leap"
		var p := global_position
		var ds: Array = [p.x - roof.position.x, roof.end.x - p.x, p.z - roof.position.y, roof.end.y - p.z]
		var k := 0
		for i in 4:
			if ds[i] < ds[k]:
				k = i
		match k:
			0: leap_to = Vector3(roof.position.x - 2.0, p.y, p.z)
			1: leap_to = Vector3(roof.end.x + 2.0, p.y, p.z)
			2: leap_to = Vector3(p.x, p.y, roof.position.y - 2.0)
			_: leap_to = Vector3(p.x, p.y, roof.end.y + 2.0)
		main.audio.play("scream", global_position, -2.0)

func _end_mode() -> void:
	if mode == "fish" and body:
		var rod = body.get_node_or_null("vara")
		if rod:
			rod.queue_free()      # larga a vara e foge
	mode = ""
	blocking = false
	if body:
		body.arm_pose = ""
		body.guard = false

func start_brawl() -> void:
	_end_mode()
	var _vo = get_tree().current_scene.get("voices")
	if _vo: _vo.say(self, "brawl", 0.8)
	mode = "brawl"
	mode_t = 25.0
	flee = 0.0
	cross_to = Vector3.INF
	body.guard = true
	_atk_cd = 0.6

func dodge(dir: Vector3) -> void:
	var side := Vector3(dir.z, 0, -dir.x) * (1.0 if _rng.randf() < 0.5 else -1.0)
	position += side * 0.9 + dir * 0.3
	stagger = 0.15

## arma apontada para ele: foge, liga para a polícia, parte para cima ou se rende
func react_aim() -> void:
	if reacted or down or mode != "" or knocked > 0.0:
		return
	reacted = true
	var r := _rng.randf()
	cross_to = Vector3.INF
	var main := get_tree().current_scene
	if r < 0.32:
		flee = 10.0
		main.audio.play("scream", global_position, -6.0)
		if main.get("voices"): main.voices.say(self, "scared", 0.7)
	elif r < 0.52:
		mode = "call"
		mode_t = 3.5
		body.arm_pose = "phone"
		flee = 0.0
	elif r < 0.67:
		start_brawl()
	else:
		mode = "handsup"
		mode_t = 6.0
		body.arm_pose = "handsup"
		flee = 0.0
		if main.get("voices"): main.voices.say(self, "handsup")

func _mode_tick(dt: float) -> void:
	var main := get_tree().current_scene
	var pl = main.player
	if mode == "crawl":
		_crawl_tick(dt, main, pl)
		return
	if mode == "escort":
		_escort_tick(dt, pl)
		return
	if mode == "fish":
		body.animate(0.0, dt)
		return
	if mode == "swim":
		# banhista nadando no mar: vai e volta entre os 2 pontos do laço; foge de tiros/explosões nadando
		body.swimming = true
		var tgt: Vector3 = loop[idx]
		var dv := tgt - position
		dv.y = 0
		var sp := speed * (2.2 if flee > 0.0 else 1.0)
		if flee > 0.0:
			flee -= dt
			var aw: Vector3 = position - pl.global_position
			aw.y = 0
			dv = aw if aw.length() > 0.1 else dv
		if dv.length() < 1.0:
			idx = (idx + 1) % loop.size()
		else:
			var dn := dv.normalized()
			var np: Vector3 = position + dn * sp * dt
			if swim_area.size.x > 0.0:
				np.x = clampf(np.x, swim_area.position.x, swim_area.end.x)
				np.z = clampf(np.z, swim_area.position.y, swim_area.end.y)
			elif main.get("world2") and not main.world2.is_swim(np.x, np.z):
				np = position - dn * sp * dt * 0.5       # no mar: não nada para a areia/para dentro da terra
				if flee > 0.0:
					flee = 0.0
			position = np
			body.rotation.y = lerp_angle(body.rotation.y, atan2(dn.x, dn.z), minf(1.0, dt * 3.0))
		position.y = swim_y + sin(Time.get_ticks_msec() * 0.002 + float(idx)) * 0.05
		body.animate(sp, dt)
		return
	if mode == "party":
		_party_tick(dt)
		return
	if mode == "cower":
		body.arm_pose = "cower"
		body.animate(0.0, dt)
		mode_t -= dt
		if mode_t <= 0.0:
			mode = "clerk" if has_meta("shopper") else "party"
			body.arm_pose = ""
		return
	if mode == "leap":
		# corre para a beirada e pula (a gravidade faz o resto)
		var to2: Vector3 = leap_to - global_position
		to2.y = 0
		if to2.length() > 0.2:
			var st := to2.normalized() * 4.6 * dt
			position += st
			body.rotation.y = lerp_angle(body.rotation.y, atan2(st.x, st.z), minf(1.0, dt * 8.0))
		body.animate(4.6, dt)
		return
	if mode == "clerk":
		# atendente atrás do balcão: olha para o cliente quando ele chega perto
		var tp: Vector3 = pl.global_position - global_position
		if tp.length() < 6.0:
			body.rotation.y = lerp_angle(body.rotation.y, atan2(tp.x, tp.z), minf(1.0, dt * 4.0))
		body.animate(0.0, dt)
		return
	var to: Vector3 = pl.global_position - global_position
	to.y = 0
	var d := to.length()
	mode_t -= dt
	match mode:
		"handsup":
			body.rotation.y = lerp_angle(body.rotation.y, atan2(to.x, to.z), minf(1.0, dt * 6.0))
			body.animate(0.0, dt)
			if main.combat.aiming_at(self):
				mode_t = maxf(mode_t, 3.0)
			if mode_t <= 0.0 or d > 20.0:
				_end_mode()
				flee = 10.0
		"call":
			# corre um pouco para longe enquanto liga
			var away := -to.normalized() if d > 0.01 else Vector3.FORWARD
			position += away * 1.6 * dt
			body.rotation.y = lerp_angle(body.rotation.y, atan2(away.x, away.z), minf(1.0, dt * 6.0))
			body.animate(1.6, dt)
			if mode_t <= 0.0:
				_end_mode()
				flee = 10.0
				if main.witness == self and main.crime_pending > 0:
					main.witness_report(self)
				elif main.wanted == 0:
					main.crime_pending = 1
					main.crime_pos = main.player.global_position
					main.witness_report(self)
		"brawl":
			if pl.vehicle != null or main.combat.dead or d > 24.0 or mode_t <= 0.0:
				_end_mode()
				flee = 6.0
				return
			body.guard = true
			mode_t = maxf(mode_t, 8.0) if d < 4.0 else mode_t
			body.rotation.y = lerp_angle(body.rotation.y, atan2(to.x, to.z), minf(1.0, dt * 8.0))
			blocking = pl.body != null and pl.body.punch_t > 0.15 and _rng.randf() < 0.02 + 0.3 * dt
			if d > 1.15:
				var sp := 3.6 if d > 3.0 else 2.0
				position += to.normalized() * sp * dt
				body.animate(sp, dt)
			else:
				# círculo de luta: passinhos laterais
				position += Vector3(to.z, 0, -to.x).normalized() * sin(_t * 2.3) * 0.6 * dt
				_t += dt
				body.animate(0.4, dt)
				_atk_cd -= dt
				if _atk_cd <= 0.0:
					_atk_cd = _rng.randf_range(0.7, 1.4)
					body.punch_kind = [0, 1, 4, 3][_rng.randi() % 4]
					body.punch_t = 0.3
					_atk_hit = 0.14
			if _atk_hit > 0.0:
				_atk_hit -= dt
				if _atk_hit <= 0.0 and d < 1.6:
					main.combat.melee_hit_player(_rng.randf_range(6.0, 13.0) * (1.6 if body.punch_kind == 3 else 1.0), global_position)
				elif _atk_hit <= 0.0:
					main.audio.play("swoosh", global_position, -6.0)
		"hostage":
			body.animate(0.0, dt)

## otimização: pedestre longe do jogador (fora da distância em que é desenhado) atualiza 5×/s
var _acc := 0.0
var _far_t := 0.0
var _is_far := false
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	_far_t -= dt
	if _far_t <= 0.0:
		_far_t = 0.4 + _rng.randf() * 0.2
		var pl = get_tree().current_scene.get("player")
		_is_far = pl != null and mode == "" and knocked <= 0.0 and global_position.distance_squared_to(pl.global_position) > 62.0 * 62.0
	if _is_far:
		_acc += dt
		if _acc < 0.2:
			return
		dt = _acc
	_acc = 0.0
	var p0 := position
	_ped_tick(dt)
	# missão: sempre; qualquer pedestre fugindo/ligando perto do jogador também
	if (nav_safe or (not _is_far and (flee > 0.0 or mode == "call"))) and not down and knocked <= 0.0 and mode != "swim" and mode != "party":
		_nav_check(p0)

## Lote 40: preso algemado seguindo o jogador (logo atrás, um pouco ao lado)
func _escort_tick(dt: float, pl) -> void:
	body.arm_pose = "cuffed"
	var ry: float = pl.body.rotation.y if pl.body else 0.0
	var fwd := Vector3(sin(ry), 0, cos(ry))
	var rt := Vector3(fwd.z, 0, -fwd.x)
	var tgt: Vector3 = pl.global_position - fwd * 1.15 + rt * 0.35
	var to := tgt - position
	to.y = 0.0
	var d := to.length()
	var sp := 0.0
	if d > 14.0 or absf(pl.global_position.y - position.y) > 3.0:
		position = tgt          # ficou para trás (escada, pulo): alcança
	elif d > 0.3:
		sp = clampf(d * 2.6, 0.8, 6.8)
		position += to / d * minf(d, sp * dt)
		body.rotation.y = lerp_angle(body.rotation.y, atan2(to.x, to.z), minf(1.0, dt * 8.0))
	else:
		body.rotation.y = lerp_angle(body.rotation.y, ry, minf(1.0, dt * 4.0))
	position.y = lerpf(position.y, pl.global_position.y, minf(1.0, dt * 10.0))
	body.animate(sp, dt)

## Lote 40: NPC de missão que foge (suspeito, fugitivo, refém...) não atravessa parede, prédio,
## coluna do metrô nem carro parado: o passo é testado com 2 raios (quadril e peito) e, se bater,
## desliza ao longo da parede; preso de frente para a parede = 'blocked' sobe (a missão desvia).
var nav_safe := false
var nav_blocked := 0.0
func _nav_check(p0: Vector3) -> void:
	var mv := position - p0
	mv.y = 0.0
	var dl := mv.length()
	if dl < 0.001:
		return
	var sp := get_world_3d().direct_space_state
	var dir := mv / dl
	var hit := {}
	for hy in [0.45, 1.2]:
		var q := PhysicsRayQueryParameters3D.create(p0 + Vector3(0, hy, 0), p0 + Vector3(0, hy, 0) + dir * (dl + 0.35), 1)
		hit = sp.intersect_ray(q)
		if not hit.is_empty():
			break
	if hit.is_empty():
		nav_blocked = maxf(0.0, nav_blocked - 0.05)
		return
	var n: Vector3 = hit.normal
	n.y = 0.0
	if n.length() < 0.1:
		return          # rampa/chão: deixa passar
	n = n.normalized()
	var slide := mv - n * mv.dot(n)
	position = p0
	if slide.length() > 0.001:
		var q2 := PhysicsRayQueryParameters3D.create(p0 + Vector3(0, 0.8, 0), p0 + Vector3(0, 0.8, 0) + slide.normalized() * (slide.length() + 0.35), 1)
		if sp.intersect_ray(q2).is_empty():
			position = p0 + slide
	nav_blocked += 0.05

## chuva (`weather` atualiza): metade das pessoas abre guarda-chuva, o resto apressa o passo
static var RAIN := 0.0
var _umb: Node3D = null
func _umbrella(on: bool) -> void:
	if on == (_umb != null):
		return
	if not on:
		if is_instance_valid(_umb):
			_umb.queue_free()
		_umb = null
		if body and body.arm_pose == "umbrella":
			body.arm_pose = ""
		return
	if body == null or not body.bones.has("chest"):
		return
	var u := Node3D.new()
	var hue := float(get_instance_id() % 97) / 97.0
	var cm := M.plain(Color.from_hsv(hue, 0.55, 0.55) if get_instance_id() % 3 != 0 else Color(0.06, 0.06, 0.07), 0.6)
	var cy := CylinderMesh.new()
	cy.top_radius = 0.03
	cy.bottom_radius = 0.66
	cy.height = 0.26
	cy.radial_segments = 8
	cy.rings = 1
	var can := MeshInstance3D.new()
	can.mesh = cy
	can.material_override = cm
	can.position = Vector3(0.06, 1.08, 0.14)
	can.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	u.add_child(can)
	var st := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.022, 1.0, 0.022)
	st.mesh = bm
	st.material_override = M.plain(Color(0.15, 0.15, 0.15), 0.5)
	st.position = Vector3(0.1, 0.55, 0.2)
	st.rotation.z = 0.06
	u.add_child(st)
	body.bones.chest.add_child(u)
	_umb = u
	body.arm_pose = "umbrella"

func _ped_tick(dt: float) -> void:
	if _umb != null and (down or knocked != 0.0 or mode != "" or flee > 0.0 or RAIN < 0.2):
		_umbrella(false)
	if down:
		_t += dt
		if _t > 1.6 and _t - dt <= 1.6 and _rag.size() > 1 and is_instance_valid(_rag[1]):
			FX.blood_pool(get_tree().current_scene, _rag[1].global_position)
		if _t > 40.0:
			for p in _rag:
				if is_instance_valid(p):
					p.queue_free()
			queue_free()
		return
	if knocked > 0.0:
		knocked -= dt
		if knocked <= 0.0:
			_get_up()
		return
	if knocked < 0.0:
		# animação de levantar
		knocked = minf(0.0, knocked + dt)
		body.animate(0.0, dt)
		return
	_hear_gunshots(dt)
	if _ground_tick(dt):
		return
	if mode in ["party", "clerk", "cower", "call", "handsup"]:
		_bump(dt)           # quem está parado também é empurrado/derrubado (antes o jogador atravessava)
		if knocked > 0.0:
			return
	if mode != "" and stagger <= 0.0:
		_mode_tick(dt)
		return
	if mode == "":
		_bump(dt)
		# conversando com o jogador: para e vira o corpo inteiro para ele, ou passa devagar só olhando
		if talk_t > 0.0 and flee <= 0.0:
			talk_t -= dt
			var tw = talk_to
			if tw != null and is_instance_valid(tw):
				var tv: Vector3 = tw.global_position - global_position
				var ty := atan2(tv.x, tv.z) - rotation.y
				if talk_stop:
					body.rotation.y = lerp_angle(body.rotation.y, ty, minf(1.0, dt * 4.0))
					body.look_yaw = clampf(wrapf(ty - body.rotation.y, -PI, PI), -0.9, 0.9)
					body.animate(0.0, dt)
					if talk_t <= 0.0:
						body.look_yaw = 0.0
					return
				body.look_yaw = clampf(wrapf(ty - body.rotation.y, -PI, PI), -1.2, 1.2)
			if talk_t <= 0.0:
				body.look_yaw = 0.0
	if stagger > 0.0:
		stagger -= dt
		body.animate(0.5, dt)
		return
	if limp_t > 0.0:
		limp_t -= dt
		body.limp = clampf(limp_t / 4.0, 0.0, 1.0)
	var sp: float = speed * (2.8 if flee > 0.0 else 1.0) * (1.0 - 0.6 * body.limp) * (0.55 if talk_t > 0.0 else 1.0)
	if RAIN > 0.3 and flee <= 0.0 and not beach:
		if get_instance_id() % 100 < 55:
			_umbrella(true)
			sp *= 1.15
		else:
			sp *= 1.9          # sem guarda-chuva: passo corrido, fugindo da chuva
	flee = maxf(0.0, flee - dt)
	if flee <= 0.0:
		panic_dir = Vector3.ZERO
		if _panic_restore_speed >= 0.0:
			speed = _panic_restore_speed
			_panic_restore_speed = -1.0
	var target: Vector3
	if flee > 0.0 and panic_dir.length_squared() > 0.01:
		target = position + panic_dir * 4.5
	elif cross_to != Vector3.INF:
		# esperando o sinal na beira da calçada / atravessando
		var moving := Vector2(position.x - cross_to.x, position.z - cross_to.z).length() < _cross_len - 0.3
		if not moving and Traffic.green_at(cross_axis, cross_to) or not moving and Traffic.yellow_at(cross_axis, cross_to):
			body.animate(0.0, dt)
			if flee <= 0.0:
				return
		target = cross_to
		if Vector2(position.x - target.x, position.z - target.z).length() < 0.3:
			loop = _cross_loop
			idx = _cross_idx
			cross_to = Vector3.INF
			return
	else:
		target = loop[(idx + 1) % loop.size()]
	var to := target - position
	to.y = 0
	if to.length() < 0.3:
		idx = (idx + 1) % loop.size()
		if loop.size() == 4 and _rng.randf() < 0.3 and flee <= 0.0 and global_position.y < 0.6:
			_try_cross()
		return
	var step := to.normalized() * sp * dt
	position += step
	body.rotation.y = lerp_angle(body.rotation.y, atan2(step.x, step.z), minf(1.0, dt * 8.0))
	body.animate(sp, dt)

var _cross_len := 0.0
## na esquina: atravessa para a quadra vizinha (na faixa de pedestres)
func _try_cross() -> void:
	var main := get_tree().current_scene
	if main == null or not ("city" in main):
		return
	var city = main.city
	var here: Vector3 = loop[idx]
	var c: Vector3 = (loop[0] + loop[2]) * 0.5
	var sx := signf(here.x - c.x)
	var sz := signf(here.z - c.z)
	var r: float = absf(here.x - c.x)
	var opts := []
	# atravessar a rua N-S (andando em x): carros dessa rua têm que estar parados (eixo "ns" fechado)
	opts.append([Vector3(c.x + sx * (city.CELL - r), here.y, here.z), "ns"])
	opts.append([Vector3(here.x, here.y, c.z + sz * (city.CELL - r)), "ew"])
	var o: Array = opts[_rng.randi() % 2]
	var dest: Vector3 = o[0]
	for l in city.walk_loops:
		for k in 4:
			if l[k].distance_to(dest) < 0.6:
				_cross_loop = l
				_cross_idx = k
				cross_to = dest
				cross_axis = o[1]
				_cross_len = Vector2(here.x - dest.x, here.z - dest.z).length()
				return

## colisão com o jogador a pé (empurra / derruba se ele vier correndo)
func _bump(dt: float) -> void:
	var main := get_tree().current_scene
	if main == null or not ("player" in main):
		return
	var pl = main.player
	if pl == null or pl.vehicle != null or not pl.visible:
		return
	var rel: Vector3 = global_position - pl.global_position
	if absf(rel.y) > 1.4:
		return
	rel.y = 0
	var d := rel.length()
	if d > 0.75 or d < 0.001:
		return
	var pv := Vector2(pl.velocity.x, pl.velocity.z).length()
	var away := rel / d
	if pv > 4.6:
		knock(Vector3(pl.velocity.x, 0, pl.velocity.z) * 1.15 + away * 2.0, 8.0)
		main.audio.play("hit", global_position, -2.0)
		if main.wanted == 0 and pl.has_method("is_on_floor"):
			pass
	else:
		position += away * (0.75 - d)
		if pv > 1.5:
			stagger = 0.4
			body.rotation.y = atan2(-away.x, -away.z)
