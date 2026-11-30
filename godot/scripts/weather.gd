extends Node3D
## Clima (item 1, etapa 1e): limpo, nublado, chuva, tempestade e neblina da manhã.
## - Os parâmetros (`cloud`, `rain`, `fog_add`, `wave`, `storm`) andam devagar até o alvo do estado atual.
## - `daynight.apply` lê `cloud` (céu acinzentado, sol fraco) e `fog_add`; a rua molha (`wet`) com a chuva
##   e seca devagar depois (asfalto/calçada mais escuros e brilhantes = menos rugosos).
## - Chuva = partículas em volta da câmera (quantidade pela Qualidade); respingos no chão do jogador.
## - Tempestade: raios (clarão + trovão atrasado pela distância), mar agitado (ondas/balanço dos barcos).
## - Chão molhado: o carro do jogador derrapa mais (aderência das rodas cai até 22%).
## - Configurações → Clima: Automático / Sempre limpo / Sempre chuva / Tempestade.

const M := preload("res://scripts/mats.gd")

var main: Node3D
var state := "clear"
var mode := 0              # 0 automático · 1 sempre limpo · 2 sempre chuva · 3 tempestade
var cloud := 0.0
var rain := 0.0
var fog_add := 0.0
var wave := 0.0
var storm := 0.0
var wet := 0.0
var _t_left := 240.0
var _rng := RandomNumberGenerator.new()
var _rain_p: GPUParticles3D
var _splash_p: GPUParticles3D
var _rain_snd: AudioStreamPlayer
var _bolt_t := 12.0
var _flash := 0.0
var _thunder_at := -1.0
var _wet_mats: Array = []      # [material, rugosidade original, cor original]
var _wet_q := -1.0
var _morning_done := -1

const TARGET := {
	"clear":  {"cloud": 0.0,  "rain": 0.0, "fog": 0.0,    "wave": 0.0, "storm": 0.0},
	"cloudy": {"cloud": 0.6,  "rain": 0.0, "fog": 0.0012, "wave": 0.15, "storm": 0.0},
	"rain":   {"cloud": 0.85, "rain": 0.7, "fog": 0.003,  "wave": 0.35, "storm": 0.0},
	"storm":  {"cloud": 1.0,  "rain": 1.0, "fog": 0.0045, "wave": 1.0, "storm": 1.0},
	"fog":    {"cloud": 0.45, "rain": 0.0, "fog": 0.022,  "wave": 0.05, "storm": 0.0},
}

func setup(m: Node3D) -> void:
	main = m
	_rng.randomize()
	_make_rain()
	_collect_wet_mats()
	var forced := OS.get_environment("WEATHER")
	if forced != "":
		state = forced
		_snap()

## liga direto no alvo (testes e mudança de modo nas configurações)
func _snap() -> void:
	var tg: Dictionary = TARGET[state]
	cloud = tg.cloud
	rain = tg.rain
	fog_add = tg.fog
	wave = tg.wave
	storm = tg.storm
	wet = 1.0 if rain > 0.3 else 0.0

## Qualidade gráfica: quantidade de gotas e respingos
func set_quality(q: int) -> void:
	if _rain_p:
		_rain_p.amount = [700, 1500, 2600][clampi(q, 0, 2)]
		_splash_p.amount = [60, 140, 220][clampi(q, 0, 2)]

func set_mode(md: int) -> void:
	if md == mode:
		return
	mode = md
	match md:
		1: state = "clear"
		2: state = "rain"
		3: state = "storm"
	if md != 0:
		_snap()

func _pick_next() -> void:
	var h: float = main.tod
	# neblina de manhã (uma vez por manhã, metade das vezes)
	var day_i := int(Time.get_ticks_msec() / 1000.0 / 1800.0)
	if h > 4.5 and h < 8.0 and _morning_done != day_i:
		_morning_done = day_i
		if _rng.randf() < 0.5:
			state = "fog"
			_t_left = _rng.randf_range(150.0, 260.0)
			return
	var r := _rng.randf()
	if r < 0.45:
		state = "clear"
	elif r < 0.7:
		state = "cloudy"
	elif r < 0.92:
		state = "rain"
	else:
		state = "storm"
	_t_left = _rng.randf_range(240.0, 600.0) * (0.6 if state in ["rain", "storm"] else 1.0)

