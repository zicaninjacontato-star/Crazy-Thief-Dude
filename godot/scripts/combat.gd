extends Node
static var prof_on := false
static var prof_us := 0
## Combate do jogador:
## - armas (soco em combo, pistola, submetralhadora, espingarda, fuzil, sniper, bazuca, granada);
## - tiro "do quadril" com mira automática, ou MIRA manual (raio pela câmera, retícula no centro);
## - tiros danificam veículos; bazuca (foguete) e granada explodem (main.explode_at);
## - queda de altura (dano e derrubada), derrubada genérica (knockdown) e levantar;
## - morte (WASTED → hospital), prisão (PRESO → delegacia), dinheiro dos pedestres mortos.

const W := preload("res://scripts/weapons.gd")
const FX := preload("res://scripts/fx.gd")
const M := preload("res://scripts/mats.gd")

var main: Node3D
var weapon := "pistol"
var owned := {"fist": true, "pistol": true, "smg": true, "shotgun": true}
var ammo := {"pistol": 60, "smg": 240, "shotgun": 30}
var cool := 0.0
var aim_t := 0.0
var fire_held := false
var last_shot_t := -99.0       # quando o jogador atirou pela última vez (s)
var pending_shot := 0.0      # toque no ATIRAR guardado até a arma poder disparar
var aim := false             # mira manual ligada (botão MIRA)
var cash: Array = []
var dead := false
var dead_t := 0.0
var down_t := 0.0            # >0: jogador no chão (derrubado)
var combo := 0
var combo_t := 0.0
var _vy := 0.0
var rockets: Array = []
var grenades: Array = []
var rng := RandomNumberGenerator.new()

var cops: Array:
	get:
		# inclui os policiais que patrulham a pé (antes soco/tiro passavam direto por eles)
		return main.police.cops + main.police.patrol_cops.filter(func(c): return is_instance_valid(c))

## Lote 40: em serviço (polícia/médico), acertar um policial (aliado) não dá estrela; só MATAR dá.
## Fora de serviço tudo continua igual.
func on_duty() -> bool:
	return main.jobs != null and main.jobs.duty != ""

func cop_crime(t, n: int, killed: bool) -> void:
	if on_duty() and t in cops:
		if killed:
			main._raise_wanted(2)
			main.police.knows = true
			main.police.seen = true
			main.police.last_known = main.player.global_position
		return
	# Lote 47: a vítima é um policial: ele mesmo viu → estrela na hora (antes dependia de testemunha
	# e bater num policial da patrulha a pé não dava nada)
	if t in cops and not main.ai_ignore:
		main.police.assaulted(main.player.global_position, n)
		return
	main._add_wanted(n)

func setup(m: Node3D) -> void:
	main = m
	rng.seed = 99
	_equip()

func cycle() -> void:
	var i := W.ORDER.find(weapon)
	for k in W.ORDER.size():
		i = (i + 1) % W.ORDER.size()
		var w: String = W.ORDER[i]
		if owned.get(w, false) and (w == "fist" or ammo.get(w, 0) > 0 or (w == "pistol" and banana > 0)):
			weapon = w
			if w == "pistol" and ammo.get(w, 0) <= 0:
				vsel["pistol"] = "banana"
			break
	_equip()

func select(w: String) -> void:
	reload_t = 0.0
	if owned.get(w, false) and (w == "fist" or ammo.get(w, 0) > 0 or (w == "pistol" and banana > 0)):
		weapon = w
		if w == "pistol" and ammo.get(w, 0) <= 0 and banana > 0:
			vsel["pistol"] = "banana"
		_equip()

func _equip() -> void:
	var p = main.player
	if p.body and not p.body.ragdolled:
		var mm: Dictionary = wm(weapon).duplicate()
		mm["v"] = vid(weapon)
		p.body.give_gun(W.gun_mesh(weapon, mm))
		p.body.gun_kind = weapon

## pente: balas carregadas na arma (o total fica em 'ammo'); acabou o pente = recarrega
const MAG := {"pistol": 12, "smg": 30, "shotgun": 6, "rifle": 30, "sniper": 5, "rpg": 1, "harpoon": 1}
const RELOAD := {"pistol": 1.2, "smg": 1.6, "shotgun": 2.2, "rifle": 1.8, "sniper": 2.4, "rpg": 2.6, "harpoon": 1.3}
var clip := {}
var wmods := {}          # peças compradas por arma: {cor, pintura, mira, silenciador, pente}
func wm(w: String) -> Dictionary:
	return wmods.get(w, {})
## classes de arma: modelo em uso (vsel) e modelos comprados (vown) de cada arma
var vsel := {}
var vown := {}
func vid(w: String) -> String:
	var vs: Array = W.variants(w)
	if vs.is_empty():
		return ""
	if w == "grenade":
		# (Lote 38) a que está na mão acabou e a outra tem munição: a classe passa a ser a outra
		if weapon == "molotov" and ammo.get("molotov", 0) > 0:
			return "molotov"
		if weapon == "grenade" and ammo.get("grenade", 0) > 0:
			return "frag"
		var ow := owned_variants("grenade")
		var sel: String = str(vsel.get(w, "frag"))
		return sel if ow.has(sel) or ow.is_empty() else ow[0]
	var sv := str(vsel.get(w, vs[0].id))
	if sv == "banana" and banana <= 0:
		return vs[0].id
	return sv
func owned_variants(w: String) -> Array:
	var vs: Array = W.variants(w)
	if w == "grenade":
		# granada e molotov: aparece quem você tem (e com munição)
		var o: Array = []
		for v in vs:
			if owned.get(v.key, false) and ammo.get(v.key, 0) > 0:
				o.append(v.id)
		return o
	if vs.is_empty() or not owned.get(w, false):
		return []
	var have: Array = vown.get(w, [])
	var out: Array = []
	for v in vs:
		if v.get("secret", false):
			if v.id == "banana" and banana > 0:
				out.append(v.id)
		elif v.id == vs[0].id or have.has(v.id):
			out.append(v.id)
	return out
## Lote 47: arma banana (classe pistola) — munição própria, não se compra, volta à cabana ao morrer/dormir
var banana := 0
func banana_on() -> bool:
	return weapon == "pistol" and banana > 0 and vid("pistol") == "banana"
func give_banana(n: int) -> void:
	banana = mini(25, banana + n)
	if not owned.get("pistol", false):
		owned["pistol"] = true
		ammo["pistol"] = ammo.get("pistol", 0)
	vsel["pistol"] = "banana"
	weapon = "pistol"
	_equip()
## dados da arma com o modelo escolhido
func wd(w: String) -> Dictionary:
	return W.vdata(w, vid(w))
func vmult(w: String, k: String) -> float:
	return float(W.variant(w, vid(w)).get(k, 1.0)) if not W.variants(w).is_empty() else 1.0
## arma "de verdade" da classe (granada/molotov) para selecionar
func class_key(w: String) -> String:
	if w == "grenade":
		return str(W.variant("grenade", vid("grenade")).get("key", "grenade"))
	return w
func set_variant(w: String, id: String) -> void:
	if not owned_variants(w).has(id):
		return
	vsel[w] = id
	if w == "grenade":
		if weapon in ["grenade", "molotov"]:
			weapon = str(W.variant("grenade", id).key)
			_equip()
		return
	if clip.has(w):
		clip[w] = mini(clip[w], mag_of(w))
	if weapon == w:
		reload_t = 0.0
		_equip()
## troca para o próximo/anterior modelo comprado da arma (deslizar o dedo na roleta)
func cycle_variant(w: String, dir: int) -> String:
	var ow := owned_variants(w)
	if ow.size() < 2:
		return vid(w)
	var i := ow.find(vid(w))
	set_variant(w, ow[posmod(i + dir, ow.size())])
	main.audio.play("click")
	return vid(w)
## tamanho do pente (o pente estendido leva ~70% a mais; cada modelo tem o seu)
func mag_of(w: String) -> int:
	return maxi(1, int(ceil(MAG[w] * vmult(w, "mag") * (1.7 if wm(w).get("mag", false) else 1.0))))
func silenced() -> bool:
	return wm(weapon).get("sil", false) and W.mod_ok(weapon, "sil")
func scoped() -> bool:
	return wm(weapon).get("scope", false) and W.mod_ok(weapon, "scope")
## munição máxima que dá para carregar (nada de munição infinita) e recuo de cada arma
const MAX_AMMO := {"pistol": 120, "smg": 300, "shotgun": 48, "rifle": 270, "sniper": 30, "rpg": 8, "grenade": 10, "molotov": 10, "harpoon": 30}
const RECOIL := {"pistol": 0.3, "smg": 0.38, "shotgun": 0.85, "rifle": 0.45, "sniper": 0.95, "rpg": 1.0, "grenade": 0.0, "molotov": 0.0, "harpoon": 0.2}

func add_ammo(w: String, n: int) -> int:
	var before: int = ammo.get(w, 0)
	ammo[w] = mini(MAX_AMMO.get(w, 999), before + n)
	return ammo[w] - before
var reload_t := 0.0

func _clip(w: String) -> int:
	if not MAG.has(w):
		return ammo.get(w, 0)
	if not clip.has(w):
		clip[w] = mini(mag_of(w), ammo.get(w, 0))
	return mini(clip[w], ammo.get(w, 0))

func reload() -> void:
	if banana_on():
		return
	if not MAG.has(weapon) or reload_t > 0.0 or ammo.get(weapon, 0) <= _clip(weapon) or _clip(weapon) >= mag_of(weapon):
		return
	reload_t = RELOAD[weapon] * vmult(weapon, "reload")
	var p = main.player
	if p.body:
		p.body.reload_t = reload_t
		p.body.reload_dur = reload_t
	main.audio.play("reload", p.global_position, -2.0)

