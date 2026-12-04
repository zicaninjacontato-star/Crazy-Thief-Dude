extends Node
## Lote 28b — Coleções:
##  · 15 RELÍQUIAS douradas escondidas (mirante, farol, helipontos, torre do aeroporto, túnel, embaixo
##    da via expressa, caverna da ilhota, base do exército, racha, terraço, fundo do mar, nascente do
##    riacho, quiosque da praia, cabine do DJ): $500 cada, todas = +$15.000.
##  · 5 CARROS RAROS escondidos (pintura única, motor nível 3): entrar = achado e vira seu (garagem).
##  · 12 LUGARES para FOTOGRAFAR com o celular (no centro da foto, perto e sem nada na frente): $300 cada,
##    todos = +$5.000.
## Lista em Pausa → COLEÇÕES. Save: chave "coll" {relics, cars, photos}.

const W2 := preload("res://scripts/world2.gd")
const CITY := preload("res://scripts/city.gd")

var main: Node3D
var relics: Array = []      # {id, area, pos, node, got, y_ok, up}
var cars: Array = []        # {id, name, kind, col, pos, yaw, node, got}
var places: Array = []      # {id, name, pos, got}
var _mat: StandardMaterial3D
var _t := 0.0

func setup(m: Node3D) -> void:
	main = m
	var cy = main.city
	var lh: Vector3 = preload("res://scripts/village.gd").lighthouse_pos()
	var bc: Vector2 = W2.BASE.get_center()
	var look := Vector3(-165, cy.hill_h(-165, 385), 385)
	var R := []
	R.append(["mirante", "Serra · no alto", look + Vector3(3.0, 1.2, 3.0), 3.0])
	R.append(["farol", "Vila do Farol · lá em cima", lh + Vector3(-3.9, 24.5, 0.0), 1.0])
	if not cy.hospital.is_empty():
		R.append(["heli_hosp", "Bem alto, onde pousa o resgate", cy.hospital.heli + Vector3(2.5, 0.9, 0.0), -1.0])
	if not cy.station.is_empty():
		R.append(["heli_pol", "Em cima da lei", cy.station.heli + Vector3(2.5, 0.9, 0.0), -1.0])
	R.append(["torre", "Aeroporto · lá em cima", Vector3(-279.0, 22.4, 32.0), -1.0])
	R.append(["tunel", "Debaixo da cidade", Vector3(CITY.TUN_X + 4.0, -6.0, 60.0), 1.5])
	R.append(["expressa", "À sombra da via expressa", Vector3(CITY.EXP_X, 1.0, -60.0), 2.0])
	var cv: Array = main.islets.caves if main.islets and not main.islets.caves.is_empty() else []
	if not cv.is_empty():
		R.append(["caverna", "Ilhota · escuro e úmido", cv[0][0] + Vector3(0.0, 1.0, 0.0), 1.2])
	R.append(["base", "Território do exército", Vector3(bc.x, 1.0, bc.y), 3.0])
	if not cy.race_lot.is_empty():
		R.append(["racha", "Onde os pegas começam", cy.race_lot.giver + Vector3(22.0, 0.0, -6.0), 3.0])
	if not cy.rooftops.is_empty():
		var rr: Rect2 = cy.rooftops[0].rect
		R.append(["terraco", "Festa nas alturas", Vector3(rr.position.x + 1.6, cy.rooftops[0].top.y + 1.0, rr.position.y + 1.6), 3.0])
	var sx: float = W2.ISLAND.end.x + 40.0
	R.append(["mar", "Fundo do mar · sul", Vector3(sx, main.world2.floor_y(sx) + 0.8, W2.ISLAND.get_center().y), -1.0])
	R.append(["nascente", "Onde o riacho nasce", Vector3(-103.0, cy.hill_h(-103, 330) + 1.0, 334.0), 4.0])
	if main.islets and main.islets.shop_pos != Vector3.ZERO:
		R.append(["quiosque", "Praia da ilhota", main.islets.shop_pos + Vector3(4.0, 0.0, 3.0), 3.0])
	if not cy.club.is_empty():
		R.append(["boate", "Atrás do som", cy.club.dj + Vector3(0.0, 0.85, 0.0), -1.0])
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(1.0, 0.78, 0.2)
	_mat.metallic = 1.0
	_mat.roughness = 0.25
	_mat.emission_enabled = true
	_mat.emission = Color(1.0, 0.65, 0.1)
	_mat.emission_energy_multiplier = 1.2
	for r in R:
		relics.append({"id": r[0], "area": r[1], "pos": r[2], "up": r[3], "y_ok": r[3] < 0.0, "got": false, "node": null})
	# carros raros
	cars = [
		{"id": "dourado", "name": "Dourado GT", "kind": "super", "col": Color(0.85, 0.62, 0.12), "pos": Vector3(-354.0, 0.8, -26.0), "yaw": PI * 0.5},
		{"id": "fantasma", "name": "Fantasma", "kind": "sport", "col": Color(0.02, 0.02, 0.03), "pos": lh + Vector3(-12.0, 0.8, 10.0), "yaw": 0.0},
		{"id": "serra", "name": "Rei da Serra", "kind": "offroad", "col": Color(0.28, 0.33, 0.14), "pos": Vector3(-82.0, cy.hill_h(-82, 414) + 1.0, 414.0), "yaw": PI},
		{"id": "classico", "name": "Clássico 69", "kind": "sedan", "col": Color(0.93, 0.86, 0.66), "pos": Vector3(-52.0, 0.8, -210.0), "yaw": PI * 0.5},
		{"id": "relampago", "name": "Relâmpago", "kind": "sportbike", "col": Color(0.1, 0.45, 1.0), "pos": cy.race_lot.giver + Vector3(-26.0, 0.7, 4.0) if not cy.race_lot.is_empty() else Vector3(-150, 0.7, 260), "yaw": 0.0},
	]
	for cc in cars:
		cc.got = false
		cc.node = null
	# lugares para fotografar
	var P := []
	P.append(["farol", "Farol da ilha", lh + Vector3(0, 10, 0)])
	P.append(["mirante", "Mirante da Serra", look + Vector3(0, 1.5, 0)])
	P.append(["torre", "Torre do aeroporto", Vector3(-279, 16, 32)])
	if not cy.hospital.is_empty():
		P.append(["hospital", "Hospital", cy.hospital.heli + Vector3(0, -4, 0)])
	if not cy.station.is_empty():
		P.append(["delegacia", "Delegacia", cy.station.front + Vector3(0, 4, 6)])
	if not cy.club.is_empty():
		P.append(["boate", "Boate Neon", cy.club.entry + Vector3(0, 4.5, 3.5)])
	P.append(["expressa", "Via expressa", Vector3(CITY.EXP_X, 9.5, 0)])
	P.append(["tunel", "Túnel", Vector3(CITY.TUN_X, -2.0, 262)])
	P.append(["base", "Base do exército", Vector3(bc.x, 4, bc.y)])
	P.append(["ponte", "Ponte do sul", Vector3(210, 4, -465)])
	if main.islets and main.islets.shop_pos != Vector3.ZERO:
		P.append(["quiosque", "Quiosque da ilhota", main.islets.shop_pos + Vector3(0, 2, 0)])
	if not cy.race_lot.is_empty():
		P.append(["racha", "Estacionamento do racha", cy.race_lot.giver + Vector3(0, 2, 12)])
	for p in P:
		places.append({"id": p[0], "name": p[1], "pos": p[2], "got": false})
	_build_relics()

