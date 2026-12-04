extends Node
## Lote 34 — Vila do Farol em tempo real: luz do farol girando à noite e o FANTASMA DAS 03:33
## (todo dia às 03:33 do jogo, se o jogador estiver por perto, um vulto aparece na galeria do farol,
## sobe no guarda-corpo, se joga, fica estirado alguns segundos e é "sugado" pelo chão).

const Humanoid := preload("res://scripts/humanoid.gd")
const FX := preload("res://scripts/fx.gd")

const GHOST_T := 3.55           # 03:33
const GHOST_R := 280.0          # só acontece com o jogador a até 280 m do farol

var main: Node3D
var lh := {}
var _prev_tod := -1.0
var ghost := {}                 # {state, t, body, parts, a}
var _ghost_mat: StandardMaterial3D

func setup(m: Node3D) -> void:
	main = m
	lh = m.city.village.get("lh", {})
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.albedo_color = Color(0.75, 0.88, 1.0, 0.42)
	_ghost_mat.emission_enabled = true
	_ghost_mat.emission = Color(0.45, 0.65, 1.0)
	_ghost_mat.emission_energy_multiplier = 0.9
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

func reset() -> void:
	_free_ghost()

func _process(dt: float) -> void:
	if lh.is_empty() or main == null or main.get_tree().paused:
		return
	var tod: float = main.tod
	# luz do farol: gira à noite
	var piv: Node3D = lh.beam
	var night: bool = tod < 6.0 or tod > 18.4
	if is_instance_valid(piv):
		piv.visible = night
		if night:
			piv.rotation.y = wrapf(piv.rotation.y + dt * 1.1, -PI, PI)
	# 03:33 (uma vez por dia: quando a hora passa por 3,55)
	if _prev_tod >= 0.0 and _prev_tod < GHOST_T and tod >= GHOST_T and tod - _prev_tod < 1.0:
		var pp: Vector3 = main.player.global_position
		if ghost.is_empty() and Vector2(pp.x - lh.pos.x, pp.z - lh.pos.z).length() < GHOST_R:
			spawn_ghost()
	_prev_tod = tod
	if not ghost.is_empty():
		_ghost_tick(dt)
	_test()