func label() -> String:
	var d: Dictionary = wd(weapon)
	if weapon == "fist":
		return d.name
	if banana_on():
		return "%s  %d" % [d.name, banana]
	if MAG.has(weapon):
		var c := _clip(weapon)
		return "%s  %d/%d%s" % [d.name, c, maxi(0, ammo.get(weapon, 0) - c), "  ⟳" if reload_t > 0.0 else ""]
	return "%s  %d" % [d.name, ammo.get(weapon, 0)]

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	if main.god and not force_dead:
		main.hp = 100.0
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0 and MAG.has(weapon):
			clip[weapon] = mini(mag_of(weapon), ammo.get(weapon, 0))
			main.audio.play("click", main.player.global_position, -4.0)
	elif MAG.has(weapon) and _clip(weapon) <= 0 and ammo.get(weapon, 0) > 0 and main.player.vehicle == null and not banana_on():
		reload()
	cool -= dt
	aim_t -= dt
	combo_t -= dt
	var p = main.player
	if p.body and not p.body.ragdolled:
		# com a câmera do celular aberta a arma está guardada: nada de pose de mira
		p.body.aiming = (aim_t > 0.0 or aim) and weapon != "fist" and weapon != "grenade" and weapon != "molotov" and p.vehicle == null and not p.body.hide_gun
		p.body.guard = aim and weapon == "fist" and p.vehicle == null
	_cash_tick()
	_projectiles(dt)
	_threat_tick(dt)
	_lock_tick(dt)
	if dead:
		# morte em câmera lenta; depois de 1,4 s (tempo real) aparece RENASCER (sozinho após 12 s)
		var real := (Time.get_ticks_msec() - _dead_ms) / 1000.0
		Engine.time_scale = lerpf(0.28, 0.6, clampf(real / 4.0, 0.0, 1.0))
		if real > 1.4 and not _respawn_btn:
			_respawn_btn = true
			main.ui.show_respawn("RENASCER NO HOSPITAL", func(): request_respawn())
		if real > 12.0:
			request_respawn()
		return
	if main.hp <= 0.0:
		_die()
		return
	if down_t > 0.0:
		down_t -= dt
		_down_total += dt
		# caindo (ex.: pulou do avião): continua no chão até parar; dano pelo impacto
		if p.body.parts.size() > 0 and is_instance_valid(p.body.parts[0]):
			var hv: Vector3 = p.body.parts[0].linear_velocity
			var hp0: Vector3 = p.body.parts[0].global_position
			var in_water: bool = main.world2.is_water(hp0.x, hp0.z) and hp0.y < main.world2.WATER_Y + 0.5
			if hv.y < fall_peak:
				fall_peak = hv.y
			# Lote 54: dano em CADA batida forte (rolando morro abaixo, quicando): a batida é a perda
			# brusca de velocidade do quadril/tronco entre um quadro e outro (antes só contava a maior
			# velocidade de queda, uma vez, quando o corpo parava)
			_rag_imp_cd -= dt
			var vmax_dv := 0.0
			for k in mini(2, p.body.parts.size()):
				var pr = p.body.parts[k]
				if is_instance_valid(pr):
					var vnow: Vector3 = pr.linear_velocity
					var vprev: Vector3 = _rag_prev[k] if k < _rag_prev.size() else vnow
					vmax_dv = maxf(vmax_dv, (vnow - vprev).length())
					if k < _rag_prev.size():
						_rag_prev[k] = vnow
					else:
						_rag_prev.append(vnow)
			if not in_water and vmax_dv > 11.0 and _rag_imp_cd <= 0.0 and _down_total > 0.05:
				_rag_imp_cd = 0.22
				var dmg_i := (vmax_dv - 11.0) * 7.5
				main.hp -= dmg_i
				main.audio.play("hit", hp0, 4.0)
				FX.blood_burst(main, hp0, Vector3.UP, 8 + int(minf(dmg_i, 40.0) * 0.3))
				if vmax_dv > 17.0:
					main.audio.play("bones", hp0, 6.0)
					p.body.add_wound("any", Vector3.DOWN, true)
				fall_peak = 0.0
			# na água o corpo boia e balança: não espera parar (antes ficava subindo e descendo sem fim)
			if in_water:
				fall_peak = 0.0
				down_t = minf(down_t, 0.6)
			elif hv.length() > 3.0 and _down_total < 9.0:
				down_t = maxf(down_t, 0.8)
		if down_t <= 0.0:
			_get_up()
		return
	if p.vehicle != null:
		_vy = 0.0
		_vehicle_weapons(dt)
		return
	# queda livre de um lugar alto: vira ragdoll ainda no ar (antes caía duro e só amolecia no chão)
	# com paraquedas e ainda alto: não vira ragdoll (dá tempo de abrir); sem abrir, a ~7 m vira
	var chute_ok: bool = p.chute or (main.has_chute and p.velocity.y > -40.0 and main.height_above_ground() > 7.0)
	# Lote 55: grito de queda do protagonista já no ar (antes só gritava se o ragdoll começasse
	# com mais de 7 m livres embaixo: pulando de prédio o ragdoll só liga a -13 m/s, já perto do
	# chão, e com paraquedas nem vira ragdoll) — uma vez por queda
	if p.is_on_floor() or p.swimming:
		_fall_yell = false
	elif not _fall_yell and p.velocity.y < -9.0 and main.pvoice != null:
		_fall_yell = true
		if main.height_above_ground() > 7.0:
			main.pvoice.say("fall")
	# Lote 55: com o código Super pulo a queda não derruba nem machuca (senão o próprio pulo matava)
	var sj: bool = main.cheats != null and main.cheats.is_on("jump")
	if not p.is_on_floor() and not p.swimming and p.pk_t < 0.0 and p.velocity.y < -13.0 and not main.vehanim.busy() and not chute_ok and not sj:
		knockdown(p.velocity, 3.2)
		return
	# queda: dano ao bater no chão rápido demais
	if p.is_on_floor():
		if _vy < -12.0 and not p.swimming and not sj:
			var impact := -_vy
			main.hp -= (impact - 12.0) * 7.0
			main.audio.play("hit", p.global_position, 2.0)
			if impact > 15.0 and main.hp > 0.0:
				knockdown(Vector3(rng.randf_range(-1, 1), 1.0, rng.randf_range(-1, 1)), 2.2)
		_vy = 0.0
	else:
		_vy = p.velocity.y
	pending_shot -= dt
	# nadando só o arpão funciona (e só debaixo d'água/na água)
	if (fire_held or pending_shot > 0.0) and cool <= 0.0 and (not p.swimming or weapon == "harpoon") and carrying == null:
		var auto: bool = wd(weapon).auto
		pending_shot = 0.0
		if weapon != "fist":
			last_shot_t = Time.get_ticks_msec() / 1000.0
		shoot()
		if not auto:
			fire_held = false

## direção de disparo: câmera (mira manual) ou para onde a câmera está virada (quadril)
func _aim_ray() -> Array:
	var cam: Camera3D = main.cam
	var vp := main.get_viewport()
	var c := vp.get_visible_rect().size * 0.5
	return [cam.project_ray_origin(c), cam.project_ray_normal(c)]

func shoot() -> void:
	if carrying:
		drop_body(true)     # carregando um corpo: o botão de ataque arremessa
		cool = 0.6
		return
	var p = main.player
	var d: Dictionary = wd(weapon)
	cool = d.rate
	if p.chute:
		p.chute_shooting = 1.2
	var fwd := Vector3(sin(main.cam_yaw + PI), 0, cos(main.cam_yaw + PI))
	if weapon == "fist":
		_punch(fwd)
		return
	if banana_on():
		_banana_shot(p, fwd)
		return
	if ammo.get(weapon, 0) <= 0:
		cycle()
		return
	if weapon == "harpoon" and not p.swimming:
		main._msg("O arpão só funciona dentro d'água", true)
		cool = 0.6
		return
	if reload_t > 0.0:
		return
	if MAG.has(weapon) and _clip(weapon) <= 0:
		reload()
		return
	ammo[weapon] -= 1
	if MAG.has(weapon):
		clip[weapon] = _clip(weapon) - 1
	# recuo: a câmera sobe um pouco a cada tiro (mais forte nas armas pesadas)
	if aim:
		main.cam_pitch = minf(main.cam_pitch + RECOIL.get(weapon, 0.3) * vmult(weapon, "recoil") * 0.035, 1.0)
	aim_t = 1.6
	# silenciador: a polícia só percebe se um policial estiver bem perto
	if not silenced() or main.police.cop_near(p.global_position, 22.0):
		main.police.armed_t = 5.0
	if d.get("throw", false):
		_throw_grenade(fwd)
		# acabou a granada/molotov: troca sozinho para a outra do mesmo grupo, se tiver
		if weapon in ["grenade", "molotov"] and ammo.get(weapon, 0) <= 0:
			var other := "molotov" if weapon == "grenade" else "grenade"
			if owned.get(other, false) and ammo.get(other, 0) > 0:
				weapon = other
				vsel["grenade"] = "molotov" if other == "molotov" else "frag"
				_equip()
		return
	if weapon == "harpoon":
		_harpoon()
		return
	var muzzle: Vector3 = p.global_position + Vector3(0, 1.38, 0)
	var dir := fwd
	var t = null
	var ray := _aim_ray()
	var aim_who = null
	var aim_zone := "torso"
	var aim_pt := Vector3.ZERO
	if aim:
		# mira manual: o ponto sob a retícula
		var hit := _ray_hit(ray[0], ray[1], d.range + 10.0)
		aim_pt = hit.pos
		aim_who = hit.who
		aim_zone = hit.get("zone", "torso")
		dir = (aim_pt - muzzle).normalized()
		_face(aim_pt)
	else:
		t = _target(fwd, d.range, 0.55)
		if t:
			dir = (t.global_position + Vector3(0, 1.2, 0) - muzzle).normalized()
			_face(t.global_position)
	muzzle += Vector3(dir.x, 0, dir.z).normalized() * 0.65
	var tip: Vector3 = p.body.muzzle_pos(muzzle) if p.body and p.body.has_method("muzzle_pos") else muzzle
	if d.get("rocket", false):
		_fire_rocket(muzzle, dir)
		return
	if silenced():
		main.audio.play("shot_" + weapon if main.audio.sounds.has("shot_" + weapon) else "shot", muzzle, -18.0)    # "tuf" abafado
	else:
		main.audio.play("shot_" + weapon if main.audio.sounds.has("shot_" + weapon) else "shot", muzzle, 2.0 if weapon in ["shotgun", "sniper"] else 0.0)
		# Disparo não silenciado: os pedestres próximos percebem o estampido e procuram abrigo.
		main.gunshot_id += 1
		main.gunshot_pos = muzzle
		main.gunshot_msec = Time.get_ticks_msec()
	var pellets: int = d.get("pellets", 1)
	_boom_pt = Vector3.INF
	for k in pellets:
		var sd: Vector3 = (dir + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * d.spread).normalized()
		var end: Vector3
		# retícula em cima de alguém (ex.: policial num telhado mais alto): vale se a arma enxerga
		# o ponto mirado ou a cabeça dele (antes o raio da arma batia na mureta e nunca acertava)
		if aim and aim_who != null and is_instance_valid(aim_who) and not aim_who.down:
			var head_pt: Vector3 = aim_who.global_position + Vector3(0, 1.62, 0)
			var vis_aim := _los(muzzle, aim_pt)
			if vis_aim or _los(muzzle, head_pt):
				if rng.randf() < (0.97 if pellets == 1 else 0.7):
					_damage(aim_who, d.dmg, sd, aim_zone if vis_aim else "head")
					_tr(tip, aim_pt if vis_aim else head_pt)
					continue
		if t != null and not aim:
			if rng.randf() < (0.9 if pellets == 1 else 0.6):
				end = t.global_position + Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.9, 1.5), rng.randf_range(-0.2, 0.2))
				var rz := rng.randf()
				_damage(t, d.dmg, sd, "torso" if rz < 0.55 else ("leg" if rz < 0.75 else ("arm" if rz < 0.9 else "head")))
				_tr(tip, end)
				continue
		var h := _ray_hit(muzzle, sd, d.range)
		var vh := _vehicle_parts(muzzle, sd, muzzle.distance_to(h.pos) + 0.3, h.get("car"))
		if not vh.is_empty():
			end = vh.pos
			_hit_vehicle_part(vh, d.dmg)
			_tr(tip, end)
			continue
		end = h.pos
		var wc: Vector3 = main.water_cross(muzzle, end)
		if wc != Vector3.INF:
			FX.splash(main, wc, 0.25)       # tiro na água: respingo
			_tr(tip, wc)
			continue
		if h.car != null and h.car.has_method("burst_tire"):
			var lp: Vector3 = h.car.global_transform.affine_inverse() * end
			if lp.y > 0.95:
				h.car.unlocked = true       # tiro no vidro: porta destrancada
		if h.who != null:
			_damage(h.who, d.dmg, sd, h.get("zone", "torso"))
		elif h.car != null:
			var part: String = h.car.hit_at(end, d.dmg) if h.car.has_method("hit_at") else ""
			h.car.take_damage(d.dmg * (0.1 if part == "gunner" else 0.35))
			main.bullet_mark(end, h.get("normal", -sd), h.car)
		elif h.hit:
			var hc = h.get("col")
			if hc != null and hc is Node and hc.has_meta("pump") and main.places:
				main.places.hit_pump(hc, d.dmg)       # bomba de gasolina
			main.bullet_mark(end, h.get("normal", -sd), hc)
		_tr(tip, end)
	# Lote 55: código Tiros explosivos — o ponto onde o tiro parou explode (uma vez por disparo)
	if _boom_pt != Vector3.INF and main.cheats != null and main.cheats.is_on("boom") and _boom_pt.distance_to(p.global_position) > 4.5:
		main.explode_at(_boom_pt, 4.5, 110.0)
	# tiros assustam quem está perto (com silenciador quase ninguém ouve: só quem está do lado)
	var hear: float = 6.0 if silenced() else 28.0
	if main.dogs:
		main.dogs.scare(p.global_position, hear * 1.2)
	for q in main.peds:
		if is_instance_valid(q) and q.global_position.distance_to(p.global_position) < hear:
			q.scare()
	if main.wanted == 0 and _peds_near(p.global_position, 5.0 if silenced() else 22.0):
		main._add_wanted(1)
	if ammo[weapon] <= 0:
		cycle()

