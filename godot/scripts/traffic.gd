extends Node
static var prof_on := false
static var prof_us := 0
## Trânsito com regras: grade de cruzamentos, mão dupla (faixa a 2,6 m do eixo), semáforos sincronizados
## (eixo N-S / L-O), linha de parada antes da faixa de pedestres, distância do carro da frente, freia para
## pedestres e para o jogador, curvas nos cruzamentos, recuo quando trava, motoristas visíveis.
## Também navega a polícia pelas ruas (rota por cruzamentos até perto do jogador).

const Humanoid := preload("res://scripts/humanoid.gd")

const CYCLE := 26.0          # 0-10 N-S verde, 10-12,5 amarelo, 0,5 s todos vermelhos, 13-23 L-O verde, 23-25,5 amarelo, 0,5 s vermelho
static var clock := 0.0
static var S_N := 7
static var S_CELL := 64.0

var main: Node3D
var city: Node3D
var N := 5
var agents: Array = []       # {car, n: Vector2i, d: Vector2i, st, wps, vlim, stuck, back, drv, bus, stop_cd, stop_t}
var lights_mm := {}          # "ns_r" ... -> MultiMeshInstance3D (materiais trocam de energia)
var _lmat := {}
var rng := RandomNumberGenerator.new()

## cada cruzamento tem a sua defasagem (onda verde: seguindo pela avenida, o próximo abre alguns
## segundos depois) — antes todos os semáforos da cidade trocavam juntos
static func offset(n: Vector2i) -> float:
	return fmod(float(n.x) * 4.5 + float(n.y) * 6.5, CYCLE)

static func node_at(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / S_CELL + S_N * 0.5), roundi(p.z / S_CELL + S_N * 0.5))

## true se o eixo ("ns" = carros andando em z, "ew" = andando em x) está liberado no cruzamento n
static func green(axis: String, n := Vector2i.ZERO) -> bool:
	var t := fmod(clock + offset(n), CYCLE)
	return t < 10.0 if axis == "ns" else (t >= 13.0 and t < 23.0)

static func yellow(axis: String, n := Vector2i.ZERO) -> bool:
	var t := fmod(clock + offset(n), CYCLE)
	return (t >= 10.0 and t < 12.5) if axis == "ns" else (t >= 23.0 and t < 25.5)

static func green_at(axis: String, p: Vector3) -> bool:
	return green(axis, node_at(p))

static func yellow_at(axis: String, p: Vector3) -> bool:
	return yellow(axis, node_at(p))

func R(k: int) -> float:
	return (k - N * 0.5) * city.CELL

func node_pos(n: Vector2i) -> Vector3:
	return Vector3(R(n.x), 0, R(n.y))

func _off(d: Vector2i) -> Vector3:
	return Vector3(-d.y * 2.6, 0, d.x * 2.6)     # mão direita (Brasil): faixa à direita do sentido

func _d3(d: Vector2i) -> Vector3:
	return Vector3(d.x, 0, d.y)

func _valid(n: Vector2i) -> bool:
	return n.x >= 0 and n.y >= 0 and n.x <= N and n.y <= N

func setup(m: Node3D) -> void:
	main = m
	city = m.city
	N = city.N
	S_N = city.N
	S_CELL = city.CELL
	rng.seed = 555
	_build_lights()

# ---------------------------------------------------------------- semáforos (visual)
var _lamp_mm: MultiMesh
## cruzamento ainda tem algum poste de semáforo de pé (sem nenhum, os carros passam direto devagar)
var _dead_n := {}
func _signal_ok(n: Vector2i) -> bool:
	if not _dead_n.has(n):
		return true
	for pl in _poles:
		if pl.n == n and pl.alive:
			return true
	return false
var _lamp_inst: Array = []     # [nó, eixo, 0 vermelho/1 amarelo/2 verde, poste]
var _poles: Array = []         # {n, p, xf, alive, idx} — poste do semáforo (quebra com batida)
var _pole_mm: MultiMesh
var _box_mm: MultiMesh
var _node_key := {}            # estado atual de cada cruzamento (só atualiza quando muda)
func _build_lights() -> void:
	var M := preload("res://scripts/mats.gd")
	var poles := []
	var boxes := []
	var lamps := []
	for i in N + 1:
		for j in N + 1:
			var c := node_pos(Vector2i(i, j))
			for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
				var n2: Vector2i = Vector2i(i, j) - d
				if not _valid(n2):
					continue
				# poste na esquina à direita de quem chega, lâmpadas viradas para o carro
				var p: Vector3 = c - _d3(d) * 8.4 + _off(d) * (8.0 / 2.6)
				var yaw: float = atan2(-d.x, -d.y)
				var pi := poles.size()
				poles.append(Transform3D(Basis(), p + Vector3(0, 2.0, 0)))
				var bx := Basis(Vector3.UP, yaw)
				boxes.append(Transform3D(bx, p + Vector3(0, 4.3, 0)))
				_poles.append({"n": Vector2i(i, j), "p": p, "yaw": yaw, "alive": true, "idx": pi})
				var ax: String = "ns" if d.x == 0 else "ew"
				for k in 3:
					lamps.append(Transform3D(bx, p + Vector3(0, 4.68 - k * 0.38, 0) + bx * Vector3(0, 0, 0.16)))
					_lamp_inst.append([Vector2i(i, j), ax, k, pi])
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.09
	pole.height = 4.0
	pole.radial_segments = 6
	_pole_mm = _mm(pole, M.plain(Color(0.2, 0.21, 0.22), 0.5, 0.6), poles)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.36, 1.2, 0.26)
	_box_mm = _mm(bm, M.plain(Color(0.08, 0.08, 0.08), 0.6), boxes)
	var lm := BoxMesh.new()          # lâmpada do semáforo: caixa (12 triângulos) em vez de esfera
	lm.size = Vector3(0.22, 0.22, 0.06)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	_lamp_mm = _mm(lm, mat, lamps, true)
	# colisão dos postes (carro bate, poste entorta e cai)
	_pole_body = StaticBody3D.new()
	add_child(_pole_body)
	for pl in _poles:
		var cs := CollisionShape3D.new()
		var cy := CylinderShape3D.new()
		cy.radius = 0.12
		cy.height = 4.0
		cs.shape = cy
		cs.position = pl.p + Vector3(0, 2.0, 0)
		_pole_body.add_child(cs)
		pl.shape = cs
var _pole_body: StaticBody3D

