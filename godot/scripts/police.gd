extends Node
const Traffic := preload("res://scripts/traffic.gd")
## Nível de procurado e resposta da polícia por estrela (como na versão antiga):
## 1★ 1 viatura, policiais tentam prender (só atiram se você estiver armado/atirando)
## 2★ 2 viaturas, atiram
## 3★ 3 viaturas pretas + 1 SWAT (4 policiais com fuzil)
## 4★ + helicóptero da polícia com atirador
## 5★ 4 viaturas + 2 SWAT, mira melhor
## Fugir: fique fora da vista da polícia; as estrelas piscam e caem uma a uma.

const Cop := preload("res://scripts/cop.gd")
const Arcade := preload("res://scripts/arcade.gd")
const W := preload("res://scripts/weapons.gd")
const FX := preload("res://scripts/fx.gd")
const Tank := preload("res://scripts/tank.gd")
const Jet := preload("res://scripts/jet.gd")

var main: Node3D
var units: Array = []       # {car, kind, out, crew}
var cops: Array = []
var heli = null
var heli_cool := 1.0
var heli_cd := 0.0        # depois que os atiradores morrem, outro helicóptero só vem um tempo depois
var unseen := 0.0
var seen := true
var spawn_cd := 0.0
var bust_t := 0.0
var armed_t := 0.0          # >0: jogador sacou/atirou recentemente
var rng := RandomNumberGenerator.new()
var _mk: Marker3D
# busca: a polícia sabe onde você está (knows) ou procura numa zona em volta do último ponto conhecido
var knows := true
var search_pos := Vector3.ZERO
var last_known := Vector3.ZERO
const ZONE_R := 75.0
## zona de busca cresce com o nível de procurado (1★ 85 m … 5★ 185 m)
func zone_r() -> float:
	return 60.0 + clampi(main.wanted, 1, 5) * 25.0
var _sk: Marker3D
var _sw_t := 0.0
var army: Array = []        # tanques e caças (5 estrelas)
var patrol_cops: Array = []  # policiais a pé patrulhando (viram perseguidores com estrela)
var jet_cd := 0.0
var tank_cd := 3.0
var _out_i := 0
var boat_cd := 0.0
var sea_t := 0.0          # há quanto tempo o jogador procurado está no mar
var station_guards: Array = []

func setup(m: Node3D) -> void:
	main = m
	rng.seed = 404
	_mk = Marker3D.new()
	m.add_child(_mk)
	_sk = Marker3D.new()
	m.add_child(_sk)
	call_deferred("_spawn_station_guards")

func player_inside_station() -> bool:
	if main == null or main.city == null or main.city.station.is_empty():
		return false
	var p: Vector3 = main.player.global_position
	var f: Vector3 = main.city.station.front
	return absf(p.x - f.x) < 16.0 and p.z >= f.z + 0.4 and p.z <= f.z + 20.0 and p.y < 8.0

func _spawn_station_guards() -> void:
	if main.city.station.is_empty():
		return
	var f: Vector3 = main.city.station.front
	var patrols := [
		[f + Vector3(-4.0, 0.3, 3.0), f + Vector3(-4.0, 0.3, 5.5), f + Vector3(-1.5, 0.3, 5.5), f + Vector3(-1.5, 0.3, 3.0)],
		[f + Vector3(7.0, 0.3, 3.0), f + Vector3(7.0, 0.3, 5.5), f + Vector3(9.0, 0.3, 5.5), f + Vector3(9.0, 0.3, 3.0)],
		[f + Vector3(-2.0, 0.3, 13.0), f + Vector3(2.0, 0.3, 13.0), f + Vector3(2.0, 0.3, 16.0), f + Vector3(-2.0, 0.3, 16.0)]
	]
	for path in patrols:
		var cp := Cop.new()
		main.add_child(cp)
		cp.setup(rng.randi(), "cop")
		cp.global_position = path[0]
		cp.patrol = path
		cp.target = null
		cp.pref = 10.0
		cp.shot_player.connect(main.combat._on_cop_shot)
		cp.died.connect(_on_cop_down)
		station_guards.append(cp)

func clear() -> void:
	sea_t = 0.0
	for c in cops:
		if is_instance_valid(c) and not c.down:
			c.queue_free()
	cops.clear()
	for u in units:
		if is_instance_valid(u.car) and u.car != main.player.vehicle:
			main.cars.erase(u.car)
			u.car.queue_free()
	units.clear()
	for rbk in roadblocks:
		for c in rbk.cars:
			if is_instance_valid(c) and c != main.player.vehicle:
				main.cars.erase(c)
				c.queue_free()
	roadblocks.clear()
	perim_t = 0.0
	if heli and is_instance_valid(heli):
		main.cars.erase(heli)
		heli.queue_free()
	heli = null
	for a in army:
		if is_instance_valid(a):
			a.queue_free()
	army.clear()
	for c in patrol_cops:
		if is_instance_valid(c):
			c.queue_free()
	patrol_cops.clear()
	unseen = 0.0
	knows = true
	main.police_car = null

# ---------------------------------------------------------------- emboscadas
## bloqueio: com 3★+ e o jogador fugindo de carro, a polícia fecha a rua mais à frente com viaturas
## atravessadas e policiais atrás delas (montado longe e fora da vista)
var roadblocks: Array = []     # {cars, cops, pos, t}
var rb_cd := 18.0
var perim_t := 0.0
var _perim_said := false
func _roadblock_tick(dt: float, s: int, p: Node3D) -> void:
	var pv: Vector3 = main.player.vehicle.linear_velocity if main.player.vehicle else Vector3.ZERO
	pv.y = 0.0
	rb_cd -= dt
	if s >= 3 and knows and main.player.vehicle != null and pv.length() > 9.0 and rb_cd <= 0.0 and roadblocks.size() < 2:
		rb_cd = rng.randf_range(22.0, 34.0)
		_place_roadblock(p.global_position, pv.normalized())
	# desmonta: sem estrelas, ficou muito para trás ou velho — sempre longe dos olhos
	for rbk in roadblocks.duplicate():
		rbk.t += dt
		var d: float = rbk.pos.distance_to(p.global_position)
		if (s == 0 or d > 230.0 or rbk.t > 150.0) and hidden_from_player(rbk.pos) and d > 60.0:
			for c in rbk.cars:
				if is_instance_valid(c) and c != main.player.vehicle:
					main.cars.erase(c)
					c.queue_free()
			for cp in rbk.cops:
				if is_instance_valid(cp) and not cp.down and d > 80.0:
					cops.erase(cp)
					cp.queue_free()
			roadblocks.erase(rbk)
	# cerco: jogador escondido dentro de um prédio/telhado — metade fica cercando o lugar de longe
	var hiding: bool = main.player.vehicle == null and (main._indoor > 0.5 or main.player.global_position.y > 4.0) and knows and s >= 2
	perim_t = perim_t + dt if hiding else 0.0
	if perim_t > 5.0:
		if not _perim_said and main.voices:
			main.voices._radio("Central: suspeito dentro do prédio. Cerquem a área, ninguém sai!")
			_perim_said = true
		var k := 0
		for cp in cops:
			if not is_instance_valid(cp) or cp.down:
				continue
			k += 1
			if k % 2 == 0:
				cp.pref = 16.0          # segurando a saída a distância
	else:
		_perim_said = false