## arpão: única arma debaixo d'água. Acerta tubarão, moreias/barracudas e espanta a baleia
func _harpoon() -> void:
	var p = main.player
	var ray := _aim_ray()
	var from: Vector3 = p.global_position + Vector3(0, 1.1, 0)
	var dir: Vector3 = ray[1]
	var best = null
	var bt := 26.0
	var cands: Array = []
	if main.islets:
		cands += main.islets.alive_animals()
	var shark_nodes: Array = main.sharks.map(func(x): return x.n).filter(func(n): return is_instance_valid(n))
	cands += shark_nodes
	if main.sea and main.sea.whale and is_instance_valid(main.sea.whale):
		cands.append(main.sea.whale)
	for c in cands:
		var rel: Vector3 = c.global_position - from
		var t := rel.dot(dir)
		if t < 0.5 or t > bt:
			continue
		var rad := 1.3 if c in shark_nodes else (4.5 if main.sea and c == main.sea.whale else 0.9)
		if (from + dir * t).distance_to(c.global_position) < rad + t * 0.05:
			bt = t
			best = c
	var end := from + dir * bt
	W.tracer(main, from + dir * 0.6, end)
	main.audio.play("shot_pistol" if main.audio.sounds.has("shot_pistol") else "shot", from, -8.0)
	if best == null:
		return
	FX.blood_burst(main, end, -dir, 18)
	if best in shark_nodes:
		main.harpoon_shark(best, 140.0)
	elif main.sea and best == main.sea.whale:
		main.sea.whale_cd = 60.0
		main.sea.whale.queue_free()
		main.sea.whale = null
		main._msg("A baleia fugiu!", true)
	else:
		best.damage(140.0, dir, false)

func _los(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [main.player.get_rid()]
	if main.player.vehicle:
		q.exclude.append(main.player.vehicle.get_rid())
	var r := main.get_world_3d().direct_space_state.intersect_ray(q)
	return r.is_empty() or a.distance_to(r.position) > a.distance_to(b) - 0.35

## pneus e motoristas na linha do tiro (antes do primeiro obstáculo)
func _vehicle_parts(from: Vector3, dir: Vector3, maxd: float, hit_car = null) -> Dictionary:
	var best := {}
	var bt := maxd
	for c in main.cars:
		if not is_instance_valid(c) or c == main.player.vehicle or not (c is VehicleBody3D):
			continue
		if c.global_position.distance_to(from) > maxd + 6.0:
			continue
		# Lote 46: o raio para na lataria (caixa de colisão do carro), mas quem está sentado lá
		# dentro fica atrás dela: para o próprio carro atingido, olha até o outro lado da cabine
		var lim: float = bt + (3.2 if c == hit_car else 0.0)
		for w in c.wheels:
			var cpos: Vector3 = w.global_position
			var t := (cpos - from).dot(dir)
			if t < 0.3 or t > bt:
				continue
			if (from + dir * t).distance_to(cpos) < c.wheel_r * 1.05:
				bt = t
				best = {"kind": "wheel", "car": c, "w": w, "pos": from + dir * t}
		var drv = main.traffic_sys.driver_of(c)
		if drv == null and c.has_meta("drv_node"):
			drv = c.get_meta("drv_node")       # Lote 45: motorista/piloto da polícia também leva tiro
		var occ: Array = []
		if drv and is_instance_valid(drv) and drv is Node3D and not drv.slumped:
			occ.append(["driver", drv])
		var pas = c.get_meta("pas_node") if c.has_meta("pas_node") else null
		if pas and is_instance_valid(pas) and not pas.slumped:
			occ.append(["pas", pas])
		for o in occ:
			# cabeça e peito (sentado): antes só a cabeça, com raio pequeno
			for hy in [[1.15, 0.36], [0.72, 0.42]]:
				var dc: Vector3 = o[1].global_transform * Vector3(0, hy[0], 0)
				var t2 := (dc - from).dot(dir)
				if t2 > 0.3 and t2 < minf(lim, bt + (3.2 if c == hit_car else 0.0)) and (from + dir * t2).distance_to(dc) < hy[1]:
					bt = t2
					lim = bt
					best = {"kind": o[0], "car": c, "pos": from + dir * t2}
	return best

func _hit_vehicle_part(vh: Dictionary, dmg: float) -> void:
	var c = vh.car
	if vh.kind == "wheel":
		c.burst_tire(vh.w)
		main.audio.play("hit", vh.pos, 2.0)
	elif vh.kind == "pas":
		FX.blood_burst(main, vh.pos, Vector3.UP, 14)
		if c.has_method("break_glass"):
			c.break_glass()
		main.police.shoot_passenger(c, dmg)
		main.audio.play("scream", vh.pos, -4.0)
	else:
		FX.blood_burst(main, vh.pos, Vector3.UP, 14)
		if main.police.shoot_driver(c, dmg):
			main.audio.play("scream", vh.pos, -4.0)
			return
		main.traffic_sys.kill_driver(c)
		if c.has_meta("pas_node"):
			main.get_tree().create_timer(2.2).timeout.connect(func(): main.police.partner_out(c))
		if c.get("police") == true:
			main.police.cop_attacked(c.global_position)      # atirou no policial: +2 estrelas na hora
		else:
			main._add_wanted(1)
		main.audio.play("scream", vh.pos, -4.0)

func _peds_near(pos: Vector3, r: float) -> bool:
	for q in main.peds:
		if is_instance_valid(q) and not q.down and q.global_position.distance_to(pos) < r:
			return true
	return false

## raio contra pedestres/policiais (cápsulas) e contra o mundo/veículos (física)
func _ray_hit(from: Vector3, dir: Vector3, length: float) -> Dictionary:
	var best_t := length
	var who = null
	var head := false
	var zone := "torso"
	var rag_part = null
	for c in main.peds + cops + main.missions.hostiles() + (main.islets.alive_animals().filter(func(a): return not a.water) if main.islets else []):
		if not is_instance_valid(c) or c.down:
			continue
		# Lote 54: caído (ragdoll, ainda vivo): o tiro acerta as peças do corpo deitado (antes testava
		# o eixo em pé no lugar onde ele estava = a bala passava por dentro até ele levantar)
		var cb = c.get("body")
		if cb != null and is_instance_valid(cb) and cb.get("ragdolled") == true and cb.parts.size() > 0:
			var hr: Array = _rag_ray(cb, from, dir, best_t)
			if not hr.is_empty():
				best_t = hr[0]
				who = c
				zone = hr[1]
				head = zone == "head"
				rag_part = hr[2]
			continue
		var base: Vector3 = c.global_position
		# ponto do raio mais próximo do eixo vertical do corpo
		var rel := base - from
		var tt := rel.dot(dir)
		if tt < 0.3 or tt > best_t:
			continue
		var pt := from + dir * tt
		var dy := pt.y - base.y
		if dy < 0.0 or dy > 1.85:
			continue
		var horiz := Vector2(pt.x - base.x, pt.z - base.z).length()
		if horiz < 0.38:
			best_t = tt
			who = c
			head = dy > 1.5
			# parte do corpo atingida: cabeça, pernas, braços (laterais na altura do tronco) ou tronco
			zone = "head" if dy > 1.5 else ("leg" if dy < 0.9 else ("arm" if horiz > 0.22 else "torso"))
	# alvos extras (feridos deitados nas macas, tripulantes da lancha): eixo do corpo em 5 pontos
	var shot_x = null
	for sx in main.shootables:
		var hh = sx.h
		if not is_instance_valid(hh) or hh.ragdolled or not hh.is_visible_in_tree():
			continue
		for kk in 5:
			var bp: Vector3 = hh.to_global(Vector3(0, 0.25 + 0.35 * kk, 0))
			var tt2 := (bp - from).dot(dir)
			if tt2 < 0.3 or tt2 > best_t:
				continue
			if (from + dir * tt2).distance_to(bp) < 0.3:
				best_t = tt2
				shot_x = sx
				who = null
				break
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * length, 1 | 16)
	q.exclude = [main.player.get_rid()]
	var r := main.get_world_3d().direct_space_state.intersect_ray(q)
	if not r.is_empty():
		var rd: float = from.distance_to(r.position)
		if rd < best_t:
			var col = r.collider
			if col != null and col.has_meta("veh"):
				col = col.get_meta("veh")      # hélice/cabine do helicóptero (camada só de tiro)
			var car = col if col != null and col.has_method("take_damage") else null
			return {"pos": r.position, "who": null, "car": car, "hit": true, "normal": r.normal, "col": col}
	if shot_x != null and who == null:
		main.shootables.erase(shot_x)
		shot_x.cb.call(dir)
		return {"pos": from + dir * best_t, "who": null, "car": null, "hit": true, "head": false, "zone": "torso"}
	if rag_part != null and who != null and is_instance_valid(rag_part):
		rag_part.apply_impulse(dir * 9.0, (from + dir * best_t) - rag_part.global_position)
	return {"pos": from + dir * best_t, "who": who, "car": null, "hit": who != null, "head": head, "zone": zone}