func _process(dt: float) -> void:
	if main == null or get_tree().paused:
		return
	if mode == 0 and OS.get_environment("WEATHER") == "":
		_t_left -= dt
		if _t_left <= 0.0:
			_pick_next()
	var tg: Dictionary = TARGET[state]
	var k := minf(1.0, dt / 35.0)        # ~35 s para mudar de verdade
	cloud = lerpf(cloud, tg.cloud, k)
	rain = move_toward(rain, tg.rain, dt / 25.0)
	fog_add = lerpf(fog_add, tg.fog, k)
	wave = lerpf(wave, tg.wave, k)
	storm = lerpf(storm, tg.storm, k)
	# molha rápido com chuva, seca devagar
	if rain > 0.2:
		wet = minf(1.0, wet + dt * rain / 50.0)
	else:
		wet = maxf(0.0, wet - dt / 240.0)
	_rain_tick(dt)
	_wet_tick()
	_storm_tick(dt)
	_grip_tick()
	if main.world2:
		main.world2.wave_k = wave
	# neblina (a da água/submerso tem prioridade: o main cuida dela)
	if not main._uw_fog and main.world_env:
		main.world_env.fog_density = main.base_fog + fog_add

# ---------------------------------------------------------------- chuva
func _make_rain() -> void:
	var q: int = main.quality
	_rain_p = GPUParticles3D.new()
	_rain_p.amount = [700, 1500, 2600][clampi(q, 0, 2)]
	_rain_p.lifetime = 0.9
	_rain_p.local_coords = false
	_rain_p.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 0.5, 22)
	pm.direction = Vector3(0.08, -1, 0.04)
	pm.spread = 2.0
	pm.initial_velocity_min = 24.0
	pm.initial_velocity_max = 30.0
	pm.gravity = Vector3(0, -6, 0)
	_rain_p.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.022, 0.75)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.8, 0.9, 0.32)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	qm.material = mat
	_rain_p.draw_pass_1 = qm
	_rain_p.emitting = false
	_rain_p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rain_p)
	# respingos no chão perto do jogador (anéis que crescem e somem)
	_splash_p = GPUParticles3D.new()
	_splash_p.amount = [60, 140, 220][clampi(q, 0, 2)]
	_splash_p.lifetime = 0.3
	_splash_p.local_coords = false
	_splash_p.visibility_aabb = AABB(Vector3(-20, -5, -20), Vector3(40, 10, 40))
	var sp := ParticleProcessMaterial.new()
	sp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sp.emission_box_extents = Vector3(12, 0.02, 12)
	sp.gravity = Vector3.ZERO
	sp.scale_min = 0.5
	sp.scale_max = 1.2
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.3))
	sc.add_point(Vector2(1, 1.4))
	var sct := CurveTexture.new()
	sct.curve = sc
	sp.scale_curve = sct
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.5))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	sp.color_ramp = gt
	_splash_p.process_material = sp
	var pq := PlaneMesh.new()
	pq.size = Vector2(0.18, 0.18)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.vertex_color_use_as_albedo = true
	smat.albedo_color = Color(0.8, 0.85, 0.95, 0.6)
	pq.material = smat
	_splash_p.draw_pass_1 = pq
	_splash_p.emitting = false
	_splash_p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_splash_p)

func _rain_tick(_dt: float) -> void:
	var cam: Camera3D = main.cam
	var on: bool = rain > 0.05 and not main._uw_fog and main.interior == ""
	# dentro de casa (teto em cima) não chove na câmera
	var inside: bool = main._indoor > 0.5
	_rain_p.emitting = on and not inside
	_splash_p.emitting = on and not inside and not main.player.swimming
	if on:
		var vel := Vector3.ZERO
		if main.player.vehicle:
			vel = main.player.vehicle.get("linear_velocity") if main.player.vehicle.get("linear_velocity") != null else Vector3.ZERO
		_rain_p.global_position = cam.global_position + Vector3(0, 14.0, 0) + vel * 0.4
		_rain_p.amount_ratio = clampf(rain, 0.1, 1.0)
		var pp: Vector3 = main.player.global_position
		_splash_p.global_position = Vector3(pp.x, pp.y + 0.03, pp.z)
		_splash_p.amount_ratio = clampf(rain, 0.1, 1.0)
	# som da chuva (mais baixo dentro de casa)
	if _rain_snd == null and main.audio.sounds.has("rain"):
		_rain_snd = AudioStreamPlayer.new()
		var w: AudioStreamWAV = main.audio.sounds["rain"]
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = w.data.size() / 2
		_rain_snd.stream = w
		_rain_snd.volume_db = -60.0
		add_child(_rain_snd)
		_rain_snd.play()
	if _rain_snd:
		var vol := rain * (0.35 if inside else 1.0) * (0.6 if main.player.vehicle else 1.0)
		_rain_snd.volume_db = linear_to_db(maxf(0.0005, vol * 0.7))

