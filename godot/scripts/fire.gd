extends Node
## Lote 32 — FOGO: coquetel molotov (poça de fogo no chão), pessoas pegando fogo (jogador, pedestres,
## policiais/gangues) e carros em chamas (pneus estouram, vidros quebram, a lataria escurece).
## Quem sai de um carro em chamas sai pegando fogo; NPC em chamas corre desesperado até cair.

const FX := preload("res://scripts/fx.gd")

var main: Node3D
var patches: Array = []        # poças de fogo {pos, r, t, node}
var burning: Array = []        # gente em chamas {n, t, fx, kind, tick}
var _scan_t := 0.0
var _pveh = null               # veículo do jogador no quadro anterior

func setup(m: Node3D) -> void:
	main = m

func reset() -> void:
	for p in patches:
		if is_instance_valid(p.node):
			p.node.queue_free()
	patches.clear()
	for b in burning:
		if is_instance_valid(b.fx):
			b.fx.queue_free()
	burning.clear()

## molotov quebrou: poça de fogo que espalha (raio ~3,4 m, 9 s), pega em quem e no que estiver nela
func molotov_at(pos: Vector3) -> void:
	var gy: float = main.ground_at(pos + Vector3(0, 0.6, 0), [], 1.2)
	var p := Vector3(pos.x, gy, pos.z)
	main.audio.play("glass", p, 4.0)
	main.audio.play("fire_whoosh" if main.audio.sounds.has("fire_whoosh") else "whoosh", p, 6.0)
	if main.world2.is_water(p.x, p.z) and p.y < main.world2.WATER_Y + 0.3:
		FX.splash(main, p, 0.5)
		return
	var n := Node3D.new()
	main.add_child(n)
	n.add_to_group("tmp")
	n.global_position = p
	var r := 3.4
	for k in 5:
		var a := TAU * k / 5.0
		var off := Vector3(cos(a), 0, sin(a)) * (0.0 if k == 0 else r * 0.55)
		var e := FX.fire_emitter(n, off + Vector3(0, 0.1, 0))
		e.scale_amount_max = 1.3
	patches.append({"pos": p, "r": r, "t": 9.0, "node": n})
	# assusta quem vê
	for q in main.peds:
		if is_instance_valid(q) and not q.down and q.global_position.distance_to(p) < 18.0:
			q.scare()
	if main.places:
		main.places.on_explosion(p, r + 1.0)        # bomba de gasolina perto = explosão em cadeia
	main.police.armed_t = 5.0

## alguém pega fogo
func ignite(n, t := -1.0) -> void:
	if n == null or not is_instance_valid(n):
		return
	for b in burning:
		if b.n == n:
			b.t = maxf(b.t, t if t > 0.0 else 6.0)
			return
	var kind := "player" if n == main.player else ("ped" if n.get("flee") != null else "cop")
	if kind != "player" and n.get("down"):
		return
	var dur: float = t if t > 0.0 else (6.5 if kind == "player" else 30.0)
	var fx := FX.fire_emitter(main, Vector3.ZERO)
	fx.add_to_group("tmp")
	fx.scale_amount_min = 0.15
	fx.scale_amount_max = 0.42
	fx.initial_velocity_max = 1.8
	fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fx.emission_box_extents = Vector3(0.22, 0.55, 0.22)
	for ch in fx.get_children():
		if ch is CPUParticles3D:
			ch.scale_amount_max = 0.5       # fumaça menor
	burning.append({"n": n, "t": dur, "fx": fx, "kind": kind, "tick": 0.0, "after": 6.0})
	if kind == "player":
		main.hud.banner("PEGANDO FOGO! (pule na água)", Color(1, 0.5, 0.1), 2.0)
	elif kind == "ped":
		n.scare()
		var _vo = main.get("voices")
		if _vo:
			_vo.say(n, "scared", 1.0)
	if kind != "player":
		main.audio.play("scream", n.global_position, 2.0)
	elif main.get("pvoice") != null:
		main.pvoice.say("hurt")

func is_burning(n) -> bool:
	for b in burning:
		if b.n == n:
			return true
	return false

## carro pega fogo (molotov, batida forte, explosão perto)
func ignite_car(c) -> void:
	if c == null or not is_instance_valid(c) or not c.has_method("ignite"):
		return
	c.ignite(14.0)

func _chest(n) -> Vector3:
	var b = n.get("body")
	if b != null and is_instance_valid(b):
		if b.ragdolled and b.parts.size() > 1 and is_instance_valid(b.parts[1]):
			return b.parts[1].global_position
		if b.bones.has("chest"):
			return b.bones.chest.global_position
	return n.global_position + Vector3(0, 1.1, 0)

func _in_water(p: Vector3) -> bool:
	return main.world2.is_water(p.x, p.z) and p.y < main.world2.WATER_Y + 0.6