func _place_roadblock(pp: Vector3, dir: Vector3) -> void:
	var city = main.city
	var ext: float = city.extent()
	var axis_x: bool = absf(dir.x) > absf(dir.z)
	var fwd := Vector3(signf(dir.x), 0, 0) if axis_x else Vector3(0, 0, signf(dir.z))
	for dist in [150.0, 185.0, 120.0, 220.0]:
		var ahead: Vector3 = pp + fwd * dist
		var n: Vector2i = Traffic.node_at(ahead)
		var cpos := Vector3((n.x - city.N * 0.5) * city.CELL, 0, (n.y - city.N * 0.5) * city.CELL)
		if absf(cpos.x) > ext or absf(cpos.z) > ext:
			continue
		# a barreira fica antes do cruzamento, na rua por onde o jogador vem
		var bpos: Vector3 = cpos - fwd * 16.0
		# o jogador precisa estar na mesma rua (eixo) que a barreira
		var lateral: float = absf((pp - bpos).dot(Vector3(-fwd.z, 0, fwd.x)))
		if lateral > 9.0 or (bpos - pp).dot(fwd) < 80.0:
			continue
		# fora da vista, ou bem longe (numa reta não há onde esconder: monta a ≥140 m, no fim da avenida)
		if not hidden_from_player(bpos + Vector3(0, 1, 0)) and bpos.distance_to(main.cam.global_position) < 140.0:
			continue
		var perp := Vector3(-fwd.z, 0, fwd.x)
		var rbk := {"cars": [], "cops": [], "pos": bpos, "t": 0.0}
		for k in 3:
			var cp0: Vector3 = bpos + perp * (k - 1) * 4.7 + Vector3(0, 0.8, 0)
			var c = main._spawn_car(cp0, atan2(perp.x, perp.z) + (0.25 if k == 1 else -0.2), Color(0.92, 0.92, 0.93), true)
			if main.wanted >= 3 and k != 1:
				c.paint_black()
			c.parked = true
			c.beacon = true
			c.siren_on = false
			c.unlocked = false
			c.set_meta("roadblock", true)
			rbk.cars.append(c)
		for k in 2 + mini(2, main.wanted - 3):
			var cp := Cop.new()
			main.add_child(cp)
			cp.setup(rng.randi(), "swat" if main.wanted >= 4 and k == 0 else "cop")
			cp.global_position = bpos + fwd * 3.5 + perp * (k - 0.5) * 3.0 + Vector3(0, 0.3, 0)
			cp.target = main.player
			cp.pref = 14.0
			cp.shot_player.connect(main.combat._on_cop_shot)
			cp.died.connect(_on_cop_down)
			cops.append(cp)
			rbk.cops.append(cp)
		roadblocks.append(rbk)
		if main.voices:
			main.voices._radio("Central: bloqueio montado à frente do suspeito. Fechem a rua!")
		return

func on_crime() -> void:
	unseen = 0.0
	seen = true
	# Policiais da delegacia entram em combate quando o crime acontece dentro do prédio.
	if player_inside_station():
		for cp in station_guards:
			if is_instance_valid(cp) and not cp.down:
				cp.target = main.player
				cp.searching = false

func _los(a: Vector3, b: Vector3, self_body) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var ex: Array = [main.player.get_rid()]
	if main.player.vehicle:
		ex.append(main.player.vehicle.get_rid())
	if self_body is CollisionObject3D:
		ex.append(self_body.get_rid())
	q.exclude = ex
	return main.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## algum policial/viatura vê este ponto?
func seen_by_cop(pos: Vector3) -> bool:
	if main.ai_ignore:
		return false
	for cp in cops:
		if is_instance_valid(cp) and not cp.down and cp.global_position.distance_to(pos) < 30.0:
			return true
	for u in units:
		if is_instance_valid(u.car) and u.car.global_position.distance_to(pos) < 40.0:
			return true
	# Lote 47: patrulha a pé e viaturas de patrulha no trânsito também veem o crime
	for cp in patrol_cops:
		if is_instance_valid(cp) and not cp.down and cp.global_position.distance_to(pos) < 30.0:
			return true
	for c in main.cars:
		if is_instance_valid(c) and c.get("police") == true and not c.dead and c.has_meta("patrol") and c.global_position.distance_to(pos) < 35.0:
			return true
	return false

## há polícia passando perto (patrulha a pé, viatura de patrulha no trânsito, unidades)?
func cop_near(pos: Vector3, r: float) -> bool:
	for cp in cops + patrol_cops:
		if is_instance_valid(cp) and not cp.down and cp.global_position.distance_to(pos) < r:
			return true
	for u in units:
		if is_instance_valid(u.car) and u.car.global_position.distance_to(pos) < r:
			return true
	for c in main.cars:
		if is_instance_valid(c) and c.get("police") == true and not c.get("dead") and c != main.player.vehicle and c.global_position.distance_to(pos) < r:
			return true
	return false

func is_unit_car(c) -> bool:
	for u in units:
		if u.car == c and (not u.out or u.crew > 0):
			return true
	return c == heli

func tick(dt: float) -> void:
	if main.wanted == 0 and units.is_empty() and cops.is_empty() and heli == null and army.is_empty() and roadblocks.is_empty():
		main.police_car = null
		return            # sem polícia em campo: nada a fazer
	cops = cops.filter(func(c): return is_instance_valid(c))
	units = units.filter(func(u): return is_instance_valid(u.car) and not u.car.dead)
	armed_t -= dt
	var s: int = main.wanted
	var p: Node3D = main.player.vehicle if main.player.vehicle else main.player
	var pp: Vector3 = p.global_position
	# sem saber onde você está: as unidades vasculham pontos da zona amarela
	# a polícia só "sabe" onde você está enquanto alguém te vê (senão vai até o último lugar visto)
	if (knows and seen) or main.wanted >= 5:
		last_known = pp
	else:
		_sw_t -= dt
		if _sw_t <= 0.0:
			_sw_t = 7.0
			var a := rng.randf() * TAU
			_sk.global_position = search_pos + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, zone_r() * 0.8)
	var real_p := p
	if not knows and main.wanted < 5:
		p = _sk
		pp = _sk.global_position
	elif not seen and main.wanted < 5:
		# sabe quem você é, mas não está te vendo agora: vai até onde te viram por último
		_sk.global_position = last_known
		p = _sk
		pp = last_known
	# viatura mais próxima (sirene e minimapa)
	var near = null
	var nd := 1e9
	for u in units:
		if u.car == main.player.vehicle or u.car.get("siren_on") == false:
			continue          # só viaturas com a sirene ligada tocam (equipe fora = só o giroflex)
		var d: float = u.car.global_position.distance_to(pp)
		if d < nd:
			nd = d
			near = u.car
	main.police_car = near
	_roadblock_tick(dt, s, real_p)
	if s == 0:
		_retreat(pp)
		return
	_activate_patrols(pp)
	var want_cars: int = [0, 1, 2, 3, 3, 4][s]
	var want_moto: int = 0 if s < 2 else 1
	var want_swat: int = 0 if s < 3 else (1 if s < 5 else 1)
	var want_arm: int = 2 if s >= 5 else 0
	var n_car := units.filter(func(u): return u.kind == "car").size()
	var n_swat := units.filter(func(u): return u.kind == "swat").size()
	spawn_cd -= dt
	if spawn_cd <= 0.0:
		if n_car < want_cars:
			_spawn_unit("car", s, pp)
			spawn_cd = 2.5
		elif units.filter(func(u): return u.kind == "moto").size() < want_moto:
			_spawn_unit("moto", s, pp)
			spawn_cd = 2.5
		elif n_swat < want_swat:
			_spawn_unit("swat", s, pp)
			spawn_cd = 4.0
		elif units.filter(func(u): return u.kind == "armored").size() < want_arm:
			_spawn_unit("armored", s, pp)
			spawn_cd = 4.0
	# 3★+ e o jogador no mar: lanchas da polícia
	# fugiu para o mar (qualquer estrela): lanchas e helicóptero aparecem aos poucos
	var in_sea: bool = main.world2.is_water(pp.x, pp.z) and main.world2.sea_dist(pp.x, pp.z) > 8.0
	sea_t = sea_t + dt if in_sea else maxf(0.0, sea_t - dt * 2.0)
	# 1ª lancha depois de 4 s no mar, 2ª aos 25 s, 3ª aos 55 s (mais cedo com mais estrelas)
	var want_boats := 0
	if in_sea:
		for th in [4.0, 25.0, 55.0]:
			if sea_t * (1.0 + (s - 1) * 0.35) > th:
				want_boats += 1
		want_boats = mini(want_boats, 1 + s / 2)
	if in_sea and units.filter(func(u): return u.kind == "boat").size() < want_boats and boat_cd <= 0.0:
		_spawn_boat(pp)
		boat_cd = 6.0
	boat_cd -= dt
	heli_cd -= dt
	var sea_heli := in_sea and sea_t > 35.0 / (1.0 + (s - 1) * 0.35)
	if (s >= 3 or sea_heli) and heli_cd <= 0.0 and (heli == null or not is_instance_valid(heli) or heli.dead):
		if heli == null or not is_instance_valid(heli):
			_spawn_heli(pp)
	if heli and is_instance_valid(heli):
		# helicóptero: devagar até 4★ (dá para fugir); no máximo de estrelas, a toda velocidade
		# (Lote 40) perto acompanha a velocidade do jogador (antes 12 m/s: ficava para trás de carro)
		var pspd: float = main.player.vehicle.linear_velocity.length() if main.player.vehicle else main.player.velocity.length()
		# Lote 46: mais devagar (era até 30, 34 a 5★)
		heli.ai_speed = 26.0 if s >= 5 else clampf(pspd * 0.95 + 2.0, 11.0, 22.0)
	_army_tick(dt, s, real_p.global_position)
	_units_tick(dt, s, p, pp)
	_cops_tick(dt, s, p)
	for cp in cops:
		cp.searching = not knows
	_heli_tick(dt, s, p)
	_visibility(dt, s, real_p.global_position)
	if knows:
		_bust(dt, s, real_p.global_position)

