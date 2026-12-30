extends Node3D
static var prof_on := false
static var prof_us := 0
## Cachorros da cidade: com dono (coleira presa na mão de um pedestre) e de rua (andam pelas calçadas,
## param para cheirar, sentam). Latem para o jogador que chega perto ou corre, fogem de tiros e
## explosões (com dono: a coleira solta e o cachorro vira de rua). Não são alvo (não levam dano).
## Sorteio próprio (`_rng`): não muda o mapa nem a população.
const M := preload("res://scripts/mats.gd")

var main: Node
var dogs: Array = []         # Dictionary por cachorro
var _rng := RandomNumberGenerator.new()
const BREEDS := [
	# [corpo, detalhe, tamanho]
	[Color(0.72, 0.5, 0.26), Color(0.9, 0.78, 0.6), 1.0],      # caramelo
	[Color(0.1, 0.09, 0.08), Color(0.55, 0.35, 0.18), 1.08],   # preto e marrom
	[Color(0.93, 0.92, 0.88), Color(0.25, 0.2, 0.16), 0.72],   # branco pequeno
	[Color(0.5, 0.48, 0.45), Color(0.85, 0.85, 0.83), 1.2],    # cinza grande
	[Color(0.45, 0.28, 0.14), Color(0.3, 0.18, 0.08), 0.85],   # marrom
]

func setup(m: Node) -> void:
	main = m

func clear() -> void:
	for d in dogs:
		if is_instance_valid(d.n):
			d.n.queue_free()
		if d.leash and is_instance_valid(d.leash):
			d.leash.queue_free()
	dogs.clear()

## n_owned cachorros passeando com donos sorteados entre os pedestres comuns + n_stray de rua
func spawn(peds: Array, loops: Array, n_owned := 6, n_stray := 7, seed := 0) -> void:
	clear()
	_rng.seed = 5150 + seed
	var cand: Array = []
	for q in peds:
		if is_instance_valid(q) and q.mode == "" and not q.beach and q.speed > 0.5 and not q.vex.has("work") and not q.vex.has("prop"):
			cand.append(q)
	for k in mini(n_owned, cand.size()):
		var q = cand[_rng.randi() % cand.size()]
		cand.erase(q)
		var d := _make(BREEDS[_rng.randi() % BREEDS.size()])
		d.owner = q
		d.n.global_position = q.global_position + Vector3(0.8, 0, 0.8)
		d.leash = _leash()
		q.speed = minf(q.speed, 1.25)
		dogs.append(d)
	for k in n_stray:
		if loops.is_empty():
			break
		var lp: Array = loops[_rng.randi() % loops.size()]
		if lp.is_empty():
			continue
		var d := _make(BREEDS[[0, 0, 1, 4, 3][_rng.randi() % 5]])
		d.loop = lp
		d.idx = _rng.randi() % lp.size()
		d.n.global_position = lp[d.idx] + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1))
		dogs.append(d)

