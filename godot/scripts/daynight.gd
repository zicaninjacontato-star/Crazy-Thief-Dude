extends Node
static var prof_on := false
static var prof_us := 0
## Ciclo de dia e noite: sol/lua, cores do céu e da neblina, luz ambiente, janelas acesas,
## postes que acendem (pool de luzes reais perto do jogador) e faróis dos carros próximos.
## 1 dia do jogo = DAY_LEN segundos reais.

const M := preload("res://scripts/mats.gd")
const DAY_LEN := 1800.0     # 1 dia = 30 min (antes 12 min)

var main: Node3D
var sky: ProceduralSkyMaterial
var env: Environment
var sun: DirectionalLight3D
var lamp_lights: Array = []
var car_lights: Array = []
var _t := 0.0
var night := 0.0
var _lamp_cars: Array = []

func setup(m: Node3D) -> void:
	main = m
	process_mode = Node.PROCESS_MODE_ALWAYS
	env = m.world_env
	sky = env.sky.sky_material
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	sun = m.sun
	for i in 8:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.82, 0.55)
		l.omni_range = 16.0
		l.omni_attenuation = 1.2
		l.shadow_enabled = false
		l.visible = false
		m.add_child(l)
		lamp_lights.append(l)
	for i in 4:
		var s := SpotLight3D.new()
		s.light_color = Color(1.0, 0.95, 0.85)
		s.spot_range = 30.0
		s.spot_angle = 32.0
		s.spot_attenuation = 1.1
		s.light_energy = 0.0
		s.shadow_enabled = false
		s.visible = false
		m.add_child(s)
		car_lights.append({"l": s, "car": null})
	if main.shot != "" and main.shot_view != "warm":
		_warm = -1
	apply(0.0, true)

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	if _warm >= 0:
		_warmup()
		return
	if get_tree().paused:
		return
	main.tod = fmod(main.tod + dt * 24.0 / DAY_LEN, 24.0)
	apply(dt)

## Aquecimento: no Godot 4.3 a 1ª vez que uma malha é desenhada com luz pontual/spot o shader
## é compilado na hora (engasgo forte ao anoitecer). Durante o menu inicial ligamos todas as luzes
## em volta do jogador por alguns quadros (combinações: omni+spot, só omni, só spot) para compilar antes.
var _warm := 0
func _warmup() -> void:
	_warm += 1
	var pp: Vector3 = main.player.global_position
	var phase := _warm / 6
	for i in lamp_lights.size():
		var l: OmniLight3D = lamp_lights[i]
		l.visible = phase != 2
		l.light_energy = 0.05
		l.global_position = pp + Vector3(cos(i * 0.8) * 9.0, 3.0, sin(i * 0.8) * 9.0)
	for i in car_lights.size():
		var s: SpotLight3D = car_lights[i].l
		s.visible = phase != 1
		s.light_energy = 0.05
		s.spot_range = 60.0
		s.global_transform = Transform3D(Basis(Vector3.UP, i * PI * 0.5) * Basis(Vector3.RIGHT, -0.6), pp + Vector3(0, 6.0, 0))
	if _warm > 18:
		_warm = -1
		for l in lamp_lights:
			l.visible = false
		for cl in car_lights:
			cl.l.visible = false
			cl.l.spot_range = 30.0
		apply(0.0, true)