## o ponto está fora da vista do jogador? (atrás da câmera, fora do quadro ou escondido atrás de prédio)
func hidden_from_player(p: Vector3) -> bool:
	var cam: Camera3D = main.cam
	if cam.is_position_behind(p) or not cam.is_position_in_frustum(p):
		return true
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, p + Vector3(0, 1.2, 0), 1)
	var r := main.get_world_3d().direct_space_state.intersect_ray(q)
	return not r.is_empty() and r.collider is StaticBody3D

## ponto numa rua da grade longe do jogador e SEMPRE fora da vista (nada nasce na frente dele)
func _spawn_point(pp: Vector3, min_d := 90.0) -> Array:
	if _rural(pp):
		return _village_point(pp, min_d)
	var city = main.city
	var ext: float = city.extent() - 6.0
	var best := []
	var best_score := -1e9
	for k in 24:
		var road: float = (rng.randi_range(0, city.N) - city.N * 0.5) * city.CELL
		var along := clampf((pp.z if k % 2 == 0 else pp.x) + rng.randf_range(-160.0, 160.0), -ext, ext)
		var lane: float = 3.2 if (k / 2) % 2 == 0 else -3.2      # numa faixa, nunca no eixo (pilares)
		var pos := Vector3(road + lane, 0.8, along) if k % 2 == 0 else Vector3(along, 0.8, road + lane)
		var d := Vector2(pos.x - pp.x, pos.z - pp.z).length()
		var score := -absf(d - (min_d + 30.0))
		if d < min_d:
			score -= 200.0
		if not hidden_from_player(pos):
			score -= 400.0
		if _crowded(pos):
			score -= 150.0
		if score > best_score:
			best_score = score
			best = [pos, atan2(pp.x - pos.x, pp.z - pos.z)]
	return _on_ground(best)

## Lote 54: a viatura nasce apoiada no chão de verdade (antes y fixo 0,8: em rua mais baixa/alta ou
## congelada logo ao nascer ela ficava parada no ar)
func _on_ground(best: Array) -> Array:
	if best.is_empty():
		return best
	var p: Vector3 = best[0]
	p.y = main.ground_at(Vector3(p.x, 0.8, p.z), [], 3.0) + 0.75
	best[0] = p
	return best

## ponto de rua dentro da vila, fora da vista e o mais longe possível do jogador
func _village_point(pp: Vector3, min_d: float) -> Array:
	var V := preload("res://scripts/village.gd")
	var rc: Rect2 = V.RING
	var best := []
	var best_score := -1e9
	for k in 24:
		var t := rng.randf()
		var pos: Vector3
		match k % 5:
			0: pos = Vector3(lerpf(rc.position.x, rc.end.x, t), 0.8, rc.end.y + 2.0)
			1: pos = Vector3(lerpf(rc.position.x, rc.end.x, t), 0.8, rc.position.y - 2.0)
			2: pos = Vector3(rc.position.x + 2.0, 0.8, lerpf(rc.position.y, rc.end.y, t))
			3: pos = Vector3(rc.end.x - 2.0, 0.8, lerpf(rc.position.y, rc.end.y, t))
			_: pos = Vector3(V.MAIN_X - 2.0, 0.8, lerpf(-530.0, -695.0, t))
		var dd := Vector2(pos.x - pp.x, pos.z - pp.z).length()
		# perto do jogador (a vila é pequena), mas nunca à vista e nunca em cima de outra viatura
		var score := -absf(dd - (min_d + 25.0)) - (0.0 if hidden_from_player(pos) else 400.0) - (200.0 if dd < minf(min_d, 60.0) else 0.0) - (150.0 if _crowded(pos) else 0.0)
		if score > best_score:
			best_score = score
			best = [pos, atan2(pp.x - pos.x, pp.z - pos.z)]
	return _on_ground(best)

## de onde sai o reforço: a garagem da delegacia (o normal); se a delegacia está muito longe, uma
## viatura "que já estava na rua" aparece longe e fora da vista
func dispatch_point(pp: Vector3) -> Array:
	# na Vila do Farol a polícia sai do posto policial da vila
	# (Lote 38) na vila: viaturas aparecem em ruas perto do jogador, fora da vista e espalhadas
	# (antes todas saíam do posto e se embolavam na porta)
	if _rural(pp):
		return _village_point(pp, 55.0)
	var st: Dictionary = main.city.station
	if not st.is_empty():
		var g: Vector3 = st.garage_out
		var gd := Vector2(g.x - pp.x, g.z - pp.z).length()
		if gd < 320.0 and gd > 70.0 and hidden_from_player(g):
			for k in 3:
				_out_i += 1
				var gp := g + Vector3(((_out_i % 3) - 1) * 4.0, 0, 0)
				if not _crowded(gp, 5.0):
					return [gp, 0.0]
	return _spawn_point(pp, 110.0)

## já tem viatura/policial ali? (evita nascer um em cima do outro)
func _crowded(pos: Vector3, r := 9.0) -> bool:
	for u in units:
		if is_instance_valid(u.car) and u.car.global_position.distance_squared_to(pos) < r * r:
			return true
	for c in main.cars:
		if is_instance_valid(c) and c is VehicleBody3D and c.global_position.distance_squared_to(pos) < r * r * 0.5:
			return true
	return false

## viatura da vila: segue o GPS pelas ruas da vila (a navegação da polícia só conhece a grade da cidade)
func _rural_drive(u: Dictionary, c, goal: Vector3, lead: Vector3, d: float, vmax: float, dt: float) -> void:
	u.rp_t = u.get("rp_t", 0.0) - dt
	if u.rp_t <= 0.0 or not u.has("rp"):
		u.rp_t = 2.5
		u.rp = main.route_path(main.road_snap(c.global_position), main.road_snap(goal))
		u.rp_i = 1
	var rp: PackedVector3Array = u.rp
	if d < 22.0 or rp.size() < 2 or u.rp_i >= rp.size():
		main.missions.drive_to(c, lead, lead, vmax)
		return
	var tgt: Vector3 = rp[u.rp_i]
	if Vector2(tgt.x - c.global_position.x, tgt.z - c.global_position.z).length() < 7.0:
		u.rp_i += 1
		if u.rp_i >= rp.size():
			return
		tgt = rp[u.rp_i]
	main.missions.drive_to(c, tgt, rp[mini(u.rp_i + 1, rp.size() - 1)], minf(vmax, 18.0))