func _make(br: Array) -> Dictionary:
	var s: float = br[2]
	var root := Node3D.new()
	root.add_to_group("tmp")
	main.add_child(root)
	var body := Node3D.new()        # tudo que balança junto
	root.add_child(body)
	var c1: Color = br[0]
	var c2: Color = br[1]
	var m1 := M.plain(c1, 0.9)
	var m2 := M.plain(c2, 0.9)
	var dk := M.plain(Color(0.05, 0.04, 0.04), 0.6)
	var L := 0.62 * s
	var H := 0.42 * s
	_bx(body, Vector3(0.26 * s, 0.24 * s, L), Vector3(0, H, 0), m1)                       # tronco
	_bx(body, Vector3(0.2 * s, 0.08 * s, L * 0.75), Vector3(0, H - 0.11 * s, 0.02), m2)  # barriga
	_bx(body, Vector3(0.29 * s, 0.26 * s, 0.22 * s), Vector3(0, H + 0.02 * s, L * 0.36), m1)   # peito
	var head := Node3D.new()
	body.add_child(head)
	head.position = Vector3(0, H + 0.17 * s, L * 0.5 + 0.06 * s)
	_bx(head, Vector3(0.2, 0.19, 0.2) * s, Vector3(0, 0.02 * s, 0), m1)
	_bx(head, Vector3(0.12, 0.1, 0.16) * s, Vector3(0, -0.03 * s, 0.15 * s), m2)       # focinho
	_bx(head, Vector3(0.05, 0.04, 0.03) * s, Vector3(0, 0.0, 0.235 * s), dk)           # nariz
	for sx in [-1.0, 1.0]:
		_bx(head, Vector3(0.035, 0.035, 0.02) * s, Vector3(sx * 0.055 * s, 0.06 * s, 0.1 * s), dk)    # olhos
		var ear := _bx(head, Vector3(0.06, 0.12, 0.03) * s, Vector3(sx * 0.085 * s, 0.1 * s, -0.04 * s), m1 if br != BREEDS[2] else m2)
		ear.rotation.z = sx * 0.35
	_bx(body, Vector3(0.24, 0.035, 0.05) * s, Vector3(0, H + 0.12 * s, L * 0.44), M.plain(Color(0.75, 0.1, 0.1), 0.7))  # coleira
	var tail := Node3D.new()
	body.add_child(tail)
	tail.position = Vector3(0, H + 0.08 * s, -L * 0.5)
	var tb := _bx(tail, Vector3(0.045, 0.045, 0.26) * s, Vector3(0, 0.07 * s, -0.1 * s), m1)
	tb.rotation.x = 0.6
	var legs: Array = []
	for lz in [L * 0.36, -L * 0.36]:
		for lx in [-0.09 * s, 0.09 * s]:
			var lg := Node3D.new()
			body.add_child(lg)
			lg.position = Vector3(lx, H - 0.06 * s, lz)
			_bx(lg, Vector3(0.075 * s, H - 0.06 * s, 0.075 * s), Vector3(0, -(H - 0.06 * s) * 0.5, 0), m1)
			_bx(lg, Vector3(0.08, 0.04, 0.1) * s, Vector3(0, -(H - 0.06 * s) + 0.02, 0.02 * s), m2)
			legs.append(lg)
	return {"n": root, "body": body, "head": head, "tail": tail, "legs": legs, "s": s, "owner": null,
		"leash": null, "loop": [], "idx": 0, "ph": _rng.randf() * TAU, "flee": 0.0, "from": Vector3.ZERO,
		"pause": 0.0, "sit": false, "bark_cd": _rng.randf_range(2.0, 8.0), "speed": 0.0, "wait": _rng.randf_range(3.0, 12.0), "far": false}

func _bx(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _leash() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.015, 0.015, 1.0)
	mi.mesh = bm
	mi.material_override = M.plain(Color(0.12, 0.2, 0.55), 0.6)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("tmp")
	main.add_child(mi)
	return mi

## tiro/explosão: cachorros num raio fogem (o de coleira solta e vira de rua)
func scare(pos: Vector3, r: float) -> void:
	for d in dogs:
		if not is_instance_valid(d.n):
			continue
		var dd: float = d.n.global_position.distance_to(pos)
		if dd < r:
			d.flee = 6.0
			d.from = pos
			d.sit = false
			if d.owner != null:
				_free_leash(d)
			if dd < r * 0.6 and main.audio:
				main.audio.play("whine" if _rng.randf() < 0.5 else "bark", d.n.global_position + Vector3(0, 0.4, 0), -4.0)

func _free_leash(d: Dictionary) -> void:
	d.owner = null
	if d.leash and is_instance_valid(d.leash):
		d.leash.queue_free()
	d.leash = null
	if d.loop.is_empty():
		# calçada mais perto para voltar a andar depois
		var best := 1e9
		var pos: Vector3 = d.n.global_position
		for lp in main.city.walk_loops:
			for i in lp.size():
				var q: float = (lp[i] as Vector3).distance_squared_to(pos)
				if q < best:
					best = q
					d.loop = lp
					d.idx = i