func _build_relics() -> void:
	for r in relics:
		if r.node != null and is_instance_valid(r.node):
			r.node.queue_free()
		r.node = null
		if r.got:
			continue
		var n := Node3D.new()
		n.position = r.pos
		var base := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.16
		bm.bottom_radius = 0.2
		bm.height = 0.12
		bm.radial_segments = 8
		base.mesh = bm
		base.position.y = -0.32
		var body := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.08
		cm.bottom_radius = 0.14
		cm.height = 0.38
		cm.radial_segments = 8
		body.mesh = cm
		body.position.y = -0.08
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.11
		sm.height = 0.22
		sm.radial_segments = 8
		sm.rings = 4
		head.mesh = sm
		head.position.y = 0.2
		for mi in [base, body, head]:
			mi.material_override = _mat
			mi.visibility_range_end = 70.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(mi)
		main.add_child(n)
		r.node = n

# ---------------------------------------------------------------- save
func to_dict() -> Dictionary:
	return {"relics": relics.filter(func(r): return r.got).map(func(r): return r.id),
		"cars": cars.filter(func(c): return c.got).map(func(c): return c.id),
		"photos": places.filter(func(p): return p.got).map(func(p): return p.id)}

func from_dict(d: Dictionary) -> void:
	var rl: Array = d.get("relics", [])
	var cl: Array = d.get("cars", [])
	var pl: Array = d.get("photos", [])
	for r in relics:
		r.got = r.id in rl
	for c in cars:
		c.got = c.id in cl
	for p in places:
		p.got = p.id in pl
	_build_relics()
	spawn_cars()

func reset() -> void:
	from_dict({})

func count(list: Array) -> int:
	return list.filter(func(x): return x.got).size()

# ---------------------------------------------------------------- carros raros
## chamado ao povoar o mundo (abertura e depois de reiniciar): só os ainda não achados
func spawn_cars() -> void:
	for c in cars:
		if c.node != null and is_instance_valid(c.node) and not c.node.has_meta("owned"):
			main.cars.erase(c.node)
			c.node.queue_free()
		c.node = null
		if c.got:
			continue
		var car = main._spawn_car(c.pos, c.yaw, c.col, false, c.kind)
		car.set_meta("rare", c.id)
		car.unlocked = false
		c.node = car

