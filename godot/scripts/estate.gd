extends Node
## Lote 28 — "O que fazer com o dinheiro": imóveis à venda e negócios.
## Imóveis (city.estates): cobertura no terraço, casa de praia (ilha do sul) e galpão-garagem (6 vagas).
##   Comprado = DORMIR salva e vira a casa (carregar/continuar começa ali), garagem guarda carros
##   (sair de um carro numa vaga livre = guardado; volta ali ao carregar/renascer).
## Negócios (lojas com cofre): lanchonete, loja 24h e oficina tuning. Rendem $ por dia de jogo no
##   cofre (até 3 dias acumulados); PEGAR no cofre. Eventos de vez em quando: gangue ataca (defenda
##   em 3 min ou perde o cofre e fica fechado 1 dia) ou assalto (o ladrão foge de carro: destrua ou
##   pare o carro para recuperar).

const Cop := preload("res://scripts/cop.gd")

const BIZ := {
	"food": {"name": "Lanchonete", "price": 15000, "day": 550},
	"shop24": {"name": "Loja 24h", "price": 22000, "day": 800},
	"tuning": {"name": "Oficina do Tio", "price": 30000, "day": 1100},
	"club": {"name": "Boate Neon", "price": 40000, "day": 1500},
}
const CAP_DAYS := 3.0

var main: Node3D
var rng := RandomNumberGenerator.new()
var owned := {}          # id do imóvel -> true
var home := ""           # imóvel onde o jogador dormiu por último ("" = casa segura)
var biz := {}            # tipo -> {owned, cash, closed} (closed = dias fechados)
var _last_tod := -1.0
var _signs := {}         # id/tipo -> Label3D
var ev := {}             # evento em andamento {kind, type, t, ...}
var ev_t := 0.0          # tempo até o próximo evento
var _sync := false
var start := "vila"      # Lote 45: onde fica o carro inicial ("vila" = carro velho na casinha; "safe" = esportivo na casa segura, saves antigos)

func setup(m: Node3D) -> void:
	main = m
	rng.randomize()
	for t in BIZ:
		biz[t] = {"owned": false, "cash": 0.0, "closed": 0.0}
	ev_t = rng.randf_range(540.0, 900.0)
	for id in main.city.estates:
		var e: Dictionary = main.city.estates[id]
		var l := _label(e.sign, e.sign_yaw)
		_signs[id] = l
	for sh in main.city.shops:
		if BIZ.has(sh.type) and sh.safe != Vector3.INF:
			var c: Vector3 = sh.center
			var l2 := _label(Vector3(sh.pos.x + 5.5, 3.3, sh.pos.z + 0.85), PI)
			_signs[sh.type] = l2
	# a casinha da vila é sempre do jogador (antes do primeiro save aparecia "VENDE-SE $0")
	if main.city.estates.has("vila"):
		owned["vila"] = true
		if home == "":
			home = "vila"
	refresh()

