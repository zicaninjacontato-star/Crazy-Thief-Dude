extends RefCounted
## Efeitos: sangue (jato de partículas, poça no chão, rastro de membro arrancado), faíscas de batida.

const M := preload("res://scripts/mats.gd")
const MCPU := preload("res://scripts/meshcpu.gd")

static var blood_on := true   # configuração "Sangue"
static var _blood_mat: StandardMaterial3D
static var _pool_mesh: CylinderMesh

## tudo o que é temporário entra no grupo "tmp" (o main apaga tudo ao reiniciar o mundo)
## e os efeitos que duram muito (poças, marcas, destroços) têm um limite: o mais antigo sai.
static var _caps := {}
static var _meshes := {}
static var _mats := {}

static func tmp(n: Node) -> void:
	n.add_to_group("tmp")

static func _capped(kind: String, n: Node, maxn: int) -> void:
	tmp(n)
	if not _caps.has(kind):
		_caps[kind] = []
	var arr: Array = _caps[kind]
	arr.append(n)
	while arr.size() > maxn:
		var old = arr.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	if arr.size() > 4 and not is_instance_valid(arr[0]):
		_caps[kind] = arr.filter(func(x): return is_instance_valid(x))

static func _sphere(r: float, seg := 6, rings := 3) -> SphereMesh:
	var k := "s%f_%d" % [r, seg]
	if not _meshes.has(k):
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = seg
		s.rings = rings
		_meshes[k] = s
	return _meshes[k]

static func _boxm(sz: Vector3) -> BoxMesh:
	var k := "b%s" % [sz]
	if not _meshes.has(k):
		var b := BoxMesh.new()
		b.size = sz
		_meshes[k] = b
	return _meshes[k]

static func blood_mat() -> StandardMaterial3D:
	if _blood_mat == null:
		_blood_mat = StandardMaterial3D.new()
		_blood_mat.albedo_color = Color(0.42, 0.02, 0.02)
		_blood_mat.roughness = 0.25
		_blood_mat.metallic_specular = 0.7
	return _blood_mat

static func blood_burst(world: Node, pos: Vector3, dir: Vector3, amount := 20) -> void:
	if not blood_on:
		return
	# (Lote 55) sangue no mar: mancha vermelha boiando que atrai tubarões
	if world.is_inside_tree():
		var mn = world.get_tree().current_scene
		if mn and mn.has_method("blood_water"):
			mn.blood_water(pos, float(amount))
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = amount
	p.lifetime = 1.1
	p.explosiveness = 0.95
	p.mesh = _sphere(0.035)
	p.material_override = blood_mat()
	p.direction = (dir + Vector3(0, 0.8, 0)).normalized()
	p.spread = 45.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	world.add_child(p)
	tmp(p)
	p.global_position = pos
	p.emitting = true
	p.get_tree().create_timer(2.0).timeout.connect(p.queue_free)
	# respingos no chão para onde o jorro foi
	var hd := Vector3(dir.x, 0, dir.z)
	var nsp := clampi(amount / 8, 1, 4)
	var tw := p.get_tree().create_timer(0.3)
	tw.timeout.connect(func():
		if not is_instance_valid(world):
			return
		for i in nsp:
			var at: Vector3 = pos + hd.normalized() * randf_range(0.3, 1.6) + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5))
			var sm := splat(world, at, randf_range(0.35, 0.8))
			if sm:
				_capped("splat", sm, 40)
				sm.get_tree().create_timer(45.0).timeout.connect(sm.queue_free))

## manchas de sangue com textura (poça com bordas irregulares, gotas em volta e respingos em raio)
## em vez do disco vermelho. 4 variações geradas uma vez.
static var _splats: Array = []
static var _splat_mats: Array = []
static var _plane: PlaneMesh
## as 4 texturas são ~2 milhões de contas em GDScript (~1,8 s no PC, mais no celular): antes eram
## geradas no 1º sangue do jogo (engasgo no meio da perseguição) — agora numa thread durante o
## carregamento (prewarm); se o sangue vier antes, espera só o que falta
static var _splat_task := -1
static var _splat_imgs: Array = []
static func prewarm() -> void:
	if _splat_task == -1 and _splats.is_empty():
		_splat_task = WorkerThreadPool.add_task(Callable(load("res://scripts/fx.gd"), "_splat_job"))