# ---------------------------------------------------------------- rua molhada
func _collect_wet_mats() -> void:
	var tex := [M.asphalt().albedo_texture, M.sidewalk().albedo_texture]
	var seen := {}
	var cand: Array = [M.asphalt(), M.sidewalk()]
	for src in [main.city, main.world2]:
		if src and src.get("_vc_mats") is Dictionary:
			cand.append_array((src._vc_mats as Dictionary).values())
	for m in cand:
		if m is StandardMaterial3D and not seen.has(m) and (m.albedo_texture in tex):
			seen[m] = true
			_wet_mats.append([m, m.roughness, m.albedo_color])

func _wet_tick() -> void:
	var q := roundf(wet * 20.0) / 20.0
	if q == _wet_q:
		return
	_wet_q = q
	for e in _wet_mats:
		var m: StandardMaterial3D = e[0]
		m.roughness = lerpf(e[1], 0.22, q)
		m.albedo_color = (e[2] as Color).darkened(0.32 * q)
		m.metallic_specular = lerpf(0.5, 0.85, q)

# ---------------------------------------------------------------- tempestade: raios e trovões
func _storm_tick(dt: float) -> void:
	if _flash > 0.0:
		_flash -= dt
		var on := fmod(_flash, 0.12) > 0.05
		main.world_env.ambient_light_energy = 2.4 if on else 0.9
		if _flash <= 0.0:
			main.daynight.apply(0.0, true)
	if _thunder_at > 0.0:
		_thunder_at -= dt
		if _thunder_at <= 0.0:
			main.audio.play("thunder", null, 4.0)
	if storm < 0.6 or main.interior != "":
		return
	_bolt_t -= dt
	if _bolt_t <= 0.0:
		_bolt_t = _rng.randf_range(7.0, 22.0)
		_flash = _rng.randf_range(0.25, 0.4)
		var dist := _rng.randf_range(300.0, 1800.0)
		_thunder_at = dist / 343.0
		_bolt(dist)

## raio visível: faixa em zigue-zague acesa por um instante, longe na direção da câmera
func _bolt(dist: float) -> void:
	var cam: Camera3D = main.cam
	var fw := -cam.global_basis.z
	fw.y = 0.0
	var a := _rng.randf_range(-0.7, 0.7)
	var dir := fw.normalized().rotated(Vector3.UP, a)
	var base := cam.global_position + dir * minf(dist, 600.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := Vector3(base.x, 260.0, base.z)
	var side := dir.cross(Vector3.UP).normalized()
	while p.y > 0.0:
		var q := p + Vector3(_rng.randf_range(-12, 12), -_rng.randf_range(18, 34), _rng.randf_range(-12, 12))
		var w := 1.6
		var v := [p - side * w, p + side * w, q + side * w, q - side * w]
		for i in [0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2]:
			st.add_vertex(v[i])
		p = q
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.9, 0.93, 1.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("tmp")
	get_tree().current_scene.add_child(mi)
	get_tree().create_timer(0.22).timeout.connect(func(): if is_instance_valid(mi): mi.queue_free())

# ---------------------------------------------------------------- aderência no molhado
var _grip_car = null
func _grip_tick() -> void:
	var c = main.player.vehicle
	if c != _grip_car:
		_set_grip(_grip_car, 0.0)
		_grip_car = c
	_set_grip(c, wet)

func _set_grip(c, w: float) -> void:
	if c == null or not is_instance_valid(c) or not (c is VehicleBody3D):
		return
	for wh in c.wheels:
		if wh in c.burst:
			continue
		if not wh.has_meta("grip0"):
			wh.set_meta("grip0", wh.wheel_friction_slip)
		wh.wheel_friction_slip = float(wh.get_meta("grip0")) * (1.0 - 0.22 * w)

## para o dia/noite: céu cinza, sol mais fraco (com tempestade quase sem sombra)
func sky_grey() -> float:
	return cloud