func _rural(pp: Vector3) -> bool:
	return main.city.village.has("police") and preload("res://scripts/village.gd").in_village(pp)

func _spawn_unit(kind: String, s: int, pp: Vector3) -> void:
	var t0 := Time.get_ticks_usec()
	_spawn_unit2(kind, s, pp)
	if main._spk_on:
		print("SPKD unit ", kind, " ms=", (Time.get_ticks_usec() - t0) / 1000.0)

func _spawn_unit2(kind: String, s: int, pp: Vector3) -> void:
	# reforços saem da garagem da delegacia, um atrás do outro (nunca do nada perto do jogador)
	var sp := _on_ground(dispatch_point(pp))
	var c
	if kind == "swat":
		c = main._spawn_car(sp[0], sp[1], Color(0.06, 0.06, 0.07), false, "suv")
		c.make_police()
		c.siren_on = true
		c.max_engine = 7400.0
	elif kind == "moto":
		c = main._spawn_car(sp[0], sp[1], Color(0.92, 0.92, 0.93), false, "moto")
		c.make_police()
		c.siren_on = true
	elif kind == "armored":
		# carro-forte da polícia: blindado, pesado, 4 policiais de armadura
		c = main._spawn_car(sp[0], sp[1], Color(0.18, 0.2, 0.16), false, "pickup")
		c.make_police()
		c.siren_on = true
		c.max_engine = 9000.0
		c.mass = 3200.0
		c.hp = 420.0
	elif kind == "car" and _rural(pp):
		# viatura da roça: picape velha branca e verde com giroflex
		c = main._spawn_car(sp[0], sp[1], Color(0.86, 0.86, 0.8), false, "pickup")
		c.make_police()
		c.set_meta("rural", true)
		c.siren_on = true
		c.max_engine = 5200.0
	else:
		c = main._spawn_car(sp[0], sp[1], Color(0.92, 0.92, 0.93), true)
		c.max_engine = 6600.0 + s * 300.0
		if s >= 3:
			c.paint_black()
	units.append({"car": c, "kind": kind, "out": false, "crew": 4 if kind in ["swat", "armored"] else (1 if kind == "moto" else 2)})
	main.traffic_sys._driver({"car": c})       # motorista visível (vira policial a pé ao descer)
	add_partner(c)

func _spawn_heli(pp: Vector3) -> void:
	# o helicóptero parado no heliponto da delegacia decola (se ainda estiver lá, inteiro e vazio)
	var parked = null
	var pad_busy := false
	var st_far: bool = main.city.station.is_empty() or Vector2(main.city.station.heli.x - pp.x, main.city.station.heli.z - pp.z).length() > 260.0
	if not st_far:
		for c in main.cars:
			if is_instance_valid(c) and c.has_meta("station_heli") and c.global_position.distance_to(main.city.station.heli) < 5.0:
				pad_busy = true
				if not c.dead and c != main.player.vehicle and c.get("driver") == null:
					parked = c
				break
	var h = parked
	if h != null:
		h.remove_meta("station_heli")
	else:
		h = Arcade.new()
		h.police = true
		main.add_child(h)
		h.setup("heli", Color(0.1, 0.18, 0.45))
		var a := rng.randf() * TAU
		h.global_position = pp + Vector3(cos(a) * 120.0, 60.0, sin(a) * 120.0)
		for k in 8:
			if hidden_from_player(h.global_position):
				break
			a += TAU / 8.0
			h.global_position = pp + Vector3(cos(a) * 120.0, 60.0, sin(a) * 120.0)
		if not st_far:
			# decola do heliponto da delegacia (acima dele se o heliponto estiver ocupado)
			h.global_position = main.city.station.heli + (Vector3(0, 14, 0) if pad_busy else Vector3.ZERO)
		h.world2 = main.world2
		h.destroyed.connect(main._on_vehicle_destroyed)
		main.cars.append(h)
	h.hp = 900.0
	h.rotor_hp = 520.0
	h.pilot_hp = 350.0
	h.ai_mode = "follow"
	h.ai_target = main.player
	h.add_gunners()
	main.seat_npc(h)          # piloto visível na cabine
	heli = h

## Lote 49: no máximo PHYS_MAX viaturas com física completa (VehicleBody3D acordado) na perseguição.
## As outras, se estiverem longe (>PHYS_FAR m) e fora da vista, ficam congeladas na "fila" (sem física
## nem IA). Quando uma entra entre as PHYS_MAX mais perto ela acorda; se a fila a deixou muito longe
## (>170 m), reaparece numa rua fora da vista a ~90 m (como um reforço chegando). Viatura que o jogador
## vê nunca congela. Recalculado 2×/s.
const PHYS_MAX := 4
const PHYS_FAR := 110.0
var _cap_t := 0.0
func _phys_cap(dt: float, pp: Vector3) -> void:
	_cap_t -= dt
	if _cap_t > 0.0:
		return
	_cap_t = 0.5
	var land: Array = []
	for k in range(units.size()):
		var u: Dictionary = units[k]
		var c = u.car
		if u.out or u.kind == "boat" or not is_instance_valid(c) or c.dead or c == main.player.vehicle or not (c is VehicleBody3D):
			if is_instance_valid(c) and c.get("hold_pol") == true:
				c.hold_pol = false
				c.freeze = false
			u.hold = false
			continue
		land.append([c.global_position.distance_squared_to(pp), u])
	land.sort_custom(func(a, b): return a[0] < b[0])
	for i in land.size():
		var u: Dictionary = land[i][1]
		var c = u.car
		var d: float = sqrt(land[i][0])
		var want: bool = i >= PHYS_MAX and d > PHYS_FAR and hidden_from_player(c.global_position)
		# só congela parada no chão (congelar no ar = viatura "pendurada" até alguém chegar perto)
		if want and not u.get("hold", false) and not (c.has_method("resting") and c.resting()):
			want = false
		if want and not u.get("hold", false):
			u.hold = true
			c.hold_pol = true
			c.throttle = 0.0
		elif not want and u.get("hold", false):
			u.hold = false
			c.hold_pol = false
			c.freeze = false
			u.pg_t = 0.0
			u.stk = 0.0
			if d > 170.0:
				var sp: Array = _spawn_point(pp, 90.0)
				if not sp.is_empty():
					c.global_position = sp[0]
					c.rotation = Vector3(0, sp[1], 0)
					c.linear_velocity = Vector3.ZERO
					c.angular_velocity = Vector3.ZERO
					u.nav = {}