static func _splat_job() -> void:
	_splat_imgs = _splat_images()

static func _make_splats() -> void:
	var imgs: Array
	if _splat_task != -1:
		WorkerThreadPool.wait_for_task_completion(_splat_task)
		_splat_task = -2
		imgs = _splat_imgs
	if imgs.is_empty():
		imgs = _splat_images()
	for img in imgs:
		var tex := ImageTexture.create_from_image(img)
		_splats.append(tex)
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.12
		m.metallic_specular = 0.8
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_splat_mats.append(m)
	_plane = PlaneMesh.new()
	_plane.size = Vector2(1, 1)

static func _splat_images() -> Array:
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for v in 4:
		var S := 128
		var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
		var blobs := []
		var nb := 5 + v * 2
		for i in nb:
			var r: float = rng.randf_range(10.0, 26.0) * (1.0 if i < 4 else 0.6)
			var a := rng.randf() * TAU
			var d: float = rng.randf_range(0.0, 18.0) * (0.4 if i < 3 else 1.0)
			blobs.append([Vector2(64, 64) + Vector2(cos(a), sin(a)) * d, r])
		# respingos: gotas e riscos que saem do centro numa direção principal
		var drops := []
		var main_a := rng.randf() * TAU
		for i in 26:
			var a2: float = main_a + rng.randf_range(-1.1, 1.1) if i < 18 else rng.randf() * TAU
			var d2: float = rng.randf_range(30.0, 58.0)
			drops.append([Vector2(64, 64) + Vector2(cos(a2), sin(a2)) * d2, rng.randf_range(1.2, 3.6), a2])
		for y in S:
			for x in S:
				var p := Vector2(x, y)
				var f := 0.0
				for bl in blobs:
					var q: float = 1.0 - p.distance_to(bl[0]) / bl[1]
					f = maxf(f, q)
				# borda ondulada
				var ang := atan2(y - 64.0, x - 64.0)
				f += sin(ang * 7.0 + v) * 0.05 + sin(ang * 13.0 + v * 2.0) * 0.03
				var al := clampf(f * 6.0, 0.0, 1.0)
				for dp in drops:
					var dv: Vector2 = p - dp[0]
					# risco alongado na direção do respingo
					var dirv := Vector2(cos(dp[2]), sin(dp[2]))
					var along := dv.dot(dirv)
					var side := dv.dot(Vector2(-dirv.y, dirv.x))
					var e: float = (along * along) / (dp[1] * dp[1] * 4.0) + (side * side) / (dp[1] * dp[1])
					if e < 1.0:
						al = maxf(al, clampf((1.0 - e) * 3.0, 0.0, 1.0))
				var dark := clampf(f * 1.4, 0.0, 1.0)
				var c := Color(0.36, 0.015, 0.02).lerp(Color(0.2, 0.0, 0.01), dark)
				if x < 3 or y < 3 or x > S - 4 or y > S - 4:
					al = 0.0          # borda transparente: projetada na lataria a textura não "estica" para fora
				img.set_pixel(x, y, Color(c.r, c.g, c.b, al * 0.95))
		img.generate_mipmaps()
		out.append(img)
	return out

static func _ground_y(world: Node, pos: Vector3) -> float:
	var w3 = world.get_world_3d() if world is Node3D else null
	if w3 == null:
		return 0.16 if absf(pos.y - 0.15) < 0.4 else 0.01
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.8, 0), pos + Vector3(0, -6.0, 0), 1)
	var r: Dictionary = w3.direct_space_state.intersect_ray(q)
	if r.is_empty() or not (r.collider is StaticBody3D):
		return 0.16 if absf(pos.y - 0.15) < 0.4 else 0.01
	return r.position.y