## teste: VSHOP=v_guns|v_tuning|... põe o jogador no balcão (ou de carro na porta da oficina) e imprime
func _test() -> void:
	if main.shot_view != "" and OS.get_environment("LHWALK") != "" and main.frames >= 10:
		var k0 := int(OS.get_environment("LHWALK"))
		var lp: Vector3 = lh.pos
		if main.frames == 10:
			var a0 := PI * 0.5 + TAU * 4.0 * float(k0) / 96.0
			main.player.global_position = lp + Vector3(cos(a0) * 3.85, 0.5 + 0.25 * (k0 + 1) + 0.3, sin(a0) * 3.85)
			main.player.velocity = Vector3.ZERO
		var pp: Vector3 = main.player.global_position
		var rv := Vector2(pp.x - lp.x, pp.z - lp.z)
		var a := atan2(rv.y, rv.x)
		var t := Vector2(-sin(a), cos(a)) + rv.normalized() * (3.85 - rv.length()) * 0.6
		main.cam_yaw = atan2(t.x, t.y) + PI
		main.hud.joy = Vector2(0, -0.6)
		if main.frames % 15 == 0:
			print("LHW ", main.frames, " y=", snappedf(pp.y, 0.01), " r=", snappedf(rv.length(), 0.01), " a=", snappedf(a, 0.01), " v=", main.player.velocity.snapped(Vector3.ONE * 0.1))
	if main.shot_view != "" and OS.get_environment("NOFOG") != "":
		main.base_fog = 0.0
		main.world_env.fog_density = 0.0
		main.cam.far = 2000.0
	if main.shot_view != "" and OS.get_environment("DUMPROADS") != "" and main.frames == 5:
		var f := FileAccess.open(OS.get_environment("DUMPROADS"), FileAccess.WRITE)
		f.store_line(JSON.stringify({"grid": main.hud.map_roads, "ext": main.city.N * main.city.CELL * 0.5,
			"extra": main.city.extra_roads.map(func(e): return [e[0].x, e[0].z, e[1].x, e[1].z, e[2], e.size() > 4 and e[4] == true]),
			"land": main.world2.land_rects().map(func(r): return [r.position.x, r.position.y, r.size.x, r.size.y]),
			"houses": main.city.map_houses.map(func(h): return Array(h).map(func(v): return [v.x, v.y]))}))
		f.close()
	if main.shot_view != "" and OS.get_environment("VCOP") != "" and main.frames % 100 == 0:
		var us: Array = main.police.units.map(func(u): return [u.kind, is_instance_valid(u.car) and u.car.has_meta("rural"), u.car.global_position.snapped(Vector3.ONE) if is_instance_valid(u.car) else null])
		var cs: Array = main.combat.cops.map(func(q): return q.kind if is_instance_valid(q) else "x")
		print("VCOP ", main.frames, " units=", us, " cops=", cs, " peds_vila=", main.peds.filter(func(q): return is_instance_valid(q) and q.vila).size())
	if main.shot_view != "" and OS.get_environment("VROUTE") != "" and main.frames == 30:
		var hs := []
		for x in range(230, 285, 3):
			hs.append([x, snappedf(main.ground_at(Vector3(x, 6, -562.6), [], 12.0), 0.01)])
		print("VHGT ", hs)
		var q := PhysicsShapeQueryParameters3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(30, 3, 2.4)
		q.shape = bx
		q.transform = Transform3D(Basis(), Vector3(258, 1.5, -562.6))
		var res: Array = main.get_world_3d().direct_space_state.intersect_shape(q, 32)
		for h in res:
			var co: CollisionObject3D = h.collider
			var ow: int = co.shape_find_owner(h.shape)
			var sh: Shape3D = co.shape_owner_get_shape(ow, 0)
			var xf: Transform3D = co.shape_owner_get_transform(ow)
			print("VOBJ ", co.name, " ", sh.get_class(), " ", xf.origin.snapped(Vector3.ONE * 0.1), " ", sh.size if sh is BoxShape3D else "")
	if main.shot_view != "" and OS.get_environment("VROUTE") != "" and main.frames % 100 == 0:
		print("VRT ", main.frames, " ", main.route_cars.filter(func(rc): return rc.get("loop", -1) >= 0).map(func(rc): return [rc.i, rc.car.global_position.snapped(Vector3.ONE), snappedf(rc.car.linear_velocity.length(), 0.1)] if is_instance_valid(rc.car) else "x"), " parked_tipped=", main.cars.filter(func(c): return is_instance_valid(c) and c.has_meta("old") and c.get("parked") and c.global_transform.basis.y.y < 0.8).map(func(c): return c.global_position.snapped(Vector3.ONE)))
	if main.shot_view == "" or OS.get_environment("VSHOP") == "":
		return
	var t := OS.get_environment("VSHOP")
	for sh in main.city.shops:
		if sh.type != t:
			continue
		if main.frames == 20:
			var cp: Vector3 = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3
			if t == "v_tuning":
				var c = main._spawn_car(sh.pos + Vector3(0, 0.8, 0) + (sh.pos - sh.center).normalized() * 3.0, 0.0, Color(0.5, 0.4, 0.3), false, "hatch")
				main.player.global_position = c.global_position + Vector3(3, 0, 0)
				main.player.vehicle = null
				main.finish_enter(c)
		if main.frames >= 20 and main.frames < 40 and t != "v_tuning":
			var cp2: Vector3 = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3
			main.player.global_position = cp2 + Vector3(0, 0.3, 0)
		if main.frames == 40:
			print("VSH ", t, " near=", main.shop_near, " act=", main.shop_action, " lbl=", main.hud.shop_label, " hint=", main.hud.hint.text)
		if main.frames == 120 and t == "v_tuning":
			print("VSH tune=", not main.tune.is_empty(), " car=", main.player.vehicle.global_position.snapped(Vector3.ONE * 0.1) if main.player.vehicle else null, " center=", sh.center)
		if main.frames == 60 and t == "v_shop24":
			main._rob_clerk(t)
			print("VSH rob clerk=", main.clerks.has(t))
		break