const LAMP_ON := [Color(1.0, 0.12, 0.08), Color(1.0, 0.72, 0.1), Color(0.15, 1.0, 0.35)]
const LAMP_OFF := [Color(0.22, 0.03, 0.02), Color(0.22, 0.15, 0.02), Color(0.03, 0.2, 0.07)]
func _mm(mesh: Mesh, mat: Material, xf: Array, colors := false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for k in xf.size():
		mm.set_instance_transform(k, xf[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mm

var _lamp_t := 0.0
func _update_lamps() -> void:
	_lamp_t -= get_physics_process_delta_time()
	if _lamp_t > 0.0:
		return
	_lamp_t = 0.1
	var changed := {}
	for i in N + 1:
		for j in N + 1:
			var n := Vector2i(i, j)
			var key := (1 if green("ns", n) else 0) + (2 if yellow("ns", n) else 0) + (4 if green("ew", n) else 0) + (8 if yellow("ew", n) else 0)
			if _node_key.get(n, -1) != key:
				_node_key[n] = key
				changed[n] = true
	if changed.is_empty():
		return
	for li in _lamp_inst.size():
		var L: Array = _lamp_inst[li]
		if not changed.has(L[0]):
			continue
		var n2: Vector2i = L[0]
		var g := green(L[1], n2)
		var y := yellow(L[1], n2)
		var on: bool = (L[2] == 2 and g) or (L[2] == 1 and y) or (L[2] == 0 and not g and not y)
		if not _poles[L[3]].alive:
			on = false
		_lamp_mm.set_instance_color(li, LAMP_ON[L[2]] if on else LAMP_OFF[L[2]])

## carro bateu no poste do semáforo: o poste (com a caixa) vira um destroço com física e cai
func break_pole(pl: Dictionary, push: Vector3, hitter: PhysicsBody3D = null) -> void:
	if not pl.alive:
		return
	pl.alive = false
	pl.shape.disabled = true
	var zero := Transform3D(Basis().scaled(Vector3.ONE * 0.001), pl.p)
	_pole_mm.set_instance_transform(pl.idx, zero)
	_box_mm.set_instance_transform(pl.idx, zero)
	for li in _lamp_inst.size():
		if _lamp_inst[li][3] == pl.idx:
			_lamp_mm.set_instance_transform(li, zero)
	var M := preload("res://scripts/mats.gd")
	var rb := RigidBody3D.new()
	rb.mass = 90.0
	rb.collision_layer = 0
	rb.collision_mask = 1
	rb.add_to_group("tmp")
	if hitter != null and is_instance_valid(hitter):
		rb.add_collision_exception_with(hitter)
	main.add_child(rb)
	rb.global_position = pl.p + Vector3(0, 2.2, 0)
	var pm := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.07
	cyl.bottom_radius = 0.09
	cyl.height = 4.0
	cyl.radial_segments = 6
	pm.mesh = cyl
	pm.material_override = M.plain(Color(0.2, 0.21, 0.22), 0.5, 0.6)
	pm.position = Vector3(0, -0.2, 0)
	rb.add_child(pm)
	var bxm := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(0.36, 1.2, 0.26)
	bxm.mesh = bb
	bxm.material_override = M.plain(Color(0.08, 0.08, 0.08), 0.6)
	bxm.position = Vector3(0, 2.1, 0)
	bxm.rotation.y = pl.yaw
	rb.add_child(bxm)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.3, 4.6, 0.3)
	cs.shape = bs
	cs.position = Vector3(0, 0.1, 0)
	rb.add_child(cs)
	var hv := Vector3(push.x, 0, push.z).limit_length(14.0)
	rb.linear_velocity = hv * 0.5 + Vector3(0, 1.0, 0)
	# tomba para a frente do carro (gira em volta do eixo perpendicular ao empurrão)
	rb.angular_velocity = Vector3(hv.z, 0, -hv.x).normalized() * randf_range(1.5, 3.0) if hv.length() > 0.1 else Vector3(2, 0, 0)
	main.audio.play("crash", pl.p + Vector3(0, 1, 0), 2.0)
	preload("res://scripts/fx.gd").sparks(main, pl.p + Vector3(0, 1.0, 0))
	_dead_n[pl.n] = true
	_node_key.erase(pl.n)       # cruzamento sem semáforo: as luzes desse poste apagam
	main.get_tree().create_timer(12.0).timeout.connect(func(): if is_instance_valid(rb): rb.freeze = true)

## carros rápidos que encostam num poste de semáforo derrubam o poste
var _pole_chk := 0.0
var _pole_by_n := {}
func _poles_tick(dt: float) -> void:
	_pole_chk -= dt
	if _pole_chk > 0.0:
		return
	_pole_chk = 0.05
	var vs: Array = []
	# (Lote 57) só carros acordados (lista compartilhada do main) e só os postes dos cruzamentos perto
	for c in main._awake_cars():
		if is_instance_valid(c) and c.linear_velocity.length_squared() > 30.25:
			vs.append(c)
	if vs.is_empty():
		return
	if _pole_by_n.is_empty():
		for pi in _poles.size():
			var nk: Vector2i = _poles[pi].n
			if not _pole_by_n.has(nk):
				_pole_by_n[nk] = []
			_pole_by_n[nk].append(pi)
	for ci in vs.size():
		var c = vs[ci]
		var cn: Vector2i = node_at(c.global_position)
		var cand: Array = []
		for ddx in 3:
			for ddz in 3:
				var lst = _pole_by_n.get(cn + Vector2i(ddx - 1, ddz - 1))
				if lst:
					cand.append_array(lst)
		if cand.is_empty():
			continue
		var inv: Transform3D = c.global_transform.affine_inverse()
		for pi2 in cand:
			var pl: Dictionary = _poles[pi2]
			if not pl.alive:
				continue
			var dx: float = pl.p.x - c.global_position.x
			var dz: float = pl.p.z - c.global_position.z
			if dx * dx + dz * dz > 100.0:
				continue          # (Lote 36) longe: nem calcula a posição local
			var lp: Vector3 = inv * pl.p
			var hs: Vector3 = c.body_size * 0.5
			if lp.y > 1.2 or lp.y < -4.0:
				continue          # poste lá em cima (carro no túnel) ou embaixo (via expressa)
			if absf(lp.x) < hs.x + 0.35 and absf(lp.z) < hs.z + 0.35 + c.linear_velocity.length() * 0.06:
				break_pole(pl, c.linear_velocity, c)
				c.linear_velocity *= 0.8
				if c.has_method("take_damage"):
					c.take_damage(4.0)
				break

## mundo refeito: semáforos de pé de novo
func restore_poles() -> void:
	for pl in _poles:
		if pl.alive:
			continue
		pl.alive = true
		pl.shape.disabled = false
		_pole_mm.set_instance_transform(pl.idx, Transform3D(Basis(), pl.p + Vector3(0, 2.0, 0)))
		_box_mm.set_instance_transform(pl.idx, Transform3D(Basis(Vector3.UP, pl.yaw), pl.p + Vector3(0, 4.3, 0)))
	for li in _lamp_inst.size():
		var L: Array = _lamp_inst[li]
		var pl2: Dictionary = _poles[L[3]]
		var bx := Basis(Vector3.UP, pl2.yaw)
		_lamp_mm.set_instance_transform(li, Transform3D(bx, pl2.p + Vector3(0, 4.68 - L[2] * 0.38, 0) + bx * Vector3(0, 0, 0.16)))
	_node_key.clear()
	_dead_n.clear()

# ---------------------------------------------------------------- criação dos agentes
## coloca o carro no meio de um trecho de rua, na faixa certa
func add_agent(car, n: Vector2i, d: Vector2i, bus := false) -> void:
	var a := {"car": car, "n": n, "d": d, "st": "road", "wps": [], "vlim": 11.0 if not bus else 8.5, "stuck": 0.0, "back": 0.0, "bus": bus, "stop_cd": 0.0, "stop_t": 0.0, "nd": Vector2i.ZERO, "drv": null, "pd": d, "unstuck": 0}
	var prev: Vector3 = node_pos(n - d)
	var p: Vector3 = prev.lerp(node_pos(n), rng.randf_range(0.35, 0.6)) + _off(d) + Vector3(0, 0.7 if car.kind != "bus" else 0.9, 0)
	car.global_position = p
	car.rotation.y = atan2(d.x, d.y)
	car.ai_target = null
	car.max_engine = car.max_engine * (0.8 if car.kind != "bus" else 0.7)
	_driver(a)
	agents.append(a)

func _driver(a: Dictionary) -> void:
	var c = a.car
	var h := Humanoid.new()
	var shirts := [Color(0.7, 0.2, 0.2), Color(0.2, 0.35, 0.65), Color(0.85, 0.75, 0.3), Color(0.9, 0.9, 0.88), Color(0.2, 0.2, 0.22), Color(0.45, 0.6, 0.35)]
	var ex := {}
	if c.kind == "moto":
		ex = {"hat": 2, "hat_c": [Color(0.1, 0.1, 0.1), Color(0.8, 0.1, 0.1), Color(0.9, 0.9, 0.9)][rng.randi() % 3]}   # capacete
	var cols := [shirts[rng.randi() % shirts.size()], Color(0.12, 0.14, 0.2), [Color(0.92, 0.75, 0.6), Color(0.55, 0.36, 0.22), Color(0.78, 0.56, 0.38)][rng.randi() % 3], Color(0.08, 0.06, 0.05)]
	if c.has_meta("rural"):
		cols[0] = Color(0.72, 0.62, 0.42)      # polícia da vila (cáqui)
		cols[1] = Color(0.32, 0.24, 0.15)
		ex = {"hat": 1, "hat_c": Color(0.35, 0.26, 0.15)}
	elif c.has_meta("medic_v"):
		cols[0] = Color(0.9, 0.92, 0.88)       # agente de saúde da vila
		cols[1] = Color(0.2, 0.45, 0.3)
	elif c.get("police") == true:
		cols[0] = Color(0.12, 0.2, 0.42)       # policial (farda azul)
		cols[1] = Color(0.08, 0.1, 0.2)
		if c.kind != "moto":
			ex = {"hat": 1, "hat_c": Color(0.08, 0.1, 0.22)}
	a.cols = cols
	c.set_meta("drv_cols", cols)
	h.build(cols[0], cols[1], cols[2], cols[3], ex)
	h.sitting = true
	h.moto_pose = c.kind == "moto"
	h.scale = Vector3.ONE * 0.85
	h.position = main.seat_pos(c)
	if c.lean:
		c.lean.add_child(h)
	else:
		c.add_child(h)
	h.animate(0, 0)
	h.set_far(45.0)
	a.drv = h
	c.set_meta("drv_node", h)

## jogador vai pegar o carro: o carro para e devolve o motorista (a animação o tira do banco)
## {drv: Humanoid ou null, cols, dead}
func release(car) -> Dictionary:
	for a in agents.duplicate():
		if a.car == car:
			agents.erase(a)
			car.hold_far = false
			car.throttle = 0.0
			car.brake_in = 1.0
			return {"drv": a.drv, "cols": a.cols, "dead": false}
	for d in drifting.duplicate():
		if d.car == car:
			drifting.erase(d)
			_horn_off(d)
			return {"drv": d.drv, "cols": d.cols, "dead": true}
	return {}

func driver_of(car):
	for a in agents:
		if a.car == car:
			return a.drv
	return null

var drifting: Array = []     # carros com motorista morto, desgovernados
func _horn_off(d: Dictionary) -> void:
	if d.get("hp") is AudioStreamPlayer3D and is_instance_valid(d.hp):
		d.hp.queue_free()
	d.hp = null
## tiro no motorista: carro sai de controle (moto: piloto cai e a moto tomba)
func kill_driver(car) -> void:
	for a in agents.duplicate():
		if a.car == car:
			agents.erase(a)
			if car.kind == "moto":
				eject_rider_agent(a, true)
			else:
				a.drv.slumped = true
				a.drv.animate(0, 0)
				drifting.append({"car": car, "t": 0.0, "st": rng.randf_range(-0.7, 0.7), "drv": a.drv, "cols": a.cols, "horn": rng.randf_range(3.0, 6.0)})
			return

## moto atingida/atropelada: piloto vira ragdoll (levanta se não morreu) e a moto tomba
func eject_rider(car, dead: bool) -> void:
	for a in agents.duplicate():
		if a.car == car:
			agents.erase(a)
			eject_rider_agent(a, dead)
			return

func eject_rider_agent(a: Dictionary, dead: bool) -> void:
	var c = a.car
	var h: Node3D = a.drv
	var pos: Vector3 = h.global_position if is_instance_valid(h) else c.global_position
	# moto da polícia: o policial cai, levanta e reage (só quando foi o jogador)
	if c.get("police") == true and not dead and main.player.global_position.distance_to(c.global_position) < 12.0:
		main.police.angry_cop(pos, c.linear_velocity + Vector3(0, 2.5, 0))
		if is_instance_valid(h):
			h.queue_free()
		c.fall_over()
		return
	var Ped := preload("res://scripts/ped.gd")
	var p = Ped.new()
	main.add_child(p)
	p.setup([pos, pos, pos, pos], 0, rng)
	p._cols = a.cols.duplicate()
	p.body.queue_free()
	p._make_body()
	p.global_position = pos
	p.died.connect(main._on_ped_died)
	main.peds.append(p)
	var vel: Vector3 = c.linear_velocity + Vector3(0, 2.5, 0)
	if dead:
		p.hit(null, vel, main.gore)
	else:
		p.knock(vel, 30.0)
	if is_instance_valid(h):
		h.queue_free()
	c.fall_over()

func is_agent(car) -> bool:
	for a in agents:
		if a.car == car:
			return true
	return false

# ---------------------------------------------------------------- direção
## grade espacial (24 m) de carros e pessoas, refeita 1× por passo: cada carro do trânsito só
## olha os vizinhos (antes percorria todos os carros e pedestres a cada decisão)
const GCELL := 24.0
var _g_cars := {}
var _g_bodies := {}
var _g_static := {}       # carros parados/dormindo (refeito a cada 40 passos)
var _gs_t := 0
func _grid_build() -> void:
	_g_cars.clear()
	_g_bodies.clear()
	# (Lote 57) carros dormindo/congelados mudam pouco: grade própria refeita a cada 40 passos;
	# a grade dos que andam usa a lista de carros acordados do main (sem varrer os ~150 carros)
	_gs_t -= 1
	if _gs_t <= 0 or _g_static.is_empty():
		_gs_t = 40
		_g_static.clear()
		for o in main.cars:
			if is_instance_valid(o) and o is VehicleBody3D and o.freeze:
				var ks := Vector2i(floori(o.global_position.x / GCELL), floori(o.global_position.z / GCELL))
				if not _g_static.has(ks):
					_g_static[ks] = []
				_g_static[ks].append(o)
	for o in main._awake_cars():
		if is_instance_valid(o):
			var k := Vector2i(floori(o.global_position.x / GCELL), floori(o.global_position.z / GCELL))
			if not _g_cars.has(k):
				_g_cars[k] = []
			_g_cars[k].append(o)
	for o in main.cars:
		# carros que não são VehicleBody3D (barcos/aeronaves) não estão na lista de acordados
		if is_instance_valid(o) and not (o is VehicleBody3D) and not (o is RigidBody3D and o.freeze):
			var k3 := Vector2i(floori(o.global_position.x / GCELL), floori(o.global_position.z / GCELL))
			if not _g_cars.has(k3):
				_g_cars[k3] = []
			_g_cars[k3].append(o)
	var pl = main.player
	if main.player.vehicle == null and main.bus_ride.is_empty() and not main.passenger_ride:
		_gb_add(pl)
	for p in main.peds:
		# pedestre dormindo (longe, sem processamento) não anda: fica fora da grade
		if is_instance_valid(p) and p.process_mode != Node.PROCESS_MODE_DISABLED and not p.get("down"):
			_gb_add(p)

func _gb_add(p) -> void:
	var k2 := Vector2i(floori(p.global_position.x / GCELL), floori(p.global_position.z / GCELL))
	if not _g_bodies.has(k2):
		_g_bodies[k2] = []
	_g_bodies[k2].append(p)

## (Lote 57) devolve um array reaproveitado (sem alocar a cada consulta); quem chama só percorre
var _nb_c: Array = []
var _nb_b: Array = []
func _near(g: Dictionary, pos: Vector3) -> Array:
	var cars: bool = g == _g_cars
	var out: Array = _nb_c if cars else _nb_b
	out.clear()
	var cx := floori(pos.x / GCELL)
	var cz := floori(pos.z / GCELL)
	for dx in 3:
		for dz in 3:
			var kk := Vector2i(cx + dx - 1, cz + dz - 1)
			var a = g.get(kk)
			if a:
				out.append_array(a)
			if cars:
				var b = _g_static.get(kk)
				if b:
					out.append_array(b)
	return out

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _physics_process(dt: float) -> void:
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

static var _TPD := OS.get_environment("TRFPROF") != ""
var _tpd := {}
func _tpa(k: String, t0: int) -> int:
	var t1 := Time.get_ticks_usec()
	_tpd[k] = _tpd.get(k, 0) + t1 - t0
	return t1

func _physics_process_body(dt: float) -> void:
	var _t := Time.get_ticks_usec() if _TPD else 0
	if _TPD and Engine.get_physics_frames() % 400 == 0 and not _tpd.is_empty():
		print("TRF ", _tpd.keys().map(func(k): return "%s=%.3f" % [k, _tpd[k] / 400000.0]), " agents=", agents.size())
		_tpd.clear()
	clock += dt
	# (Lote 36) grade refeita a cada 2 passos (os motoristas decidem a cada 2 passos ou mais)
	# (Lote 57) a cada 3 passos: em 75 ms um carro a 15 m/s anda ~1 m (a busca olha 3×3 células de 24 m)
	if _tick % 3 == 0 or _g_cars.is_empty():
		_grid_build()
	if _TPD: _t = _tpa("grid", _t)
	_update_lamps()
	if _TPD: _t = _tpa("lamps", _t)
	_poles_tick(dt)
	if _TPD: _t = _tpa("poles", _t)
	for d in drifting.duplicate():
		var dc = d.car
		if not is_instance_valid(dc) or dc == main.player.vehicle or dc.get("dead") == true:
			drifting.erase(d)
			_horn_off(d)
			continue
		d.t += dt
		d.st = clampf(d.st + rng.randf_range(-1.5, 1.5) * dt, -0.9, 0.9)
		dc.steer_in = d.st
		# Lote 45: motorista morto cai em cima da buzina — desgovernado alguns segundos e para sozinho
		dc.throttle = 0.4 if d.t < 3.5 else 0.0
		dc.brake_in = 0.0 if d.t < 5.5 else minf(1.0, (d.t - 5.5) * 0.35)
		# Lote 55: buzina apertada e SEGURADA (um som contínuo, sem para-e-volta)
		if d.t < d.get("horn", 0.0):
			if not d.has("hp"):
				d.hp = main.audio.attach_loop(dc, "horn_loop", 2.0, 260.0)
				if d.hp == null:
					main.audio.play("horn", dc.global_position, 1.0)
		elif d.get("hp") is AudioStreamPlayer3D and is_instance_valid(d.hp):
			d.hp.volume_db -= dt * 60.0             # solta a buzina (some rápido, sem estalo)
			if d.hp.volume_db < -30.0:
				d.hp.queue_free()
				d.hp = null
	# otimização: cada motorista decide a cada 2 quadros de física (metade num, metade no outro)
	_tick += 1
	_pp = main.player.vehicle.global_position if main.player.vehicle else main.player.global_position
	var i := 0
	var dead_a := false
	for a in agents:
		i += 1
		var c = a.car
		if not is_instance_valid(c) or c.dead:
			dead_a = true
			continue
		if c == main.player.vehicle:
			continue
		var fast: bool = a.get("mode", "") in ["ram", "chase", "flee", "run"]
		# OTIMIZAÇÃO: longe (>220 m) e fora da vista o carro congela (sem física/IA); volta a andar a <200 m
		var dh: float = c.global_position.distance_squared_to(_pp)
		if (i + _tick) % 20 == 0:
			# Lote 50: fora da vista congela já a >150 m (antes 220); volta a <135 m (ou se aparecer na tela a <200 m)
			if not c.hold_far and not fast and dh > 150.0 * 150.0 and c.resting() and main.police.hidden_from_player(c.global_position):
				c.hold_far = true
			elif c.hold_far and (dh < 135.0 * 135.0 or fast or (dh < 200.0 * 200.0 and main.cam.is_position_in_frustum(c.global_position))):
				c.hold_far = false
				c.freeze = false
		if c.hold_far:
			continue
		# longe do jogador decide com menos frequência (o carro segue com o último volante/acelerador)
		# Lote 50: a cada 2 passos só perto (<60 m); 4 até 120 m; 8 além
		var dv := 2
		var d2: float = dh
		if d2 > 120.0 * 120.0:
			dv = 8
		elif d2 > 60.0 * 60.0:
			dv = 4
		if (i + _tick) % dv == 0 or fast:
			_drive(a, dt if fast else dt * float(dv))
	if dead_a:
		agents = agents.filter(func(x): return is_instance_valid(x.car) and not x.car.dead)
	if _TPD: _t = _tpa("agents", _t)

var _pp := Vector3.ZERO
func _drive(a: Dictionary, dt: float) -> void:
	var c = a.car
	var pos: Vector3 = c.global_position
	# reação à arma apontada: avança para atropelar / para e o motorista se rende
	var md: String = a.get("mode", "")
	if md == "ram":
		a.mode_t -= dt
		var pp: Vector3 = main.player.global_position
		if a.mode_t <= 0.0 or main.player.vehicle != null:
			a.mode = ""
		else:
			c.ai_target = null
			var loc: Vector3 = c.global_transform.affine_inverse() * pp
			c.steer_in = clampf(atan2(loc.x, loc.z) * 2.0, -1.0, 1.0)
			c.throttle = 1.0
			c.brake_in = 0.0
			return
	elif md == "stop":
		c.throttle = 0.0
		c.brake_in = 1.0
		return
	elif md == "run":
		# Lote 54: fuga da polícia PELAS RUAS (a IA normal de faixa e cruzamento, rápida, sem parar no
		# vermelho e desviando dos carros) — antes "flee" ia em linha reta para longe e batia nos prédios
		a.mode_t -= dt
		if a.mode_t <= 0.0:
			a.mode = ""
			a.vlim = a.get("vlim0", 11.0)
			c.max_engine = a.get("eng0", c.max_engine)
		else:
			a.vlim = 21.0
			a.ghost = maxf(a.get("ghost", 0.0), 0.3) if a.get("blk_t", 0.0) > 0.6 else a.get("ghost", 0.0)
	elif md == "chase" or md == "flee":
		# batida: o motorista persegue (tenta bater de volta) ou foge a toda
		a.mode_t -= dt
		var tgt: Vector3 = main.player.vehicle.global_position if main.player.vehicle else main.player.global_position
		if a.mode_t <= 0.0 or pos.distance_to(tgt) > (90.0 if md == "chase" else 140.0):
			a.mode = ""
			c.max_engine = a.get("eng0", c.max_engine)
		else:
			c.ai_target = null
			var loc: Vector3 = c.global_transform.affine_inverse() * tgt
			var ang := atan2(loc.x, loc.z)
			if md == "flee":
				ang = atan2(-loc.x, -loc.z)
			c.steer_in = clampf(ang * 1.6, -1.0, 1.0)
			c.throttle = 1.0 if absf(ang) < 2.2 or c.forward_speed() > 4.0 else -0.6
			c.brake_in = 0.0
			# buzina de vez em quando (antes tocava em todo quadro por meio segundo = zumbido)
			a.horn_t = a.get("horn_t", 0.0) - get_physics_process_delta_time()
			if md == "chase" and a.horn_t <= 0.0:
				a.horn_t = rng.randf_range(2.2, 4.0)
				main.audio.play("horn", pos, 0.0)
			return
	# vigia: carro que não sai do lugar por muito tempo
	a.wd_t = a.get("wd_t", 0.0) + dt
	if a.wd_t > 10.0:
		var moved: float = pos.distance_to(a.get("wd_p", pos + Vector3(99, 0, 0)))
		a.wd_t = 0.0
		a.wd_p = pos
		if moved < 3.0:
			a.wd_n = a.get("wd_n", 0) + 1
			if a.wd_n >= 2 and a.get("mode", "") != "run" and (pos.distance_to(main.player.global_position) > 55.0 or not _in_view(pos)):
				_respawn(a)
				a.wd_n = 0
				return
			# à vista: anda ignorando os outros carros e dá ré se preciso
			a.ghost = 3.0
			a.back = 1.0
		else:
			a.wd_n = 0
	var d: Vector2i = a.d
	var dir := _d3(d)
	var center := node_pos(a.n)
	var along := (center - pos).dot(dir)        # distância até o centro do cruzamento
	var vt: float = a.vlim
	var carrot: Vector3
	var axis := "ns" if d.x == 0 else "ew"
	if a.st == "road":
		# ultrapassagem: usa a faixa oposta por alguns segundos para desviar de carro parado/abandonado
		var lane_k := 1.0
		if a.get("ovt", 0.0) > 0.0:
			a.ovt -= dt
			lane_k = -1.0
		var lane_pt: Vector3 = center + _off(d) * lane_k - dir * along
		carrot = lane_pt + dir * minf(9.0, maxf(along - 4.0, 2.0))
		var big: bool = c.body_size.z > 6.0
		# semáforo: começa a frear com antecedência (distância de frenagem ~3,5 m/s²) e para na linha
		var stop_d := along - 11.0
		var red: bool = a.get("mode", "") != "run" and not green(axis, a.n) and stop_d > -0.5 and not (yellow(axis, a.n) and stop_d < 6.0) and _signal_ok(a.n)
		if red and along < 40.0:
			vt = minf(vt, sqrt(2.0 * 3.5 * maxf(0.0, stop_d - 0.5)))
			if stop_d < 1.0:
				vt = 0.0
		if along < 13.0:
			if a.nd == Vector2i.ZERO:
				a.nd = _choose(a)
			if not red and along < (11.5 if big else 9.5):
				_begin_turn(a)
		elif along < -2.0:
			_begin_turn(a)
		# ponto de ônibus
		if a.bus:
			a.stop_cd -= dt
			for bs in city.bus_route:
				if bs.stop and a.stop_cd <= 0.0 and Vector2(bs.p.x - pos.x, bs.p.z - pos.z).length() < 5.0:
					a.stop_t = 4.0
					a.stop_cd = 12.0
			if a.stop_t > 0.0:
				a.stop_t -= dt
				vt = 0.0
	else:
		# curva/travessia do cruzamento: segue a lista de pontos
		if a.wps.is_empty():
			a.st = "road"
			return
		carrot = a.wps[0]
		var bigv: bool = c.body_size.z > 6.0
		vt = (4.5 if bigv else 6.0) if a.d != a.pd else a.vlim
		if Vector2(carrot.x - pos.x, carrot.z - pos.z).length() < (4.5 if bigv else 3.2):
			a.wps.pop_front()
			if a.wps.is_empty():
				a.st = "road"
	# carro / pessoa à frente
	last_block = null
	a.ghost = a.get("ghost", 0.0) - dt
	var lim := _ahead_limit(c, pos, a.ghost > 0.0, a.get("ign"))
	if a.ghost > 0.0:
		lim = maxf(lim, 3.0)
	vt = minf(vt, lim)
	var blk = last_block
	if lim < 0.6 and blk != null:
		a.blk_t = a.get("blk_t", 0.0) + dt
		# carro parado/abandonado na faixa: ultrapassa pela faixa oposta
		var blk_stuck: bool = not is_agent(blk) or _agent_of(blk).get("blk_t", 0.0) > 1.5 or _agent_of(blk).get("mode", "") == "stop" or blk.get("dead") == true
		if blk == main.player.vehicle and a.blk_t > 1.5 and fmod(a.blk_t, 2.5) < dt:
			main.audio.play("horn", pos, -4.0)
		if a.st == "road" and along > 7.0 and blk_stuck and a.blk_t > 1.2 and blk.linear_velocity.length() < 0.5:
			a.blk_t = 0.0
			a.ovt = 4.0
			a.ign = blk
		# impasse entre carros do trânsito (cruzamento): avança devagar ignorando os outros
		elif a.blk_t > 6.0:
			a.blk_t = 0.0
			a.ghost = 2.5
	else:
		a.blk_t = 0.0
	if a.get("ovt", 0.0) <= 0.0 and a.ghost <= 0.0:
		a.ign = null
	_control(c, carrot, vt, a, dt)

func _choose(a: Dictionary) -> Vector2i:
	var d: Vector2i = a.d
	var opts := []
	for nd in [d, Vector2i(-d.y, d.x), Vector2i(d.y, -d.x)]:
		if _valid(a.n + nd):
			opts.append(nd)
	if a.bus:
		# ônibus: mantém o retângulo das quadras 1..3 (cruzamentos 1..4)
		var keep := []
		for nd in opts:
			var q: Vector2i = a.n + nd
			if q.x >= 1 and q.x <= 4 and q.y >= 1 and q.y <= 4 and (q.x == 1 or q.x == 4 or q.y == 1 or q.y == 4):
				keep.append(nd)
		if keep.has(d):
			return d
		if not keep.is_empty():
			return keep[0]
	if opts.is_empty():
		return -d
	if opts.has(d) and rng.randf() < 0.5:
		return d
	return opts[rng.randi() % opts.size()]

func _begin_turn(a: Dictionary) -> void:
	var d: Vector2i = a.d
	var nd: Vector2i = a.nd if a.nd != Vector2i.ZERO else _choose(a)
	var c := node_pos(a.n)
	var wps := []
	if nd == d:
		wps.append(c + _off(d) + _d3(d) * 10.0)
	elif nd == -d:
		wps.append(c + _off(d) + _d3(d) * 3.0)
		wps.append(c + _off(nd) - _d3(nd) * 2.0)
	else:
		# ônibus/caminhão: curva mais aberta (antes cortavam a esquina e batiam nos prédios)
		var big: bool = a.car.body_size.z > 6.0
		var a0 := c + _off(d) - _d3(d) * (9.0 if big else 7.0)
		var a2 := c + _off(nd) + _d3(nd) * (11.0 if big else 8.0)
		var corner := c + _off(d) + _off(nd)
		for t in [0.35, 0.7, 1.0]:
			var p := a0.lerp(corner, t).lerp(corner.lerp(a2, t), t)
			wps.append(p)
	a.pd = d
	a.d = nd
	a.n = a.n + nd
	a.nd = Vector2i.ZERO
	a.wps = wps
	a.st = "turn"
	if not _valid(a.n):
		a.n = a.n - nd
		a.d = -nd

## limite de velocidade por obstáculo à frente (carros, jogador, pedestres, policiais)
var last_block = null
var _tick := 0
func _ahead_limit(c, pos: Vector3, no_cars := false, ign = null) -> float:
	last_block = null
	var f: Vector3 = c.global_transform.basis.z
	var lim := 99.0
	var reach: float = 16.0 + c.body_size.z * 0.5
	for o in _near(_g_cars, pos):
		if o == c or o == ign or not is_instance_valid(o):
			continue
		if no_cars and is_agent(o):
			continue
		var rel: Vector3 = o.global_position - pos
		var fwd := rel.dot(f)
		if fwd < 0.5 or fwd > reach:
			continue
		var lat := (rel - f * fwd).length()
		if lat < 1.9 + o.body_size.x * 0.3:
			last_block = o
			lim = minf(lim, maxf(0.0, fwd - c.body_size.z * 0.5 - o.body_size.z * 0.5 - 2.5) * 0.8)
	for p in _near(_g_bodies, pos):
		if not is_instance_valid(p):
			continue
		var rel2: Vector3 = p.global_position - pos
		var fwd2 := rel2.dot(f)
		if fwd2 < 0.5 or fwd2 > 12.0:
			continue
		if (rel2 - f * fwd2).length() < 1.8:
			lim = minf(lim, maxf(0.0, fwd2 - c.body_size.z * 0.5 - 1.5) * 0.7)
	return lim

func _control(c, carrot: Vector3, vt: float, a: Dictionary, dt: float) -> void:
	var local: Vector3 = c.global_transform.affine_inverse() * carrot
	var ang := atan2(local.x, local.z)
	var fs: float = c.forward_speed()
	if a.back > 0.0:
		a.back -= dt
		c.throttle = -0.6
		c.brake_in = 0.0
		c.steer_in = -clampf(ang * 1.8, -1.0, 1.0)
		return
	c.steer_in = clampf(ang * 1.8, -1.0, 1.0)
	if fs < vt - 0.4:
		c.throttle = clampf((vt - fs) * 0.25, 0.15, 0.85)
		c.brake_in = 0.0
	else:
		c.throttle = 0.0
		c.brake_in = clampf((fs - vt) * 0.35, 0.0, 1.0) if fs > vt + 0.6 or vt < 0.3 else 0.0
		if vt < 0.3 and fs < 0.6:
			c.brake_in = 1.0
	# travado (quer andar mas não anda): dá ré e tenta de novo; muito tempo longe da vista: reaparece
	if vt > 2.0 and absf(fs) < 0.4:
		a.stuck += dt
		if a.stuck > 3.5:
			a.stuck = 0.0
			a.back = 1.4
			a.unstuck = a.get("unstuck", 0) + 1
			if a.unstuck >= 4 and c.global_position.distance_to(main.player.global_position) > 70.0:
				_respawn(a)
	else:
		a.stuck = maxf(0.0, a.stuck - dt)
		if fs > 3.0:
			a.unstuck = 0

func _respawn(a: Dictionary) -> void:
	var pp: Vector3 = main.player.global_position
	for k in 20:
		var n := Vector2i(rng.randi_range(0, N), rng.randi_range(0, N))
		var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		var d: Vector2i = dirs[rng.randi() % 4]
		if not _valid(n - d):
			continue
		var p := node_pos(n)
		if p.distance_to(pp) < 90.0:
			continue
		var c = a.car
		c.linear_velocity = Vector3.ZERO
		c.angular_velocity = Vector3.ZERO
		var prev: Vector3 = node_pos(n - d)
		c.global_position = prev.lerp(p, 0.5) + _off(d) + Vector3(0, 0.7, 0)
		c.rotation = Vector3(0, atan2(d.x, d.y), 0)
		a.n = n
		a.d = d
		a.st = "road"
		a.wps = []
		a.nd = Vector2i.ZERO
		a.unstuck = 0
		return

# ---------------------------------------------------------------- navegação (polícia)
func nearest_node(p: Vector3) -> Vector2i:
	var i := clampi(roundi(p.x / city.CELL + N * 0.5), 0, N)
	var j := clampi(roundi(p.z / city.CELL + N * 0.5), 0, N)
	return Vector2i(i, j)

## pontos (centros de cruzamento) do carro até perto do alvo; caminho em "L" pela grade
func route(from: Vector3, to: Vector3) -> Array:
	var a := nearest_node(from)
	var b := nearest_node(to)
	var pts := []
	var cur := a
	pts.append(node_pos(cur))
	# anda primeiro no eixo de maior diferença
	var first_x: bool = absf(to.x - from.x) > absf(to.z - from.z)
	for pass_ in 2:
		var on_x := first_x if pass_ == 0 else not first_x
		while (cur.x != b.x if on_x else cur.y != b.y):
			if on_x:
				cur.x += signi(b.x - cur.x)
			else:
				cur.y += signi(b.y - cur.y)
			pts.append(node_pos(cur))
	return pts

## dirige um carro (polícia) até 'goal' pelas ruas; estado guardado em 'st' (Dictionary do chamador)
func chase(c, goal: Vector3, lead_goal: Vector3, st: Dictionary, dt: float, vmax := 26.0) -> void:
	var pos: Vector3 = c.global_position
	st.t = st.get("t", 0.0) - dt
	var d_goal := Vector2(goal.x - pos.x, goal.z - pos.z).length()
	var target := lead_goal
	# (Lote 38) perto, mas com prédio/muro no meio: continua pela rota das ruas em vez de ir reto
	# para a parede (antes batia, travava e era reposicionada = "sumia")
	st.lt = st.get("lt", 0.0) - dt
	if st.lt <= 0.0:
		st.lt = 0.30
		var qa := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.9, 0), goal + Vector3(0, 0.9, 0), 1)
		qa.exclude = [c.get_rid()]
		var ra: Dictionary = c.get_world_3d().direct_space_state.intersect_ray(qa)
		st.los = ra.is_empty() or not (ra.collider is StaticBody3D)
	if d_goal > 34.0 or (not st.get("los", true) and d_goal > 9.0):
		if st.t <= 0.0 or not st.has("pts"):
			st.t = 1.8
			# a rota começa no cruzamento À FRENTE da viatura (senão ela volta e fica rodando)
			# (Lote 40) ...mas se o alvo ficou para TRÁS e ela está devagar, a rota sai daqui e ela
			# faz o retorno (antes seguia em frente e dava a volta no quarteirão = "fugia" do jogador)
			var gl: Vector3 = c.global_transform.affine_inverse() * goal
			var fwd_d := 22.0 if (gl.z > -10.0 or absf(c.forward_speed()) > 12.0) else 0.0
			var ahead: Vector3 = pos + c.global_transform.basis.z * fwd_d
			st.uturn = fwd_d == 0.0
			# GPS completo (grade + ruas extras + pontes + vila); antes só a grade = não seguia até a ilha
			var rp: PackedVector3Array = main.route_path(ahead, goal) if main.has_method("route_path") else PackedVector3Array()
			st.pts = Array(rp) if rp.size() > 1 else route(ahead, goal)
			while st.pts.size() > 1:
				var lp: Vector3 = c.global_transform.affine_inverse() * st.pts[0]
				var dd0 := Vector2(st.pts[0].x - pos.x, st.pts[0].z - pos.z).length()
				# só descarta o ponto que já ficou para trás (antes descartava também o cruzamento a
				# menos de 10 m À FRENTE — justamente onde ela tinha que virar para a sua rua)
				if (lp.z < 1.0 and dd0 < 30.0 and not st.uturn) or dd0 < 3.5:
					st.pts.pop_front()
				else:
					break
		var pts: Array = st.pts
		if pts.size() > 0:
			target = pts[0]
			var lt0: Vector3 = c.global_transform.affine_inverse() * target
			if Vector2(target.x - pos.x, target.z - pos.z).length() < 7.0 or (lt0.z < -1.0 and Vector2(lt0.x, lt0.z).length() < 14.0 and not st.get("uturn", false)):
				if pts.size() > 1:
					pts.pop_front()
					target = pts[0]
				else:
					target = lead_goal       # chegou no último cruzamento: vai direto (antes ficava rodando nele)
			# (Lote 40) freia ANTES da curva: velocidade de entrada pela distância até o cruzamento
			if pts.size() > 1 and target != lead_goal:
				var a1 := Vector2(target.x - pos.x, target.z - pos.z)
				var a2 := Vector2(pts[1].x - target.x, pts[1].z - target.z)
				if a1.length() > 0.5 and a2.length() > 0.5:
					var tang := absf(a1.angle_to(a2))
					if tang > 0.45:
						var vc := lerpf(13.0, 7.0, clampf(tang / (PI * 0.5), 0.0, 1.0))
						st.vcap = sqrt(vc * vc + 2.0 * 7.5 * maxf(0.0, a1.length() - 8.0))
					else:
						st.vcap = 99.0
			else:
				st.vcap = 99.0
			if target != lead_goal:
				# anda na FAIXA da direita, não no eixo da rua: no eixo ficam os pilares do trem elevado
				# e da via expressa (a viatura batia neles, manobrava para sempre e "sumia")
				var dv := Vector2(target.x - pos.x, target.z - pos.z)
				var ax := Vector2(signf(dv.x), 0) if absf(dv.x) > absf(dv.y) else Vector2(0, signf(dv.y))
				target += Vector3(-ax.y * 3.0, 0, ax.x * 3.0)
	var local: Vector3 = c.global_transform.affine_inverse() * target
	var ang := atan2(local.x, local.z)
	var fs: float = c.forward_speed()
	if st.get("back", 0.0) > 0.0:
		st.back -= dt
		c.throttle = -0.8
		c.brake_in = 0.0
		c.steer_in = -clampf(ang * 2.0, -1, 1)
		return
	c.steer_in = clampf(ang * 2.0, -1.0, 1.0)
	var turn_slow := clampf(1.0 - absf(ang) * 0.7, 0.35, 1.0)
	var vt := minf(vmax * turn_slow, float(st.get("vcap", 99.0)) if d_goal > 34.0 else 99.0)
	# retorno: alvo bem atrás e devagar → vira tudo (o lado mais livre é escolhido pela antena)
	if local.z < -2.0 and d_goal >= 14.0 and absf(fs) < 9.0:
		c.steer_in = 1.0 if local.x >= 0.0 else -1.0
		vt = minf(vt, 6.0)
	# antena da frente: parede/poste/carro parado no caminho → vira para o lado livre e freia
	st.wt = st.get("wt", 0.0) - dt
	if st.wt <= 0.0:
		st.wt = 0.22
		st.av = 0.0
		var ss: PhysicsDirectSpaceState3D = c.get_world_3d().direct_space_state
		var fwd: Vector3 = c.global_transform.basis.z
		var look := clampf(5.0 + absf(fs) * 0.7, 5.0, 22.0)
		var half: float = c.body_size.z * 0.5 if "body_size" in c else 2.2
		var o: Vector3 = pos + Vector3(0, 0.7, 0) + fwd * half
		var hits := []
		for a in [0.0, 0.38, -0.38]:
			var q := PhysicsRayQueryParameters3D.create(o, o + fwd.rotated(Vector3.UP, a) * look, 1)
			q.exclude = [c.get_rid()]
			var r := ss.intersect_ray(q)
			hits.append(o.distance_to(r.position) if not r.is_empty() and r.collider != main.player and r.collider != main.player.vehicle else 99.0)
		if hits[0] < look:
			# livre à esquerda (ângulo +) ou à direita (−)? o lado mais aberto ganha
			st.av = 0.9 if hits[1] > hits[2] else -0.9
			st.avd = hits[0]
		elif hits[1] < look * 0.6:
			st.av = -0.45
			st.avd = hits[1]
		elif hits[2] < look * 0.6:
			st.av = 0.45
			st.avd = hits[2]
	if st.get("av", 0.0) != 0.0 and d_goal > 7.0:
		c.steer_in = clampf(c.steer_in * 0.35 + st.av, -1.0, 1.0)
		vt = minf(vt, maxf(4.0, float(st.get("avd", 10.0)) * 0.9))
	if local.z < -3.0 and d_goal < 14.0:
		# alvo atrás: ré manobrando
		c.throttle = -0.7
		c.steer_in = -c.steer_in
		c.brake_in = 0.0
		return
	if fs > vt + 2.0:
		c.throttle = 0.0
		c.brake_in = clampf((fs - vt) / 8.0, 0.3, 1.0)       # freia de verdade antes da curva
		return
	c.brake_in = 0.0
	c.throttle = 1.0 if fs < vt else 0.2
	c.brake_in = 0.6 if fs > vt + 4.0 else 0.0
	if absf(fs) < 0.6 and c.throttle > 0.5:
		st.stuck = st.get("stuck", 0.0) + dt
		if st.stuck > 1.6:
			st.stuck = 0.0
			st.back = 1.2
	else:
		st.stuck = 0.0

func _agent_of(car) -> Dictionary:
	for a in agents:
		if a.car == car:
			return a
	return {}

func _in_view(p: Vector3) -> bool:
	var cam: Camera3D = main.cam
	return not cam.is_position_behind(p) and p.distance_to(cam.global_position) < 120.0

## arma apontada para o motorista: 50% acelera para atropelar, 50% para e sai com as mãos para cima
## reação a uma batida do jogador: "chase" persegue, "flee" foge com o carro
func crash_mode(car, md: String, t: float) -> bool:
	var a := _agent_of(car)
	if a.is_empty() or a.bus:
		return false
	if md == "run" and a.get("mode", "") != "run":
		a.vlim0 = a.vlim
	a.mode = md
	a.mode_t = t
	a.eng0 = car.max_engine
	car.max_engine *= 1.35
	return true

func aim_reaction(car) -> String:
	var a := _agent_of(car)
	if a.is_empty() or a.get("reacted", false) or a.bus:
		return ""
	a.reacted = true
	if rng.randf() < 0.5:
		a.mode = "ram"
		a.mode_t = 3.5
		main.audio.play("horn", car.global_position, 2.0)
		return "ram"
	a.mode = "stop"
	return "stop"