## raio × peças do ragdoll (cápsulas): [distância, zona, peça] ou []
func _rag_ray(cb, from: Vector3, dir: Vector3, max_t: float) -> Array:
	var best: Array = []
	var bt := max_t
	var order: Array = cb.RAG_ORDER
	for k in mini(order.size(), cb.parts.size()):
		var rb = cb.parts[k]
		if not is_instance_valid(rb) or rb.has_meta("torn"):
			continue
		var n: String = order[k]
		var sp: Dictionary = cb.spec.get(n, {"len": 0.4, "rad": 0.1})
		var down := 1.0 if n in ["chest", "head", "hips"] else -1.0
		var a0: Vector3 = rb.global_position
		var a1: Vector3 = a0 + rb.global_transform.basis.y.normalized() * (down * float(sp.len))
		# menor distância entre o raio (from + dir·t) e o segmento a0..a1
		var u := a1 - a0
		var w0 := from - a0
		var aa := dir.dot(dir)
		var bb := dir.dot(u)
		var cc := u.dot(u)
		var dd := dir.dot(w0)
		var ee := u.dot(w0)
		var den := aa * cc - bb * bb
		var tr := 0.0
		var sr := 0.0
		if den > 1e-6:
			sr = clampf((aa * ee - bb * dd) / den, 0.0, 1.0)
		tr = (bb * sr - dd) / aa
		if tr < 0.3 or tr > bt:
			continue
		var dist := (from + dir * tr).distance_to(a0 + u * sr)
		if dist < float(sp.rad) + 0.07:
			bt = tr
			var zn := "torso"
			if n == "head":
				zn = "head"
			elif n.begins_with("thigh") or n.begins_with("shin"):
				zn = "leg"
			elif n.begins_with("upper") or n.begins_with("fore"):
				zn = "arm"
			best = [tr, zn, rb]
	return best

# ---------------------------------------------------------------- soco em combo
func _punch(fwd: Vector3) -> void:
	var p = main.player
	if combo_t <= 0.0:
		combo = 0
	# combo: jab, direto, cruzado, gancho e chute (os dois últimos derrubam)
	var seq := [0, 1, 4, 3, 2]
	var kind: int = seq[combo % seq.size()]
	combo += 1
	combo_t = 0.9
	cool = {0: 0.26, 1: 0.3, 4: 0.36, 3: 0.45, 2: 0.55}[kind]
	p.body.punch_kind = kind
	p.body.punch_t = 0.3
	var t = _target(fwd, 2.8, 1.2)
	if lock != null and is_instance_valid(lock) and not lock.down and _tpos(lock).distance_to(p.global_position) < 3.4:
		t = lock          # alvo travado: o soco vai nele (o personagem vira para ele)
	# caído/nocauteado no chão: chute/pisão; apanhar muito no chão mata (tela vermelha)
	if t and t.get("knocked") is float and t.knocked > 0.0 and t.has_method("hit"):
		var tp0: Vector3 = _tpos(t)
		_face(tp0)
		if Vector2(tp0.x - p.global_position.x, tp0.z - p.global_position.z).length() < 2.4:
			p.body.punch_kind = 2
			main.audio.play("kick", tp0, 2.0)
			t.hp -= 13.0
			FX.blood_burst(main, tp0 + Vector3(0, 0.3, 0), Vector3.UP, 8)
			if t.hp <= 0.0:
				t.hit(p, (tp0 - p.global_position).normalized() * 2.0, false)
				main.hud.flash_col = Color(0.85, 0.0, 0.0)
				main.hud.flash = 0.45
				cop_crime(t, 2 if t in cops else 1, true)
				lock = null
			return
	if t:
		_face(t.global_position)
		var to: Vector3 = t.global_position - p.global_position
		to.y = 0
		if to.length() > 1.3:
			p.velocity += to.normalized() * 6.0      # avança até o alvo
		if to.length() < 2.3:
			# esquiva do NPC que está brigando
			if t.get("mode") == "brawl" and rng.randf() < 0.22 and kind != 2:
				t.dodge(to.normalized())
				main.audio.play("swoosh", t.global_position, -4.0)
				return
			var dmg: float = {0: 12.0, 1: 14.0, 4: 18.0, 3: 26.0, 2: 30.0}[kind]
			_melee_witness(t)
			if main.places:
				dmg *= main.places.punch_mult()        # academia: força
			# Lote 55: código Super soco — o alvo sai voando
			if main.cheats != null and main.cheats.is_on("punch"):
				_melee_witness(t)
				main.audio.play("explosion" if kind >= 2 else "kick", t.global_position, 2.0)
				var fly: Vector3 = to.normalized() * 26.0 + Vector3(0, 11.0, 0)
				if t in cops:
					cop_crime(t, 2, true)
				elif main.wanted == 0 and not (t in main.missions.hostiles()):
					main._add_wanted(1)
				if t.has_method("hit"):
					t.hit(p, fly, false)
				else:
					_damage(t, 9999.0, to.normalized())
				return
			if t.get("mode") == "brawl" and t.get("blocking"):
				dmg *= 0.35
			main.audio.play("kick" if kind == 2 else "punch", t.global_position, 2.0 if kind >= 2 else 0.0)
			var dir: Vector3 = to.normalized()
			var finisher := kind == 2 or kind == 3
			# pedestre: apanhou até quase o fim (ou golpe final) → NOCAUTE (cai desacordado, tela amarela)
			if t.has_method("knockout") and not t.get("ko") and (t.hp - dmg <= 25.0):
				t.hp = 50.0          # desacordado: precisa de vários chutes para morrer
				t.knockout(dir * (5.0 if finisher else 3.0) + Vector3(0, 1.5, 0))
				main.audio.play("kick" if kind == 2 else "punch", t.global_position, 4.0)
				main.hud.flash_col = Color(1.0, 0.85, 0.1)
				main.hud.flash = 0.4
				main.hud.banner("NOCAUTE!", Color(1, 0.85, 0.2), 1.6)
				if main.wanted == 0 and t.get("mode") != "brawl":
					main._add_wanted(1)
				return
			if t.has_method("hit") and finisher and t.hp - dmg <= 0.0:
				t.hit(p, dir * 7.0 + Vector3(0, 2.5 if kind == 3 else 1.5, 0), false)
				cop_crime(t, 2 if t in cops else 1, true)
				if not (t in cops):
					main.audio.play("scream", t.global_position, -4.0)
			elif t.has_method("knock") and finisher and t.hp - dmg > 0.0 and rng.randf() < 0.7:
				t.knock(dir * (6.0 if kind == 2 else 3.0) + Vector3(0, 3.0 if kind == 3 else 1.0, 0), dmg)
				if t.get("mode") != "brawl" and main.wanted == 0 and not (t in main.missions.hostiles()):
					main._add_wanted(1)
			else:
				if t.get("body") and not t.body.ragdolled:
					t.body.hurt_t = 0.35
					t.body.hurt_side = 1.0 if kind in [0, 4] else -1.0
				if t is Node3D:
					t.global_position += dir * (0.25 + 0.1 * kind)
				_damage(t, dmg, dir)
			if t in cops and main.wanted == 0:
				cop_crime(t, 1, false)
			return
	main.audio.play("swoosh", p.global_position, -6.0)

## Lote 47: quem vê o jogador bater em alguém reage (antes só tiro/morte assustava; os clientes do
## shopping e os atendentes ficavam parados olhando). 1 vez a cada 1,5 s.
var _mw_t := 0
func _melee_witness(t) -> void:
	var now := Time.get_ticks_msec()
	if now - _mw_t < 1500:
		return
	_mw_t = now
	var tp: Vector3 = _tpos(t)
	for q in main.peds:
		if is_instance_valid(q) and q != t and not q.down and absf(q.global_position.y - tp.y) < 3.0 and q.global_position.distance_to(tp) < 14.0:
			if q.mode in ["brawl", "hostage", "handsup", "escort"]:
				continue
			if q.mode == "clerk" and not q.has_meta("shopper"):
				continue
			q.scare()

## posição real do alvo (no chão o corpo é o ragdoll, não o nó)
func _tpos(t) -> Vector3:
	if t.get("body") and t.body.ragdolled and t.body.parts.size() > 0 and is_instance_valid(t.body.parts[0]):
		return t.body.parts[0].global_position
	return t.global_position

