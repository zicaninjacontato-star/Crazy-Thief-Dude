extends Node3D
## Ilhas pequenas no mar (Lote 23): coqueiros, uma caverna de pedra com baú de tesouro dentro,
## um baú afundado no leito ao lado de cada ilha (precisa mergulhar), animais na ilha (javali hostil,
## caranguejos e tartarugas amigáveis) e no fundo (moreias e barracudas hostis — só o arpão as atinge).
## Também o quiosque "MERGULHO & PRAIA" na praia principal (roupa de praia, roupa de mergulho, arpão).

const M := preload("res://scripts/mats.gd")
const CM := preload("res://scripts/carmodel.gd")
const FX := preload("res://scripts/fx.gd")
const W2 := preload("res://scripts/world2.gd")

var main: Node3D
var body: StaticBody3D
var chests: Array = []      # {node, lid, pos, cash, open, t, under}
var animals: Array = []
var shop_pos := Vector3.ZERO
var rng := RandomNumberGenerator.new()

func setup(m: Node3D) -> void:
	main = m
	rng.seed = 2323
	body = StaticBody3D.new()
	add_child(body)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in W2.ISLETS:
		_islet(st, r)
	_kiosk(st)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	add_child(mi)
	spawn_animals()

func _solid(st: SurfaceTool, size: Vector3, pos: Vector3, col: Color, collide := true, rot := 0.0) -> void:
	if rot == 0.0:
		CM._box(st, size, pos, col)
	else:
		var bm := BoxMesh.new()
		bm.size = size
		CM._prim(st, bm, Transform3D(Basis(Vector3.UP, rot), pos), col)
	if collide:
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = size
		cs.shape = bx
		cs.transform = Transform3D(Basis(Vector3.UP, rot), pos)
		body.add_child(cs)

func _islet(st: SurfaceTool, r: Rect2) -> void:
	var c := Vector3(r.get_center().x, 0, r.get_center().y)
	var sand := Color(0.86, 0.78, 0.55)
	# faixa de areia em volta (o chão de grama vem da cidade; a borda de costão vem do world2)
	_solid(st, Vector3(r.size.x, 0.06, 6.0), Vector3(c.x, 0.01, r.position.y + 3.0), sand, false)
	_solid(st, Vector3(r.size.x, 0.06, 6.0), Vector3(c.x, 0.01, r.end.y - 3.0), sand, false)
	_solid(st, Vector3(6.0, 0.06, r.size.y), Vector3(r.position.x + 3.0, 0.01, c.z), sand, false)
	_solid(st, Vector3(6.0, 0.06, r.size.y), Vector3(r.end.x - 3.0, 0.01, c.z), sand, false)
	var cave := c + Vector3(-r.size.x * 0.25, 0, -r.size.y * 0.25)    # fora das estradas/pontes
	# coqueiros
	for k in 12:
		var p := Vector3(rng.randf_range(r.position.x + 6.0, r.end.x - 6.0), 0, rng.randf_range(r.position.y + 6.0, r.end.y - 6.0))
		if p.distance_to(cave) < 10.0 or _on_road(p, 2.5):
			continue
		var h := rng.randf_range(5.5, 8.0)
		for q in 5:
			_solid(st, Vector3(0.32 - q * 0.03, h / 5.0, 0.32 - q * 0.03), p + Vector3(q * 0.1, h / 5.0 * (q + 0.5), 0), Color(0.45, 0.33, 0.2), q == 0)
		for a in 6:
			_solid(st, Vector3(3.2, 0.08, 0.6), p + Vector3(0.5 + cos(a * 1.05) * 1.5, h + 0.1, sin(a * 1.05) * 1.5), Color(0.2, 0.5, 0.18), false, -a * 1.05)
	# caverna: monte de pedra oco com entrada voltada para o sul; baú de tesouro lá dentro
	var c0 := c
	c = cave
	var rock := Color(0.42, 0.4, 0.37)
	var cw := 11.0
	var cd := 10.0
	var hh := 4.6
	_solid(st, Vector3(cw, hh, 1.2), c + Vector3(0, hh * 0.5, cd * 0.5), rock)               # fundo
	_solid(st, Vector3(1.2, hh, cd), c + Vector3(-cw * 0.5, hh * 0.5, 0), rock)              # lados
	_solid(st, Vector3(1.2, hh, cd), c + Vector3(cw * 0.5, hh * 0.5, 0), rock)
	_solid(st, Vector3(cw * 0.34, hh, 1.2), c + Vector3(-cw * 0.33, hh * 0.5, -cd * 0.5), rock)   # frente com entrada de 3,6 m
	_solid(st, Vector3(cw * 0.34, hh, 1.2), c + Vector3(cw * 0.33, hh * 0.5, -cd * 0.5), rock)
	_solid(st, Vector3(cw + 1.2, 1.3, cd + 1.2), c + Vector3(0, hh + 0.6, 0), rock.darkened(0.1))   # teto
	_solid(st, Vector3(4.0, 1.1, 1.3), c + Vector3(0, hh - 0.55, -cd * 0.5), rock)            # verga da entrada
	for k in 7:
		var a := rng.randf() * TAU
		var p2 := c + Vector3(cos(a) * rng.randf_range(2.0, cw * 0.55), hh + 1.2 + rng.randf() * 0.8, sin(a) * rng.randf_range(2.0, cd * 0.55))
		var s := rng.randf_range(1.6, 3.2)
		_solid(st, Vector3(s, s * 0.7, s * 0.9), p2, rock.lightened(rng.randf_range(-0.08, 0.08)), false, rng.randf() * PI)
	_solid(st, Vector3(cw - 1.2, 0.05, cd - 1.2), c + Vector3(0, 0.03, 0), Color(0.3, 0.28, 0.25), false)   # chão escuro
	_chest(c + Vector3(0, 0.0, cd * 0.5 - 1.6), PI, false, rng.randi_range(900, 2600))
	c = c0
	# baú afundado ao lado da ilha (leito a −12 m)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var up := Vector3(c.x + side * (r.size.x * 0.5 + 38.0), W2.SEA_FLOOR, c.z + rng.randf_range(-15.0, 15.0))
	_chest(up, rng.randf() * TAU, true, rng.randi_range(1500, 4200))
	# destroços em volta do baú do fundo (pedaços de casco)
	for k in 4:
		_solid(st, Vector3(rng.randf_range(1.5, 4.0), 0.4, rng.randf_range(0.6, 1.4)), up + Vector3(rng.randf_range(-6, 6), 0.2, rng.randf_range(-6, 6)), Color(0.3, 0.22, 0.14), false, rng.randf() * PI)

