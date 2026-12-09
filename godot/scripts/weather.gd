extends Node3D
static var prof_on := false
static var prof_us := 0
## Clima (item 1, etapa 1e): limpo, nublado, chuva, tempestade e neblina da manhã.
## - Os parâmetros (`cloud`, `rain`, `fog_add`, `wave`, `storm`) andam devagar até o alvo do estado atual.
## - `daynight.apply` lê `cloud` (céu acinzentado, sol fraco) e `fog_add`; a rua molha (`wet`) com a chuva
##   e seca devagar depois (asfalto/calçada mais escuros e brilhantes = menos rugosos).
## - Chuva = partículas em volta da câmera (quantidade pela Qualidade); respingos no chão do jogador.
## - Tempestade: raios (clarão + trovão atrasado pela distância), mar agitado (ondas/balanço dos barcos).
## - Chão molhado: o carro do jogador derrapa mais (aderência das rodas cai até 22%).
## - Configurações → Clima: Automático / Sempre limpo / Sempre chuva / Tempestade.

const M := preload("res://scripts/mats.gd")
const Ped := preload("res://scripts/ped.gd")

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
# cobertura (tetos) em volta do jogador: grade COV_N×COV_N de COV_CELL m; altura do teto em R8
const COV_N := 20
const COV_CELL := 3.0
const COV_H := 60.0
var _cov_img: Image
var _lp: AudioEffectLowPassFilter
var _lp_on := false
var _rain_bus := -1
var _cov_tex: ImageTexture
var _cov_org := Vector2.ZERO
var _cov_base := 0.0
var _cov_i := 0
var _cov_new: PackedFloat32Array = PackedFloat32Array()
var _cov_next_org := Vector2.ZERO
var _cov_next_base := 0.0
var _rain_mat: ShaderMaterial
const RAIN_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D cover : filter_nearest, repeat_disable;
uniform vec3 org;
uniform float cell = 3.0;
uniform float n = 12.0;
uniform float hmax = 60.0;
varying vec3 wp;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	wp = MODEL_MATRIX[3].xyz + vec3(0.0, VERTEX.y, 0.0);
}
void fragment() {
	vec2 uv = (wp.xz - org.xz) / (cell * n);
	if (uv.x > 0.0 && uv.y > 0.0 && uv.x < 1.0 && uv.y < 1.0) {
		float h = texture(cover, uv).r;
		if (wp.y < org.y + h * hmax) { discard; }
	}
	ALBEDO = vec3(0.75, 0.8, 0.9);
	ALPHA = 0.32;
}
"""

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

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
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
	_party_tick(dt)
	Ped.RAIN = rain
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
	# gota com "máscara de cobertura": não aparece debaixo de teto (vista de dentro de casa a chuva
	# continua caindo lá fora, pela janela/porta)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = RAIN_SHADER
	mat.shader = sh
	_cov_img = Image.create(COV_N, COV_N, false, Image.FORMAT_R8)
	_cov_tex = ImageTexture.create_from_image(_cov_img)
	mat.set_shader_parameter("cover", _cov_tex)
	mat.set_shader_parameter("cell", COV_CELL)
	mat.set_shader_parameter("n", float(COV_N))
	mat.set_shader_parameter("hmax", COV_TOP)
	_rain_mat = mat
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
	if on:
		_cover_tick()
	_rain_p.emitting = on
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
		# barramento próprio da chuva com passa-baixa (liga quando está debaixo de teto)
		_rain_bus = AudioServer.bus_count
		AudioServer.add_bus(_rain_bus)
		AudioServer.set_bus_name(_rain_bus, "Chuva")
		AudioServer.set_bus_send(_rain_bus, "Master")
		_lp = AudioEffectLowPassFilter.new()
		_lp.cutoff_hz = 700.0
		AudioServer.add_bus_effect(_rain_bus, _lp, 0)
		AudioServer.set_bus_effect_enabled(_rain_bus, 0, false)
		_rain_snd.bus = "Chuva"
		add_child(_rain_snd)
		_rain_snd.play()
	if _rain_snd:
		# dentro de um lugar (teto em cima: casa, loja, debaixo da ponte) ou no carro: abafado
		var vk := _veh_kind()
		var in_veh: bool = vk != "" and vk != "moto"      # moto: sem efeito nenhum
		var under: bool = inside or main.interior != "" or (vk == "" and covered())
		var muffle: bool = under or in_veh
		var vol := rain * (0.45 if under else 1.0) * (0.6 if in_veh else 1.0)
		_rain_snd.volume_db = linear_to_db(maxf(0.0005, vol * 0.7))
		if _lp != null and _lp_on != muffle:
			_lp_on = muffle
			AudioServer.set_bus_effect_enabled(_rain_bus, 0, muffle)
		# batucada na lataria removida a pedido do usuário (ficou só a chuva abafada dentro do veículo)
		_drum_tick("", rain)

## grade de cobertura em volta da CÂMERA (é onde a chuva cai), fixa no mundo em células de 3 m:
## de cada célula sai um raio para cima a partir do nível do jogador (ou do carro); a altura do teto
## fica guardada num cache (o mundo é estático), então andar só gasta raio em célula nova.
## Antes: grade centrada no nó do jogador — que fica parado onde você entrou no carro — e menor
## que a área da chuva (debaixo da via expressa continuava chovendo).
var _cov_cache := {}
const COV_BASE := -15.0
const COV_TOP := 140.0
func _ref_pos() -> Vector3:
	var v = main.player.vehicle
	return v.global_position if v != null else main.player.global_position

## altura da superfície mais alta da célula (raio de cima para baixo; o mundo é estático = cache)
func _top_at(key: Vector2i, space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D) -> float:
	var x := (key.x + 0.5) * COV_CELL
	var z := (key.y + 0.5) * COV_CELL
	q.from = Vector3(x, COV_BASE + COV_TOP, z)
	q.to = Vector3(x, COV_BASE, z)
	q.exclude = []
	# só conta o que é fixo (prédio, ponte, laje); carro/pessoa no caminho = atravessa
	for k in 4:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return COV_BASE
		if hit.collider is StaticBody3D:
			return hit.position.y
		q.exclude = q.exclude + [hit.rid]
	return COV_BASE

func _cover_tick() -> void:
	var cp: Vector3 = main.cam.global_position
	var org := Vector2(floorf(cp.x / COV_CELL) * COV_CELL, floorf(cp.z / COV_CELL) * COV_CELL) - Vector2.ONE * COV_CELL * COV_N * 0.5
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1           # só o mundo (carros e gente ficam em outras camadas ou não contam)
	var rays := 0
	var changed: bool = org != _cov_org
	var k0 := Vector2i(int(floorf(org.x / COV_CELL)), int(floorf(org.y / COV_CELL)))
	for i in COV_N * COV_N:
		var key := k0 + Vector2i(i % COV_N, i / COV_N)
		if not _cov_cache.has(key):
			if rays >= 28:
				continue
			rays += 1
			_cov_cache[key] = _top_at(key, space, q)
			changed = true
	if _cov_cache.size() > 40000:
		_cov_cache.clear()
	if not changed:
		return
	for i in COV_N * COV_N:
		var hy: float = _cov_cache.get(k0 + Vector2i(i % COV_N, i / COV_N), COV_BASE)
		_cov_img.set_pixel(i % COV_N, i / COV_N, Color(clampf((hy - COV_BASE) / COV_TOP, 0.0, 1.0), 0, 0))
	_cov_tex.update(_cov_img)
	_cov_org = org
	_rain_mat.set_shader_parameter("org", Vector3(org.x, COV_BASE, org.y))

## está debaixo de algum teto (ponte, marquise, loja)? — raio reto para cima a partir da cabeça
## (antes usava a célula de 3 m da grade: perto de uma parede a célula "via" o topo da parede e o
## som ficava abafado como se estivesse dentro de casa)
var _cov_q_t := 0.0
var _cov_q := false
func covered() -> bool:
	var now := Time.get_ticks_msec() * 0.001
	if now - _cov_q_t < 0.2:
		return _cov_q
	_cov_q_t = now
	var rp: Vector3 = _ref_pos()
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(rp + Vector3(0, 1.9, 0), rp + Vector3(0, 60.0, 0), 1)
	q.exclude = [main.player.get_rid()]
	_cov_q = false
	for k in 3:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		if hit.collider is StaticBody3D:
			_cov_q = true
			break
		q.exclude = q.exclude + [hit.rid]
	return _cov_q

## tipo do veículo do jogador para o som da chuva: "" a pé, "moto", "car", "plane", "heli", "boat"
func _veh_kind() -> String:
	var v = main.player.vehicle
	if v == null or not is_instance_valid(v):
		return ""
	var k: String = str(v.get("kind")) if v.get("kind") != null else "car"
	if k in ["moto", "bike"]:
		return "moto"
	if k in ["plane", "jet"]:
		return "plane"
	if k in ["heli", "attack"]:
		return "heli"
	if k == "boat":
		return "boat"
	return "car"

## batucada da chuva na lataria: gotas = pulsos curtos ressonantes, com timbre por veículo
## (carro: lata média + baque; avião: chapa fina aguda; helicóptero: bolha de acrílico;
## barco: fibra/madeira grave). Gerado numa thread na 1ª vez que precisa (2 s em laço).
const DRUM := {
	"car": [2300.0, 380.0, 420.0, 0.022, 0.55],
	"plane": [3600.0, 900.0, 520.0, 0.014, 0.45],
	"heli": [1700.0, 260.0, 380.0, 0.03, 0.6],
	"boat": [700.0, 160.0, 300.0, 0.045, 0.7]}
var _drum_snd: AudioStreamPlayer
var _drum_w := {}
var _drum_job := {}
var _drum_cur := ""
func _drum_tick(vk: String, r: float) -> void:
	if _drum_snd == null:
		_drum_snd = AudioStreamPlayer.new()
		_drum_snd.volume_db = -60.0
		add_child(_drum_snd)
	if vk != "" and not _drum_w.has(vk) and not _drum_job.has(vk):
		_drum_job[vk] = WorkerThreadPool.add_task(_gen_drum.bind(vk))
	for k in _drum_job.keys():
		if WorkerThreadPool.is_task_completed(_drum_job[k]):
			WorkerThreadPool.wait_for_task_completion(_drum_job[k])
			_drum_job.erase(k)
	if vk == "" or not _drum_w.has(vk) or r < 0.05:
		if _drum_snd.playing:
			_drum_snd.volume_db = move_toward(_drum_snd.volume_db, -60.0, 2.0)
			if _drum_snd.volume_db <= -59.0:
				_drum_snd.stop()
				_drum_cur = ""
		return
	if _drum_cur != vk:
		_drum_cur = vk
		_drum_snd.stream = _drum_w[vk]
		_drum_snd.volume_db = -40.0
		_drum_snd.play()
	_drum_snd.volume_db = move_toward(_drum_snd.volume_db, linear_to_db(clampf(r, 0.1, 1.0) * 0.8), 1.5)

func _gen_drum(vk: String) -> void:
	var sp: Array = DRUM[vk]
	var rate := 22050
	var n := rate * 2
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(vk)
	var drops := int(sp[2] * 1.3)
	for d in drops:
		var t0 := rng.randi_range(0, n - 1)
		var f: float = sp[0] * rng.randf_range(0.7, 1.35)
		var fl: float = sp[1] * rng.randf_range(0.8, 1.2)
		var dec: float = sp[3] * rng.randf_range(0.6, 1.4)
		var amp := rng.randf_range(0.15, 1.0) * (1.0 if rng.randf() < 0.9 else 2.2)
		var len := int(dec * 4.0 * rate)
		for i in len:
			var t := float(i) / rate
			var e := exp(-t / dec)
			var v: float = (sin(TAU * f * t) * 0.6 + sin(TAU * fl * t) * sp[4]) * e * amp
			buf[(t0 + i) % n] += v      # passa do fim = volta ao começo (laço sem corte)
	var peak := 0.001
	for v in buf:
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(n * 2)
	var g := 0.85 / peak
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	call_deferred("_drum_done", vk, w)

func _drum_done(vk: String, w: AudioStreamWAV) -> void:
	_drum_w[vk] = w

## festa no terraço: com chuva todo mundo vai embora (some); parou de chover, a festa volta
## (só quando o jogador não está em cima de um dos terraços, para ninguém "aparecer" na frente dele)
var _party_off := false
var _party_t := 0.0
func _party_tick(dt: float) -> void:
	_party_t -= dt
	if _party_t > 0.0:
		return
	_party_t = 2.0
	if rain > 0.3:
		main.clear_roof_party()
		_party_off = true
	elif _party_off and rain < 0.08:
		var pp: Vector3 = main.player.global_position
		for rt in main.city.rooftops:
			var r: Rect2 = rt.rect
			if r.grow(25.0).has_point(Vector2(pp.x, pp.z)) and pp.y > 6.0:
				return
		main._spawn_roof_party()
		_party_off = false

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