func tick(dt: float) -> void:
	# poças de fogo
	for p in patches.duplicate():
		p.t -= dt
		if p.t <= 0.0:
			if is_instance_valid(p.node):
				for e in p.node.get_children():
					if e is CPUParticles3D:
						e.emitting = false
				var nn: Node = p.node
				main.get_tree().create_timer(1.5).timeout.connect(func(): if is_instance_valid(nn): nn.queue_free())
			patches.erase(p)
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = 0.2
		_scan()
	# quem sai de um carro em chamas sai pegando fogo
	var pv = main.player.vehicle
	if _pveh != null and pv == null and is_instance_valid(_pveh) and _car_burning(_pveh) and main.player.global_position.distance_to(_pveh.global_position) < 6.0:
		ignite(main.player)
	_pveh = pv
	# gente em chamas
	for b in burning.duplicate():
		var n = b.n
		if not is_instance_valid(n):
			if is_instance_valid(b.fx):
				b.fx.queue_free()
			burning.erase(b)
			continue
		var cp: Vector3 = _chest(n)
		if is_instance_valid(b.fx):
			b.fx.global_position = cp
		var dead: bool = (b.kind == "player" and main.combat.dead) or (b.kind != "player" and n.get("down") == true)
		if dead:
			# o corpo continua queimando mais um pouco e fica carbonizado
			b.after -= dt
			if b.after <= 0.0 or _in_water(cp):
				_char(n)
				if is_instance_valid(b.fx):
					b.fx.emitting = false
					var f: Node = b.fx
					main.get_tree().create_timer(1.2).timeout.connect(func(): if is_instance_valid(f): f.queue_free())
				burning.erase(b)
			continue
		b.t -= dt
		var wet: bool = _in_water(n.global_position) or (b.kind == "player" and main.player.swimming)
		if b.t <= 0.0 or wet:
			if wet:
				FX.splash(main, n.global_position + Vector3(0, 0.5, 0), 0.4)
			if is_instance_valid(b.fx):
				b.fx.queue_free()
			burning.erase(b)
			continue
		b.tick -= dt
		if b.tick > 0.0:
			continue
		b.tick = 0.25
		match b.kind:
			"player":
				if not main.god:
					main.hp -= 13.0 * 0.25
				main.hud.flash = 0.25
				main.hud.flash_col = Color(1.0, 0.45, 0.05)
				if main.hp <= 0.0:
					main.combat.kill_now()
			"ped":
				# corre desesperado com os braços para cima até cair
				n.hp -= 22.0 * 0.25
				if n.mode != "" and n.mode != "crawl":
					n._end_mode()
				n.flee = 3.0
				n.body.arm_pose = "handsup"
				if n.hp <= 0.0:
					n.body.arm_pose = ""
					n._hit_w = "fire"
					n._hit_zone = "torso"
					var d := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
					n.hit(null, d * 2.0, false)
			"cop":
				n.damage(20.0 * 0.25, Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized(), false, null, "torso")

func _car_burning(c) -> bool:
	return c.get("burn_t") != null and (float(c.burn_t) > 0.0 or (c.get("_fire") != null and not c.dead))

## poças de fogo: pega em pessoas e carros dentro delas; carros em chamas: o motorista sai queimando
func _scan() -> void:
	for p in patches:
		var pp: Vector3 = p.pos
		var r: float = p.r
		var pl = main.player
		if pl.vehicle == null and not main.combat.dead and pl.global_position.distance_to(pp) < r and absf(pl.global_position.y - pp.y) < 1.6:
			ignite(pl)
		for q in main.peds + main.combat.cops + main.missions.hostiles():
			if is_instance_valid(q) and not q.down and Vector2(q.global_position.x - pp.x, q.global_position.z - pp.z).length() < r and absf(q.global_position.y - pp.y) < 1.6:
				ignite(q)
		for c in main.cars:
			if is_instance_valid(c) and c.has_method("ignite") and not c.dead and c.global_position.distance_to(pp) < r + 1.8:
				ignite_car(c)
	# motorista NPC de carro em chamas: sai correndo pegando fogo
	for c in main.cars:
		if not is_instance_valid(c) or c == main.player.vehicle or c.has_meta("fire_out") or not c.has_method("ignite"):
			continue
		if not _car_burning(c):
			continue
		c.set_meta("fire_out", true)
		var info: Dictionary = main.traffic_sys.release(c)
		if info.is_empty() or info.get("dead", false):
			continue
		if is_instance_valid(info.get("drv")):
			info.drv.queue_free()
		main._spawn_fleeing(c)
		var q = main.peds[-1]
		ignite(q)

## corpo carbonizado: escurece a pele/roupa (material próprio escuro)
func _char(n) -> void:
	var b = n.get("body")
	if b == null or not is_instance_valid(b):
		return
	n.set_meta("charred", true)          # Lote 54: continua carbonizado ao carregar/soltar
	var burnt := preload("res://scripts/mats.gd").plain(Color(0.07, 0.06, 0.055), 0.95)
	var roots: Array = [b]
	for p in b.parts:
		if is_instance_valid(p):
			roots.append(p)
	for r in roots:
		for mi in r.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = burnt