static func splat(world: Node, pos: Vector3, size: float, grow := 0.0) -> MeshInstance3D:
	if not blood_on:
		return null
	if _splats.is_empty():
		_make_splats()
	var mi := MeshInstance3D.new()
	mi.mesh = _plane
	mi.material_override = _splat_mats[randi() % _splat_mats.size()]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 60.0
	world.add_child(mi)
	tmp(mi)
	mi.global_position = Vector3(pos.x, _ground_y(world, pos) + 0.012 + randf() * 0.004, pos.z)
	mi.rotation.y = randf() * TAU
	if grow > 0.0:
		mi.scale = Vector3.ONE * size * 0.25
		var tw := mi.create_tween()
		tw.tween_property(mi, "scale", Vector3.ONE * size, grow).set_ease(Tween.EASE_OUT)
	else:
		mi.scale = Vector3.ONE * size
	return mi

static func blood_pool(world: Node, pos: Vector3) -> void:
	var mi := splat(world, pos, randf_range(1.9, 2.6), 6.0)
	if mi == null:
		return
	_capped("pool", mi, 30)
	mi.get_tree().create_timer(60.0).timeout.connect(mi.queue_free)

## sangue no veículo onde a pessoa foi atingida: a mancha é "projetada" nos triângulos da própria
## lataria (malha nova que segue a curva do capô/para-choque/porta, filha da peça: abre e cai junto)
static var _clamp_mats: Array = []
static func car_blood(car: Node3D, pos: Vector3, spd: float) -> void:
	if not blood_on or car.get("body_size") == null:
		return
	if _splats.is_empty():
		_make_splats()
	if _clamp_mats.is_empty():
		for m in _splat_mats:
			var m2: StandardMaterial3D = m.duplicate()
			m2.texture_repeat = false
			_clamp_mats.append(m2)
	var inv := car.global_transform.affine_inverse()
	var lp: Vector3 = inv * pos
	var meshes: Array = []
	_body_meshes(car, inv, car, meshes)
	if meshes.is_empty():
		return
	var out := Vector3(lp.x, 0.0, lp.z)
	if out.length() < 0.1:
		out = Vector3(0, 0, 1)
	out = out.normalized()
	var hit = _ray_meshes(meshes, lp + out * 4.0, -out)
	if hit == null:
		return
	var sz := clampf(0.45 + spd * 0.035, 0.45, 1.3)
	_conform(meshes, hit[0], hit[1], sz, _clamp_mats[randi() % _clamp_mats.size()], randf() * TAU, car)
	# batida forte de frente: respinga também no capô / para-brisa (raio de cima)
	if spd > 12.0:
		var hs: Vector3 = car.body_size * 0.5
		var top := Vector3(clampf(lp.x, -hs.x * 0.5, hs.x * 0.5), hs.y * 3.0, signf(lp.z) * hs.z * 0.55)
		var h2 = _ray_meshes(meshes, top, Vector3.DOWN)
		if h2 != null:
			_conform(meshes, h2[0], h2[1], sz * 0.8, _clamp_mats[randi() % _clamp_mats.size()], randf() * TAU, car)

## malhas visíveis da lataria (sem rodas/LOD/vidro de farol), com triângulos no espaço do carro
static func _body_meshes(n: Node, inv: Transform3D, car: Node3D, out: Array) -> void:
	for ch in n.get_children():
		if ch is VehicleWheel3D or ch.has_method("ragdoll") or ch is CPUParticles3D or ch is GPUParticles3D:
			continue          # rodas giram; motorista; efeitos
		var nm: String = ch.name.to_lower()
		if nm.contains("wheel") or nm.contains("roda") or nm.contains("lod") or nm == "mid":
			continue
		if ch is MeshInstance3D:
			var mi: MeshInstance3D = ch
			if mi.mesh != null and mi.is_visible_in_tree() and not (mi.material_override in _clamp_mats) and not (mi.material_override in _splat_mats):
				var f: PackedVector3Array = MCPU.faces(mi.mesh)
				if f.size() > 0 and f.size() <= 60000:
					var xf: Transform3D = inv * mi.global_transform
					var fc := PackedVector3Array()
					fc.resize(f.size())
					for i in f.size():
						fc[i] = xf * f[i]
					out.append([mi, xf, fc])
		if ch is Node3D:
			_body_meshes(ch, inv, car, out)