## o vulto aparece na galeria, do lado do mar (leste), olhando para fora
func spawn_ghost(a := 0.0) -> void:
	_free_ghost()
	var top: Vector3 = lh.top
	var b := Humanoid.new()
	main.add_child(b)
	b.add_to_group("tmp")
	b.build(Color(0.85, 0.9, 0.95), Color(0.7, 0.75, 0.8), Color(0.8, 0.85, 0.9), Color(0.3, 0.32, 0.36), {"hair_style": 1, "body": 1})
	var dir := Vector3(cos(a), 0, sin(a))
	b.global_position = top + dir * 3.6 + Vector3(0, 0.1, 0)
	b.rotation.y = atan2(dir.x, dir.z)
	_haunt(b)
	ghost = {"state": "appear", "t": 0.0, "body": b, "parts": [], "dir": dir}
	main.audio.play("horror", b.global_position, 3.0)
	main.hud.alert("03:33 · um vulto no alto do farol...", Color(0.6, 0.8, 1.0), 4.0)

func _haunt(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = _ghost_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _ghost_tick(dt: float) -> void:
	var g := ghost
	g.t += dt
	if main.shot_view != "" and g.get("_ps", "") != g.state:
		g["_ps"] = g.state
		print("GHOST ", g.state, " f=", main.frames, " tod=", snappedf(main.tod, 0.01), " at=", _center().snapped(Vector3.ONE * 0.1) if g.state != "appear" else g.body.global_position.snapped(Vector3.ONE * 0.1))
	var b = g.body
	match g.state:
		"appear":
			# aparece devagar, fica parado olhando o mar
			_ghost_mat.albedo_color.a = clampf(g.t / 2.0, 0.0, 1.0) * 0.42
			if is_instance_valid(b):
				b.animate(0.0, dt)
			if g.t > 3.5:
				g.state = "climb"
				g.t = 0.0
		"climb":
			# anda até o guarda-corpo e sobe nele
			if is_instance_valid(b):
				var top: Vector3 = lh.top
				var k: float = clampf(g.t / 1.6, 0.0, 1.0)
				b.global_position = top + g.dir * lerpf(3.6, 4.95, k) + Vector3(0, 0.1 + 1.15 * smoothstep(0.4, 1.0, k), 0)
				b.animate(1.2 if k < 1.0 else 0.0, dt)
			if g.t > 2.4:
				g.state = "fall"
				g.t = 0.0
				main.audio.play("scream", b.global_position, 3.0)
				b.ragdoll(g.dir * 3.2 + Vector3(0, 1.5, 0))
				var parts: Array = b.parts.duplicate()
				for p in parts:
					if is_instance_valid(p):
						_haunt(p)
				g.parts = parts
		"fall":
			if g.t > 2.0:
				var still := true
				for p in g.parts:
					if is_instance_valid(p) and p.linear_velocity.length() > 0.6:
						still = false
				if still or g.t > 7.0:
					g.state = "lie"
					g.t = 0.0
		"lie":
			if g.t > 4.0:
				g.state = "sink"
				g.t = 0.0
				for p in g.parts:
					if is_instance_valid(p):
						p.freeze = true
						p.collision_layer = 0
				main.audio.play("horror", _center(), 2.5)
		"sink":
			# sugado pelo chão: afunda girando de leve, a cor escurece e some
			for p in g.parts:
				if is_instance_valid(p):
					p.global_position.y -= dt * (0.35 + g.t * 0.5)
			_ghost_mat.albedo_color.a = maxf(0.0, 0.42 * (1.0 - g.t / 3.2))
			if g.t > 3.4:
				_free_ghost()

func _center() -> Vector3:
	for p in ghost.get("parts", []):
		if is_instance_valid(p):
			return p.global_position
	return lh.get("pos", Vector3.ZERO)

func _free_ghost() -> void:
	if ghost.is_empty():
		return
	for p in ghost.get("parts", []):
		if is_instance_valid(p):
			p.queue_free()
	if is_instance_valid(ghost.get("body")):
		ghost.body.queue_free()
	ghost = {}
	if _ghost_mat:
		_ghost_mat.albedo_color.a = 0.42