var _fr := 0
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	if dogs.is_empty() or main == null or get_tree().paused:
		return
	var cam := get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam else Vector3.ZERO
	var pl: Node3D = main.player
	var pp: Vector3 = pl.global_position if pl else Vector3(1e6, 0, 0)
	var on_foot: bool = pl != null and pl.vehicle == null
	var dt0 := dt
	_fr += 1
	for i in range(dogs.size() - 1, -1, -1):
		var d: Dictionary = dogs[i]
		if not is_instance_valid(d.n):
			if d.leash and is_instance_valid(d.leash):
				d.leash.queue_free()
			dogs.remove_at(i)
			continue
		# (Lote 36) cachorro longe e invisível (>70 m) atualiza 1 quadro em 4 com o tempo somado
		dt = dt0
		if d.get("far", false) and not (d.flee > 0.0):
			d.acc = d.get("acc", 0.0) + dt0
			if (_fr + i) % 4 != 0:
				continue
			dt = d.acc
			d.acc = 0.0
		var n: Node3D = d.n
		var p := n.global_position
		var dc := p.distance_to(cp)
		var far := dc > 70.0
		if far != d.far:
			d.far = far
			n.visible = not far
			if d.leash and is_instance_valid(d.leash):
				d.leash.visible = not far
		# dono: morreu, sumiu, fugiu ou parou de andar normalmente → solta
		var ow = d.owner
		if ow != null and (not is_instance_valid(ow) or ow.down or ow.knocked > 0.0 or ow.flee > 0.0 or ow.mode != ""):
			if is_instance_valid(ow) and ow.flee > 0.0:
				d.flee = 5.0
				d.from = p - (ow.global_position - p)
			_free_leash(d)
			ow = null
		var target := p
		var spd := 0.0
		if d.flee > 0.0:
			d.flee -= dt
			var away: Vector3 = p - d.from
			away.y = 0.0
			if away.length() < 0.1:
				away = Vector3(1, 0, 0)
			# parede na frente: vira para o lado (não atravessa prédio)
			var ad := away.normalized()
			var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.4, 0), p + Vector3(0, 0.4, 0) + ad * 1.3, 1))
			if not hit.is_empty():
				ad = Vector3(-ad.z, 0, ad.x) if _rng.randf() < 0.5 else Vector3(ad.z, 0, -ad.x)
				d.from = p - ad * 5.0
			target = p + ad * 3.0
			spd = 6.5
		elif ow != null:
			var op: Vector3 = ow.global_position
			var fw := Vector3(sin(ow.body.rotation.y), 0, cos(ow.body.rotation.y)) if ow.body else Vector3.FORWARD
			var rt := Vector3(fw.z, 0, -fw.x)
			target = op + fw * 0.9 + rt * 0.55
			var gap := p.distance_to(target)
			spd = clampf(gap * 1.8, 0.0, 3.2)
			if gap < 0.25:
				spd = 0.0
		else:
			# de rua: anda pela calçada, para para cheirar/sentar
			if d.pause > 0.0:
				d.pause -= dt
			else:
				d.sit = false
				d.wait -= dt
				if d.wait <= 0.0:
					d.wait = _rng.randf_range(6.0, 18.0)
					d.pause = _rng.randf_range(2.0, 6.0)
					d.sit = _rng.randf() < 0.4
				if not d.loop.is_empty():
					var tp: Vector3 = d.loop[d.idx]
					if Vector2(tp.x - p.x, tp.z - p.z).length() < 0.8:
						d.idx = (d.idx + 1) % d.loop.size()
					target = tp
					spd = 1.4
		# latir para o jogador
		d.bark_cd -= dt
		var dpl := p.distance_to(pp)
		var look_pl := false
		if on_foot and dpl < 7.0 and d.flee <= 0.0:
			look_pl = true
			if d.bark_cd <= 0.0:
				var running: bool = pl is CharacterBody3D and (pl as CharacterBody3D).velocity.length() > 4.0
				if dpl < 3.5 or running:
					d.bark_cd = _rng.randf_range(2.5, 6.0)
					if main.audio:
						main.audio.play("bark", p + Vector3(0, 0.4, 0), -2.0)
					d.ph += 0.6
				else:
					d.bark_cd = 1.0
		# movimento
		var to := target - p
		to.y = 0.0
		if spd > 0.0 and to.length() > 0.05:
			var mv := to.normalized() * minf(spd * dt, to.length())
			p += mv
			var yaw := atan2(to.x, to.z)
			n.rotation.y = lerp_angle(n.rotation.y, yaw, minf(1.0, dt * 8.0))
		elif look_pl:
			n.rotation.y = lerp_angle(n.rotation.y, atan2(pp.x - p.x, pp.z - p.z), minf(1.0, dt * 4.0))
		# altura: dono = altura do dono; rua = a do ponto da calçada
		if ow != null:
			p.y = lerpf(p.y, ow.global_position.y, minf(1.0, dt * 6.0))
		elif not d.loop.is_empty():
			p.y = lerpf(p.y, (d.loop[d.idx] as Vector3).y, minf(1.0, dt * 3.0))
		n.global_position = p
		var moving := spd > 0.05 and to.length() > 0.05
		d.speed = lerpf(d.speed, spd if moving else 0.0, minf(1.0, dt * 6.0))
		if not far and dc < 45.0:
			_animate(d, dt, look_pl, pp)
		# coleira: da mão do dono até a coleira
		if d.leash and is_instance_valid(d.leash) and ow != null and not d.far:
			var hand: Vector3 = ow.global_position + Vector3(0, 0.85, 0)
			if ow.body and ow.body.bones.has("foreR"):
				hand = (ow.body.bones.foreR as Node3D).global_position + Vector3(0, -0.22, 0)
			var col: Vector3 = (d.head as Node3D).global_position + Vector3(0, -0.12 * d.s, -0.1 * d.s)
			var mid := (hand + col) * 0.5 + Vector3(0, -0.06, 0)
			var ln := hand.distance_to(col)
			if ln > 0.05:
				d.leash.global_transform = Transform3D(Basis.looking_at((col - hand).normalized(), Vector3.UP), mid)
				d.leash.scale = Vector3(1, 1, ln)