## e = altura do sol (-1..1); day = 0 de noite, 1 de dia
## O céu (ProceduralSky) é re-renderizado pelo Godot sempre que suas cores ou a direção do sol mudam;
## por isso céu, ambiente e direção do sol mudam em degraus pequenos (não a cada quadro).
var _sky_key := ""
var _night_q := -1.0
func apply(dt: float, force := false) -> void:
	var tod: float = main.tod
	var e := sin((tod - 6.0) / 12.0 * PI)
	var day := smoothstep(-0.12, 0.25, e)
	night = 1.0 - day
	var dusk := clampf(1.0 - absf(e) / 0.32, 0.0, 1.0)
	var wcl: float = main.weather.cloud if main.get("weather") != null else 0.0
	var key := "%d_%d_%d_%d" % [roundi(day * 30.0), roundi(dusk * 15.0), roundi(tod * 2.0), roundi(wcl * 12.0)]
	if key != _sky_key or force:
		_sky_key = key
		var tq := roundf(tod * 2.0) / 2.0
		var eq := sin((tq - 6.0) / 12.0 * PI)
		var yaw := 35.0 + (tq - 12.0) * 12.0
		if e > -0.06:
			sun.rotation_degrees = Vector3(-maxf(asin(clampf(eq, 0.0, 1.0)) * 57.3 * 0.95, 5.0), yaw, 0)
			sun.light_color = Color(1.0, 0.95, 0.86).lerp(Color(1.0, 0.62, 0.38), dusk)
			sun.light_energy = lerpf(0.48, 1.55, day) * lerpf(1.0, 0.75, dusk * day)
		else:
			sun.rotation_degrees = Vector3(-42.0, yaw + 180.0, 0)
			sun.light_color = Color(0.72, 0.8, 1.0)
			sun.light_energy = 0.48       # lua (Lote 38: noite mais clara)
		var top_d := Color(0.2, 0.42, 0.78)
		var hor_d := Color(0.7, 0.78, 0.86)
		var top_n := Color(0.05, 0.08, 0.18)
		var hor_n := Color(0.2, 0.25, 0.37)
		sky.sky_top_color = top_n.lerp(top_d, day)
		sky.sky_horizon_color = hor_n.lerp(hor_d, day).lerp(Color(0.95, 0.55, 0.32), dusk * 0.75)
		sky.ground_horizon_color = Color(0.1, 0.12, 0.16).lerp(Color(0.6, 0.64, 0.68), day)
		sky.ground_bottom_color = Color(0.04, 0.04, 0.05).lerp(Color(0.18, 0.17, 0.16), day)
		sky.sun_angle_max = 25.0 if e > 0 else 8.0
		env.ambient_light_energy = lerpf(0.85, 0.8, day)
		env.ambient_light_color = Color(0.44, 0.5, 0.64).lerp(Color(0.56, 0.56, 0.58), day)
		# à noite o céu escuro contribui menos para a luz ambiente (o azul-lua da cor ambiente manda)
		env.ambient_light_sky_contribution = lerpf(0.25, 0.45, day)
		env.fog_light_color = Color(0.09, 0.11, 0.18).lerp(Color(0.68, 0.75, 0.84), day).lerp(Color(0.85, 0.6, 0.45), dusk * 0.5)
		env.tonemap_exposure = lerpf(1.45, 0.95, day)
		# clima (1e): nublado = céu e neblina cinza, sol fraco (quase sem sombra na tempestade),
		# luz ambiente mais difusa
		if wcl > 0.01:
			var cq := roundf(wcl * 12.0) / 12.0
			var grey_t := Color(0.42, 0.45, 0.5).lerp(Color(0.06, 0.07, 0.09), night)
			var grey_h := Color(0.6, 0.62, 0.65).lerp(Color(0.1, 0.11, 0.14), night)
			sky.sky_top_color = sky.sky_top_color.lerp(grey_t, cq * 0.9)
			sky.sky_horizon_color = sky.sky_horizon_color.lerp(grey_h, cq * 0.85)
			sky.sun_angle_max = lerpf(sky.sun_angle_max, 2.0, cq)
			sun.light_energy *= lerpf(1.0, 0.22, cq)
			env.ambient_light_energy *= lerpf(1.0, 1.12, cq * day)
			env.fog_light_color = env.fog_light_color.lerp(Color(0.55, 0.58, 0.62).lerp(Color(0.08, 0.09, 0.12), night), cq * 0.8)
	# janelas e postes: só mexe nos materiais quando a noite muda de verdade (cada mudança
	# de material reenvia os parâmetros para a GPU; fazer isso todo quadro custava caro)
	var nq := roundf(night * 60.0) / 60.0
	if nq != _night_q or force:
		_night_q = nq
		M.set_night(nq)
		if main.city.lamp_mat:
			main.city.lamp_mat.emission_energy_multiplier = lerpf(0.3, 5.0, nq)
	_t -= dt
	if _t <= 0.0 or force:
		_t = 0.4
		_assign()
	var lamp_e := 4.5 * smoothstep(0.3, 0.75, night)
	for l in lamp_lights:
		l.light_energy = lamp_e
	var head_e := 6.0 * smoothstep(0.3, 0.75, night)
	for cl in car_lights:
		var s: SpotLight3D = cl.l
		var c = cl.car
		var he := head_e
		if c != null and is_instance_valid(c) and c.get_meta("head", 0) == 1:
			he = maxf(he, 4.0)
		if c == null or not is_instance_valid(c) or he <= 0.0:
			s.visible = false
			continue
		s.visible = true
		s.light_energy = he
		var front: float = c.body_size.z * 0.5 if "body_size" in c else 2.2
		var xf: Transform3D = c.global_transform
		s.global_transform = Transform3D(xf.basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -0.12), xf * Vector3(0, 0.75, front))