## raio contra as malhas (espaço do carro): [ponto, normal para fora] do mais próximo
static func _ray_meshes(meshes: Array, ro: Vector3, rd: Vector3):
	var best := 1e9
	var res = null
	for m in meshes:
		var fc: PackedVector3Array = m[2]
		for i in range(0, fc.size(), 3):
			var h = Geometry3D.ray_intersects_triangle(ro, rd, fc[i], fc[i + 1], fc[i + 2])
			if h != null:
				var d: float = (h - ro).length()
				if d < best:
					best = d
					var nn: Vector3 = (fc[i + 1] - fc[i]).cross(fc[i + 2] - fc[i]).normalized()
					if nn.dot(rd) > 0.0:
						nn = -nn
					res = [h, nn]
	return res

## monta a mancha sobre os triângulos perto do ponto (UV pela projeção no plano da mancha)
## peças que se mexem sozinhas (a mancha precisa ir junto); o resto da lataria é uma peça só
const _MOVING := ["porta", "porta_p", "portamalas", "capo", "pc_d", "pc_t"]
static func _anchor(n: Node, car: Node3D) -> Node3D:
	var a: Node = n
	while a != null and a != car:
		if String(a.name) in _MOVING:
			return a
		a = a.get_parent()
	return car.get("model_root") if car.get("model_root") != null else car

## monta a mancha sobre os triângulos perto do ponto (UV pela projeção no plano da mancha).
## Otimização: 1 malha por peça móvel + 1 para o resto (antes 1 por malha tocada = até ~14 draw calls)
static func _conform(meshes: Array, c: Vector3, n: Vector3, sz: float, mat: Material, ang: float, car: Node3D) -> void:
	var u := n.cross(Vector3.UP)
	if u.length() < 0.2:
		u = n.cross(Vector3.RIGHT)
	u = u.normalized().rotated(n, ang)
	var v := n.cross(u).normalized()
	var r := sz * 0.75
	var groups := {}       # âncora → [SurfaceTool, carro→âncora, contagem]
	for m in meshes:
		var fc: PackedVector3Array = m[2]
		var anc: Node3D = _anchor(m[0], car)
		var g: Array = groups.get(anc, [])
		if g.is_empty():
			var st0 := SurfaceTool.new()
			st0.begin(Mesh.PRIMITIVE_TRIANGLES)
			g = [st0, anc.global_transform.affine_inverse() * car.global_transform, 0]
			groups[anc] = g
		var st: SurfaceTool = g[0]
		var xa: Transform3D = g[1]
		for i in range(0, fc.size(), 3):
			var a: Vector3 = fc[i]
			var b: Vector3 = fc[i + 1]
			var d: Vector3 = fc[i + 2]
			var tn: Vector3 = (b - a).cross(d - a)
			if tn.length() < 1e-7:
				continue
			tn = tn.normalized()
			var facing := tn.dot(n)
			if absf(facing) < 0.25:
				continue
			var near := a.distance_to(c) < r or b.distance_to(c) < r or d.distance_to(c) < r
			if not near:
				var cen := (a + b + d) / 3.0
				if cen.distance_to(c) > r + 0.6:
					continue
				near = Geometry3D.ray_intersects_triangle(c + n * 0.3, -n, a, b, d) != null
			if not near:
				continue
			var off := tn * (0.012 if facing > 0.0 else -0.012)
			for vtx in [a, b, d]:
				var q: Vector3 = vtx - c
				st.set_uv(Vector2(q.dot(u) / sz + 0.5, q.dot(v) / sz + 0.5))
				st.set_normal(xa.basis * (tn * signf(facing)))
				st.add_vertex(xa * (vtx + off))
			g[2] = int(g[2]) + 1
	for anc in groups:
		var g2: Array = groups[anc]
		if int(g2[2]) == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = MCPU.commit(g2[0])
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(anc as Node3D).add_child(mi)
		_capped("carblood", mi, 30)