func _units_tick(dt: float, s: int, p: Node3D, pp: Vector3) -> void:
	var pv: Vector3 = main.player.vehicle.linear_velocity if main.player.vehicle else main.player.velocity
	_phys_cap(dt, pp)
	for k in units.size():
		var u = units[k]
		var c = u.car
		if c == main.player.vehicle:
			continue
		if u.get("hold", false):
			continue          # na fila (congelada, longe e fora da vista)
		# moto da polícia: batida forte, tiro ou moto tombada → o policial voa (ragdoll)
		if u.kind == "moto" and not u.out and not u.get("fell", false) and is_instance_valid(c):
			var hit_hard: bool = c.get_meta("last_crash", 0.0) > 7.0
			if hit_hard or c.hp < 72.0 or c.down or c.dead:
				_moto_fall(u, c)
				continue
		var d: float = c.global_position.distance_to(pp)
		var on_foot: bool = main.player.vehicle == null
		if not u.out:
			# segue as ruas até perto; perto, mira à frente do jogador (bate) ou pelos lados (encurrala)
			c.ai_target = null
			if not u.has("nav"):
				u.nav = {}
			var lead: Vector3 = pp + pv * clampf(d / 22.0, 0.0, 1.1)
			if pv.length() > 3.0 and d > 10.0:
				var side := Vector3(-pv.z, 0, pv.x).normalized()
				lead += side * (5.0 if k % 2 == 0 else -5.0) * clampf((d - 10.0) / 20.0, 0.0, 1.0)
			# jogador a pé: chega devagar (não atropela), para perto e a equipe desce
			var vmax: float = 30.0 if u.kind == "car" else 26.0
			if on_foot:
				vmax = clampf((d - 9.0) * 0.8, 2.0, vmax)
			if u.kind == "boat":
				_boat_chase(u, dt, s, pp, d)
				continue
			# jogador fora da rua (a pé num lote, dentro de prédio, no quintal): a viatura vai só até o
			# ponto da rua mais perto dele e para ali (antes mirava direto nele e entrava em prédio/parede)
			var goal: Vector3 = pp
			var snap: Vector3 = main.road_snap(pp)
			var off_road: bool = Vector2(snap.x - pp.x, snap.z - pp.z).length() > 7.0
			if off_road:
				goal = Vector3(snap.x, pp.y, snap.z)
				lead = goal
			var dg: float = Vector2(goal.x - c.global_position.x, goal.z - c.global_position.z).length()
			if on_foot:
				vmax = clampf((dg - 8.0) * 0.7 if not off_road else (dg - 2.0) * 0.8, 0.0, vmax)
			# A perseguição mantém a física das viaturas a 40 Hz, mas distribui o cálculo
			# de rota/steering em dois grupos. O delta acumulado evita desacelerar a IA.
			var chase_dt: float = u.get("chase_acc", 0.0) + dt
			if (Engine.get_physics_frames() + k) % 2 == 0:
				u.chase_acc = 0.0
				if c.has_meta("rural") and _rural(c.global_position):
					_rural_drive(u, c, goal, lead, d, vmax, chase_dt)
				else:
					main.traffic_sys.chase(c, goal, lead, u.nav, chase_dt, vmax)
			else:
				u.chase_acc = chase_dt
			# travada de verdade (parede, pilar, prédio, outro carro) e longe: some e volta pela rua fora da vista.
			# Mede o PROGRESSO a cada 5 s (antes só contava "parada": a viatura que ia e voltava em
			# manobra presa num pilar nunca era reposicionada e a polícia "sumia")
			u.pg_t = u.get("pg_t", 0.0) + dt
			if u.pg_t > 5.0:
				var moved: float = c.global_position.distance_to(u.get("pg_p", c.global_position + Vector3(99, 0, 0)))
				u.pg_p = c.global_position
				u.pg_t = 0.0
				u.stk = u.get("stk", 0.0) + 5.0 if (moved < 6.0 and d > 22.0) else 0.0
			if u.get("stk", 0.0) >= 5.0 and (hidden_from_player(c.global_position) or (u.stk >= 15.0 and d > 60.0)):
				u.stk = 0.0
				var sp: Array = _spawn_point(pp, 90.0)
				if not sp.is_empty():
					c.global_position = sp[0]
					c.rotation = Vector3(0, sp[1], 0)
					c.linear_velocity = Vector3.ZERO
					c.angular_velocity = Vector3.ZERO
					u.nav = {}
			# parou no ponto da rua mais perto do jogador escondido: desce e vai a pé
			if off_road and dg < 7.0 and c.linear_velocity.length() < 1.5 and d < 70.0:
				u.stop_t = u.get("stop_t", 0.0) + dt
				if u.stop_t > 0.6:
					_crew_out(u, s)
					continue
			# só desce quando a viatura já parou perto do jogador
			var cs: float = c.linear_velocity.length()
			if d < 16.0 and cs < 1.6 and (on_foot or pv.length() < 4.0):
				u.stop_t = u.get("stop_t", 0.0) + dt
				if u.stop_t > 0.35:
					_crew_out(u, s)
			elif (d < 30.0 or (main.player.swimming and d < 150.0)) and cs < 2.5 and on_foot:
				u.stop_t = u.get("stop_t", 0.0) + dt
				if u.stop_t > 2.5:
					_crew_out(u, s)          # travou perto (ou na beira do mar): desce mesmo assim
			else:
				u.stop_t = maxf(0.0, u.get("stop_t", 0.0) - dt * 0.5)
		else:
			c.ai_target = null
			c.throttle = 0.0
			c.brake_in = 1.0
			c.steer_in = 0.0
			# jogador fugiu de carro: a equipe volta e a viatura retoma
			if not on_foot and d > 45.0:
				for cp in cops.duplicate():
					if is_instance_valid(cp) and cp.unit == c and not cp.down:
						cp.queue_free()
						cops.erase(cp)
				u.out = false
				c.brake_in = 0.0
				if "siren_on" in c:
					c.siren_on = true

## Lote 45: tiro no policial que dirige. Moto: cai com dano (morre se o tiro for forte);
## viatura: o motorista morre, cai na buzina e o carro segue desgovernado até parar
func shoot_driver(c, dmg: float) -> bool:
	for u in units:
		if u.car != c:
			continue
		cop_attacked(c.global_position)
		if c.kind == "moto":
			if u.get("fell", false):
				return true
			_moto_fall(u, c, dmg)
			return true
		if u.out:
			return true
		var dn = c.get_meta("drv_node") if c.has_meta("drv_node") else null
		c.remove_meta("drv_node")
		units.erase(u)
		c.siren_on = false
		c.beacon = true
		c.ai_target = null
		if dn != null and is_instance_valid(dn):
			dn.slumped = true
			dn.animate(0, 0)
		main.traffic_sys.drifting.append({"car": c, "t": 0.0, "st": rng.randf_range(-0.6, 0.6), "drv": dn, "cols": [], "horn": rng.randf_range(3.0, 6.0)})
		if c.has_meta("pas_node"):
			main.get_tree().create_timer(2.2).timeout.connect(func(): partner_out(c))
		return true
	return false

## policial cai da moto: corpo em ragdoll com a velocidade da moto; levanta depois e continua a pé
func _moto_fall(u: Dictionary, c, shot := 0.0) -> void:
	u.fell = true
	u.out = true
	var vel: Vector3 = c.linear_velocity
	var pos: Vector3 = c.global_position + Vector3(0, 1.1, 0)
	if c.has_meta("drv_node"):
		var dn = c.get_meta("drv_node")
		if is_instance_valid(dn):
			dn.queue_free()
		c.remove_meta("drv_node")
	c.throttle = 0.0
	c.ai_target = null
	# moto caída: sirene e giroflex desligam (antes ficava tocando para sempre no chão)
	c.siren_on = false
	c.beacon = false
	if c.has_method("fall_over"):
		c.fall_over()
	var cp := Cop.new()
	main.add_child(cp)
	cp.setup(rng.randi(), "cop")
	cp.global_position = pos
	cp.unit = null
	cp.shot_player.connect(main.combat._on_cop_shot)
	cp.died.connect(_on_cop_down)
	cops.append(cp)
	var sev := vel.length()
	main.audio.play("hit", pos, 2.0)
	if shot > 0.0:
		# tiro: cai da moto ferido (e morre se o tiro for forte ou a vida acabar)
		cp.hp -= shot * 1.4
		if cp.hp <= 0.0 or rng.randf() < 0.35:
			cp.hit(null, vel + Vector3(0, 2.0, 0), main.gore)
		else:
			cp.knock(vel * 0.9 + Vector3(0, 2.0, 0))
		return
	if sev > 15.0:
		cp.hit(null, vel * 1.1 + Vector3(0, 3.0, 0), main.gore)      # rápido demais: morre na queda
	else:
		cp.knock(vel * 1.05 + Vector3(0, 2.5, 0))