var _near: Array = []
var _near_t := 0.0
func tick(dt: float) -> void:
	_t += dt
	var pp: Vector3 = main.player.global_position
	# otimização: só as relíquias perto (lista refeita 4×/s) giram e são testadas
	_near_t -= dt
	if _near_t <= 0.0:
		_near_t = 0.25
		_near = relics.filter(func(r): return not r.got and r.node != null and Vector2(r.pos.x - pp.x, r.pos.z - pp.z).length() < 140.0)
	for r in _near:
		if r.got or r.node == null:
			continue
		# altura pelo chão de verdade quando chega perto (o raio não enxerga o mundo no carregamento)
		if not r.y_ok:
			r.y_ok = true
			var g: float = main.ground_at(Vector3(r.pos.x, r.pos.y, r.pos.z), [], float(r.up))
			if g > -999.0 and absf(g - r.pos.y) < float(r.up) + 4.0:
				r.pos.y = g + 0.75
				r.node.position = r.pos
		r.node.rotation.y = _t * 1.6
		r.node.position.y = r.pos.y + sin(_t * 2.2) * 0.08
		if pp.distance_to(r.pos) < 1.7:
			_take_relic(r)
	var v = main.player.vehicle
	if v != null and v.has_meta("rare"):
		for c in cars:
			if c.node == v and not c.got:
				_take_car(c)

func _take_relic(r: Dictionary) -> void:
	r.got = true
	if r.node:
		r.node.queue_free()
		r.node = null
	main.money += 500
	main.audio.play("cash")
	var n := count(relics)
	if n == relics.size():
		main.money += 15000
		main.hud.banner("TODAS AS RELÍQUIAS! +$15.000", Color(1.0, 0.8, 0.2))
	else:
		main.hud.banner("RELÍQUIA %d/%d · +$500" % [n, relics.size()], Color(1.0, 0.8, 0.2))
	main.ui.save_game()

func _take_car(c: Dictionary) -> void:
	c.got = true
	var v = c.node
	v.remove_meta("rare")
	main.owned_cars.append({"kind": c.kind, "color": c.col.to_html(), "mods": {"engine": 3}, "rare": c.id})
	v.set_meta("owned", true)
	v.set_meta("oi", main.owned_cars.size() - 1)
	v.unlocked = true
	if main.TUNING:
		main.TUNING.apply(v, {"engine": 3})
	main.hud.banner("CARRO RARO: %s (%d/%d)" % [c.name.to_upper(), count(cars), cars.size()], Color(0.4, 0.9, 1.0))
	main.ui.save_game()

# ---------------------------------------------------------------- fotos de lugares
## chamado pelo celular ao tirar a foto: vale o lugar perto do centro da imagem e sem nada na frente
func on_photo(cam: Camera3D) -> void:
	var cp := cam.global_position
	var fwd := -cam.global_basis.z
	var best = null
	var best_a := 0.5
	for p in places:
		if p.got:
			continue
		var to: Vector3 = p.pos - cp
		var d := to.length()
		if d < 4.0 or d > 170.0:
			continue
		var a := fwd.angle_to(to / d)
		if a > best_a:
			continue
		var q := PhysicsRayQueryParameters3D.create(cp, p.pos, 1)
		var hit := main.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and cp.distance_to(hit.position) < d - 14.0:
			continue
		best = p
		best_a = a
	if best == null:
		return
	best.got = true
	main.money += 300
	var n := count(places)
	if n == places.size():
		main.money += 5000
		main.hud.banner("ÁLBUM COMPLETO! +$5.000", Color(0.5, 1.0, 0.6))
	else:
		main.hud.banner("FOTO: %s (%d/%d) · +$300" % [best.name, n, places.size()], Color(0.5, 1.0, 0.6))
	main.audio.play("cash")
	main.ui.save_game()

## texto da tela de coleções
func lines() -> Array:
	var out := []
	out.append(["RELÍQUIAS %d/%d  ($500 cada · todas +$15.000)" % [count(relics), relics.size()], Color(1.0, 0.8, 0.2)])
	for r in relics:
		out.append([("[X] " if r.got else "[  ] ") + ("Achada · " if r.got else "??? · ") + r.area, Color(0.6, 1.0, 0.6) if r.got else Color(0.75, 0.75, 0.78)])
	out.append(["CARROS RAROS %d/%d" % [count(cars), cars.size()], Color(0.4, 0.9, 1.0)])
	for c in cars:
		out.append([("[X] " + c.name) if c.got else "[  ] ???", Color(0.6, 1.0, 0.6) if c.got else Color(0.75, 0.75, 0.78)])
	out.append(["FOTOS DE LUGARES %d/%d  ($300 cada · todas +$5.000)" % [count(places), places.size()], Color(0.5, 1.0, 0.6)])
	for p in places:
		out.append([("[X] " if p.got else "[  ] ") + p.name, Color(0.6, 1.0, 0.6) if p.got else Color(0.75, 0.75, 0.78)])
	return out