## respingo de sangue numa parede/chão atrás de quem foi atingido (tiro que atravessa, corpo que bate)
static func wall_splat(world: Node3D, from: Vector3, dir: Vector3, dist: float, exclude: Array = [], size := 0.9) -> void:
	if not blood_on or dir.length() < 0.01:
		return
	if _splats.is_empty():
		_make_splats()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * dist, 1)
	q.exclude = exclude
	var r: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty() or not (r.collider is StaticBody3D):
		return
	var nrm: Vector3 = r.normal
	var mi := MeshInstance3D.new()
	mi.mesh = _plane
	mi.material_override = _splat_mats[randi() % _splat_mats.size()]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 60.0
	world.add_child(mi)
	_capped("wallblood", mi, 24)
	var side := nrm.cross(Vector3.UP)
	if side.length() < 0.2:
		side = nrm.cross(Vector3.RIGHT)
	side = side.normalized()
	var fwd := side.cross(nrm).normalized()
	mi.global_transform = Transform3D(Basis(side, nrm, fwd), r.position + nrm * 0.015)
	mi.rotate_object_local(Vector3.UP, randf() * TAU)
	mi.scale = Vector3(size, 1, size) * randf_range(0.8, 1.2)
	# escorre um pouco na parede (risco mais comprido para baixo)
	if absf(nrm.y) < 0.4:
		var d2 := MeshInstance3D.new()
		d2.mesh = _plane
		d2.material_override = mi.material_override
		d2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(d2)
		_capped("wallblood", d2, 24)
		d2.global_transform = Transform3D(Basis(side, nrm, -Vector3.UP.slide(nrm).normalized()), r.position + nrm * 0.016 + Vector3(0, -size * 0.45, 0))
		d2.scale = Vector3(size * 0.3, 1, size * 0.9)

## pequenas gotas saindo de um membro arrancado durante 2 s
static func blood_trail(rb: Node3D) -> void:
	if not blood_on:
		return
	var p := CPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.7
	p.mesh = _sphere(0.025)
	p.material_override = blood_mat()
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0, -12, 0)
	rb.add_child(p)
	p.emitting = true
	p.get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(p): p.emitting = false)