func _crew_out(u: Dictionary, s: int) -> void:
	u.out = true
	var c = u.car
	if "siren_on" in c:
		c.siren_on = false
		c.beacon = true     # desceram: o som para, o giroflex continua piscando
	c.ai_target = null
	c.throttle = 0.0
	c.brake_in = 1.0
	# o motorista que estava sentado vira um dos policiais que descem (não fica ninguém "preso" lá dentro)
	if c.has_meta("pas_node"):
		var pn = c.get_meta("pas_node")
		if is_instance_valid(pn):
			pn.queue_free()
		c.remove_meta("pas_node")
	if c.has_meta("drv_node"):
		var dn = c.get_meta("drv_node")
		if is_instance_valid(dn):
			dn.queue_free()
		c.remove_meta("drv_node")
	if c.has_method("set_door"):
		c.set_door(1.0)
	main.audio.play("door", c.global_position)
	var n: int = u.crew
	for i in n:
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var back: float = (i / 2) * 1.6
		var pos: Vector3 = c.global_position + c.global_transform.basis.x * (c.body_size.x * 0.5 + 0.7) * side - c.global_transform.basis.z * back + Vector3(0, 0.2, 0)
		main.get_tree().create_timer(0.15 + i * 0.35).timeout.connect(func():
			if not is_instance_valid(c) or main.wanted == 0:
				return
			var cp := Cop.new()
			main.add_child(cp)
			cp.setup(rng.randi(), "rural" if c.has_meta("rural") else {"swat": "swat", "armored": "heavy", "army": "soldier"}.get(u.kind, "cop"))
			cp.global_position = pos
			cp.body.rotation.y = atan2(c.global_transform.basis.x.x * side, c.global_transform.basis.x.z * side)
			cp.unit = c
			cp.shot_player.connect(main.combat._on_cop_shot)
			cp.died.connect(func(_x): u.crew -= 1)
			cp.died.connect(_on_cop_down)
			cops.append(cp)
			cp.play_anim("exit", 0.55, func(): pass))
	main.get_tree().create_timer(0.6 + n * 0.35).timeout.connect(func(): if is_instance_valid(c) and c.has_method("set_door"): c.set_door(0.0))

func _cops_tick(dt: float, s: int, p: Node3D) -> void:
	var armed: bool = main.combat.weapon != "fist" or armed_t > 0.0 or main.player.vehicle != null
	for cp in cops:
		if cp.down:
			continue
		cp.target = p
		if main.incidents:
			main.incidents.mixed_target(cp)      # tiroteio com gangue: atira nos dois lados
		cp.arrest_only = s <= 1 and not armed
		cp.accuracy = 0.32 + s * 0.07
		if cp.weapon == "rifle":
			cp.accuracy += 0.05

func _heli_tick(dt: float, s: int, p: Node3D) -> void:
	if heli == null or not is_instance_valid(heli) or heli.dead:
		return
	# os 2 atiradores mortos: o helicóptero vai embora e outro vem depois de um tempo
	if heli.crew_dead:
		if heli.ai_mode != "leave":
			heli.ai_mode = "leave"
			heli_cd = 45.0
			main._msg("Atiradores abatidos! O helicóptero recuou")
		if heli.global_position.distance_to(p.global_position) > 260.0:
			main.cars.erase(heli)
			heli.queue_free()
			heli = null
		return
	if heli._fall or not knows:
		return
	heli.ai_target = p
	var d: float = heli.global_position.distance_to(p.global_position)
	# quem atira são os atiradores nas portas (com linha de visão de verdade)
	for g in heli.gunners:
		g.cool -= dt
		if g.cool > 0.0 or d > 75.0 or not is_instance_valid(g.h):
			continue
		g.cool = rng.randf_range(0.8, 1.5)
		var from: Vector3 = g.h.muzzle_pos(g.h.global_position + Vector3(0, 1.0, 0))
		var hitp := rng.randf() < 0.28 + s * 0.02
		var aim: Vector3 = p.global_position + Vector3(0, 1.0, 0)
		if not hitp:
			aim += Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
		var q := PhysicsRayQueryParameters3D.create(from, aim + (aim - from).normalized() * 0.5, 1)
		q.exclude = [heli.get_rid()]
		var r := main.get_world_3d().direct_space_state.intersect_ray(q)
		if not r.is_empty() and r.collider != main.player.vehicle:
			W.tracer(main, from, r.position)
			main.bullet_mark(r.position, r.normal, r.collider)
			continue
		W.tracer(main, from, aim)
		main.combat._on_cop_shot(9.0 if hitp else 0.0, from)

var _vis_t := 0.0
func _visibility(dt: float, s: int, pp: Vector3) -> void:
	# só "vê" com linha de visão livre (parede/prédio no meio = não vê); checado 5×/s
	_vis_t -= dt
	if _vis_t > 0.0:
		return
	var vdt := 0.2 + maxf(0.0, -_vis_t)
	_vis_t = 0.2
	dt = vdt
	seen = false
	var sr := 1.0 if knows else 0.7       # procurando: precisa chegar mais perto para reconhecer
	if main.get("masked") == true:
		sr *= 0.6                         # de máscara: mais difícil de reconhecer (não impossível)
	sr *= main.stealth_k()                # agachado: só reconhece mais de perto
	var eye := pp + Vector3(0, main.eye_h(), 0)   # e atrás de cobertura baixa o raio bate nela
	for u in units:
		if not seen and u.car.global_position.distance_to(pp) < 55.0 * sr and _los(u.car.global_position + Vector3(0, 1.4, 0), eye, u.car):
			seen = true
	for cp in cops:
		if not seen and not cp.down and cp.global_position.distance_to(pp) < 42.0 * sr and _los(cp.global_position + Vector3(0, 1.6, 0), eye, cp):
			seen = true
	if not seen and heli and is_instance_valid(heli) and not heli.dead and heli.global_position.distance_to(pp) < (95.0 if s >= 5 else 60.0) * sr and _los(heli.global_position - Vector3(0, 1.5, 0), eye, heli):
		seen = true
	if s >= 5:
		seen = true      # nível máximo: o exército não desiste (só acaba morrendo)
	if seen and not knows:
		knows = true
		main._msg("A polícia te encontrou!")
	if seen:
		unseen = 0.0
	else:
		unseen += dt
		# sabe que você está escondido ali (prédio, casa, telhado): continua em perseguição (vermelho)
		# e as estrelas não caem enquanto você não sair do lugar onde foi visto por último
		if knows and pp.distance_to(last_known) < 25.0:
			unseen = minf(unseen, 6.5)
		# perdeu você de vista: volta a procurar na zona em volta do último ponto
		if knows and unseen > 7.0:
			knows = false
			search_pos = last_known
			_sw_t = 0.0
		# fora da zona amarela as estrelas caem mais rápido
		var out_zone: bool = not knows and pp.distance_to(search_pos) > zone_r()
		# fuga mais difícil: cada estrela leva bem mais tempo para cair (1★ ~32 s na zona amarela)
		if unseen > (22.0 + s * 10.0) * (0.6 if out_zone else 1.0):
			unseen = 0.0
			main.wanted -= 1
			main.heat = main.HEAT[main.wanted]
			if main.wanted == 0:
				main.cop_kills = 0
				main._msg("Você despistou a polícia!")

## 1★: o policial pula em cima (a pé) ou abre a porta e puxa você do carro parado → PRESO.
## 2★+: preso se ficar encostado num policial por 2 s.
var arresting := false
var _arrest_cop = null
## policial que pode prender: vivo, em pé (não caído nem levantando), sem outra animação
func _standing(cp) -> bool:
	return is_instance_valid(cp) and not cp.down and cp.anim == "" and cp.knocked == 0.0 \
		and cp.body != null and is_instance_valid(cp.body) and not cp.body.ragdolled and not cp.swimming

## a prisão só termina se o policial continuar em pé durante a animação (derrubado = cancela)
func _finish_arrest(cp) -> void:
	main.get_tree().create_timer(1.4).timeout.connect(func():
		arresting = false
		_arrest_cop = null
		if not main.combat.dead and is_instance_valid(cp) and not cp.down and cp.knocked <= 0.0:
			main.combat.busted())