# ---------------------------------------------------------------- mira no soco e esquiva
var lock = null              # NPC travado (desarmado: o soco sempre vai nele)
var _lock_mark: MeshInstance3D
var dodge_t := 0.0           # esquivando: socos e chutes não acertam o jogador
func _lock_tick(dt: float) -> void:
	dodge_t -= dt
	var p = main.player
	var on: bool = weapon == "fist" and p.vehicle == null and not dead and down_t <= 0.0 and not p.swimming
	if on:
		var ok: bool = lock != null and is_instance_valid(lock) and not lock.down and _tpos(lock).distance_to(p.global_position) < 9.0
		if not ok:
			lock = null
			var f := -Vector3(sin(p.cam_yaw), 0, cos(p.cam_yaw))     # para onde a câmera olha
			# prioridade: quem está brigando com você / hostil; senão o mais perto à frente
			var best = null
			var bs := 1e9
			for c in main.peds + cops + main.missions.hostiles():
				if not is_instance_valid(c) or c.down or c.get("is_animal") == true:
					continue
				var to: Vector3 = _tpos(c) - p.global_position
				to.y = 0
				var d := to.length()
				if d > 6.0 or d < 0.1:
					continue
				var sc := d * (1.0 + f.angle_to(to / d))
				if c.get("mode") == "brawl" or c in cops or c in main.missions.hostiles():
					sc *= 0.4
				if sc < bs:
					bs = sc
					best = c
			lock = best
	else:
		lock = null
	main.hud.dodge_avail = on and lock != null
	if _lock_mark == null:
		_lock_mark = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.16
		cm.bottom_radius = 0.0
		cm.height = 0.26
		cm.radial_segments = 4
		_lock_mark.mesh = cm
		_lock_mark.material_override = M.emissive(Color(1.0, 0.25, 0.15), 2.5)
		_lock_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		main.add_child(_lock_mark)
	_lock_mark.visible = lock != null
	if lock != null:
		var tp: Vector3 = _tpos(lock)
		var ko: bool = lock.get("knocked") is float and lock.knocked > 0.0
		_lock_mark.global_position = tp + Vector3(0, 0.9 if ko else 2.25 + sin(Time.get_ticks_msec() * 0.006) * 0.05, 0)
		_lock_mark.rotate_y(dt * 3.0)
		_lock_mark.material_override = M.emissive(Color(1.0, 0.85, 0.1) if ko else Color(1.0, 0.25, 0.15), 2.5)

## botão ESQUIVA: pulo rápido para o lado (ou para trás) longe do golpe
func dodge() -> void:
	var p = main.player
	if dodge_t > -0.25 or p.vehicle != null or dead or down_t > 0.0:
		return
	dodge_t = 0.45
	var away := Vector3(sin(p.cam_yaw), 0, cos(p.cam_yaw))      # para trás (em relação à câmera)
	if lock != null and is_instance_valid(lock):
		var to: Vector3 = p.global_position - _tpos(lock)
		to.y = 0
		var side := Vector3(-to.z, 0, to.x).normalized() * (1.0 if rng.randf() < 0.5 else -1.0)
		away = (to.normalized() * 0.5 + side).normalized()
	var mv: Vector2 = p.move_input
	if mv.length() > 0.3:
		var f2 := Vector3(sin(p.cam_yaw), 0, cos(p.cam_yaw))
		var r2 := Vector3(-f2.z, 0, f2.x)
		away = (f2 * mv.y + r2 * mv.x).normalized()
	p.velocity += away * 9.0
	p.body.dodge_t = 0.45
	p.body.dodge_side = signf(p.body.global_transform.basis.x.dot(away))
	main.audio.play("swoosh", p.global_position, -2.0)

## NPC brigando acerta o jogador
func melee_hit_player(dmg: float, from: Vector3) -> void:
	if dead or down_t > 0.0 or main.player.vehicle != null or main.ai_ignore:
		return
	if dodge_t > 0.0:
		main.audio.play("swoosh", main.player.global_position, -4.0)
		return          # esquivou
	var p = main.player
	main.hp -= dmg
	main.hud.flash = 0.2
	main.audio.play("punch", p.global_position, 0.0)
	var dir: Vector3 = p.global_position - from
	dir.y = 0
	dir = dir.normalized()
	p.velocity += dir * 3.5
	if p.body and not p.body.ragdolled:
		p.body.hurt_t = 0.35
		p.body.hurt_side = 1.0 if rng.randf() < 0.5 else -1.0
	if dmg > 15.0 and rng.randf() < 0.35 and main.hp > 0.0:
		knockdown(dir * 3.0 + Vector3(0, 1.0, 0), 1.8)