static func sparks(world: Node, pos: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 18
	p.lifetime = 0.5
	p.explosiveness = 1.0
	p.mesh = _boxm(Vector3(0.03, 0.03, 0.12))
	p.material_override = M.emissive(Color(1.0, 0.7, 0.25), 4.0)
	p.spread = 90.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 8.0
	p.gravity = Vector3(0, -15, 0)
	world.add_child(p)
	tmp(p)
	p.global_position = pos
	p.emitting = true
	p.get_tree().create_timer(1.0).timeout.connect(p.queue_free)

# ---------------------------------------------------------------- fumaça, fogo, explosão, destroços
static var _puff: SphereMesh
static func _puff_mesh() -> SphereMesh:
	if _puff == null:
		_puff = SphereMesh.new()
		_puff.radius = 0.5
		_puff.height = 1.0
		_puff.radial_segments = 8
		_puff.rings = 4
	return _puff

static func _smoke_mat(c: Color) -> StandardMaterial3D:
	var key := "sm" + c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	_mats[key] = m
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	return m

static var _fade_g: Gradient
static func _fade() -> Gradient:
	if _fade_g:
		return _fade_g
	var g := Gradient.new()
	_fade_g = g
	g.set_color(0, Color(1, 1, 1, 0.75))
	g.set_color(1, Color(1, 1, 1, 0.0))
	return g

## fumaça contínua (carro danificado); devolve o emissor (filho de 'parent')
static func smoke_emitter(parent: Node3D, local: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 14
	p.lifetime = 2.2
	p.mesh = _puff_mesh()
	p.material_override = _smoke_mat(Color(0.25, 0.25, 0.27))
	p.direction = Vector3.UP
	p.spread = 15.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.2
	p.color_ramp = _fade()
	p.local_coords = false
	p.position = local
	parent.add_child(p)
	return p

## fumaça de pneu (freada/derrapagem): clara, baixa, espalha para trás; ligada/desligada por 'emitting'
static func tire_smoke_emitter(parent: Node3D, local: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 16
	p.lifetime = 1.4
	p.mesh = _puff_mesh()
	p.material_override = _smoke_mat(Color(0.86, 0.86, 0.86))
	p.direction = Vector3(0, 0.4, -1)
	p.spread = 35.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.6
	p.gravity = Vector3(0, 0.35, 0)
	p.damping_min = 0.8
	p.damping_max = 1.5
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	p.color_ramp = _fade()
	p.local_coords = false
	p.emitting = false
	p.position = local
	parent.add_child(p)
	return p

static func fire_emitter(parent: Node3D, local: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 22
	p.lifetime = 0.8
	p.mesh = _puff_mesh()
	p.material_override = emissive_alpha(Color(1.0, 0.45, 0.08), 3.0)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, 1.5, 0)
	p.scale_amount_min = 0.3
	p.scale_amount_max = 0.9
	p.color_ramp = _fade()
	p.local_coords = false
	p.position = local
	parent.add_child(p)
	smoke_emitter(p, Vector3(0, 0.8, 0))
	return p

static func emissive_alpha(c: Color, e: float) -> StandardMaterial3D:
	var key := "ea%s%f" % [c.to_html(), e]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	_mats[key] = m
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	return m

## bola de fogo + fumaça + clarão + destroços + marca no chão (só visual; o dano é do main)
static func explosion(world: Node, pos: Vector3, size := 1.0) -> void:
	var f := CPUParticles3D.new()
	f.one_shot = true
	f.explosiveness = 0.95
	f.amount = 26
	f.lifetime = 0.9
	f.mesh = _puff_mesh()
	f.material_override = emissive_alpha(Color(1.0, 0.55, 0.12), 5.0)
	f.spread = 180.0
	f.initial_velocity_min = 3.0 * size
	f.initial_velocity_max = 8.0 * size
	f.damping_min = 6.0
	f.damping_max = 9.0
	f.gravity = Vector3(0, 3, 0)
	f.scale_amount_min = 1.2 * size
	f.scale_amount_max = 3.2 * size
	f.color_ramp = _fade()
	world.add_child(f)
	tmp(f)
	f.global_position = pos
	f.emitting = true
	f.get_tree().create_timer(1.5).timeout.connect(f.queue_free)
	var s := CPUParticles3D.new()
	s.one_shot = true
	s.explosiveness = 0.7
	s.amount = 20
	s.lifetime = 3.5
	s.mesh = _puff_mesh()
	s.material_override = _smoke_mat(Color(0.14, 0.13, 0.13))
	s.spread = 60.0
	s.direction = Vector3.UP
	s.initial_velocity_min = 2.0
	s.initial_velocity_max = 5.0 * size
	s.damping_min = 1.5
	s.damping_max = 2.5
	s.gravity = Vector3(0, 1.2, 0)
	s.scale_amount_min = 1.5 * size
	s.scale_amount_max = 4.0 * size
	s.color_ramp = _fade()
	world.add_child(s)
	tmp(s)
	s.global_position = pos + Vector3(0, 0.6, 0)
	s.emitting = true
	s.get_tree().create_timer(4.5).timeout.connect(s.queue_free)
	# clarão (luz real por 0,35 s)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.25)
	l.light_energy = 8.0
	l.omni_range = 18.0 * size
	world.add_child(l)
	tmp(l)
	l.global_position = pos + Vector3(0, 1.5, 0)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.45)
	tw.tween_callback(l.queue_free)
	sparks(world, pos + Vector3(0, 0.5, 0))
	for k in int(6 * size):
		debris(world, pos + Vector3(randf_range(-0.6, 0.6), 0.8, randf_range(-0.6, 0.6)), Color(0.08, 0.08, 0.08), Vector3(randf_range(-7, 7), randf_range(6, 12), randf_range(-7, 7)) * size)
	# marca de queimado
	var mk := MeshInstance3D.new()
	if not _meshes.has("scorch"):
		var cm := CylinderMesh.new()
		cm.top_radius = 2.2
		cm.bottom_radius = 2.2
		cm.height = 0.01
		cm.radial_segments = 16
		_meshes["scorch"] = cm
	mk.mesh = _meshes["scorch"]
	mk.scale = Vector3(size, 1.0, size)
	mk.material_override = _scorch()
	mk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mk)
	_capped("scorch", mk, 20)
	mk.global_position = Vector3(pos.x, 0.17 if absf(pos.y) < 2.0 else pos.y, pos.z)
	mk.get_tree().create_timer(60.0).timeout.connect(mk.queue_free)

static var _sc: StandardMaterial3D
static func _scorch() -> StandardMaterial3D:
	if _sc == null:
		_sc = StandardMaterial3D.new()
		_sc.albedo_color = Color(0.02, 0.02, 0.02, 0.75)
		_sc.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_sc.roughness = 1.0
	return _sc

## pedaço que voa (corpo rígido, some em 20 s)
static func debris(world: Node, pos: Vector3, col: Color, vel: Vector3, size := Vector3(0.35, 0.12, 0.5)) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.collision_layer = 4
	rb.collision_mask = 1
	rb.mass = 6.0
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	cs.shape = bx
	rb.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = _boxm(size)
	mi.material_override = M.plain(col, 0.6)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rb.add_child(mi)
	world.add_child(rb)
	_capped("debris", rb, 36)
	rb.global_position = pos
	rb.linear_velocity = vel
	rb.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	rb.get_tree().create_timer(14.0).timeout.connect(rb.queue_free)
	return rb

## respingo de água
static func splash(world: Node, pos: Vector3, size := 1.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 24
	p.lifetime = 1.0
	p.mesh = _puff_mesh()
	p.material_override = _smoke_mat(Color(0.85, 0.92, 1.0))
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 3.0 * size
	p.initial_velocity_max = 7.0 * size
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.2 * size
	p.scale_amount_max = 0.6 * size
	p.color_ramp = _fade()
	world.add_child(p)
	tmp(p)
	p.global_position = pos
	p.emitting = true
	p.get_tree().create_timer(1.6).timeout.connect(p.queue_free)


## apaga fogo e fumaça de um veículo (caiu na água)
static func extinguish(node: Node) -> void:
	for p in node.find_children("*", "CPUParticles3D", true, false):
		p.emitting = false
	for p in node.find_children("*", "GPUParticles3D", true, false):
		p.emitting = false

## marca de bala: furo escuro com borda clara, preso ao que foi atingido (carro leva junto)
static var _hole_mesh: QuadMesh
static var _hole_mat: StandardMaterial3D
static var _wound_mat: StandardMaterial3D
static func bullet_hole(world: Node, pos: Vector3, normal: Vector3, parent: Node3D = null, size := 0.11) -> void:
	if _hole_mesh == null:
		_hole_mesh = QuadMesh.new()
		_hole_mesh.size = Vector2(1, 1)
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var d := Vector2(x - 15.5, y - 15.5).length() / 16.0
				var a := 0.0
				var c := Color(0.03, 0.03, 0.03)
				if d < 0.35:
					a = 1.0
				elif d < 0.75:
					a = 0.75 * (1.0 - (d - 0.35) / 0.4)
					c = Color(0.25, 0.23, 0.2)
				img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
		_hole_mat = StandardMaterial3D.new()
		_hole_mat.albedo_texture = ImageTexture.create_from_image(img)
		_hole_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hole_mat.roughness = 1.0
	var n := MeshInstance3D.new()
	n.mesh = _hole_mesh
	n.material_override = _hole_mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.scale = Vector3.ONE * size
	n.visibility_range_end = 45.0
	var nn := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	var up := Vector3.UP if absf(nn.y) < 0.95 else Vector3.RIGHT
	var xf := Transform3D(Basis.looking_at(-nn, up), pos + nn * 0.012)
	if parent and is_instance_valid(parent):
		parent.add_child(n)
		n.global_transform = xf
		n.scale = Vector3.ONE * size
	else:
		world.add_child(n)
		n.global_transform = xf
		n.scale = Vector3.ONE * size
	_capped("hole", n, 70)

## ferimento visível (mancha de sangue) colado na parte do corpo atingida
static func wound(part: Node3D, world_pos: Vector3, normal: Vector3, size := 0.09) -> void:
	if not blood_on or part == null or not is_instance_valid(part):
		return
	if _wound_mat == null:
		_wound_mat = StandardMaterial3D.new()
		_wound_mat.albedo_color = Color(0.38, 0.02, 0.02)
		_wound_mat.roughness = 0.35
	var n := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 0.35
	sm.radial_segments = 8
	sm.rings = 4
	n.mesh = sm
	n.material_override = _wound_mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.add_child(n)
	var nn := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	var up := Vector3.UP if absf(nn.y) < 0.95 else Vector3.RIGHT
	n.global_transform = Transform3D(Basis.looking_at(-nn, up).scaled(Vector3(size, size, size * 0.5)), world_pos)
	n.add_to_group("wound")