func _bust(dt: float, s: int, pp: Vector3) -> void:
	if arresting:
		# derrubaram o policial no meio da prisão: cancela
		if _arrest_cop != null and (not is_instance_valid(_arrest_cop) or _arrest_cop.down or _arrest_cop.knocked > 0.0):
			arresting = false
			_arrest_cop = null
		return
	if main.combat.dead or main.combat.busted_t > 0.0:
		return
	var v = main.player.vehicle
	var on_foot: bool = v == null and absf(main.player.global_position.y - pp.y) < 0.5
	for cp in cops:
		if not _standing(cp) or main.ai_ignore or (main.director and main.director.active):
			continue
		var d: float = cp.global_position.distance_to(pp)
		if absf(cp.global_position.y - pp.y) > 1.2:
			continue
		var tackle: bool = false
		if s <= 1 and cp.arrest_only:
			tackle = v == null and d < 2.6
			if v != null and v.linear_velocity.length() < 2.0 and v.get("kind") not in ["plane", "heli", "boat"] and cp.global_position.distance_to(v.door_world()) < 1.8:
				arresting = true
				_arrest_cop = cp
				v.set_door(1.0)
				cp.play_anim("pull", 1.0, func():
					if not is_instance_valid(cp) or cp.down or cp.knocked > 0.0:
						return
					var c2 = main.player.vehicle
					if c2:
						main.eject_player(Vector3.ZERO)
						c2.set_door(0.0)
					main.combat.knockdown(cp.global_transform.basis.z * -2.0 + Vector3(0, 1.0, 0), 4.0)
					_finish_arrest(cp))
				return
		elif v == null and d < 1.7:
			# 2★+: encostado num policial em pé por ~1 s → ele parte para cima (sempre com animação)
			bust_t += dt
			tackle = bust_t > 1.0
			if not tackle:
				return
		if tackle and on_foot:
			bust_t = 0.0
			arresting = true
			_arrest_cop = cp
			cp.play_anim("tackle", 0.45, func():
				if not is_instance_valid(cp) or cp.down or cp.knocked > 0.0:
					return
				if cp.global_position.distance_to(main.player.global_position) > 2.4:
					arresting = false        # você escapou do bote
					_arrest_cop = null
					return
				main.combat.knockdown((main.player.global_position - cp.global_position).normalized() * 3.0 + Vector3(0, 1.0, 0), 4.0)
				_finish_arrest(cp))
			return
	bust_t = 0.0

## policial caído: outro colega (se houver pelo menos 2) arrasta o corpo para trás de uma viatura
## policial arrancado da viatura/moto pelo jogador: levanta e parte para cima atirando (+2 estrelas)
func angry_cop(pos: Vector3, push: Vector3, cols := []) -> void:
	var cp := Cop.new()
	main.add_child(cp)
	cp.setup(rng.randi(), "cop")
	cp.global_position = pos + Vector3(0, 0.2, 0)
	cp.target = main.player
	cp.shot_player.connect(main.combat._on_cop_shot)
	cp.died.connect(_on_cop_down)
	cops.append(cp)
	cp.knock(push, 0.0)
	cop_attacked(pos)

## Lote 46: parceiro visível no banco do carona (antes só o motorista aparecia e desciam 2)
func add_partner(c) -> void:
	if not is_instance_valid(c) or c.get("kind") == "moto" or c.has_meta("pas_node") or not (c is VehicleBody3D):
		return
	var old = c.get_meta("drv_node") if c.has_meta("drv_node") else null
	main.traffic_sys._driver({"car": c})
	var h = c.get_meta("drv_node")
	if old != null:
		c.set_meta("drv_node", old)
	else:
		c.remove_meta("drv_node")
	h.position.x = -h.position.x
	c.set_meta("pas_node", h)

## tiro no carona: morre sentado (a equipe que desce fica com um a menos)
func shoot_passenger(c, _dmg: float) -> void:
	if not c.has_meta("pas_node"):
		return
	var h = c.get_meta("pas_node")
	c.remove_meta("pas_node")
	if is_instance_valid(h):
		h.slumped = true
		h.animate(0, 0)
	for u in units:
		if u.car == c:
			u.crew = maxi(0, u.crew - 1)
	if main.wanted > 0:
		main.cop_kills += 1
	cop_attacked(c.global_position)

## o carona vivo desce e vira policial a pé (motorista morto, viatura roubada...)
func partner_out(c, angry := true) -> void:
	if not is_instance_valid(c) or not c.has_meta("pas_node"):
		return
	var h = c.get_meta("pas_node")
	c.remove_meta("pas_node")
	var pos: Vector3 = c.global_position + c.global_transform.basis.x * (signf(h.position.x) * (c.body_size.x * 0.5 + 0.8)) if is_instance_valid(h) else c.global_position
	if is_instance_valid(h):
		h.queue_free()
	pos.y = main.ground_at(pos, [c.get_rid()]) + 0.1
	var cp := Cop.new()
	main.add_child(cp)
	cp.setup(rng.randi(), "rural" if c.has_meta("rural") else ("soldier" if c.has_meta("military") else "cop"))
	cp.global_position = pos
	cp.shot_player.connect(main.combat._on_cop_shot)
	cp.died.connect(_on_cop_down)
	cops.append(cp)
	if angry:
		cp.target = main.player
		cop_attacked(pos)

## agressão direta a um policial (roubo da viatura/moto, tiro no policial que dirige)
## Lote 47: o jogador bateu numa viatura com policial dentro, ou agrediu um policial (patrulha a pé):
## a polícia viu (é a vítima) → estrela na hora, sem depender de testemunha
var _bump_t := 0
func bumped(car) -> void:
	if main.ai_ignore or (main.jobs != null and main.jobs.duty != ""):
		return
	var crewed: bool = car.get("driver") != null or main.traffic_sys.is_agent(car) or units.any(func(u): return u.car == car)
	if not crewed:
		return
	var now := Time.get_ticks_msec()
	if now - _bump_t < 3000:
		return
	_bump_t = now
	assaulted(main.player.global_position, 1)

func assaulted(pos: Vector3, n: int) -> void:
	if main.ai_ignore:
		return
	if player_inside_station() or main.wanted == 0 or n > 1:
		main._raise_wanted(n)
	knows = true
	seen = true
	last_known = pos

func cop_attacked(pos: Vector3) -> void:
	if main.ai_ignore:
		return
	main._raise_wanted(2)
	knows = true
	seen = true
	last_known = pos

func _on_cop_down(dead_cop) -> void:
	var alive := cops.filter(func(c): return is_instance_valid(c) and not c.down and c.rescue_rb == null and c.anim == "")
	if alive.size() < 2 or dead_cop.body.parts.is_empty():
		return
	var rb: RigidBody3D = dead_cop.body.parts[1] if dead_cop.body.parts.size() > 1 else dead_cop.body.parts[0]
	var best = null
	var bd := 1e9
	for c in alive:
		var d: float = c.global_position.distance_to(rb.global_position)
		if d < bd:
			bd = d
			best = c
	if best == null or bd > 25.0:
		return
	var pp: Vector3 = main.player.global_position
	var dest: Vector3 = rb.global_position + (rb.global_position - pp).normalized() * 6.0
	if dead_cop.unit and is_instance_valid(dead_cop.unit):
		var uc: Vector3 = dead_cop.unit.global_position
		dest = uc + (uc - pp).normalized() * 2.8
	dest.y = best.global_position.y
	best.start_rescue(rb, dest)

func _retreat(pp: Vector3) -> void:
	for u in units.duplicate():
		var c = u.car
		if c == main.player.vehicle:
			units.erase(u)
			continue
		c.ai_target = null
		c.brake_in = 0.0
		c.throttle = 0.4
		if c.global_position.distance_to(pp) > 70.0:
			main.cars.erase(c)
			c.queue_free()
			units.erase(u)
	for cp in cops.duplicate():
		if cp.down:
			continue
		cp.target = null
		if cp.global_position.distance_to(pp) > 35.0:
			cp.queue_free()
			cops.erase(cp)
	if heli and is_instance_valid(heli):
		heli.ai_target = null
		heli.ai_mode = "leave"
		if heli.global_position.distance_to(pp) > 140.0:
			main.cars.erase(heli)
			heli.queue_free()
			heli = null