func _label(p: Vector3, yaw: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = 52
	l.pixel_size = 0.008
	l.double_sided = false
	l.outline_size = 10
	l.shaded = false
	l.position = p
	l.rotation.y = yaw
	main.add_child(l)
	return l

func refresh() -> void:
	for id in main.city.estates:
		var e: Dictionary = main.city.estates[id]
		var l: Label3D = _signs[id]
		if owned.get(id, false):
			l.text = "%s\n%s" % [e.name.to_upper(), "SUA CASA"]
			l.modulate = Color(0.45, 1.0, 0.55)
		else:
			l.text = "VENDE-SE\n%s · $%d" % [e.name, int(e.price)]
			l.modulate = Color(1.0, 0.85, 0.2)
	for t in BIZ:
		if not _signs.has(t):
			continue
		var l2: Label3D = _signs[t]
		if biz[t].owned:
			l2.text = "SEU NEGÓCIO"
			l2.modulate = Color(0.45, 1.0, 0.55)
		else:
			l2.text = "NEGÓCIO À VENDA\n$%d" % int(BIZ[t].price)
			l2.modulate = Color(1.0, 0.85, 0.2)

# ---------------------------------------------------------------- save
func to_dict() -> Dictionary:
	var b := {}
	for t in biz:
		b[t] = {"owned": biz[t].owned, "cash": int(biz[t].cash), "closed": biz[t].closed}
	return {"owned": owned.keys(), "home": home, "biz": b, "v45": 1, "start": start}

func from_dict(d: Dictionary) -> void:
	owned = {}
	for id in d.get("owned", []):
		if main.city.estates.has(id):
			owned[id] = true
	home = d.get("home", "")
	if d.get("new", false):
		# Lote 45: novo jogo = casinha simples na vila, com um carro velho na porta
		start = "vila"
		if main.city.estates.has("vila"):
			owned["vila"] = true
			home = "vila"
	elif not d.has("v45"):
		# save de antes do Lote 45: o jogador já morava na casa segura (continua dele, com o esportivo)
		start = "safe"
		if main.city.estates.has("safe"):
			owned["safe"] = true
			if home == "":
				home = "safe"
		if main.city.estates.has("vila"):
			owned["vila"] = true
	else:
		start = d.get("start", "vila")
	if main.city.estates.has("vila"):
		owned["vila"] = true
	if not owned.has(home):
		home = ""
	for t in BIZ:
		var bd: Dictionary = d.get("biz", {}).get(t, {})
		biz[t] = {"owned": bool(bd.get("owned", false)), "cash": float(bd.get("cash", 0)), "closed": float(bd.get("closed", 0.0))}
	end_event(false)
	sync_time()
	refresh()

func reset() -> void:
	from_dict({"new": true})

## pula o tempo (morte com hora sorteada etc.) sem render
func sync_time() -> void:
	_last_tod = main.tod

func spawn() -> Vector3:
	if home != "" and owned.get(home, false):
		return main.city.estates[home].spawn
	for id in ["vila", "safe"]:
		if owned.get(id, false):
			return main.city.estates[id].spawn
	return Vector3.INF

## Lote 45: vaga do carro inicial (casinha da vila ou casa segura)
func start_slot() -> Array:
	var id := "safe" if start == "safe" else "vila"
	if main.city.estates.has(id):
		return main.city.estates[id].garage[0]
	return []

func owns_safe() -> bool:
	return owned.get("safe", false) or not main.city.estates.has("safe")

func any_biz() -> bool:
	for t in biz:
		if biz[t].owned:
			return true
	return false

# ---------------------------------------------------------------- ações (botão do HUD)
## devolve [ação, alvo] perto do jogador a pé (ou ["", null])
func action_at(p: Vector3) -> Array:
	for id in main.city.estates:
		var e: Dictionary = main.city.estates[id]
		var mine: bool = owned.get(id, false)
		if p.distance_to(e.door) < 2.4:
			if not mine:
				return ["estate_buy", id]
			if e.has("up"):
				return ["pent_up", id]
		if mine and p.distance_to(e.bed) < 2.0:
			return ["estate_sleep", id]
		if mine and e.has("down") and p.distance_to(e.down) < 2.6 and p.y > 6.0:
			return ["pent_down", id]
	for sh in main.city.shops:
		if BIZ.has(sh.type) and sh.safe != Vector3.INF and p.distance_to(sh.safe) < 1.6:
			return ["biz_cash" if biz[sh.type].owned else "biz_buy", sh.type]
	return ["", null]

func label(act: String, tgt) -> String:
	match act:
		"estate_buy": return "COMPRAR $%d" % int(main.city.estates[tgt].price)
		"pent_up": return "SUBIR"
		"pent_down": return "DESCER"
		"estate_sleep": return "DORMIR"
		"biz_buy": return "COMPRAR $%d" % int(BIZ[tgt].price)
		"biz_cash": return "COFRE $%d" % int(biz[tgt].cash)
	return ""

func hint(act: String, tgt) -> String:
	match act:
		"estate_buy":
			var e: Dictionary = main.city.estates[tgt]
			return "%s à venda · vira sua casa (salvar/começar aqui) e garagem de %d carro(s)" % [e.name, e.garage.size()]
		"estate_sleep": return "Dormir salva o jogo e começa aqui da próxima vez"
		"biz_buy": return "%s · rende ~$%d por dia de jogo no cofre" % [BIZ[tgt].name, int(BIZ[tgt].day)]
		"biz_cash":
			if biz[tgt].closed > 0.0:
				return "%s fechado por causa do ataque · reabre amanhã" % BIZ[tgt].name
			return "%s · cofre com $%d (rende ~$%d/dia, guarda até 3 dias)" % [BIZ[tgt].name, int(biz[tgt].cash), int(BIZ[tgt].day)]
	return ""

func do_action(act: String, tgt) -> void:
	match act:
		"estate_buy":
			var e: Dictionary = main.city.estates[tgt]
			if main.money < int(e.price):
				main._msg("Dinheiro insuficiente: %s custa $%d" % [e.name, int(e.price)], true)
				return
			main.money -= int(e.price)
			owned[tgt] = true
			home = tgt
			main.audio.play("cash")
			refresh()
			main.hud.banner("%s %s!" % [e.name.to_upper(), "COMPRADO" if e.name.begins_with("Galp") else "COMPRADA"], Color(0.45, 1.0, 0.55))
			main.ui.save_game()
		"pent_up":
			var e2: Dictionary = main.city.estates[tgt]
			main.ui.cinematic(e2.name.to_upper(), "subindo de elevador...", func():
				main.player.global_position = e2.up + Vector3(0, 0.2, 0) + (e2.spawn - e2.up).normalized() * 1.6
				main.player.velocity = Vector3.ZERO)
		"pent_down":
			var e3: Dictionary = main.city.estates[tgt]
			main.ui.cinematic(e3.name.to_upper(), "descendo...", func():
				main.player.global_position = e3.door + Vector3(0, 0.2, 0)
				main.player.velocity = Vector3.ZERO)
		"estate_sleep":
			if main.wanted > 0:
				main._msg("Não dá para dormir sendo procurado!", true)
				return
			home = tgt
			main.ui.show_sleep()
		"biz_buy":
			if main.money < int(BIZ[tgt].price):
				main._msg("Dinheiro insuficiente: o negócio custa $%d" % int(BIZ[tgt].price), true)
				return
			main.money -= int(BIZ[tgt].price)
			biz[tgt].owned = true
			biz[tgt].cash = 0.0
			main.audio.play("cash")
			refresh()
			main.hud.banner("%s AGORA É SUA!" % BIZ[tgt].name.to_upper(), Color(0.45, 1.0, 0.55))
			main.ui.save_game()
		"biz_cash":
			var v := int(biz[tgt].cash)
			if v <= 0:
				main._msg("O cofre está vazio · volte amanhã", true)
				return
			main.money += v
			biz[tgt].cash = 0.0
			main.audio.play("cash")
			main._msg("Você pegou $%d do cofre" % v, true)
			main.ui.save_game()

# ---------------------------------------------------------------- renda e eventos
func tick(dt: float) -> void:
	if _last_tod < 0.0:
		_last_tod = main.tod
	var dd := fposmod(main.tod - _last_tod, 24.0) / 24.0     # dias de jogo que passaram
	_last_tod = main.tod
	if dd > 0.0 and dd < 0.999:
		for t in biz:
			var b: Dictionary = biz[t]
			if not b.owned:
				continue
			if b.closed > 0.0:
				b.closed = maxf(0.0, b.closed - dd)
				continue
			b.cash = minf(b.cash + float(BIZ[t].day) * dd, float(BIZ[t].day) * CAP_DAYS)
	if not ev.is_empty():
		_event_tick(dt)
	elif any_biz() and main.shot == "":
		ev_t -= dt
		if ev_t <= 0.0:
			ev_t = rng.randf_range(600.0, 1080.0)
			if main.wanted == 0 and main.missions.active == "" and not main.combat.dead:
				var mine: Array = BIZ.keys().filter(func(t): return biz[t].owned and biz[t].closed <= 0.0)
				if not mine.is_empty():
					start_event(mine[rng.randi() % mine.size()], "gang" if rng.randf() < 0.5 else "rob")

func _shop(t: String) -> Dictionary:
	for sh in main.city.shops:
		if sh.type == t:
			return sh
	return {}

func start_event(t: String, kind: String) -> void:
	var sh := _shop(t)
	if sh.is_empty():
		return
	ev = {"kind": kind, "type": t, "t": 0.0, "units": [], "car": null, "nav": {}, "stolen": 0}
	var door: Vector3 = sh.pos
	if kind == "gang":
		var g: String = "p"   # Lote 47: só existe a Gangue Rosa
		ev.gang = g
		var gname: String = "Verde" if g == "g" else "Rosa"
		for k in 4:
			var pos: Vector3 = door + Vector3((k - 1.5) * 2.2, 0.2, -2.5 - (k % 2) * 1.5)
			var q = main.gangs._spawn_member(g, pos, ["pistol", "smg", "pistol", "shotgun"][k], true)
			q.patrol = []
			q.set_meta("biz_raid", true)
			ev.units.append(q)
		main.hud.alert("Gangue %s atacando seu negócio: %s! Defenda (3 min)" % [gname, BIZ[t].name], Color(1.0, 0.4, 0.3), 6.0)
	else:
		var stolen: int = maxi(300, int(biz[t].cash))
		biz[t].cash = 0.0
		ev.stolen = stolen
		var sp: Vector3 = door + Vector3(4.0, 0.7, -5.5)
		var car = main._spawn_car(sp, PI * 0.5, Color(0.12, 0.12, 0.14), false, ["sedan", "hatch", "sport"][rng.randi() % 3])
		car.set_meta("robber", true)
		car.max_engine *= 1.1
		main.traffic_sys._driver({"car": car})
		ev.car = car
		var ang := rng.randf() * TAU
		ev.goal = Vector3(cos(ang) * 380.0, 0, sin(ang) * 380.0)
		main.hud.alert("Assalto no seu negócio: %s! O ladrão fugiu de carro com $%d" % [BIZ[t].name, stolen], Color(1.0, 0.4, 0.3), 6.0)

func _event_tick(dt: float) -> void:
	ev.t += dt
	var pp: Vector3 = main.player.global_position
	var sh := _shop(ev.type)
	if ev.kind == "gang":
		var alive: Array = ev.units.filter(func(q): return is_instance_valid(q) and q.hp > 0.0)
		for q in alive:
			# atacam quem chega perto (o jogador); de longe ficam na frente da loja
			q.target = main.player if q.global_position.distance_to(pp) < 45.0 else null
		if alive.is_empty():
			main.money += 400
			main.audio.play("cash")
			main.hud.banner("NEGÓCIO DEFENDIDO! +$400", Color(0.45, 1.0, 0.55))
			end_event(true)
		elif ev.t > 180.0:
			biz[ev.type].cash = 0.0
			biz[ev.type].closed = 1.0
			main.hud.alert("A gangue saqueou %s · fechado até amanhã" % BIZ[ev.type].name, Color(1.0, 0.4, 0.3), 5.0)
			end_event(false)
	else:
		var car = ev.car
		if not is_instance_valid(car):
			end_event(false)
			return
		var d: float = car.global_position.distance_to(pp)
		var stopped: bool = car.linear_velocity.length() < 1.5
		ev.slow = (ev.get("slow", 0.0) + dt) if (stopped and d < 9.0) else 0.0
		if car.dead or car.hp < 25.0 or ev.slow > 1.5 or not car.has_meta("drv_node") or not is_instance_valid(car.get_meta("drv_node")):
			main.money += int(ev.stolen)
			main.audio.play("cash")
			main.hud.banner("DINHEIRO RECUPERADO! +$%d" % int(ev.stolen), Color(0.45, 1.0, 0.55))
			_robber_out(car)
			end_event(true)
			return
		if car == main.player.vehicle:
			end_event(true)
			return
		main.incidents._drive(car, ev.goal, ev.nav, dt, 24.0)
		if d > 420.0 or ev.t > 200.0:
			main.hud.alert("O ladrão fugiu com $%d" % int(ev.stolen), Color(1.0, 0.4, 0.3), 5.0)
			end_event(false)

func _robber_out(car) -> void:
	if not is_instance_valid(car) or car.dead:
		return
	main.incidents._stop(car)
	car.remove_meta("robber")

func end_event(_won: bool) -> void:
	if ev.is_empty():
		return
	for q in ev.get("units", []):
		if is_instance_valid(q) and q.hp > 0.0:
			q.target = null
			if main.incidents:
				main.incidents._leave(q)
	var car = ev.get("car")
	if car != null and is_instance_valid(car) and car != main.player.vehicle:
		car.remove_meta("robber")
		if main.incidents:
			main.incidents._leave(car)
	ev = {}

func blips() -> Array:
	var out := []
	for id in main.city.estates:
		var e: Dictionary = main.city.estates[id]
		out.append({"pos": e.door, "col": Color(0.25, 0.85, 0.35) if owned.get(id, false) else Color(0.95, 0.8, 0.15), "icon": "safe"})
	if not ev.is_empty():
		if ev.kind == "gang":
			out.append({"pos": _shop(ev.type).pos, "col": Color(1, 0.2, 0.2)})
		elif ev.car != null and is_instance_valid(ev.car):
			out.append({"pos": ev.car.global_position, "col": Color(1, 0.2, 0.2), "icon": "pcar"})
	return out

## objetivo para o GPS (evento em andamento)
func target() -> Vector3:
	if ev.is_empty():
		return Vector3.INF
	if ev.kind == "gang":
		return _shop(ev.type).pos
	if ev.car != null and is_instance_valid(ev.car):
		return ev.car.global_position
	return Vector3.INF

# ---------------------------------------------------------------- garagens
## vaga livre de um imóvel comprado perto de p (para guardar o carro ao sair)
func slot_near(p: Vector3) -> Array:
	for id in owned:
		var e: Dictionary = main.city.estates[id]
		for i in e.garage.size():
			var gp: Vector3 = e.garage[i][0]
			if Vector2(gp.x - p.x, gp.z - p.z).length() < 3.2 and absf(gp.y - p.y) < 2.5:
				return [id, i]
	return []

func slot_pos(id: String, i: int) -> Array:
	if not owned.get(id, false) or not main.city.estates.has(id):
		return []
	var g: Array = main.city.estates[id].garage
	if i < 0 or i >= g.size():
		return []
	return g[i]