## farol aceso? (automático = à noite; o jogador pode forçar aceso/apagado no carro dele)
func headlights_on(c) -> bool:
	var hm: int = c.get_meta("head", 0) if is_instance_valid(c) else 0
	if hm == 1: return true
	if hm == 2: return false
	return night > 0.25

## liga as luzes reais só nos postes e carros mais próximos da CÂMERA (Lote 49: no celular cada
## luz pontual/spot ligada custa caro na GPU à noite). Postes e luzes fixas de interiores (grupo
## "lim_light": lojas, hospital, delegacia, boate, shopping, elevadores...) dividem o mesmo orçamento
## de OMNI_MAX luzes; os faróis têm SPOT_MAX (o do jogador primeiro). Quem tem a meta "want" = false
## (ex.: boate/shopping longe) nunca acende. Ordem = distância/alcance (a luz do cômodo onde a câmera
## está ganha do poste lá fora).
const OMNI_MAX := [2, 3, 3]
const SPOT_MAX := [1, 2, 2]
var _fixed: Array = []
var _fixed_t := 0.0
func _assign() -> void:
	var lit := night > 0.25
	var q: int = clampi(main.quality if "quality" in main else 1, 0, 2)
	var n_lamp: int = OMNI_MAX[q]
	var n_car: int = SPOT_MAX[q]
	var pp: Vector3 = main.player.global_position
	var cp: Vector3 = main.cam.global_position if main.get("cam") != null else pp
	_fixed_t -= 0.4
	if _fixed_t <= 0.0:
		_fixed_t = 3.0
		_fixed = get_tree().get_nodes_in_group("lim_light")
	# candidatos: [pontuação, tipo (0 poste, 1 fixa), posição ou nó]
	var cand: Array = []
	if lit:
		for p in main.city._lamps:
			var d: float = p.distance_to(cp)
			if d < 60.0:
				cand.append([d / 16.0, 0, p])
	for l in _fixed:
		if not is_instance_valid(l) or not l.is_inside_tree():
			continue
		if not l.get_meta("want", true):
			continue
		var r: float = maxf(l.omni_range if l is OmniLight3D else l.spot_range, 2.0)
		var d2: float = l.global_position.distance_to(cp)
		if d2 < r + 25.0:
			cand.append([d2 / r, 1, l])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	var on_fixed := {}
	var li := 0
	for k in mini(n_lamp, cand.size()):
		var c = cand[k]
		if c[1] == 1:
			on_fixed[c[2]] = true
		elif li < lamp_lights.size():
			lamp_lights[li].global_position = c[2] + Vector3(0, 6.6, 0)
			lamp_lights[li].visible = true
			li += 1
	for i in range(li, lamp_lights.size()):
		lamp_lights[i].visible = false
	for l in _fixed:
		if is_instance_valid(l):
			var v: bool = on_fixed.has(l)
			if l.visible != v:
				l.visible = v
	# só carro com alguém dirigindo acende o farol (estacionado/abandonado fica apagado)
	var cars: Array = main.cars.filter(func(c): return is_instance_valid(c) and not c.get("dead") and c.global_position.distance_to(cp) < 70.0 \
		and (c == main.player.vehicle or c.has_meta("drv_node") or c.get("npc_drv") != null or c.get("ai_target") != null))
	cars.sort_custom(func(a, b): return a.global_position.distance_squared_to(cp) < b.global_position.distance_squared_to(cp))
	if main.player.vehicle and main.player.vehicle in cars:
		cars.erase(main.player.vehicle)
		cars.push_front(main.player.vehicle)
	cars = cars.filter(func(c): return c.get_meta("head", 0) != 2)
	if not lit:       # de dia: só o carro que o jogador acendeu
		cars = cars.filter(func(c): return c.get_meta("head", 0) == 1)
	for i in car_lights.size():
		car_lights[i].car = cars[i] if (i < n_car and i < cars.size()) else null