func _on_road(p: Vector3, margin: float) -> bool:
	for rd in main.city.extra_roads:
		var a: Vector3 = rd[0]
		var b: Vector3 = rd[1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var t := clampf(Vector2(p.x - a.x, p.z - a.z).dot(ab) / maxf(ab.length_squared(), 0.01), 0.0, 1.0)
		if Vector2(p.x, p.z).distance_to(Vector2(a.x, a.z) + ab * t) < float(rd[2]) * 0.5 + margin:
			return true
	return false

func _chest(pos: Vector3, yaw: float, under: bool, cash: int) -> void:
	var n := Node3D.new()
	add_child(n)
	n.position = pos
	n.rotation.y = yaw
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	CM._box(st, Vector3(1.1, 0.55, 0.7), Vector3(0, 0.28, 0), Color(0.42, 0.26, 0.12))
	for x in [-0.45, 0.45]:
		CM._box(st, Vector3(0.06, 0.57, 0.72), Vector3(x, 0.28, 0), Color(0.75, 0.6, 0.2))
	CM._box(st, Vector3(0.9, 0.08, 0.5), Vector3(0, 0.56, 0), Color(1.0, 0.82, 0.25))      # ouro aparecendo
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	n.add_child(mi)
	var lid := Node3D.new()
	lid.position = Vector3(0, 0.56, -0.35)
	n.add_child(lid)
	var lst := SurfaceTool.new()
	lst.begin(Mesh.PRIMITIVE_TRIANGLES)
	CM._box(lst, Vector3(1.12, 0.22, 0.72), Vector3(0, 0.11, 0.35), Color(0.38, 0.23, 0.1))
	CM._box(lst, Vector3(0.14, 0.14, 0.05), Vector3(0, 0.02, 0.72), Color(0.85, 0.7, 0.25))
	var lm := MeshInstance3D.new()
	lm.mesh = lst.commit()
	lm.material_override = CM.vc_mat()
	lid.add_child(lm)
	chests.append({"node": n, "lid": lid, "pos": pos, "cash": cash, "base": cash, "open": false, "t": 0.0, "under": under})

## loja de praia na areia, perto do píer
func _kiosk(st: SurfaceTool) -> void:
	var p := Vector3(W2.SHORE_X - 24.0, 1.1, 74.0)
	shop_pos = p + Vector3(0, 0, -3.2)
	_solid(st, Vector3(6.0, 2.6, 4.0), p + Vector3(0, 1.3, 0.6), Color(0.15, 0.55, 0.75))
	_solid(st, Vector3(6.6, 0.25, 5.2), p + Vector3(0, 2.75, 0), Color(0.95, 0.95, 0.9), false)
	_solid(st, Vector3(6.0, 1.0, 0.5), p + Vector3(0, 0.5, -1.6), Color(0.9, 0.85, 0.7))       # balcão
	for x in [-2.5, 0.0, 2.5]:
		_solid(st, Vector3(0.6, 1.0, 0.1), p + Vector3(x, 1.8, -1.45), Color(0.05, 0.07, 0.12), false)   # roupas de mergulho penduradas
	_solid(st, Vector3(0.1, 0.1, 1.4), p + Vector3(1.2, 1.15, -1.7), Color(0.75, 0.75, 0.78), false)    # arpão no balcão
	var lb := Label3D.new()
	lb.text = "MERGULHO & PRAIA"
	lb.font_size = 110
	lb.pixel_size = 0.01
	lb.outline_size = 12
	lb.modulate = Color(1, 0.9, 0.3)
	lb.position = p + Vector3(0, 3.3, -2.0)
	lb.rotation.y = PI
	add_child(lb)

# ---------------------------------------------------------------- baús
func chest_near(pp: Vector3):
	for ch in chests:
		if not ch.open and ch.pos.distance_to(pp) < (2.8 if ch.under else 2.2):
			return ch
	return null

func open_chest(ch) -> void:
	if ch == null or ch.open:
		return
	ch.open = true
	ch.t = 0.0
	ch.lid.rotation.x = -1.6
	main.money += ch.cash
	main.audio.play("cash")
	main.hud.banner("TESOURO!  +$%d" % ch.cash, Color(1, 0.85, 0.2), 3.0)
	FX.sparks(main, ch.pos + Vector3(0, 0.7, 0))

# ---------------------------------------------------------------- animais
class Animal extends Node3D:
	var kind := ""
	var hostile := false
	var water := false
	var hp := 60.0
	var down := false
	var is_animal := true
	var area := Rect2()
	var spd := 1.6
	var goal := Vector3.INF
	var cd := 0.0
	var flee_t := 0.0
	var dead_t := 0.0
	var mn: Node3D
	var mdl: Node3D

	func damage(amount: float, dir: Vector3, _gore := false, _src = null, _zone := "torso") -> bool:
		if down:
			return false
		hp -= amount
		FX.blood_burst(mn, global_position + Vector3(0, 0.4, 0), dir, 14)
		if hp <= 0.0:
			down = true
			mdl.rotation.z = PI * 0.5
			mdl.position.y = 0.2
			return true
		if not hostile:
			flee_t = 6.0
		else:
			cd = minf(cd, 0.3)
		return false

	func tick(dt: float, pl: Node3D) -> void:
		if down:
			dead_t += dt
			if water:
				global_position.y = minf(global_position.y + dt * 0.6, mn.world2.WATER_Y - 0.3)   # boia
			return
		cd -= dt
		flee_t -= dt
		var pp: Vector3 = pl.global_position
		var to := pp - global_position
		var d := to.length()
		var want := Vector3.ZERO
		if water:
			# no fundo: só ataca quem está mergulhando perto
			var under: bool = pl.get("underwater") == true
			if hostile and under and d < 13.0 and not mn.combat.dead:
				want = to.normalized() * spd * 2.6
				if d < 1.4 and cd <= 0.0:
					cd = 1.4
					_bite(pl, 14.0 if kind == "moreia" else 10.0)
			else:
				if goal == Vector3.INF or global_position.distance_to(goal) < 1.5:
					goal = Vector3(randf_range(area.position.x, area.end.x), randf_range(mn.world2.SEA_FLOOR + 1.0, mn.world2.WATER_Y - 3.0), randf_range(area.position.y, area.end.y))
				want = (goal - global_position).normalized() * spd
			global_position += want * dt
			global_position.y = clampf(global_position.y, mn.world2.SEA_FLOOR + 0.6, mn.world2.WATER_Y - 1.2)
		else:
			var on_foot: bool = pl.vehicle == null and not pl.swimming
			if hostile and on_foot and d < 15.0 and not mn.combat.dead:
				want = Vector3(to.x, 0, to.z).normalized() * spd * 2.4
				if d < 1.5 and cd <= 0.0:
					cd = 1.3
					_bite(pl, 12.0)
			elif flee_t > 0.0 or (not hostile and on_foot and d < 4.5 and Vector2(pl.velocity.x, pl.velocity.z).length() > 3.0):
				flee_t = maxf(flee_t, 0.5)
				want = -Vector3(to.x, 0, to.z).normalized() * spd * 2.2
			else:
				if goal == Vector3.INF or Vector2(global_position.x - goal.x, global_position.z - goal.z).length() < 0.8:
					goal = Vector3(randf_range(area.position.x, area.end.x), 0, randf_range(area.position.y, area.end.y))
					cd = randf_range(0.0, 2.5)
				if cd < 0.0 or hostile:
					want = Vector3(goal.x - global_position.x, 0, goal.z - global_position.z).normalized() * spd
			var np := global_position + want * dt
			np.x = clampf(np.x, area.position.x, area.end.x)
			np.z = clampf(np.z, area.position.y, area.end.y)
			np.y = 0.02
			global_position = np
		if want.length() > 0.1:
			rotation.y = lerp_angle(rotation.y, atan2(want.x, want.z), minf(1.0, dt * 6.0))
			if water:
				mdl.position.y = sin(Time.get_ticks_msec() * 0.004) * 0.05
			else:
				mdl.position.y = absf(sin(Time.get_ticks_msec() * 0.012)) * 0.04

	func _bite(pl: Node3D, dmg: float) -> void:
		if water:
			mn.hp -= dmg
			mn.hud.flash = 0.25
			mn.audio.play("hit", global_position, -2.0)
			FX.blood_burst(mn, pl.global_position + Vector3(0, 0.6, 0), Vector3.UP, 10)
		else:
			mn.combat.melee_hit_player(dmg, global_position)
		mn.audio.play("boar" if mn.audio.sounds.has("boar") else "punch", global_position, 0.0)

func _model(kind: String) -> Node3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"javali":
			var br := Color(0.26, 0.18, 0.12)
			CM._ell(st, Vector3(0, 0.55, 0), Vector3(0.38, 0.36, 0.7), br)
			CM._box(st, Vector3(0.3, 0.3, 0.35), Vector3(0, 0.55, 0.7), br.darkened(0.1))
			CM._box(st, Vector3(0.16, 0.12, 0.1), Vector3(0, 0.48, 0.9), Color(0.45, 0.3, 0.25))
			for x in [-0.1, 0.1]:
				CM._box(st, Vector3(0.03, 0.12, 0.03), Vector3(x, 0.45, 0.88), Color(0.95, 0.92, 0.85))
				CM._box(st, Vector3(0.04, 0.04, 0.02), Vector3(x, 0.64, 0.87), Color(0.8, 0.1, 0.05))
			for p in [Vector3(-0.2, 0.2, 0.4), Vector3(0.2, 0.2, 0.4), Vector3(-0.2, 0.2, -0.4), Vector3(0.2, 0.2, -0.4)]:
				CM._box(st, Vector3(0.1, 0.4, 0.1), p, br.darkened(0.25))
		"caranguejo":
			var rd := Color(0.85, 0.25, 0.12)
			CM._ell(st, Vector3(0, 0.12, 0), Vector3(0.22, 0.08, 0.16), rd)
			for x in [-0.28, 0.28]:
				CM._ell(st, Vector3(x, 0.12, 0.16), Vector3(0.09, 0.05, 0.07), rd.lightened(0.1))
			for k in 3:
				for x in [-0.22, 0.22]:
					CM._box(st, Vector3(0.18, 0.025, 0.025), Vector3(x, 0.06, -0.08 + k * 0.08), rd.darkened(0.2))
		"tartaruga":
			CM._ell(st, Vector3(0, 0.22, 0), Vector3(0.45, 0.2, 0.55), Color(0.3, 0.45, 0.22))
			CM._ell(st, Vector3(0, 0.2, 0.62), Vector3(0.12, 0.1, 0.16), Color(0.55, 0.6, 0.35))
			for p in [Vector3(-0.38, 0.1, 0.35), Vector3(0.38, 0.1, 0.35), Vector3(-0.38, 0.1, -0.35), Vector3(0.38, 0.1, -0.35)]:
				CM._ell(st, p, Vector3(0.14, 0.05, 0.1), Color(0.55, 0.6, 0.35))
		"moreia":
			for k in 7:
				CM._ell(st, Vector3(sin(k * 0.9) * 0.08, 0, 0.9 - k * 0.3), Vector3(0.12, 0.14, 0.2), Color(0.32, 0.36, 0.15).darkened(k * 0.03))
			CM._box(st, Vector3(0.1, 0.04, 0.12), Vector3(0, -0.06, 1.05), Color(0.9, 0.85, 0.7))
		"barracuda":
			CM._ell(st, Vector3(0, 0, 0), Vector3(0.14, 0.18, 0.9), Color(0.7, 0.74, 0.78))
			CM._box(st, Vector3(0.02, 0.3, 0.25), Vector3(0, 0.0, -0.95), Color(0.45, 0.5, 0.55))
			CM._box(st, Vector3(0.02, 0.18, 0.15), Vector3(0, 0.2, 0.0), Color(0.45, 0.5, 0.55))
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	n.add_child(mi)
	return n

func spawn_animals() -> void:
	for a in animals:
		if is_instance_valid(a):
			a.queue_free()
	animals.clear()
	for r in W2.ISLETS:
		var inner: Rect2 = r.grow(-7.0)
		for spec in [["javali", 2, true, 90.0, 2.2], ["caranguejo", 4, false, 15.0, 1.0], ["tartaruga", 2, false, 40.0, 0.4]]:
			for i in spec[1]:
				_add_animal(spec[0], spec[2], spec[3], spec[4], inner, false)
		# fundo: perto do baú afundado desta ilha
		for ch in chests:
			if ch.under and ch.pos.distance_to(Vector3(r.get_center().x, ch.pos.y, r.get_center().y)) < 130.0:
				var ar := Rect2(ch.pos.x - 16.0, ch.pos.z - 16.0, 32.0, 32.0)
				_add_animal("moreia", true, 70.0, 1.6, ar, true, ch.pos)
				_add_animal("barracuda", true, 55.0, 2.6, ar, true, ch.pos)

func _add_animal(kind: String, hostile: bool, hp: float, spd: float, area: Rect2, water: bool, at := Vector3.INF) -> void:
	var a := Animal.new()
	a.kind = kind
	a.hostile = hostile
	a.hp = hp
	a.spd = spd
	a.area = area
	a.water = water
	a.mn = main
	a.mdl = _model(kind)
	a.add_child(a.mdl)
	add_child(a)
	if at != Vector3.INF:
		a.global_position = at + Vector3(randf_range(-6, 6), 2.0, randf_range(-6, 6))
	else:
		a.global_position = Vector3(randf_range(area.position.x, area.end.x), 0.02, randf_range(area.position.y, area.end.y))
	animals.append(a)

func alive_animals() -> Array:
	return animals.filter(func(a): return is_instance_valid(a) and not a.down)

func _physics_process(dt: float) -> void:
	if main == null or main.combat == null:
		return
	var pl: Node3D = main.player
	var pp := pl.global_position
	for a in animals:
		if is_instance_valid(a) and a.global_position.distance_squared_to(pp) < 140.0 * 140.0:
			a.tick(dt, pl)
	# baús voltam a ter tesouro depois de 20 min
	for ch in chests:
		if ch.open:
			ch.t += dt
			if ch.t > 1200.0 and ch.pos.distance_to(pp) > 80.0:
				ch.open = false
				ch.lid.rotation.x = 0.0
				ch.cash = int(ch.base * rng.randf_range(0.7, 1.3))
	# animais mortos somem e voltam quando o jogador está longe
	var any_dead := false
	for a in animals:
		if is_instance_valid(a) and a.down and a.dead_t > 40.0:
			any_dead = true
	if any_dead and _far_from_islets(pp):
		spawn_animals()

func _far_from_islets(pp: Vector3) -> bool:
	for r in W2.ISLETS:
		if Vector2(pp.x, pp.z).distance_to(r.get_center()) < 220.0:
			return false
	return true