func _animate(d: Dictionary, dt: float, look_pl: bool, pp: Vector3) -> void:
	var sp: float = d.speed
	d.ph += dt * (2.5 + sp * 4.2)
	var ph: float = d.ph
	var amp := clampf(sp * 0.35, 0.0, 0.75)
	var legs: Array = d.legs
	var body: Node3D = d.body
	if d.sit and sp < 0.1:
		# sentado: traseira baixa, patas de trás dobradas
		body.rotation.x = lerpf(body.rotation.x, -0.45, minf(1.0, dt * 5.0))
		body.position.y = lerpf(body.position.y, -0.1 * d.s, minf(1.0, dt * 5.0))
		for k in 4:
			(legs[k] as Node3D).rotation.x = lerpf((legs[k] as Node3D).rotation.x, 0.45 if k < 2 else -1.1, minf(1.0, dt * 5.0))
	else:
		body.rotation.x = lerpf(body.rotation.x, 0.0, minf(1.0, dt * 6.0))
		body.position.y = absf(sin(ph)) * 0.025 * amp
		# galope diagonal (dianteira esquerda + traseira direita)
		var o := [0.0, PI, PI, 0.0]
		for k in 4:
			(legs[k] as Node3D).rotation.x = sin(ph + o[k]) * amp
	var tail: Node3D = d.tail
	tail.rotation.y = sin(ph * (3.0 if look_pl or d.owner != null else 1.5)) * (0.6 if d.flee <= 0.0 else 0.1)
	tail.rotation.x = -0.5 if d.flee > 0.0 else 0.0     # rabo entre as pernas fugindo
	var head: Node3D = d.head
	var hy := 0.0
	var hx := sin(ph * 0.5) * 0.04
	if look_pl:
		var lp := (d.n as Node3D).to_local(pp)
		hy = clampf(atan2(lp.x, lp.z), -0.9, 0.9)
	elif d.pause > 0.0 and not d.sit:
		hx = 0.45 + sin(ph * 2.0) * 0.08        # cheirando o chão
	head.rotation.y = lerpf(head.rotation.y, hy, minf(1.0, dt * 6.0))
	head.rotation.x = lerpf(head.rotation.x, hx, minf(1.0, dt * 6.0))