## 5 estrelas: o exército entra — 2 tanques pelas ruas e um caça com mísseis (volta se for derrubado)
func _army_tick(dt: float, s: int, pp: Vector3) -> void:
	army = army.filter(func(a): return is_instance_valid(a))
	if s < 5:
		for a in army:
			if a.global_position.distance_to(pp) > 120.0 or a.kind == "jet":
				a.queue_free()
		return
	var tanks := army.filter(func(a): return a.kind == "tank" and not a.dead).size()
	tank_cd -= dt
	# carros-fortes do exército (verde-oliva, 4 soldados): saem da base ou chegam pela cidade
	arm_cd -= dt
	var n_army := units.filter(func(u): return u.kind == "army").size()
	if n_army < 2 and arm_cd <= 0.0:
		arm_cd = 9.0
		_spawn_army_truck(pp)
	if tanks < 2 and tank_cd <= 0.0:
		var sp := _spawn_point(pp, 140.0)
		var t := Tank.new()
		main.add_child(t)
		t.setup(main)
		t.global_position = sp[0] + Vector3(0, 0.6, 0)
		t.rotation.y = sp[1]
		var ts: Array = main.world2.tank_spots
		# base longe: o tanque já vem "pela cidade" (rua longe e fora da vista); perto: sai da garagem
		if not ts.is_empty() and Vector2(ts[0][0].x - pp.x, ts[0][0].z - pp.z).length() < 320.0:
			# sai da garagem da base do exército
			var spot: Array = ts[army.filter(func(a): return a.kind == "tank").size() % ts.size()]
			t.global_position = spot[0] + Vector3(0, 0.3, 0)
			t.rotation.y = spot[1]
		army.append(t)
		tank_cd = 8.0
		if tanks == 0:
			main.hud.banner("O EXÉRCITO CHEGOU!", Color(1, 0.3, 0.2))
	jet_cd -= dt
	# caça abatido: outro decola ~15 s depois
	for a in army:
		if a.kind == "jet" and a.dead and not a.has_meta("counted"):
			a.set_meta("counted", true)
			jet_cd = 15.0
			main.hud.banner("CAÇA ABATIDO!", Color(1, 0.8, 0.2))
	var jets := army.filter(func(a): return a.kind == "jet" and not a.dead).size()
	if jets == 0 and jet_cd <= 0.0:
		var j := Jet.new()
		main.add_child(j)
		j.setup(main)
		j.start(pp)
		if not main.world2.jet_spots.is_empty():
			j.start_from(main.world2.jet_spots[0][0])
		army.append(j)
		jet_cd = 15.0

## com estrela: as viaturas e a moto que patrulhavam e os policiais a pé passam a perseguir
var arm_cd := 0.0
func _spawn_army_truck(pp: Vector3) -> void:
	var gate: Vector3 = main.world2.base_gate
	var sp: Array
	if gate != Vector3.ZERO and Vector2(gate.x - pp.x, gate.z - pp.z).length() < 320.0:
		sp = [gate + Vector3(0, 0.8, -6.0), PI]
	else:
		sp = _spawn_point(pp, 130.0)
	var c = main._spawn_car(sp[0], sp[1], Color(0.24, 0.29, 0.17), false, "offroad")
	c.police = true            # sem giroflex: é do exército
	c.siren_on = false
	c.max_engine = 8600.0
	c.mass = 2900.0
	c.hp = 380.0
	c.set_meta("military", true)
	units.append({"car": c, "kind": "army", "out": false, "crew": 4})
	main.traffic_sys._driver({"car": c})
	add_partner(c)

func _activate_patrols(pp: Vector3) -> void:
	for a in main.traffic_sys.agents.duplicate():
		var c = a.car
		if is_instance_valid(c) and c.has_meta("patrol") and c.global_position.distance_to(pp) < 260.0:
			main.traffic_sys.agents.erase(a)
			c.remove_meta("patrol")
			c.siren_on = true
			units.append({"car": c, "kind": "moto" if c.kind == "moto" else "car", "out": false, "crew": 1 if c.kind == "moto" else 2})
	for cp in patrol_cops:
		if is_instance_valid(cp) and not cp.down:
			cp.patrol = []
			cp.shot_player.connect(main.combat._on_cop_shot)
			cp.died.connect(_on_cop_down)
			cops.append(cp)
	patrol_cops.clear()

# ---------------------------------------------------------------- lanchas da polícia
func _spawn_boat(pp: Vector3) -> void:
	var w2 = main.world2
	var best := pp
	var bd := -1e9
	for k in 12:
		var a := k * TAU / 12.0
		var q := pp + Vector3(cos(a), 0, sin(a)) * 110.0
		var sd: float = w2.sea_dist(q.x, q.z)
		if sd > bd:
			bd = sd
			best = q
	if bd < 10.0:
		return
	var b = main._spawn_arcade("boat", Vector3(best.x, w2.WATER_Y - 0.5, best.z), atan2(pp.x - best.x, pp.z - best.z), Color(0.1, 0.2, 0.5))
	b.police = true
	b.hp = 220.0
	for k in 2:
		var dh := preload("res://scripts/humanoid.gd").new()
		dh.build(Color(0.12, 0.2, 0.42), Color(0.08, 0.1, 0.2), Color(0.78, 0.56, 0.38), Color(0.06, 0.05, 0.05), {"hat": 1, "hat_c": Color(0.08, 0.1, 0.22)})
		dh.sitting = k == 0
		dh.scale = Vector3.ONE * 0.85
		dh.position = Vector3(b.seat.x - k * 0.8, (b.seat.y + 0.07 - 0.98 * 0.85 if k == 0 else 0.92), b.seat.z - k * 1.4)
		b.model_root.add_child(dh)
		dh.aiming = k == 1
		dh.animate(0, 0)
		dh.set_far(80.0)
		var role := "drv" if k == 0 else "gun"
		main.add_shootable(dh, func(dir: Vector3):
			# policial da lancha baleado: cai no mar (ragdoll), conta como policial morto;
			# sem piloto a lancha para; sem atirador ela não atira mais
			FX.blood_burst(main, dh.global_position + Vector3(0, 1.0, 0), dir, 14)
			if is_instance_valid(b):
				b.set_meta("dead_" + role, true)
			dh.rag_alive = false
			dh.ragdoll(dir * 3.0 + Vector3(0, 1.2, 0))
			main.cop_kills += 1
			cop_attacked(dh.global_position))
	units.append({"car": b, "kind": "boat", "out": false, "crew": 0, "cool": 1.5})
	main._msg("Lancha da polícia!")

func _boat_chase(u: Dictionary, dt: float, s: int, pp: Vector3, d: float) -> void:
	var b = u.car
	var to: Vector3 = pp - b.global_position
	var want := atan2(to.x, to.z)
	b.steer_in = clampf(wrapf(want - b.yaw, -PI, PI) * 1.6, -1.0, 1.0)
	b.throttle = 1.0 if d > 22.0 else (0.35 if d > 10.0 else 0.0)
	if b.has_meta("dead_drv"):
		b.throttle = 0.0        # piloto morto: a lancha fica à deriva
		b.steer_in = 0.0
	# atirador na lancha
	u.cool = u.get("cool", 1.5) - dt
	if u.cool <= 0.0 and d < 60.0 and not b.has_meta("dead_gun") and not main.ai_ignore:
		u.cool = rng.randf_range(0.9, 1.6)
		var from: Vector3 = b.global_position + Vector3(0, 1.6, 0)
		var hitp := rng.randf() < 0.3 + s * 0.04
		var aim: Vector3 = pp + Vector3(0, 1.0, 0)
		if not hitp:
			aim += Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
		W.tracer(main, from, aim)
		main.combat._on_cop_shot(8.0 if hitp else 0.0, from)