# ---------------------------------------------------------------- banana explosiva (Lote 47)
func _banana_shot(p, fwd: Vector3) -> void:
	if p.vehicle != null:
		return
	banana -= 1
	aim_t = 1.6
	main.police.armed_t = 5.0
	var muzzle: Vector3 = p.global_position + Vector3(0, 1.38, 0)
	var dir := fwd
	if aim:
		var ray := _aim_ray()
		var hit := _ray_hit(ray[0], ray[1], 120.0)
		dir = (hit.pos - muzzle).normalized()
		_face(hit.pos)
	else:
		var t = _target(fwd, 60.0, 0.55)
		if t:
			dir = (t.global_position + Vector3(0, 1.0, 0) - muzzle).normalized()
			_face(t.global_position)
	if aim:
		main.cam_pitch = minf(main.cam_pitch + 0.05, 1.0)
	muzzle += Vector3(dir.x, 0, dir.z).normalized() * 0.65
	main.audio.play("swoosh" if main.audio.sounds.has("swoosh") else "shot", muzzle, 2.0)
	var n := Node3D.new()
	var yel := M.plain(Color(0.97, 0.83, 0.16), 0.55)
	for k in 3:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.09, 0.09, 0.16)
		mi.mesh = bm
		mi.material_override = yel if k < 2 else M.plain(Color(0.3, 0.2, 0.08), 0.8)
		mi.position = Vector3(0, -absf(k - 1.0) * 0.05 + 0.05, (k - 1.0) * 0.14)
		mi.rotation.x = (k - 1.0) * 0.45
		n.add_child(mi)
	main.add_child(n)
	n.add_to_group("tmp")
	n.global_position = muzzle
	n.look_at(muzzle + dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	rockets.append({"n": n, "dir": dir, "t": 0.0, "spd": 34.0, "spin": true})
	if banana <= 0:
		vsel["pistol"] = W.variants("pistol")[0].id
		if ammo.get("pistol", 0) <= 0:
			cycle()
		else:
			_equip()

# ---------------------------------------------------------------- foguete e granada
func _fire_rocket(from: Vector3, dir: Vector3) -> void:
	main.audio.play("rocket", from)
	var n := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.12, 0.6)
	n.mesh = bm
	n.material_override = M.plain(Color(0.25, 0.3, 0.18), 0.6)
	main.add_child(n)
	n.add_to_group("tmp")
	n.global_position = from
	n.look_at(from + dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	FX.fire_emitter(n, Vector3(0, 0, 0.35))
	rockets.append({"n": n, "dir": dir, "t": 0.0})

# ---------------------------------------------------------------- veículos armados (caça e helicóptero de ataque)
var missile_held := false
var _vg_cool := 0.0
var _vm_cool := 0.0
var _vm_side := 1.0
func _vehicle_weapons(dt: float) -> void:
	var c = main.player.vehicle
	_vg_cool -= dt
	_vm_cool -= dt
	if c == null or not c.get("armed") or c.dead:
		return
	var b: Basis = c.global_transform.basis
	var nose: Vector3 = c.global_position + b.z * (c.body_size.z * 0.5 + 1.2) + b.y * 1.1
	# mira: para onde a câmera olha (o helicóptero mira o chão inclinando a câmera)
	var dir: Vector3 = -main.cam.global_transform.basis.z
	if c.kind == "plane":
		dir = (b.z * 0.75 + dir * 0.25).normalized()
	# Lote 55: tanque — canhão pela ponta do cano (para onde a torre aponta), metralhadora de cima
	if c.kind == "tank":
		nose = c.global_position + Vector3(0, 3.2, 0) + dir * 1.5
		if missile_held and _vm_cool <= 0.0:
			_vm_cool = 1.8
			var tip: Vector3 = c.barrel_tip()
			var bd: Vector3 = (tip - (c.barrel.global_position)).normalized()
			_fire_rocket(tip, bd)
			rockets[-1]["spd"] = 85.0
			rockets[-1]["ex"] = [c.get_rid()]
			main.audio.play("tank" if main.audio.sounds.has("tank") else "explosion", tip, 6.0)
			main.police.armed_t = 5.0
			return
	if fire_held and _vg_cool <= 0.0:
		_vg_cool = 0.075
		main.audio.play("shot_smg" if main.audio.sounds.has("shot_smg") else "shot", nose, 3.0)
		var sd := (dir + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.018).normalized()
		var from: Vector3 = nose + b.x * (0.7 if rng.randf() < 0.5 else -0.7)
		var h := _ray_hit(from, sd, 320.0)
		if h.who != null:
			_damage(h.who, 60.0, sd, "torso")
		elif h.car != null and h.car != c:
			if h.car.has_method("hit_at"):
				h.car.hit_at(h.pos, 30.0)
			h.car.take_damage(22.0)
			FX.sparks(main, h.pos)
		elif h.hit:
			FX.sparks(main, h.pos)
		W.tracer(main, from, h.pos)
		main.police.armed_t = 5.0
		if main.wanted < 2:
			main._add_wanted(1)
	if missile_held and _vm_cool <= 0.0:
		_vm_cool = 0.85
		_vm_side = -_vm_side
		_fire_rocket(nose + b.x * 1.6 * _vm_side - b.y * 0.4, dir)
		rockets[-1]["spd"] = 70.0 + maxf(0.0, c.forward_speed())
		rockets[-1]["ex"] = [c.get_rid()]
		main.police.armed_t = 5.0
		if main.wanted < 3:
			main._add_wanted(1)

func _throw_grenade(fwd: Vector3) -> void:
	var p = main.player
	p.body.throw_t = 0.5
	var dir := fwd
	# a direção da câmera decide a força: olhando para baixo cai perto, para cima vai longe
	var ray := _aim_ray()
	var cdir: Vector3 = ray[1]
	if aim:
		dir = cdir
	var rb := RigidBody3D.new()
	rb.collision_layer = 4
	rb.collision_mask = 1
	rb.mass = 0.5
	# quica e para (antes deslizava pelo chão e ia longe demais)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.42
	pm.friction = 1.0
	pm.rough = true
	rb.physics_material_override = pm
	rb.linear_damp = 0.25
	rb.angular_damp = 1.5
	rb.continuous_cd = true
	rb.contact_monitor = true
	rb.max_contacts_reported = 2
	rb.body_entered.connect(func(_b):
		if is_instance_valid(rb):
			# cada quique perde boa parte da velocidade na horizontal (rolar curto)
			var v := rb.linear_velocity
			rb.linear_velocity = Vector3(v.x * 0.45, v.y, v.z * 0.45)
			rb.angular_velocity *= 0.5
			if v.length() > 2.0:
				main.audio.play("hit", rb.global_position, -14.0))
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 0.08
	cs.shape = sp
	rb.add_child(cs)
	var mol: bool = weapon == "molotov"
	rb.add_child(W.gun_mesh(weapon if mol else "grenade"))
	if mol:
		# molotov: quebra no 1º impacto e vira poça de fogo
		rb.body_entered.connect(func(_b2):
			if is_instance_valid(rb) and not rb.has_meta("broke"):
				rb.set_meta("broke", true)
				var bp := rb.global_position
				rb.queue_free()
				main.fire.molotov_at(bp))
	main.add_child(rb)
	rb.add_to_group("tmp")
	rb.global_position = p.global_position + Vector3(0, 1.7, 0) + Vector3(dir.x, 0, dir.z).normalized() * 0.5
	var k: float = clampf((cdir.y + 0.45) / 0.8, 0.0, 1.0)
	var hs: float = lerpf(4.5, 15.0, k)
	rb.linear_velocity = Vector3(dir.x, 0, dir.z).normalized() * hs + Vector3(0, lerpf(3.0, 7.5, k), 0)
	rb.angular_velocity = Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
	grenades.append({"n": rb, "t": 6.0 if mol else 2.3, "mol": mol})
	for q in main.peds:
		if is_instance_valid(q) and q.global_position.distance_to(rb.global_position) < 20.0:
			q.scare()

func _projectiles(dt: float) -> void:
	for r in rockets.duplicate():
		var n: Node3D = r.n
		r.t += dt
		var step: Vector3 = r.dir * r.get("spd", 48.0) * dt
		var from := n.global_position
		var to := from + step
		var boom: bool = r.t > 3.0
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		q.exclude = [main.player.get_rid()] + r.get("ex", [])
		var hit := main.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			to = hit.position
			boom = true
		for c in main.peds + cops + main.missions.hostiles():
			if is_instance_valid(c) and not c.down and c.global_position.distance_to(to - Vector3(0, 1.0, 0)) < 1.0:
				boom = true
		n.global_position = to
		if r.get("spin", false):
			n.rotate_object_local(Vector3.RIGHT, dt * 14.0)     # banana girando no ar
		if boom:
			main.explode_at(to, 7.0, 220.0)
			n.queue_free()
			rockets.erase(r)
	for g in grenades.duplicate():
		g.t -= dt
		if not is_instance_valid(g.n):
			grenades.erase(g)
			continue
		if g.t <= 0.0:
			if g.get("mol", false):
				main.fire.molotov_at(g.n.global_position)
			else:
				main.explode_at(g.n.global_position, 7.5, 200.0)
			g.n.queue_free()
			grenades.erase(g)

func _face(pos: Vector3) -> void:
	var p = main.player
	if p.chute:
		p.chute_shooting = 1.2        # de paraquedas: solta um freio e atira (o rumo do voo não muda)
		return
	var to: Vector3 = pos - p.global_position
	p.body.rotation.y = atan2(to.x, to.z)

## alvo mais próximo à frente (pedestre, policial ou capanga vivo)
func _target(fwd: Vector3, rng_max: float, cone: float):
	var p = main.player
	var best = null
	var bs := 1e9
	var cands: Array = main.peds + cops + main.missions.hostiles() + (main.islets.alive_animals().filter(func(a): return not a.water) if main.islets else [])
	for c in cands:
		if not is_instance_valid(c) or c.down:
			continue
		var to: Vector3 = c.global_position - p.global_position
		to.y = 0
		var dd := to.length()
		if dd > rng_max or dd < 0.1:
			continue
		var ang := fwd.angle_to(to / dd)
		if ang > cone:
			continue
		var score := dd * (1.0 + ang * 2.0)
		if score < bs:
			bs = score
			best = c
	return best

## Lote 45: tiro de perto com arma pesada arranca a parte atingida (espingarda até 6 m; fuzil,
## sniper e Barrett até 4 m; cabeça só com espingarda/sniper)
func _shot_gore(t, zone: String) -> void:
	if not main.gore or t.get("body") == null or not is_instance_valid(t.body) or not t.body.ragdolled:
		return
	var w: String = weapon
	var d: float = t.global_position.distance_to(main.player.global_position)
	var reach: float = {"shotgun": 6.5, "sniper": 4.5, "rifle": 3.5}.get(w, 0.0)
	if d > reach:
		return
	var bone := ""
	var sd := "L" if randf() < 0.5 else "R"
	match zone:
		"head":
			bone = "head" if w in ["shotgun", "sniper"] else ""
		"arm":
			bone = ("upper" if randf() < 0.6 else "fore") + sd
		"leg":
			bone = ("thigh" if randf() < 0.6 else "shin") + sd
	if bone == "" and w == "shotgun" and d < 3.0:
		bone = ["upperL", "upperR", "thighL", "thighR"][randi() % 4]
	if bone != "":
		t.body.gore_tear(1 + (1 if w == "shotgun" and d < 2.2 else 0), bone)

func _damage(t, dmg: float, dir: Vector3, zone := "torso") -> void:
	if t.get("is_animal") == true:
		t.damage(dmg, dir, main.gore)       # animal: sem estrela
		return
	var was_cop: bool = t in cops
	var hostile: bool = t in main.missions.hostiles()
	if t.get("body") and t.body.has_method("add_wound") and dmg >= 8.0:
		t.body.add_wound(zone, dir, dmg > 60.0)
	# tiro: o sangue sai pelas costas e marca a parede/chão logo atrás (até 3,5 m)
	if weapon != "fist" and dmg >= 8.0 and t is Node3D and dir.length() > 0.1:
		var hy := 1.55 if zone == "head" else (0.55 if zone == "leg" else 1.15)
		var ex: Array = []
		if t is CollisionObject3D:
			ex.append(t.get_rid())
		FX.wall_splat(main, t.global_position + Vector3(0, hy, 0) + dir.normalized() * 0.3, (dir.normalized() + Vector3(0, -0.12, 0)), 3.5, ex, 0.7 + minf(dmg, 80.0) * 0.006)
	if was_cop and on_duty():
		# aliado em serviço: só a morte conta
		if t.damage(dmg, dir, main.gore, null, zone):
			cop_crime(t, 2, true)
			main.audio.play("scream", t.global_position, -4.0)
			main.missions.on_kill(t)
		return
	if t.damage(dmg, dir, main.gore, null, zone):
		_shot_gore(t, zone)
		if not hostile:
			main._add_wanted(2 if was_cop else 1)
		main.audio.play("scream", t.global_position, -4.0)
		main.missions.on_kill(t)
	elif was_cop and main.wanted < 2:
		main._add_wanted(1)
	elif not was_cop and not hostile and main.wanted == 0:
		main._add_wanted(1)

var _fall_yell := false
var _boom_pt := Vector3.INF
func _tr(tip: Vector3, pt: Vector3) -> void:
	_boom_pt = pt
	W.tracer(main, tip, pt)

## dinheiro: nota no chão quando um pedestre morre
func drop_cash(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.35, 0.06, 0.2)
	mi.mesh = bm
	mi.material_override = M.emissive(Color(0.2, 0.75, 0.25), 0.8)
	main.add_child(mi)
	mi.add_to_group("tmp")
	mi.global_position = Vector3(pos.x, pos.y + 0.3, pos.z)
	cash.append({"n": mi, "v": rng.randi_range(8, 60), "t": 0.0, "y": pos.y + 0.3})

## NPC armado morto larga a arma com munição (pega passando por cima)
func drop_gun(pos: Vector3, w: String) -> void:
	if not W.DATA.has(w) or w == "fist":
		return
	var g: Node3D = W.gun_mesh(w)
	var holder := Node3D.new()
	holder.add_child(g)
	g.rotation = Vector3(0, 0, PI * 0.5)
	main.add_child(holder)
	holder.add_to_group("tmp")
	var gy: float = main.ground_at(pos + Vector3(0.6, 0, 0.3), [], 0.6) + 0.15
	holder.global_position = Vector3(pos.x + 0.6, gy, pos.z + 0.3)
	var am: int = {"pistol": 24, "smg": 60, "shotgun": 10, "rifle": 45, "sniper": 5}.get(w, 12)
	cash.append({"n": holder, "v": 0, "w": w, "a": am, "t": 0.0, "y": gy})

func _cash_tick() -> void:
	var p = main.player
	for c in cash.duplicate():
		var n: Node3D = c.n
		if not is_instance_valid(n):
			cash.erase(c)
			continue
		c.t += get_process_delta_time()
		n.rotation.y += get_process_delta_time() * 2.5
		n.position.y = c.y + sin(c.t * 3.0) * 0.08
		if p.vehicle == null and not dead and n.global_position.distance_to(p.global_position + Vector3(0, 0.4, 0)) < 1.4:
			if c.has("w"):
				owned[c.w] = true
				var got: int = add_ammo(c.w, c.a)
				main._msg("+%s (%d)" % [W.DATA[c.w].name, got], true)
				main.audio.play("reload", null, -4.0) if main.audio.sounds.has("reload") else main.audio.play("cash")
			else:
				main.money += c.v
				main._msg("+$%d" % c.v)
				main.audio.play("cash")
			n.queue_free()
			cash.erase(c)
		elif c.t > 45.0:
			n.queue_free()
			cash.erase(c)

func _on_cop_shot(dmg: float, _from: Vector3) -> void:
	if main.ai_ignore:
		return
	main.audio.play("shot_rifle" if main.wanted >= 3 else "shot_pistol", _from, -3.0)
	if dead or dmg <= 0.0 or (main.director and main.director.active):
		return
	var d: float = dmg * (0.4 if main.player.vehicle != null else 1.0)
	if main.player.vehicle != null and main.player.vehicle.has_method("take_damage"):
		main.player.vehicle.take_damage(dmg * 0.25)
	# colete absorve 70% do dano enquanto durar
	if main.armor > 0.0:
		var a := minf(main.armor, d * 0.7)
		main.armor -= a
		d -= a
	main.hp -= d
	main.hud.flash = 0.25
	var pb = main.player.body
	if main.player.vehicle == null and pb and is_instance_valid(pb):
		var zr := rng.randf()
		pb.add_wound("torso" if zr < 0.55 else ("arm" if zr < 0.75 else ("leg" if zr < 0.93 else "head")), (main.player.global_position - _from).normalized())

func clear_police() -> void:
	main.police.clear()

# ---------------------------------------------------------------- derrubada, morte, prisão
## joga o jogador no chão (ragdoll) e ele levanta depois de 'dur' segundos
var fall_peak := 0.0
var _rag_prev: Array = []      # velocidade anterior do quadril/tronco do jogador em ragdoll (batidas)
var _rag_imp_cd := 0.0
var _down_total := 0.0
var force_dead := false
var carrying: Node3D = null     # corpo no ombro
var carry_cols := []
var carry_ex := {}
var carry_wounds: Array = []

func knockdown(impulse: Vector3, dur := 2.4) -> void:
	var p = main.player
	if dead or down_t > 0.0 or p.body.ragdolled:
		return
	fall_peak = minf(0.0, impulse.y)
	_rag_prev = []
	_rag_imp_cd = 0.15
	p.ride = null
	drop_body()
	# entrando/saindo de um veículo: a explosão interrompe a animação (antes o jogador voava e depois
	# era teleportado para dentro do carro)
	if main.vehanim.busy():
		main.vehanim.cancel()
	if p.vehicle != null:
		main.eject_player(impulse)
	p.collision_layer = 0
	p.collision_mask = 0
	p.body.rag_alive = true
	p.body.ragdoll(impulse, null, false)
	down_t = dur
	_down_total = 0.0

func _get_up() -> void:
	var p = main.player
	if not p.body.ragdolled:
		return
	var hips: Vector3 = p.global_position
	if p.body.parts.size() > 0 and is_instance_valid(p.body.parts[0]):
		hips = p.body.parts[0].global_position
	var fd: bool = p.body.rag_face_down()
	var yaw: float = p.body.rotation.y
	if p.body.parts.size() > 1 and is_instance_valid(p.body.parts[1]):
		var upv: Vector3 = p.body.parts[1].global_transform.basis.y
		yaw = atan2(-upv.x, -upv.z) if not fd else atan2(upv.x, upv.z)
	for part in p.body.parts:
		if is_instance_valid(part):
			part.queue_free()
	p.rebuild_body()
	_equip()
	p.body.rotation.y = yaw
	var in_water: bool = main.world2.is_water(hips.x, hips.z) and hips.y < main.world2.WATER_Y + 0.6
	if in_water:
		# na água: não "levanta do chão" — fica imerso e volta a nadar (a animação própria de se
		# recompor na água vem com o personagem novo, item 1 do plano)
		p.swimming = true
		p.body.swimming = true
		p.body.start_water_recover(fd)
	else:
		p.body.start_getup(fd)
	# chão logo abaixo do quadril (antes usava a altura antiga do jogador: quem pulava do prédio era
	# levado de volta lá para cima, caía de novo e repetia)
	var gy: float
	if main.world2.is_water(hips.x, hips.z) and hips.y < main.world2.WATER_Y + 0.6:
		gy = minf(hips.y - 0.9, main.world2.WATER_Y - 1.2)
	else:
		gy = main.ground_at(hips + Vector3(0, 0.4, 0), [p.get_rid()], 0.0)
	p.global_position = Vector3(hips.x, gy + 0.05, hips.z)
	p.velocity = Vector3.ZERO
	p.collision_layer = 2
	p.collision_mask = 1

var _dead_ms := 0
var _respawn_btn := false
var _respawning := false
## botão RENASCER: tela de carregamento enquanto o mundo é refeito (antes a tela travava)
func request_respawn() -> void:
	if _respawning or not dead:
		return
	_respawning = true
	main.ui.hide_respawn()
	Engine.time_scale = 1.0
	main.ui.loading(true, "Indo para o hospital...")
	await main.get_tree().process_frame
	await main.get_tree().process_frame
	var vl = main.city.village
	if vl.has("clinic") and preload("res://scripts/village.gd").in_village(main.player.global_position):
		await _respawn(vl.clinic.pos, "Você acordou no Posto de Saúde da Vila (-$100)")
	else:
		await _respawn(main.city.hospital_pos, "Você acordou no hospital (-$100)")
	main.ui.loading(false)
	_respawning = false

func _die() -> void:
	force_dead = false
	drop_body()
	dead = true
	dead_t = 0.0
	down_t = 0.0
	var p = main.player
	# Lote 45: morreu dentro do veículo = o corpo fica lá dentro (caído no banco). Moto/bicicleta/jet ski
	# não têm onde ficar: o corpo cai.
	var inside: bool = p.vehicle != null and str(p.vehicle.get("kind")) not in ["moto"] and p.vehicle.get("subkind") != "jetski" and main.seated != null and is_instance_valid(main.seated)
	if p.vehicle != null and not inside:
		main.eject_player(Vector3.UP * 3.0)
	p.collision_layer = 0
	p.collision_mask = 0
	if inside:
		if main.vehanim.busy():
			main.vehanim.cancel()
		main.seated.slumped = true
		main.seated.animate(0, 0)
		FX.blood_burst(main, main.seated.global_position + Vector3(0, 1.0, 0), Vector3.UP, 12)
	elif not p.body.ragdolled:
		p.body.ragdoll(Vector3(rng.randf_range(-2, 2), 2.0, rng.randf_range(-2, 2)), null, false)
	if not inside:
		FX.blood_burst(main, p.global_position + Vector3(0, 1.2, 0), Vector3.UP, 20)
	main.hud.wasted = "CPF CANCELADO"
	main.missions.fail("Você morreu")
	_dead_ms = Time.get_ticks_msec()
	_respawn_btn = false

## preso: tela "PRESO" por 3 s, perde as armas e 10% do dinheiro (mín. $100), sai da delegacia
var busted_t := 0.0
func busted() -> void:
	if busted_t > 0.0 or dead:
		return
	main.hud.wasted = "PRESO"
	main.hud.flash = 0.6
	main.missions.fail("Você foi preso")
	busted_t = 3.0
	var p = main.player
	if p.vehicle != null:
		main.eject_player(Vector3.ZERO)
	p.collision_layer = 0
	p.collision_mask = 0
	main.get_tree().create_timer(2.2).timeout.connect(func():
		main.ui.loading(true, "Levando para a delegacia...")
		await main.get_tree().process_frame
		await main.get_tree().process_frame
		await _busted_end()
		main.ui.loading(false))

func _busted_end() -> void:
	busted_t = 0.0
	var lost := maxi(100, int(main.money * 0.1))
	owned = {"fist": true}
	ammo = {}
	weapon = "fist"
	main.money += 100 - lost      # _respawn tira mais 100
	await _respawn(main.city.station.cell, "PRESO! Você está na cela da delegacia (perdeu as armas e $%d). Saia pela porta da frente." % lost)
	main.hud.wasted = ""

## mordida do tubarão etc.: morre mesmo com vida infinita
func kill_now() -> void:
	force_dead = true
	main.hp = 0.0

# ---------------------------------------------------------------- carregar corpos
func pick_body(ped) -> void:
	if carrying or ped == null or not is_instance_valid(ped) or not ped.down:
		return
	carry_cols = ped._cols.duplicate()
	# mesmo corpo de antes: roupa de praia e ferimentos (antes virava "outra pessoa" ao pegar/soltar)
	carry_ex = {"beach": ped.beach}
	if ped.has_meta("charred"):
		carry_ex["charred"] = true
	carry_wounds = ped.body.wound_data.duplicate() if ped.body else []
	for part in ped.body.parts:
		if is_instance_valid(part):
			part.queue_free()
	ped.queue_free()
	main.peds.erase(ped)
	_make_carried()

func _make_carried() -> void:
	var p = main.player
	var h = preload("res://scripts/humanoid.gd").new()
	h.build(carry_cols[0], carry_cols[1], carry_cols[2], carry_cols[3], carry_ex)
	h.pose = "carried"
	p.body.bones.chest.add_child(h)
	if carry_ex.get("charred", false):
		_burnt(h)
	h.scale = Vector3.ONE * 0.95
	h.position = Vector3(0.05, 0.45, -0.1)
	h.rotation = Vector3(0, PI * 0.5, PI * 0.5)
	h.animate(0, 0)
	carrying = h
	p.body.pose = "carry"
	weapon = "fist"
	_equip()

## solta o corpo no chão (ragdoll); throw = arremessa para a frente (botão de ataque carregando)
func drop_body(throw := false) -> void:
	if carrying == null:
		return
	var p = main.player
	var pos: Vector3 = carrying.global_position
	carrying.queue_free()
	carrying = null
	if p.body:
		p.body.pose = ""
	var Ped := preload("res://scripts/ped.gd")
	var d = Ped.new()
	main.add_child(d)
	d.setup([pos, pos, pos, pos], 0, rng)
	d._cols = carry_cols.duplicate()
	d.beach = carry_ex.get("beach", false)
	d.body.queue_free()
	d._make_body()
	d.body.apply_wounds(carry_wounds)
	d.global_position = Vector3(pos.x, p.global_position.y, pos.z)
	main.peds.append(d)
	d.down = true
	var fwd := Vector3(sin(main.cam_yaw + PI), 0, cos(main.cam_yaw + PI))
	if p.body:
		fwd = Vector3(sin(p.body.rotation.y), 0, cos(p.body.rotation.y))
	if throw:
		d.global_position = Vector3(pos.x, p.global_position.y + 0.4, pos.z) + fwd * 0.6
		main.audio.play("hit", pos, -4.0)
	d.body.ragdoll(fwd * 7.5 + Vector3(0, 3.2, 0) if throw else Vector3(0, -1, 0), main.player, false)
	d._rag = d.body.parts
	if carry_ex.get("charred", false):
		d.set_meta("charred", true)
		_burnt(d.body)
		for part in d.body.parts:
			if is_instance_valid(part):
				_burnt(part)

## Lote 54: corpo carbonizado (todo preto) — o mesmo visual do fogo, também no corpo carregado
static var _burnt_mat: Material
func _burnt(root: Node) -> void:
	if _burnt_mat == null:
		_burnt_mat = preload("res://scripts/mats.gd").plain(Color(0.07, 0.06, 0.055), 0.95)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = _burnt_mat

## põe o corpo carregado no porta-malas (ou tira de lá)
func trunk_action(car) -> void:
	if carrying:
		carrying.queue_free()
		carrying = null
		main.player.body.pose = ""
		var lst: Array = car.get_meta("bodies", [])
		lst.append([carry_cols.duplicate(), carry_ex.duplicate(), carry_wounds.duplicate()])
		car.set_meta("bodies", lst)
		car.cargo += 1
		main._msg("Corpo no porta-malas (%d)" % car.cargo)
	elif car.cargo > 0:
		car.cargo -= 1
		var lst: Array = car.get_meta("bodies", [])
		if lst.size() > 0:
			var bd: Array = lst.pop_back()
			carry_cols = bd[0]
			carry_ex = bd[1]
			carry_wounds = bd[2]
		else:
			carry_cols = [Color(0.5, 0.5, 0.5), Color(0.15, 0.16, 0.2), Color(0.78, 0.56, 0.38), Color(0.1, 0.07, 0.05)]
			carry_ex = {}
			carry_wounds = []
		_make_carried()

## volta o jogador ao normal em pé em "pos": sem ragdoll, vivo, fora do veículo, com colisão.
## Usado ao renascer, preso, NOVO JOGO e CARREGAR (antes o novo jogo podia começar em ragdoll e
## sem colisão: o corpo caía para baixo do chão para sempre).
func reset_player_state(pos: Vector3) -> void:
	var p = main.player
	Engine.time_scale = 1.0
	if p.chute:
		p.close_chute()
	main.ui.hide_respawn()
	dead = false
	force_dead = false
	down_t = 0.0
	_down_total = 0.0
	fall_peak = 0.0
	_vy = 0.0
	if main.hud.wasted == "CPF CANCELADO":
		main.hud.wasted = ""
	if main.vehanim.busy():
		main.vehanim.cancel()
	if p.vehicle != null:
		main.eject_player(Vector3.ZERO)
	p.ride = null
	drop_body()
	if p.body.ragdolled:
		for part in p.body.parts:
			if is_instance_valid(part):
				part.queue_free()
	p.rebuild_body(false)      # acorda curado: sem ferimentos
	# Lote 54: renasce SEMPRE de mãos vazias e sem tiro "preso" (o dedo no ATIRAR na hora da morte
	# deixava o botão apertado e ele atirava sozinho ao voltar)
	weapon = "fist"
	fire_held = false
	pending_shot = 0.0
	if main.hud:
		main.hud._release_all()
		main.hud.fire = false
		main.hud.fire_tap = false
	_equip()
	main.leave_interior()
	p.swimming = false
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.collision_layer = 2
	p.collision_mask = 1

func _respawn(pos: Vector3, text: String) -> void:
	main._lt = Time.get_ticks_msec()
	main.end_tuning()
	var p = main.player
	reset_player_state(pos)
	main._lprof("renascer: jogador")
	main.hp = 100.0
	main.cam_yaw = 0.0
	main.money = maxi(0, main.money - 100)
	main.wanted = 0
	clear_police()
	# acorda em outra hora do dia (pode ser de dia ou de noite)
	main.tod = rng.randf_range(0.0, 24.0)
	if main.estate:
		main.estate.sync_time()
	main._lprof("renascer: hora/policia")
	await main.reset_world_staged()
	main._msg(text)

# ---------------------------------------------------------------- arma apontada: reações, assalto e refém
var hostage = null
var _thr_t := 0.0
var _surrender: Array = []     # [{car, t}]

func _aim_dir() -> Array:
	var ray := _aim_ray()
	return ray

## o jogador está apontando uma arma para este alvo?
func aiming_at(t) -> bool:
	var p = main.player
	if not aim or weapon in ["fist", "grenade", "molotov"] or p.vehicle != null or dead:
		return false
	var ray := _aim_ray()
	var c: Vector3 = t.global_position + Vector3(0, 1.1, 0)
	var rel: Vector3 = c - ray[0]
	var d := rel.length()
	if d > 26.0 or d < 0.5:
		return false
	var ang: float = (ray[1] as Vector3).angle_to(rel / d)
	return ang < atan(1.1 / d) + 0.04

func _threat_tick(dt: float) -> void:
	var p = main.player
	# motoristas que se renderam descem do carro com as mãos para cima
	for sr in _surrender.duplicate():
		sr.t -= dt
		if sr.t <= 0.0:
			_surrender.erase(sr)
			_driver_out(sr.car)
	if hostage != null:
		if not is_instance_valid(hostage) or hostage.down or p.vehicle != null or dead or down_t > 0.0:
			release_hostage()
		else:
			var f := Vector3(sin(p.body.rotation.y), 0, cos(p.body.rotation.y))
			hostage.global_position = p.global_position + f * 0.55 + Vector3(0, 0, 0)
			hostage.body.rotation.y = p.body.rotation.y
			p.velocity.x *= 0.6
			p.velocity.z *= 0.6
	_thr_t -= dt
	if _thr_t > 0.0:
		return
	_thr_t = 0.15
	var rob := false
	# policial a pé com arma apontada para ele: saca a arma e a polícia entra em ação
	if aim and weapon not in ["fist", "grenade", "molotov"] and p.vehicle == null and not dead and main.wanted == 0 and not on_duty():
		for cp in main.police.patrol_cops:
			if is_instance_valid(cp) and not cp.down and aiming_at(cp):
				cp.body.rotation.y = atan2(p.global_position.x - cp.global_position.x, p.global_position.z - cp.global_position.z)
				main._raise_wanted(1)
				main.police.knows = true
				main.police.last_known = p.global_position
				break
	if aim and weapon not in ["fist", "grenade", "molotov"] and p.vehicle == null and not dead:
		for q in main.peds:
			if not is_instance_valid(q) or q.down or q == hostage:
				continue
			if aiming_at(q):
				if q.mode == "":
					q.react_aim()
			if q.mode == "handsup" and not q.robbed and q.global_position.distance_to(p.global_position) < 4.0:
				rob = true
		for a in main.traffic_sys.agents:
			var c = a.car
			if is_instance_valid(c) and c.global_position.distance_to(p.global_position) < 22.0 and aiming_at(c) and c.kind != "bus":
				var r: String = main.traffic_sys.aim_reaction(c)
				if r == "stop":
					_surrender.append({"car": c, "t": 1.2})
	main.hud.rob_avail = rob and hostage == null
	main.hud.hostage_on = hostage != null

func _nearest_handsup():
	var p = main.player
	var best = null
	var bd := 4.0
	for q in main.peds:
		if is_instance_valid(q) and not q.down and q.mode == "handsup":
			var d: float = q.global_position.distance_to(p.global_position)
			if d < bd:
				bd = d
				best = q
	return best

## assalto: o NPC rendido entrega uma quantia aleatória e foge
func rob_target() -> void:
	var q = _nearest_handsup()
	if q == null:
		return
	main.pvoice.say("rob_npc")
	var v := rng.randi_range(15, 380)
	main.money += v
	main._msg("Assalto: +$%d" % v)
	main.audio.play("cash")
	q.robbed = true
	q._end_mode()
	q.flee = 12.0
	if main.police.seen_by_cop(q.global_position) or rng.randf() < 0.35:
		main._add_wanted(1)

## refém: segura o NPC rendido na frente (a polícia não atira); de novo solta
func toggle_hostage() -> void:
	if hostage != null:
		release_hostage()
		return
	var q = _nearest_handsup()
	if q == null:
		return
	hostage = q
	q.mode = "hostage"
	q.body.arm_pose = "handsup"
	main.audio.play("scream", q.global_position, -6.0)
	if main.wanted < 2:
		main._add_wanted(2 - main.wanted)

func release_hostage() -> void:
	if hostage != null and is_instance_valid(hostage) and not hostage.down:
		hostage._end_mode()
		hostage.flee = 12.0
	hostage = null
	main.hud.hostage_on = false

## motorista sai do carro com um comportamento: "brawl" (parte para a briga), "shoot" (saca uma
## arma — vira um bandido que atira), "flee" (corre)
func npc_out(car, how: String) -> void:
	if not is_instance_valid(car) or car.dead or car == main.player.vehicle or not main.traffic_sys.is_agent(car):
		return
	if how == "shoot":
		var info: Dictionary = main.traffic_sys.release(car)
		if info.is_empty() or not is_instance_valid(info.get("drv")):
			return
		var lk: Array = info.drv.get("build_args") if info.drv.get("build_args") != null else []
		info.drv.queue_free()
		var Cop := preload("res://scripts/cop.gd")
		var t = Cop.new()
		t.look = lk.duplicate()          # Lote 47: o motorista sai com a mesma roupa
		main.add_child(t)
		t.setup(rng.randi(), "thug")
		var tp: Vector3 = car.door_world() + car.global_transform.basis.x * 0.8
		tp.y = main.ground_at(tp, [car.get_rid()]) + 0.05
		t.global_position = tp
		t.target = main.player
		t.shot_player.connect(_on_cop_shot)
		main.missions.thugs.append(t)
		car.set_door(1.0)
		main.audio.play("door", car.global_position)
		return
	_driver_out(car)
	# _driver_out deixa o NPC rendido; troca para o comportamento pedido
	var q = main.peds[-1] if main.peds.size() > 0 else null
	if q == null or not is_instance_valid(q) or q.mode != "handsup":
		return
	q.body.arm_pose = ""
	q.mode = ""
	if how == "brawl" and q.has_method("start_brawl"):
		q.start_brawl()
	else:
		q.scare()

func _driver_out(car) -> void:
	if not is_instance_valid(car) or car.dead or car == main.player.vehicle:
		return
	var info: Dictionary = main.traffic_sys.release(car)
	if info.is_empty() or not is_instance_valid(info.get("drv")):
		return
	var h: Node3D = info.drv
	var pos: Vector3 = car.door_world() + car.global_transform.basis.x * 1.0
	pos.y = main.ground_at(pos, [car.get_rid()])      # antes car.y − 0.4: o NPC ficava enterrado na rua
	var Ped := preload("res://scripts/ped.gd")
	var q = Ped.new()
	main.add_child(q)
	var loop: Array = main.city.walk_loops[0]
	for l in main.city.walk_loops:
		if l[0].distance_to(pos) < loop[0].distance_to(pos):
			loop = l
	q.setup(loop, 0, rng)
	q._cols = info.cols.duplicate()
	q.body.queue_free()
	q._make_body()
	q.global_position = pos
	q.died.connect(main._on_ped_died)
	main.peds.append(q)
	h.queue_free()
	car.set_door(1.0)
	main.audio.play("door", car.global_position)
	q.reacted = true
	q.mode = "handsup"
	q.mode_t = 7.0
	q.body.arm_pose = "handsup"
	car.unlocked = true
	main.get_tree().create_timer(0.8).timeout.connect(func(): if is_instance_valid(car): car.set_door(0.0))
