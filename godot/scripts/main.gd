extends Node3D
## Fatia de teste: monta ambiente (céu, sol, sombras, tonemap), cidade, jogador, carros, pedestres e polícia.

const City := preload("res://scripts/city.gd")
const MCPU := preload("res://scripts/meshcpu.gd")
const Player := preload("res://scripts/player.gd")
const Car := preload("res://scripts/car.gd")
const Ped := preload("res://scripts/ped.gd")
const Cop := preload("res://scripts/cop.gd")
const Incidents := preload("res://scripts/incidents.gd")
const Airport := preload("res://scripts/airport.gd")
const Hud := preload("res://scripts/hud.gd")
const Humanoid := preload("res://scripts/humanoid.gd")
const Title := preload("res://scripts/title.gd")
const Phone := preload("res://scripts/phone.gd")
const CarModel := preload("res://scripts/carmodel.gd")
const M := preload("res://scripts/mats.gd")
const Audio := preload("res://scripts/audio.gd")
const FX := preload("res://scripts/fx.gd")
const Combat := preload("res://scripts/combat.gd")
const UI := preload("res://scripts/ui.gd")
const DayNight := preload("res://scripts/daynight.gd")
const Police := preload("res://scripts/police.gd")
const Gangs := preload("res://scripts/gangs.gd")
var gangs: Node = null
var cam_mode := 1          # 0 perto · 1 média · 2 longe · 3 primeira pessoa
const CAM_NAMES := ["Câmera perto", "Câmera média", "Câmera longe", "Primeira pessoa"]
func cycle_cam() -> void:
	cam_mode = (cam_mode + 1) % 3      # (1ª pessoa removida a pedido)
	ui.settings["cam"] = cam_mode
	ui.apply_now()
	_msg(CAM_NAMES[cam_mode])
var loot_target = null
const Arcade := preload("res://scripts/arcade.gd")
const World2 := preload("res://scripts/world2.gd")
const Missions := preload("res://scripts/missions.gd")
const VehAnim := preload("res://scripts/vehanim.gd")
const Traffic := preload("res://scripts/traffic.gd")
const Sea := preload("res://scripts/sea.gd")
const VILLAGE := preload("res://scripts/village.gd")

var city: Node3D
var player: CharacterBody3D
var hud: CanvasLayer
var cam: Camera3D
var cars: Array = []
var peds: Array = []
var traffic: Array = []
var police_car = null
var my_car = null
var seated: Node3D
var wanted := 0:
	set(v):
		# Lote 46: "Ignorado pela IA" vale para todos: nenhuma estrela nova (as que já existem ficam)
		if ai_ignore and v > wanted:
			return
		var w0 := wanted
		wanted = v
		if pvoice:
			pvoice.wanted_changed(w0, v)
var wanted_timer := 0.0
var bust_timer := 0.0
var cam_yaw := PI
var cam_pitch := -0.32
var cam_idle := 0.0
var rng := RandomNumberGenerator.new()
var fps_acc := 0.0
var fps_n := 0
var fps_show := 0.0
var shot := ""
var shot_view := ""
var shot_at := 240
var shot_ped = null
var frames := 0
var msg_t := 0.0
var build_id := "dev"
var audio: Node
var money := 600
## vida infinita: com o código ligado a vida nunca cai (antes caía e voltava no quadro seguinte;
## numa explosão o dano chegava a 0 antes de voltar e o personagem morria). Só kill_now mata.
var hp := 100.0:
	set(v):
		if god and v < hp and not (combat != null and combat.force_dead):
			return
		if pvoice and v < hp:
			pvoice.damage(hp - v)
		hp = v
var gore := true
var _step_ph := 0.0
var _lastv := Vector3.ZERO
var combat: Node
var ui: CanvasLayer
var sun: DirectionalLight3D
var world_env: Environment
var armor := 0.0
var my_car_mods: Dictionary = {}
var uber_pts := 0                   # pontos de Uber (avaliações)   # peças do carro inicial (garagem de casa)
var owned_cars: Array = []   # [{kind, color}] comprados na concessionária
var shop_near := ""
var tune_shop := {}      # oficina mais perto (a da cidade ou a do Beto, na vila)
var autosave_t := 0.0
var tod := 10.0          # hora do dia (0-24)
var quality := 1
var daynight: Node
var weather: Node3D
var dogs: Node3D
var music: Node
var voices: Node
var pvoice: Node      # Lote 47: falas gravadas do protagonista (pvoice.gd)
var police: Node
var world2: Node3D
var missions: Node
var vehanim: Node
var interior := ""         # tipo da loja em que o jogador está ("" = rua)
var _int_from := Vector3.ZERO
var shop_action := ""      # "enter" / "exit" / "buy"
var shark: Node3D
var traffic_sys: Node
var god := false           # código: vida infinita
var sea: Node3D
var cine_cam := false      # câmera controlada por uma cena (lula gigante)
var _snd_t := {}
var shark_t := 0.0

# (Lote 62) motor gráfico OpenGL opcional: user://renderer.cfg sobrescreve o project.godot na próxima abertura.
const RENDER_CFG := "user://renderer.cfg"
const RENDER_MARK := "user://renderer_boot"

static func is_gl() -> bool:
	return RenderingServer.get_rendering_device() == null   # Vulkan tem RenderingDevice; OpenGL não

static func set_gl(on: bool) -> void:
	if on:
		var f := FileAccess.open(RENDER_CFG, FileAccess.WRITE)
		f.store_string('[rendering]\n\nrenderer/rendering_method="gl_compatibility"\nrenderer/rendering_method.mobile="gl_compatibility"\n')
		f.close()
	elif FileAccess.file_exists(RENDER_CFG):
		DirAccess.remove_absolute(RENDER_CFG)

func _renderer_guard() -> void:
	# a abertura anterior em OpenGL não chegou ao fim (travou/fechou): volta ao Vulkan
	if FileAccess.file_exists(RENDER_MARK):
		DirAccess.remove_absolute(RENDER_MARK)
		if is_gl():
			set_gl(false)
			push_warning("OpenGL não terminou de abrir da última vez: volta ao Vulkan")
	elif is_gl():
		FileAccess.open(RENDER_MARK, FileAccess.WRITE).store_string("1")

func _ready() -> void:
	_renderer_guard()
	print("RENDERER gl=", is_gl(), " cfg=", ProjectSettings.get_setting_with_override("rendering/renderer/rendering_method"))
	if OS.get_environment("NOOCC") == "1":
		get_viewport().use_occlusion_culling = false      # (Lote 61) comparar sem oclusão
	FX.prewarm()          # texturas de sangue numa thread enquanto a cidade monta
	if OS.get_environment("SPIKEGDB") != "":
		add_child(load("res://scripts/spkwatch.gd").new())
	if _spk_on:
		var SP = load("res://scripts/spkprobe.gd")
		_spk_a = SP.new()
		_spk_a.last = false
		_spk_a.process_priority = -1000
		_spk_a.process_physics_priority = -1000
		add_child(_spk_a)
		_spk_b = SP.new()
		_spk_b.process_priority = 1000
		_spk_b.process_physics_priority = 1000
		add_child(_spk_b)
		get_tree().node_removed.connect(func(n): if _spk_rm.size() < 40: _spk_rm.append(str(n.name) + ":" + n.get_class() + ("/" + n.get_parent().name if n.get_parent() else "")))
		get_tree().node_added.connect(func(n): if _spk_ad.size() < 40: _spk_ad.append(str(n.name) + ":" + n.get_class()))
	rng.seed = 7
	if FileAccess.file_exists("res://build.txt"):
		build_id = FileAccess.get_file_as_string("res://build.txt").strip_edges()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.substr(7)
		if a.begins_with("--view="): shot_view = a.substr(7)
		if a.begins_with("--at="): shot_at = int(a.substr(5))
	_inputs()
	_environment()
	# desempenho no celular: 3D em 75% da resolução + FXAA (sem MSAA)
	if OS.has_feature("mobile"):
		get_viewport().scaling_3d_scale = 0.75
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	# tela de título aparece na hora; o mundo é montado aos poucos por trás (com a árvore pausada)
	var async_load := shot == "" or shot_view == "title"
	var start_mode := "start"
	if async_load:
		title = Title.new()
		add_child(title)
		get_tree().paused = true
		# o mundo só começa a ser montado quando o jogador toca INICIAR (ou CONFIGURAÇÕES)
		if shot_view != "title":
			start_mode = await title.go
		else:
			title._begin("start")
		await _lstep(0.02, "Preparando")
	_lprof("inicio")
	audio = Audio.new()
	audio.async_gen = async_load and OS.get_environment("SYNCAUDIO") == ""
	add_child(audio)
	_lprof("audio")
	city = City.new()
	city.manual = true
	add_child(city)
	await city.build(_lstep if async_load else Callable())
	_lprof("cidade")
	if async_load:
		await _lstep(0.66, "Praia, mar e aeroporto")
	world2 = World2.new()
	add_child(world2)
	world2.build(self)
	_lprof("mar/praia (world2)")
	airport = Airport.new()
	add_child(airport)
	islets = preload("res://scripts/islets.gd").new()
	add_child(islets)
	cam = Camera3D.new()
	cam.cull_mask &= ~Car.MID_LAYER      # peças de carro trocadas pelo LOD intermediário (Lote 36)
	cam.fov = 62.0
	cam.far = 650.0
	add_child(cam)
	cam.make_current()
	player = Player.new()
	player.world2 = world2
	add_child(player)
	player.set_meta("player", true)
	player.position = city.safehouse.get("spawn", Vector3(city._center(2) - city.BLOCK * 0.5 + 1.5, 0.3, city._center(2)))
	hud = Hud.new()
	add_child(hud)
	hud.enter_pressed.connect(_toggle_car)
	hud.crouch_pressed.connect(_toggle_crouch)
	for k in city.N + 1:
		hud.map_roads.append((k - city.N * 0.5) * city.CELL)
	hud.map_roadw = city.ROADW
	hud.map_ext = city.extent()
	hud.map_extra = city.extra_roads
	hud.map_houses = city.map_houses
	hud.map_runway = Rect2(world2.AIR_X - 170.0, -12.0, 340.0, 24.0)
	hud.beach = Rect2(world2.BEACH_X0, world2.BEACH_S, world2.SHORE_X - world2.BEACH_X0, world2.BEACH_N - world2.BEACH_S)
	hud.jump_pressed.connect(func(): player.vehicle.hop() if player.vehicle and player.vehicle.get("variant") == "bike" else player.jump())
	police = Police.new()
	add_child(police)
	police.setup(self)
	missions = Missions.new()
	add_child(missions)
	vehanim = VehAnim.new()
	vehanim.main = self
	add_child(vehanim)
	combat = Combat.new()
	add_child(combat)
	combat.setup(self)
	missions.setup(self)
	gangs = Gangs.new()
	add_child(gangs)
	gangs.setup(self)
	_lprof("jogador/hud/policia/missoes/gangues")
	# a qualidade define quantos carros/pessoas nascem e o LOD: lê antes de povoar o mapa
	if FileAccess.file_exists("user://settings.json"):
		var sd = JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
		if sd is Dictionary:
			quality = clampi(int(sd.get("quality", 1)), 0, 2)
			pop_level = clampi(int(sd.get("pop", 2)), 0, 3)
	M.lod_k = [0.65, 0.85, 1.0][quality]
	_pop_peds = POP_PEDS[pop_level]
	if async_load:
		await _lstep(0.76, "Trânsito, barcos e aeronaves")
	_spawn_extras()
	_lprof("extras (veiculos especiais, aeroporto, ilhotas, base)")
	_split_shadows([city, world2, islets, airport])
	_lprof("sombra em pedaços")
	if async_load:
		await _lstep(0.86, "Pessoas e carros")
	_spawn_population()
	_lprof("populacao")
	if async_load:
		await _lstep(0.95, "Últimos detalhes")
	hud.weapon_pressed.connect(func(): ui.show_wheel())
	hud.shop_pressed.connect(_shop_action)
	hud.siren_pressed.connect(_toggle_siren)
	hud.rob_pressed.connect(func(): combat.rob_target())
	hud.hostage_pressed.connect(func(): combat.toggle_hostage())
	hud.mask_pressed.connect(toggle_mask)
	hud.cam_pressed.connect(cycle_cam)
	phone = Phone.new()
	phone.main = self
	add_child(phone)
	hud.phone_pressed.connect(func(): phone.open_home())
	hud.reload_pressed.connect(func(): combat.reload())
	hud.dodge_pressed.connect(func(): combat.dodge())
	voices = preload("res://scripts/voices.gd").new()
	add_child(voices)
	voices.setup(self)
	pvoice = preload("res://scripts/pvoice.gd").new()
	add_child(pvoice)
	pvoice.setup(self)
	music = preload("res://scripts/music.gd").new()
	add_child(music)
	music.setup(self)
	hud.radio_pressed.connect(func(): music.next_station())
	hud.lights_pressed.connect(_toggle_lights)
	hud.pause_pressed.connect(func(): ui.show_pause())
	hud.mg_exit_pressed.connect(func(): if places: places.quit_minigame())
	weather = preload("res://scripts/weather.gd").new()
	add_child(weather)
	weather.setup(self)
	daynight = DayNight.new()
	add_child(daynight)
	daynight.setup(self)
	ui = UI.new()
	ui.main = self
	add_child(ui)
	ui.apply_now()
	cheats = preload("res://scripts/cheats.gd").new(self)
	cheats.load_from(ui.settings)
	while not audio.collect():
		await get_tree().process_frame
	if FX._splats.is_empty():
		FX._make_splats()
	_lprof("espera dos sons")
	if FileAccess.file_exists(RENDER_MARK):
		DirAccess.remove_absolute(RENDER_MARK)   # abriu inteiro em OpenGL
	if async_load:
		title.done()
		if shot_view != "title":
			title.hide_title()
			if start_mode == "settings":
				ui.show_settings(ui.show_main_menu)
			else:
				ui.show_main_menu()
		if shot_view == "title":
			print("TITLE loaded frames_waited=", Engine.get_process_frames())
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(shot)
			get_tree().quit()
	elif shot_view in ["menu", "shop", "cars_shop", "settings"]:
		ui.show_main_menu()
	if shot_view in ["menu", "shop", "cars_shop", "settings", "clothes", "tuning", "tuning2", "hudedit", "phone", "phonecam", "uberwork"]:
		process_mode = Node.PROCESS_MODE_ALWAYS   # captura de teste com o menu aberto

## novo jogo: só soco, $600, sem carros comprados
var title = null
var play_s := 0.0          # tempo de jogo (vai no save)
var phone = null
var incidents = null
var airport = null
var islets = null
var armybase = null
var estate = null      # imóveis e negócios (Lote 28)
var club_sys = null    # boate (Lote 28b)
var collect = null     # coleções (Lote 28b)
var jobs = null        # serviços de policial e socorrista (Lote 35)
var minis = null       # minijogos: boliche, pênalti, fliperama, pesca, jet ski (Lote 35)
var places = null      # posto, academia, quadra e trem (Lote 29b)
var mall = null        # Shopping: escada rolante, elevador, joalheria (Lote 46)
const MALL_ACTS := ["jewel_rob", "jewel_grab", "jewel_look"]
var flyover = null
var events = null      # Lote 45: eventos aleatórios (events.gd)
var cheats = null      # Lote 55: códigos digitados (desbloqueados ficam salvos nas configurações)
var director = null    # Lote 45: Modo Diretor e menu de spawn (códigos)
var autobench = null   # Lote 51: teste automático com relatório (códigos)
var ai_ignore := false  # Lote 45: inimigos/animais não atacam o jogador (brigam entre si)     # Lote 45: aviões/helicópteros passando no céu
var vila = null        # Vila do Farol: luz do farol e fantasma das 03:33 (Lote 34)
var fire = null        # molotov, gente e carros pegando fogo (Lote 32)
const PLACE_ACTS := ["gym", "gym_hit", "mg_tap", "mg_bowl", "mg_pen", "mg_arc_meteor", "mg_arc_race", "mg_fish", "mg_boat", "bb_start", "bb_shoot", "elev_up", "elev_down", "elev_call", "rail_on", "rail_off"]

# ---------------------------------------------------------------- celular: 190 / 192 / 666
## polícia (190) ou ambulância (192) vem até onde você está; a ambulância cura; depois vão embora
var visits: Array = []      # {car, kind, path, i, state, t, crew, target}
func call_service(kind: String) -> void:
	var pp: Vector3 = player.global_position
	var path: PackedVector3Array = PackedVector3Array()
	# polícia sai da delegacia (ou de longe, fora da vista); ambulância sai do hospital
	var origin: Vector3 = police.dispatch_point(pp)[0]
	var vila: bool = city.village.has("clinic") and VILLAGE.in_village(pp)
	if kind == "ambulance" and vila:
		origin = city.village.clinic.amb[0]          # Posto de Saúde da vila
	elif kind == "ambulance" and not city.hospital.is_empty() and city.hospital.get("ambulances", []).size() > 0:
		origin = city.hospital.ambulances[0][0]
	if not police.hidden_from_player(origin) and origin.distance_to(pp) < 60.0:
		origin = police._spawn_point(pp, 90.0)[0]
	path = route_path(road_snap(origin), road_snap(pp))
	if path.size() < 2:
		path = route_path(road_snap(pp + Vector3(120, 0, 0)), road_snap(pp))
	if path.size() < 2:
		return
	path = missions.lane_path(path)
	var dir: Vector3 = (path[1] - path[0]).normalized()
	var car
	if kind == "police" and vila:
		car = _spawn_car(path[0] + Vector3(0, 0.8, 0), atan2(dir.x, dir.z), Color(0.86, 0.86, 0.8), false, "pickup")
		car.make_police()
		car.set_meta("rural", true)
	elif kind == "police":
		car = _spawn_car(path[0] + Vector3(0, 0.8, 0), atan2(dir.x, dir.z), Color(0.92, 0.92, 0.93), true, "")
	elif vila:
		# ambulância da vila: van velha bege com faixa verde
		car = _spawn_car(path[0] + Vector3(0, 0.8, 0), atan2(dir.x, dir.z), Color(0.88, 0.86, 0.76), false, "van")
		car._light_bar()
		car.set_meta("medic_v", true)
		VILLAGE.make_old(car, rng)
	else:
		car = _spawn_car(path[0] + Vector3(0, 0.8, 0), atan2(dir.x, dir.z), Color(0.97, 0.97, 0.97), false, "van")
		car._light_bar()
	car.siren_on = true
	car.set_meta("visit", true)
	seat_npc(car)
	visits.append({"car": car, "kind": kind, "path": path, "i": 1, "state": "coming", "t": 0.0, "crew": [], "target": pp})

func _visits_tick(dt: float) -> void:
	for vs in visits.duplicate():
		var car = vs.car
		if not is_instance_valid(car) or car.dead:
			_visit_release(vs, true)
			continue
		# o jogador roubou a viatura/ambulância: a equipe fica a pé (assustada/brava) e a visita acaba
		if car == player.vehicle:
			_visit_release(vs, false)
			if vs.kind == "police":
				police.cop_attacked(car.global_position)
			continue
		vs.t += dt
		match vs.state:
			"coming":
				missions.replan(car, vs, vs.target)
				var path: PackedVector3Array = vs.path
				if vs.i < path.size():
					missions.drive_to(car, path[vs.i], path[mini(vs.i + 1, path.size() - 1)], 15.0)
					if Vector2(car.global_position.x - path[vs.i].x, car.global_position.z - path[vs.i].z).length() < 7.0:
						vs.i += 1
				var dpp: float = car.global_position.distance_to(player.global_position)
				if (vs.i >= path.size() or dpp < 16.0) or vs.t > 90.0:
					car.throttle = 0.0
					car.brake_in = 1.0
					if car.linear_velocity.length() < 1.0:
						_visit_arrive(vs)
			"there":
				if vs.kind == "police":
					_visit_police(vs, dt)
				else:
					_visit_medic(vs, dt)
			"leaving":
				if vs.path.size() > 0:
					missions.replan(car, vs, vs.path[vs.path.size() - 1])
				var lp: PackedVector3Array = vs.path
				if vs.i < lp.size():
					missions.drive_to(car, lp[vs.i], lp[mini(vs.i + 1, lp.size() - 1)], 13.0)
					if Vector2(car.global_position.x - lp[vs.i].x, car.global_position.z - lp[vs.i].z).length() < 7.0:
						vs.i += 1
				else:
					car.throttle = 0.0
					car.brake_in = 1.0
				if (vs.t > 25.0 or vs.i >= lp.size()) and car.global_position.distance_to(player.global_position) > 70.0:
					cars.erase(car)
					car.queue_free()
					visits.erase(vs)

## polícia chamada (190): se há gangue atirando por perto, os policiais trocam tiro com ela e os gangsters
## revidam neles; senão patrulham o local. Ficam enquanto houver tiroteio (até 3 min)
func _visit_police(vs: Dictionary, dt: float) -> void:
	vs.chk = vs.get("chk", 0.0) - dt
	if vs.chk > 0.0:
		return
	vs.chk = 0.5
	var gs: Array = incidents._gangsters_near(vs.target, 55.0) if incidents else []
	var alive := 0
	for cr in vs.crew:
		if not is_instance_valid(cr) or cr.down:
			continue
		alive += 1
		var t = incidents._nearest(cr.global_position, gs, 60.0) if not gs.is_empty() else null
		if t != null:
			cr.target = t
			cr.searching = false
			cr.cool = minf(cr.cool, 1.0)
		elif wanted == 0:
			cr.target = null
	for q in gs:
		if Time.get_ticks_msec() / 1000.0 < q.get_meta("alt_t", 0.0):
			continue
		q.set_meta("alt_t", Time.get_ticks_msec() / 1000.0 + rng.randf_range(2.0, 4.0))
		var cp = incidents._nearest(q.global_position, vs.crew, 40.0)
		q.alt_target = cp if (cp != null and rng.randf() < 0.7) else null
	if not gs.is_empty() and alive > 0 and vs.t < 180.0:
		vs.fight = true
		return
	if alive == 0:
		# (Lote 38) os dois policiais mortos: a viatura fica parada, sem ninguém para dirigir
		_visit_release(vs, true)
		return
	if (vs.get("fight", false) and gs.is_empty()) or vs.t > 32.0:
		for q in incidents._gangsters_near(vs.target, 80.0) if incidents else []:
			q.alt_target = null
		_visit_leave(vs)

## ambulância (192): os paramédicos vão até você, atendem (ajoelhados) e voltam para a van
func _visit_medic(vs: Dictionary, dt: float) -> void:
	var car = vs.car
	var back := 0
	var gone := 0
	for cr in vs.crew:
		if not is_instance_valid(cr) or cr.down:
			gone += 1
			continue
		var st: String = cr.get_meta("vst", "go")
		var goal: Vector3 = player.global_position
		if st == "back":
			goal = car.global_position + car.global_transform.basis.x * (car.body_size.x * 0.5 + 0.6) * float(cr.get_meta("side", 1.0))
		var to: Vector3 = goal - cr.global_position
		to.y = 0
		var near_d: float = 1.3 if st != "back" else 0.7
		if st == "treat":
			cr.set_meta("tt", float(cr.get_meta("tt", 0.0)) + dt)
			cr.body.arm_pose = "talk"
			cr.body.rotation.y = atan2(to.x, to.z)
			cr.body.animate(0.0, dt)
			if float(cr.get_meta("tt")) > 3.0:
				if hp < 100.0 and not combat.dead:
					hp = 100.0
					audio.play("cash", null, -10.0)
					_msg("Paramédico: vida restaurada", true)
				cr.body.arm_pose = ""
				cr.set_meta("vst", "back")
		elif to.length() > near_d and (st == "back" or player.vehicle == null):
			cr.global_position += to.normalized() * 2.6 * dt
			cr.global_position.y = ground_at(cr.global_position, [car.get_rid()], 1.0) + 0.02
			cr.body.rotation.y = atan2(to.x, to.z)
			cr.body.animate(2.6, dt)
		elif st == "go":
			cr.set_meta("vst", "treat")
		elif st == "back":
			cr.visible = false           # entrou na van
			back += 1
		else:
			cr.body.animate(0.0, dt)
	# (Lote 38) equipe toda morta: a van fica parada ali (ninguém para dirigir)
	if gone >= vs.crew.size():
		_visit_release(vs, true)
		return
	if back + gone >= vs.crew.size() or (vs.t > 45.0 and back > 0):
		_visit_leave(vs)

## a equipe sai do controle da visita (carro roubado/destruído)
func _visit_release(vs: Dictionary, free_crew: bool) -> void:
	for cr in vs.crew:
		if not is_instance_valid(cr):
			continue
		if vs.kind == "police":
			if not cr.down:
				police.patrol_cops.erase(cr)
				if not free_crew or wanted > 0:
					# roubaram a viatura deles (ou você é procurado): partem para cima de você
					cr.target = player
					cr.searching = false
					cr.patrol = []
					if not police.cops.has(cr):
						if not cr.shot_player.is_connected(combat._on_cop_shot):
							cr.shot_player.connect(combat._on_cop_shot)
						police.cops.append(cr)
				else:
					cr.target = null
			continue
		if cr.down:
			continue
		# paramédico vira pedestre comum e foge
		cr.visible = true
		cr.mode = ""
		var loop: Array = city.walk_loops[0]
		for l in city.walk_loops:
			if l[0].distance_to(cr.global_position) < loop[0].distance_to(cr.global_position):
				loop = l
		cr.loop = loop
		cr.idx = 0
		cr.speed = 1.3
		cr.scare()
		peds.append(cr)
	if is_instance_valid(vs.car):
		vs.car.siren_on = false
		vs.car.remove_meta("visit")
	visits.erase(vs)

func _visit_arrive(vs: Dictionary) -> void:
	vs.state = "there"
	vs.t = 0.0
	var car = vs.car
	if car.has_method("set_door"):
		car.set_door(1.0)
	car.siren_on = false
	car.beacon = true
	# o motorista é um dos que descem: o banco fica vazio (morreram = o carro fica ali)
	var dn = car.get_meta("drv_node", null)
	if is_instance_valid(dn):
		dn.queue_free()
	car.remove_meta("drv_node")
	for k in 2:
		var side: float = 1.0 if k == 0 else -1.0
		var pos: Vector3 = car.global_position + car.global_transform.basis.x * (car.body_size.x * 0.5 + 0.8) * side + Vector3(0, 0.2, 0)
		pos.y = ground_at(pos, [car.get_rid()]) + 0.05
		var cr
		if vs.kind == "police":
			cr = Cop.new()
			add_child(cr)
			cr.setup(rng.randi(), "rural" if car.has_meta("rural") else "cop")
			cr.global_position = pos
			var c0: Vector3 = vs.target
			cr.patrol = [c0 + Vector3(4, 0, 0), c0 + Vector3(0, 0, 4), c0 + Vector3(-4, 0, 0), c0 + Vector3(0, 0, -4)]
			police.patrol_cops.append(cr)
		else:
			cr = Ped.new()
			add_child(cr)
			cr.setup([pos, pos + Vector3(0.01, 0, 0), pos, pos], 0, rng)
			cr._cols = [Color(0.95, 0.95, 0.95), Color(0.95, 0.95, 0.95), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05)]
			if car.has_meta("medic_v"):
				cr._cols[0] = Color(0.9, 0.92, 0.88)       # agente de saúde: camisa clara, calça verde
				cr._cols[1] = Color(0.2, 0.45, 0.3)
			cr.body.queue_free()
			cr._make_body()
			cr.global_position = pos
			cr.speed = 0.0
			cr.mode = "clerk"
			cr.set_meta("side", side)
			cr.set_meta("vst", "go")
		cr.add_to_group("tmp")
		vs.crew.append(cr)

func _visit_leave(vs: Dictionary) -> void:
	for cr in vs.crew:
		if is_instance_valid(cr):
			police.patrol_cops.erase(cr)
			if not cr.down:
				cr.queue_free()        # voltaram para o carro (os mortos ficam no chão)
	vs.crew = []
	var car = vs.car
	if not is_instance_valid(car.get_meta("drv_node", null)):
		seat_npc(car)                  # o motorista voltou ao volante
	if car.has_method("set_door"):
		car.set_door(0.0)
	# vai embora pelas ruas até um ponto longe
	var a := rng.randf() * TAU
	var far: Vector3 = road_snap(car.global_position + Vector3(cos(a), 0, sin(a)) * 220.0)
	vs.path = missions.lane_path(route_path(car.global_position, far))
	vs.i = 1
	vs.target = far
	vs.state = "leaving"
	vs.t = 0.0
	car.siren_on = false
	car.beacon = false

## 666: quase nunca atende. Quando atende: som de terror, a tela escurece, um demônio sobe do
## chão na sua frente e te mata (mesmo com vida infinita)
var _horror_t := -1.0
var _demon: Node3D = null
func call_666() -> void:
	if rng.randf() > 0.12 or player.vehicle != null or combat.dead:
		audio.play("busy", null, -2.0)
		return
	_horror_t = 0.0
	audio.play("horror", null, 4.0)
	ui.letterbox(true, "")
	cine_cam = true
	hud.input_block = true
	var f := Vector3(sin(player.body.rotation.y), 0, cos(player.body.rotation.y))
	_demon = Humanoid.new()
	_demon.build(Color(0.25, 0.02, 0.02), Color(0.08, 0.0, 0.0), Color(0.35, 0.05, 0.04), Color(0.02, 0.0, 0.0))
	add_child(_demon)
	_demon.add_to_group("tmp")
	_demon.scale = Vector3.ONE * 1.7
	_demon.global_position = player.global_position + f * 3.2 + Vector3(0, -4.2, 0)
	_demon.rotation.y = atan2(-f.x, -f.z)
	var head: Node3D = _demon.bones.get("head")
	if head:
		var em := M.emissive(Color(1.0, 0.1, 0.05), 6.0)
		for sx in [-1.0, 1.0]:
			var horn := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.0
			cm.bottom_radius = 0.05
			cm.height = 0.3
			horn.mesh = cm
			horn.material_override = M.plain(Color(0.1, 0.08, 0.06), 0.6)
			horn.position = Vector3(0.09 * sx, 0.2, 0.0)
			horn.rotation.z = -0.5 * sx
			head.add_child(horn)
			var eye := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.025
			sm.height = 0.05
			eye.mesh = sm
			eye.material_override = em
			eye.position = Vector3(0.05 * sx, 0.06, 0.12)
			head.add_child(eye)
	var lt := OmniLight3D.new()
	lt.light_color = Color(1.0, 0.15, 0.05)
	lt.light_energy = 3.0
	lt.omni_range = 9.0
	lt.position = Vector3(0, 1.0, 0.6)
	_demon.add_child(lt)
	_demon.arm_pose = "handsup"

func _horror_tick(dt: float) -> void:
	if _horror_t < 0.0:
		return
	_horror_t += dt
	var t := _horror_t
	if _demon and is_instance_valid(_demon):
		var base_y: float = player.global_position.y - 4.2
		_demon.global_position.y = lerpf(base_y, player.global_position.y, clampf((t - 1.5) / 3.0, 0.0, 1.0))
		_demon.animate(0.0, dt)
		# câmera de lado, baixa, vendo o demônio subir na frente do jogador
		var mid: Vector3 = (player.global_position + _demon.global_position) * 0.5 + Vector3(0, 1.6, 0)
		var side := Vector3(cos(player.body.rotation.y), 0, -sin(player.body.rotation.y))
		cam.global_position = mid + side * 6.5 + Vector3(0, 0.6 + sin(t * 0.7) * 0.2, 0)
		cam.look_at(mid + Vector3(0, 0.3, 0), Vector3.UP)
		hud.flash = 0.15 if fmod(t, 0.9) < 0.08 else 0.0
		if t > 5.2 and t - dt <= 5.2:
			# o ataque: puxa o jogador para baixo
			_demon.global_position = player.global_position + Vector3(0, 0.2, 0) + (_demon.global_position - player.global_position).normalized() * 0.6
			FX.blood_burst(self, player.global_position + Vector3(0, 1.2, 0), Vector3.UP, 40)
			combat.kill_now()
	if t > 6.5:
		_horror_t = -1.0
		cine_cam = false
		hud.input_block = false
		ui.letterbox(false, "")
		if _demon and is_instance_valid(_demon):
			var d := _demon
			var tw := create_tween()
			tw.tween_property(d, "global_position:y", d.global_position.y - 5.0, 2.0)
			tw.tween_callback(d.queue_free)
		_demon = null

var _lt := 0
## tempo gasto desde a última marca (só nos testes com LOADPROF=1)
## Lote 52: com _lp_rec (Array) as etapas também são guardadas (teste automático no celular)
var _lp_rec = null
var _lp_stage := ""
func _lprof(what: String) -> void:
	var env := OS.get_environment("LOADPROF") != ""
	if not env and _lp_rec == null:
		return
	var now := Time.get_ticks_msec()
	if _lt > 0:
		if env:
			print("LDP ", what, " ", now - _lt, " ms")
		if _lp_rec != null:
			_lp_rec.append("%s %d ms" % [what.strip_edges(), now - _lt])
	_lp_stage = what.strip_edges()
	_lt = now

## passo do carregamento: atualiza a barra e deixa a tela desenhar (2 quadros)
## Lote 53: malhas fixas GRANDES (ilhotas, via expressa, túnel, faixas da praia, morros...) entravam
## inteiras na sombra do sol em todo quadro (a caixa delas sempre encosta na área da sombra). Aqui elas
## param de projetar sombra e ganham uma cópia SÓ DE SOMBRA cortada em pedaços de 64 m (mesmos
## triângulos, material liso com o mesmo modo de face): a imagem fica igual e a GPU só desenha na sombra
## os pedaços perto do jogador.
const SH_BIG := 110.0
func _split_shadows(roots: Array) -> void:
	if not City.SH_SPLIT:
		return
	var mats := {}
	var made := 0
	var t0 := Time.get_ticks_usec()
	for r in roots:
		if r == null or not is_instance_valid(r):
			continue
		for n in r.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = n
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON or not (mi.mesh is ArrayMesh) or not mi.is_visible_in_tree():
				continue
			var ab: AABB = mi.global_transform * mi.get_aabb()
			if maxf(ab.size.x, ab.size.z) < SH_BIG:
				continue
			var anc: Node = mi.get_parent()
			var moving := false
			while anc != null and anc != r:
				if anc.get("model_root") != null or anc.has_method("set_far") or anc is RigidBody3D or anc is AnimatableBody3D or anc is CharacterBody3D:
					moving = true
					break
				anc = anc.get_parent()
			if moving:
				continue
			var am: ArrayMesh = mi.mesh
			var ok := true
			var culls := []
			for si in am.get_surface_count():
				var m: Material = mi.get_active_material(si)
				if not City._sh_ok_s(m) or am.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
					ok = false
					break
				culls.append(int((m as BaseMaterial3D).cull_mode))
			if not ok:
				continue
			var xf := mi.global_transform
			var cells := {}
			for si in am.get_surface_count():
				var a: Array = MCPU.surf(am, si)
				if a.is_empty():
					continue
				var vs: PackedVector3Array = xf * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
				var ix = a[Mesh.ARRAY_INDEX]
				var idx: PackedInt32Array = ix if ix != null and (ix as PackedInt32Array).size() > 0 else PackedInt32Array(range(vs.size()))
				for t in range(0, idx.size() - 2, 3):
					var p0 := vs[idx[t]]
					var p1 := vs[idx[t + 1]]
					var p2 := vs[idx[t + 2]]
					var cx := (p0.x + p1.x + p2.x) / 3.0
					var cz := (p0.z + p1.z + p2.z) / 3.0
					var key := Vector3i(floori(cx / City.SH_CELL), floori(cz / City.SH_CELL), culls[si])
					if not cells.has(key):
						cells[key] = []
					var pv: Array = cells[key]      # Array normal (referência): PackedArray copiaria a cada append
					pv.append(p0)
					pv.append(p1)
					pv.append(p2)
			if cells.is_empty():
				continue
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for key in cells:
				var arr := []
				arr.resize(Mesh.ARRAY_MAX)
				arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(cells[key])
				var sm := ArrayMesh.new()
				sm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				if not mats.has(key.z):
					var mm := StandardMaterial3D.new()
					mm.cull_mode = key.z
					mats[key.z] = mm
				var smi := MeshInstance3D.new()
				smi.name = "shadow"
				smi.mesh = sm
				smi.material_override = mats[key.z]
				smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				r.add_child(smi)
				made += 1
	if shot != "":
		print("SHSPLIT pedacos=", made, " ms=", (Time.get_ticks_usec() - t0) / 1000)

func _lstep(p: float, what: String) -> void:
	if title:
		title.progress(p, what)
	await get_tree().process_frame
	await get_tree().process_frame

func new_game() -> void:
	end_tuning()
	cine_cam = false
	combat.reset_player_state(spawn_point())
	player.velocity = Vector3.ZERO
	money = 600
	hp = 100.0
	armor = 0.0
	combat.owned = {"fist": true}
	combat.ammo = {}
	combat.wmods = {}
	combat.vsel = {}
	combat.vown = {}
	combat.banana = 0
	banana_reset()
	combat.weapon = "fist"
	tod = 10.0
	play_s = 0.0
	player.outfit = player.OUTFIT0.duplicate()
	player.rebuild_body(false)
	combat._equip()
	for c in _owned_nodes():
		cars.erase(c)
		c.queue_free()
	owned_cars = []
	my_car_mods = {}
	hud.map_pois.clear()
	hud.map_waypoint = Vector3.INF
	if my_car and is_instance_valid(my_car):
		TUNING.apply(my_car, {})
	if estate:
		estate.reset()
	_place_my_car()
	if collect:
		collect.reset()
	if places:
		places.from_dict({})
	combat.reset_player_state(spawn_point())
	ui.save_game()

func load_game() -> void:
	end_tuning()
	cine_cam = false
	combat.reset_player_state(spawn_point())
	player.velocity = Vector3.ZERO
	var d: Dictionary = ui.load_save()
	if d.is_empty():
		new_game()
		return
	money = int(d.get("money", 600))
	armor = float(d.get("armor", 0.0))
	var ow := {"fist": true}
	var od: Dictionary = d.get("owned", {})
	for k in od:
		if od[k]: ow[k] = true
	combat.owned = ow
	var am := {}
	var ad: Dictionary = d.get("ammo", {})
	for k in ad:
		am[k] = int(ad[k])
	combat.ammo = am
	combat.wmods = d.get("wmods", {}).duplicate(true)
	combat.vsel = d.get("vsel", {}).duplicate(true)
	combat.vown = d.get("vown", {}).duplicate(true)
	combat.banana = int(d.get("banana", 0))
	banana_reset()
	var w: String = d.get("weapon", "fist")
	combat.weapon = w if ow.has(w) else "fist"
	tod = float(d.get("time", 10.0))
	play_s = float(d.get("play_s", 0.0))
	var of: Dictionary = player.OUTFIT0.duplicate()
	var od2: Dictionary = d.get("outfit", {})
	for k in od2:
		if of.has(k): of[k] = od2[k]
	for k in player.INT_KEYS:
		of[k] = int(of[k])
	player.outfit = of
	player.rebuild_body(false)
	combat._equip()
	for c in _owned_nodes():
		cars.erase(c)
		c.queue_free()
	uber_pts = int(d.get("uber_pts", 0))
	has_chute = bool(d.get("chute", false))
	hud.map_pois.clear()
	for q in d.get("pois", []):
		hud.map_pois.append(Vector3(float(q[0]), 0, float(q[1])))
	var mm = d.get("my_mods", {})
	my_car_mods = mm if mm is Dictionary else {}
	if my_car and is_instance_valid(my_car):
		TUNING.apply(my_car, my_car_mods)
	if estate:
		estate.from_dict(d.get("estate", {}))
		combat.reset_player_state(spawn_point())
	_place_my_car()
	if collect:
		collect.from_dict(d.get("coll", {}))
	if places:
		places.from_dict(d.get("fit", {}))
	owned_cars = d.get("cars", [])
	for i in owned_cars.size():
		var oc: Dictionary = owned_cars[i]
		_place_owned(oc.get("kind", "sedan"), Color.html(oc.get("color", "#2244aa")), i)

## Lote 45: carro inicial — carro velho na porta da casinha da vila (novo jogo) ou o esportivo
## na garagem da casa segura (saves de antes do Lote 45)
func _my_car_spec() -> Array:
	var st: String = estate.start if estate else "vila"
	var id := "safe" if st == "safe" else "vila"
	if city.estates.has(id):
		return [st, city.estates[id].garage[0]]
	return ["safe", [city.safehouse.garage[0], city.safehouse.garage[1]]]

func _make_old_car(c) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 4545
	c.repaint(VILLAGE.old_color(r))
	VILLAGE.make_old(c, r)
	c.set_meta("paint0", c.paint_c.to_html())

func _place_my_car() -> void:
	var spec := _my_car_spec()
	var old_car: bool = spec[0] != "safe"
	var want := "hatch" if old_car else "sport"
	var slot: Array = spec[1]
	if my_car == null or not is_instance_valid(my_car) or my_car.dead or my_car.kind != want:
		if my_car != null and is_instance_valid(my_car) and my_car != player.vehicle:
			cars.erase(my_car)
			my_car.queue_free()
		my_car = _spawn_car(slot[0], slot[1], Color(0.06, 0.2, 0.55), false, want)
		my_car.unlocked = true
		if old_car:
			_make_old_car(my_car)
	elif my_car != player.vehicle:
		my_car.global_transform = Transform3D(Basis(Vector3.UP, slot[1]), slot[0])
		my_car.linear_velocity = Vector3.ZERO
		my_car.angular_velocity = Vector3.ZERO
	if not my_car_mods.is_empty():
		TUNING.apply(my_car, my_car_mods)

func _owned_nodes() -> Array:
	return cars.filter(func(c): return is_instance_valid(c) and c.has_meta("owned"))

## carros comprados: na rua em frente à concessionária (compra) ou numa fila de vagas ao lado do carro inicial (save)
func spawn_owned_car(kind: String, col: Color, _near_shop: bool) -> void:
	var sp: Vector3 = shop_of("cars").pos
	var n := _owned_nodes().size()
	var c = _spawn_car(Vector3(sp.x - 6.0 + (n % 3) * 6.0, 0.6, sp.z - 4.6), PI * 0.5, col, false, kind)
	c.set_meta("owned", true)
	c.set_meta("oi", owned_cars.size() - 1)
	c.unlocked = true

func _place_owned(kind: String, col: Color, i: int) -> void:
	var base: Vector3 = my_car.global_position
	var at: Vector3 = base + Vector3(0, 0, 8.0 + i * 6.5)
	var yaw := 0.0
	# guardado numa garagem de imóvel comprado (Lote 28)
	if estate and i < owned_cars.size() and owned_cars[i].has("g"):
		var sl: Array = estate.slot_pos(owned_cars[i].g, int(owned_cars[i].get("s", 0)))
		if not sl.is_empty():
			at = sl[0]
			yaw = sl[1]
	var c = _spawn_car(at, yaw, col, false, kind)
	c.set_meta("owned", true)
	c.set_meta("oi", i)
	c.unlocked = true
	var md: Dictionary = owned_cars[i].get("mods", {}) if i < owned_cars.size() else {}
	if not md.is_empty():
		TUNING.apply(c, md)

## configurações do menu (sangue, gore, qualidade, contador)
## Contador de FPS verdadeiro. Tempo real (não cai junto com a câmera lenta) e, além dos FPS que
## aparecem na tela, quanto o aparelho gasta por quadro: CPU (scripts + física + montar o desenho)
## e GPU (desenhar). Com vsync de 60 Hz o celular só mostra 60/30/20/15 FPS — "20 cravado" quer dizer
## que o quadro leva entre 33 e 50 ms; "pode ~N" é quantos FPS daria sem essa trava.
## Lote 49: top 3 de CPU no contador. Cada script pesado mede o próprio _process/_physics_process
## (static prof_on/prof_us no script, só com o contador ligado); o main mede a si mesmo (main_phys,
## main_proc), a polícia e as gangues (que ele chama) e o renascer (reset). "render" = montar o desenho
## na CPU. Média por quadro na janela de 0,5 s; quadro >90 ms guarda os 3 maiores daquele quadro (PICO)
## por 5 s.
const PROF_SCRIPTS := {"carros": preload("res://scripts/car.gd"), "transito": preload("res://scripts/traffic.gd"),
	"policiais": preload("res://scripts/cop.gd"), "pedestres": preload("res://scripts/ped.gd"),
	"bonecos": preload("res://scripts/humanoid.gd"), "aero/barco": preload("res://scripts/arcade.gd"),
	"caes": preload("res://scripts/dogs.gd"), "jogador": preload("res://scripts/player.gd"),
	"ragdoll": preload("res://scripts/ragmuscle.gd"), "hud": preload("res://scripts/hud.gd"),
	"combate": preload("res://scripts/combat.gd"), "clima": preload("res://scripts/weather.gd"),
	"audio": preload("res://scripts/audio.gd"), "luzes": preload("res://scripts/daynight.gd"),
	"mar": preload("res://scripts/sea.gd"), "vozes": preload("res://scripts/voices.gd"),
	"musica": preload("res://scripts/music.gd"), "tanque": preload("res://scripts/tank.gd"),
	"caca": preload("res://scripts/jet.gd"), "shopping": preload("res://scripts/mall.gd"),
	"praia": preload("res://scripts/world2.gd"), "ilhotas": preload("res://scripts/islets.gd")}
var _pk := {}            # tempos medidos pelo próprio main neste quadro (us)
var _pk_on := false
var _pk_win := {}        # soma da janela (us)
var _pk_top := ""
var _pk_spike := ""
var _pk_spike_until := 0
var _pk_in := false
func _pk_add(k: String, us: int) -> void:
	if _pk_on:
		_pk[k] = _pk.get(k, 0) + us
func _pk_set_on(on: bool) -> void:
	if on == _pk_on:
		return
	_pk_on = on
	for k in PROF_SCRIPTS:
		PROF_SCRIPTS[k].prof_on = on
		PROF_SCRIPTS[k].prof_us = 0
	_pk.clear()
	_pk_win.clear()
## junta os tempos do quadro que acabou (d = duração dele em us)
func _pk_fold(d: int, render_us: int) -> Dictionary:
	var fr := _pk.duplicate()
	_pk.clear()
	for k in PROF_SCRIPTS:
		var sc = PROF_SCRIPTS[k]
		if sc.prof_us > 0:
			fr[k] = fr.get(k, 0) + sc.prof_us
			sc.prof_us = 0
	fr["render"] = render_us
	# Lote 52: partes dos carros (aparecem junto com "carros": dizem o que dentro dele pesou)
	var CS = PROF_SCRIPTS["carros"]
	if CS.prof_midb > 0: fr["carros>lodmedio_montar"] = CS.prof_midb
	if CS.prof_mid - CS.prof_midb > 0: fr["carros>lodmedio_conferir"] = CS.prof_mid - CS.prof_midb
	if CS.prof_def > 0: fr["carros>amassar"] = CS.prof_def
	CS.prof_mid = 0
	CS.prof_midb = 0
	CS.prof_def = 0
	for k in fr:
		_pk_win[k] = _pk_win.get(k, 0) + fr[k]
	if d > 90000:
		_pk_spike = "PICO %d ms: %s" % [d / 1000, _pk_fmt(fr, 1.0)]
		_pk_spike_until = Time.get_ticks_msec() + 5000
	return fr
static func _pk_fmt(t: Dictionary, n: float) -> String:
	var ks: Array = t.keys()
	ks.sort_custom(func(a, b): return t[a] > t[b])
	var out: Array = []
	for i in mini(3, ks.size()):
		out.append("%s %.1f" % [ks[i], t[ks[i]] / 1000.0 / n])
	return " · ".join(out)
var fps_text := ""
var _fps_last_us := 0
var _fps_us := 0
var _fps_frames := 0
var _fps_worst := 0
var _fps_cpu := 0.0
var _fps_gpu := 0.0
var _fps_meas := false
func _fps_tick() -> void:
	var vp := get_viewport().get_viewport_rid()
	if not _fps_meas:
		_fps_meas = true
		RenderingServer.viewport_set_measure_render_time(vp, true)
	var now := Time.get_ticks_usec()
	if _fps_last_us == 0:
		_fps_last_us = now
		return
	var d := now - _fps_last_us
	_fps_last_us = now
	_fps_us += d
	_fps_frames += 1
	_fps_worst = maxi(_fps_worst, d)
	var cpu: float = (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	var rcpu: float = RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
	cpu += rcpu
	var gms := RenderingServer.viewport_get_measured_render_time_gpu(vp)
	if _pk_on:
		var frd := _pk_fold(d, int(rcpu * 1000.0))
		# Lote 52: no celular TIME_PROCESS+TIME_PHYSICS dava 40–186 ms com quadros de 20–48 ms (não
		# serve); com o perfil ligado a CPU passa a ser a soma medida dos scripts + montar o desenho
		var scu := 0
		for k in frd:
			if k != "render" and not (k as String).contains(">"):
				scu += frd[k]
		cpu = scu / 1000.0 + rcpu
		if autobench and autobench.rec:
			autobench.frame(d, cpu, rcpu, gms, frd)
	_fps_cpu += cpu
	_fps_gpu += gms
	if _fps_us >= 500000:
		var n := float(_fps_frames)
		fps_show = n / (_fps_us / 1000000.0)
		var fm := _fps_us / 1000.0 / n
		var c := _fps_cpu / n
		var g := _fps_gpu / n
		var need := maxf(c, g)
		var pode := 1000.0 / maxf(need, 1.0)
		var vs := DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
		_pk_set_on(autobench != null and autobench.running)
		_pk_top = ""
		if _pk_on and not _pk_win.is_empty():
			_pk_top = " (" + _pk_fmt(_pk_win, n) + ")"
		_pk_win.clear()
		_dynres(g, c)
		fps_text = "%d FPS · %.0f ms (pior %.0f) · CPU %.1f%s · GPU %.1f · pode ~%d%s%s · b%s" % [
			roundi(fps_show), fm, _fps_worst / 1000.0, c, _pk_top, g, mini(roundi(pode), 999), " · vsync" if vs else "",
			(" · res %d%%" % roundi(_res_cur * 100.0)) if _res_cur < _res_base - 0.01 else "", build_id]
		if _pk_on and _pk_spike != "" and Time.get_ticks_msec() < _pk_spike_until:
			fps_text += "\n" + _pk_spike
		_fps_us = 0
		_fps_frames = 0
		_fps_worst = 0
		_fps_cpu = 0.0
		_fps_gpu = 0.0

## Lote 50: resolução dinâmica (só no celular): a GPU passou de ~24 ms por quadro (abaixo de 40 FPS por
## causa da GPU) = desce a escala 3D aos poucos até 60% da escolhida; folga (<14 ms) = sobe de volta.
## Nada some da tela: só a nitidez muda enquanto a GPU estiver apertada.
var _res_base := 1.0
var _res_cur := 1.0
var _res_ok := 0
var _res_dyn := OS.has_feature("mobile") or OS.get_environment("DYNRES") == "1"
var _res_wait := 0
var _res_gpu_at := 0.0
var _res_block := 0
func _dynres(gpu: float, cpu: float) -> void:
	if not _res_dyn or gpu <= 0.0:
		return
	var vp := get_viewport()
	var lo := maxf(0.42, _res_base * 0.6)
	# Lote 52: depois de baixar, confere 1 s depois se a GPU ficou mais rápida. No celular do usuário a
	# GPU continuava em 33–43 ms com 42% (o peso é geometria/sombra, não pixel): a imagem piorava à toa.
	# Sem ganho de pelo menos 7% = volta o degrau e não tenta de novo por 30 s.
	if _res_wait > 0:
		_res_wait -= 1
		if _res_wait == 0 and gpu > _res_gpu_at * 0.93:
			_res_cur = minf(_res_base, _res_cur + 0.06)
			vp.scaling_3d_scale = _res_cur
			_res_block = Time.get_ticks_msec() + 30000
		return
	if gpu > 24.0 and gpu > cpu * 0.7 and _res_cur > lo + 0.001 and Time.get_ticks_msec() > _res_block:
		_res_gpu_at = gpu
		_res_wait = 2
		_res_cur = maxf(lo, _res_cur - 0.06)
		_res_ok = 0
		vp.scaling_3d_scale = _res_cur
	elif gpu < 14.0 and _res_cur < _res_base - 0.001:
		_res_ok += 1
		if _res_ok >= 4:
			_res_ok = 0
			_res_cur = minf(_res_base, _res_cur + 0.04)
			vp.scaling_3d_scale = _res_cur
	else:
		_res_ok = 0

## vsync desligado: no Android alguns aparelhos não aceitam "imediato" e o Godot volta para FIFO
## (trava em 60/30/20/15); aí tenta MAILBOX, que não segura o quadro esperando a tela
func _set_vsync(on: bool) -> void:
	if on:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)

func apply_settings(s: Dictionary) -> void:
	# vsync: ligado = trava em 60/30/20/15; desligado = FPS livre (até 60)
	var vsync_on: bool = s.get("vsync", false)
	_set_vsync(vsync_on)
	Engine.max_fps = 0 if vsync_on else 60
	cam_mode = clampi(int(s.get("cam", 1)), 0, 2)
	if hud:
		# Lote 39: layout novo para todo mundo (o "hud_layout" antigo era relativo às posições velhas)
		var lo = s.get("hud_layout2", {})
		hud.layout_ovr = lo if lo is Dictionary else {}
		hud.arrows = int(s.get("steer", 0)) == 0
		hud.hud_alpha = float(s.get("hud_alpha", 1.0))
		hud.mm_alpha = float(s.get("hud_alpha_mm", 1.0))
		hud.txt_alpha = float(s.get("hud_alpha_txt", 1.0))
	gore = s.gore
	FX.blood_on = s.blood
	var q: int = s.quality
	quality = q
	var mobile := OS.has_feature("mobile")
	# BAIXO = leve de verdade (texturas e luz continuam as mesmas): resolução menor, sem sombra/glow/FXAA,
	# visão até 320 m, LOD mais perto e menos gente/carros na rua
	_res_base = ([0.5, 0.7, 0.9] if mobile else [0.7, 0.9, 1.0])[q]
	_res_cur = _res_base
	get_viewport().scaling_3d_scale = _res_base
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q > 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	M.lod_k = [0.65, 0.85, 1.0][q]
	if city:
		for n in get_tree().get_nodes_in_group("city_det"):      # (Lote 61) LOD de detalhe segue a qualidade
			if not n.has_meta("vr0") or float(n.get_meta("vr0")) > 0.0:
				n.visibility_range_end = city.DET_RANGE * M.lod_k + city.DET_CELL * 0.71
				n.set_meta("vr0", n.visibility_range_end)
	# população (pedestres e trânsito; polícia e gangues não mudam): 0 muito baixo … 3 alto
	pop_level = clampi(int(s.get("pop", 2)), 0, 3)
	_pop_peds = POP_PEDS[pop_level]
	# distância de renderização (separada da qualidade): Baixa = neblina perto e visão curta,
	# Média = neblina mais longe, Alta = sem neblina e tudo visto de longe
	render_dist = clampi(int(s.get("render", 1)), 0, 2)
	base_fog = [0.014, 0.0038, 0.0009][render_dist]
	if cam:
		cam.far = [175.0, 330.0, 950.0][render_dist]
	if world_env and not _uw_fog:
		world_env.fog_density = base_fog
		world_env.fog_sky_affect = [0.75, 0.45, 0.1][render_dist]
	if sun:
		sun.shadow_enabled = q > 0 and not _uw_fog
		_uw_shadow = q > 0
		sun.directional_shadow_max_distance = [0.0, 45.0, 75.0][q]
		# No celular, qualidade média usa uma única divisão de sombra: reduz o custo de sombra
		# sem desligar sombras. Alta mantém duas divisões para preservar o alcance/qualidade.
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if mobile and q == 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if world_env:
		world_env.glow_enabled = q > 0
		world_env.fog_aerial_perspective = 0.4 if q > 0 else 0.0
	if hud:
		hud.info.visible = s.fps
	if weather:
		weather.set_mode(clampi(int(s.get("weather", 0)), 0, 3))
		weather.set_quality(q)
	if music:
		music.enabled = bool(s.get("music", true))
		music.radio_vol = float(s.get("radio_vol", 80)) / 100.0
	if pvoice:
		pvoice.set_volume(float(s.get("voice_vol", 100)) / 100.0)

func _on_ped_died(p) -> void:
	_drop_cash_later(p)
	# quem viu a morte reage: a maioria foge, alguns ligam para a polícia e uns poucos partem para cima
	var pp: Vector3 = p.global_position
	var near_pl: bool = player.global_position.distance_to(pp) < 14.0
	for q in peds:
		if not is_instance_valid(q) or q == p or q.down or q.knocked > 0.0 or q.mode in ["hostage", "swim", "call", "brawl"]:
			continue
		var dq: float = q.global_position.distance_to(pp)
		if dq > 24.0:
			continue
		var r := rng.randf()
		if near_pl and dq < 10.0 and r < 0.15 and combat.weapon == "fist" and q.mode in ["", "party"]:
			q.start_brawl()           # defende o outro
		elif r < 0.3 and q.mode == "" and witness == null:
			q.start_call(4.0)
		else:
			if voices and r > 0.75:
				voices.say(q, "witness")
			q.scare()

func _block_loop(i: int, j: int, k: int) -> Array:
	var cx: float = city._center(i)
	var cz: float = city._center(j)
	var r: float = city.CELL * 0.5 + 2.6
	var pts := [Vector3(cx - r, 0.6, cz - r), Vector3(cx - r, 0.6, cz + r), Vector3(cx + r, 0.6, cz + r), Vector3(cx + r, 0.6, cz - r)]
	var out := []
	for q in 4:
		out.append(pts[(q + k) % 4])
	return out

const palette_demo := [Color(0.6, 0.04, 0.04), Color(0.06, 0.2, 0.55), Color(0.85, 0.55, 0.05), Color(0.1, 0.35, 0.15), Color(0.92, 0.92, 0.93)]
var prof_car := [0, 0]
var prof_arc := [0, 0]
func _spawn_car(pos: Vector3, yaw: float, paint: Color, police := false, kind := ""):
	var t0 := Time.get_ticks_usec()
	var c := Car.new()
	add_child(c)
	var kinds := ["sedan", "sedan", "hatch", "suv", "pickup", "sport", "taxi", "van", "offroad", "super", "sportbike", "bike"]
	c.setup("police" if police else (kind if kind != "" else kinds[rng.randi() % kinds.size()]), paint)
	prof_car[0] += Time.get_ticks_usec() - t0
	prof_car[1] += 1
	c.global_position = pos
	c.rotation.y = yaw
	c.crashed.connect(_on_crash)
	c.destroyed.connect(_on_vehicle_destroyed)
	c.engine_died.connect(func(cc): if cc == player.vehicle: _msg("Motor quebrado! O carro não anda mais"))
	c.flipped.connect(_on_flipped)
	c.wheelie_fall.connect(func(cc):
		if cc == player.vehicle:
			var v: Vector3 = cc.linear_velocity
			eject_player(Vector3.ZERO)
			combat.knockdown(v * 0.6 - cc.global_transform.basis.z * 3.0 + Vector3(0, 3.0, 0), 2.6))
	c.unlocked = rng.randf() < 0.3 and not police
	cars.append(c)
	return c

func _spawn_arcade(kind: String, pos: Vector3, yaw: float, paint: Color, pol := false):
	var t0 := Time.get_ticks_usec()
	var a := Arcade.new()
	a.police = pol
	add_child(a)
	a.setup(kind, paint)
	prof_arc[0] += Time.get_ticks_usec() - t0
	prof_arc[1] += 1
	a.world2 = world2
	a.global_position = pos
	a.rotation.y = yaw
	a.crashed.connect(_on_crash)
	a.destroyed.connect(_on_vehicle_destroyed)
	a.destroyed_water.connect(func(cc): if cc == player.vehicle: eject_player(Vector3.ZERO); _msg("O barco afundou!" if cc.kind == "boat" else "A aeronave afundou!"))
	cars.append(a)
	return a

## táxis, barcos, aviões, helicóptero, viaturas da delegacia, banhistas
func _spawn_extras() -> void:
	# trânsito com regras (traffic.gd): carros, motos, táxis e 2 ônibus na linha
	traffic_sys = Traffic.new()
	add_child(traffic_sys)
	traffic_sys.setup(self)
	sea = Sea.new()
	add_child(sea)
	sea.setup(self)
	incidents = Incidents.new()
	add_child(incidents)
	incidents.setup(self)
	airport.build(self)
	islets.setup(self)
	armybase = preload("res://scripts/armybase.gd").new()
	add_child(armybase)
	armybase.setup(self)
	estate = preload("res://scripts/estate.gd").new()
	add_child(estate)
	estate.setup(self)
	club_sys = preload("res://scripts/club.gd").new()
	add_child(club_sys)
	club_sys.setup(self)
	collect = preload("res://scripts/collect.gd").new()
	add_child(collect)
	collect.setup(self)
	places = preload("res://scripts/places.gd").new()
	add_child(places)
	places.setup(self)
	mall = preload("res://scripts/mall.gd").new()
	add_child(mall)
	mall.setup(self)
	minis = preload("res://scripts/minigames.gd").new()
	add_child(minis)
	minis.setup(self)
	jobs = preload("res://scripts/jobs.gd").new()
	add_child(jobs)
	jobs.setup(self)
	vila = preload("res://scripts/vila.gd").new()
	add_child(vila)
	vila.setup(self)
	events = preload("res://scripts/events.gd").new()
	add_child(events)
	events.setup(self)
	director = preload("res://scripts/director.gd").new()
	add_child(director)
	autobench = preload("res://scripts/autobench.gd").new()
	autobench.main = self
	add_child(autobench)
	director.setup(self)
	flyover = preload("res://scripts/flyover.gd").new()
	add_child(flyover)
	flyover.setup(self)
	fire = preload("res://scripts/fire.gd").new()
	add_child(fire)
	fire.setup(self)

## batida de qualquer veículo
func _on_crash(c, dv: float) -> void:
	var pv: Vector3 = c.global_position
	if airport and airport.main:
		airport.crash_at(c, dv)
	if pv.distance_to(player.global_position) < 60.0:
		audio.play("crash", pv, clampf((dv - 6.0) * 0.5, -6.0, 6.0))
	if dv > 9.0:
		FX.sparks(self, pv + Vector3(0, 0.7, 0))
	if dv > 14.0 and c.get("paint_c") != null:
		FX.debris(self, pv + Vector3(0, 0.9, 0), c.paint_c, c.linear_velocity * 0.4 + Vector3(randf_range(-3, 3), 4, randf_range(-3, 3)))
	if c.kind == "moto" and dv > 6.0 and traffic_sys.is_agent(c):
		traffic_sys.eject_rider(c, false)
	elif dv > 6.0 and player.vehicle and c != player.vehicle and c.get("police") != true and traffic_sys.is_agent(c) and not c.has_meta("crash_react") and c.global_position.distance_to(player.vehicle.global_position) < 10.0:
		_crash_reaction(c, dv)
	# batida de frente muito forte: quem está dentro atravessa o para-brisa
	var thru: bool = dv > 21.0 and c is VehicleBody3D and c.kind in CarModel.KINDS.keys() + ["police", "taxi"] and c.get("_dv_local") != null and c._dv_local.z < -absf(c._dv_local.x)
	if thru and c != player.vehicle and traffic_sys.is_agent(c):
		_windshield_npc(c)
	if c == player.vehicle:
		pvoice.car_crash(dv)
		hp -= maxf(0.0, dv - 8.0) * (2.4 if c.kind == "moto" else 0.9)
		hud.flash = 0.2
		if thru and not god:
			_windshield_player(c)
			return
		# moto: o piloto voa e a moto tomba
		if c.kind == "moto" and dv > 7.5:
			if shot_view != "": print("MCRASH dv=", snappedf(dv, 0.1))
			var vel: Vector3 = c.linear_velocity + c.global_transform.basis.z * dv * 0.6
			eject_player(Vector3.ZERO)
			combat.knockdown(vel + Vector3(0, 3.0, 0), 3.0)
			c.fall_over()

## pelo para-brisa: o vidro estoura e o corpo sai voando com a velocidade de antes da batida
func _windshield_point(c) -> Vector3:
	return c.global_transform * Vector3(c.seat.x * 0.4, c.body_size.y * 0.85, c.body_size.z * 0.25)

func _pre_crash_vel(c) -> Vector3:
	return c.linear_velocity - c.global_transform.basis * c._dv_local

func _windshield_player(c) -> void:
	var vel: Vector3 = _pre_crash_vel(c)
	c.break_glass()
	c.break_glass()
	eject_player(Vector3.ZERO)
	player.global_position = _windshield_point(c) + c.global_transform.basis.z * 0.8
	combat.knockdown(vel * 0.85 + Vector3(0, 3.5, 0), 3.4)
	hp -= 22.0
	audio.play("glass" if audio.sounds.has("glass") else "crash", player.global_position, 4.0)

func _windshield_npc(c) -> void:
	var info: Dictionary = traffic_sys.release(c)
	if info.is_empty():
		return
	if is_instance_valid(info.get("drv")):
		info.drv.queue_free()
	c.break_glass()
	c.break_glass()
	var q = Ped.new()
	add_child(q)
	q.setup(city.walk_loops[0], 0, rng)
	q._cols = info.cols.duplicate()
	q.body.queue_free()
	q._make_body()
	q.global_position = _windshield_point(c) + c.global_transform.basis.z * 0.8
	q.died.connect(_on_ped_died)
	peds.append(q)
	var vel: Vector3 = _pre_crash_vel(c)
	q.hit(c, vel * 0.85 + Vector3(0, 3.0, 0), gore)
	audio.play("glass" if audio.sounds.has("glass") else "crash", q.global_position, 2.0)

## você bateu no carro de um NPC: ele pode morrer, sair e brigar/atirar, sair e correr, fugir com o
## carro, te perseguir — ou o carro quebra e fica parado
func _crash_reaction(c, dv: float) -> void:
	c.set_meta("crash_react", true)
	if voices and dv < 17.0:
		voices.say(c, "crash", 0.75)
	var r := rng.randf()
	if dv > 17.0 and r < 0.6:
		traffic_sys.kill_driver(c)              # morreu na batida
		return
	if r < 0.16:
		c.engine_hp = 0.0                        # carro quebrou e ficou parado
		c.engine_died.emit(c)
		var cc = c
		get_tree().create_timer(1.6).timeout.connect(func(): combat.npc_out(cc, "flee" if rng.randf() < 0.5 else "brawl"))
	elif r < 0.36:
		get_tree().create_timer(0.8).timeout.connect(func(): combat.npc_out(c, "shoot" if rng.randf() < 0.35 else "brawl"))   # sai hostil
	elif r < 0.52:
		get_tree().create_timer(0.6).timeout.connect(func(): combat.npc_out(c, "flee"))      # sai e corre
	elif r < 0.76:
		traffic_sys.crash_mode(c, "flee", 9.0)     # foge com o carro
	else:
		traffic_sys.crash_mode(c, "chase", 14.0)   # persegue você
		audio.play("horn", c.global_position, 2.0)

## explosão: efeito + dano em área + empurrão
## (Lote 60) explosão com cobertura: parede/laje/prédio (StaticBody3D) entre a explosão e o alvo
## segura o dano (usado pelos mísseis do caça)
func _blast_clear(from: Vector3, to: Vector3, ex: Array = []) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = ex
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return r.is_empty() or not (r.collider is StaticBody3D)

func explode_at(pos: Vector3, radius: float, dmg: float, cover := false) -> void:
	FX.explosion(self, pos, clampf(radius / 6.0, 0.7, 1.6))
	if world2.is_water(pos.x, pos.z) and pos.y < world2.WATER_Y + 3.0:
		FX.splash(self, Vector3(pos.x, world2.WATER_Y, pos.z), 2.4)     # granada/foguete na água
	audio.play("explosion", pos, 6.0)
	gangs.on_explosion(pos)
	if places:
		places.on_explosion(pos, radius)
	if dogs:
		dogs.scare(pos, radius * 4.0)
	if airport and airport.main:
		airport.explosion(pos, radius)
	for q in peds.duplicate():
		if is_instance_valid(q) and not q.down:
			var d: float = q.global_position.distance_to(pos)
			if d < radius and (not cover or _blast_clear(pos, q.global_position + Vector3(0, 1.0, 0))):
				var dir: Vector3 = (q.global_position - pos + Vector3(0, 0.5, 0)).normalized()
				q.hit(null, dir * (16.0 - d), gore)
				_blast_gore(q, d, radius)
				combat.drop_cash(q.global_position)
			elif d < radius * 2.5:
				q.scare()
	for c in police.cops + missions.hostiles():
		if is_instance_valid(c) and not c.down and c.global_position.distance_to(pos) < radius and (not cover or _blast_clear(pos, c.global_position + Vector3(0, 1.0, 0), [c.get_rid()])):
			var dir2: Vector3 = (c.global_position - pos + Vector3(0, 0.5, 0)).normalized()
			var d2: float = c.global_position.distance_to(pos)
			c.hit(null, dir2 * (16.0 - d2), gore)
			_blast_gore(c, d2, radius)
			missions.on_kill(c)
	for c in cars.duplicate():
		if not is_instance_valid(c) or c.get("dead"):
			continue
		var d: float = c.global_position.distance_to(pos)
		if d < radius * 1.4 and (not cover or _blast_clear(pos, c.global_position + Vector3(0, 0.8, 0), [c.get_rid()])):
			var f := 1.0 - d / (radius * 1.4)
			c.take_damage(dmg * f)
			if c is RigidBody3D:
				c.apply_central_impulse(((c.global_position - pos).normalized() + Vector3(0, 0.8, 0)) * c.mass * 9.0 * f)
	for a in police.army:
		if is_instance_valid(a) and not a.dead and a.global_position.distance_to(pos) < radius * 1.4:
			a.take_damage(dmg * (1.0 - a.global_position.distance_to(pos) / (radius * 1.4)) * 0.9)
	var pd: float = player.global_position.distance_to(pos)
	var pex: Array = [player.get_rid()]
	if player.vehicle:
		pex.append(player.vehicle.get_rid())
	if pd < radius and not combat.dead and (not cover or _blast_clear(pos, player.global_position + Vector3(0, 1.0, 0), pex)):
		hp -= dmg * (1.0 - pd / radius) * (0.4 if player.vehicle else 1.0)
		if player.vehicle == null:
			combat.knockdown(((player.global_position - pos).normalized() + Vector3(0, 0.9, 0)) * (14.0 - pd), 2.8)
	hud.flash = maxf(hud.flash, clampf(0.4 - pd / 100.0, 0.0, 0.4))
	if wanted == 0 and pos.distance_to(player.global_position) < 60.0:
		_add_wanted(1)

## marca de bala: furo na parede/lataria, vidro de carro quebra; na água vira respingo
func bullet_mark(pos: Vector3, normal: Vector3, col = null) -> void:
	if col != null and is_instance_valid(col) and col.has_method("break_glass"):
		var lp: Vector3 = col.global_transform.affine_inverse() * pos
		if lp.y > col.body_size.y * 0.6 and col.break_glass():
			return
		FX.bullet_hole(self, pos, normal, col)
		FX.sparks(self, pos)
		return
	if col is RigidBody3D and col.collision_layer == 4:
		return      # parte de ragdoll: o ferimento já aparece no corpo
	FX.bullet_hole(self, pos, normal, col if col is AnimatableBody3D else null)
	FX.sparks(self, pos)

## ponto onde o segmento a→b atravessa a superfície do mar (ou INF)
func water_cross(a: Vector3, b: Vector3) -> Vector3:
	var wy: float = world2.WATER_Y
	if (a.y - wy) * (b.y - wy) >= 0.0:
		return Vector3.INF
	var t := (a.y - wy) / (a.y - b.y)
	var p := a.lerp(b, t)
	return p if world2.is_water(p.x, p.z) else Vector3.INF

func splash_at(pos: Vector3) -> void:
	FX.splash(self, Vector3(pos.x, world2.WATER_Y, pos.z), 1.0)
	audio.play("splash", pos)

func _on_vehicle_destroyed(c) -> void:
	var pos: Vector3 = c.global_position + Vector3(0, 0.8, 0)
	call_deferred("explode_at", pos, 6.5, 140.0)
	if c == player.vehicle:
		var vel: Vector3 = c.linear_velocity
		eject_player(Vector3.ZERO)
		hp -= 60.0
		combat.knockdown(vel + Vector3(randf_range(-3, 3), 8.0, randf_range(-3, 3)), 3.0)
	elif c is VehicleBody3D and c.kind == "moto":
		# piloto de moto: a explosão o arremessa (já queimado), não fica sentado na carcaça
		var info: Dictionary = traffic_sys.release(c)
		var h = info.get("drv", null)
		if h == null and c.has_meta("drv_node"):
			h = c.get_meta("drv_node")
		if h != null and is_instance_valid(h):
			var hp0: Vector3 = h.global_position + Vector3(0, 0.9, 0)
			h.queue_free()
			if c.has_meta("drv_node"):
				c.remove_meta("drv_node")
			var q := Ped.new()
			add_child(q)
			q.setup([hp0, hp0, hp0, hp0], 0, rng)
			var burnt := Color(0.07, 0.06, 0.055)
			q._cols = [burnt, burnt, Color(0.12, 0.09, 0.07), burnt]
			q.body.queue_free()
			q._make_body()
			q.global_position = hp0
			q.died.connect(_on_ped_died)
			peds.append(q)
			q.hit(null, c.linear_velocity + Vector3(randf_range(-4, 4), 11.0, randf_range(-4, 4)), false)
			if q._rag.size() > 1 and is_instance_valid(q._rag[1]):
				var fe: CPUParticles3D = FX.fire_emitter(q._rag[1], Vector3.ZERO)
				fe.amount = 10
				get_tree().create_timer(5.0).timeout.connect(func(): if is_instance_valid(fe): fe.emitting = false)

# ---------------------------------------------------------------- lojas com interior
const SHOP_NAMES := {"guns": "AMMU★NATION", "cars": "CONCESSIONÁRIA", "clothes": "LOJA DE ROUPAS"}
var act_target = null      # corpo ou carro da ação atual
func _shop_action() -> void:
	_scan_actions()          # (Lote 48) o botão é calculado 10×/s: confere o estado de agora antes de agir
	if estate and (shop_action.begins_with("estate") or shop_action.begins_with("biz") or shop_action.begins_with("pent")):
		estate.do_action(shop_action, act_target)
		return
	if club_sys and shop_action in ["club_in", "club_out", "dance", "drink"]:
		club_sys.do_action(shop_action)
		return
	if places and shop_action in PLACE_ACTS:
		places.do_action(shop_action)
		return
	if mall and shop_action in MALL_ACTS:
		mall.do_action(shop_action)
		return
	if jobs and shop_action.begins_with("job_"):
		jobs.do_action(shop_action)
		return
	match shop_action:
		"enter":
			for sh in city.shops:
				if Vector2(sh.pos.x - player.global_position.x, sh.pos.z - player.global_position.z).length() < 3.2:
					var tp: String = sh.type
					ui.cinematic(SHOP_NAMES[tp], "entrando...", func(): enter_interior(tp))
					return
		"exit":
			ui.cinematic(SHOP_NAMES.get(interior, ""), "saindo...", leave_interior)
		"buy":
			ui.show_shop(stype(shop_near) if interior == "" else interior)
		"eat":
			if money >= 12:
				money -= 12
				hp = minf(100.0, hp + 50.0)
				audio.play("cash")
				_msg("Lanche: +50 de vida")
			else:
				_msg("Dinheiro insuficiente", true)
		"snack":
			if money >= 5:
				money -= 5
				hp = minf(100.0, hp + 15.0)
				audio.play("cash")
				_msg("Salgadinho: +15 de vida")
		"rob":
			_rob_clerk(shop_near)
		"loot":
			if loot_target != null:
				gangs.take_loot(loot_target)
		"chute":
			if has_chute:
				has_chute = false       # um só: usou, acabou (compra outro ou entra numa aeronave)
				player.open_chute()
		"chute_cut":
			player.cut_chute()
		"chest":
			islets.open_chest(act_target)
		"beachshop":
			ui.show_beach_shop()
		"sleep":
			ui.show_sleep()
		"tune":
			start_tuning()
		"roof_in":
			var rt: Dictionary = act_target
			if money < int(rt.fee):
				_msg("A entrada da festa custa $%d" % int(rt.fee), true)
			else:
				money -= int(rt.fee)
				audio.play("cash")
				ui.cinematic("POOL PARTY", "subindo para o terraço...", func():
					player.global_position = rt.exit + Vector3(0, 0.3, 0) + (rt.top - rt.exit).normalized() * 1.5
					player.velocity = Vector3.ZERO)
		"roof_out":
			var rt2: Dictionary = act_target
			ui.cinematic("POOL PARTY", "descendo...", func():
				player.global_position = rt2.entry + (rt2.entry - Vector3(rt2.top.x, 0.3, rt2.top.z)).normalized() * 1.5
				player.velocity = Vector3.ZERO)
		"bus_sit":
			var si := _bus_near_seat()
			if si >= 0:
				bus_ride.sit = si
				cam_yaw = bus_ride.bus.rotation.y + PI
		"bus_stand":
			bus_ride.sit = -1
			player.body.position.y = 0.0
		"mission":
			var g: Dictionary = missions.near_giver
			if not g.is_empty():
				ui.show_mission_offer(missions.INFO[g.id].name, missions.INFO[g.id].desc, missions.offer_options(g))
		"race_menu":
			ui.show_race_menu()
		"fare_on":
			missions.start_fares("taxi")
		"fare_off":
			missions._taxi_end()
		"carry":
			combat.pick_body(act_target)
		"drop":
			combat.drop_body()
		"trunk":
			var c = act_target
			if c.get("trunk_node"):
				var tw := create_tween()
				tw.tween_method(c.set_trunk, 0.0, 1.0, 0.4)
				tw.tween_callback(func(): combat.trunk_action(c))
				tw.tween_interval(0.4)
				tw.tween_method(c.set_trunk, 1.0, 0.0, 0.4)
			else:
				combat.trunk_action(c)
			audio.play("door", c.global_position)

func enter_interior(type: String) -> void:
	var it: Dictionary = world2.interiors[type]
	_int_from = player.global_position
	interior = type
	player.global_position = it.spawn
	player.velocity = Vector3.ZERO
	cam_yaw = PI
	cam_pitch = -0.25
	audio.play("door")

func leave_interior() -> void:
	if interior == "":
		return
	interior = ""
	player.global_position = _int_from + Vector3(0, 0.2, -2.2)
	player.velocity = Vector3.ZERO
	cam_yaw = 0.0
	audio.play("door")

# ---------------------------------------------------------------- mar: carros afundam, tubarão
var breath := 100.0
var _route_t := 0.0
var _uw_fog := false
var base_fog := 0.0038
## som abafado debaixo d'água: passa-baixa (e um pouco mais baixo) no barramento principal
var _lp_idx := -1
func _muffle(on: bool) -> void:
	if _lp_idx < 0:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 650.0
		lp.resonance = 0.4
		AudioServer.add_bus_effect(0, lp)
		_lp_idx = AudioServer.get_bus_effect_count(0) - 1
	AudioServer.set_bus_effect_enabled(0, _lp_idx, on)
var render_dist := 1
func _water_tick(dt: float) -> void:
	for c in _awake:
		if not is_instance_valid(c) or not (c is VehicleBody3D) or c.freeze:
			continue
		var cp: Vector3 = c.global_position
		if not c.has_meta("sink_t") and cp.x > world2.ISL_X0 + 20.0 and cp.x < world2.BEACH_X0 and absf(cp.z) < world2.ISL_Z1 - 20.0:
			continue          # no meio da cidade não precisa checar o mar
		# só afunda se estiver de fato na água (em cima da ponte/viaduto sobre o mar, não)
		if c.global_position.y < world2.WATER_Y + 0.6 and world2.sea_dist(c.global_position.x, c.global_position.z) > 11.0 and world2.is_water(c.global_position.x, c.global_position.z) and not c.has_meta("sinking"):
			# boia alguns segundos e vai afundando devagar (quem fica dentro se afoga)
			c.set_meta("sinking", true)
			c.set_meta("sink_t", 0.0)
			# Lote 54: caiu rápido (mergulhou fundo): continua afundando devagar de onde está, sem
			# voltar à tona (antes subia de repente e depois afundava de novo)
			if c.linear_velocity.length() > 7.0 or c.global_position.y < world2.WATER_Y - 1.4:
				c.set_meta("sink_deep", true)
			FX.extinguish(c)
			FX.splash(self, c.global_position + Vector3(0, 0.8, 0), 1.6)
			audio.play("splash", c.global_position, 4.0)
			c.dead = true
			c.gravity_scale = 0.0
			c.linear_damp = 1.8
			c.angular_damp = 2.0
			var cc = c
			get_tree().create_timer(90.0).timeout.connect(func(): if is_instance_valid(cc) and cc != player.vehicle: cars.erase(cc); cc.queue_free())
		elif c.has_meta("sink_t"):
			var st: float = c.get_meta("sink_t") + dt
			c.set_meta("sink_t", st)
			if st < 5.0 and not c.has_meta("sink_deep"):
				# flutuando, balançando (sobe no máximo devagar)
				var fy: float = world2.WATER_Y - 0.55 - st * 0.08
				c.linear_velocity.y = clampf((fy - c.global_position.y) * 2.0, -3.0, 0.45)
				c.apply_torque(Vector3(sin(st * 2.0), 0, cos(st * 1.7)) * c.mass * 0.6)
				if int(st * 4.0) != int((st - dt) * 4.0):
					FX.splash(self, c.global_position + Vector3(0, 0.6, 0), 0.4)
			else:
				c.gravity_scale = 0.12
				# afundando: nunca sobe e desce devagar (a água freia)
				c.linear_velocity.y = clampf(c.linear_velocity.y, -2.2, 0.0)
	# mergulho, fôlego e afogamento
	player.diving = player.swimming and (hud.jump_held or Input.is_action_pressed("jump"))
	player.rising = player.swimming and (hud.rise_held or Input.is_key_pressed(KEY_Q))
	var pv = player.vehicle
	var in_sunk: bool = pv != null and pv.has_meta("sink_t") and pv.global_position.y + 1.1 < world2.WATER_Y
	if (player.underwater or in_sunk) and not combat.dead:
		breath = maxf(0.0, breath - dt * (1.0 if str(player.outfit.get("style", "")) == "dive" else 4.2))      # ~24 s de fôlego (roupa de mergulho: ~100 s)
		if breath <= 0.0:
			hp -= dt * 14.0
			hud.flash = maxf(hud.flash, 0.15)
	else:
		breath = minf(100.0, breath + dt * 30.0)
	hud.breath = breath if (player.swimming and breath < 99.5) else -1.0
	_stamina_tick(dt)
	# sem ar: a tela escurece nas bordas e treme em espasmos (cada vez mais forte)
	var suf := 0.0
	if (player.underwater or in_sunk) and not combat.dead:
		suf = clampf((35.0 - breath) / 35.0, 0.0, 1.0)
	hud.suffocate = lerpf(hud.suffocate, suf, minf(1.0, dt * 3.0))
	var tt := Time.get_ticks_msec() / 1000.0
	var spasm: float = pow(maxf(0.0, sin(tt * 4.2)), 6.0)
	var sk: float = hud.suffocate * (0.012 + spasm * 0.05)
	cam.h_offset = sin(tt * 37.0) * sk
	cam.v_offset = cos(tt * 29.0) * sk
	# bebeu na boate: a câmera balança devagar
	if club_sys and club_sys.drunk > 0.0:
		var dk: float = minf(1.0, club_sys.drunk / 25.0) * 0.32
		cam.h_offset += sin(tt * 0.9) * dk
		cam.v_offset += sin(tt * 1.37) * dk * 0.45
	var uw: bool = cam.global_position.y < world2.WATER_Y - 0.05 and world2.is_water(cam.global_position.x, cam.global_position.z)
	if uw != _uw_fog:
		_uw_fog = uw
		_muffle(uw)
		world_env.fog_density = 0.055 if uw else base_fog
		world_env.fog_light_color = Color(0.05, 0.25, 0.32) if uw else world_env.fog_light_color
		# (Lote 55) debaixo d'água a névoa cobre também o céu (antes sobrava uma faixa clara no
		# horizonte entre a superfície e o fundo: a "camada do meio")
		world_env.fog_sky_affect = 1.0 if uw else [0.75, 0.45, 0.1][render_dist]
		world_env.fog_aerial_perspective = 0.0 if uw else (0.4 if int(ui.settings.get("quality", 1)) > 0 else 0.0)
		world_env.background_mode = Environment.BG_COLOR if uw else Environment.BG_SKY
		# (Lote 56c) sem sombra do sol debaixo d'água: no fundo inclinado ela virava listras
		# ("acne" da sombra); volta como estava ao sair
		if uw:
			_uw_shadow = sun.shadow_enabled
			sun.shadow_enabled = false
		else:
			sun.shadow_enabled = _uw_shadow
		if not uw:
			daynight.apply(0.0, true)
	if uw:
		# quanto mais fundo, mais escuro (superfície azul-esverdeada clara → fundo quase preto)
		var dep := clampf((world2.WATER_Y - cam.global_position.y) / 13.0, 0.0, 1.0)
		world_env.fog_light_color = Color(0.05, 0.22, 0.28).lerp(Color(0.005, 0.03, 0.05), dep)
		world_env.fog_density = lerpf(0.055, 0.09, dep)      # (Lote 56c) mar mais escuro: vê ~25–40 m
		world_env.background_color = world_env.fog_light_color * 0.24
	_shark_tick(dt)

var _shk_spl := 0.0
## tubarão no fim do mar: ataca o barco até destruir (ou pula nele e come o jogador); quem está nadando é mordido
## tubarões (Lote 24): mais lentos e cada mordida tira ~35 de vida (3 mordidas matam); podem vir
## vários (mar muito fundo: motor morre, o barco afunda e chega um cardume de tubarões)
var _uw_shadow := true
var sharks: Array = []         # {n, hp, cd, t, jump, from}
var deep_t := 0.0
func _shark_tick(dt: float) -> void:
	var pp: Vector3 = player.global_position
	var boat = player.vehicle if player.vehicle and player.vehicle.kind == "boat" else null
	var sd: float = world2.sea_dist(pp.x, pp.z) if world2.is_water(pp.x, pp.z) else -1.0
	var exposed: bool = (player.swimming or boat != null) and not combat.dead
	if exposed and sd > 280.0 and sharks.is_empty():
		_add_shark(pp + Vector3(45.0, 0, randf_range(-25, 25)))
		_msg("Cuidado: tubarão!", true)
	# mar muito fundo (>900 m) de barco ou aeronave baixa: o motor morre e o veículo afunda; os
	# tubarões chegam em bando (substitui o tubarão gigante com cena)
	var veh = player.vehicle
	var deep: bool = veh != null and sd > 900.0 and (veh.kind == "boat" or (veh.kind in ["plane", "heli"] and veh.global_position.y < 25.0)) and not combat.dead
	if deep:
		deep_t += dt
		veh.throttle = 0.0
		veh.engine_on = false
		if deep_t > 0.1 and deep_t - dt <= 0.1:
			_msg("O motor morreu... tem algo embaixo d'água", true)
			audio.play("whale", veh.global_position, 2.0)
		if deep_t > 4.0 and veh.has_method("_sink") and not veh.get("sinking"):
			veh._sink()       # afunda e o jogador vai para a água
		if deep_t > 2.0 and sharks.size() < 4 and fmod(deep_t, 2.5) < dt:
			var a := randf() * TAU
			_add_shark(pp + Vector3(cos(a), 0, sin(a)) * 40.0)
	else:
		deep_t = 0.0
	if not blood_spots.is_empty():
		_blood_water_tick(dt, pp)
	for sh in sharks.duplicate():
		if not is_instance_valid(sh.n):
			sharks.erase(sh)
			continue
		_one_shark(sh, dt, pp, boat)

## (Lote 55) sangue no mar: quem leva tiro/morre/é mordido na água deixa uma nuvem vermelha que
## boia, se espalha devagar, deriva e some em ~50 s; enquanto existe atrai tubarões para perto
var blood_spots: Array = []     # {n, mat, t, pos, k}
var _bw_mat_src: StandardMaterial3D = null
func blood_water(pos: Vector3, amount: float) -> void:
	if world2 == null or not world2.is_water(pos.x, pos.z) or pos.y > world2.WATER_Y + 1.6 or pos.y < world2.SEA_FLOOR - 1.0:
		return
	if world2.sea_dist(pos.x, pos.z) < 2.0:
		return
	var p2 := Vector3(pos.x, world2.WATER_Y + 0.03, pos.z)
	for b in blood_spots:
		if b.pos.distance_to(p2) < 3.5:
			b.k = minf(b.k + amount / 40.0, 2.2)
			b.t = minf(b.t, 6.0)
			return
	if blood_spots.size() >= 8:
		var old = blood_spots.pop_front()
		if is_instance_valid(old.n):
			old.n.queue_free()
	if _bw_mat_src == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.55, Color(1, 1, 1, 0.75))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		_bw_mat_src = StandardMaterial3D.new()
		_bw_mat_src.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bw_mat_src.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_bw_mat_src.albedo_texture = gt
		_bw_mat_src.albedo_color = Color(0.5, 0.02, 0.02, 0.7)
		_bw_mat_src.cull_mode = BaseMaterial3D.CULL_DISABLED
		_bw_mat_src.no_depth_test = false
	var mat: StandardMaterial3D = _bw_mat_src.duplicate()
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	mi.mesh = pm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation.y = randf() * TAU
	add_child(mi)
	mi.add_to_group("tmp")
	mi.global_position = p2
	mi.scale = Vector3.ONE * 0.8
	blood_spots.append({"n": mi, "mat": mat, "t": 0.0, "pos": p2, "k": clampf(amount / 30.0, 0.6, 1.6), "dr": Vector3(randf_range(-0.12, 0.12), 0, randf_range(-0.12, 0.12))})

func _blood_water_tick(dt: float, pp: Vector3) -> void:
	for b in blood_spots.duplicate():
		if not is_instance_valid(b.n):
			blood_spots.erase(b)
			continue
		b.t += dt
		var life := 50.0
		if b.t > life:
			b.n.queue_free()
			blood_spots.erase(b)
			continue
		b.pos += b.dr * dt
		b.n.global_position = b.pos
		var r: float = (1.0 + minf(b.t / 6.0, 1.0) * 5.0 + b.t * 0.06) * b.k
		b.n.scale = Vector3(r, 1, r)
		var a: float = 0.58 * clampf((life - b.t) / 18.0, 0.0, 1.0)
		b.mat.albedo_color.a = a
		# atrai tubarão: jogador na água (ou de barco) perto do sangue, mesmo perto da costa
		if b.t > 2.0 and sharks.size() < 3 and (player.swimming or (player.vehicle and player.vehicle.kind == "boat")) \
				and pp.distance_to(b.pos) < 90.0 and world2.sea_dist(b.pos.x, b.pos.z) > 25.0 and not combat.dead:
			if not b.has("sh"):
				b["sh"] = true
				var a2 := randf() * TAU
				_add_shark(b.pos + Vector3(cos(a2), 0, sin(a2)) * 55.0)
				_msg("O sangue atraiu um tubarão!", true)

func _add_shark(pos: Vector3) -> void:
	var n := _make_shark()
	var sy: float = world2.WATER_Y - 0.55
	if player.swimming and player.underwater:
		sy = clampf(player.global_position.y + 0.3, world2.floor_y(pos.x) + 0.6, sy)   # já nasce na altura do mergulhador
	n.global_position = Vector3(pos.x, sy, pos.z)
	sharks.append({"n": n, "hp": 280.0, "cd": 1.5, "t": randf() * 5.0, "jump": -1.0, "from": Vector3.ZERO, "spl": 0.0})
	shark = sharks[0].n

func _shark_bite(dmg: float) -> void:
	if ai_ignore:
		return
	var pp: Vector3 = player.global_position
	FX.blood_burst(self, pp + Vector3(0, 0.9, 0), Vector3.UP, 40)
	hud.flash = 0.35
	if not god:
		hp -= dmg
		if hp <= 0.0:
			combat.kill_now()

func _one_shark(sh: Dictionary, dt: float, pp: Vector3, boat) -> void:
	var n: Node3D = sh.n
	sh.t += dt
	sh.cd -= dt
	if sh.jump >= 0.0:
		# salto em cima do barco: arco sobre o jogador e mordida (não mata mais na hora)
		sh.jump += dt
		var k := clampf(sh.jump / 1.1, 0.0, 1.0)
		n.global_position = sh.from.lerp(pp, k) + Vector3(0, sin(k * PI) * 3.5, 0)
		n.rotation.x = lerpf(-0.6, 0.6, k)
		if k >= 1.0:
			sh.jump = -1.0
			n.rotation.x = 0.0
			sh.from = pp
			n.global_position = pp + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
			if not combat.dead:
				if player.vehicle:
					player.vehicle.take_damage(30.0)
				_shark_bite(35.0)
		return
	# nadadeira cortando a água
	sh.spl -= dt
	if sh.spl <= 0.0 and n.global_position.distance_to(cam.global_position) < 80.0:
		sh.spl = 0.4
		FX.splash(self, Vector3(n.global_position.x, world2.WATER_Y, n.global_position.z), 0.35)
	var target: Vector3 = boat.global_position if boat else pp
	var to: Vector3 = target - n.global_position
	# segue em 3D: mergulha atrás do jogador (antes ficava na superfície e mordia lá do alto)
	var dy: float = to.y
	to.y = 0
	var hunting: bool = (player.swimming or boat != null) and not combat.dead
	if not hunting:
		to = -to
		if n.global_position.distance_to(pp) > 120.0:
			n.queue_free()
			sharks.erase(sh)
			shark = sharks[0].n if not sharks.is_empty() else null
			return
	var d := to.length()
	var d3: float = Vector2(d, dy if not boat else 0.0).length()
	if hunting and d3 < (3.2 if boat else 1.7) and sh.cd <= 0.0:
		if boat:
			if randf() < 0.2:
				sh.jump = 0.0
				sh.from = n.global_position
				audio.play("splash", n.global_position, 4.0)
				return
			sh.cd = 2.6
			boat.take_damage(14.0)
			boat.model_root.rotation.z += randf_range(-0.2, 0.2)
			FX.splash(self, n.global_position + Vector3(0, 0.9, 0), 1.2)
			audio.play("crash", boat.global_position, 2.0)
			hud.flash = 0.2
		else:
			sh.cd = 1.8
			_shark_bite(35.0)
	var dir := to.normalized() if d > 0.01 else Vector3.FORWARD
	# (Lote 55) perto e esperando a próxima mordida: circula em volta (antes parava e ficava boiando)
	if hunting and d < 4.5 and sh.cd > 0.0:
		dir = dir.rotated(Vector3.UP, PI * 0.5 * (1.0 if int(sh.t) % 8 < 4 else -1.0))
	var spd: float = 5.6 if hunting else 2.5
	n.global_position += dir * spd * dt
	var want_y: float = world2.WATER_Y - 0.55
	# segue o mergulhador para baixo (qualquer profundidade abaixo da superfície, até o fundo)
	if hunting and not boat and (player.underwater or pp.y < world2.WATER_Y - 0.6):
		want_y = clampf(pp.y + 0.3, minf(world2.floor_y(n.global_position.x) + 0.6, world2.WATER_Y - 0.55), world2.WATER_Y - 0.55)
	n.global_position.y = move_toward(n.global_position.y, want_y, 4.5 * dt) + sin(sh.t * 3.0) * 0.02
	n.rotation.x = clampf(-(want_y - n.global_position.y) * 0.4, -0.6, 0.6)
	n.rotation.y = lerp_angle(n.rotation.y, atan2(dir.x, dir.z), dt * 2.4)

## arpão acertou um tubarão
func harpoon_shark(n: Node3D, dmg: float) -> void:
	for sh in sharks:
		if sh.n == n:
			sh.hp -= dmg
			sh.cd = maxf(sh.cd, 1.5)
			if sh.hp <= 0.0:
				sharks.erase(sh)
				shark = sharks[0].n if not sharks.is_empty() else null
				_kill_shark_node(n)
			return

## arpão matou o tubarão: sangue, ele boia de barriga para cima e some
func _kill_shark_node(sk: Node3D) -> void:
	FX.blood_burst(self, sk.global_position, Vector3.UP, 60)
	sk.rotation.z = PI
	audio.play("splash", sk.global_position, 2.0)
	_msg("Tubarão abatido!", true)
	var tw := create_tween()
	tw.tween_property(sk, "global_position:y", world2.WATER_Y - 0.3, 3.0)
	tw.tween_interval(6.0)
	tw.tween_callback(sk.queue_free)

func _make_shark() -> Node3D:
	var n := Node3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var CM := preload("res://scripts/carmodel.gd")
	CM._ell(st, Vector3(0, 0, 0), Vector3(0.9, 0.8, 3.6), Color(0.35, 0.38, 0.42))
	CM._ell(st, Vector3(0, -0.15, 0.2), Vector3(0.75, 0.5, 3.0), Color(0.85, 0.85, 0.85))
	CM._box(st, Vector3(0.08, 0.9, 0.7), Vector3(0, 0.75, 0.1), Color(0.3, 0.33, 0.37))
	CM._box(st, Vector3(0.08, 0.8, 0.5), Vector3(0, 0.1, -1.9), Color(0.3, 0.33, 0.37))
	CM._box(st, Vector3(1.6, 0.06, 0.5), Vector3(0, -0.2, 0.6), Color(0.3, 0.33, 0.37))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = CM.vc_mat()
	n.add_child(mi)
	add_child(n)
	return n

func _inputs() -> void:
	var map := {"move_f": [KEY_W, KEY_UP], "move_b": [KEY_S, KEY_DOWN], "move_l": [KEY_A, KEY_LEFT], "move_r": [KEY_D, KEY_RIGHT], "enter": [KEY_E, KEY_F], "jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "fire": [KEY_J, KEY_CTRL], "weapon": [KEY_Q, KEY_TAB], "shop": [KEY_B], "pause": [KEY_ESCAPE, KEY_P], "aim": [KEY_R], "camera": [KEY_V], "crouch": [KEY_C]}
	for a in map:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for k in map[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)

func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.2, 0.42, 0.78)
	sm.sky_horizon_color = Color(0.7, 0.78, 0.86)
	sm.ground_bottom_color = Color(0.18, 0.17, 0.16)
	sm.ground_horizon_color = Color(0.6, 0.64, 0.68)
	sm.sun_angle_max = 25.0
	sm.sun_curve = 0.08
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.ambient_light_sky_contribution = 0.45
	env.ambient_light_color = Color(0.56, 0.56, 0.58)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.75, 0.84)
	env.fog_density = base_fog
	env.fog_sky_affect = 0.2
	env.fog_aerial_perspective = 0.4
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	world_env = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 35, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.shadow_blur = 1.3
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)

## entrar/sair (com animação). Sair de carro rápido = se jogar para fora (ragdoll).
## o veículo está no mesmo andar e sem laje/parede no meio? (no térreo do hospital dava para
## entrar no helicóptero do heliponto ou num carro de outro andar)
func _reachable(c) -> bool:
	var pp: Vector3 = player.global_position
	var hs: Vector3 = c.body_size * 0.5
	var cb: float = c.global_position.y - hs.y          # base aproximada do veículo
	if pp.y < cb - 1.6 or pp.y > c.global_position.y + hs.y + 1.2:
		return false
	var q := PhysicsRayQueryParameters3D.create(pp + Vector3(0, 1.0, 0), c.global_position + Vector3(0, hs.y * 0.6 + 0.3, 0), 1)
	q.exclude = [player.get_rid(), c.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or not (hit.collider is StaticBody3D)

func _toggle_car() -> void:
	if vehanim.busy() or combat.dead or combat.down_t > 0.0 or interior != "":
		return
	if passenger_ride:
		missions.end_ride(false)       # desce do Uber no meio do caminho
		return
	if not bus_ride.is_empty():
		leave_bus()
		return
	# (Lote 38) 2º toque no botão de sair caía logo depois da animação e entrava de novo no carro
	# (motor e rádio "continuavam ligados"): depois de sair, entrar só 0,8 s depois
	if player.vehicle == null and (Time.get_ticks_msec() < _exit_lock_ms or Engine.get_process_frames() < _exit_lock_f):
		return
	var uc = missions.ride_car()
	if player.vehicle == null and uc != null and is_instance_valid(uc) and uc.global_position.distance_to(player.global_position) < 4.5:
		missions.board_ride()
		return
	if player.vehicle != null:
		var c = player.vehicle
		var spd: float = c.linear_velocity.length()
		var k: String = c.kind
		var air: bool = k in ["plane", "heli"] and c.global_position.y > 2.0
		if not air and k not in ["boat", "plane", "heli", "moto"] and spd > 6.0 and c.get("door_node") != null:
			c.throttle = 0.0
			c.brake_in = 0.0
			vehanim.start_jump(c)
			return
		if air or (k == "moto" and spd > 3.0) or (k not in ["boat", "plane", "heli", "moto"] and spd > 6.0):
			var vel: Vector3 = c.linear_velocity
			eject_player(Vector3.ZERO)
			if air and has_chute:
				# com paraquedas: sai caindo de pé e abre o paraquedas pelo botão
				player.velocity = vel * 0.5
			elif air:
				# pulou da aeronave: cai em ragdoll e o impacto no chão dá dano
				combat.knockdown(vel * 0.6 + Vector3(0, -2.0, 0), 3.0)
			else:
				combat.knockdown(vel * 0.7 + c.global_transform.basis.x * 3.0 + Vector3(0, 2.0, 0), 2.6)
			if k == "moto":
				c.fall_over()
			return
		c.throttle = 0
		c.brake_in = 1.0
		vehanim.start_exit(c)
		return
	var best = null
	var bd := 2.4
	var racing: bool = missions.active == "race"
	for c in cars:
		if not is_instance_valid(c) or c.get("dead") or police.is_unit_car(c):
			continue
		if racing and c != missions.job_car:
			continue          # no racha só o seu carro (nada de roubar adversário/trânsito)
		# distância até a caixa do veículo (ônibus é comprido)
		var lp: Vector3 = c.global_transform.affine_inverse() * player.global_position
		var hs: Vector3 = c.body_size * 0.5
		# altura também conta: no telhado do hospital o carro do túnel lá embaixo ficava "a 2 m"
		if not _reachable(c):
			continue
		var q := Vector3(clampf(lp.x, -hs.x, hs.x), 0, clampf(lp.z, -hs.z, hs.z))
		var d: float = Vector2(lp.x - q.x, lp.z - q.z).length()
		var lim := bd + (1.6 if c.kind == "boat" else 0.0)
		if d < lim:
			bd = d
			best = c
	if best == null:
		return
	# ônibus do trânsito: tocar = entra como passageiro; segurar o botão = rouba
	if best.kind == "bus" and traffic_sys.is_agent(best) and best.linear_velocity.length() < 3.0:
		_enter_hold = {"bus": best, "t": 0.0}
		return
	_steal(best)

## segurar ENTRAR perto do ônibus: rouba; soltar antes: carona
var _enter_hold := {}
func _enter_hold_tick(dt: float) -> void:
	if _enter_hold.is_empty():
		return
	var b = _enter_hold.bus
	if not is_instance_valid(b) or b.dead:
		_enter_hold = {}
		return
	if hud.enter_held or Input.is_action_pressed("enter"):
		_enter_hold.t += dt
		hud.hint.text = "Segure para ROUBAR o ônibus · solte para entrar como passageiro"
		if _enter_hold.t > 0.6:
			_enter_hold = {}
			_steal(b)
	else:
		_enter_hold = {}
		board_bus(b)

func _steal(best) -> void:
	best.throttle = 0.0
	best.brake_in = 1.0
	best.ai_target = null
	if best.get("npc_drv") != null:
		# piloto do barco/jet-ski/navio pula na água
		if is_instance_valid(best.npc_drv):
			FX.splash(self, best.npc_drv.global_position, 1.0)
			audio.play("splash", best.npc_drv.global_position)
			best.npc_drv.queue_free()
		best.npc_drv = null
	var info: Dictionary = traffic_sys.release(best)
	# Lote 55: carro parado com alguém sentado que não é do trânsito (evento, batida, missão):
	# o motorista também é puxado para fora (antes o jogador "roubava um carro vazio")
	if info.is_empty() and best.has_meta("drv_node") and best.get("police") != true:
		var dn = best.get_meta("drv_node")
		if dn != null and is_instance_valid(dn) and dn.is_visible_in_tree() and dn.get("sitting") == true:
			best.remove_meta("drv_node")
			info = {"drv": dn, "cols": best.get_meta("drv_cols", [Color(0.2, 0.35, 0.65), Color(0.12, 0.14, 0.2), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05)]), "dead": dn.get("slumped") == true}
	vehanim.start_enter(best, info)

## chamado pela animação quando o jogador chega à porta: ele passa a "estar" no veículo
# ---------------------------------------------------------------- carona de ônibus
## o jogador anda pelo corredor (coordenadas do modelo do ônibus), escolhe um banco e senta;
## sentado, a câmera vai para trás do ônibus. ENTRAR de novo desce pela porta (com o ônibus parado).
var bus_ride := {}
var bus_move := Vector2.ZERO
const BUS_FLOOR := 1.39
func board_bus(b) -> void:
	var hz: float = b.body_size.z * 0.5
	bus_ride = {"bus": b, "lp": Vector3(-0.75, BUS_FLOOR, hz - 1.4), "yaw": PI, "sit": -1}
	player.collision_layer = 0
	player.collision_mask = 0
	player.velocity = Vector3.ZERO
	player.set_physics_process(false)
	audio.play("door", b.global_position)
	cam_yaw = b.rotation.y + PI          # câmera atrás do jogador olhando para o fundo do ônibus
	_bus_place()

func bus_seats(b) -> Array:
	var hz: float = b.body_size.z * 0.5
	var out: Array = []
	for i in 8:
		var z := lerpf(hz - 2.6, -hz + 0.9, float(i) / 7.0)
		for s in [-1.0, 1.0]:
			out.append(Vector3(0.68 * s, BUS_FLOOR, z))
	return out

func _bus_place() -> void:
	var b = bus_ride.bus
	var mr: Node3D = b.model_root
	var lp: Vector3 = bus_ride.lp
	player.global_position = mr.global_transform * lp
	var fwd: Vector3 = mr.global_transform.basis * Vector3(sin(bus_ride.yaw), 0, cos(bus_ride.yaw))
	player.body.rotation.y = atan2(fwd.x, fwd.z)

func _bus_ride_tick(dt: float) -> void:
	if bus_ride.is_empty():
		return
	var b = bus_ride.bus
	if not is_instance_valid(b) or b.dead or combat.dead:
		leave_bus()
		return
	var hz: float = b.body_size.z * 0.5
	if bus_ride.sit < 0:
		# andar no corredor: direção relativa à câmera, presa dentro do ônibus
		# mesmo mapeamento do jogador a pé (frente = para longe da câmera), convertido para o ônibus
		var mv := bus_move
		var spd := 0.0
		if mv.length() > 0.1:
			var fw := Vector3(sin(cam_yaw + PI), 0, cos(cam_yaw + PI))
			var rw := Vector3(-fw.z, 0, fw.x)
			var dl: Vector3 = b.model_root.global_transform.basis.inverse() * (fw * mv.y + rw * mv.x)
			dl.y = 0.0
			var lp: Vector3 = bus_ride.lp + dl.normalized() * minf(1.0, mv.length()) * 1.4 * dt
			# corredor entre os bancos e a área da porta da frente
			if lp.z > hz - 2.2:
				lp.x = clampf(lp.x, -1.0, 0.35)
			else:
				lp.x = clampf(lp.x, -0.28, 0.28)
			lp.z = clampf(lp.z, -hz + 0.8, hz - 1.35)     # não chega no painel/para-brisa
			bus_ride.lp = lp
			bus_ride.yaw = atan2(dl.x, dl.z)
			spd = 1.4 * minf(1.0, mv.length())
		player.body.sitting = false
		_bus_place()
		player.body.animate(spd, dt)
	else:
		var st: Vector3 = bus_seats(b)[bus_ride.sit]
		bus_ride.lp = Vector3(st.x, st.y, st.z - 0.04)
		bus_ride.yaw = 0.0
		player.body.sitting = true
		_bus_place()
		player.body.position.y = 1.89 + 0.07 - 0.98 - BUS_FLOOR    # quadril (0,98) sobre o assento (topo 1,89)
		player.body.animate(0.0, dt)

## câmera no ônibus: em pé = perto do personagem, dentro do ônibus (sem vai-e-vem: posição direta);
## sentado = atrás do ônibus, como se estivesse dirigindo (girar com o dedo continua livre)
func _bus_cam() -> void:
	var b = bus_ride.bus
	var mr: Node3D = b.model_root
	if bus_ride.sit >= 0:
		var back := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
		var tgt: Vector3 = b.global_position + Vector3(0, 2.2, 0)
		cam.global_position = tgt + back * 15.0 + Vector3(0, 4.5 + cam_pitch * 6.0, 0)
		cam.look_at(tgt, Vector3.UP)
		return
	var head: Vector3 = mr.global_transform * (bus_ride.lp + Vector3(0, 1.6, 0))
	var dirw := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var dl: Vector3 = mr.global_transform.basis.inverse() * dirw
	var want: Vector3 = bus_ride.lp + Vector3(0, 1.95, 0) + dl * 1.6
	var hz: float = b.body_size.z * 0.5
	want.x = clampf(want.x, -1.05, 1.05)
	want.z = clampf(want.z, -hz + 0.4, hz - 0.7)
	want.y = clampf(want.y, BUS_FLOOR + 1.0, BUS_FLOOR + 1.9)
	cam.global_position = mr.global_transform * want
	cam.look_at(head, mr.global_transform.basis.y)

## banco livre mais perto (para o botão SENTAR)
func _bus_near_seat() -> int:
	if bus_ride.is_empty() or bus_ride.sit >= 0:
		return -1
	var seats := bus_seats(bus_ride.bus)
	var best := -1
	var bd := 1.0
	for i in seats.size():
		var d: float = Vector2(seats[i].x - bus_ride.lp.x, seats[i].z - bus_ride.lp.z).length()
		if d < bd:
			bd = d
			best = i
	return best

func leave_bus() -> void:
	var b = bus_ride.get("bus")
	bus_ride = {}
	player.body.sitting = false
	player.body.position.y = 0.0
	player.set_physics_process(true)
	player.collision_layer = 2
	player.collision_mask = 1
	if b != null and is_instance_valid(b):
		if b.linear_velocity.length() > 4.0:
			_msg("Espere o ônibus parar para descer", true)
			bus_ride = {"bus": b, "lp": Vector3(-0.75, BUS_FLOOR, b.body_size.z * 0.5 - 1.4), "yaw": PI, "sit": -1}
			player.collision_layer = 0
			player.collision_mask = 0
			player.set_physics_process(false)
			return
		var out: Vector3 = b.model_root.global_transform * Vector3(-b.body_size.x * 0.5 - 1.0, 0.0, b.body_size.z * 0.5 - 1.0)
		out.y = ground_at(out, [b.get_rid()]) + 0.1
		player.global_position = out
		audio.play("door", out)
	player.velocity = Vector3.ZERO

## Uber: o jogador vai no banco de trás; o motorista NPC dirige (sem controle do jogador)
var passenger_ride := false
func enter_as_passenger(car) -> void:
	player.ride = null
	player.vehicle = car
	player.visible = false
	player.collision_layer = 0
	player.collision_mask = 0
	player.velocity = Vector3.ZERO
	passenger_ride = true
	seated = player.make_body()
	seated.sitting = true
	seated.scale = Vector3.ONE * 0.85
	var sp := seat_pos(car)
	seated.position = Vector3(-absf(sp.x), sp.y, sp.z)   # banco do carona (atrás caía no porta-malas em hatch/esportivo)
	car.add_child(seated)
	seated.animate(0, 0)

func leave_passenger() -> void:
	var c = player.vehicle
	passenger_ride = false
	if c != null and is_instance_valid(c):
		finish_exit(c, c.global_transform * Vector3(-c.body_size.x * 0.5 - 0.8, 0.3, 0.0))

## agachar / levantar (botão AGACHAR, tecla C): anda devagar e abaixado
func _toggle_crouch() -> void:
	if player.vehicle != null or player.swimming or combat.dead or combat.down_t > 0.0:
		return
	player.crouch = not player.crouch

func finish_enter(best) -> Node3D:
	player.crouch = false
	player.ride = null
	if player.chute:
		player.close_chute()
	if best.get("kind") in ["plane", "heli"] and not has_chute and not best.has_meta("chute_taken"):
		has_chute = true        # toda aeronave tem um paraquedas a bordo (um por aeronave)
		best.set_meta("chute_taken", true)
		_msg("Paraquedas a bordo: pule e toque PARAQUEDAS", true)
	if best.get("down") == true and best.has_method("stand_up"):
		best.stand_up()
	# Lote 46: carona da viatura desce (e parte para cima) quando o jogador entra
	if best.has_meta("pas_node"):
		var pn = best.get_meta("pas_node")
		if is_instance_valid(pn) and pn.slumped:
			pn.queue_free()
			best.remove_meta("pas_node")
		else:
			police.partner_out(best, not (jobs and jobs.cop_ok(best)))
	player.vehicle = best
	player.visible = false
	player.collision_layer = 0
	player.collision_mask = 0
	player.velocity = Vector3.ZERO
	best.ai_target = null
	best.driver = player
	# roubo: tráfego, ônibus e viaturas
	if best.police and not best.has_meta("incident") and not (jobs and jobs.cop_ok(best)):
		police.cop_attacked(best.global_position)       # roubar viatura/moto da polícia = +2 estrelas
	# (Lote 38) viatura da polícia: colete a 100% e uma arma do porta-armas (pistola, escopeta ou
	# sniper, sorteada) — uma vez por viatura
	if best.police and not best.has_meta("military") and best.get("kind") != "tank" and not best.has_meta("kit_taken"):
		best.set_meta("kit_taken", true)
		armor = 100.0
		var gw: String = ["pistol", "shotgun", "sniper"][rng.randi() % 3]
		var first: bool = not combat.owned.get(gw, false)
		combat.owned[gw] = true
		var got: int = combat.add_ammo(gw, {"pistol": 36, "shotgun": 16, "sniper": 10}[gw])
		var gname: String = {"pistol": "Pistola", "shotgun": "Escopeta", "sniper": "Sniper"}[gw]
		_msg("Viatura: colete 100%% e %s%s (+%d balas)" % [gname, " nova" if first else "", got], true)
		audio.play("reload", null, -6.0)
	if best.has_meta("military") and not best.get_meta("stolen", false):
		best.set_meta("stolen", true)
		if armybase:
			armybase.army_alert("VEÍCULO ROUBADO")      # roubar qualquer coisa da base = 5 estrelas
		else:
			wanted = maxi(wanted, 3)
			police.on_crime()
		if best.kind in ["plane", "heli"]:
			_msg("Aeronave militar roubada! Metralhadora: ATIRAR · Mísseis: botão do foguete")
		elif best.kind == "tank":
			_msg("Tanque roubado! Canhão: botão do foguete · Metralhadora: ATIRAR · a torre segue a câmera", true)
	seated = player.make_body()
	seated.sitting = true
	seated.scale = Vector3.ONE * 0.85
	seated.position = seat_pos(best)
	seated.moto_pose = best.kind == "moto"
	if best.lean:
		best.lean.add_child(seated)
	elif not (best is VehicleBody3D) and best.get("model_root") != null:
		best.model_root.add_child(seated)       # barco/avião/heli: inclina junto com o modelo
	else:
		best.add_child(seated)
	seated.animate(0, 0)
	if combat.weapon != "fist":
		seated.give_gun(preload("res://scripts/weapons.gd").gun_mesh(combat.weapon))
	return seated

## posição dos pés do boneco sentado (escala 0,85) para o quadril ficar no banco
func seat_pos(c) -> Vector3:
	var s: Vector3 = c.seat
	if c.kind == "moto":
		return Vector3(0, 0.84 - 0.98 * 0.85 + 0.04, -0.22)
	return Vector3(s.x, s.y + 0.07 - 0.98 * 0.85, s.z)

## altura do chão (rua, calçada, morro) num ponto — para pôr quem sai do carro em pé no chão
func ground_at(p: Vector3, exclude := [], up := 2.5) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, up, 0), p + Vector3(0, -60.0, 0), 1)
	q.exclude = exclude
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty():
		return maxf(0.0, city.hill_h(p.x, p.z) if city.has_method("hill_h") else 0.0)
	return r.position.y

## motorista/piloto NPC visível em qualquer veículo (carro, moto, ônibus, caminhão, barco, avião, heli)
func seat_npc(c) -> Node3D:
	if c.get("model_root") == null or c is VehicleBody3D:
		traffic_sys._driver({"car": c})
		return c.get_meta("drv_node")
	var h := Humanoid.new()
	var pol: bool = c.get("police") == true
	h.build(Color(0.12, 0.2, 0.42) if pol else Color(0.85, 0.75, 0.3), Color(0.1, 0.1, 0.16), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05), {"hat": 1, "hat_c": Color(0.08, 0.1, 0.22)} if pol else {})
	h.sitting = true
	h.scale = Vector3.ONE * 0.85
	h.position = seat_pos(c)
	c.model_root.add_child(h)
	h.animate(0, 0)
	h.set_far(45.0)
	c.set_meta("drv_node", h)
	return h

func anim_done() -> void:
	if player.vehicle:
		player.vehicle.brake_in = 0
	cam_idle = 2.0

func _spawn_fleeing(c) -> void:
	var p := Ped.new()
	add_child(p)
	var loop: Array = city.walk_loops[0]
	for l in city.walk_loops:
		if l[0].distance_to(c.global_position) < loop[0].distance_to(c.global_position):
			loop = l
	p.setup(loop, 0, rng)
	p.position = c.door_world() + c.global_transform.basis.x * 0.8
	p.position.y = ground_at(p.position, [c.get_rid()])
	p.died.connect(_on_ped_died)
	p.scare()
	p.flee = 10.0
	peds.append(p)
	audio.play("scream", p.position, -6.0)

## dinheiro do morto cai onde o CORPO parou (antes ficava no telhado se ele despencasse do prédio)
func _drop_cash_later(p) -> void:
	var pos: Vector3 = p.global_position
	for i in 45:
		await get_tree().create_timer(0.15).timeout
		if not is_instance_valid(p) or not is_instance_valid(p.body) or p.body.parts.is_empty() or not is_instance_valid(p.body.parts[0]):
			break
		var h: RigidBody3D = p.body.parts[0]
		pos = h.global_position
		if i > 3 and h.linear_velocity.length() < 0.7:
			break
	pos.y = ground_at(pos, [], 0.4)
	combat.drop_cash(pos)

## carro capotado: quem está dentro sai (o NPC liga pedindo o guincho) e o guincho vem levar o carro
func _on_flipped(c) -> void:
	if not is_instance_valid(c) or c.dead or c.kind == "moto":
		return
	if missions.active == "race" and (c == player.vehicle or missions.racers.any(func(r): return r.car == c)):
		c._flip_sent = false      # no racha quem cuida é o "último ponto"/o próprio racha
		return
	if c == player.vehicle:
		# Lote 45: sai pelo lado livre (porta do passageiro / para-brisa), com animação
		vehanim.cancel()
		if seated != null and is_instance_valid(seated):
			vehanim.start_exit(c)
		else:
			finish_exit(c, c.global_position + Vector3(0, 0.4, 0) + c.global_transform.basis.x * (c.body_size.x * 0.5 + 1.0))
	elif traffic_sys.is_agent(c):
		combat._driver_out(c)
		var q = peds[-1] if peds.size() > 0 else null
		if q != null and is_instance_valid(q) and q.mode == "handsup":
			q.mode = ""
			q.body.arm_pose = "phone"      # liga reclamando
			q.flee = 0.0
			get_tree().create_timer(7.0).timeout.connect(func(): if is_instance_valid(q) and q.body and q.body.arm_pose == "phone": q.body.arm_pose = "")
	c.set_meta("flipped", true)       # (sem guincho, Lote 24) some sozinho fora da vista, como as carcaças

## ponto do convés (em pé) de um barco, em coordenadas do mundo
func boat_deck(c) -> Vector3:
	var lp := Vector3(0.0, 0.0, -c.body_size.z * 0.28)
	var top: Vector3 = c.global_transform * (lp + Vector3(0, 4.0, 0))
	var q := PhysicsRayQueryParameters3D.create(top, top + Vector3(0, -8.0, 0), 1)
	q.exclude = [player.get_rid()]
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	if not r.is_empty() and r.collider == c:
		return r.position + Vector3(0, 0.05, 0)
	return c.global_transform * (lp + Vector3(0, c.body_size.y * 0.55, 0))

## nadando colado num barco: PULAR sobe a bordo (em pé, sem roubar)
func climb_boat() -> bool:
	for c in cars:
		if not is_instance_valid(c) or c.get("kind") != "boat" or c.get("dead") or c.get("subkind") == "ship":
			continue
		var lp: Vector3 = c.global_transform.affine_inverse() * player.global_position
		var hs: Vector3 = c.body_size * 0.5
		# altura também conta: no telhado do hospital o carro do túnel lá embaixo ficava "a 2 m"
		if not _reachable(c):
			continue
		var q := Vector3(clampf(lp.x, -hs.x, hs.x), 0, clampf(lp.z, -hs.z, hs.z))
		if Vector2(lp.x - q.x, lp.z - q.z).length() < 2.4:
			player.start_ride(c, boat_deck(c))
			player.swimming = false
			audio.play("stroke", player.global_position, 0.0)
			return true
	return false

## máscara: põe/tira. Tirar a máscara longe da vista da polícia = eles perdem quem procuravam
var masked := false
var has_chute := false
## altura do jogador acima do chão ou da água (para o paraquedas)
func height_above_ground() -> float:
	var p: Vector3 = player.global_position
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.2, 0), p + Vector3(0, -400.0, 0), 1)
	q.exclude = [player.get_rid()]
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	var h: float = p.y - (r.position.y if not r.is_empty() else -12.0)
	if world2.is_water(p.x, p.z):
		h = minf(h, p.y - world2.WATER_Y)
	return h
func toggle_mask() -> void:
	if int(player.outfit.get("mask", 0)) <= 0 or player.vehicle != null:
		return
	var was: bool = bool(player.outfit.get("mask_on", true))
	player.outfit.mask_on = not was
	player.rebuild_body()
	combat._equip()
	audio.play("cloth" if audio.sounds.has("cloth") else "click", null, -4.0)
	if was and wanted > 0 and wanted < 5 and not police.seen:
		police.knows = false
		police.search_pos = police.last_known
		_msg("Sem a máscara ninguém te reconhece... por enquanto", true)

## moto deitada (tombou numa curva, batida leve, empurrão) com o jogador em cima: ele cai em ragdoll
var _tip_t := 0.0
func _moto_tip_tick(dt: float) -> void:
	var c = player.vehicle
	if c == null or c.get("kind") != "moto" or vehanim.busy() or combat.dead:
		_tip_t = 0.0
		return
	# só quando a moto está de fato deitada no chão (quase de lado e devagar) — a inclinação
	# da curva não conta (antes caía a cada curva)
	var upy: float = c.global_transform.basis.y.y
	if (upy < 0.25 and c.linear_velocity.length() < 4.0) or c.get("down") == true:
		_tip_t += dt
		if _tip_t > 0.5:
			_tip_t = 0.0
			if shot_view != "": print("TIP up=", snappedf(upy, 0.02), " down=", c.get("down"))
			var v: Vector3 = c.linear_velocity
			eject_player(Vector3.ZERO)
			combat.knockdown(v * 0.7 + c.global_transform.basis.y * 2.0 + Vector3(0, 2.0, 0), 2.6)
			c.fall_over()
	else:
		_tip_t = 0.0

## veículos que o jogador dirigiu e largou: ficam marcados no minimapa (os 4 mais recentes)
var used_cars: Array = []
var _exit_lock_ms := 0
var _exit_lock_f := 0
func finish_exit(c, pos: Vector3) -> void:
	_exit_lock_ms = Time.get_ticks_msec() + 800
	_exit_lock_f = Engine.get_process_frames() + 24
	c.throttle = 0
	c.brake_in = 1.0
	c.driver = null
	if "unlocked" in c:
		c.unlocked = true      # já foi seu: na próxima vez só abre a porta (sem quebrar vidro/mixa)
	if "siren_on" in c and c.get("police") == true:
		c.siren_on = false
	if not c.has_meta("job") and not c.has_meta("uber"):
		used_cars.erase(c)
		used_cars.push_front(c)
		if used_cars.size() > 4:
			used_cars.resize(4)
	player.vehicle = null
	player.visible = true
	player.collision_layer = 2
	player.collision_mask = 1
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.global_position = pos + Vector3(0, 0.3, 0)
	player.velocity = Vector3.ZERO
	player.body.rotation.y = c.rotation.y
	if seated:
		seated.queue_free()
		seated = null
	combat._equip()
	_garage_store(c)
	if c is VehicleBody3D and c.linear_velocity.length() > 3.0:
		loose_car = c
		loose_t = 8.0

## Lote 28: sair do carro numa vaga livre de um imóvel comprado = carro guardado (vira seu)
func _garage_store(c) -> void:
	if estate == null or not (c is VehicleBody3D) or c == my_car or c.dead or c.get("police") == true or c.has_meta("job") or c.has_meta("uber") or c.has_meta("robber"):
		return
	var sl: Array = estate.slot_near(c.global_position)
	if sl.is_empty():
		return
	for k in owned_cars.size():
		if owned_cars[k].get("g", "") == sl[0] and int(owned_cars[k].get("s", -1)) == sl[1] and (not c.has_meta("oi") or int(c.get_meta("oi")) != k):
			_msg("Essa vaga já tem um carro guardado", true)
			return
	var kd: String = c.get("variant") if c.get("variant") else c.kind
	if not c.has_meta("oi"):
		owned_cars.append({"kind": kd, "color": c.get_meta("paint0", c.paint_c.to_html()), "mods": c.mods.duplicate()})
		c.set_meta("owned", true)
		c.set_meta("oi", owned_cars.size() - 1)
		c.unlocked = true
	var i: int = c.get_meta("oi")
	if i < owned_cars.size():
		owned_cars[i]["g"] = sl[0]
		owned_cars[i]["s"] = sl[1]
	traffic_sys.release(c)
	_msg("Carro guardado na garagem: %s" % city.estates[sl[0]].name, true)
	ui.save_game()

## sai na hora (sem animação): batida de moto, morte, derrubada, missão
func eject_player(_impulse: Vector3) -> void:
	vehanim.cancel()
	if player.vehicle != null:
		var c = player.vehicle
		finish_exit(c, c.global_position + Vector3(0, 0.6 if c.kind != "plane" else 2.5, 0) + c.global_transform.basis.x * (0.0 if c.kind in ["moto"] else c.body_size.x * 0.5 + 0.6))

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("enter"): _toggle_car()
	if e.is_action_pressed("jump"): player.vehicle.hop() if player.vehicle and player.vehicle.get("variant") == "bike" else player.jump()
	if e.is_action_pressed("camera"):
		cycle_cam()
	if e.is_action_pressed("fire"):
		combat.fire_held = true
		combat.pending_shot = 0.4
	if e.is_action_released("fire"): combat.fire_held = false
	if e.is_action_pressed("weapon"): combat.cycle()
	if e.is_action_pressed("shop"): _shop_action()
	if e.is_action_pressed("pause"): ui.show_pause()
	if e.is_action_pressed("aim"): hud.aim = not hud.aim
	if e.is_action_pressed("crouch"): _toggle_crouch()

var _tp: Dictionary = {}       # perfil: grupo -> [nós]
var _tp_acc: Dictionary = {}   # grupo -> [usec, chamadas]
func _tp_run(phys: bool, dt: float) -> void:
	for g in (_tp_order if not _tp_order.is_empty() else _tp.keys()):
		if not _tp.has(g):
			continue
		var t0 := Time.get_ticks_usec()
		for n in _tp[g]:
			if not is_instance_valid(n):
				continue
			if n.has_meta("tpp"):
				# perfil do celular (Lote 48): o nó teve o processamento desligado e é chamado aqui, cronometrado
				if not n.is_inside_tree() or not n.can_process():
					continue
				var b: int = n.get_meta("tpp")
				if phys:
					if b & 2 and not n.is_physics_processing(): n._physics_process(dt)
				elif b & 1 and not n.is_processing(): n._process(dt)
			elif n.process_mode == Node.PROCESS_MODE_DISABLED and n.has_meta("tp"):
				if phys and n.has_method("_physics_process"): n._physics_process(dt)
				elif not phys and n.has_method("_process"): n._process(dt)
		var e: Array = _tp_acc.get(g, [0, 0])
		e[0] += Time.get_ticks_usec() - t0
		if phys: e[1] += 1
		_tp_acc[g] = e

var _tp_in := false
## ---------- (Lote 48) PERFIL DE CPU NO CELULAR: Pausa → CÓDIGOS → "Perfil de CPU" ----------
## 1 = LEVE: só cronometra o main (MAIN_phys/MAIN_proc e os trechos P_*/M_*), sem mexer em nenhum outro nó.
## 2 = POR SCRIPT: além disso desliga o _process/_physics_process de cada nó com script e chama todos daqui,
##     cronometrando por arquivo (.gd). Os nós são recoletados a cada 4 s (essa recoleta custa alguns ms).
## O quadro aparece no canto esquerdo e é refeito a cada 1 s (média em ms por quadro).
var prof_mode := 0
var _tp_order: Array = []
var _pf_steps := 0
var _pf_frames := 0
var _pf_last := 0
var _pf_win := 0
var _pf_worst := 0
var _pf_scan_us := 0
var _pf_scan_at := 0
var _pf_layer: CanvasLayer = null
var _pf_lbl: Label = null

func set_prof(m: int) -> void:
	_prof_release()
	prof_mode = m
	_tp_acc.clear()
	_pf_steps = 0
	_pf_frames = 0
	_pf_worst = 0
	_pf_last = 0
	_pf_win = Time.get_ticks_usec()
	_pf_scan_at = 0
	if m == 0:
		if _pf_layer:
			_pf_layer.visible = false
		return
	if _pf_layer == null:
		_pf_layer = CanvasLayer.new()
		_pf_layer.layer = 60
		add_child(_pf_layer)
		var bg := ColorRect.new()
		bg.color = Color(0, 0, 0, 0.55)
		bg.position = Vector2(8, 250)
		bg.size = Vector2(600, 440)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pf_layer.add_child(bg)
		_pf_lbl = Label.new()
		_pf_lbl.position = Vector2(16, 254)
		_pf_lbl.size = Vector2(590, 430)
		_pf_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ls := LabelSettings.new()
		ls.font_size = 15
		ls.outline_size = 3
		ls.outline_color = Color(0, 0, 0)
		ls.line_spacing = -2
		_pf_lbl.label_settings = ls
		_pf_layer.add_child(_pf_lbl)
	_pf_layer.visible = true
	_pf_lbl.text = "PERFIL DE CPU: medindo..."

## devolve aos nós o processamento original (sai do modo POR SCRIPT)
func _prof_release() -> void:
	if shot_view == "tprof":
		return
	for g in _tp:
		for n in _tp[g]:
			if is_instance_valid(n) and n.has_meta("tpp"):
				var b: int = n.get_meta("tpp")
				n.remove_meta("tpp")
				if b & 1: n.set_process(true)
				if b & 2: n.set_physics_process(true)
	_tp.clear()
	_tp_order.clear()

func _prof_scan() -> void:
	var t0 := Time.get_ticks_usec()
	_prof_release()
	var prio := {}
	for n in find_children("*", "", true, false):
		if n == self or n == player or n.get_script() == null:
			continue
		if n.process_mode == Node.PROCESS_MODE_ALWAYS or n.process_mode == Node.PROCESS_MODE_WHEN_PAUSED or not n.can_process():
			continue
		var b := 0
		if n.has_method("_process") and n.is_processing(): b |= 1
		if n.has_method("_physics_process") and n.is_physics_processing(): b |= 2
		if b == 0:
			continue
		var g: String = n.get_script().resource_path.get_file()
		if n == player.body or (n is Humanoid and n.get_parent() == player):
			g = "player_body"
		if not _tp.has(g):
			_tp[g] = []
			prio[g] = n.process_priority
		prio[g] = mini(prio[g], n.process_priority)
		_tp[g].append(n)
		n.set_meta("tpp", b)
		if b & 1: n.set_process(false)
		if b & 2: n.set_physics_process(false)
	_tp_order = _tp.keys()
	_tp_order.sort_custom(func(a, c): return prio[a] < prio[c])
	_pf_scan_us = Time.get_ticks_usec() - t0

## chamado 1× por quadro (fora do trecho cronometrado): conta o quadro e redesenha o quadro de 1 em 1 s
func _prof_tick() -> void:
	var now := Time.get_ticks_usec()
	if _pf_last > 0:
		_pf_worst = maxi(_pf_worst, now - _pf_last)
	_pf_last = now
	_pf_frames += 1
	if prof_mode == 2 and (_pf_scan_at == 0 or now - _pf_scan_at > 4000000):
		_prof_scan()
		_pf_scan_at = Time.get_ticks_usec()
		_pf_last = _pf_scan_at       # a recoleta não conta como quadro lento
	if now - _pf_win < 1000000 or _pf_frames < 2:
		return
	var secs: float = (now - _pf_win) / 1000000.0
	var fr: float = float(_pf_frames)
	var ms := func(k: String) -> float: return float(_tp_acc.get(k, [0, 0])[0]) / 1000.0 / fr
	var lines: Array = []
	lines.append("PERFIL DE CPU  %s  (ms por quadro, média de %.1f s)" % ["LEVE" if prof_mode == 1 else "POR SCRIPT", secs])
	lines.append("FPS %.0f · pior quadro %.0f ms · física %.2f passos/quadro · %d nós" % [fr / secs, _pf_worst / 1000.0, _pf_steps / fr, get_tree().get_node_count()])
	lines.append("MAIN_phys %.2f · MAIN_proc %.2f" % [ms.call("MAIN_phys"), ms.call("MAIN_proc")])
	if fps_text != "":
		lines.append(fps_text.replace("\n", " · "))
	var ks: Array = _tp_acc.keys().filter(func(k): return k != "MAIN_phys" and k != "MAIN_proc")
	ks.sort_custom(func(a, c): return _tp_acc[a][0] > _tp_acc[c][0])
	var shown := 0
	for k in ks:
		var v: float = ms.call(k)
		if v < 0.02 or shown >= 18:
			break
		var nn: String = k
		if _tp.has(k):
			nn = "%s (%d)" % [k, _tp[k].size()]
		lines.append("%6.2f  %s" % [v, nn])
		shown += 1
	if prof_mode == 2:
		lines.append("recoleta dos nós: %.1f ms a cada 4 s" % (_pf_scan_us / 1000.0))
	_pf_lbl.text = "\n".join(lines)
	if shot != "":
		print("PFUI ", _pf_lbl.text.replace("\n", " | "))
	_tp_acc.clear()
	_pf_steps = 0
	_pf_frames = 0
	_pf_worst = 0
	_pf_win = now

var _tsl := 0
func _ts(n: String) -> void:
	var now := Time.get_ticks_usec()
	if n != "a_start":
		var e: Array = _tp_acc.get("P_" + n, [0, 0])
		e[0] += now - _tsl
		_tp_acc["P_" + n] = e
	_tsl = now
func _physics_process(dt: float) -> void:
	if (prof_mode > 0 or not _tp.is_empty()) and not _tp_in:
		_pf_steps += 1
		_tp_run(true, dt)
		if true:
			_tp_in = true
			var t1 := Time.get_ticks_usec()
			_physics_process(dt)
			var e1: Array = _tp_acc.get("MAIN_phys", [0, 0])
			e1[0] += Time.get_ticks_usec() - t1
			_tp_acc["MAIN_phys"] = e1
			_tp_in = false
			return
	var _tpp0 := Time.get_ticks_usec()
	_phys_main(dt)
	if _pk_on:
		var tot := Time.get_ticks_usec() - _tpp0 - _pk_pg
		_pk_add("main_phys", maxi(tot, 0))
	_pk_pg = 0

var _pk_pg := 0          # polícia + gangues deste passo (descontado do main_phys)
func _phys_main(dt: float) -> void:
	var _tpp0 := Time.get_ticks_usec()
	var k := Vector2(Input.get_axis("move_l", "move_r"), Input.get_axis("move_b", "move_f"))
	var stick: Vector2 = hud.joy
	if phone and phone.is_open():
		stick = phone.joy          # celular aberto (câmera ou apps): dá para continuar andando
	var mv := Vector2(stick.x, -stick.y) if stick.length() > 0.05 else k
	vehanim.tick(dt)
	if frames % 2 == 0:
		_route_traffic_tick()
	if vehanim.busy() or combat.down_t > 0.0 or (places and places.busy()):
		player.move_input = Vector2.ZERO
	elif not bus_ride.is_empty():
		bus_move = Vector2(mv.x, mv.y)
		player.move_input = Vector2.ZERO
	elif player.vehicle == null:
		player.move_input = Vector2(mv.x, mv.y)
		player.cam_yaw = cam_yaw + PI
		player.sprint = (hud.sprint or Input.is_action_pressed("sprint")) and (player.swimming or not _stam_out)
	elif passenger_ride:
		pass       # passageiro do Uber: quem dirige é o motorista
	elif combat.dead:
		# Lote 45: morreu dirigindo: o corpo fica caído no banco e o veículo segue desgovernado até parar
		var dc = player.vehicle
		dc.throttle = 0.0
		dc.brake_in = clampf(combat.dead_t * 0.25, 0.0, 1.0)
		dc.steer_in = move_toward(dc.steer_in, 0.0, dt)
		dc.handbrake = false
	elif not shot_view in ["race", "airramp", "drive", "motoride", "planefly", "helifly", "jetfly", "attackheli", "wheelie", "crashreact", "bridgedrive", "viaductdrive", "tundrive", "runover", "prof2", "abprof", "tprof", "hillwalk", "tuning", "boatride", "busride", "motocrash", "props", "minis", "duty"] and not (autobench and autobench.drive_on):
		var c = player.vehicle
		var g := 1.0 if hud.gas else 0.0
		var b := 1.0 if hud.brk else 0.0
		if stick.length() < 0.05:
			g = maxf(g, maxf(0.0, k.y))
			b = maxf(b, maxf(0.0, -k.y))
		c.throttle = g - b
		c.brake_in = 0.0          # quem dirige é o jogador (nada de freio "preso" de outra cena)
		if hud.hbrk:              # botão FREIO: só freia (não engata ré)
			c.throttle = 0.0
			c.brake_in = 1.0
		c.steer_in = -mv.x
		c.handbrake = Input.is_action_pressed("jump")
		if "stick" in c:
			c.stick = mv
		if "wheelie_key" in c:
			c.wheelie_key = Input.is_action_pressed("sprint")
	if player.vehicle:
		player.global_position = player.vehicle.global_position
	if hud.fire_tap:
		hud.fire_tap = false
		combat.pending_shot = 0.4
	if hud.fire:
		combat.fire_held = true
	elif not Input.is_action_pressed("fire"):
		combat.fire_held = false
	combat.missile_held = hud.missile or Input.is_key_pressed(KEY_G)
	hud.armed = player.vehicle != null and player.vehicle.get("armed") == true
	var _t0 := Time.get_ticks_usec()
	_crimes(dt)
	_tune_tick(dt)
	_safe_door_tick(dt)
	var _t1 := Time.get_ticks_usec()
	_props_tick()
	var _t2 := Time.get_ticks_usec()
	_car_vs_player()
	var _t3 := Time.get_ticks_usec()
	police.tick(dt)
	var _t4 := Time.get_ticks_usec()
	gangs.tick(dt)
	var _t5 := Time.get_ticks_usec()
	_zones_hud()
	missions.tick(dt)
	var _t6 := Time.get_ticks_usec()
	_water_tick(dt)
	var _t7 := Time.get_ticks_usec()
	if _pk_on:
		_pk_add("policia", _t4 - _t3)
		_pk_add("gangues", _t5 - _t4)
		_pk_pg += (_t4 - _t3) + (_t5 - _t4)
	if _spk_on and _t7 - _tpp0 > 25000:
		print("SPKP ", frames, " ", [["crimes+door", _t1 - _t0], ["props", _t2 - _t1], ["car_vs_player", _t3 - _t2], ["police", _t4 - _t3], ["gangs", _t5 - _t4], ["zones+missions", _t6 - _t5], ["water", _t7 - _t6], ["pre", _t0 - _tpp0]])
	if _tp_in:
		for kv in [["crimes+door", _t1 - _t0], ["props", _t2 - _t1], ["car_vs_player", _t3 - _t2], ["police", _t4 - _t3], ["gangs", _t5 - _t4], ["zones+missions", _t6 - _t5], ["water", _t7 - _t6], ["pre", _t0 - _tpp0]]:
			var e2: Array = _tp_acc.get("M_" + kv[0], [0, 0])
			e2[0] += kv[1]
			_tp_acc["M_" + kv[0]] = e2
	if shot_view == "physprof2":
		var pr: Dictionary = get_meta("pp", {})
		for kv in [["crimes+door", _t1 - _t0], ["props", _t2 - _t1], ["car_vs_player", _t3 - _t2], ["police", _t4 - _t3], ["gangs", _t5 - _t4], ["zones+missions", _t6 - _t5], ["water", _t7 - _t6]]:
			pr[kv[0]] = pr.get(kv[0], 0) + kv[1]
		pr["n"] = pr.get("n", 0) + 1
		set_meta("pp", pr)

func _count_phys() -> Dictionary:
	var d := {}
	for n in get_tree().root.find_children("*", "", true, false):
		if n.is_physics_processing() and n.can_process():
			var k: String = str(n.get_script().resource_path.get_file()) if n.get_script() else n.get_class()
			d[k] = d.get(k, 0) + 1
	return d

## carros batendo em postes (fáceis) e árvores (precisam de mais velocidade)
# ---------------------------------------------------------------- oficina tuning: o carro entra sozinho (câmera de cinema)
const TUNING := preload("res://scripts/tuning.gd")
var tune := {}
func start_tuning() -> void:
	var c = player.vehicle
	var sh: Dictionary = tune_shop if not tune_shop.is_empty() else shop_of("tuning")
	if c == null or sh.is_empty() or not tune.is_empty():
		return
	var y: float = c.global_position.y
	var center: Vector3 = sh.center
	center.y = y + 0.22       # em cima do elevador
	var door: Vector3 = sh.pos
	door.y = y
	var out := door - center
	out.y = 0.0
	out = out.normalized()
	c.throttle = 0.0
	c.brake_in = 0.0
	# sem "freeze": congelado, a física não reposiciona as rodas e elas ficavam para fora da oficina.
	# Integrador próprio = sem gravidade/forças; a posição é ditada por _tune_tick a cada passo.
	c.freeze = false
	c.custom_integrator = true
	var pts := [c.global_position, door + out * 5.0, door, center]
	var lens := []
	var total := 0.0
	for i in 3:
		var l: float = pts[i].distance_to(pts[i + 1])
		lens.append(l)
		total += l
	tune = {"car": c, "t": 0.0, "pts": pts, "lens": lens, "total": total, "dur": clampf(total / 7.0, 2.6, 5.5), "out": out, "center": center, "yaw": c.rotation.y, "ang": atan2(out.x, out.z) + 0.9, "menu": false}
	cine_cam = true
	hud.input_block = true
	ui.letterbox(true, "OFICINA TUNING")
	audio.play("door" if audio.sounds.has("door") else "click", door, 0.0)

func _tune_tick(dt: float) -> void:
	if tune.is_empty():
		return
	var c = tune.car
	if not is_instance_valid(c) or player.vehicle != c or combat.dead:
		if ui.overlay:
			ui._close()
		end_tuning()
		return
	tune.t += dt
	var u: float = clampf(tune.t / tune.dur, 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)
	var d: float = u * tune.total
	var pts: Array = tune.pts
	var pos: Vector3 = pts[3]
	var dir: Vector3 = tune.out * -1.0
	for i in 3:
		var l: float = tune.lens[i]
		if d <= l or i == 2:
			var f := clampf(d / maxf(l, 0.01), 0.0, 1.0)
			pos = pts[i].lerp(pts[i + 1], f)
			if l > 0.1:
				dir = (pts[i + 1] - pts[i]).normalized()
			break
		d -= l
	var want_yaw := atan2(dir.x, dir.z)
	# já dentro: gira no elevador para ficar de frente para a saída
	var turn := clampf((tune.t - tune.dur) / 1.1, 0.0, 1.0)
	if turn > 0.0:
		want_yaw = lerp_angle(atan2(-tune.out.x, -tune.out.z), atan2(tune.out.x, tune.out.z), turn * turn * (3.0 - 2.0 * turn))
	tune.yaw = lerp_angle(tune.yaw, want_yaw, minf(1.0, dt * 5.0)) if turn <= 0.0 else want_yaw
	c.global_transform = Transform3D(Basis(Vector3.UP, tune.yaw), pos + Vector3(0, c.get_meta("susp_dy", 0.0), 0))
	c.linear_velocity = Vector3.ZERO
	c.angular_velocity = Vector3.ZERO
	# câmera: começa na rua olhando o carro entrar e termina girando em volta dele
	tune.ang += dt * 0.25
	_tune_place_cam(c.global_position, clampf(tune.t / (tune.dur + 1.1), 0.0, 1.0))
	if tune.t > tune.dur + 1.2 and not tune.menu:
		tune.menu = true
		ui.letterbox(false)
		ui.show_tuning()

func _tune_place_cam(at: Vector3, k: float) -> void:
	# órbita com raio limitado pelas paredes da oficina (antes atravessava a parede olhando a traseira)
	var want_r: float = tune.get("dist", 7.0)
	var hgt: float = tune.get("hgt", 2.4)
	var dir := Vector3(sin(tune.ang), 0, cos(tune.ang))
	var from: Vector3 = tune.center + Vector3(0, hgt, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (want_r + 0.6), 1)
	if tune.car and is_instance_valid(tune.car):
		q.exclude = [tune.car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var r := want_r
	if not hit.is_empty():
		r = clampf(from.distance_to(hit.position) - 0.6, 2.4, want_r)
	var orbit: Vector3 = tune.center + dir * r + Vector3(0, hgt + (7.0 - r) * 0.18, 0)
	var street: Vector3 = tune.pts[2] + tune.out * 11.0 + Vector3(0, 3.2, 0) + tune.out.cross(Vector3.UP) * 4.0
	cam.global_position = street.lerp(orbit, k * k)
	# com o painel aberto (à esquerda), o carro fica no lado direito da tela
	var dd := at - cam.global_position
	dd.y = 0.0
	var right := dd.normalized().cross(Vector3.UP)
	cam.look_at(at + Vector3(0, 0.7, 0) - right * 2.6 * k * k, Vector3.UP)

func tune_cam(da: float, dh := 0.0) -> void:
	if tune.is_empty():
		return
	tune.ang += da
	tune["hgt"] = clampf(tune.get("hgt", 2.4) + dh, 0.6, 5.0)
	_tune_place_cam(tune.car.global_position, 1.0)

func tune_zoom(dd: float) -> void:
	if tune.is_empty():
		return
	tune["dist"] = clampf(tune.get("dist", 7.0) + dd, 3.0, 9.0)
	_tune_place_cam(tune.car.global_position, 1.0)

func end_tuning() -> void:
	ui.letterbox(false)
	cine_cam = false
	hud.input_block = false
	if not tune.is_empty() and is_instance_valid(tune.car):
		var c = tune.car
		c.custom_integrator = false
		c.freeze = false
		c.linear_velocity = Vector3.ZERO
		c.angular_velocity = Vector3.ZERO
		c.global_position += Vector3(0, 0.15, 0)
	tune = {}

## carro comprado: os mods vão para o save
func save_mods(c) -> void:
	# carro da garagem de casa: as peças ficam no save (voltam ao carregar/renascer)
	if c == my_car:
		my_car_mods = c.mods.duplicate()
		ui.save_game()
		return
	# carro roubado e tunado: vira seu (vai para a fila da garagem de casa)
	if not c.has_meta("oi"):
		var kd: String = c.get("variant") if c.get("variant") else c.kind
		owned_cars.append({"kind": kd, "color": c.get_meta("paint0", c.paint_c.to_html()), "mods": c.mods.duplicate()})
		c.set_meta("owned", true)
		c.set_meta("oi", owned_cars.size() - 1)
		c.unlocked = true
		ui.save_game()
		return
	var i: int = c.get_meta("oi")
	if i < owned_cars.size():
		owned_cars[i]["mods"] = c.mods.duplicate()
		ui.save_game()

## primeira pessoa: esconde a cabeça (e o que está nela) para não tapar a visão
var _fp_hidden := []
var phone_zoom := 1.0       # zoom da câmera do celular (1× a 8×)
var phone_cam := 0          # câmera do celular: 0 desligada · 1 olhos do personagem · 2 selfie
func _fp_head(on: bool) -> void:
	var want := []
	if on:
		if player.vehicle and seated and is_instance_valid(seated):
			want.append(seated)          # no veículo: o corpo sentado inteiro (joelhos tapavam a visão)
		elif player.body and is_instance_valid(player.body) and player.body.bones.has("head"):
			want.append(player.body.bones.head)
	for n in _fp_hidden:
		if is_instance_valid(n) and not (n in want):
			n.visible = true
	for n in want:
		n.visible = false
	_fp_hidden = want

## porta da casa segura: abre quando o jogador (a pé) chega perto e fecha quando ele se afasta
var _door_a := 0.0
func _safe_door_tick(dt: float) -> void:
	var dp: Node3D = city.door_pivot
	if dp == null or city.safehouse.is_empty():
		return
	var hinge: Vector3 = city.safehouse.door_hinge
	var near := player.vehicle == null and player.global_position.distance_to(hinge + Vector3(0.6, 0, 0)) < 3.2
	if near and estate and not estate.owns_safe():
		near = false        # Lote 45: a casa segura agora é vendida (trancada até comprar)
	if not near:
		for cp in police.cops:
			if is_instance_valid(cp) and not cp.down and cp.global_position.distance_to(hinge + Vector3(0.6, 0, 0)) < 3.4:
				near = true      # a polícia entra atrás de você
				break
	var inside_dir := signf(city.safehouse.spawn.z - hinge.z)
	var want := -inside_dir * 1.55 if near else 0.0
	var prev := _door_a
	_door_a = move_toward(_door_a, want, dt * 2.6)
	if absf(_door_a - prev) > 0.001:
		dp.rotation.y = _door_a
		if absf(prev) < 0.01 or absf(_door_a - want) < 0.001 and want == 0.0:
			audio.play("door" if audio.sounds.has("door") else "click", hinge, -6.0)

## (Lote 36) carros acordados (sem freeze), refeito a cada 4 passos: postes e água só olham estes
var _awake: Array = []
var _awake_k := 0
func _awake_cars() -> Array:
	_awake_k += 1
	if _awake_k % 4 == 1:
		_awake.clear()
		for c in cars:
			if is_instance_valid(c) and c is VehicleBody3D and (not c.freeze or c.has_meta("sink_t")):
				_awake.append(c)
	if player.vehicle != null and not (player.vehicle in _awake) and player.vehicle is VehicleBody3D:
		_awake.append(player.vehicle)
	return _awake

func _props_tick() -> void:
	for c in _awake_cars():
		if not is_instance_valid(c) or not (c is VehicleBody3D):
			continue
		var v: Vector3 = c.linear_velocity
		var spd := Vector2(v.x, v.z).length()
		if spd < 5.0:
			continue
		var pos: Vector3 = c.global_position + v.normalized() * c.body_size.z * 0.45
		for i in city.props_near(pos):
			var pr: Dictionary = city.props[i]
			var dd := Vector2(pr.pos.x - pos.x, pr.pos.z - pos.z).length()
			# altura conta: passando por baixo (túnel) ou por cima (via expressa) não derruba o poste
			if absf(c.global_position.y - float(pr.pos.y)) > 2.5:
				continue
			if dd > c.body_size.x * 0.5 + 0.7 + spd * 0.03:
				continue
			var need := 5.5 if pr.type == "lamp" else 14.0
			if c.kind == "bus":
				need *= 0.6
			if spd >= need:
				city.break_prop(i, v, c)
				c.linear_velocity = v * (0.85 if pr.type == "lamp" else 0.6)
				c.take_damage(4.0 if pr.type == "lamp" else 10.0)
				audio.play("crash", pr.pos, 2.0)
				FX.sparks(self, pr.pos + Vector3(0, 0.8, 0))

## carro x jogador a pé (o jogador não tem colisão com carros para não "lançá-los"): empurra ou atropela
func _car_vs_player() -> void:
	if player.vehicle != null or combat.dead or combat.down_t > 0.0 or vehanim.busy() or not bus_ride.is_empty() or passenger_ride:
		return      # de carona (ônibus/Uber) o veículo em que você está não te atropela
	var nearby_cars: Array = cars
	if traffic_sys != null and not traffic_sys._g_cars.is_empty():
		nearby_cars = traffic_sys._near(traffic_sys._g_cars, player.global_position).duplicate()
	for c in nearby_cars:
		if not is_instance_valid(c) or c.global_position.distance_squared_to(player.global_position) > 64.0 or c.kind in ["plane", "heli", "boat"] or c == player.ride:
			continue
		var lp: Vector3 = c.global_transform.affine_inverse() * player.global_position
		var hs: Vector3 = c.body_size * 0.5
		if absf(lp.x) > hs.x + 0.45 or absf(lp.z) > hs.z + 0.45 or lp.y > 2.0:
			continue
		if lp.y > c.body_size.y * 0.4 and absf(lp.x) < hs.x and absf(lp.z) < hs.z:
			continue      # em cima do carro (teto/caçamba): é carona, não atropelamento
		var spd: float = c.linear_velocity.length()
		if spd > 3.5:
			hp -= spd * 2.2
			audio.play("hit", player.global_position, 4.0)
			combat.knockdown(c.linear_velocity * 1.1 + Vector3(0, 2.5 + spd * 0.15, 0), 2.6)
			c.linear_velocity *= 0.85
			return
		else:
			var away: Vector3 = (player.global_position - c.global_position)
			away.y = 0
			player.global_position += away.normalized() * 0.08

## carro que o jogador acabou de largar andando (pulou do carro): continua atropelando quem estiver na frente
var loose_car = null
var loose_t := 0.0
func _crimes(dt: float) -> void:
	_runover_by(player.vehicle)
	if loose_car != null:
		loose_t -= dt
		if not is_instance_valid(loose_car) or loose_t <= 0.0 or loose_car == player.vehicle or loose_car.get("dead") == true or loose_car.linear_velocity.length() < 2.0:
			loose_car = null
		else:
			_runover_by(loose_car)

## (Lote 48) caixa do veículo (frente/traseira inclusive) como função comum: antes era uma closure criada
## a cada chamada de _runover_by (todo passo de física para cada veículo andando)
func _in_veh_box(inv: Transform3D, hs: Vector3, air: bool, pos: Vector3) -> bool:
	var lp: Vector3 = inv * pos
	if air:
		return lp.x * lp.x + lp.z * lp.z < maxf(hs.x, hs.z) * maxf(hs.x, hs.z) and lp.y > -1.9 - 0.9 and lp.y < 1.2
	return absf(lp.x) < hs.x + 0.45 and absf(lp.z) < hs.z + 0.5 and lp.y > -1.9 and lp.y < hs.y * 2.0 + 0.3

func _runover_by(vc) -> void:
	if vc != null and vc.linear_velocity.length_squared() > 9.0:
		var inv: Transform3D = vc.global_transform.affine_inverse()
		var hs: Vector3 = vc.body_size * 0.5
		var air: bool = vc.kind in ["heli", "plane"]
		# caixa do veículo (frente/traseira inclusive); antes era um raio de 2,2 m do centro e quem estava
		# na frente do para-choque "escorregava" pelo carro sem ser atingido
		# (Lote 36) só quem está perto do veículo passa pelo teste da caixa (antes todos os pedestres, todo passo)
		var vp: Vector3 = vc.global_position
		var rr: float = maxf(hs.x, hs.z) + 3.5
		var rr2: float = rr * rr
		# Grade espacial: testa só os pedestres próximos ao veículo; fallback mantém o comportamento
		# durante a inicialização, antes da primeira grade do trânsito.
		var nearby_peds: Array = peds
		if traffic_sys != null and not traffic_sys._g_bodies.is_empty():
			nearby_peds = traffic_sys._near(traffic_sys._g_bodies, vp).duplicate()
		for p in nearby_peds:
			if p == player or not is_instance_valid(p) or p.down: continue
			if p.global_position.distance_squared_to(vp) > rr2: continue
			if _in_veh_box(inv, hs, air, p.global_position + Vector3(0, 0.9, 0)):
				var spd: float = vc.linear_velocity.length()
				if spd < 8.0:
					p.knock(vc.linear_velocity * 1.1, 30.0, vc)
				else:
					# nem todo atropelamento arranca membros: só batida muito forte, e nem sempre
					p.hit(vc, vc.linear_velocity, gore and spd > 18.0 and randf() < 0.4)
					if gore and spd > 24.0 and p.body:
						p.body.gore_tear(1 if spd < 32.0 else 2)
				run_over(vc, p.global_position, spd)
				audio.play("hit", p.global_position, 4.0)
				audio.play("scream", p.global_position, -2.0)
				_add_wanted(1)
				var pp0: Vector3 = p.global_position
				var witnesses: Array = peds
				if traffic_sys != null and not traffic_sys._g_bodies.is_empty():
					witnesses = traffic_sys._near(traffic_sys._g_bodies, pp0).duplicate()
				for q in witnesses:
					if q != p and q != player and is_instance_valid(q) and q.global_position.distance_squared_to(pp0) < 324.0:     # 18 m
						q.scare()
		# policiais e capangas também (patrulha sem estrela inclusive): devagar derruba, rápido mata
		if vc.linear_velocity.length_squared() > 16.0:
			for c in combat.cops + missions.hostiles():
				if is_instance_valid(c) and c.global_position.distance_squared_to(vp) < rr2 and not c.down and c.get("knocked") is float and c.knocked <= 0.0 and _in_veh_box(inv, hs, air, c.global_position + Vector3(0, 0.9, 0)):
					var spd2: float = vc.linear_velocity.length()
					if spd2 < 9.0 and c.has_method("knock"):
						c.knock(vc.linear_velocity * 1.1 + Vector3(0, 1.5, 0), 0.0, vc)
					else:
						c.hit(vc, vc.linear_velocity, gore and spd2 > 18.0 and randf() < 0.4)
						if gore and spd2 > 24.0 and c.get("body"):
							c.body.gore_tear(1 if spd2 < 32.0 else 2)
					run_over(vc, c.global_position, spd2)
					audio.play("hit", c.global_position, 4.0)
					if c in combat.cops:
						combat.cop_crime(c, 2, c.down)
					else:
						_add_wanted(0)

## atropelamento: o carro sente o impacto (amassa um pouco pela velocidade e fica com sangue onde bateu)
## Lote 45: gore realista — explosão perto arranca membros (bem perto: vários e até a cabeça)
func _blast_gore(q, d: float, radius: float) -> void:
	if not gore or q == null or not is_instance_valid(q) or q.get("body") == null or not is_instance_valid(q.body):
		return
	var k := d / maxf(radius, 0.1)
	if k > 0.65:
		return
	var n := 1 if k > 0.4 else (2 if k > 0.2 else 3)
	q.body.gore_tear(n, "head" if k < 0.18 and randf() < 0.5 else "")

func run_over(vc, pos: Vector3, spd: float) -> void:
	if not is_instance_valid(vc):
		return
	if vc.has_method("bump_dent") and spd > 6.0:
		vc.bump_dent(pos, spd)
	if gore_blood_on() and vc is Node3D:
		FX.car_blood(vc, pos + Vector3(0, 0.9, 0), spd)

func gore_blood_on() -> bool:
	return FX.blood_on

## crime: a polícia só vem se VIR o crime ou se uma testemunha ligar. Com testemunha, a polícia
## procura numa zona amarela em volta do local do crime até achar o jogador.
var crime_pending := 0
var crime_pos := Vector3.ZERO
var witness = null
## veículos com sirene: viaturas e ambulâncias (van/ambulância/helicóptero do hospital)
var _sir_t := 0.0
var _sir_src = null
func has_siren(c) -> bool:
	if c == null or not is_instance_valid(c):
		return false
	return c.get("police") == true or c.has_meta("amb") or c.has_meta("medic_v") or c.get("variant") == "ambulancia"

## Lote 40: fumaça nas rodas de trás ao frear andando / derrapar (só o carro do jogador)
var _ts_car = null
func _tire_smoke(v, on: bool) -> void:
	if _ts_car != null and _ts_car != v:
		if is_instance_valid(_ts_car) and _ts_car.has_meta("tsmoke"):
			for e in _ts_car.get_meta("tsmoke"):
				if is_instance_valid(e): e.emitting = false
		_ts_car = null
	if v == null or not (v is VehicleBody3D) or v.get("variant") == "bike":
		return
	if not v.has_meta("tsmoke"):
		if not on:
			return
		var ems := []
		var minz := 1e9
		for w in v.wheels:
			minz = minf(minz, w.position.z)
		for w in v.wheels:
			if absf(w.position.z - minz) < 0.3:
				ems.append(FX.tire_smoke_emitter(v, w.position + Vector3(0, -w.wheel_radius * 0.8, 0)))
		v.set_meta("tsmoke", ems)
	_ts_car = v
	for e in v.get_meta("tsmoke"):
		if is_instance_valid(e) and e.emitting != on:
			e.emitting = on

## Lote 40: stamina — correr gasta, parado/andando recupera; a esteira da academia aumenta o máximo
## e a recuperação. Acabou = para de correr (volta a deixar com 30%).
var stamina := 100.0
var _stam_out := false
var _stam_rest := 0.0
var _was_foot := true
func stamina_max() -> float:
	return 100.0 + (places.stamina if places else 0.0) * 1.2      # academia: até 220

func _stamina_tick(dt: float) -> void:
	var mx := stamina_max()
	var running: bool = player.vehicle == null and not player.swimming and player.sprint and player.move_input.length() > 0.2 and player.is_on_floor()
	if god:
		running = false
	if running:
		stamina = maxf(0.0, stamina - dt * 11.0)
		_stam_rest = 0.0
		if stamina <= 0.0:
			_stam_out = true
			hud.run_on = false
			hud.sprint = false
	else:
		_stam_rest += dt
		if _stam_rest > 0.8:
			stamina = minf(mx, stamina + dt * (14.0 + (places.stamina if places else 0.0) * 0.16))
	if _stam_out and stamina >= mx * 0.3:
		_stam_out = false
	var on_foot: bool = player.vehicle == null and not player.swimming
	if not on_foot and _was_foot:
		hud.run_on = false
		hud.sprint = false      # entrou no carro/água: a corrida liga/desliga não fica presa
	_was_foot = on_foot
	hud.stamina = (stamina / mx) if stamina < mx - 0.5 and player.vehicle == null else -1.0

## Lote 45: furtividade — agachado o jogador é visto de mais perto e a mira de quem olha vai na altura
## do corpo agachado (atrás de mureta/carro/caixa o raio bate na cobertura = não vê)
func stealth_k() -> float:
	if player.vehicle == null and player.crouch and not player.swimming:
		return 0.55 if hud.joy.length() < 0.1 else 0.7
	return 1.0

func eye_h() -> float:
	return 0.7 if player.vehicle == null and player.crouch else 1.3

func sees_player(from_eye: Vector3, r: float, ex: Array = []) -> bool:
	var pp: Vector3 = player.global_position
	if from_eye.distance_to(pp) > r * stealth_k():
		return false
	var q := PhysicsRayQueryParameters3D.create(from_eye, pp + Vector3(0, eye_h(), 0), 1)
	var e: Array = [player.get_rid()]
	if player.vehicle:
		e.append(player.vehicle.get_rid())
	for o in ex:
		if o is CollisionObject3D:
			e.append(o.get_rid())
	q.exclude = e
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _add_wanted(n: int) -> void:
	if interior != "" or n <= 0 or ai_ignore:
		return
	_guards_react(player.global_position)
	if jobs and jobs.excuse_crime():
		return
	var pos: Vector3 = player.global_position
	if police.in_station(pos):
		# (Lote 60) crime dentro da delegacia: os policiais de lá veem na hora (4 estrelas)
		_raise_wanted(n)
		police.knows = true
		police.last_known = pos
		return
	if wanted > 0 or police.seen_by_cop(pos) or gang_war():
		if not gang_war():
			_raise_wanted(n)
			police.knows = true
			police.last_known = pos
		return
	crime_pending = mini(5, crime_pending + n)
	crime_pos = pos
	if witness != null and is_instance_valid(witness) and not witness.down and witness.mode == "call":
		return
	# testemunha: alguém perto que viu (não está caído); ela liga enquanto se afasta
	var best = null
	var bd := 42.0 * stealth_k()
	for q in peds:
		if not is_instance_valid(q) or q.down or q.mode in ["hostage", "fish", "clerk"]:
			continue
		var d: float = q.global_position.distance_to(pos)
		if d < bd and (d < 6.0 or not player.crouch or sees_player(q.global_position + Vector3(0, 1.6, 0), 42.0, [q])):
			bd = d
			best = q
	if best == null:
		crime_pending = 0           # ninguém viu
		if shot != "":
			print("WTN nobody saw")
		return
	witness = best
	best.start_call(4.5)
	if shot != "":
		print("WTN witness at ", snappedf(bd, 0.1), " m pending=", crime_pending)

## a testemunha terminou a ligação: estrelas + zona de busca amarela no local do crime
func witness_report(q) -> void:
	if crime_pending <= 0 or ai_ignore:
		return
	# de máscara: a testemunha muitas vezes não consegue descrever quem foi (mas nem sempre)
	if masked and rng.randf() < 0.45:
		crime_pending = 0
		return
	_raise_wanted(crime_pending)
	crime_pending = 0
	police.knows = false
	police.search_pos = crime_pos
	police.last_known = crime_pos
	_msg("Uma testemunha chamou a polícia! Saia da zona amarela")

## gangue te caçando: a polícia não se mete
func gang_war() -> bool:
	return gangs != null and gangs.skulls > 0

## zonas do minimapa: territórios das gangues + zona da polícia (amarela procurando, azul prender,
## vermelha matar, roxa exército)
func _zones_hud() -> void:
	var z: Array = gangs.zones()
	if wanted > 0:
		# zona amarela = local do crime (fixa). Círculo de perseguição: acompanha você só enquanto a
		# polícia está te vendo de perto; senão fica parado onde te viram por último
		var chasing: bool = police.seen and (police.units.size() > 0 or police.cops.size() > 0 or police.heli != null)
		var cpos: Vector3 = player.global_position if chasing else police.last_known
		if not police.knows:
			z.append({"pos": police.search_pos, "r": police.zone_r(), "col": Color(1.0, 0.85, 0.1, 0.3), "ring": true})
		elif wanted >= 5:
			z.append({"pos": cpos, "r": 95.0, "col": Color(0.65, 0.2, 0.95, 0.3), "ring": true})
		elif wanted <= 2:
			z.append({"pos": cpos, "r": 35.0 + wanted * 8.0, "col": Color(0.2, 0.45, 1.0, 0.3), "ring": true})
		else:
			z.append({"pos": cpos, "r": 40.0 + wanted * 10.0, "col": Color(1.0, 0.15, 0.12, 0.3), "ring": true})
	hud.zones = z
	hud.skulls = gangs.skulls
	hud.skull_col = gangs.T[gangs.hunter].col if gangs.hunter != "" else Color.WHITE

## estrelas por "calor": cada crime soma pontos; os limiares crescem muito. 5★ (exército) só com
## matança de verdade: muitos pontos E muitos policiais mortos.
## Lote 37: subia devagar demais (2★ = 5 mortes, 4★ = 28 pontos) → limiares bem menores
const HEAT := [0.0, 1.0, 3.0, 6.0, 11.0, 18.0]
const ARMY_COP_KILLS := 6
var heat := 0.0
var cop_kills := 0
var _indoor := 0.0
var _cam_allow := 1.0
## (Lote 48) consultas de física da câmera reaproveitadas todo quadro
var _cam_sph := _mk_cam_sphere()
var _cam_sq := _mk_cam_sq()
var _cam_uq := _mk_ray_q()
var _cam_cq := _mk_ray_q()
var _cam_pq := _mk_cam_pq()
func _mk_cam_pq() -> PhysicsPointQueryParameters3D:
	var q := PhysicsPointQueryParameters3D.new()
	q.collision_mask = 1
	return q
func _mk_cam_sphere() -> SphereShape3D:
	var sp := SphereShape3D.new()
	sp.radius = 0.28
	return sp
func _mk_cam_sq() -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _cam_sph
	q.collision_mask = 1
	return q
func _mk_ray_q() -> PhysicsRayQueryParameters3D:
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	return q
func _raise_wanted(n: int) -> void:
	if interior != "" or ai_ignore:
		return
	# estrela que caiu (fuga) ou que foi posta direto: o calor acompanha
	if wanted < 5:
		heat = clampf(heat, HEAT[wanted], HEAT[wanted + 1] - 0.5)
	heat += n
	if police.in_station(player.global_position):
		heat = maxf(heat, HEAT[4])        # (Lote 60) agrediu/matou/cometeu crime dentro da delegacia
	var lv := 0
	for i in 6:
		if heat >= HEAT[i]:
			lv = i
	if lv >= 5 and cop_kills < ARMY_COP_KILLS:
		lv = 4
		heat = minf(heat, HEAT[5] - 0.5)
	wanted = maxi(wanted, mini(5, maxi(lv, 1)))
	police.on_crime()

## avisos no meio da tela: só os necessários (force). Os informativos ("testemunha chamou a polícia",
## "cofre arrombado"...) saíram a pedido do jogador — a própria cena já mostra o que aconteceu.
func _msg(t: String, force := false) -> void:
	if not force:
		return
	hud.hint.text = t
	msg_t = 3.0

var _spk_last := 0
var _spk_on := OS.get_environment("SPIKE") != ""
var _spk_a: Node = null
var _spk_rm: Array = []
var _spk_ad: Array = []
var _spk_b: Node = null
## Lote 47: arma secreta BANANA na cabana do Mirante da Serra; pegou = some até morrer ou dormir
var _banana_n: Node3D = null
var _banana_taken := false
func banana_reset() -> void:
	_banana_taken = false
	if _banana_n and is_instance_valid(_banana_n):
		_banana_n.visible = true
func _banana_tick(dt: float) -> void:
	if city == null or city.get("banana_spot") == null or city.banana_spot == Vector3.INF:
		return
	if _banana_n == null:
		_banana_n = Node3D.new()
		add_child(_banana_n)
		var g: Node3D = preload("res://scripts/weapons.gd").gun_mesh("pistol", {"v": "banana"})
		g.rotation = Vector3(PI * 0.5, 0, 0)
		g.scale = Vector3.ONE * 1.6
		_banana_n.add_child(g)
		var lt := OmniLight3D.new()
		lt.light_color = Color(1.0, 0.9, 0.3)
		lt.light_energy = 0.8
		lt.omni_range = 2.2
		_banana_n.add_child(lt)
		_banana_n.global_position = city.banana_spot
	_banana_n.visible = not _banana_taken
	if _banana_taken:
		return
	_banana_n.rotate_y(dt * 1.6)
	var pp: Vector3 = player.global_position
	if player.vehicle == null and not combat.dead and pp.distance_to(city.banana_spot) < 1.7:
		_banana_taken = true
		combat.give_banana(25)
		audio.play("cash", pp)
		hud.banner("ARMA SECRETA: BANANA EXPLOSIVA", Color(1.0, 0.88, 0.2), 3.5)

## (Lote 48) qual botão de ação aparece (lojas, porta-malas, corpos, baús, festa, imóveis, missões, serviços,
## oficina) e se há veículo para entrar: 10×/s em vez de todo quadro. Refeito na hora quando o jogador entra/sai
## de um veículo, morre ou entra num interior, e sempre antes de executar a ação (_shop_action).
var _act_acc := 0.0
var _act_veh := 0
var _act_dead := false
var _act_int := ""
var _est_lbl := ""
func _scan_actions() -> void:
	_act_acc = 0.0
	_act_veh = player.vehicle.get_instance_id() if player.vehicle else 0
	_act_dead = combat.dead
	_act_int = interior
	shop_near = ""
	shop_action = ""
	if player.vehicle == null and not combat.dead and not vehanim.busy():
		if interior != "":
			var it: Dictionary = world2.interiors[interior]
			shop_near = interior
			if player.global_position.distance_to(it.exit) < 2.2:
				shop_action = "exit"
			elif player.global_position.distance_to(it.counter) < 2.6:
				shop_action = "buy"
		else:
			# lojas de verdade: o atendimento é no balcão, dentro da loja
			for sh in city.shops:
				var cp: Vector3 = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3
				if Vector2(cp.x - player.global_position.x, cp.z - player.global_position.z).length() < 1.9:
					if absf(cp.y - player.global_position.y) > 2.0:
						continue
					shop_near = sh.type
					match stype(sh.type):
						"jewel": shop_action = ""
						"food": shop_action = "eat"
						"shop24", "shop24b", "gas": shop_action = "rob" if combat.weapon not in ["fist", "grenade", "molotov"] else "snack"
						"tuning": shop_action = ""
						"club": shop_action = "drink"
						_: shop_action = "buy"
					# Lote 55: qualquer outra loja com atendente (roupas, comida, armas, carros...) pode
					# ser assaltada MIRANDO no caixa com uma arma de fogo (sem mirar continua a compra)
					if shop_action in ["buy", "eat"] and stype(sh.type) not in ["jewel", "club", "tuning"] \
							and combat.aim and combat.weapon not in ["fist", "grenade", "molotov", "harpoon"]:
						shop_action = "rob"
			# esconderijos das gangues: cofre, drogas, armas
			loot_target = gangs.loot_near(player.global_position)
			if loot_target != null:
				shop_action = "loot" if gangs.loot_label(loot_target) != "" else ""
				shop_near = "loot"
			# casa segura: cama
			if not city.safehouse.is_empty() and not city.estates.has("safe") and player.global_position.distance_to(city.safehouse.bed) < 2.0:
				shop_action = "sleep"
				shop_near = "safe"
			# corpos e porta-malas
			if shop_action == "" and combat.down_t <= 0.0:
				act_target = null
				for c in cars:
					if is_instance_valid(c) and c is VehicleBody3D and not c.dead and (c.get("trunk_node") != null or c.kind == "pickup") and (combat.carrying != null or c.cargo > 0):
						if c.trunk_world().distance_to(player.global_position) < 1.8:
							shop_action = "trunk"
							act_target = c
				if shop_action == "" and combat.carrying != null:
					shop_action = "drop"
				elif shop_action == "":
					for q in peds:
						if is_instance_valid(q) and q.down and not q.body.parts.is_empty() and is_instance_valid(q.body.parts[0]) and q.body.parts[0].global_position.distance_squared_to(player.global_position + Vector3(0, 0.4, 0)) < 2.56:
							shop_action = "carry"
							act_target = q
							break
	# táxi: o serviço começa no botão (não ao entrar); Uber/táxi em serviço: botão para encerrar
	if player.vehicle != null and not passenger_ride and not combat.dead:
		if missions.active == "" and player.vehicle.get("kind") == "taxi":
			shop_action = "fare_on"
		elif missions.active in ["taxi", "uber"]:
			shop_action = "fare_off"
	# paraquedas: caindo do alto (pulou do prédio/aeronave) e com paraquedas → botão ABRIR
	if player.vehicle == null and not combat.dead and has_chute and not player.chute and not player.is_on_floor() and not player.swimming and player.velocity.y < -3.0 and combat.down_t <= 0.0:
		if height_above_ground() > 9.0:
			shop_action = "chute"
	if player.chute and not combat.dead:
		shop_action = "chute_cut"
	# ilhas: baú de tesouro (caverna / fundo do mar) e quiosque de mergulho na praia
	if player.vehicle == null and not combat.dead and shop_action == "" and islets and islets.main:
		var ch = islets.chest_near(player.global_position)
		if ch != null:
			shop_action = "chest"
			act_target = ch
		elif player.global_position.distance_to(islets.shop_pos) < 3.0:
			shop_action = "beachshop"
	# festa no terraço: portaria (paga a entrada) e porta da escada lá em cima
	if player.vehicle == null and not combat.dead and shop_action == "":
		for rt in city.rooftops:
			if player.global_position.distance_to(rt.entry) < 2.6:
				shop_action = "roof_in"
				act_target = rt
			elif player.global_position.distance_to(rt.exit) < 2.4:
				shop_action = "roof_out"
				act_target = rt
	# posto/academia/quadra/trem (Lote 29b): no trem o botão também aparece "dirigindo"
	if places and not combat.dead and interior == "" and (player.vehicle == null or places.riding):
		var pa: String = places.action_at(player.global_position)
		if pa != "":
			shop_action = pa
	if mall and player.vehicle == null and not combat.dead and interior == "" and shop_action == "":
		var mla: String = mall.action_at(player.global_position)
		if mla != "":
			shop_action = mla
	# boate: portaria, saída e pista de dança (Lote 28b)
	if player.vehicle == null and not combat.dead and club_sys and interior == "" and shop_action in ["", "drink"]:
		var ca: String = club_sys.action_at(player.global_position)
		if ca != "" and not (shop_action == "drink" and ca == "dance"):
			shop_action = ca
	# imóveis à venda/comprados e cofres dos negócios (Lote 28)
	if player.vehicle == null and not combat.dead and shop_action == "" and estate and interior == "":
		var ea: Array = estate.action_at(player.global_position)
		if ea[0] != "":
			shop_action = ea[0]
			act_target = ea[1]
	# negócio próprio não se assalta
	if shop_action == "rob" and estate and shop_near in estate.biz and estate.biz[shop_near].owned:
		shop_action = "snack"
	# no ônibus: SENTAR perto de um banco / LEVANTAR sentado
	if not bus_ride.is_empty():
		shop_action = "bus_stand" if bus_ride.sit >= 0 else ("bus_sit" if _bus_near_seat() >= 0 else "")
	# marcador de missão: botão INICIAR (nunca começa sozinho); no racha, botão do menu da corrida
	if not combat.dead and not passenger_ride:
		if missions.active == "" and not missions.near_giver.is_empty():
			shop_action = "mission"
		elif missions.active == "race" and missions.race_t >= 0.0:
			shop_action = "race_menu"
	# serviços de policial/socorrista (Lote 35): PATRULHA/PLANTÃO na viatura/ambulância e ações do chamado
	if jobs and not combat.dead and interior == "" and not passenger_ride and bus_ride.is_empty():
		var ja: String = jobs.action_at()
		if ja != "" and (shop_action == "" or player.vehicle != null or ja in ["job_cuff", "job_hold", "job_talk"]):
			shop_action = ja
	# oficina: entrar com o carro na frente da loja
	if player.vehicle != null and interior == "" and not combat.dead:
		for sh in city.shops:
			if stype(sh.type) == "tuning" and Vector2(sh.pos.x - player.global_position.x, sh.pos.z - player.global_position.z).length() < 7.0 and player.vehicle is VehicleBody3D:
				shop_action = "tune"
				shop_near = "tuning"
				tune_shop = sh
	# botão do carro só aparece com um veículo por perto
	var ce := false
	if player.vehicle == null and interior == "" and not combat.dead:
		for c in cars:
			if not is_instance_valid(c) or c.get("dead"):
				continue
			var er: float = maxf(c.body_size.z, c.body_size.x) * 0.5 + 3.0
			if c.global_position.distance_squared_to(player.global_position) < er * er and not police.is_unit_car(c) and (missions.active != "race" or c == missions.job_car) and _reachable(c):
				ce = true
				break
	hud.can_enter = ce
	var est_lbl: String = ""
	if estate and (shop_action.begins_with("estate") or shop_action.begins_with("biz") or shop_action.begins_with("pent")):
		est_lbl = estate.label(shop_action, act_target)
	elif club_sys and shop_action in ["club_in", "club_out", "dance", "drink"]:
		est_lbl = club_sys.label(shop_action)
	elif places and shop_action in PLACE_ACTS:
		est_lbl = places.label(shop_action)
	elif mall and shop_action in MALL_ACTS:
		est_lbl = mall.label(shop_action)
	elif jobs and shop_action.begins_with("job_"):
		est_lbl = jobs.label(shop_action)
	_est_lbl = est_lbl
	hud.shop_label = est_lbl if est_lbl != "" else {"enter": "ENTRAR", "exit": "SAIR", "buy": "COMPRAR", "carry": "CARREGAR", "drop": "SOLTAR", "trunk": "PORTA-MALAS", "eat": "COMER", "rob": "ASSALTAR", "snack": "COMPRAR", "sleep": "DORMIR", "tune": "OFICINA", "fare_on": "SERVIÇO", "fare_off": "ENCERRAR", "mission": "INICIAR", "race_menu": "RACHA", "roof_in": "FESTA $50", "roof_out": "DESCER", "bus_sit": "SENTAR", "bus_stand": "LEVANTAR", "chest": "ABRIR", "beachshop": "LOJA", "chute": "PARAQUEDAS", "chute_cut": "SOLTAR", "loot": (gangs.loot_label(loot_target) if loot_target != null else "PEGAR")}.get(shop_action, "")

## (Lote 48) textos fixos do HUD só são refeitos quando o valor muda (antes: 3 strings formatadas por quadro;
## o rótulo da arma consultava a tabela de variantes, que monta um dicionário novo a cada chamada)
var _h_wanted := -1
var _h_money := -1
var _h_w := "\u0001"
var _h_vs := ""
var _h_cl := -2
var _h_am := -1
var _h_rl := false
var _h_bn := -1
var _h_gm := -1
func _hud_texts() -> void:
	if wanted != _h_wanted:
		_h_wanted = wanted
		hud.stars.text = "★".repeat(wanted) + "☆".repeat(5 - wanted)
	if money != _h_money:
		_h_money = money
		hud.money.text = "$%d,00" % money
	var w: String = combat.weapon
	var vs: String = str(combat.vsel.get(w, ""))
	var cl: int = int(combat.clip.get(w, -1))
	var am: int = int(combat.ammo.get(w, 0))
	var rl: bool = combat.reload_t > 0.0
	var bn: int = combat.banana
	var gm: int = int(combat.ammo.get("grenade", 0)) * 1000 + int(combat.ammo.get("molotov", 0))
	if w != _h_w or vs != _h_vs or cl != _h_cl or am != _h_am or rl != _h_rl or bn != _h_bn or gm != _h_gm or (cl < 0 and combat.MAG.has(w)):
		_h_w = w
		_h_vs = vs
		_h_cl = cl
		_h_am = am
		_h_rl = rl
		_h_bn = bn
		_h_gm = gm
		hud.weapon_text = combat.label()

## (Lote 48) sistemas secundários a 10 Hz quando estão parados; todo quadro só quando têm algo
## que se move na tela (carro dirigido por eles, trem, fogo preso ao corpo, relíquia girando, minijogo).
## Cada sistema guarda o próprio acumulador, então nenhum tempo se perde ao trocar de ritmo.
const SYS_DT := 0.1
var _sys_acc := {}
func _sys_run(key: String, sys, active: bool, dt: float) -> void:
	if sys == null:
		return
	var a: float = _sys_acc.get(key, 0.0) + dt
	if active or a >= SYS_DT:
		_sys_acc[key] = 0.0
		sys.tick(a)
	else:
		_sys_acc[key] = a

func _systems_tick(dt: float) -> void:
	if incidents:
		_sys_run("inc", incidents, not incidents.cases.is_empty() or not incidents.tows.is_empty() or not incidents.gang_resp.is_empty(), dt)
	if events:
		_sys_run("ev", events, not events.list.is_empty(), dt)
	if estate:
		_sys_run("est", estate, not estate.ev.is_empty(), dt)
	if club_sys:
		var club_near := false
		if not club_sys.c.is_empty():
			var ce: Vector3 = club_sys.c.entry
			club_near = Vector2(ce.x - player.global_position.x, ce.z - player.global_position.z).length_squared() < 100.0 * 100.0
		_sys_run("club", club_sys, club_near or club_sys.bottle_t > 0.0 or club_sys.dancing > 0.0 or club_sys.drunk > 0.0, dt)
	if collect:
		_sys_run("coll", collect, not collect._near.is_empty() or (player.vehicle != null and player.vehicle.has_meta("rare")), dt)
	if places:
		places.tick(dt)          # trem, elevadores e câmera da viagem: sempre todo quadro
	if minis:
		_sys_run("mini", minis, minis.game != "", dt)
	if jobs:
		_sys_run("jobs", jobs, jobs.duty != "", dt)
	if fire:
		_sys_run("fire", fire, not fire.burning.is_empty() or not fire.patches.is_empty(), dt)

func _process(dt: float) -> void:
	_banana_tick(dt)
	if _spk_on:
		var now := Time.get_ticks_usec()
		if _spk_last > 0 and now - _spk_last > int(OS.get_environment("SPIKE")) * 1000 and frames > 60:
			print("SPK ", frames, " ms=", (now - _spk_last) / 1000, " units=", police.units.size(), " cops=", police.cops.size(), " stars=", wanted, " nodes=", get_tree().get_node_count(), " phys=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000, 0.1), " proc=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000, 0.1))
		if _spk_last > 0 and now - _spk_last > int(OS.get_environment("SPIKE")) * 1000 and frames > 60 and _spk_a != null:
			var A: Dictionary = _spk_a.stamps
			var B: Dictionary = _spk_b.stamps
			print("SPKT prev_proc_end->phys0=", (A.get("f0", 0) - B.get("p1", 0)) / 1000, " phys=", (B.get("f1", 0) - A.get("f0", 0)) / 1000, " phys1->proc0=", (A.get("p0", 0) - B.get("f1", 0)) / 1000, " prev_proc=", (B.get("p1", 0) - A.get("p0prev", 0)) / 1000, " phys_steps=", A.get("f0n", 0))
			print("SPKG deferred=", (B.get("d", 0) - B.get("p1", 0)) / 1000, " d->r0=", (B.get("r0", 0) - B.get("d", 0)) / 1000, " render=", (B.get("r1", 0) - B.get("r0", 0)) / 1000, " r1->pf=", (B.get("pf", 0) - B.get("r1", 0)) / 1000, " pf->phys0=", (A.get("f0", 0) - B.get("pf", 0)) / 1000)
			print("SPKN removed=", _spk_rm, " added=", _spk_ad)
		_spk_rm.clear()
		_spk_ad.clear()
		_spk_last = now
	if (prof_mode > 0 or not _tp.is_empty()) and not _tp_in:
		if prof_mode > 0:
			_prof_tick()
		_tp_run(false, dt)
		if true:
			_tp_in = true
			var t1 := Time.get_ticks_usec()
			_process(dt)
			var e1: Array = _tp_acc.get("MAIN_proc", [0, 0])
			e1[0] += Time.get_ticks_usec() - t1
			_tp_acc["MAIN_proc"] = e1
			_tp_in = false
			return
	if _pk_on and not _pk_in:
		_pk_in = true
		var tq := Time.get_ticks_usec()
		_process(dt)
		_pk_add("main_proc", Time.get_ticks_usec() - tq)
		_pk_in = false
		return
	# trava de segurança: câmera de cena só existe com a oficina ou o tubarão gigante ativos
	if cine_cam and tune.is_empty() and (sea == null or sea.squid_t < 0.0) and _horror_t < 0.0 and not (places and places.riding) and not (director and director.active):
		cine_cam = false
		hud.input_block = false
	hud.tuning = not tune.is_empty()
	play_s += dt
	if _tp_in: _ts("a_start")
	_upkeep(dt)
	if _tp_in: _ts("b_upkeep")
	frames += 1
	if frames == 30 and shot != "" and OS.get_environment("PROFM") != "":
		set_prof(int(OS.get_environment("PROFM")))     # teste: liga o perfil da tela
	_visits_tick(dt)
	_horror_tick(dt)
	_systems_tick(dt)
	if _tp_in: _ts("c_systems")
	_enter_hold_tick(dt)
	_bus_ride_tick(dt)
	_moto_tip_tick(dt)
	masked = int(player.outfit.get("mask", 0)) > 0 and bool(player.outfit.get("mask_on", true))
	hud.mask_avail = int(player.outfit.get("mask", 0)) > 0 and player.vehicle == null
	hud.mask_on = masked
	if airport and airport.main:
		airport.tick(dt)
		if armybase:
			armybase.tick(dt)
		if player.vehicle:
			airport.vehicle_tick(player.vehicle)
	if _tp_in: _ts("d_misc")
	# câmera em 3ª pessoa
	var drag: Vector2 = hud.take_cam_drag()
	if drag.length() > 0:
		cam_yaw -= drag.x * 0.006
		cam_pitch = clampf(cam_pitch - drag.y * 0.004, -1.0, 1.05 if (hud.aim or cam_mode == 3) else 0.2)
		cam_idle = 2.0
	cam_idle -= dt
	var tgt: Node3D = player.vehicle if player.vehicle else player
	var dist := 4.6
	var h := 1.5
	if player.vehicle:
		dist = {"bus": 13.0, "plane": 15.0, "heli": 13.0, "boat": 9.0 if player.vehicle.get("subkind") != "ship" else 38.0, "moto": 5.5}.get(player.vehicle.kind, 7.5)
		h = {"bus": 3.0, "plane": 3.0, "heli": 3.0}.get(player.vehicle.kind, 1.6)
	elif player.body and player.body.ragdolled and player.body.parts.size() > 0 and is_instance_valid(player.body.parts[0]):
		tgt = player.body.parts[0]
		h = 0.6
	var harp: bool = player.swimming and combat.weapon == "harpoon"     # arpão: dá para mirar nadando/mergulhado
	if player.vehicle != null or combat.dead or (player.swimming and not harp):
		hud.aim = false
	var aiming: bool = hud.aim and player.vehicle == null and not combat.dead and combat.down_t <= 0.0 and (not player.swimming or harp)
	combat.aim = aiming
	var fp: bool = (cam_mode == 3 or phone_cam == 1) and not combat.dead and not (player.body and player.body.ragdolled) and not cine_cam
	if not aiming:
		player.aim_yaw = NAN
		if not fp:
			cam_pitch = minf(cam_pitch, 0.2)
	if player.body:
		player.body.aim_pitch = clampf(cam_pitch + 0.25, -0.6, 1.2) if aiming else 0.0
	hud.swim_mode = player.swimming
	if player.swimming and phone and phone.is_open():
		phone.close()
	hud.crosshair = aiming
	if interior != "":
		dist = 3.6
	if cam_mode < 3 and not aiming:
		dist *= [0.68, 1.0, 1.45][cam_mode]
		h *= [0.95, 1.0, 1.12][cam_mode]
	if aiming:
		dist = 2.4
		h = 1.65
		player.aim_yaw = cam_yaw + PI
	var want_fov := 62.0
	if aiming:
		want_fov = 22.0 if combat.weapon == "sniper" else (30.0 if combat.scoped() else 48.0)
		if combat.weapon == "sniper" and combat.scoped():
			want_fov = 14.0          # luneta melhor: mais zoom
	if phone_cam != 0:
		want_fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(31.0)) / phone_zoom))    # zoom do celular
	cam.fov = lerpf(cam.fov, want_fov, minf(1.0, dt * 10.0))
	if player.vehicle and cam_idle <= 0:
		var fwd: Vector3 = player.vehicle.global_transform.basis.z
		var want_yaw := atan2(fwd.x, fwd.z) + PI
		cam_yaw = lerp_angle(cam_yaw, want_yaw, minf(1.0, dt * 2.5))
	var off := Vector3(sin(cam_yaw) * cos(cam_pitch), -sin(cam_pitch), cos(cam_yaw) * cos(cam_pitch)) * dist
	var focus := tgt.global_position + Vector3(0, h, 0)
	if aiming:
		focus += Vector3(cos(cam_yaw), 0, -sin(cam_yaw)) * 0.55     # sobre o ombro direito
	# câmera não atravessa paredes
	var excl := [player.get_rid()]
	if player.vehicle:
		excl.append(player.vehicle.get_rid())
	var space := get_world_3d().direct_space_state
	# dentro de casa (teto logo acima, a pé): câmera mais perto e mais baixa
	if player.vehicle == null and not aiming and not fp:
		var uq := _cam_uq
		uq.from = tgt.global_position + Vector3(0, 1.0, 0)
		uq.to = tgt.global_position + Vector3(0, 5.0, 0)
		uq.exclude = excl
		var indoor_hit := not space.intersect_ray(uq).is_empty()
		_indoor = lerpf(_indoor, 1.0 if indoor_hit else 0.0, minf(1.0, dt * 4.0))
		if _indoor > 0.01:
			off = off.lerp(Vector3(off.x, 0.0, off.z).normalized() * 2.3 + Vector3(0, 0.45, 0), _indoor)
	else:
		_indoor = 0.0
	var want_pos := focus + off
	# esfera (não só um raio): o plano de corte da câmera não entra na parede pelos lados
	# (Lote 48) esfera e consultas criadas uma vez só (antes: SphereShape3D.new() e 3 objetos de consulta por quadro)
	var sq := _cam_sq
	sq.transform = Transform3D(Basis(), focus)
	sq.motion = want_pos - focus
	sq.exclude = excl
	var fr: PackedFloat32Array = space.cast_motion(sq)
	var allow := 1.0
	var cam_fix := Vector3.INF
	if fr.size() == 2 and fr[0] < 1.0 and fr[0] > 0.001:
		allow = fr[0]
	elif fr.size() == 2 and fr[0] <= 0.001:
		# esfera já encostada/dentro de algo (colado na parede, agachado, escalando, ragdoll, carro
		# raspando no prédio). (Lote 60) Antes voltava a um raio simples a partir do mesmo ponto — e um
		# raio que nasce dentro da parede não a enxerga: a câmera atravessava e mostrava o outro lado.
		# Agora recomeça a esfera de um ponto livre no centro do corpo/veículo.
		var safe_o: Vector3 = tgt.global_position + Vector3(0, 1.0 if player.vehicle == null else 1.4, 0)
		sq.transform = Transform3D(Basis(), safe_o)
		sq.motion = want_pos - safe_o
		var fr2: PackedFloat32Array = space.cast_motion(sq)
		var cp: Vector3 = want_pos
		if fr2.size() == 2 and fr2[0] < 1.0:
			cp = safe_o + (want_pos - safe_o) * maxf(fr2[0], 0.0)
		# fração equivalente na reta focus→want (para a suavização continuar igual ao sair daqui)
		var dl := want_pos - focus
		allow = clampf((cp - focus).dot(dl) / maxf(0.0001, dl.length_squared()), 0.02, 1.0)
		cam_fix = cp
	# encolhe na hora (parede), volta a se afastar devagar: sem o vai-e-vem perto de obstáculos
	_cam_allow = allow if allow < _cam_allow else move_toward(_cam_allow, allow, dt * 1.6)
	want_pos = focus + (want_pos - focus) * _cam_allow
	if cam_fix != Vector3.INF:
		_cam_allow = allow
		want_pos = cam_fix
	# (Lote 60) câmera dentro de um sólido (caixa de colisão de prédio/parede): de dentro de uma caixa
	# as faces não aparecem e dava para ver através do prédio. Puxa para perto do foco até sair.
	_cam_pq.position = want_pos
	_cam_pq.exclude = excl
	if not space.intersect_point(_cam_pq, 1).is_empty():
		for k in 4:
			var tt: float = 0.75 - k * 0.25
			var wp2: Vector3 = focus + (want_pos - focus) * tt
			_cam_pq.position = wp2
			if space.intersect_point(_cam_pq, 1).is_empty() or k == 3:
				want_pos = wp2
				_cam_allow = minf(_cam_allow, tt)
				break
	_fp_head(fp)
	if fp:
		# primeira pessoa: câmera nos olhos do personagem (sentado no veículo ou a pé)
		var hb: Node3D = null
		var look_up := 0.0
		if player.vehicle and seated and is_instance_valid(seated):
			hb = seated.bones.get("head")
			look_up = 0.06
		elif player.body:
			hb = player.body.bones.get("head")
		if hb:
			var look := -off.normalized()
			var eye: Vector3 = hb.global_position + Vector3(0, 0.13 + look_up, 0) + Vector3(look.x, 0, look.z).normalized() * 0.1
			cam.global_position = eye
			cam.look_at(eye + look * 10.0, Vector3.UP)
			if player.vehicle == null and not aiming:
				player.aim_yaw = cam_yaw + PI
	elif phone_cam == 2 and player.body and not combat.dead and not player.body.ragdolled:
		# selfie: o celular na mão estendida, de frente para o rosto; girar o dedo gira em volta
		var hb2: Node3D = player.body.bones.get("head")
		if hb2:
			var od := off
			od.y = 0
			od = od.normalized() if od.length() > 0.01 else Vector3(0, 0, 1)
			var head: Vector3 = hb2.global_position + Vector3(0, 0.1, 0)
			var ce: Vector3 = head + od * 1.05 + Vector3(0, 0.18 - cam_pitch * 0.6, 0) + od.cross(Vector3.UP) * 0.25
			cam.global_position = ce
			cam.look_at(head + Vector3(0, -0.15, 0), Vector3.UP)
			if player.vehicle == null:
				player.aim_yaw = cam_yaw
	elif not bus_ride.is_empty() and not cine_cam:
		_bus_cam()
	elif not cine_cam:
		# presa ao personagem (antes deslizava atrás de um alvo que anda aos saltos da física a 40 Hz
		# e "tremia" para frente e para trás); o giro continua livre pelo dedo
		# no trecho coberto do túnel a câmera não sobe para dentro do teto (via a grama por baixo)
		var tp: Vector3 = player.vehicle.global_position if player.vehicle else player.global_position
		if tp.y < -0.8 and absf(want_pos.x - city.TUN_X) < city.TUN_W * 0.5 + 1.0 and want_pos.z > city.TUN_S1 - 1.0 and want_pos.z < city.TUN_N0 + 1.0:
			want_pos.y = minf(want_pos.y, -1.75)
		cam.global_position = want_pos
		cam.look_at(focus + (-off.normalized() * 6.0 if aiming else Vector3.ZERO), Vector3.UP)
	if _tp_in: _ts("e_camera")
	# ambiente: cidade x mar pela distância da água; braçadas; carros e barcos passando
	var sdist: float = world2.sea_dist(player.global_position.x, player.global_position.z)
	var amb_city := clampf((-sdist - 30.0) / 80.0, 0.0, 1.0) if interior == "" else 0.0
	var amb_sea := clampf((sdist + 90.0) / 100.0, 0.0, 1.0) if interior == "" else 0.0
	if player.underwater:
		amb_sea *= 0.25
		amb_city = 0.0
	audio.set_ambient(amb_city, amb_sea)
	if player.swimming and Vector2(player.velocity.x, player.velocity.z).length() > 0.6:
		_step_ph += dt * 1.3
		if _step_ph >= 1.0:
			_step_ph = 0.0
			audio.play("stroke", player.global_position, -4.0)
	if frames % 10 == 0:
		var nowt := Time.get_ticks_msec()
		for c in cars:
			if not is_instance_valid(c) or c == player.vehicle:
				continue
			var cd2: float = c.global_position.distance_squared_to(player.global_position)
			if cd2 < 81.0 and c.linear_velocity.length_squared() > 64.0 and _snd_t.get(c.get_instance_id(), 0) < nowt:
				_snd_t[c.get_instance_id()] = nowt + 4000
				audio.play("whoosh", c.global_position, 0.0 if c.kind != "boat" else 3.0)
	# sons contínuos
	if player.vehicle:
		var v = player.vehicle
		var rpm := clampf(absf(v.forward_speed()) / 30.0, 0.0, 1.0) * 0.8 + absf(v.throttle) * 0.2
		audio.set_engine(v.get("variant") != "bike", rpm, absf(v.throttle))      # bicicleta não tem motor
		# (Lote 38) pneu cantando: freio forte andando ou derrapando de lado
		var sk := 0.0
		if v is VehicleBody3D and v.get("variant") != "bike":
			var fsp: float = v.forward_speed()
			var lat: float = absf(v.global_transform.basis.x.dot(v.linear_velocity))
			var braking: bool = v.brake_in > 0.3 or v.handbrake or (v.throttle < -0.05 and fsp > 1.5)
			if braking and fsp > 4.0:
				sk = clampf((fsp - 4.0) / 14.0, 0.25, 1.0)
			if lat > 3.5:
				sk = maxf(sk, clampf((lat - 3.5) / 6.0, 0.2, 1.0))
			var on_ground := false
			for w in v.wheels:
				if w.is_in_contact():
					on_ground = true
					break
			if not on_ground:
				sk = 0.0
		audio.set_skid(sk, get_process_delta_time())
		_tire_smoke(v, sk > 0.3)
	else:
		audio.set_engine(false, 0.0, 0.0)
		audio.set_skid(0.0, get_process_delta_time())
		_tire_smoke(null, false)
		var hs := Vector2(player.velocity.x, player.velocity.z).length()
		if player.ride != null:
			hs = player.move_input.length() * 3.0       # em cima de um carro: passo só se andar de verdade
		var ragd: bool = combat.down_t > 0.0 or (player.body != null and player.body.ragdolled) or combat.dead
		if hs > 0.5 and player.is_on_floor() and bus_ride.is_empty() and not ragd and not (places != null and places.riding):
			_step_ph += dt * (2.2 + hs * 1.65) / PI
			if _step_ph >= 1.0:
				_step_ph -= 1.0
				audio.play("step_" + _surface(), null, -6.0 if hs < 4.0 else -3.0)
	# sirene: viatura da polícia mais próxima, ou a viatura que o jogador dirige com a sirene ligada
	var pv = player.vehicle
	var own_siren: bool = pv != null and has_siren(pv) and pv.get("siren_on") == true
	hud.siren_avail = pv != null and has_siren(pv)
	hud.radio_avail = pv != null and pv.get("police") != true and pv.get("variant") != "bike"
	hud.radio_on = music != null and music.station >= 0
	hud.hbrake_avail = pv != null and pv is VehicleBody3D
	hud.lights_avail = pv != null and pv is VehicleBody3D and pv.get("variant") != "bike"
	hud.lights_on = hud.lights_avail and daynight.headlights_on(pv)
	hud.siren_on = own_siren
	if own_siren:
		audio.set_siren(true, 0.0)
	else:
		# Lote 40: qualquer veículo com sirene ligada (viatura OU ambulância), o mais perto
		_sir_t -= dt
		if _sir_t <= 0.0:
			_sir_t = 0.2
			_sir_src = null
			var bd := 1e9
			for c in cars:
				if is_instance_valid(c) and c != pv and c.get("siren_on") == true and not c.get("dead"):
					var d2: float = c.global_position.distance_squared_to(player.global_position)
					if d2 < bd:
						bd = d2
						_sir_src = c
		var sc_on: bool = _sir_src != null and is_instance_valid(_sir_src) and _sir_src.get("siren_on") == true and not _sir_src.get("dead")
		audio.set_siren(sc_on, _sir_src.global_position.distance_to(player.global_position) if sc_on else 999.0)
	if _tp_in: _ts("f_audio")
	# HUD
	_fps_tick()
	hud.driving = player.vehicle != null or not bus_ride.is_empty()
	hud.arrows_ok = player.vehicle != null and not player.vehicle.get("kind") in ["plane", "heli"]
	hud.minigame = places != null and places.in_minigame()
	hud.passenger = passenger_ride or not bus_ride.is_empty() or (places != null and places.riding)
	hud.reload_avail = combat.MAG.has(combat.weapon) and not combat.dead
	hud.bike = player.vehicle != null and player.vehicle.get("variant") == "bike"
	if hud.info.visible:
		hud.info.text = "%d FPS" % roundi(fps_show)
	_hud_texts()
	hud.hp = hp
	hud.armor = armor
	if _tp_in: _ts("g_hud1")
	_act_acc += dt
	if _act_acc >= SYS_DT or (player.vehicle.get_instance_id() if player.vehicle else 0) != _act_veh or combat.dead != _act_dead or interior != _act_int:
		_scan_actions()
	if _tp_in: _ts("h_shops")
	hud.action_kind = shop_action
	hud.crouch_on = player.crouch
	hud.weapon_kind = combat.weapon
	hud.heli = player.vehicle != null and player.vehicle.kind == "heli"
	var pk: String = player.vehicle.kind if player.vehicle else ""
	hud.gas_name = "SUBIR" if pk == "heli" else "ACEL"
	hud.brk_name = "DESCER" if pk == "heli" else "FREIO"
	hud.stars_blink = wanted > 0 and not police.seen
	if _tp_in: _ts("i_hud2")
	# (Lote 36) a lista de ícones do minimapa é refeita 10×/s (o minimapa redesenha a 20 Hz; antes era todo quadro)
	_blip_t -= dt
	if _blip_t <= 0.0:
		_blip_t = 0.1
		_make_blips()
	if _tp_in: _ts("j_blips")
	# rastro até o destino (missão/táxi tem prioridade sobre o ponto marcado no mapa)
	_route_t -= dt
	_route_tail(dt, _est_lbl)

var _blip_t := 0.0
func _make_blips() -> void:
	var bl: Array = missions.blips()
	var flash_c: Color = Color(0.2, 0.45, 1.0) if int(Time.get_ticks_msec() / 250) % 2 == 0 else Color(1, 0.15, 0.15)
	if interior == "":
		for sh in city.shops:
			if sh.get("mall", false):
				continue
			bl.append({"pos": sh.pos, "col": sh.col.darkened(0.2), "icon": sh.type})
		if not city.mall.is_empty():
			bl.append({"pos": city.mall.entry, "col": Color(0.85, 0.6, 0.2), "icon": "mall"})
		if not city.safehouse.is_empty() and not city.estates.has("safe"):
			bl.append({"pos": city.safehouse.door, "col": Color(0.2, 0.65, 0.3), "icon": "safe"})
		bl.append({"pos": city.police_pos, "col": Color(0.15, 0.3, 0.75), "icon": "police"})
		bl.append({"pos": city.hospital_pos, "col": Color(0.85, 0.15, 0.15), "icon": "hospital"})
		bl.append({"pos": Vector3(world2.BASE.get_center().x, 0, world2.BASE.get_center().y), "col": Color(0.3, 0.38, 0.2), "icon": "base"})
	for u in police.units:
		# Lote 45: viatura explodida / moto caída sai do minimapa
		if is_instance_valid(u.car) and not u.car.get("dead") and not u.get("fell", false):
			bl.append({"pos": u.car.global_position, "col": flash_c, "near": true, "icon": {"car": "pcar", "moto": "pmoto", "swat": "pvan", "armored": "armored", "boat": "pboat"}.get(u.kind, "pcar")})
	for cp in police.cops:
		if is_instance_valid(cp) and not cp.down:
			bl.append({"pos": cp.global_position, "col": flash_c, "near": true, "icon": "cop"})
	if police.heli and is_instance_valid(police.heli) and not police.heli.get("dead"):
		bl.append({"pos": police.heli.global_position, "col": flash_c, "near": true, "icon": "pheli"})
	for a in police.army:
		if is_instance_valid(a) and not a.dead:
			bl.append({"pos": a.global_position, "col": Color(0.35, 0.45, 0.2), "near": true, "icon": a.kind})
	bl.append_array(gangs.blips())
	if estate and interior == "":
		bl.append_array(estate.blips())
	if places and interior == "":
		bl.append_array(places.blips())
	if minis and interior == "":
		bl.append_array(minis.blips())
	if jobs and interior == "":
		bl.append_array(jobs.blips())
	if events and interior == "":
		bl.append_array(events.blips())
	used_cars = used_cars.filter(func(uc): return is_instance_valid(uc) and not uc.get("dead"))
	for uc in used_cars:
		if uc != player.vehicle:
			var kind_i: String = "pboat" if uc.kind == "boat" else ("pheli" if uc.kind == "heli" else ("pmoto" if uc.kind == "moto" else "pcar"))
			bl.append({"pos": uc.global_position, "col": Color(0.25, 0.75, 1.0), "icon": kind_i})
	hud.map_blips = bl

func _route_tail(dt: float, est_lbl: String) -> void:
	if _route_t <= 0.0:
		_route_t = 0.4
		var rtgt := Vector3.INF
		if missions.obj_pos != Vector3.INF:
			rtgt = missions.obj_pos
		elif estate and estate.target() != Vector3.INF:
			rtgt = estate.target()
		elif jobs and jobs.target() != null:
			rtgt = jobs.target()
		elif hud.map_waypoint != Vector3.INF:
			rtgt = hud.map_waypoint
			if Vector2(rtgt.x - player.global_position.x, rtgt.z - player.global_position.z).length() < 12.0:
				hud.map_waypoint = Vector3.INF
				rtgt = Vector3.INF
				_msg("Você chegou ao ponto marcado")
		hud.map_route = route_path(player.global_position, rtgt) if rtgt != Vector3.INF and interior == "" else PackedVector3Array()
	hud.clock.text = "%02d:%02d" % [int(tod), int(fmod(tod, 1.0) * 60.0)]
	autosave_t += dt
	if autosave_t > 60.0 and shot == "" and not (autobench and autobench.running):
		autosave_t = 0.0
		ui.save_game()
	hud.map_player = player.global_position
	hud.map_yaw = cam_yaw + PI
	hud.map_police = Vector3.INF
	hud.speed.text = ("%d km/h" % round(player.vehicle.speed_kmh())) if player.vehicle else ""
	if player.vehicle and player.vehicle.kind in ["plane", "heli"]:
		hud.speed.text += "\nalt. %d m" % round(player.vehicle.global_position.y)
	if msg_t > 0:
		msg_t -= dt
		if msg_t <= 0: hud.hint.text = ""
	elif shop_near == "loot" and loot_target != null:
		hud.hint.text = gangs.loot_hint(loot_target)
	elif est_lbl != "":
		if shop_action in ["club_in", "club_out", "dance", "drink"]:
			hud.hint.text = club_sys.hint(shop_action)
		elif shop_action in PLACE_ACTS:
			hud.hint.text = places.hint(shop_action)
		elif shop_action in MALL_ACTS:
			hud.hint.text = mall.hint(shop_action)
		elif shop_action.begins_with("job_"):
			hud.hint.text = jobs.hint(shop_action)
		else:
			hud.hint.text = estate.hint(shop_action, act_target)
	elif shop_action in ["enter", "exit", "buy", "eat", "rob", "snack", "sleep", "tune"]:
		hud.hint.text = {"guns": "AMMU★NATION", "cars": "Concessionária", "clothes": "Loja de roupas", "food": "Lanchonete · lanche $12 (+50 de vida)", "shop24": "Loja 24h" + (" · ASSALTE o caixa" if shop_action == "rob" else " · salgadinho $5 (+15 de vida)"), "shop24b": "Loja 24h" + (" · ASSALTE o caixa" if shop_action == "rob" else " · salgadinho $5 (+15 de vida)"), "safe": "Casa segura · dormir salva o jogo", "tuning": "Oficina tuning", "gas": "Posto · conveniência" + (" · ASSALTE o caixa" if shop_action == "rob" else " · salgadinho $5 (+15 de vida)")}.get(stype(shop_near), "") + (" · ASSALTE o caixa" if shop_action == "rob" and stype(shop_near) not in ["shop24", "shop24b", "gas"] else "") + (" (Vila do Farol)" if shop_near.begins_with("v_") else "") + (" (Shopping)" if shop_near.begins_with("mall_") else "") + " · toque em " + hud.shop_label
	else:
		hud.hint.text = ""
	if _tp_in: _ts("k_route_text")
	if shot != "":
		_shot_tick()

## teste do lote 18: um motorista em cada veículo; fotos de lado e em 1ª pessoa (seat_<tipo>_side/_fp.png)
const SEAT_KINDS := ["sedan", "hatch", "suv", "pickup", "van", "offroad", "super", "sport", "police", "taxi", "moto", "bike", "sportbike", "bus", "truck", "boat", "jetski", "plane", "jet", "heli", "attack"]
var _sg: Array = []
func _seatgrid() -> void:
	var only: String = OS.get_environment("SEATK")
	var kinds: Array = SEAT_KINDS if only == "" else Array(only.split(","))
	if frames == 6:
		player.global_position = Vector3(world2.AIR_X, 0.3, 60.0)
		for i in kinds.size():
			var k: String = kinds[i]
			var pos := Vector3(world2.AIR_X - 150.0 + i * 15.0, 0.8, 0.0)
			var c
			if k in ["boat", "jetski", "plane", "jet", "heli", "attack"]:
				c = _spawn_arcade(k, pos + Vector3(0, -0.6, 0), 0.0, Color(0.7, 0.2, 0.2))
			else:
				c = _spawn_car(pos, 0.0, Color(0.2, 0.35, 0.7), k == "police", "" if k == "police" else k)
			if OS.get_environment("TUNE") != "" and c is VehicleBody3D:
				var tv: int = int(OS.get_environment("TUNE"))
				var mm := {"wheels": 3, "hood": 1 + tv % 3, "trunk": 1 + tv % 2, "sticker": 1 + tv % 5, "spoiler": 2 + tv % 2, "fbumper": 1 + tv % 2, "rbumper": 1 + tv % 2, "tint": 2, "interior": 2,
					"mexhaust": 1 + tv % 2, "mseat": 1 + tv % 3, "mfront": 1 + tv % 2, "mlight": 1 + tv % 2}
				TUNING.apply(c, mm)
			else:
				seat_npc(c)
			_sg.append([k, c])
	var base := 40
	var i2: int = (frames - base) / 14
	var ph: int = (frames - base) % 14
	if frames < base or i2 >= _sg.size():
		return
	var c2 = _sg[i2][1]
	var xf: Transform3D = c2.global_transform
	var sp: Vector3 = xf * seat_pos(c2)
	if ph < 7:
		var side: Vector3 = xf.basis.x.normalized()
		var dist: float = clampf(c2.body_size.z * 1.05, 4.5, 16.0) * (float(OS.get_environment("SEATD")) if OS.get_environment("SEATD") != "" else 1.0)
		var rear: bool = OS.get_environment("SEATREAR") != ""
		cam.global_position = c2.global_position + side * dist * (0.45 if rear else 1.0) - xf.basis.z * (dist * 0.95 * (-1.0 if OS.get_environment("SEATFRONT") != "" else 1.0) if rear else 0.0) + Vector3(0, 1.6 + c2.body_size.y * 0.3, 0)
		cam.look_at(c2.global_position + Vector3(0, c2.body_size.y * 0.5, 0) + (Vector3.ZERO if rear else sp - c2.global_position) * 0.5, Vector3.UP)
	else:
		var dn = c2.get_meta("drv_node") if c2.has_meta("drv_node") else null
		var eye: Vector3 = sp + Vector3(0, 1.1, 0)
		if dn and dn.bones.has("head"):
			dn.bones["head"].visible = false
			eye = dn.bones["head"].global_position + Vector3(0, 0.13, 0)
		cam.global_position = eye
		cam.look_at(eye + xf.basis.z * 10.0 + Vector3(0, -0.4, 0), Vector3.UP)
	if ph == 5 or ph == 12:
		var dir := shot.get_base_dir()
		get_viewport().get_texture().get_image().save_png(dir + "/seat_%s_%s.png" % [_sg[i2][0], "side" if ph == 5 else "fp"])
		print("SEAT ", _sg[i2][0], " ", "side" if ph == 5 else "fp", " seat=", c2.seat, " sp=", seat_pos(c2))
	if i2 == _sg.size() - 1 and ph == 13:
		get_tree().quit()

## cenas de teste do lote 9
func _test9(v: String) -> void:
	if v == "seatgrid":
		_seatgrid()
		return
	if v == "pvoice":
		# Lote 47: falas do protagonista — carregamento, prioridade, esperas, sorteio e ganchos
		var pv = pvoice
		if frames == 5:
			set_meta("pv_t0", Time.get_ticks_msec())
		if frames > 5 and not has_meta("pv_ready") and pv._streams.size() >= 34:
			set_meta("pv_ready", frames)
			print("PVO loaded=", pv._streams.size(), " ms=", Time.get_ticks_msec() - int(get_meta("pv_t0")), " frame=", frames)
			# sorteio: 60 escolhas por categoria, nenhuma repetição seguida e distribuição igual
			for c in ["hurt", "fall", "crash_npc", "mg_miss", "steal_empty"]:
				var cnt := {}
				var rep := 0
				var prev := ""
				for k in 60:
					var f: String = pv._pick(c)
					cnt[f] = cnt.get(f, 0) + 1
					if f == prev:
						rep += 1
					prev = f
				print("PVO bag ", c, " repeats=", rep, " counts=", cnt.values())
			pv.log_lines.clear()
			pv._p.stop()
			pv._cur_pri = -1
			pv._next_ok = 0.0
			pv._cat_t.clear()
			set_meta("pv_s", 0)
		if has_meta("pv_ready"):
			var st: int = get_meta("pv_s")
			var ms: int = Time.get_ticks_msec()
			if not has_meta("pv_ms"):
				set_meta("pv_ms", ms)
			var el: int = ms - int(get_meta("pv_ms"))
			# passos por tempo real (o áudio anda em tempo real)
			var steps := [
				[0, func(): hp -= 20.0],                                  # dano forte → hurt
				[150, func(): hp -= 25.0],                                # de novo: espera
				[300, func(): pv.minigame(true)],                         # prioridade menor com voz tocando
				[450, func(): pv.say("fall")],                            # mesma prioridade: não corta
				[4500, func(): wanted = 1],                               # estrela acende → police
				[4700, func(): wanted = 2],                               # subir de 1 p/ 2 não fala
				[9000, func(): pv.car_hit_vehicle(11.0); pv.car_crash(12.0)],   # batida em carro → crash_npc (sem "parede")
				[14000, func(): pv.car_crash(13.0)],                      # parede/poste
				[14100, func(): pv.car_crash(13.0)],                      # batida contínua: barrada
				[19000, func(): pv.say("mg_hit")],
				[19100, func(): pv.say("fall")],                          # alta corta normal
				[24000, func(): hp -= 3.0],                               # dano pequeno: nada
				[24500, func(): wanted = 0; pv.idle_force()],
			]
			while st < steps.size() and el >= int(steps[st][0]):
				steps[st][1].call()
				st += 1
				set_meta("pv_s", st)
			if st >= steps.size() and el > 27000 and not has_meta("pv_done"):
				set_meta("pv_done", 1)
				for l in pv.log_lines:
					print("PVO ", l)
				get_tree().quit()
		return
	if v == "banana":
		# Lote 47: pega a banana na cabana do mirante, atira, troca na roleta, morre/renasce e ela volta
		if frames == 8:
			combat.owned["pistol"] = true
			combat.ammo["pistol"] = 24
			player.global_position = city.banana_spot + Vector3(3.0, -0.5, 0)
		if frames == 20:
			player.global_position = city.banana_spot + Vector3(0, -0.9, 0)
		if frames == 40:
			print("BAN pick taken=", _banana_taken, " banana=", combat.banana, " w=", combat.weapon, " vid=", combat.vid("pistol"), " owned=", combat.owned_variants("pistol"), " label=", combat.label())
			cam_yaw = 0.0
			cam_pitch = -0.15
		if frames >= 50 and frames <= 110 and frames % 20 == 10:
			var nb: int = combat.banana
			combat.cool = 0.0
			combat.shoot()
			print("BAN shot f=", frames, " ", nb, "->", combat.banana, " rockets=", combat.rockets.size())
		if frames == 130:
			print("BAN after rockets=", combat.rockets.size(), " label=", combat.label())
			combat.cycle_variant("pistol", 1)
			print("BAN cycle vid=", combat.vid("pistol"), " label=", combat.label())
			combat.cycle_variant("pistol", 1)
			print("BAN cycle2 vid=", combat.vid("pistol"), " label=", combat.label())
		if frames == 150:
			reset_world()
			print("BAN reset taken=", _banana_taken, " vis=", _banana_n.visible)
		if frames == 170:
			get_viewport().get_texture().get_image().save_png(shot.get_base_dir() + "/banana_hand.png")
	if v in ["swimpose", "gun1", "gun2", "gun3"]:
		if frames == 4:
			if v == "swimpose":
				player.global_position = Vector3(world2.SHORE_X + 40.0, 0.3, 30.0)
			else:
				player.global_position = my_car.global_position + Vector3(-6.0, 0, 14.0)
				combat.owned["rifle"] = true
				combat.ammo["rifle"] = 60
				combat.weapon = "pistol" if v != "gun3" else "rifle"
				combat._equip()
				hud.aim = v != "gun1"
		if frames > 6:
			cam_yaw = PI * 0.5
			cam_pitch = -0.05
			if v == "swimpose":
				hud.joy = Vector2(0, -1) if frames < 30 else Vector2.ZERO
			player.aim_yaw = 0.0 if v != "gun1" else NAN
			player.body.rotation.y = 0.0
			if frames % 5 == 0 and player.body.gun:
				print("GUN ", frames, " barrel=", (player.body.gun.global_basis * Vector3(0, -1, 0)).snapped(Vector3.ONE * 0.01), " aiming=", player.body.aiming)
	if v == "fullmap":
		if frames == 6:
			hud.map_waypoint = Vector3(120.0, 0, -100.0)
			if OS.get_environment("WP") != "":
				var wp := OS.get_environment("WP").split(",")
				hud.map_waypoint = Vector3(float(wp[0]), 0, float(wp[1]))
			var t0 := Time.get_ticks_usec()
			var rp := route_path(player.global_position, hud.map_waypoint)
			print("RTE nodes=", _rg_pts.size(), " pts=", rp.size(), " us=", Time.get_ticks_usec() - t0, " ", rp)
			t0 = Time.get_ticks_usec()
			rp = route_path(player.global_position, hud.map_waypoint)
			print("RTE again us=", Time.get_ticks_usec() - t0)
		if frames == 10:
			hud.open_map()
			print("MAP paused_on_open=", get_tree().paused)
			get_tree().paused = false     # o teste precisa continuar contando quadros
			hud.map_zoom = 1.0
		if frames == 14:
			print("MAP full=", hud.map_full, " paused=", get_tree().paused, " route=", hud.map_route.size())
	if v == "minimap":
		if frames == 6:
			hud.map_waypoint = Vector3(120.0, 0, -100.0)
		if frames % 10 == 0:
			print("MAP route=", hud.map_route.size())
	if v == "aimreact":
		if frames == 4:
			combat.weapon = "pistol"
			combat._equip()
			hud.aim = true
			var q = peds[0]
			for pq in peds:
				if pq.global_position.distance_to(player.global_position) < q.global_position.distance_to(player.global_position):
					q = pq
			set_meta("aq", q)
		if frames > 4:
			var q = get_meta("aq")
			if is_instance_valid(q):
				if frames < 8:
					player.global_position = q.global_position + Vector3(0, 0, -6.0)
				var to: Vector3 = q.global_position - player.global_position
				cam_yaw = atan2(to.x, to.z) + PI
				cam_pitch = -0.05
				if frames == 20 and q.mode != "handsup":
					q.reacted = false
					q.mode = ""
					q._rng.seed = 3
					while true:
						q.reacted = false
						q.react_aim()
						if q.mode == "handsup":
							break
						q._end_mode()
						q.flee = 0.0
				if frames % 5 == 0:
					print("AIM ", frames, " mode=", q.mode, " flee=", snappedf(q.flee, 0.1), " reacted=", q.reacted, " rob=", hud.rob_avail, " money=", money, " hostage=", combat.hostage != null)
				if frames == 30:
					player.global_position = q.global_position + (player.global_position - q.global_position).normalized() * 2.5
				if frames == 35:
					combat.toggle_hostage()
				if frames == 50:
					combat.toggle_hostage()
				if frames == 55:
					q.mode = "handsup"
					q.body.arm_pose = "handsup"
					q.robbed = false
				if frames == 60:
					combat.rob_target()
	if v == "brawl":
		if frames == 4:
			combat.weapon = "fist"
			combat._equip()
			var q = peds[0]
			for pq in peds:
				if pq.global_position.distance_to(player.global_position) < q.global_position.distance_to(player.global_position):
					q = pq
			set_meta("bq", q)
			player.global_position = q.global_position + Vector3(0, 0, -3.0)
			q.start_brawl()
		if frames > 4:
			var q = get_meta("bq")
			if is_instance_valid(q):
				var to: Vector3 = q.global_position - player.global_position
				cam_yaw = atan2(to.x, to.z) + PI - 0.6
				cam_pitch = -0.1
				if frames % 6 == 0 and frames > 20:
					combat.shoot()
				if frames == 60 and OS.get_environment("DODGE") != "":
					combat.dodge()
				if frames % 5 == 0:
					print("BRW ", frames, " lock=", combat.lock == q, " ko=", q.ko, " flash=", snappedf(hud.flash, 0.01), " col=", hud.flash_col, " dodge_btn=", hud.buttons.has("dodge"), " mode=", q.mode, " qhp=", snappedf(q.hp, 1), " down=", q.down, " knocked=", snappedf(q.knocked, 0.1), " php=", snappedf(hp, 1), " combo=", combat.combo)
	if v == "carjump":
		if frames == 4:
			player.global_position = my_car.door_world()
		if frames == 6:
			_toggle_car()
		if frames > 30 and frames < 60:
			my_car.throttle = 1.0
			my_car.linear_velocity = my_car.global_transform.basis.z * 14.0
		if frames == 60:
			_toggle_car()
		if frames % 3 == 0 and frames > 55:
			print("JMP ", frames, " st=", vehanim.state, " veh=", player.vehicle != null, " door=", snappedf(my_car.door_open, 0.01), " down=", snappedf(combat.down_t, 0.1), " spd=", snappedf(my_car.linear_velocity.length(), 0.1))
	if v == "army":
		if frames == 4:
			wanted = 5
			god = true
		if frames % 15 == 0:
			var tk = police.army.filter(func(a): return is_instance_valid(a) and a.kind == "tank")
			var jt = police.army.filter(func(a): return is_instance_valid(a) and a.kind == "jet")
			print("ARM ", frames, " tanks=", tk.size(), " jets=", jt.size(), " jet_dead=", jt.map(func(j): return j.dead), " jet_cd=", snappedf(police.jet_cd, 0.1), " units=", police.units.size(), " kinds=", police.units.map(func(u): return u.kind), " cops=", police.cops.size(), " heavy=", police.cops.filter(func(c): return is_instance_valid(c) and c.hp > 200).size(), " heli_spd=", police.heli.ai_speed if police.heli and is_instance_valid(police.heli) else -1, " td=", snappedf(tk[0].global_position.distance_to(player.global_position), 1) if tk.size() > 0 else -1)
		if frames == 120:
			for a in police.army:
				if is_instance_valid(a) and a.kind == "jet":
					a.take_damage(9999.0)        # abate o caça (outro decola ~15 s depois)
		if frames == 200:
			var tk2 = police.army.filter(func(a): return is_instance_valid(a) and a.kind == "tank")
			if tk2.size() > 0:
				cam_yaw = atan2(tk2[0].global_position.x - player.global_position.x, tk2[0].global_position.z - player.global_position.z) + PI
	if v == "freedive":
		if frames == 4:
			player.global_position = Vector3(world2.SHORE_X + 60.0, 0.3, 30.0)
		if frames > 6 and frames < (int(OS.get_environment("FDDOWN")) if OS.get_environment("FDDOWN") != "" else 30):
			hud.jump_held = true
		if frames == 30:
			hud.jump_held = false
		if frames > 60 and frames < 75:
			hud.rise_held = true
		if frames == 75:
			hud.rise_held = false
		if OS.get_environment("FDTOP") != "":
			cam_pitch = -1.0
			cam_mode = 2
		if frames == 10 and OS.get_environment("FDSHARK") != "":
			_add_shark(player.global_position + Vector3(25, 0, 0))
		if frames % 6 == 0 and not sharks.is_empty():
			print("FDS ", frames, " sy=", snappedf(sharks[0].n.global_position.y, 0.1), " sd=", snappedf(sharks[0].n.global_position.distance_to(player.global_position), 0.1), " hp=", snappedf(hp, 1))
		if frames % 6 == 0:
			print("FDV ", frames, " y=", snappedf(player.global_position.y, 0.1), " uw=", player.underwater, " btn=", hud.buttons.has("rise"), " cam=", snappedf(cam.global_position.y, 0.1), " d=", snappedf(cam.global_position.distance_to(player.global_position), 0.1), " swim=", player.swimming)
	if v == "steps":
		for spot in [Vector3(0, 0.3, 30), Vector3(200, 1.3, 0), Vector3(-300, 0.3, 120), world2.fish_spots[0][0], Vector3(world2.SHORE_X + 30, 0.3, 40)]:
			if frames == 4:
				player.global_position = spot
				print("SURF ", spot, " ", _surface())
	if v == "siren":
		if frames == 4:
			var pc = _spawn_car(my_car.global_position + Vector3(0, 0, 10), 0.0, Color.WHITE, true)
			set_meta("pc", pc)
			player.global_position = pc.door_world()
		if frames == 6:
			_toggle_car()
		if frames == 40:
			_toggle_siren()
		if frames % 10 == 0:
			print("SIR ", frames, " veh=", player.vehicle != null, " avail=", hud.siren_avail, " on=", hud.siren_on, " tgt=", snappedf(audio.sir_target, 0.01), " btn=", hud.buttons.has("siren"))
	if v == "coast2":
		if frames > 3:
			player.global_position = Vector3(float(OS.get_environment("CX")) if OS.get_environment("CX") != "" else 60.0, 1.4, world2.ISL_Z1 + 4.0)
			cam_yaw = PI + 0.6
			cam_pitch = 0.25
	if v == "aimcar":
		if frames == 4:
			combat.weapon = "pistol"
			combat._equip()
			hud.aim = true
			var a = traffic_sys.agents.filter(func(x): return x.car.kind == "sedan" or x.car.kind == "hatch")[0]
			set_meta("ac", a.car)
			traffic_sys.rng.seed = 2
		if frames > 4 and frames < 40:
			var c = get_meta("ac")
			player.global_position = c.global_position + c.global_transform.basis.z * 9.0 + Vector3(0, 0.3, 0)
			var to: Vector3 = c.global_position - player.global_position
			cam_yaw = atan2(to.x, to.z) + PI
			cam_pitch = -0.05
		if frames % 5 == 0:
			var c2 = get_meta("ac")
			var ag: Dictionary = traffic_sys._agent_of(c2)
			print("ACR ", frames, " mode=", ag.get("mode", "-"), " agent=", not ag.is_empty(), " handsup=", peds.filter(func(q): return is_instance_valid(q) and q.mode == "handsup").size(), " spd=", snappedf(c2.linear_velocity.length(), 0.1))
	if v == "soak":
		if frames == 4:
			god = false
		if frames > 10 and frames < 330 and frames % 6 == 0:
			var ang := frames * 0.7
			var at: Vector3 = player.global_position + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(8.0, 30.0)
			var tgt = null
			for c in cars:
				if is_instance_valid(c) and not c.get("dead") and c != player.vehicle and c.global_position.distance_to(player.global_position) < 70.0:
					tgt = c
					break
			if tgt and frames % 12 == 0:
				at = tgt.global_position
			explode_at(at + Vector3(0, 0.5, 0), 6.0, 160.0)
			hp = 100.0
			for i in 3:
				var pi = rng.randi() % city.props.size()
				city.break_prop(pi, Vector3(4, 0, 0))
		if frames == 340:
			combat.kill_now()
		if frames == 5 or frames == 425:
			var hist := {}
			for n in find_children("*", "", true, false):
				var k2: String = n.get_class() + ("@root" if n.get_parent() == self else "")
				hist[k2] = hist.get(k2, 0) + 1
			if frames == 5:
				set_meta("h5", hist)
			else:
				var h5: Dictionary = get_meta("h5")
				for k3 in hist:
					if hist[k3] != h5.get(k3, 0):
						print("HDIFF ", k3, " ", h5.get(k3, 0), " -> ", hist[k3])
				for k3 in h5:
					if not hist.has(k3):
						print("HDIFF ", k3, " ", h5[k3], " -> 0")
		if frames in [5, 100, 200, 330, 345, 400] or (frames > 345 and frames % 25 == 0):
			var rb := 0
			for n in get_tree().get_nodes_in_group("tmp"):
				if n is RigidBody3D:
					rb += 1
			var parts := 0
			for n in find_children("*", "CPUParticles3D", true, false):
				if n.emitting:
					parts += 1
			print("SOAK ", frames, " nodes=", get_tree().get_node_count(), " tmp=", get_tree().get_nodes_in_group("tmp").size(), " rigid=", rb, " emit=", parts, " cars=", cars.filter(func(c): return is_instance_valid(c)).size(), " wrecks=", cars.filter(func(c): return is_instance_valid(c) and c.get("dead")).size(), " peds=", peds.filter(func(q): return is_instance_valid(q) and not q.down).size(), " agents=", traffic_sys.agents.size(), " props_down=", city.props.filter(func(x): return not x.alive).size(), " dc=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " dead=", combat.dead, " wanted=", wanted)
	if v == "dcwho2" and frames == 14:
		# (Lote 57) só o que a câmera vê (frustum + distância de visibilidade); conta superfícies = draw calls
		var planes: Array = cam.get_frustum()
		var cp: Vector3 = cam.global_position
		var agg := {}
		var shd := {}
		var tot := 0
		var tots := 0
		for n in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
			var gi: GeometryInstance3D = n
			if not gi.is_visible_in_tree() or not (gi.layers & cam.cull_mask):
				continue
			var ab: AABB = gi.global_transform * gi.get_aabb()
			var inside := true
			for pl in planes:
				var pp: Plane = pl
				var c := ab.get_center()
				var e := ab.size * 0.5
				var r := absf(pp.normal.x) * e.x + absf(pp.normal.y) * e.y + absf(pp.normal.z) * e.z
				if pp.distance_to(c) > r:
					inside = false
					break
			var dd: float = cp.distance_to(ab.get_center()) - ab.size.length() * 0.5
			if gi.visibility_range_end > 0.0 and dd > gi.visibility_range_end:
				inside = false
			if gi.visibility_range_begin > 0.0 and dd < gi.visibility_range_begin - 4.0:
				inside = false
			var surf := 1
			if gi is MeshInstance3D and gi.mesh:
				surf = gi.mesh.get_surface_count()
			var o: Node = gi
			var path := ""
			while o != null and o != self and o != get_tree().root:
				if o is Car or o.get_script() == Arcade:
					path = "car"
					break
				if o is Humanoid:
					path = "person"
					break
				o = o.get_parent()
			if path == "":
				path = str(gi.get_parent().name) + "/" + gi.get_class() + "/" + (str(gi.name).left(14))
			var shadow_only: bool = gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			if shadow_only:
				if cp.distance_to(ab.get_center()) - ab.size.length() * 0.5 < 75.0:
					shd[path] = shd.get(path, 0) + surf
				continue
			if not inside:
				continue
			agg[path] = agg.get(path, 0) + surf
			tot += surf
			if OS.get_environment("DCCITY") != "" and (gi.get_parent() == city or str(gi.get_parent().name).begins_with(OS.get_environment("DCCITY"))) and gi is MeshInstance3D:
				var mn := ""
				for si2 in surf:
					var mm2: Material = gi.get_active_material(si2)
					mn += (mm2.resource_name if mm2 else "null") + mm2.get_class().left(6) + ("" if not (mm2 is StandardMaterial3D) else ("/vc" if mm2.vertex_color_use_as_albedo else "") + ("/t" if mm2.albedo_texture else "")) + ","
				print("DCC ", gi.get_parent().name, " sz=", ab.size.snapped(Vector3.ONE), " c=", ab.get_center().snapped(Vector3.ONE), " s=", surf, " ", gi.mesh.resource_name if gi.mesh else "", " m=", mn.left(160))
		if OS.get_environment("DCMAT") != "":
			var mt := {}
			for n2 in city.get_children():
				if n2 is MeshInstance3D and n2.mesh and n2.is_visible_in_tree() and n2.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
					for si in n2.mesh.get_surface_count():
						var m2: Material = n2.get_active_material(si)
						var k2 := "null"
						if m2 is StandardMaterial3D:
							var sm: StandardMaterial3D = m2
							k2 = "%s tex=%s vc=%s a=%d emi=%s cull=%d tri=%s" % [sm.resource_name, sm.albedo_texture != null, sm.vertex_color_use_as_albedo, sm.transparency, sm.emission_enabled, sm.cull_mode, sm.uv1_triplanar]
						elif m2:
							k2 = m2.get_class()
						mt[k2] = mt.get(k2, 0) + 1
			var km: Array = mt.keys()
			km.sort_custom(func(a, b): return mt[a] > mt[b])
			print("DCM materials=", km.size())
			for k in km:
				print("DCM ", mt[k], " ", k)
		print("DC2 visible_surfaces=", tot, " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		var ks: Array = agg.keys()
		ks.sort_custom(func(a, b): return agg[a] > agg[b])
		for k in ks.slice(0, 30):
			print("DC2 ", k, " ", agg[k])
		var ks2: Array = shd.keys()
		ks2.sort_custom(func(a, b): return shd[a] > shd[b])
		for k in ks2.slice(0, 10):
			print("DC2SH ", k, " ", shd[k])
	if v == "dcwho2" and frames == 10:
		var sp9: Array = [Vector3(0, 0.3, -32), 0.0]
		if OS.get_environment("DCPOS") != "":
			var q9 := OS.get_environment("DCPOS").split(",")
			sp9 = [Vector3(float(q9[0]), 0.3, float(q9[1])), float(q9[2]) if q9.size() > 2 else 0.0]
		player.global_position = sp9[0]
		cam_yaw = sp9[1]
		cam_pitch = -0.15
	if v == "dcwho" and frames == 14:
		# quem são as instâncias visíveis (cada uma = 1+ draw call)
		var cnt := {}
		var tot := 0
		for n in find_children("*", "GeometryInstance3D", true, false):
			if not n.is_visible_in_tree():
				continue
			var o: Node = n
			while o.get_parent() != self and o.get_parent() != null:
				o = o.get_parent()
			var top := str(o.name) if not (o is Car or o.get_script() == Arcade or o.get_script() == Ped or o.get_script() == Cop) else ("car" if (o is Car or o.get_script() == Arcade) else "person")
			var key := top + ":" + n.get_class()
			cnt[key] = cnt.get(key, 0) + 1
			tot += 1
		var ks := cnt.keys()
		ks.sort_custom(func(a, b): return cnt[a] > cnt[b])
		print("DCW total_instances=", tot)
		var cc := {}
		for n in city.find_children("*", "MeshInstance3D", true, false):
			var k2: String = n.mesh.get_class() + "|" + (n.get_parent().get_class() if n.get_parent() != city else "city") + "|" + ("vc" if n.material_override and n.material_override.vertex_color_use_as_albedo else "m")
			cc[k2] = cc.get(k2, 0) + 1
		print("DCW city_breakdown ", cc)
		var c3 := {}
		for n in city.get_children():
			if n is MeshInstance3D and n.material_override is StandardMaterial3D and not n.material_override.vertex_color_use_as_albedo:
				var m: StandardMaterial3D = n.material_override
				var k3 := ("emi " if m.emission_enabled else "") + ("alpha " if m.transparency != 0 else "") + ("tex " if m.albedo_texture else "") + ("emitex " if m.emission_texture else "")
				c3[k3] = c3.get(k3, 0) + 1
		print("DCW city_m ", c3)
		for k in ks.slice(0, 25):
			print("DCW ", k, " ", cnt[k])
	if v == "geoprof" and frames == 12:
		var tri_of := func(m: Mesh) -> int:
			var t := 0
			if m == null:
				return 0
			for si in m.get_surface_count():
				var arr := m.surface_get_arrays(si)
				var ix = arr[Mesh.ARRAY_INDEX]
				t += (ix.size() if ix != null and ix.size() > 0 else arr[Mesh.ARRAY_VERTEX].size()) / 3
			return t
		var groups := {}
		var cache := {}
		for n in find_children("*", "", true, false):
			var tris := 0
			var key := ""
			if n is MultiMeshInstance3D and n.multimesh:
				var mm: MultiMesh = n.multimesh
				var mt: int = cache.get(mm.mesh, -1)
				if mt < 0:
					mt = tri_of.call(mm.mesh)
					cache[mm.mesh] = mt
				tris = mt * mm.visible_instance_count if mm.visible_instance_count >= 0 else mt * mm.instance_count
				key = "MM:" + str(n.get_parent().name) + "/" + str(n.name) + " x" + str(mm.instance_count)
			elif n is MeshInstance3D and n.mesh:
				var mt2: int = cache.get(n.mesh, -1)
				if mt2 < 0:
					mt2 = tri_of.call(n.mesh)
					cache[n.mesh] = mt2
				tris = mt2
				var o: Node = n
				var top := ""
				while o != null and o.get_parent() != self:
					o = o.get_parent()
				top = str(o.name) if o else "?"
				if o is Car or (o and o.get_script() == Arcade):
					top = "VEHICLES"
				elif o and (o.get_script() == Ped or o.get_script() == Cop or o is Humanoid):
					top = "PEOPLE"
				key = top
			else:
				continue
			if not groups.has(key):
				groups[key] = [0, 0]
			groups[key][0] += tris
			groups[key][1] += 1
		var keys := groups.keys()
		keys.sort_custom(func(a, b): return groups[a][0] > groups[b][0])
		var tot := 0
		for k in keys:
			tot += groups[k][0]
		print("GEO total_tris=", tot, " nodes=", get_tree().get_node_count())
		for k in keys.slice(0, 30):
			print("GEO ", k.left(60), " tris=", groups[k][0], " meshes=", groups[k][1])
	if v in ["mmhouses", "mmhouses2"]:
		if frames == 4:
			player.global_position = Vector3(60.0, 0.3, 330.0) if v == "mmhouses" else Vector3(-60.0, 0.3, -330.0)
			cam_yaw = PI
		if frames == 20 and v == "mmhouses2":
			hud.open_map()
			hud.map_zoom = 2.5
			hud.map_pan = Vector2(60.0, 330.0)
	if v == "hillwalk":
		if frames == 4:
			player.global_position = Vector3(-110.0, 0.5, 385.0)
			cam_yaw = PI * 0.5
		if frames > 6:
			hud.joy = Vector2(0, -1)
			cam_yaw = PI * 0.5
		if frames % 8 == 0:
			print("HILL ", frames, " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " ground_h=", snappedf(city.hill_h(player.global_position.x, player.global_position.z), 0.1))
	if v in ["bridgedrive", "viaductdrive", "tundrive"]:
		if frames == 4:
			var st0: Vector3 = Vector3(210.0, 0.8, -395.0) if v == "bridgedrive" else (Vector3(-125.5, 0.8, 300.0) if v == "tundrive" else Vector3(-235.0, 0.8, -332.6))
			var yaw0: float = PI if v in ["bridgedrive", "tundrive"] else PI * 0.5
			var bc = _spawn_car(st0, yaw0, Color.RED, false, "sedan")
			player.global_position = bc.global_position
			vehanim.cancel()
			finish_enter(bc)
		if player.vehicle and frames > 6:
			player.vehicle.throttle = 1.0
			player.vehicle.steer_in = 0.0
		if frames == 70 and player.vehicle:
			var c0 = player.vehicle
			for k in player.vehicle.get_colliding_bodies():
				print("BRG touching ", k, " ", k.get_class(), " at ", k.global_position.snapped(Vector3.ONE))
			for hh in [0.3, 0.8, 1.5]:
				var fw: Vector3 = c0.global_transform.basis.z
				var q := PhysicsRayQueryParameters3D.create(c0.global_position + Vector3(0, hh, 0), c0.global_position + Vector3(0, hh, 0) + fw * 4.0, 1)
				q.exclude = [c0.get_rid()]
				var r := get_world_3d().direct_space_state.intersect_ray(q)
				print("BRG ray h=", hh, " ", (str(r.collider) + " " + str(r.position.snapped(Vector3.ONE * 0.1)) + " shape=" + str(r.shape)) if not r.is_empty() else "-")
		if frames % 6 == 0 and player.vehicle:
			print("BRG ", frames, " pos=", player.vehicle.global_position.snapped(Vector3.ONE * 0.1), " spd=", snappedf(player.vehicle.linear_velocity.length(), 0.1), " hp=", snappedf(float(player.vehicle.get("hp")), 0.1), " cam=", cam.global_position.snapped(Vector3.ONE * 0.1))
	if v == "physprof2" and frames == 500:
		var pr2: Dictionary = get_meta("pp", {})
		for k in pr2:
			if k != "n":
				print("PHY2 ", k, " us=", pr2[k] / pr2.n)
		print("PHY2 ticks=", pr2.n, " physics_ms=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01))
	if v == "prof2":
		# perfil de CPU dirigindo: a cada 120 quadros desliga mais um sistema (rodar com --headless --fixed-fps 40)
		if frames == 4:
			var pc = _spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color.RED, false, "sedan")
			player.global_position = pc.global_position
			vehanim.cancel()
			finish_enter(pc)
		if player.vehicle and frames > 6:
			var vv: float = player.vehicle.linear_velocity.length()
			player.vehicle.throttle = 0.6 if vv < 11.0 else 0.0
			player.vehicle.steer_in = 0.0
		if frames == 199:
			var cnt := {}
			for n in find_children("*", "", true, false):
				var on: bool = n.can_process()
				var sc = n.get_script()
				var k: String = (sc.resource_path.get_file() if sc else n.get_class())
				if not (n.is_processing() or n.is_physics_processing()):
					continue
				if not on:
					k = "zz_off:" + k
				cnt[k] = cnt.get(k, 0) + 1
			var ks := cnt.keys()
			ks.sort_custom(func(x, y): return cnt[x] > cnt[y])
			for k in ks.slice(0, 40):
				print("AWK ", k, " ", cnt[k])
			var ac := 0
			for c in cars:
				if c is RigidBody3D and not c.freeze and not c.sleeping and c.can_process(): ac += 1
			print("AWK cars_awake ", ac, "/", cars.size(), " body_count ", Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
		var st4 := ["base", "-places_estate_club_collect", "-dogs", "-weather", "-voices", "-music", "-daynight", "-hud", "-islets_airport_base", "-incidents_gangs", "-police", "-peds", "-traffic", "-humanoids", "-cars"]
		var w4 := 120
		var i4: int = (frames - 200) / w4
		if frames >= 200 and i4 < st4.size():
			var f4: int = (frames - 200) % w4
			if f4 >= 10:
				var a6: Array = get_meta("p4", [0.0, 0])
				var now2 := Time.get_ticks_usec()
				a6[0] += (now2 - int(get_meta("lt4", now2))) / 1000.0
				a6[1] += 1
				set_meta("p4", a6)
			set_meta("lt4", Time.get_ticks_usec())
			if f4 == w4 - 1:
				var a7: Array = get_meta("p4")
				print("PRF ", st4[i4], " frame_ms=", snappedf(a7[0] / a7[1], 0.01), " nodes=", get_tree().get_node_count(), " peds=", peds.size(), " cars=", cars.size())
				set_meta("p4", [0.0, 0])
				var nx2: String = st4[i4 + 1] if i4 + 1 < st4.size() else ""
				var off := func(n): if n != null and is_instance_valid(n): n.process_mode = Node.PROCESS_MODE_DISABLED
				match nx2:
					"-places_estate_club_collect":
						off.call(places); off.call(estate); off.call(club_sys); off.call(collect)
					"-dogs": off.call(dogs)
					"-weather": off.call(weather)
					"-voices": off.call(voices)
					"-music": off.call(music)
					"-daynight": off.call(daynight)
					"-hud": off.call(hud)
					"-islets_airport_base":
						off.call(islets); off.call(airport); off.call(armybase)
					"-incidents_gangs":
						off.call(incidents); off.call(gangs)
					"-police": off.call(police)
					"-peds":
						for q in peds: off.call(q)
					"-traffic": off.call(traffic_sys)
					"-humanoids":
						for h in find_children("*", "Node3D", true, false):
							if h.has_method("ragdoll") and h != player.body: off.call(h)
					"-cars":
						for c in cars:
							if c != player.vehicle: off.call(c)
	if v == "susp":
		# suspensão: 4 sedãs com Original/Esportiva/Rebaixada/Elevada + um que cai de 1,2 m (molas)
		if frames == 10:
			player.global_position = Vector3(-64, 0.3, 30)
			cam_yaw = 1.6
			cam_pitch = -0.1
			for i in 5:
				var cs = _spawn_car(Vector3(-76.0 - i * 6.0, 0.8 + (1.2 if i == 4 else 0.0), 38.0), PI * 0.5, Color(0.7, 0.2, 0.2), false, OS.get_environment("SUSPK") if OS.get_environment("SUSPK") != "" else "sedan")
				cs.set_meta("st", i)
				if i < 4:
					TUNING._susp(cs, i)
		if frames >= 12 and frames % 6 == 0 and frames < 160:
			var line := "SUSP %d" % frames
			for cs2 in cars:
				if is_instance_valid(cs2) and cs2.has_meta("st"):
					var w0 = cs2.wheels[0]
					var bmin := 99.0
					for mi9 in cs2.model_root.find_children("*", "MeshInstance3D", true, false):
						if mi9.visible and mi9.mesh != null and mi9.name != "lod":
							var ab: AABB = mi9.global_transform * mi9.get_aabb()
							bmin = minf(bmin, ab.position.y)
					line += " | %d y=%.3f rest=%.2f c=%s body=%.3f wb=%.3f" % [cs2.get_meta("st"), cs2.global_position.y, w0.wheel_rest_length, w0.is_in_contact(), bmin, w0.global_position.y - w0.wheel_radius]
			print(line)
	if v == "midlod":
		# LOD intermediário dos carros: mesma vista com e sem (draw calls + fotos para comparar)
		if frames == 10:
			player.global_position = Vector3(-64, 0.3, 40)
			cam_yaw = 1.6
			cam_pitch = -0.12
			var kinds3 := ["sedan", "hatch", "suv", "pickup", "van", "offroad", "super", "sport", "police", "taxi", "truck"]
			for i in kinds3.size():
				var cc3 = _spawn_car(Vector3(-78.0 - i * 5.5, 0.8, 40.0 + (i % 3 - 1) * 3.5), 0.5 * i, Color.from_hsv(i / 11.0, 0.7, 0.8), false, kinds3[i])
				if i == 2 and cc3.has_method("break_glass"):
					set_meta("dmgcar", cc3)
		if frames == 40 and has_meta("dmgcar"):
			var dcar = get_meta("dmgcar")
			dcar._impact_at(Vector3(0, 0, 1), 18.0)
		if frames == 52:
			Engine.time_scale = 0.0
		if frames == 56 or frames == 66:
			for c4 in cars:
				if is_instance_valid(c4) and c4.has_method("_mid_tick"):
					c4._mid_chk = 0.0
					c4._mid_tick(0.0)
		if frames == 57:
			for c5 in cars:
				if is_instance_valid(c5) and c5.get("_mid_on") and c5.kind in ["pickup", "hatch"]:
					print("MDB car ", c5.kind, " paint=", c5.paint_c.to_html())
					for mi in c5._mid_parts:
						var mo = mi.material_override
						var fmt: int = mi.mesh.surface_get_format(0)
						print("MDB  part ", mi.get_parent().name, "/", mi.name, " vis=", mi.is_visible_in_tree(), " ovr=", (mo.albedo_color.to_html() if mo is BaseMaterial3D else str(mo)), " col=", (fmt & Mesh.ARRAY_FORMAT_COLOR) != 0, " surf=", mi.mesh.get_surface_count(), " smat=", mi.mesh.surface_get_material(0))
					for mi in c5._mid_parts:
						var ar = mi.mesh.surface_get_arrays(0)
						print("MDB  pv ", mi.get_parent().name, "/", mi.name, " v=", ar[Mesh.ARRAY_VERTEX].size(), " i=", (ar[Mesh.ARRAY_INDEX].size() if ar[Mesh.ARRAY_INDEX] != null else -1), " fmt=", mi.mesh.surface_get_format(0), " xf=", c5._mid_local(mi).origin, " layers=", mi.layers, " vr=", mi.visibility_range_end)
					var am: ArrayMesh = c5._mid.mesh
					for si in am.get_surface_count():
						var ar2 = am.surface_get_arrays(si)
						print("MDB  ms ", si, " v=", ar2[Mesh.ARRAY_VERTEX].size(), " i=", (ar2[Mesh.ARRAY_INDEX].size() if ar2[Mesh.ARRAY_INDEX] != null else -1), " fmt=", am.surface_get_format(si))
						var sm = am.surface_get_material(si)
						print("MDB  mid ", si, " ", (sm.albedo_color.to_html() if sm is BaseMaterial3D else str(sm)), " col=", (am.surface_get_format(si) & Mesh.ARRAY_FORMAT_COLOR) != 0, " vc=", (sm.vertex_color_use_as_albedo if sm is BaseMaterial3D else false))
		if frames == 59:
			for c6 in cars:
				if is_instance_valid(c6) and c6.get("_mid_on") != null:
					var d6: float = cam.global_position.distance_to(c6.global_position)
					if d6 < 90.0:
						print("MDD ", c6.kind, " d=", snappedf(d6, 0.1), " mid=", c6._mid_on, " scr=", cam.unproject_position(c6.global_position).round())
		if frames == 60:
			print("MID on draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " objs=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
			get_viewport().get_texture().get_image().save_png(shot.replace(".png", "_on.png"))
			Car.mid_disabled = true
		if frames == 70:
			print("MID off draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " objs=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
			get_viewport().get_texture().get_image().save_png(shot.replace(".png", "_off.png"))
			Engine.time_scale = 1.0
	if v == "carparts" and frames == 30:
		for kd in ["sedan", "moto", "bus"]:
			var cc = _spawn_car(Vector3(10, 0.8, -32), 0.0, Color.RED, false, kd)
			var cnt2 := 0
			for mi in cc.find_children("*", "GeometryInstance3D", true, false):
				cnt2 += 1
				var nm: String = str(mi.get_parent().name) + "/" + str(mi.name)
				var mt = mi.get("material_override")
				var sf: int = mi.mesh.get_surface_count() if mi is MeshInstance3D and mi.mesh else -1
				var mm: String = ""
				if mi is MeshInstance3D and mi.mesh:
					for si in sf:
						var m2 = mi.get_surface_override_material(si) if mi.get_surface_override_material(si) else mi.mesh.surface_get_material(si)
						mm += (str(m2.resource_name if m2 else "null") + str(m2.get_instance_id() % 10000 if m2 else 0) + ",")
				print("CPT ", kd, " ", nm, " ", mi.get_class(), " vis=", mi.visible, " surf=", sf, " ovr=", (mt.get_instance_id() % 10000) if mt else 0, " mats=", mm, " rng=", mi.visibility_range_begin, "-", mi.visibility_range_end, " shadow=", mi.cast_shadow)
			print("CPT ", kd, " total=", cnt2)
	if v == "tprof":
		if frames == 4:
			var pc3 = _spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color.RED, false, "sedan")
			player.global_position = pc3.global_position
			vehanim.cancel()
			finish_enter(pc3)
		if frames == 10 and OS.get_environment("TPWANT") != "":
			god = true
			_raise_wanted(int(OS.get_environment("TPWANT")))
		if frames % 200 == 0 and OS.get_environment("TPWANT") != "":
			print("TPW ", frames, " stars=", wanted, " units=", police.units.size(), " cops=", police.cops.size(), " heli=", police.heli != null, " rb=", police.roadblocks.size())
		if player.vehicle and frames > 6 and OS.get_environment("TPWALK") == "":
			var vv3: float = player.vehicle.linear_velocity.length()
			player.vehicle.throttle = 0.6 if vv3 < 11.0 else 0.0
			player.vehicle.steer_in = 0.0
		if frames == 8 and OS.get_environment("TPWALK") != "":
			var cc = player.vehicle
			vehanim.cancel()
			if cc: cc.throttle = 0.0
			player.global_position = Vector3(0, 0.3, -32)
		# a cada 40 quadros recoleta os nós (quem acorda/dorme muda)
		if frames >= 150 and frames % 40 == 0:
			for g in _tp:
				for n in _tp[g]:
					if is_instance_valid(n) and n.has_meta("tp"):
						n.remove_meta("tp")
						n.process_mode = Node.PROCESS_MODE_INHERIT
			_tp.clear()
			var all: Array = find_children("*", "", true, false)
			for n in all:
				var sc2 = n.get_script()
				if sc2 == null or n == self or n.process_mode == Node.PROCESS_MODE_DISABLED or not n.can_process():
					continue
				if not (n.has_method("_process") or n.has_method("_physics_process")):
					continue
				var g2: String = sc2.resource_path.get_file()
				if n == player.body or (n is Humanoid and n.get_parent() == player):
					g2 = "player_body"
				if not _tp.has(g2): _tp[g2] = []
				_tp[g2].append(n)
			for g in _tp:
				for n in _tp[g]:
					n.set_meta("tp", true)
					n.process_mode = Node.PROCESS_MODE_DISABLED
			if frames == 150:
				_tp_acc.clear()
		if frames == 150 + 40 * 20:
			var ks2 := _tp_acc.keys()
			ks2.sort_custom(func(x, y): return _tp_acc[x][0] > _tp_acc[y][0])
			var tot := 0.0
			for k in ks2:
				var ms: float = _tp_acc[k][0] / 1000.0 / 800.0
				tot += ms
				print("TP ", k, " ms_per_frame=", snappedf(ms, 0.001))
			print("TP total=", snappedf(tot, 0.01), " phys_ms=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01), " proc_ms=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01))
	if v == "abprof":
		# A/B: liga/desliga um grupo a cada 80 quadros (4 janelas por grupo) e compara o tempo real por quadro
		if frames == 4:
			var pc2 = _spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color.RED, false, "sedan")
			player.global_position = pc2.global_position
			vehanim.cancel()
			finish_enter(pc2)
			if OS.get_environment("ABWALK") != "":
				player.global_position = Vector3(0, 0.3, -32)
		if player.vehicle and frames > 6:
			var vv2: float = player.vehicle.linear_velocity.length()
			player.vehicle.throttle = 0.6 if vv2 < 11.0 else 0.0
			player.vehicle.steer_in = 0.0
		var gl: PackedStringArray = OS.get_environment("ABG").split(",")
		var wn := 80
		var k0: int = (frames - 200) / wn
		var gi: int = k0 / 4
		if frames >= 200 and gi < gl.size():
			var fq: int = (frames - 200) % wn
			var off_now: bool = k0 % 2 == 1
			if fq >= 8:
				var key := gl[gi] + ("_off" if off_now else "_on")
				var acc3: Dictionary = get_meta("ab", {})
				var now3 := Time.get_ticks_usec()
				var e: Array = acc3.get(key, [0.0, 0])
				e[0] += (now3 - int(get_meta("lt5", now3))) / 1000.0
				e[1] += 1
				acc3[key] = e
				set_meta("ab", acc3)
			set_meta("lt5", Time.get_ticks_usec())
			if fq == wn - 1:
				var turn_off: bool = not off_now and (k0 % 4) < 3
				_ab_set(gl[gi], turn_off)
				if k0 % 4 == 3:
					var acc4: Dictionary = get_meta("ab")
					var on: Array = acc4[gl[gi] + "_on"]
					var of: Array = acc4[gl[gi] + "_off"]
					print("AB ", gl[gi], " on=", snappedf(on[0] / on[1], 0.01), " off=", snappedf(of[0] / of[1], 0.01), " gain=", snappedf(on[0] / on[1] - of[0] / of[1], 0.01))
	if v == "physprof":
		var st3 := ["base", "-gang", "-cops", "-peds", "-traffic_ai", "-parked_cars", "-all_cars", "-player", "-sea", "-mainphys", "-ragdolls"]
		var w3 := 120
		var i3: int = (frames - 300) / w3
		if frames >= 300 and i3 < st3.size():
			var f3: int = (frames - 300) % w3
			if f3 >= 10:
				var a4: Array = get_meta("p3", [0.0, 0.0, 0])
				var now := Time.get_ticks_usec()
				a4[0] += (now - int(get_meta("lt", now))) / 1000.0
				a4[2] += 1
				set_meta("p3", a4)
			set_meta("lt", Time.get_ticks_usec())
			if f3 == w3 - 1:
				var a5: Array = get_meta("p3")
				print("PHY ", st3[i3], " frame_ms=", snappedf(a5[0] / a5[2], 0.01), " active=", Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), " pairs=", Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS))
				set_meta("p3", [0.0, 0.0, 0])
				var nx: String = st3[i3 + 1] if i3 + 1 < st3.size() else ""
				match nx:
					"-gang":
						for q in gangs.alive(): q.process_mode = Node.PROCESS_MODE_DISABLED
					"-cops":
						for q in police.cops + police.patrol_cops:
							if is_instance_valid(q): q.process_mode = Node.PROCESS_MODE_DISABLED
					"-peds":
						for q in peds: q.process_mode = Node.PROCESS_MODE_DISABLED
					"-traffic_ai": traffic_sys.process_mode = Node.PROCESS_MODE_DISABLED
					"-parked_cars":
						for c in cars:
							if is_instance_valid(c) and not traffic_sys.is_agent(c): c.process_mode = Node.PROCESS_MODE_DISABLED
					"-all_cars":
						for c in cars:
							if is_instance_valid(c): c.process_mode = Node.PROCESS_MODE_DISABLED
					"-player": player.process_mode = Node.PROCESS_MODE_DISABLED
					"-sea": sea.process_mode = Node.PROCESS_MODE_DISABLED
					"-mainphys": set_physics_process(false)
					"-ragdolls":
						for n in get_tree().get_nodes_in_group("tmp"):
							n.process_mode = Node.PROCESS_MODE_DISABLED
						print("PHY nodes_with_physics: ", _count_phys())
	if v == "cpuprof2":
		var steps2 := ["base", "-combat", "-audio", "-peds", "-police_gangs_missions", "-hud", "-daynight", "-world2", "-sea", "-traffic", "base2"]
		var w := 30
		var si3: int = (frames - 60) / w
		if frames >= 60 and si3 < steps2.size():
			var f2: int = (frames - 60) % w
			if f2 >= 8:
				var acc3: Array = get_meta("c2", [0.0, 0])
				acc3[0] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
				acc3[1] += 1
				set_meta("c2", acc3)
			if f2 == w - 1:
				var a3: Array = get_meta("c2")
				print("CPU2 ", steps2[si3], " process_ms=", snappedf(a3[0] / a3[1], 0.1))
				set_meta("c2", [0.0, 0])
				var nxt: String = steps2[si3 + 1] if si3 + 1 < steps2.size() else ""
				match nxt:
					"-hud": hud.set_process(false); hud.root.visible = false
					"-peds":
						for q in peds: q.set_process(false)
					"-audio": audio.set_process(false)
					"-daynight": daynight.set_process(false)
					"-world2": world2.set_process(false)
					"-sea": sea.set_process(false); sea.set_physics_process(false)
					"-traffic": traffic_sys.set_physics_process(false)
					"-police_gangs_missions": set_meta("skip_pgm", true)
					"-combat": combat.set_process(false)
					"base2":
						set_process(false)
	if v == "cpuprof":
		if frames == 4:
			player.global_position = Vector3(-64, 0.3, 40)
		if frames >= 400 and frames < 520:
			var acc: Array = get_meta("cacc", [0.0, 0.0, 0])
			acc[0] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			acc[1] += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			acc[2] += 1
			set_meta("cacc", acc)
		if frames == 520:
			var a2: Array = get_meta("cacc")
			print("CPU pending_audio=", audio._pending.size(), " process_ms=", snappedf(a2[0] / a2[2], 0.1), " physics_ms=", snappedf(a2[1] / a2[2], 0.1), " active_bodies=", Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), " pairs=", Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), " islands=", Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT), " nodes=", get_tree().get_node_count(), " cars=", cars.size(), " frozen=", cars.filter(func(c): return c is VehicleBody3D and c.freeze).size(), " peds=", peds.size(), " cops=", police.cops.size())
			var tm: Dictionary = get_meta("prof", {})
			var ks := tm.keys()
			ks.sort_custom(func(x, y): return tm[x] > tm[y])
			for k in ks:
				print("CPU sect ", k, " ms=", snappedf(tm[k] / 60.0, 0.01))
	if v == "primprof":
		# liga/desliga grupos e mede os triângulos do quadro
		var steps := ["all", "noshadow", "nocars", "nopeds", "nomm", "nocity", "noworld2", "nosea"]
		var si2: int = (frames - 10) / 8
		if frames == 10:
			player.global_position = Vector3(-64, 0.3, 40)
			cam_yaw = 1.6
			cam_pitch = -0.15
		if frames >= 10 and si2 < steps.size() and (frames - 10) % 8 == 6:
			print("PRIM ", steps[si2], " prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			match steps[si2]:
				"all": sun.shadow_enabled = false
				"noshadow":
					for c in cars: c.visible = false
				"nocars":
					for q in peds: q.visible = false
					for cp in police.cops: if is_instance_valid(cp): cp.visible = false
				"nopeds":
					for n in find_children("*", "MultiMeshInstance3D", true, false): n.visible = false
				"nomm": city.visible = false
				"nocity": world2.visible = false
				"noworld2": sea.visible = false
	if v == "bench2":
		# CPU do servidor de renderização (preparo do quadro / culling + envio) com grupos desligados
		var st5 := ["all", "noshadow", "nocars", "nopeople", "nomm", "nocity", "noworld2"]
		if OS.get_environment("B2ALT") != "":
			st5 = ["all", "nocars", "all2", "nocars2", "all3", "nopeople", "all4", "noworld2", "all5"]
		var w5 := 30
		if frames == 10:
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
			var sp: Array = [[Vector3(0, 0.3, -32), 0.0], [Vector3(-64, 0.3, 40), 1.6]][int(OS.get_environment("B2SPOT")) if OS.get_environment("B2SPOT") != "" else 0]
			player.global_position = sp[0]
			cam_yaw = sp[1]
			cam_pitch = -0.15
		var i5: int = (frames - 20) / w5
		if frames >= 20 and i5 < st5.size():
			var f5: int = (frames - 20) % w5
			if f5 >= 10:
				var a8: Array = get_meta("b2", [0.0, 0.0, 0, 0, 0])
				a8[0] += RenderingServer.get_frame_setup_time_cpu()
				a8[1] += RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())
				a8[2] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
				a8[3] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
				a8[4] += 1
				set_meta("b2", a8)
			if f5 == w5 - 1:
				var a9: Array = get_meta("b2")
				print("B2 ", st5[i5], " setup_ms=", snappedf(a9[0] / a9[4], 0.01), " render_cpu_ms=", snappedf(a9[1] / a9[4], 0.01), " objs=", a9[2] / a9[4], " draws=", a9[3] / a9[4])
				set_meta("b2", [0.0, 0.0, 0, 0, 0])
				if OS.get_environment("B2W2") != "":
					# esconde os filhos do world2 em fatias e mede
					var kids: Array = world2.get_children().filter(func(k): return k is Node3D)
					if i5 == 0:
						print("B2W2 kids=", kids.size())
						var ty := {}
						for k in kids:
							var key: String = k.get_class() + ":" + (k.mesh.get_class() if k is MeshInstance3D and k.mesh else "")
							ty[key] = ty.get(key, 0) + 1
						print("B2W2 types ", ty)
					var ch: int = ceili(kids.size() / 6.0)
					for j in kids.size():
						kids[j].visible = not (j / ch == i5)
				elif OS.get_environment("B2ALT") != "":
					var nx5: String = st5[i5 + 1] if i5 + 1 < st5.size() else ""
					for c in cars: c.visible = not nx5.begins_with("nocars")
					for n in find_children("*", "Node3D", true, false):
						if n is Humanoid and n != player.body and n.get_parent() is not Car: n.visible = not nx5.begins_with("nopeople")
					world2.visible = not nx5.begins_with("noworld2")
				elif true:
					match st5[i5]:
						"all": sun.shadow_enabled = false
						"noshadow":
							for c in cars: c.visible = false
						"nocars":
							for n in find_children("*", "Node3D", true, false):
								if n is Humanoid and n != player.body: n.visible = false
						"nopeople":
							for n in find_children("*", "MultiMeshInstance3D", true, false): n.visible = false
						"nomm": city.visible = false
						"nocity": world2.visible = false
				match "":
					"all": sun.shadow_enabled = false
					"noshadow":
						for c in cars: c.visible = false
					"nocars":
						for n in find_children("*", "Node3D", true, false):
							if n is Humanoid and n != player.body: n.visible = false
					"nopeople":
						for n in find_children("*", "MultiMeshInstance3D", true, false): n.visible = false
					"nomm": city.visible = false
					"nocity": world2.visible = false
	if v == "bench":
		var spots := [[Vector3(0, 0.3, -32), 0.0], [Vector3(-64, 0.3, 40), 1.6], [Vector3(120, 0.3, -96), 3.1], [Vector3(250, 1.3, 30), -1.57], [Vector3(-40, 0.3, 230), 0.8], [Vector3(60, 0.3, 140), 2.4]]
		if OS.get_environment("BVILA") != "":
			spots = [[Vector3(205, 0.3, -542), 0.0], [Vector3(205, 0.3, -542), 1.57], [Vector3(205, 0.3, -542), 3.14], [Vector3(160, 0.3, -600), -1.57], [Vector3(250, 0.3, -620), 0.8], [Vector3(210, 0.3, -500), 0.0]]
		if frames == 6 and OS.get_environment("BNOSH") == "1" and sun:
			sun.shadow_enabled = false
		if frames == 8 and OS.get_environment("BSHOFF") != "":
			var cat := OS.get_environment("BSHOFF")
			var cnt := 0
			for gi in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
				var a: Node = gi
				var c := "other"
				while a != null:
					if a.get("model_root") != null:
						c = "cars"; break
					if a.has_method("set_far"):
						c = "peds"; break
					if a == city:
						c = "city"; break
					a = a.get_parent()
				if c == cat:
					gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					cnt += 1
			print("BSHOFF ", cat, " ", cnt)
		if frames >= 8 and OS.get_environment("BHIDE") != "" and frames % 7 == 1:
			var hc := OS.get_environment("BHIDE")
			for gi in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
				var a: Node = gi
				var c := "other"
				while a != null:
					if a.get("model_root") != null:
						c = "cars"; break
					if a.has_method("set_far"):
						c = "peds"; break
					if a == city:
						c = "city"; break
					if a == world2:
						c = "world2"; break
					a = a.get_parent()
				if c == hc:
					gi.visible = false
		if frames == 9 and OS.get_environment("BSHLIST") == "1":
			var cam3 := get_viewport().get_camera_3d()
			var agg := {}
			for gi in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
				var mi: GeometryInstance3D = gi
				var msh: Mesh = mi.mesh if mi is MeshInstance3D else (mi.multimesh.mesh if mi is MultiMeshInstance3D and mi.multimesh else null)
				var mult: int = mi.multimesh.instance_count if mi is MultiMeshInstance3D and mi.multimesh else 1
				if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or msh == null or not mi.is_visible_in_tree():
					continue
				var a: Node = mi
				var top: Node = mi
				var c := "other"
				while a != null and a != self:
					if a.get("model_root") != null:
						c = "cars"; break
					if a.has_method("set_far"):
						c = "peds"; break
					top = a
					a = a.get_parent()
				if c != "other":
					continue
				var aabb: AABB = mi.global_transform * mi.get_aabb()
				var tri := 0
				var am: ArrayMesh = msh as ArrayMesh
				if am:
					for si in am.get_surface_count():
						tri += am.surface_get_array_index_len(si) / 3 if am.surface_get_array_index_len(si) > 0 else am.surface_get_array_len(si) / 3
				tri *= mult
				if cam3 and aabb.get_center().distance_to(cam3.global_position) > 120.0 + aabb.size.length() * 0.5:
					continue
				var scr = top.get_script()
				var k: String = (scr.resource_path.get_file() if scr else str(top.name)) + "/" + str(mi.get_parent().name).left(14) + "/" + str(mi.name).left(12) + " " + (msh.resource_name if msh else "") + " " + str(msh.get_class()) + " y=" + str(int(aabb.position.y)) + ".." + str(int(aabb.end.y)) + " sz=" + str(int(aabb.size.x)) + "x" + str(int(aabb.size.z))
				agg[k] = agg.get(k, 0) + tri
			var ks := agg.keys()
			ks.sort_custom(func(x, y): return agg[x] > agg[y])
			for k in ks.slice(0, 30):
				print("BSHL ", agg[k], " ", k)
		var si: int = (frames - 10) / 14
		if OS.get_environment("BOCCIMG") != "" and frames >= 10 and si < spots.size():
			# (Lote 61) mesma posição com e sem oclusão, 2 quadros de diferença
			var ff: int = (frames - 10) % 14
			var vpo := get_viewport()
			if ff == 12 and OS.get_environment("BOCCDBG") != "":
				vpo.debug_draw = Viewport.DEBUG_DRAW_OCCLUDERS
			if ff == 13 and OS.get_environment("BOCCDBG") != "":
				vpo.get_texture().get_image().save_png(OS.get_environment("BOCCIMG") + "/dbg%d.png" % si)
				vpo.debug_draw = Viewport.DEBUG_DRAW_DISABLED
			if ff == 9 or ff == 11:
				vpo.get_texture().get_image().save_png(OS.get_environment("BOCCIMG") + "/o%d_%d.png" % [si, 1 if vpo.use_occlusion_culling else 0])
				vpo.use_occlusion_culling = not vpo.use_occlusion_culling
		if frames >= 10 and si < spots.size() and (frames - 10) % 14 == 13:
			if si == spots.size() - 1:
				print("BSETUP ms=", snappedf(float(get_meta("bsetup", 0.0)) / maxi(1, int(get_meta("bsetn", 1))), 0.01))
			print("BSPOT ", si, " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " objs=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
			var vpr := get_viewport().get_viewport_rid()
			print("BSPLIT ", si, " vis_dc=", RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME), " vis_tri=", RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME), " sh_dc=", RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME), " sh_tri=", RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME), " sh_obj=", RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME))
		if frames >= 10 and si < spots.size():
			var f: int = (frames - 10) % 14
			if f == 0:
				player.global_position = spots[si][0]
				cam_yaw = spots[si][1]
				cam_pitch = -0.15
				if OS.get_environment("BHIGH") != "":
					# (Lote 61) vista do alto (como de helicóptero): jogador parado no ar a 60 m
					player.global_position.y = 60.0
					player.set_physics_process(false)
					cam_pitch = -0.45
			if f >= 8:
				var acc: Array = get_meta("bacc", [0, 0, 0.0, 0])
				acc[0] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
				acc[1] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
				acc[2] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0 + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
				acc[3] += 1
				set_meta("bsetup", float(get_meta("bsetup", 0.0)) + RenderingServer.get_frame_setup_time_cpu())
				set_meta("bsetn", int(get_meta("bsetn", 0)) + 1)
				set_meta("bacc", acc)
		if frames == 10 + spots.size() * 14:
			var acc2: Array = get_meta("bacc")
			print("BENCH draws=", acc2[0] / acc2[3], " prims=", acc2[1] / acc2[3], " cpu_ms=", snappedf(acc2[2] / acc2[3], 0.1), " nodes=", get_tree().get_node_count(), " cars=", cars.size(), " peds=", peds.size())
	if v == "dcprof":
		var groups := {"peds": peds, "cars": cars}
		if frames == 20:
			set_meta("dc0", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			for q in peds: q.visible = false
		if frames == 24:
			print("DCP base=", get_meta("dc0"), " no_peds=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			for c in cars: c.visible = false
		if frames == 28:
			print("DCP no_peds_cars=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			sun.shadow_enabled = false
		if frames == 32:
			print("DCP +no_shadow=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			sun.shadow_enabled = true
			for q in peds: q.visible = true
			for c in cars: c.visible = true
		if frames == 36:
			sun.shadow_enabled = false
		if frames == 40:
			print("DCP all_no_shadow=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			sun.shadow_enabled = true
			var cnt := {}
			for n in find_children("*", "MeshInstance3D", true, false):
				if not n.is_visible_in_tree():
					continue
				var o: Node = n
				var cat := "other"
				while o != null and o != self:
					if o is Car or o.get_script() == Arcade:
						cat = "car"
						break
					if o.get_script() == Ped:
						cat = "ped"
						break
					if o is Humanoid:
						cat = "human"
					o = o.get_parent()
				cnt[cat] = cnt.get(cat, 0) + 1
			print("DCP meshes ", cnt, " nodes=", get_tree().get_node_count())
		if frames >= 41 and frames <= 60 and frames % 5 == 0:
			print("PERF proc_ms=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01), " phys_ms=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01), " active_bodies=", Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), " pairs=", Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), " objs=", Performance.get_monitor(Performance.OBJECT_COUNT))
	if v == "station" or v == "station2" or v == "station3":
		var st: Dictionary = city.station
		if frames == 4:
			if v == "station":
				player.global_position = st.cell + Vector3(0, 0, -3.2)
			elif v == "station2":
				player.global_position = st.door + Vector3(-6.0, 0, -10.0)
			else:
				player.global_position = st.garage_out + Vector3(0, 0, 6.0)
		if frames > 5:
			cam_yaw = {"station": PI * 0.5 + 0.3, "station2": 0.5, "station3": PI}[v]
			cam_pitch = -0.05 if v == "station" else 0.25
	if v == "stheli":
		# helicóptero parado no heliponto da delegacia; com 4★ ele decola atrás do jogador
		var hp0: Vector3 = city.station.heli
		if frames == 4:
			var fr: Vector3 = city.station.front
			player.global_position = fr + (fr - hp0).normalized() * Vector3(1, 0, 1) * 14.0 + Vector3(0, 0.5, 0)
			player.global_position.y = 0.6
		if frames > 5:
			var dd: Vector3 = hp0 - player.global_position
			cam_yaw = atan2(-dd.x, -dd.z) + float(OS.get_environment("CYAW") if OS.get_environment("CYAW") != "" else "0")
			cam_pitch = float(OS.get_environment("CPITCH") if OS.get_environment("CPITCH") != "" else "-0.35")
		if frames == 60:
			wanted = 4
			heat = HEAT[4]
			_raise_wanted(1)
		if frames % 30 == 0:
			var sh = null
			for c in cars:
				if is_instance_valid(c) and c is Arcade and c.police and (c.has_meta("station_heli") or c == police.heli):
					sh = c
			print("STH ", frames, " pad=", hp0.snapped(Vector3.ONE * 0.1), " heli=", (sh.global_position.snapped(Vector3.ONE * 0.1) if sh else null), " parked=", (sh.has_meta("station_heli") if sh else null), " is_police_heli=", (sh == police.heli if sh else null), " stars=", wanted)
	if v == "busted2":
		if frames == 6:
			combat.busted()
		if frames % 20 == 0:
			print("BST ", frames, " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " cell=", city.station.cell, " busted_t=", snappedf(combat.busted_t, 0.1))
	if v == "hosp1" and OS.get_environment("SHOOTPAT") != "" and frames in [60, 90]:
		var tg = null
		for sx in shootables:
			if is_instance_valid(sx.h) and not sx.h.ragdolled and (tg == null or sx.h.global_position.distance_to(player.global_position) < tg.global_position.distance_to(player.global_position)):
				tg = sx.h
		var n0 := shootables.size()
		if tg:
			var fr: Vector3 = player.global_position + Vector3(0, 1.5, 0)
			var tp: Vector3 = tg.to_global(Vector3(0, 1.0, 0))
			var h: Dictionary = combat._ray_hit(fr, (tp - fr).normalized(), 40.0)
			print("SPAT ", frames, " n=", n0, "->", shootables.size(), " hit=", h.hit, " rag=", tg.ragdolled, " stars=", wanted)
	if v in ["hosp", "hosp1", "hosp2", "hosproof", "hospstair", "hosphut", "racelot", "alley", "roof", "swimmers", "houseped"]:
		if frames == 4:
			var hs: Dictionary = city.hospital
			match v:
				"hosp": player.global_position = city.hospital_pos + Vector3(0, 0, 3)
				"hosp1": player.global_position = hs.beds[2] + Vector3(2.5, -0.6, 0)
				"hosp2": player.global_position = hs.staff[4] + Vector3(0, 0.2, 2)
				"hosproof": player.global_position = hs.heli + Vector3(0, 0.5, -9)
				"hospstair":
					var best = city.access[0]
					for ac in city.access:
						if ac.door.distance_to(city.hospital_pos) < best.door.distance_to(city.hospital_pos):
							best = ac
					player.global_position = best.pts[8] + Vector3(0, 0.3, 0)
				"hosphut":
					var best2 = city.access[0]
					for ac in city.access:
						if ac.door.distance_to(city.hospital_pos) < best2.door.distance_to(city.hospital_pos):
							best2 = ac
					player.global_position = best2.exits[-1] + Vector3(0, 0.3, -2.0)
					print("PLC exits=", best2.exits, " last=", best2.pts.slice(-3))
				"racelot": player.global_position = city.race_lot.giver + Vector3(0, 0.3, 8)
				"alley": player.global_position = city.gang_hq["p"].alley + Vector3(0, 0.3, 0)
				"roof": player.global_position = city.rooftops[0].top + Vector3(0, 0.5, 0) if city.rooftops.size() > 0 else Vector3.ZERO
				"swimmers": player.global_position = Vector3(world2.SHORE_X - 6.0, 1.0, 0.0)
				"houseped": player.global_position = Vector3(60, 0.5, 300)
			print("PLC ", v, " rooftops=", city.rooftops.size(), " roof0=", city.rooftops[0] if city.rooftops.size() > 0 else {})
		if frames == 8:
			cam_yaw = float(OS.get_environment("YAW")) if OS.get_environment("YAW") != "" else cam_yaw
		if frames % 60 == 0:
			var near := 0
			var sw := 0
			for q in peds:
				if is_instance_valid(q) and q.global_position.distance_to(player.global_position) < 60.0:
					near += 1
				if is_instance_valid(q) and q.mode == "swim":
					sw += 1
			var hel = cars.filter(func(c): return is_instance_valid(c) and c.has_meta("medical"))
			print("PLC heli=", hel.map(func(c): return c.global_position.snapped(Vector3.ONE * 0.1)), " pad=", city.hospital.heli)
			print("PLC ", frames, " peds_near=", near, " swimmers=", sw, " p=", player.global_position.snapped(Vector3.ONE * 0.1), " action=", shop_action)
	if v in ["copclimb", "copclimb2", "copclimb3", "copwall"]:
		if frames == 4:
			god = true
			var tgt_pos: Vector3
			var start: Vector3
			match v:
				"copwall":        # cela da delegacia (térreo), policial lá fora na frente
					tgt_pos = city.station.cell + Vector3(0, 0.5, 0)
					start = city.station.door + (city.station.door - city.station.front).normalized() * 8.0
					print("CLB station door=", city.station.door, " front=", city.station.front, " cell=", city.station.cell)
					# rastro como se o jogador tivesse entrado andando: porta → saguão → corredor → cela
					var fr: Vector3 = city.station.front
					var cl: Vector3 = city.station.cell
					var wps := [city.station.door, fr + Vector3(0, 0, 1.5), Vector3(fr.x, 0.3, fr.z + 8.5), Vector3(cl.x, 0.3, fr.z + 8.5), cl]
					Cop.trail = []
					for k in wps.size() - 1:
						var a: Vector3 = wps[k]
						var b: Vector3 = wps[k + 1]
						var nn := maxi(1, int(a.distance_to(b) / 1.2))
						for j in nn:
							Cop.trail.append(a.lerp(b, float(j) / nn) + Vector3(0, 0.3, 0))
				"copclimb":       # telhado do hospital (escada)
					tgt_pos = city.hospital.heli + Vector3(-3, 0.5, 3)
					start = city.hospital_pos + Vector3(0, 0, -8)
				"copclimb2":      # 1º andar da delegacia
					tgt_pos = city.station.front + Vector3(-8, 3.8, 3)
					start = city.station.door + Vector3(4, 0, -4)
				_:                # terraço da festa (portaria)
					tgt_pos = city.rooftops[0].top + Vector3(2, 0.5, 2)
					start = city.rooftops[0].entry + Vector3(0, 0, 0) + (city.rooftops[0].entry - Vector3(city.rooftops[0].top.x, 0.3, city.rooftops[0].top.z)).normalized() * 6.0
			player.global_position = tgt_pos
			var cc := Cop.new()
			add_child(cc)
			cc.setup(7, "cop")
			cc.global_position = start
			cc.target = player
			cc.cool = 999.0
			set_meta("cc", cc)
		if frames % 20 == 0 and has_meta("cc"):
			var cc2 = get_meta("cc")
			print("CLB vel=", cc2.velocity.snapped(Vector3.ONE * 0.1), " speed=", cc2.speed, " side=", snappedf(cc2._side_t, 0.1), " wp=", cc2._route[cc2._ri] if cc2._ri < cc2._route.size() else "-", " floor=", cc2.is_on_floor(), " anim=", cc2.anim, " cover=", cc2.cover_pos, " los=", cc2._los, " edge=", cc2._edge, " pref=", cc2.pref)
			print("CLB ", frames, " cop=", cc2.global_position.snapped(Vector3.ONE * 0.1), " ri=", cc2._ri, "/", cc2._route.size(), " pl=", player.global_position.snapped(Vector3.ONE * 0.1), " d=", snappedf(cc2.global_position.distance_to(player.global_position), 0.1), " tg=", cc2._trail_goal.snapped(Vector3.ONE * 0.1) if cc2._trail_goal != Vector3.INF else "-", " sa=", snappedf(cc2._steer_a, 0.01), " los=", cc2._los, " side=", snappedf(cc2._side_t, 0.1))
	if v == "roofpanic":
		var rt: Dictionary = city.rooftops[0]
		if frames == 4:
			player.global_position = rt.top + Vector3(0, 0.5, 3.0)
		var party := peds.filter(func(q): return is_instance_valid(q) and q.roof == rt.rect)
		if frames == 40:
			# empurrado da beirada: deve cair (e não flutuar)
			var q0 = party[0]
			q0.global_position = Vector3(rt.rect.end.x + 0.8, q0.global_position.y, rt.top.z)
			set_meta("q0", q0)
			print("RFP pushed y=", q0.global_position.y)
		if frames == 45 and OS.get_environment("PUNCH") != "":
			# soco na beirada: derrubado para fora do prédio
			var q1 = party[2]
			q1.global_position = Vector3(rt.rect.end.x - 0.4, q1.global_position.y, rt.top.z + 2.0)
			q1.knock(Vector3(7.0, 2.0, 0), 0.0)
			set_meta("q1", q1)
		if frames % 30 == 0 and has_meta("q1"):
			var q1b = get_meta("q1")
			if is_instance_valid(q1b):
				var hy: float = q1b.body.parts[0].global_position.y if q1b.body.ragdolled and q1b.body.parts.size() > 0 and is_instance_valid(q1b.body.parts[0]) else q1b.global_position.y
				print("RFP punched y=", snappedf(hy, 0.1), " down=", q1b.down, " kn=", snappedf(q1b.knocked, 0.1))
		if frames == int(OS.get_environment("PANIC")):
			for q in party:
				q.scare()
			print("RFP panic modes=", party.map(func(q): return q.mode))
		if frames % 30 == 0:
			var q0b = get_meta("q0", null)
			print("RFP ", frames, " acts=", party.map(func(q): return q.body.arm_pose if q.mode == "party" else q.mode), " pushed=", (q0b.global_position.snapped(Vector3.ONE * 0.1) if q0b and is_instance_valid(q0b) else "-"), " down=", (q0b.down if q0b and is_instance_valid(q0b) else "-"), " kn=", (snappedf(q0b.knocked, 0.1) if q0b and is_instance_valid(q0b) else 0.0), " swim=", peds.filter(func(q): return is_instance_valid(q) and q.mode == "swim" and q.global_position.y > 5.0).size())
	if v == "housecam":
		var r: Array = city.safehouse.rect
		if frames == 4:
			player.global_position = city.safehouse.spawn
		if frames > 10:
			cam_yaw = (frames - 10) * 0.13
			cam_pitch = -0.35 if frames % 2 == 0 else 0.15
		if frames > 14 and frames % 3 == 0:
			var cp: Vector3 = cam.global_position
			var inside: bool = cp.x > r[0] and cp.x < r[1] and cp.z > r[2] and cp.z < r[3] and cp.y < r[4] + 0.15
			print("HCM ", frames, " yaw=", snappedf(fmod(cam_yaw, TAU), 0.1), " cam=", cp.snapped(Vector3.ONE * 0.1), " in=", inside, " d=", snappedf(cp.distance_to(player.global_position), 0.1))
	if v == "safe":
		if frames == 4:
			player.global_position = city.safehouse.bed + Vector3(0, 0, -0.5)
		if frames == 10:
			print("SAFE action=", shop_action, " spawn=", spawn_point(), " mycar=", my_car.global_position.snapped(Vector3.ONE))
			sleep_until(20.0)
		if frames == 40:
			print("SAFE tod=", snappedf(tod, 0.1), " hp=", hp)
		if frames > 5:
			cam_yaw = PI * 0.75
			cam_pitch = -0.2
	if v == "molotov":
		# Lote 32: molotov joga fogo no chão; pedestre/policial pegam fogo; carro do trânsito pega fogo
		# (motorista sai queimando); jogador sai de carro em chamas pegando fogo
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
			cam_yaw = 0.0
			cam_pitch = -0.3
			var q := _static_ped(player.global_position + Vector3(0, 0, -6.0), 0.0, [Color(0.2, 0.4, 0.8), Color(0.2, 0.2, 0.25), Color(0.8, 0.6, 0.45), Color(0.1, 0.08, 0.06)])
			q.mode = ""
			set_meta("mq", q)
			combat.owned["molotov"] = true
			combat.ammo["molotov"] = 3
			combat.weapon = "molotov"
			combat._equip()
		if frames == 12:
			combat.shoot()
		if frames == 20:
			var a: Dictionary = traffic_sys.agents[0] if not traffic_sys.agents.is_empty() else {}
			if not a.is_empty():
				set_meta("mc", a.car)
				fire.ignite_car(a.car)
		if frames == 30:
			fire.molotov_at(get_meta("mq").global_position)
		if frames == 200 and OS.get_environment("EXITFIRE") != "":
			finish_enter(my_car)
		if frames == 210 and OS.get_environment("EXITFIRE") != "":
			my_car.ignite(10.0)
		if frames == 240 and OS.get_environment("EXITFIRE") != "":
			eject_player(Vector3.ZERO)
		if frames % 20 == 0:
			var q2 = get_meta("mq")
			var mc = get_meta("mc", null)
			print("MOL ", frames, " patches=", fire.patches.size(), " burning=", fire.burning.map(func(b): return b.kind), " ped_hp=", (snappedf(q2.hp, 1) if is_instance_valid(q2) else -1), " ped_down=", (q2.down if is_instance_valid(q2) else true),
				" car_burn=", (snappedf(mc.burn_t, 0.1) if mc and is_instance_valid(mc) else -1), " car_hp=", (snappedf(mc.hp, 1) if mc and is_instance_valid(mc) else -1), " tires=", (mc.burst.size() if mc and is_instance_valid(mc) else -1), " soot=", (mc._soot if mc and is_instance_valid(mc) else -1),
				" php=", snappedf(hp, 1), " ammo=", combat.ammo.get("molotov", 0), " gren=", combat.grenades.size())
	if v == "shotdeath":
		# 4 pedestres em fila: pistola no tronco, pistola na cabeça, espingarda, tiro na perna (rasteja)
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
			cam_yaw = 0.0
			cam_pitch = -0.35
			var sd: Array = []
			for k in 4:
				var pp: Vector3 = player.global_position + (Vector3(-4.5 + k * 3.0, 0, -4.0) if k < 3 else Vector3(3.0, 0, 5.0))
				var q := _static_ped(pp, 0.0, [Color(0.2, 0.4, 0.8), Color(0.2, 0.2, 0.25), Color(0.8, 0.6, 0.45), Color(0.1, 0.08, 0.06)])
				q._rng.seed = 11
				sd.append(q)
			set_meta("sd", sd)
		if frames == 30:
			var sd2: Array = get_meta("sd")
			var dir := Vector3(0, 0, -1)
			combat.weapon = "pistol"
			sd2[0].damage(200.0, dir, false, null, "torso")
			sd2[1].damage(200.0, dir, false, null, "head")
			combat.weapon = "shotgun"
			sd2[2].damage(200.0, dir, false, null, "torso")
			combat.weapon = "pistol"
			sd2[3]._rng.seed = 1
			sd2[3].mode = ""
			sd2[3].start_crawl()
			for q in sd2:
				q.set_meta("y0", q.global_position)
		if frames == 32 and OS.get_environment("SDNEAR") != "":
			var qn = get_meta("sd")[int(OS.get_environment("SDNEAR"))]
			player.global_position = qn.global_position + Vector3(3.2, 0, 1.2)
			set_meta("sdn", qn)
		if frames > 32 and has_meta("sdn") and is_instance_valid(get_meta("sdn")):
			var to2: Vector3 = get_meta("sdn").global_position - player.global_position
			cam_yaw = atan2(to2.x, to2.z) + PI + 0.35
			cam_pitch = -0.45
		if frames > 30 and frames % 15 == 0:
			var out := []
			for q in get_meta("sd"):
				if not is_instance_valid(q):
					out.append("x")
					continue
				var hp0: Vector3 = q.body.parts[0].global_position if q.body.parts.size() > 0 and is_instance_valid(q.body.parts[0]) else q.global_position
				var y0: Vector3 = q.get_meta("y0")
				q.set_meta("ymax", maxf(q.get_meta("ymax", 0.0), hp0.y))
				out.append("%s y=%.2f ymax=%.2f d=%.2f" % [q.mode, hp0.y, q.get_meta("ymax"), Vector2(hp0.x - y0.x, hp0.z - y0.z).length()])
			print("SHD ", frames, " ", out)
	if v == "ragshot":
		if frames == 6:
			var q = peds[0]
			for pq in peds:
				if pq.global_position.distance_to(player.global_position) < q.global_position.distance_to(player.global_position):
					q = pq
			set_meta("rq", q)
			q.damage(20.0, Vector3(1, 0, 0), false, null, "leg")
			q._rng.seed = 5
		if frames % 6 == 0 and frames < 40 and is_instance_valid(get_meta("rq")):
			var q2 = get_meta("rq")
			print("RAG ", frames, " limp=", snappedf(q2.body.limp, 0.01), " knocked=", snappedf(q2.knocked, 0.1), " hp=", q2.hp)
		if frames == 40 and is_instance_valid(get_meta("rq")):
			var q3 = get_meta("rq")
			player.global_position = q3.global_position + Vector3(0, 0, -5)
			q3.knocked = 0.0
			q3.hit(null, Vector3(4, 1, 0), false)
		if frames > 40 and is_instance_valid(get_meta("rq")):
			var q4 = get_meta("rq")
			if q4.body.parts.size() > 0 and is_instance_valid(q4.body.parts[0]):
				var to: Vector3 = q4.body.parts[0].global_position - player.global_position
				cam_yaw = atan2(to.x, to.z) + PI
				cam_pitch = -0.2
			if frames % 10 == 0:
				var spread := 0.0
				var pts = q4.body.parts.filter(func(b): return is_instance_valid(b))
				for b in pts:
					spread = maxf(spread, b.global_position.distance_to(pts[0].global_position))
				print("RAG2 ", frames, " spread=", snappedf(spread, 0.01))
	if v == "waterdeath":
		if frames == 4:
			player.global_position = Vector3(world2.SHORE_X + 60.0, 0.3, 30.0)
		if frames == 12:
			combat.kill_now()
		if frames % 10 == 0 and player.body.ragdolled:
			var ys = player.body.parts.filter(func(b): return is_instance_valid(b)).map(func(b): return snappedf(b.global_position.y, 0.1))
			print("WDT ", frames, " ys=", ys, " water=", world2.WATER_Y)
	if v == "patrol":
		if frames == 20:
			print("PAT before agents_patrol=", traffic_sys.agents.filter(func(a): return a.car.has_meta("patrol")).size(), " foot=", police.patrol_cops.size())
			wanted = 1
			police.on_crime()
		if frames % 15 == 0 and frames > 20:
			print("PAT ", frames, " units=", police.units.map(func(u): return u.kind), " cops=", police.cops.size(), " patrol_left=", police.patrol_cops.size())
	if v == "basetank":
		if frames == 4:
			wanted = 5
			god = true
		if frames % 20 == 0:
			var tk = police.army.filter(func(a): return is_instance_valid(a) and a.kind == "tank")
			print("BTK ", frames, " tanks=", tk.map(func(t): return t.global_position.snapped(Vector3.ONE)), " jets=", police.army.filter(func(a): return is_instance_valid(a) and a.kind == "jet").map(func(t): return t.global_position.snapped(Vector3.ONE)))
	if v == "base":
		if frames > 3 and frames < 100:
			player.global_position = world2.base_gate + Vector3(10, 0, -20)
			cam_yaw = PI + 0.6
			cam_pitch = 0.45
	if v == "base2" and frames > 3:
		player.global_position = Vector3(world2.BASE.position.x + 60.0, 0.4, world2.BASE.position.y + 44.0)
		cam_yaw = PI + 0.3
		cam_pitch = 0.2
	if v == "parked":
		if frames == 6:
			for c in cars:
				if is_instance_valid(c) and c.get("parked") and c is VehicleBody3D:
					var p: Vector3 = c.global_position
					var rx := fposmod(p.x + 32.0, 64.0) - 32.0
					var rz := fposmod(p.z + 32.0, 64.0) - 32.0
					print("PRK ", p.snapped(Vector3.ONE * 0.1), " kind=", c.kind, " near_x_road=", snappedf(absf(rx), 0.1), " near_z_road=", snappedf(absf(rz), 0.1))
	if v == "icons":
		if frames == 6:
			wanted = 3
			police.on_crime()
		if frames > 6:
			player.global_position = city.station.door + Vector3(0, 0, -8)
	if v in ["v_islet", "v_north", "v_kiosk", "v_east"] and frames % 120 == 0:
		print("RTE ", frames, " cars=", route_cars.map(func(r): return r.car.global_position.snapped(Vector3.ONE) if is_instance_valid(r.car) else "x"), " animals=", islets.alive_animals().size(), " chests=", islets.chests.size(), " land=", world2.land_rects().size())
	if v == "v_exp2" and frames % 60 == 0 and OS.get_environment("STK") != "":
		for rc in route_cars:
			var c = rc.car
			if is_instance_valid(c) and c.global_position.y > 5.0 and c.linear_velocity.length() < 3.0:
				var fw: Vector3 = c.global_transform.basis.z
				var q := PhysicsRayQueryParameters3D.create(c.global_position + Vector3(0, 0.3, 0), c.global_position + Vector3(0, 0.3, 0) + fw * 6.0)
				q.exclude = [c.get_rid()]
				var h := get_world_3d().direct_space_state.intersect_ray(q)
				print("STK ", c.global_position.snapped(Vector3(0.1, 0.1, 0.1)), " thr=", c.throttle, " brk=", c.brake_in, " i=", rc.i, " dir=", rc.dir, " hit=", h.get("collider"), " at ", h.get("position"))
	if v in ["v_tunin", "v_exp2"] and frames % 60 == 0:
		print("RTE ", frames, " ", route_cars.map(func(rc): return [rc.car.global_position.snapped(Vector3.ONE), snappedf(rc.car.linear_velocity.length(), 0.1)] if is_instance_valid(rc.car) else "x"))
	if v in ["v_cave", "v_cave2"]:
		# dentro da caverna da 1ª ilhota (v_cave) e olhando a boca de fora (v_cave2)
		if frames > 3:
			var cv: Array = islets.caves[0]
			var b := Basis(Vector3.UP, float(cv[1]))
			var cpos: Vector3 = cv[0]
			if v == "v_cave":
				player.global_position = cpos + b * Vector3(0, 0.3, -2.5)
				cam_yaw = float(cv[1])
				cam_pitch = 0.05
			else:
				player.global_position = cpos + b * Vector3(1.5, 0.5, -22.0)
				player.global_position.y = islets.ground_h(player.global_position.x, player.global_position.z) + 0.5
				cam_yaw = float(cv[1]) + PI
				cam_pitch = 0.1
			player.velocity = Vector3.ZERO
	if v in ["v_exp", "v_exp2", "v_tun", "v_tunin", "v_serra", "v_mirante", "v_bridge", "v_viaduct", "v_hills", "v_houses", "v_build", "v_cliff", "v_avenue", "v_island", "v_islet", "v_north", "v_kiosk", "v_east"]:
		var spots := {"v_exp": [Vector3(112, 0.5, 262), 0.35, 0.22], "v_exp2": [Vector3(96, 9.6, 120), 0.0, 0.12], "v_tun": [Vector3(-110, 0.5, 302), 0.5, 0.45], "v_tunin": [Vector3(-125, -6.4, 120), 0.0, 0.05], "v_serra": [Vector3(-94, 0.5, 368), 0.927, 0.25], "v_mirante": [Vector3(-150, 0.5, 375), 2.159, 0.2], "v_bridge": [Vector3(196, 0.5, -400), PI + 0.15, 0.2], "v_viaduct": [Vector3(-20, 0.5, -350), PI * 0.5 - 0.6, 0.25], "v_hills": [Vector3(-110, 0.5, 300), PI + 0.5, 0.25],
			"v_houses": [Vector3(60, 0.5, 300), PI * 0.5 + 0.4, 0.15], "v_build": [Vector3(40, 0.5, -255), 0.2, 0.3], "v_cliff": [Vector3(-60, 0.4, 475), 0.3, 0.05],
			"v_avenue": [Vector3(-20, 0.5, 32), PI * 0.5, 0.1], "v_island": [Vector3(210, 4.0, -470), 0.2, 0.3],
			"v_islet": [Vector3(453, 0.5, -575), PI, 0.15], "v_north": [Vector3(206, 0.5, 392), PI, 0.2], "v_kiosk": [Vector3(276, 1.6, 64), PI, 0.15], "v_east": [Vector3(296, 0.6, -536), -PI * 0.5, 0.15]}
		if frames > 3:
			var sp: Array = spots[v]
			player.global_position = sp[0]
			if v in ["v_serra", "v_mirante"]:
				player.global_position.y = city.hill_h(sp[0].x, sp[0].z) + 0.6
			player.velocity = Vector3.ZERO
			cam_yaw = sp[1]
			cam_pitch = sp[2]
	if v == "runover":
		# atropelamento: carro do jogador acelera contra um pedestre parado; depois tiro com parede atrás
		if frames == 4:
			var base := Vector3(-80.0, 0.0, -34.6)
			var rc = _spawn_car(base + Vector3(0, 0.8, 0), PI * 0.5, Color(0.85, 0.85, 0.88), false, OS.get_environment("RK") if OS.get_environment("RK") != "" else "sedan")
			player.global_position = rc.global_position
			vehanim.cancel()
			finish_enter(rc)
			var pd := Ped.new()
			add_child(pd)
			var r := RandomNumberGenerator.new()
			r.seed = 5
			var pp: Vector3 = base + Vector3(30.0, 0, 0)
			pp.y = 0.1
			pd.setup([pp, pp + Vector3(0.01, 0, 0), pp, pp], 0, r)
			pd.global_position = pp
			pd.speed = 0.0
			pd.mode = "clerk"
			peds.append(pd)
			set_meta("rped", pd)
		if frames > 6 and frames < 110 and player.vehicle:
			player.vehicle.throttle = 1.0
		if frames >= 110 and player.vehicle:
			player.vehicle.throttle = 0.0
			player.vehicle.brake_in = 1.0
		if frames % 10 == 0 and has_meta("rped") and player.vehicle:
			var pd2 = get_meta("rped")
			if is_instance_valid(pd2) and pd2.down and pd2.body.parts.size() > 1:
				var c4 = player.vehicle
				var lp4: Vector3 = c4.global_transform.affine_inverse() * pd2.body.parts[1].global_position
				var hs4: Vector3 = c4.body_size * 0.5
				var inside: bool = absf(lp4.x) < hs4.x - 0.1 and absf(lp4.z) < hs4.z - 0.1 and lp4.y < hs4.y * 2.0
				print("RUN f=", frames, " chest_local=", lp4.snapped(Vector3(0.1, 0.1, 0.1)), " inside_car=", inside, " carblood=", FX._caps.get("carblood", []).filter(func(x): return is_instance_valid(x)).size())
		if frames >= 125 and player.vehicle:
			cine_cam = true
			var cc5 = player.vehicle
			cam.global_position = cc5.global_position + cc5.global_transform.basis.z * 3.6 + cc5.global_transform.basis.x * 1.6 + Vector3(0, 1.7, 0)
			cam.look_at(cc5.global_position + cc5.global_transform.basis.z * 1.5 + Vector3(0, 0.6, 0))
		if frames % 20 == 0 and player.vehicle and has_meta("rped"):
			print("RUNC f=", frames, " car=", player.vehicle.global_position.snapped(Vector3.ONE), " spd=", snappedf(player.vehicle.linear_velocity.length(), 0.1), " ped=", (get_meta("rped").global_position.snapped(Vector3.ONE) if is_instance_valid(get_meta("rped")) else "x"))
		if frames == 150:
			# parede: acha um prédio ao lado da rua e atira num pedestre na frente dela
			var o: Vector3 = road_snap(player.global_position) + Vector3(0, 1.2, 0)
			for dv in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
				var q := PhysicsRayQueryParameters3D.create(o, o + dv * 40.0, 1)
				var rr := get_world_3d().direct_space_state.intersect_ray(q)
				if not rr.is_empty() and rr.collider is StaticBody3D:
					var pd3 := Ped.new()
					add_child(pd3)
					var r3 := RandomNumberGenerator.new()
					r3.seed = 9
					var p3: Vector3 = rr.position - dv * 1.3
					p3.y = rr.position.y - 1.15
					pd3.setup([p3, p3 + Vector3(0.01, 0, 0), p3, p3], 0, r3)
					pd3.global_position = p3
					peds.append(pd3)
					combat.weapon = "pistol"
					combat._damage(pd3, 30.0, dv, "torso")
					print("WALL hit at ", rr.position.snapped(Vector3.ONE * 0.1), " wallblood=", FX._caps.get("wallblood", []).size())
					break
	if v == "stcops":
		# (Lote 60) policiais dentro da delegacia + crime lá dentro = 4 estrelas
		var st: Dictionary = city.station
		var fr: Vector3 = st.front
		if frames == 20:
			player.global_position = fr + Vector3(-1.0, 0.1, 3.0)
		var sc: Array = police.patrol_cops.filter(func(c): return is_instance_valid(c) and c.has_meta("station"))
		if frames % 80 == 0:
			var ins := 0
			for c in sc:
				if police.in_station(c.global_position):
					ins += 1
			print("STC ", frames, " staff=", sc.size(), " inside=", ins, " pl_in=", police.in_station(player.global_position), " wanted=", wanted, " cops=", police.cops.size())
		if frames == 200 and OS.get_environment("STCRIME") != "":
			_add_wanted(1)
			print("STC crime -> wanted=", wanted, " heat=", heat)
	if v == "camwall":
		# (Lote 60) jogador colado em paredes (delegacia, hospital, prédios), câmera virada para dentro:
		# conta quantas vezes a câmera ficou do outro lado da parede
		var st: Dictionary = city.station
		var r: Rect2 = st.rect
		var spots := []
		for k in 8:
			spots.append([Vector3(r.position.x + 2.0 + k * 3.4, 0.3, r.position.y - 0.32), 0.0])
			spots.append([Vector3(r.position.x - 0.32, 0.3, r.position.y + 2.0 + k * 2.0), PI * 0.5])
		var i: int = (frames - 10) / 12
		if frames >= 10 and i < spots.size():
			var sp: Array = spots[i]
			player.global_position = sp[0]
			player.velocity = Vector3.ZERO
			if OS.get_environment("CWCROUCH") != "":
				player.crouch = true
			cam_yaw = sp[1] + 0.6 * sin(frames * 0.5)
			cam_pitch = 0.15
			if (frames - 10) % 12 == 11:
				var o: Vector3 = player.global_position + Vector3(0, 1.0, 0)
				var q5 := PhysicsRayQueryParameters3D.create(o, cam.global_position, 1)
				q5.exclude = [player.get_rid()]
				var r5 := get_world_3d().direct_space_state.intersect_ray(q5)
				var thru: bool = not r5.is_empty() and r5.collider is StaticBody3D
				set_meta("cw_bad", get_meta("cw_bad", 0) + (1 if thru else 0))
				set_meta("cw_n", get_meta("cw_n", 0) + 1)
				print("CWS ", i, " p=", player.global_position.snapped(Vector3.ONE * 0.01), " cam=", cam.global_position.snapped(Vector3.ONE * 0.01), " thru=", thru)
		if frames == 10 + spots.size() * 12 + 2:
			print("CWR bad=", get_meta("cw_bad", 0), "/", get_meta("cw_n", 0))
	if v == "v_look":
		# câmera livre: POS=x,z  TGT=x,z  PITCH=  (HUP= altura extra)  WALK=1 anda para o alvo
		if frames == 4 and OS.get_environment("HOUR") != "":
			tod = float(OS.get_environment("HOUR"))
		if frames > 3:
			var ps := OS.get_environment("POS").split(",")
			var ts := OS.get_environment("TGT").split(",")
			var pp := Vector3(float(ps[0]), 0, float(ps[1]))
			var tt := Vector3(float(ts[0]), 0, float(ts[1]))
			if OS.get_environment("WALK") == "" or frames < 8:
				pp.y = maxf(city.hill_h(pp.x, pp.z), 0.0) + 0.6 + float(OS.get_environment("HUP"))
				player.global_position = pp
				player.velocity = Vector3.ZERO
			else:
				hud.joy = Vector2(0, -0.45) if frames < int(OS.get_environment("WSTOP") if OS.get_environment("WSTOP") != "" else "9999") else Vector2.ZERO
				if frames % 10 == 0:
					print("WLK ", frames, " pos=", player.global_position.snapped(Vector3(0.1, 0.1, 0.1)), " stream=", player.in_stream, " flow=", city.stream_flow(player.global_position).snapped(Vector3(0.1, 0.1, 0.1)))
			if OS.get_environment("BLITZT") != "" and frames % 40 == 0:
				print("BLZ ", frames, " p=", player.global_position.snapped(Vector3.ONE * 0.1), " wanted=", wanted, " state=", armybase.state if armybase else "-")
			if OS.get_environment("DRAGT") != "" and frames == 20:
				combat.knockdown(Vector3(16, 1.5, 0), 3.0)
			if OS.get_environment("BLOODW") != "":
				if frames == 20:
					blood_water(player.global_position, 40.0)
				if frames % 40 == 0:
					print("BLW ", frames, " spots=", blood_spots.size(), " sharks=", sharks.size(), " swim=", player.swimming, " sd=", snappedf(world2.sea_dist(player.global_position.x, player.global_position.z), 1), " r=", (snappedf(blood_spots[0].n.scale.x, 0.1) if not blood_spots.is_empty() else 0.0))
			if OS.get_environment("CAM") != "":
				var cs := OS.get_environment("CAM").split(",")
				cine_cam = true
				cam.global_position = Vector3(float(cs[0]), float(cs[1]), float(cs[2]))
				cam.look_at(Vector3(tt.x, float(OS.get_environment("TY")), tt.z))
			if OS.get_environment("BOAR") != "" and islets != null:
				for a in islets.animals:
					if is_instance_valid(a) and a.kind == "javali":
						a.process_mode = Node.PROCESS_MODE_DISABLED
						a.global_position = Vector3(tt.x, islets.ground_h(tt.x, tt.z), tt.z)
						a.rotation.y = float(OS.get_environment("BOAR"))
						break
			if OS.get_environment("RAYY") != "" and frames == 25:
				var cs2 := OS.get_environment("CAM").split(",")
				var c0 := Vector3(float(cs2[0]), float(cs2[1]), float(cs2[2]))
				var tgt := Vector3(tt.x, float(OS.get_environment("RAYY")), tt.z)
				var q := PhysicsRayQueryParameters3D.create(c0, c0 + (tgt - c0).normalized() * 300.0)
				var h := get_world_3d().direct_space_state.intersect_ray(q)
				print("RAY ", h.get("position", "-"), " ", h.get("collider", "-"), " shape=", h.get("shape", -1))
				var hit_mesh := []
				for n in find_children("*", "MeshInstance3D", true, false):
					if n.visible and n.mesh is PlaneMesh:
						var aabb: AABB = n.global_transform * n.mesh.get_aabb()
						if aabb.grow(0.1).intersects_segment(c0, c0 + (tgt - c0).normalized() * 300.0):
							hit_mesh.append([n.get_parent().name, n.get_parent().get_script(), n.material_override.albedo_color if n.material_override is StandardMaterial3D else n.material_override, n.mesh.size, n.global_position])
				print("RAYPL ", hit_mesh)
			var to := tt - pp
			cam_yaw = atan2(to.x, to.z) + PI
			cam_pitch = float(OS.get_environment("PITCH")) if OS.get_environment("PITCH") != "" else 0.2
	if v == "duty":
		# Lote 35: JOB=cop|med|heli  TASK=carchase|footchase|escape|fight|homicide|hostage|robbery|animal|injured|accident|suicide|drowning
		var jb := OS.get_environment("JOB")
		var tk := OS.get_environment("TASK")
		var J = jobs
		if frames == 4:
			god = true
			player.outfit["style"] = "cop" if jb == "cop" else "medic"
			player.rebuild_body()
			var veh = null
			if jb == "cop":
				veh = _spawn_car(player.global_position + Vector3(3, 0.6, 0), 0.0, Color.WHITE, true)
			else:
				for c in cars:
					if is_instance_valid(c) and (c.has_meta("medical") if jb == "heli" else c.has_meta("amb")):
						veh = c
						break
			print("JOB veh=", veh, " kind=", veh.kind if veh else "")
			finish_enter(veh)
		if frames == 10:
			print("JOB action=", shop_action, " label=", hud.shop_label)
			_shop_action()
			print("JOB duty=", J.duty)
		if frames == 14:
			match tk:
				"carchase": J._t_carchase()
				"footchase": J._t_footchase(false)
				"escape": J._t_footchase(true)
				"fight": J._t_fight()
				"homicide", "hostage", "robbery": J._t_shoot(tk)
				"animal": J._t_animal()
				"injured": J._t_injured(false)
				"accident": J._t_injured(true)
				"suicide": J._t_suicide()
				"drowning": J._t_drowning()
			print("JOB task=", J.task.get("kind", ""), " pos=", J.task.get("pos", ""), " title=", J.task.get("title", ""))
		var T: Dictionary = J.task
		var pv = player.vehicle
		if frames > 14 and frames % 40 == 0:
			if T.get("car") != null and is_instance_valid(T.car):
				print("JOB car spd=", snappedf(T.car.linear_velocity.length(), 0.1), " d=", snappedf(T.car.global_position.distance_to(player.global_position), 0.1), " slow=", T.get("slow_t"), " mode=", traffic_sys._agent_of(T.car).get("mode", "?"))
			print("JOB f=", frames, " kind=", T.get("kind", "-"), " st=", T.get("state", ""), " t=", snappedf(float(T.get("t", 0.0)), 0.1), " act=", shop_action, " lbl=", hud.shop_label, " money=", money, " earned=", J.earned, " done=", J.done_n, " pv=", pv != null, " pp=", player.global_position.snapped(Vector3.ONE))
		if J._busy_custody() and frames > 20 and frames % 12 == 0:
			# Lote 40: custódia — algemado → viatura → delegacia → cela; paciente → ambulância → maca
			var ca: String = J.action_at()
			var vh = J.veh
			if ca in ["job_load", "job_unload", "job_cell", "job_bed"]:
				J.do_action(ca)
				print("JOB custody ", ca, " esc=", J.escorts.size(), " car=", J.in_car.size(), " carry=", J.carry_v != null, " amb=", J.amb_load.size(), " money=", money, " earned=", J.earned)
			elif J.duty == "cop":
				if not J.in_car.is_empty() and J.escorts.is_empty():
					if pv == null and not J._at_station(vh.global_position):
						finish_enter(vh)
					elif pv != null:
						var fr: Vector3 = city.station.front
						pv.global_position = fr + Vector3(0, 0.8, 0)
						pv.linear_velocity = Vector3.ZERO
						finish_exit(pv, fr + Vector3(2.5, 0.3, 0))
					else:
						player.global_position = vh.global_position + Vector3(2.5, 0.3, 0)
				elif not J.escorts.is_empty():
					if J._at_station(vh.global_position):
						player.global_position = city.station.cell + Vector3(0, 0.4, 0)
					else:
						if pv != null:
							finish_exit(pv, pv.global_position + Vector3(2.5, 0, 0))
						player.global_position = vh.global_position + Vector3(2.6, 0.3, 0)
			else:
				if J.carry_v != null:
					if J._at_hospital(player.global_position):
						var hs: Dictionary = city.hospital
						for i in hs.beds.size():
							if i % 3 == 2:
								player.global_position = hs.beds[i] + Vector3(0.9, -0.4, 0)
								break
					else:
						if pv != null:
							finish_exit(pv, pv.global_position + Vector3(2.5, 0, 0))
						player.global_position = vh.global_position + Vector3(2.6, 0.3, 0)
				elif not J.amb_load.is_empty() and (T.is_empty() or T.victims.all(func(q): return q.loaded)):
					var ap: Vector3 = city.hospital.ambulances[0][0]
					if pv == null and not J._at_hospital(vh.global_position):
						finish_enter(vh)
					elif pv != null:
						pv.global_position = ap + Vector3(0, 0.8, 0)
						pv.linear_velocity = Vector3.ZERO
						finish_exit(pv, ap + Vector3(2.5, 0.3, 0))
					else:
						player.global_position = vh.global_position + Vector3(2.5, 0.3, 0)
		elif T.is_empty() or frames < 20:
			pass
		elif T.kind == "carchase" and T.state == "chase" and frames == 120:
			# encosta a viatura atrás do suspeito e o "encurrala" (para o carro)
			var c = T.car
			pv.global_position = c.global_position - c.global_transform.basis.z * 9.0 + Vector3(0, 0.5, 0)
			pv.linear_velocity = Vector3.ZERO
			c.set_meta("t_stop", true)
			c.linear_velocity = Vector3.ZERO
			var ag: Dictionary = traffic_sys._agent_of(c)
			if not ag.is_empty():
				ag.mode = "stop"
				ag.mode_t = 999.0
		elif T.kind in ["carchase", "footchase", "fight", "homicide", "hostage"] and frames > 120:
			var s = J._cuff_target(player.global_position)
			var tgt = T.get("suspect")
			if T.kind in ["fight"]:
				tgt = T.a
			if T.get("thug", false) and tgt != null and is_instance_valid(tgt):
				tgt.hp = 30.0
			if T.kind in ["homicide", "hostage"]:
				for t in T.thugs:
					if is_instance_valid(t) and not t.down:
						t.hp = 30.0
				if not T.cuffables.is_empty():
					tgt = T.cuffables[0]
			if T.get("deliver", false):
				if pv == null and frames % 20 == 0:
					finish_enter(J.veh)
				elif pv != null and frames % 20 == 10:
					pv.global_position = T.pos + Vector3(0, 0.8, 0)
					pv.linear_velocity = Vector3.ZERO
			elif s != null:
				_shop_action()
				print("JOB cuffed ", T.kind)
			elif tgt != null and is_instance_valid(tgt) and frames % 10 == 0:
				if pv != null:
					finish_exit(pv, pv.global_position + Vector3(2.5, 0, 0))
				player.global_position = tgt.global_position + (player.global_position - tgt.global_position).normalized() * 1.5 + Vector3(0, 0.3, 0)
		elif T.kind == "robbery" and frames == 200:
			if pv != null:
				finish_exit(pv, pv.global_position + Vector3(2.5, 0, 0))
			player.global_position = T.pos + Vector3(0, 0.5, 16)
		elif T.kind == "robbery" and frames > 200 and frames % 60 == 0:
			var al: Array = T.thugs.filter(func(t): return is_instance_valid(t) and not t.down)
			print("JOB rob hp=", T.thugs.map(func(t): return int(t.hp) if is_instance_valid(t) else -1), " ally hp=", T.nodes.filter(func(n): return is_instance_valid(n) and n is Cop and n.has_meta("ally")).map(func(n): return [int(n.hp), n.target != null, n.global_position.distance_to(T.pos)]))
			print("JOB robbery thugs=", al.size(), " allies=", T.nodes.filter(func(n): return is_instance_valid(n) and n is Cop and n.has_meta("ally") and not n.down).size())
			if frames >= 420:
				for t in al:
					t.damage(500.0, Vector3.FORWARD, false)
		elif T.kind == "animal" and frames == 120:
			finish_exit(pv, pv.global_position + Vector3(2.5, 0, 0))
		elif T.kind == "animal" and frames > 125:
			player.global_position = T.pos + Vector3(1.2, 0.3, 0)
			hud.act_held = shop_action == "job_hold"
			cam_yaw = 0.0
			cam_pitch = 0.5
		elif T.kind in ["injured", "accident"]:
			if T.get("deliver", false):
				if pv == null:
					finish_enter(J.veh)
				elif frames % 20 == 10:
					pv.global_position = T.pos + Vector3(0, 0.8, 0)
					pv.linear_velocity = Vector3.ZERO
			elif frames > 120 and frames % 10 == 0:
				var vv = null
				for q in T.victims:
					if not q.loaded and is_instance_valid(q.node):
						vv = q
						break
				if vv != null:
					if pv != null:
						pv.global_position = vv.node.global_position + Vector3(6, 0.8, 0)
						pv.linear_velocity = Vector3.ZERO
						finish_exit(pv, pv.global_position + Vector3(-2.5, 0, 0))
					player.global_position = vv.node.global_position + Vector3(1.3, 0.3, 0)
				if J.action_at() == "job_pick":
					J.do_action("job_pick")
					print("JOB pick carry=", J.carry_v != null)
		elif T.kind == "suicide":
			if frames == 120:
				finish_exit(pv, pv.global_position + Vector3(2.5, 0, 0))
			if frames == 130 and OS.get_environment("LATE") == "":
				player.global_position = T.npc.global_position + (T.roof.top - T.npc.global_position).normalized() * 2.0 + Vector3(0, 0.4, 0)
			if frames == 140:
				print("JOB suicide npc=", T.npc.global_position, " top=", T.roof.top, " act=", shop_action)
			if frames > 140 and shop_action == "job_talk":
				if T.state == "edge" or absf(float(T.pw) - float(T.zc)) < 0.04:
					_shop_action()
			if OS.get_environment("LATE") != "" and frames == 130:
				T.limit = float(T.t) + 1.0
			cam_yaw = atan2(player.global_position.x - T.roof.top.x, player.global_position.z - T.roof.top.z)
		elif T.kind == "drowning":
			var p2 = T.get("npc")
			if p2 != null and is_instance_valid(p2) and pv != null:
				pv.global_position = p2.global_position + Vector3(4, 9, 0)
				pv.linear_velocity = Vector3.ZERO
				cam_yaw = PI * 0.5
			elif T.get("deliver", false) and pv != null and frames % 20 == 0:
				pv.global_position = T.pos + Vector3(0, 1.5, 0)
				pv.linear_velocity = Vector3.ZERO
	if v == "minis":
		# Lote 35: MG=gym|bowl|pen|penk|arcade|race|fish|boat   (ERR= erro no toque)
		var mg := OS.get_environment("MG")
		var er := float(OS.get_environment("ERR")) if OS.get_environment("ERR") != "" else 0.0
		var lz: Dictionary = city.leisure
		if frames == 4:
			god = true
			money = 5000
		if mg == "gym":
			var st: Dictionary = city.sports.stations[int(OS.get_environment("ST")) if OS.get_environment("ST") != "" else 0]
			if frames == 5:
				player.global_position = st.pos
			if frames == 9:
				print("MG gym action=", shop_action, " label=", hud.shop_label)
				_shop_action()
			if frames == 30:
				cam_yaw = st.yaw + PI * 0.75
			if not places.train.is_empty() and float(places.train.get("fb", 0.0)) <= 0.0 and absf(float(places.train.pw) - float(places.train.zc) - er) < 0.025:
				places.gym_hit()
				print("MG gym hit rep=", places.train.rep, " good=", places.train.good, " msg=", places.train.msg)
			if frames % 100 == 0:
				print("MG gym f=", frames, " busy=", places.busy(), " sta=", places.stamina, " str=", places.strength, " tod=", snappedf(tod, 0.1))
		if mg == "bowl":
			var ln: Dictionary = lz.bowl.lanes[1]
			if frames == 5:
				player.global_position = ln.start
			if frames == 9:
				print("MG bowl action=", shop_action, " label=", hud.shop_label)
				_shop_action()
			var gm: Dictionary = minis.g
			if minis.game == "bowl" and gm.ph in ["aim", "power"] and float(gm.t) > 0.1 and absf(float(gm.pw) - float(gm.zc) - er) < 0.02:
				minis._tap()
			if minis.game == "bowl" and gm.ph == "show" and float(gm.t) < 0.03:
				print("MG bowl f=", frames, " frame=", gm.frame, " ball=", gm.ball, " score=", gm.score, " frames=", gm.frames)
			if frames % 200 == 0:
				print("MG bowl f=", frames, " game=", minis.game, " money=", money)
		if mg == "pen" or mg == "penk":
			if frames == 5:
				player.global_position = lz.pen.spot
			if frames == 9:
				print("MG pen action=", shop_action, " label=", hud.shop_label)
				minis._pen_start(mg == "penk")
			var gm: Dictionary = minis.g
			if minis.game == "pen":
				if gm.ph == "ax" and absf(float(gm.get("pw", 0.0)) - (0.2 + er)) < 0.02:
					minis._tap()
				elif gm.ph == "ay" and absf(float(gm.get("pw", 0.0)) - 0.45) < 0.02:
					minis._tap()
				elif gm.ph == "wait" and float(gm.t) >= float(gm.tk) - 0.1 - er and float(gm.dive_t) < 0.0:
					minis._keeper_dive(-int(gm.side))
				if gm.ph == "after" and float(gm.t) < 0.03:
					print("MG pen f=", frames, " kick=", gm.kick, " score=", gm.score, " tgt=", (gm.tgt as Vector3).snapped(Vector3.ONE * 0.1), " dive=", gm.dive)
			if frames % 200 == 0:
				print("MG pen f=", frames, " game=", minis.game, " money=", money)
		if mg == "arcade" or mg == "race":
			var cab: Dictionary = lz.arcade[0 if mg == "arcade" else 1]
			if frames == 5:
				player.global_position = cab.pos
			if frames == 9:
				print("MG arc action=", shop_action, " label=", hud.shop_label)
				_shop_action()
			if minis.game == "arcade":
				var gm: Dictionary = minis.g
				if mg == "arcade":
					gm.hold = 1 if int(frames / 40) % 2 == 0 else -1
				elif frames % 30 == 0:
					minis._arc_press(1 if rng.randf() < 0.5 else -1)
			if frames % 100 == 0:
				print("MG arc f=", frames, " game=", minis.game, " g=", {} if minis.g.is_empty() else {"score": minis.g.score, "lives": minis.g.lives, "objs": minis.g.objs.size()}, " money=", money, " hud=", hud.visible)
		if mg == "fish":
			var fs: Array = minis.fish_spots[minis.fish_spots.size() - 1]
			if frames == 5:
				player.global_position = fs[0] + Vector3(0, 0.1, 0)
			if frames == 12:
				print("MG fish action=", shop_action, " label=", hud.shop_label, " p=", player.global_position.snapped(Vector3.ONE * 0.1))
				_shop_action()
			var gm: Dictionary = minis.g
			if minis.game == "fish":
				if gm.ph == "ready" and frames % 60 == 0:
					minis._tap()
				elif gm.ph == "bite" and float(gm.t) > 0.3:
					minis._tap()
				elif gm.ph == "reel" and float(gm.fb) <= 0.0 and absf(float(gm.pw) - float(gm.zc) - er) < 0.02:
					minis._tap()
			if frames % 100 == 0:
				print("MG fish f=", frames, " ph=", gm.get("ph", ""), " caught=", gm.get("caught", 0), " money=", money)
		if mg == "boat":
			if frames == 5:
				player.global_position = minis.boat_spot + Vector3(0, 0.1, 0)
			if frames == 12:
				print("MG boat action=", shop_action, " label=", hud.shop_label)
				_shop_action()
			if minis.game == "boat" and player.vehicle:
				var c = player.vehicle
				var tg = minis.target()
				if tg != null:
					var to: Vector3 = tg - c.global_position
					c.steer_in = clampf(wrapf(atan2(to.x, to.z) - c.yaw, -PI, PI) * 1.5, -1.0, 1.0)
					c.throttle = 1.0
				var cc := Vector3(450, 30, 0)
				cam_yaw = c.yaw + PI
			if frames % 60 == 0 and minis.game == "boat":
				var rs := []
				for r in minis.g.racers:
					rs.append([r.name, r.cp, snappedf(r.boat.v, 0.1) if is_instance_valid(r.boat) else -1])
				print("MG boat f=", frames, " t=", snappedf(minis.g.t, 0.1), " pos=", minis._boat_pos(), " r=", rs, " money=", money)
			if frames % 60 == 0 and minis.game == "":
				print("MG boat over f=", frames, " money=", money)
	if v == "places":
		# Lote 29b: PL=gas|gym|bb|train
		var pl := OS.get_environment("PL")
		if frames == 4:
			god = true
			money = 5000
		if pl == "gas":
			var gs: Dictionary = city.gas
			if frames == 5:
				player.global_position = gs.canopy + Vector3(0, 0, -16)
				cam_yaw = PI
				cam_pitch = 0.15
			if frames == 12:
				var sh: Dictionary = shop_of("gas")
				var cp: Vector3 = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3
				player.global_position = cp
			if frames == 16:
				print("PLC gas action=", shop_action, " near=", shop_near, " label=", hud.shop_label)
				player.global_position = gs.canopy + Vector3(0, 0, -18)
			if frames == 30:
				places.hit_pump(gs.pumps[0].node, 100.0)
			if frames == 90:
				print("PLC gas dead=", places.pumps.filter(func(q): return q.dead).size(), "/", places.pumps.size())
			if frames == 92:
				places.reset()
				print("PLC gas reset dead=", places.pumps.filter(func(q): return q.dead).size())
		if pl == "gym":
			var st: Dictionary = city.sports.stations[0]
			if frames == 5:
				player.global_position = st.pos
			if frames == 9:
				print("PLC gym action=", shop_action, " hint=", hud.hint.text)
				_shop_action()
			if frames == 40:
				cam_yaw = st.yaw + PI * 0.75
			if frames == 330:
				print("PLC gym stamina=", places.stamina, " run=", player.run_speed, " busy=", places.busy(), " money=", money)
				var st2: Dictionary = city.sports.stations[4]
				player.global_position = st2.pos
			if frames == 334:
				_shop_action()
			if frames == 360:
				cam_yaw = city.sports.stations[4].yaw + PI * 0.8
		if pl == "bb":
			if frames == 5:
				player.global_position = city.sports.spot
			if frames == 9:
				print("PLC bb action=", shop_action)
				_shop_action()
			# 5 arremessos: força ideal (ou ERR=)
			if frames > 12 and not places.bb.is_empty() and places.bb.phase == "aim":
				places.bb.pw = 0.62 + float(OS.get_environment("ERR") if OS.get_environment("ERR") != "" else "0")
				places._shoot_ball()
				print("PLC bb shoot made=", places.bb.made, " balls=", places.bb.balls)
			if frames % 40 == 0 and frames > 12:
				print("PLC bb f=", frames, " bb=", {} if places.bb.is_empty() else {"made": places.bb.made, "balls": places.bb.balls, "phase": places.bb.phase}, " money=", money)
		if pl == "train":
			# Lote 31: elevador de verdade (entra, aperta, sobe), embarca, pula a viagem, depois atropelamento
			var rs: Dictionary = city.rail.stations[1]
			var e0: Dictionary = places.elevs[1]
			if frames == 5:
				player.global_position = rs.ground
				cam_yaw = atan2(-(rs.elev.basis.z).x, -(rs.elev.basis.z).z)
			if frames == 30:
				print("PLC elev outside act=", shop_action, " door_o=", snappedf(e0.doors[0].o, 0.01))
				player.global_position = rs.elev * Vector3(0, e0.y0 + 0.05, 0)
			if frames == 40:
				print("PLC elev inside act=", shop_action)
				_shop_action()
			if frames > 40 and frames % 40 == 0 and frames < 520:
				print("PLC elev f=", frames, " y=", snappedf(e0.y, 0.01), " to=", e0.to, " ply=", snappedf(player.global_position.y, 0.01), " act=", shop_action, " d1=", snappedf(e0.doors[1].o, 0.01))
			if frames == 520:
				print("PLC elev top act=", shop_action, " ply=", snappedf(player.global_position.y, 0.01))
				player.global_position = rs.board
			if frames > 520 and shop_action == "rail_on" and not places.riding and not has_meta("rid"):
				_shop_action()
				set_meta("rid", frames)
			if places.riding and frames == get_meta("rid", -99) + 30:
				print("PLC riding hud=", hud.visible, " ui=", places._ride_ui.visible, " skip=", places._btn_skip.visible, " off=", places._btn_off.visible)
				if OS.get_environment("NOSKIP") == "":
					places._skip_trip()
			if frames > 520 and frames % 40 == 0:
				print("PLC train f=", frames, " act=", shop_action, " tr_at=", places.tr_at, " riding=", places.riding, " hud=", hud.visible, " money=", money, " pos=", player.global_position.snapped(Vector3.ONE))
		if pl == "hit":
			# trem atropela: jogador parado nos trilhos à frente do trem
			if frames == 5:
				god = false
				var rl: Dictionary = city.rail
				places.tr_stop = 0.0
				places.tr_at = -1
				places.tr_v = 12.0
				var sx: float = places.tr_x + 30.0
				player.global_position = city._rail_at(rl.path, rl.cum, sx) + Vector3(0, rl.y + 0.3, 0)
			if frames % 20 == 0:
				print("PLC hit f=", frames, " dead=", combat.dead, " hp=", hp, " tr_v=", snappedf(places.tr_v, 0.1), " py=", snappedf(player.global_position.y, 0.1))
		if pl == "stairs":
			var rs2: Dictionary = city.rail.stations[0]
			var b2: Transform3D = rs2.elev
			if frames == 5:
				player.global_position = rs2.stairs
			# sobe "andando" ponto a ponto pelo meio de cada lance e confere que pisa nos degraus
			var k: int = (frames - 10) / 30
			if frames >= 10 and (frames - 10) % 30 == 0 and k < 8:
				var tsb: Transform3D = Transform3D(b2.basis, b2.origin - b2.basis.z * 28.0)
				var lane: float = 0.75 if k % 2 == 0 else -0.75
				var h: float = city.RAIL_Y / 8.0
				player.global_position = tsb * Vector3(lane, k * h + h * 0.5 + 0.6, 0)
			if frames >= 10 and (frames - 10) % 30 == 25 and k < 8:
				print("PLC stairs k=", k, " y=", snappedf(player.global_position.y, 0.01), " floor=", player.is_on_floor())
			if frames == 300:
				player.global_position = rs2.plat
	if v == "club":
		# Lote 28b: CLUBV=floor|bar|out
		var cl: Dictionary = city.club
		if frames == 4:
			god = true
			money = 5000
			tod = 22.0
			player.global_position = cl.entry
		if frames == 8:
			cam_yaw = PI
			cam_pitch = 0.12
			print("CLB action=", shop_action, " label=", hud.shop_label, " hint=", hud.hint.text)
			_shop_action()
		if frames == 60:
			print("CLB inside=", club_sys.inside, " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " money=", money, " people=", club_sys.people.size(), " music=", music._cur_key)
			player.global_position = Vector3(cl.floor.get_center().x, 0.35, cl.floor.position.y + 1.0)
		if frames == 64:
			print("CLB floor action=", shop_action)
			_shop_action()
			print("CLB dancing=", club_sys.dancing, " pose=", player.body.arm_pose)
		if frames == 66:
			var sh: Dictionary = shop_of("club")
			var cp: Vector3 = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3
			if OS.get_environment("CLUBV") == "bar":
				player.global_position = cp
		if frames == 70 and OS.get_environment("CLUBV") == "bar":
			print("CLB bar action=", shop_action, " label=", hud.shop_label)
			_shop_action()
			print("CLB drunk=", club_sys.drunk, " money=", money)
		if frames > 66 and OS.get_environment("CLUBV") != "out":
			cam_yaw = PI if OS.get_environment("CLUBV") != "bar" else -PI * 0.5
			cam_pitch = 0.25
		if frames == 72 and OS.get_environment("CLUBV") == "out":
			player.global_position = cl.entry + Vector3(0, 0, -10)
			cam_yaw = PI
			cam_pitch = 0.1
			tod = 23.0
	if v == "coll" and OS.get_environment("PHOTO") != "":
		var lh2: Vector3 = VILLAGE.lighthouse_pos()
		if frames == 4:
			god = true
			player.global_position = lh2 + Vector3(-40, 0.5, 30)
		if frames == 20:
			cam.global_position = lh2 + Vector3(-40, 2.0, 30)
			cam.look_at(lh2 + Vector3(0, 10, 0))
			collect.on_photo(cam)
			print("COLP ", collect.places.filter(func(p): return p.got).map(func(p): return p.id), " money=", money)
			# a mesma foto de novo não paga
			collect.on_photo(cam)
			print("COLP2 money=", money)
		if frames == 24:
			ui.show_collections()
	elif v == "coll":
		if frames == 4:
			god = true
			for r in collect.relics:
				print("COLR ", r.id, " ", r.pos.snapped(Vector3.ONE * 0.1))
		# visita uma relíquia a cada 10 quadros (2 quadros perto para o raio achar o chão)
		var ri: int = (frames - 6) / 10
		if frames >= 6 and ri < collect.relics.size():
			var r: Dictionary = collect.relics[ri]
			if (frames - 6) % 10 == 0:
				player.global_position = r.pos + Vector3(4.0, 0.3, 0)
				player.velocity = Vector3.ZERO
			if (frames - 6) % 10 == 4:
				player.global_position = r.pos + Vector3(0, -0.4, 0)
				player.velocity = Vector3.ZERO
			if (frames - 6) % 10 == 8:
				print("COLG ", r.id, " got=", r.got, " y=", snappedf(r.pos.y, 0.1), " money=", money)
		var t0: int = 6 + collect.relics.size() * 10 + 4
		if frames == t0:
			var c0: Dictionary = collect.cars[0]
			print("COLC ", collect.cars.map(func(c): return [c.id, is_instance_valid(c.node), (c.node.global_position.snapped(Vector3.ONE) if is_instance_valid(c.node) else "-")]))
			player.global_position = c0.node.global_position + Vector3(2.5, 0, 0)
		if frames == t0 + 3:
			_toggle_car()
		if frames == t0 + 90:
			print("COLC got=", collect.cars[0].got, " veh=", player.vehicle, " owned=", owned_cars.size())
			if player.vehicle:
				eject_player(Vector3.ZERO)
		if frames == t0 + 95:
			var lh: Vector3 = VILLAGE.lighthouse_pos()
			player.global_position = lh + Vector3(-40, 0.5, 30)
			cine_cam = true
			cam.global_position = lh + Vector3(-40, 2.0, 30)
			cam.look_at(lh + Vector3(0, 10, 0))
		if frames == t0 + 98:
			collect.on_photo(cam)
			print("COLP ", collect.places.map(func(p): return [p.id, p.got]), " money=", money)
			ui.show_collections()
	if v == "estate":
		# Lote 28: EST=pent|beach|garage|biz  EVENT=gang|rob  BACK= distância da câmera
		var eid := OS.get_environment("EST")
		if frames == 4:
			for k in city.estates:
				print("ESTP ", k, " door=", city.estates[k].door.snapped(Vector3.ONE * 0.1), " bed=", city.estates[k].bed.snapped(Vector3.ONE * 0.1), " garage=", city.estates[k].garage.size())
			god = true
		if eid in city.estates:
			var e: Dictionary = city.estates[eid]
			var out: Vector3 = e.door - e.spawn
			out.y = 0
			out = out.normalized()
			if frames == 5:
				player.global_position = e.door
			if frames == 12:
				player.global_position = e.door + out * float(OS.get_environment("BACK") if OS.get_environment("BACK") != "" else "0")
			if frames < 14:
				cam_yaw = atan2(-out.x, -out.z) + PI
				cam_pitch = 0.15
			if frames == 10:
				print("EST action=", shop_action, " label=", hud.shop_label, " hint=", hud.hint.text)
				money = 99999
				_shop_action()
				print("EST owned=", estate.owned, " home=", estate.home, " money=", money, " spawn=", spawn_point().snapped(Vector3.ONE * 0.1))
			if frames == 16 and eid == "pent":
				player.global_position = e.door
			if frames == 18 and eid == "pent":
				print("EST up action=", shop_action)
				_shop_action()
			if frames == 120 and eid == "pent":
				print("EST roof pos=", player.global_position.snapped(Vector3.ONE * 0.1), " action=", shop_action)
				cam_yaw = atan2(e.spawn.x - player.global_position.x, e.spawn.z - player.global_position.z) + PI
			if frames == 30 and eid != "pent":
				# carro na 1ª vaga -> guardado; salva, apaga e carrega
				var sl: Array = e.garage[0]
				var c = _spawn_car(sl[0], sl[1], Color(0.8, 0.1, 0.1), false, "sport")
				_garage_store(c)
				print("EST cars=", owned_cars)
			if frames == 40 and eid != "pent":
				ui.save_game()
				load_game()
				print("EST load owned=", estate.owned, " home=", estate.home, " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " cars=", _owned_nodes().map(func(c): return c.global_position.snapped(Vector3.ONE * 0.1)), " slot=", e.garage[0][0].snapped(Vector3.ONE * 0.1))
			if frames == 42 and eid != "pent":
				player.global_position = e.door + out * 9.0
				cam_yaw = atan2(-out.x, -out.z) + PI
		if eid == "biz":
			var sh: Dictionary = shop_of("food")
			if frames == 5:
				player.global_position = sh.safe
			if frames == 10:
				print("BIZ action=", shop_action, " label=", hud.shop_label, " hint=", hud.hint.text)
				money = 99999
				_shop_action()
				print("BIZ owned=", estate.biz.food)
			if frames == 12:
				tod += 6.0
			if frames == 14:
				print("BIZ cash after 6h=", snappedf(estate.biz.food.cash, 1), " label=", hud.shop_label)
				_shop_action()
				print("BIZ money=", money, " cash=", estate.biz.food.cash)
			if frames == 16:
				cam_yaw = atan2(sh.safe.x - sh.center.x, sh.safe.z - sh.center.z)
				player.global_position = sh.center
			var evk := OS.get_environment("EVENT")
			if evk != "" and frames == 20:
				estate.start_event("food", evk)
				player.global_position = sh.pos + Vector3(0, 0, -14.0)
				cam_yaw = 0.0
			if evk != "" and frames > 20 and frames % 30 == 0:
				var evs: Dictionary = estate.ev
				print("EVT ", frames, " ", evs.get("kind", "-"), " t=", snappedf(evs.get("t", 0.0), 0.1), " units=", evs.get("units", []).filter(func(q): return is_instance_valid(q) and q.hp > 0.0).size(), " car=", (evs.car.global_position.distance_to(player.global_position) if evs.get("car") != null and is_instance_valid(evs.car) else -1), " money=", money)
			if evk == "gang" and frames == 150:
				for q in estate.ev.get("units", []):
					if is_instance_valid(q):
						q.damage(999.0, Vector3.ZERO, false)
			if evk == "rob" and frames == 150 and estate.ev.get("car") != null:
				estate.ev.car.take_damage(200.0)
	if v == "copexit":
		if frames == 6:
			wanted = 2
			police.on_crime()
			god = true
		if frames % 15 == 0 and frames > 6:
			var ps = police.units.map(func(u): return [u.kind, snappedf(u.car.global_position.distance_to(player.global_position), 1), snappedf(u.car.linear_velocity.length(), 0.1), u.out, u.car.has_meta("drv_node")])
			print("CEX ", frames, " units=", ps, " cops=", police.cops.map(func(c): return snappedf(c.global_position.distance_to(player.global_position), 1)))
	if v == "seacops":
		if frames == 4:
			player.global_position = Vector3(world2.SHORE_X + 60.0, 0.3, 30.0)
			wanted = 3
			police.on_crime()
			god = true
		if frames % 20 == 0:
			print("SEC ", frames, " units=", police.units.map(func(u): return [u.kind, snappedf(u.car.global_position.distance_to(player.global_position), 1)]), " swimming_cops=", police.cops.filter(func(c): return is_instance_valid(c) and c.swimming).size())
	if v == "shopwalk" or v == "shopin":
		var sh: Dictionary = shop_of("guns" if v == "shopwalk" else "shop24")
		if frames == 4:
			player.global_position = sh.pos
		if frames > 5 and frames < 40:
			var tgt: Vector3 = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3
			var to: Vector3 = tgt - player.global_position
			to.y = 0
			cam_yaw = atan2(to.x, to.z) + PI
			player.move_input = Vector2(0, 1) if to.length() > 0.6 else Vector2.ZERO
			hud.joy = Vector2(0, -1) if to.length() > 0.6 else Vector2.ZERO
		if frames == 40:
			hud.joy = Vector2.ZERO
			print("SHP action=", shop_action, " near=", shop_near, " pos=", player.global_position.snapped(Vector3.ONE * 0.1), " counter=", sh.counter)
			if v == "shopin":
				combat.weapon = "pistol"
				combat._equip()
		if frames == 44 and v == "shopin":
			print("SHP action2=", shop_action)
			_rob_clerk(shop_near)
		if frames == 70 and v == "shopin":
			print("SHP money=", money, " wanted=", wanted, " clerk_mode=", clerks.get("shop24").mode if is_instance_valid(clerks.get("shop24")) else "virou capanga", " thugs=", missions.thugs.size())
		if frames > 40:
			cam_pitch = -0.1
	if v == "sinkcar":
		if frames == 4:
			player.global_position = my_car.door_world()
		if frames == 6:
			_toggle_car()
		if frames == 40:
			my_car.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(world2.SHORE_X + 30.0, 2.0, 20.0))
			my_car.linear_velocity = Vector3.ZERO
		if frames % 10 == 0 and frames > 6:
			print("SNK ", frames, " y=", snappedf(my_car.global_position.y, 0.01), " veh=", player.vehicle != null, " hp=", snappedf(hp, 0.1), " br=", snappedf(breath, 0.01), " st=", vehanim.state, " sink=", my_car.has_meta("sink_t"))
		if frames == 130 and player.vehicle:
			_toggle_car()
		if frames > 130 and frames < 170:
			cam_pitch = 0.3
	if v == "reload":
		if frames == 6:
			combat.weapon = "pistol"
			combat.ammo["pistol"] = 30
			combat._equip()
		if frames > 8 and frames < 120:
			combat.shoot()
			if frames % 6 == 0:
				print("RLD ", frames, " ", combat.label(), " rt=", snappedf(combat.reload_t, 0.01))
	if v == "whale" or v == "squid":
		if frames == 4:
			var bt = null
			for c in cars:
				if is_instance_valid(c) and c.kind == "boat" and c.get("subkind") == "boat" and c.get("npc_drv") == null:
					bt = c
					break
			set_meta("bt", bt)
			bt.global_position = Vector3(world2.SHORE_X + (400.0 if v == "whale" else 950.0), world2.WATER_Y, 0.0)
			player.global_position = bt.global_position + Vector3(2, 0, 0)
		if frames == 6:
			_toggle_car()
		if frames == 40 and v == "whale":
			sea.whale_cd = 0.0
			sea._rng.seed = 1
			for i in 200:
				if sea.whale: break
				sea._whale_tick(1.0, player.global_position, world2)
		if frames % 10 == 0:
			print("SEA ", frames, " veh=", player.vehicle != null, " whale=", sea.whale != null, " squid=", snappedf(sea.squid_t, 0.01), " dead=", combat.dead, " bhp=", snappedf(get_meta("bt").hp, 1) if is_instance_valid(get_meta("bt")) else -1)
	if v == "hudnear":
		if frames == 4:
			player.global_position = my_car.door_world() + Vector3(1.5, 0, 0)
		if frames % 20 == 0:
			print("HUD ", frames, " can_enter=", hud.can_enter, " btns=", hud.buttons.keys())
	if v == "coast":
		if frames > 3:
			player.global_position = Vector3(-640.0, 1.0, 0.0)
			cam_yaw = -PI * 0.5
			cam_pitch = 0.5
	if v == "steal":
		if frames == 10:
			var a = traffic_sys.agents.filter(func(x): return x.car.kind == "sedan" or x.car.kind == "hatch")[0]
			var c = a.car
			traffic_sys.agents.erase(a)
			traffic_sys.agents.append(a)
			c.linear_velocity = Vector3.ZERO
			set_meta("sc", c)
			player.global_position = c.door_world() + c.global_transform.basis.x * 1.5
		if frames == 12:
			_toggle_car()
		if frames % 5 == 0 and frames > 10 and frames < 80:
			print("STL ", frames, " st=", vehanim.state, " veh=", player.vehicle != null, " door=", snappedf(get_meta("sc").door_open, 0.01), " peds=", peds.size(), " pose=", player.body.pose)
	if v == "force":
		if frames == 4:
			var c = _spawn_car(my_car.global_position + Vector3(0, 0, 16.0), 0.0, Color(0.3, 0.5, 0.2), false, "sedan")
			c.unlocked = false
			set_meta("fc", c)
		if frames == 8:
			player.global_position = get_meta("fc").door_world()
		if frames == 10:
			_toggle_car()
		if frames % 4 == 0 and frames > 8 and frames < 60:
			print("FRC ", frames, " st=", vehanim.state, " pose=", player.body.pose, " unlocked=", get_meta("fc").unlocked, " door=", snappedf(get_meta("fc").door_open, 0.01))
	if v == "tire":
		if frames == 10:
			var c = my_car
			var w = c.wheels[0]
			var from: Vector3 = w.global_position + Vector3(6, 1.2, 0)
			var vh: Dictionary = combat._vehicle_parts(from, (w.global_position - from).normalized(), 20.0)
			print("TIRE part=", vh.get("kind", "-"))
			if not vh.is_empty():
				combat._hit_vehicle_part(vh, 40.0)
			print("TIRE burst=", c.burst.size(), " slip=", w.wheel_friction_slip)
	if v == "crash2":
		if frames == 6:
			var base: Vector3 = Vector3(city._center(2), 0.7, city._center(2) - city.CELL * 0.5 + 2.6)
			var a = _spawn_car(base + Vector3(-25, 0, 0), PI * 0.5, Color(0.8, 0.1, 0.1), false, "sedan")
			var b = _spawn_car(base + Vector3(25, 0, 0), -PI * 0.5, Color(0.1, 0.3, 0.8), false, "sedan")
			a.linear_velocity = Vector3(16, 0, 0)
			b.linear_velocity = Vector3(-16, 0, 0)
			set_meta("ca", a)
			set_meta("cb", b)
			player.global_position = base + Vector3(-6, 0, 12)
			cam_yaw = 0.3
		if frames > 6 and frames < 60:
			get_meta("ca").throttle = 1.0
			get_meta("cb").throttle = 1.0
		if frames % 10 == 0 and frames > 6:
			var a2 = get_meta("ca")
			var b2 = get_meta("cb")
			print("CR2 ", frames, " A hp=", snappedf(a2.hp, 1), " eng=", snappedf(a2.engine_hp, 1), " v=", snappedf(a2.linear_velocity.length(), 0.1), " | B hp=", snappedf(b2.hp, 1), " eng=", snappedf(b2.engine_hp, 1), " lights_broken=", a2.lights_broken)
	if v == "dive":
		if frames == 4:
			player.global_position = Vector3(world2.SHORE_X + 120.0, 0.5, 30.0)
		if frames > 10 and frames < 200:
			hud.jump_held = true
		if frames % 20 == 0:
			print("DIV ", frames, " swim=", player.swimming, " y=", snappedf(player.global_position.y, 0.1), " uw=", player.underwater, " breath=", snappedf(breath, 1), " hp=", snappedf(hp, 1))
	if v == "sharkboat":
		if frames == 4:
			var bt = null
			for c in cars:
				if c.kind == "boat":
					bt = c
					break
			bt.global_position = Vector3(world2.SHORE_X + 330.0, 0.4, 40.0)
			player.global_position = bt.global_position + Vector3(0, 1.4, 0)
			set_meta("bt", bt)
		if frames == 6:
			vehanim.start_enter(get_meta("bt"))
		if frames % 20 == 0:
			var bt2 = get_meta("bt")
			print("SHK ", frames, " veh=", player.vehicle.kind if player.vehicle else "-", " boat_hp=", snappedf(bt2.hp, 1) if is_instance_valid(bt2) else -1, " shark=", shark != null, " dead=", combat.dead, " hp=", snappedf(hp, 1), " swim=", player.swimming)
	if v == "airjump":
		if frames == 4:
			var h = _near_kind("heli")
			h.global_position = Vector3(-205, 60, 70)
			set_meta("aj", h)
			player.global_position = h.global_position
			vehanim.start_enter(h)
		if frames == 40:
			_toggle_car()
		if frames % 10 == 0:
			var ajh = get_meta("aj", null)
			if ajh and is_instance_valid(ajh):
				print("AIR heli y=", snappedf(ajh.global_position.y, 0.1), " dead=", ajh.dead, " fall=", ajh._fall)
			print("AIR ", frames, " veh=", player.vehicle != null, " rag=", player.body.ragdolled, " down=", snappedf(combat.down_t, 0.1), " hp=", snappedf(hp, 1), " y=", snappedf((player.body.parts[0].global_position.y if player.body.ragdolled else player.global_position.y), 0.1), " dead=", combat.dead)
	if v == "carry":
		if frames == 4:
			player.global_position = my_car.trunk_world() + Vector3(0, 0, -2.0)
			shot_ped = Ped.new()
			add_child(shot_ped)
			var pp: Vector3 = player.global_position + Vector3(1.0, 0, 0)
			shot_ped.setup([pp, pp, pp, pp], 0, rng)
			peds.append(shot_ped)
		if frames == 6:
			shot_ped.hit(null, Vector3(0, 1, 0), false)
		if frames == 40:
			print("CAR action=", shop_action)
			_shop_action()
		if frames == 42:
			player.global_position = my_car.trunk_world()
		if frames == 46:
			print("CAR action2=", shop_action, " carrying=", combat.carrying != null)
			_shop_action()
		if frames == 70:
			print("CAR cargo=", my_car.cargo, " carrying=", combat.carrying != null, " trunk=", snappedf(my_car.trunk_open, 0.01))
	if v == "arrest1":
		if frames == 4:
			player.global_position = Vector3(city._center(3), 0.3, -0.5 * city.CELL + 7.5)
			combat.owned = {"fist": true}
			combat.weapon = "fist"
			combat._equip()
			_raise_wanted(1)
		if frames % 20 == 0:
			for cp in police.cops:
				if is_instance_valid(cp):
					print("   cop d=", snappedf(cp.global_position.distance_to(player.global_position), 0.1), " arrest=", cp.arrest_only, " anim=", cp.anim, " target=", cp.target != null, " pose=", cp.body.pose, " v=", snappedf(cp.velocity.length(), 0.1))
			print("ARR ", frames, " knows=", police.knows, " seen=", police.seen, " stars=", wanted, " cops=", police.cops.size(), " arresting=", police.arresting, " busted_t=", snappedf(combat.busted_t, 0.1), " down=", snappedf(combat.down_t, 0.1), " wasted=", hud.wasted, " pos=", player.global_position.snapped(Vector3.ONE))
	if v == "cover":
		if frames == 4:
			_raise_wanted(3)
			combat.weapon = "pistol"
			god = true
		if frames % 30 == 0:
			var cv := 0
			var crouch := 0
			for cp in police.cops:
				if is_instance_valid(cp) and cp.cover_pos != Vector3.INF: cv += 1
				if is_instance_valid(cp) and cp.body.pose == "cover": crouch += 1
			print("COV ", frames, " cops=", police.cops.size(), " with_cover=", cv, " crouched=", crouch)
		if frames == 200:
			for cp in police.cops:
				if is_instance_valid(cp) and not cp.down:
					cp.damage(500.0, Vector3.FORWARD, false)
					break
		if frames > 200 and frames % 10 == 0:
			var rs := 0
			for cp in police.cops:
				if is_instance_valid(cp) and cp.rescue_rb != null: rs += 1
			print("RSC ", frames, " rescuing=", rs)
	if v == "store" and frames == 4:
		var sh: Dictionary = city.shops[0]
		player.global_position = sh.pos + Vector3(-4, 0, -7)
		cam_yaw = PI + 0.3
		cam_pitch = -0.08
	if v == "store2" and frames == 4:
		var sh2: Dictionary = city.shops[1]
		player.global_position = sh2.pos + Vector3(3, 0, -6)
		cam_yaw = PI - 0.4
		cam_pitch = -0.05
	if v in ["parkour", "parkour2", "parkour3", "pktree"]:
		if frames == 4:
			var base := Vector3(city._center(2), 0.15, city._center(2) - city.BLOCK * 0.5 + 2.0)
			var hh: float = {"parkour": 1.0, "parkour2": 2.2, "parkour3": 0.9, "pktree": 3.0}[v]
			var sb := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = {"parkour": Vector3(4.0, hh, 0.5), "parkour2": Vector3(4.0, hh, 3.0), "parkour3": Vector3(0.12, hh, 6.0), "pktree": Vector3(0.4, hh, 0.4)}[v]
			cs.shape = bx
			sb.add_child(cs)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = bx.size
			mi.mesh = bm
			sb.add_child(mi)
			add_child(sb)
			sb.global_position = base + Vector3(-12.0, hh * 0.5, 0)
			player.global_position = base + Vector3(-20.0, 0.1, 0)
			cam_yaw = -PI * 0.5
		if frames > 6 and frames < 80:
			hud.joy = Vector2(0, -1)
			hud.sprint = true
		# parkour manual: pula quando chega perto do obstáculo
		var face_x: float = city._center(2) - 12.0 - {"parkour": 2.0, "parkour2": 2.0, "parkour3": 0.06, "pktree": 0.2}[v]
		if frames > 6 and player.pk_t < 0.0 and player.is_on_floor() and player.global_position.x > face_x - 0.9 and frames < 70:
			player.jump()
		if frames % 4 == 0 and frames < 90:
			print("PKR ", frames, " kind=", player.pk_kind, " t=", snappedf(player.pk_t, 0.01), " pos=", player.global_position.snapped(Vector3.ONE * 0.1))
	if v == "loadprof" and frames == 30:
		var t0 := Time.get_ticks_msec()
		reset_world()
		print("LDP reset_world total ", Time.get_ticks_msec() - t0, " ms")
		print("LDP carros ", prof_car[1], " em ", prof_car[0] / 1000, " ms · aeronaves/barcos ", prof_arc[1], " em ", prof_arc[0] / 1000, " ms · malhas de corpo geradas ", Humanoid.SKMISS)
	if v == "skin":
		if frames == 4:
			cam_mode = 0
			player.global_position = road_snap(player.global_position) + Vector3(0, 0.3, 5.0)
			if OS.get_environment("JK") != "":
				player.outfit.jacket = "5a3a22"
				player.outfit.jk = int(OS.get_environment("JK"))
				player.outfit.legs = 1
				player.outfit.shoes = 1
				player.outfit.top = 2
				player.rebuild_body()
				combat._equip()
		if frames > 4:
			player.body.rotation.y = float(OS.get_environment("BYAW")) if OS.get_environment("BYAW") != "" else 0.4
			cam_yaw = 0.0
			cam_pitch = float(OS.get_environment("CPITCH")) if OS.get_environment("CPITCH") != "" else -0.05
			player.body.arm_pose = OS.get_environment("APOSE")
	if v == "npcskin":
		# fila com todos os tipos de NPC (etapa 1b: corpo novo em todos)
		if frames == 4:
			cam_mode = 0
			var base: Vector3 = road_snap(player.global_position) + Vector3(0, 0.25, 0)
			player.global_position = base + Vector3(0, 0, 9.0)
			var kinds := ["cop", "swat", "heavy", "gang_g", "gang_p", "soldier", "guard", "thug"]
			for i in kinds.size():
				var cp := Cop.new()
				add_child(cp)
				cp.setup(i * 7 + 3, kinds[i])
				cp.global_position = base + Vector3(-7.0 + i * 1.3, 0, 4.0)
				cp.rotation.y = 0.0
				cp.set_physics_process(false)
				cp.set_process(false)
			for i in 6:
				var pd := Ped.new()
				var pth := [base + Vector3(-4.0 + i * 1.3, 0, 1.5), base + Vector3(-4.0 + i * 1.3, 0, 1.6)]
				if i >= 4:
					pth = [Vector3(200, 0, 0), Vector3(201, 0, 0)]
				var r := RandomNumberGenerator.new()
				r.seed = 40 + i
				pd.setup(pth, 0, r)
				add_child(pd)
				pd.global_position = base + Vector3(-4.0 + i * 1.3, 0, 1.5)
				pd.set_physics_process(false)
				pd.set_process(false)
				if i < 2:
					set_meta("rag%d" % i, pd)
		if frames == 14 and OS.get_environment("RAGT") != "":
			for i in 2:
				var pd = get_meta("rag%d" % i)
				pd.set_process(true)
				pd.set_physics_process(true)
				pd.hit(null, Vector3(0, 0, 4.0), i == 1)
		if frames > 4:
			cam_yaw = 0.0
			cam_pitch = -0.08
			player.visible = false
	if v == "dogwalk":
		# cachorros na cidade: câmera atrás de um cachorro com dono (DOGI=n escolhe)
		if frames == 6:
			var i := int(OS.get_environment("DOGI")) if OS.get_environment("DOGI") != "" else 0
			var d: Dictionary = dogs.dogs[mini(i, dogs.dogs.size() - 1)]
			set_meta("dog", d)
			var vc := {}
			for q in peds:
				if is_instance_valid(q):
					var k := str(q.vex.get("work", "")) + ("/old" if q.vex.has("old") else "") + "/b%d" % int(q.vex.get("body", 0))
					vc[k] = vc.get(k, 0) + 1
			print("DOG n=%d owned=%d  PEDS %s" % [dogs.dogs.size(), dogs.dogs.filter(func(x): return x.owner != null).size(), str(vc)])
		if frames > 6 and has_meta("dog"):
			var d: Dictionary = get_meta("dog")
			if is_instance_valid(d.n):
				var dp: Vector3 = d.n.global_position
				player.global_position = dp + Vector3(3.5, 0, 0)
				player.velocity = Vector3.ZERO
				player.visible = false
				cam_yaw = PI * 0.5
				cam_pitch = -0.2
				if frames % 60 == 0:
					print("DOGP f=%d pos=%s owner=%s flee=%.1f" % [frames, str(dp.snapped(Vector3(0.1, 0.1, 0.1))), str(d.owner != null), d.flee])
			if frames == int(OS.get_environment("SHOOT")) and OS.get_environment("SHOOT") != "":
				dogs.scare(d.n.global_position + Vector3(4, 0, 0), 20.0)
	if v == "people":
		# variedade de gente (item 3): tipos de corpo, idosos, penteados, roupas de trabalho e cachorros
		if frames == 4:
			cam_mode = 0
			var base: Vector3 = road_snap(player.global_position) + Vector3(0, 0.05, 0)
			var pxo := float(OS.get_environment("PX")) if OS.get_environment("PX") != "" else 0.0
			player.global_position = base + Vector3(pxo, 0, float(OS.get_environment("PZ")) if OS.get_environment("PZ") != "" else 9.0)
			var row := [
				[{"body": 0}, Color(0.2, 0.35, 0.65)], [{"body": 1, "hair_style": 1}, Color(0.7, 0.2, 0.3)],
				[{"body": 2}, Color(0.85, 0.75, 0.3)], [{"body": 3, "hair_style": 3}, Color(0.45, 0.6, 0.35)],
				[{"body": 4, "hair_style": 2}, Color(0.55, 0.35, 0.6)], [{"body": 1, "hair_style": 4}, Color(0.9, 0.9, 0.88)],
				[{"body": 0, "old": true, "prop": "cane"}, Color(0.5, 0.45, 0.4)], [{"body": 1, "old": true, "hair_style": 2}, Color(0.6, 0.5, 0.7)],
				[{"work": "doctor"}, Color.WHITE], [{"work": "nurse", "body": 1, "hair_style": 2}, Color.WHITE],
				[{"work": "gari", "prop": "broom"}, Color.WHITE], [{"work": "guard"}, Color.WHITE], [{"work": "worker", "body": 2}, Color.WHITE]]
			if OS.get_environment("BEACH") != "":
				row = [[{"body": 1, "beach": true, "hair_style": 1}, Color.WHITE], [{"body": 4, "beach": true, "hair_style": 2}, Color.WHITE], [{"body": 1, "beach": true, "hair_style": 4}, Color.WHITE], [{"body": 0, "beach": true}, Color.WHITE], [{"body": 2, "beach": true}, Color.WHITE]]
			var by := float(OS.get_environment("BYAW")) if OS.get_environment("BYAW") != "" else 0.0
			for i in row.size():
				var h := Humanoid.new()
				var ex: Dictionary = row[i][0]
				var hair := Color(0.8, 0.8, 0.78) if ex.has("old") else Color(0.12, 0.08, 0.05)
				h.build(row[i][1], Color(0.18, 0.2, 0.28) if not ex.has("beach") else Color.from_hsv(float(i) * 0.21, 0.7, 0.8), [Color(0.92, 0.75, 0.6), Color(0.55, 0.36, 0.22), Color(0.78, 0.56, 0.38)][i % 3], hair, ex)
				add_child(h)
				h.add_to_group("tmp")
				h.global_position = base + Vector3(-7.8 + i * 1.3, 0, 3.0)
				h.rotation.y = by
				h.animate(0.0, 0.016)
			# cachorros: 5 raças paradas em fila + 1 com dono
			var pl: Array = []
			for i in 5:
				pl.append([base + Vector3(-3.0 + i * 1.5, 0, 5.5), base + Vector3(-3.0 + i * 1.5, 0, 5.6)])
			dogs.clear()
			dogs._rng.seed = 3
			for i in 5:
				var d: Dictionary = dogs._make(dogs.BREEDS[i])
				d.n.global_position = pl[i][0]
				d.n.rotation.y = 1.2
				d.loop = pl[i]
				d.pause = 99.0
				d.sit = i == 2
				dogs.dogs.append(d)
		if frames > 4:
			cam_yaw = 0.0
			cam_pitch = -0.1
			player.visible = false
	if v == "anim1c":
		# 5 bonecos lado a lado no mesmo movimento, cada um num instante diferente (ANIM=walk|run|
		# idle|fall|land|crawl|tread|wrec|turn)
		var mode := OS.get_environment("ANIM")
		if frames == 4:
			cam_mode = 0
			var base: Vector3 = road_snap(player.global_position) + Vector3(0, 0.05, 0)
			player.global_position = base + Vector3(0, 0, 7.5)
			var hs := []
			for i in 5:
				var h := Humanoid.new()
				h.build(Color(0.2, 0.35, 0.65), Color(0.15, 0.16, 0.2), Color(0.78, 0.56, 0.38), Color(0.1, 0.07, 0.05))
				add_child(h)
				h.global_position = base + Vector3(-4.4 + i * 2.2, 0, 3.0) + (Vector3(0, 0.9, 0) if mode in ["crawl", "tread", "wrec"] else Vector3.ZERO)
				h.rotation.y = PI * 0.5 if mode in ["walk", "run", "crawl", "prone"] else 0.0
				h.set_meta("t", i * (0.13 if mode in ["walk", "run", "crawl"] else (0.07 if mode == "land" else 0.28)))
				hs.append(h)
			set_meta("a1c", hs)
		if frames > 4 and has_meta("a1c"):
			cam_yaw = 0.0
			cam_pitch = -0.1
			player.visible = false
			for h in get_meta("a1c"):
				var tt: float = h.get_meta("t")
				var steps := 0
				# avança o tempo de cada um até o seu instante (só no 1º quadro), depois fica parado
				if not h.has_meta("done"):
					h.set_meta("done", true)
					match mode:
						"fall":
							h.airborne = true
							h.air_vy = -14.0
						"land":
							h.airborne = true
							h.air_vy = -9.0
							for q in 20:
								h.animate(0.0, 0.03)
							h.airborne = false
						"prone":
							h.crawling = true
						"crawl", "tread":
							h.swimming = true
						"wrec":
							h.swimming = true
							h.start_water_recover(false)
					steps = int(tt / 0.02) + (3 if mode in ["walk", "run", "crawl"] else 0) * 25 + (20 if mode in ["fall", "idle", "turn"] else 1)
					var spd: float = {"walk": 1.4, "run": 6.0, "crawl": 3.0, "turn": 5.0, "prone": 0.4}.get(mode, 0.0)
					for q in steps:
						if mode == "turn":
							h.rotation.y += 0.05
						h.animate(spd, 0.02)
	if v == "carshow":
		# vitrine dos carros (etapa 1d): CKINDS=lista, CYAW=ângulo, CDIST=distância da câmera
		if frames == 4:
			cam_mode = 0
			var base: Vector3 = road_snap(player.global_position)
			var ks: PackedStringArray = (OS.get_environment("CKINDS") if OS.get_environment("CKINDS") != "" else "sedan,hatch,suv,sport").split(",")
			var cols := [Color(0.7, 0.08, 0.08), Color(0.12, 0.3, 0.7), Color(0.85, 0.85, 0.86), Color(0.1, 0.1, 0.11), Color(0.95, 0.6, 0.1), Color(0.2, 0.5, 0.3)]
			var yaw := float(OS.get_environment("CYAW")) if OS.get_environment("CYAW") != "" else 0.6
			for i in ks.size():
				_spawn_car(base + Vector3(-float(ks.size() - 1) * 2.6 + i * 5.2, 0.6, 0.0), yaw, cols[i % cols.size()], ks[i] == "police", ks[i] if ks[i] != "police" else "")
			var dd := float(OS.get_environment("CDIST")) if OS.get_environment("CDIST") != "" else 9.0
			player.global_position = base + Vector3(0, 0.3, dd)
		if frames > 4:
			cam_yaw = 0.0
			cam_pitch = float(OS.get_environment("CPITCH")) if OS.get_environment("CPITCH") != "" else -0.12
			player.visible = false
	if v == "weather":
		# clima (1e): WEATHER=clear|cloudy|rain|storm|fog, HOUR=hora, WVIEW=street|sea|car
		if frames == 2:
			if OS.get_environment("HOUR") != "":
				tod = float(OS.get_environment("HOUR"))
				daynight.apply(0.0, true)
			cam_mode = 1
			var wv := OS.get_environment("WVIEW")
			player.global_position = Vector3(0, 0.3, -32)
			if wv == "sea":
				player.global_position = Vector3(world2.SHORE_X - 6.0, 1.5, 20.0)
				cam_yaw = -PI * 0.5
			elif wv == "car":
				var wc = _spawn_car(road_snap(player.global_position) + Vector3(0, 0.6, -6.0), 0.0, Color(0.7, 0.1, 0.1), false, "sedan")
				if OS.get_environment("WENTER") != "" and wc:
					finish_enter(wc)
			elif wv == "inside":
				var dr: Vector3 = city.safehouse.door
				player.global_position = dr + (city.safehouse.spawn - dr).normalized() * 2.5
				player.global_position.y = city.safehouse.spawn.y
			if OS.get_environment("CYAW") != "":
				cam_yaw = float(OS.get_environment("CYAW"))
		if frames > 2:
			cam_pitch = -0.12
		if frames == 40 and OS.get_environment("BOLT") != "":
			weather._bolt_t = 0.0
		if frames >= 150 and frames % 20 == 10 and OS.get_environment("NEARPED") != "":
			var best = null
			for q in peds:
				if is_instance_valid(q) and q.mode == "" and q._umb != null and (best == null or q.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
					best = q
			if best:
				var bf: Vector3 = best.body.global_basis.z
				player.global_position = best.global_position + bf * 4.0 + Vector3(0, 0.2, 0)
				var to2: Vector3 = best.global_position - player.global_position
				cam_yaw = atan2(to2.x, to2.z) + PI
				print("UMB ", frames, " peds_umb=", peds.filter(func(q): return is_instance_valid(q) and q._umb != null).size())
		if frames % 30 == 0:
			print("WTH ", frames, " state=", weather.state, " cloud=", snappedf(weather.cloud, 0.01), " rain=", snappedf(weather.rain, 0.01), " wet=", snappedf(weather.wet, 0.01), " fog=", snappedf(world_env.fog_density, 0.0001), " sun=", snappedf(sun.light_energy, 0.01), " drops=", weather._rain_p.emitting, " wetmats=", weather._wet_mats.size(), " wave=", snappedf(world2.wave_k, 0.01), " indoor=", snappedf(_indoor, 0.01), " interior=", interior, " paused=", get_tree().paused, " cov=", weather.covered(), " vk=", weather._veh_kind(), " snd=", weather._rain_snd != null, " drum=", weather._drum_cur, " dw=", weather._drum_w.keys(), " ddb=", (snappedf(weather._drum_snd.volume_db, 0.1) if weather._drum_snd else -99.0))
	if v == "radio":
		# 2a: gera cada faixa na hora (mede tempo e confere o sinal), salva WAV e testa o rádio no carro
		if frames == 3 and OS.get_environment("RENDER") != "":
			var out_dir := OS.get_environment("RENDER")
			for spec in [{"style": "funk", "bpm": 130.0, "seed": 100}, {"style": "pop", "bpm": 122.0, "seed": 117}, {"style": "rock", "bpm": 146.0, "seed": 134}, {"style": "lofi", "bpm": 78.0, "seed": 151}, {"style": "forro", "bpm": 112.0, "seed": 168}, {"style": "chase", "bpm": 150.0, "seed": 11}, {"style": "beach", "bpm": 96.0, "seed": 21}]:
				var t0 := Time.get_ticks_msec()
				var smp: PackedFloat32Array = music.render(spec)
				var dt_ms := Time.get_ticks_msec() - t0
				var rms := 0.0
				var pk := 0.0
				var bad := 0
				for x in smp:
					if is_nan(x):
						bad += 1
						continue
					rms += x * x
					pk = maxf(pk, absf(x))
				rms = sqrt(rms / smp.size())
				print("MUS ", spec.style, " ms=", dt_ms, " len=", snappedf(smp.size() / 22050.0, 0.1), "s rms=", snappedf(rms, 0.01), " peak=", snappedf(pk, 0.01), " nan=", bad)
				music._wav(smp).save_to_wav(out_dir + "/m_" + spec.style + ".wav")
			var t1 := Time.get_ticks_msec()
			var dj: AudioStreamWAV = music._dj_voice(401)
			print("MUS dj ms=", Time.get_ticks_msec() - t1, " len=", snappedf(dj.data.size() / 2.0 / 22050.0, 0.1))
			dj.save_to_wav(out_dir + "/m_dj.wav")
		if frames == 4 and OS.get_environment("MOOD") != "":
			if OS.get_environment("MOOD") == "beach":
				player.global_position = Vector3(world2.SHORE_X - 6.0, 1.5, 20.0)
			else:
				player.global_position = Vector3(0, 0.3, -32)
				wanted = 2
				police.on_crime()
				police.knows = true
		elif frames == 4:
			player.global_position = Vector3(0, 0.3, -32)
			_spawn_car(road_snap(player.global_position) + Vector3(2.5, 0.6, 0), 0.0, Color(0.1, 0.3, 0.7), false, "sedan")
		if frames == 8 and OS.get_environment("MOOD") == "":
			_toggle_car()
		if frames == 70 and OS.get_environment("MOOD") == "":
			for q in maxi(1, int(OS.get_environment("RSTEP")) if OS.get_environment("RSTEP") != "" else 1):
				music.next_station()
		if frames % 20 == 0:
			print("RAD ", frames, " veh=", player.vehicle != null, " st=", music.station, " cur=", music._cur_key, " tracks=", music.tracks.keys(), " btn=", hud.buttons.has("radio"), " playing=", music._pa.playing)
	if v == "talk":
		# 2b: balões de fala + rádio da polícia
		if frames == 4:
			player.global_position = Vector3(0, 0.3, -32)
			cam_yaw = 0.0
			cam_pitch = -0.1
			var base: Vector3 = road_snap(player.global_position)
			for i in 3:
				var pd := Ped.new()
				var pth := [base + Vector3(-3.0 + i * 3.0, 0, -5.0), base + Vector3(-3.0 + i * 3.0, 0, -5.1)]
				var r2 := RandomNumberGenerator.new()
				r2.seed = 70 + i
				pd.setup(pth, 0, r2)
				add_child(pd)
				pd.global_position = pth[0]
				pd.set_physics_process(false)
				pd.set_process(false)
				set_meta("tp%d" % i, pd)
		if frames == 8:
			voices.say(get_meta("tp0"), "angry")
			voices.say(get_meta("tp1"), "scared")
			voices.say(get_meta("tp2"), "glasses")
			wanted = 2
			police.on_crime()
			police.knows = true
		if frames % 10 == 0:
			print("TLK ", frames, " clips=", voices.clips.size(), " bubbles=", voices._bubbles.size(), " radio='", voices._radio_msg, "' show=", snappedf(voices._radio_show, 0.1))
	if v == "walkanim":
		if frames == 4:
			cam_yaw = PI * 0.5
			cam_pitch = -0.1
		if frames > 6:
			hud.joy = Vector2(-1, 0)
			hud.sprint = frames > 30
	if v == "beachpeds" and frames == 4:
		player.global_position = Vector3(world2.BEACH_X0 + 32.0, 1.3, -195.0)
		cam_yaw = PI * 0.5 + 0.4

func _near_kind(k: String):
	var best = null
	for c in cars:
		if is_instance_valid(c) and c.kind == k and (best == null or c.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
			best = c
	return best

## cenas de teste do lote 7
func _test_views() -> void:
	var v := shot_view
	_test9(v)
	if v == "beach" and frames == 4:
		player.global_position = Vector3(world2.SHORE_X - 20.0, 1.3, 30.0)
		cam_yaw = -PI * 0.5 - 0.5
		cam_pitch = -0.12
	if v == "swim":
		if frames == 4:
			player.global_position = Vector3(world2.SHORE_X + 14.0, 0.5, 20.0)
			cam_yaw = -PI * 0.5
		if frames > 6:
			hud.joy = Vector2(0, -1)
		if frames % 30 == 0:
			print("SWIM ", frames, " swim=", player.swimming, " pos=", player.global_position.snapped(Vector3.ONE * 0.1))
	if v in ["airport", "planefly", "helifly"] and frames == 4:
		var k: String = "heli" if v == "helifly" else "plane"
		var pl = _near_kind(k) if false else null
		for c in cars:
			if c.kind == k:
				pl = c
				break
		player.global_position = pl.global_position + pl.global_transform.basis.x * (6.0 if k == "plane" else 2.4)
		cam_yaw = PI * 0.5 if v == "airport" else 0.0
	if v in ["planefly", "helifly"]:
		if frames == 6:
			_toggle_car()
		if player.vehicle and frames > 6:
			var c = player.vehicle
			if v == "planefly":
				c.throttle = 1.0
				c.stick = Vector2(0, -0.6 if frames > 130 else 0.0)
			else:
				c.throttle = 1.0 if frames < 120 else 0.0
				c.stick = Vector2(0.0, 0.6 if frames > 120 else 0.0)
		if frames % 30 == 0:
			print("FLY ", frames, " veh=", player.vehicle.kind if player.vehicle else "-", " anim=", vehanim.state, " pos=", (player.vehicle.global_position if player.vehicle else player.global_position).snapped(Vector3.ONE), " v=", snappedf(player.vehicle.v, 0.1) if player.vehicle else 0.0, " dead=", player.vehicle.dead if player.vehicle else false)
	if v == "roadblock":
		# 3★ fugindo de carro por uma avenida: a polícia monta um bloqueio à frente, fora da vista
		if frames == 4:
			god = true
			var rc = _spawn_car(Vector3(city._center(1) - city.CELL * 0.5 + 2.6, 0.8, -city.extent() + 30.0), 0.0, Color.RED, false, "sport")
			player.global_position = rc.global_position
			vehanim.cancel()
			finish_enter(rc)
			wanted = 3
			police.knows = true
			police.seen = true
			police.rb_cd = 2.0
		if frames == 12:
			police._place_roadblock(player.vehicle.global_position, Vector3(0, 0, 1))
			print("RBK placed=", police.roadblocks.size())
		if frames == 40 and police.roadblocks.size() > 0:
			# vai até perto do bloqueio para ver (câmera olhando para ele)
			var rb0: Vector3 = police.roadblocks[0].pos
			player.vehicle.global_position = rb0 + Vector3(0, 0.8, -26.0)
			player.vehicle.linear_velocity = Vector3.ZERO
			cam_yaw = PI
			cam_pitch = 0.15
		if frames % 30 == 0:
			print("RBK ", frames, " n=", police.roadblocks.size(), " at=", police.roadblocks.map(func(r): return [r.pos.snapped(Vector3.ONE), r.cars.size(), r.cops.size()]), " p=", (player.vehicle.global_position if player.vehicle else player.global_position).snapped(Vector3.ONE), " v=", snappedf(player.vehicle.linear_velocity.length(), 0.1) if player.vehicle else 0.0, " hp=", hp)
	if v == "wingbreak":
		# avião voando baixo de lado contra um prédio: a asa bate, quebra e cai; depois explode e a carcaça cai
		if frames == 4:
			var pz: float = city._center(3)
			var px: float = city._center(3) - city.CELL * 0.5 - 60.0
			var pl = _spawn_arcade(OS.get_environment("PK") if OS.get_environment("PK") != "" else "plane", Vector3(px, 9.0, pz + city.BLOCK * 0.5 + float(OS.get_environment("WZ") if OS.get_environment("WZ") != "" else "-2")), PI * 0.5, Color.RED)
			pl.v = 35.0
			pl.engine_on = true
			pl._had_driver = false
			set_meta("wb", pl)
			player.global_position = Vector3(px + 40.0, 0.3, pz + city.BLOCK * 0.5 + 25.0)
		var wbp = get_meta("wb", null)
		if wbp and is_instance_valid(wbp):
			if not wbp.dead:
				wbp.v = maxf(wbp.v, 30.0) if wbp.wing_broken == 0.0 else wbp.v
				wbp.driver = player if frames < 200 else null
			var to3: Vector3 = wbp.global_position - player.global_position
			cam_yaw = atan2(to3.x, to3.z) + PI
			cam_pitch = 0.2
			if frames == 160 and not wbp.dead:
				wbp.explode()
			if frames % 10 == 0:
				print("WNG ", frames, " pos=", wbp.global_position.snapped(Vector3.ONE * 0.1), " v=", snappedf(wbp.v, 0.1), " broken=", wbp.wing_broken, " wings=", wbp._wings.size(), " dead=", wbp.dead, " vel=", wbp.velocity.snapped(Vector3.ONE * 0.1))
	if v in ["jetfly", "attackheli"]:
		var sk := "jet" if v == "jetfly" else "attack"
		if frames == 4:
			for c in cars:
				if c.get("subkind") == sk:
					player.global_position = c.global_position + c.global_transform.basis.x * (6.0 if sk == "jet" else 2.4)
					cam_yaw = c.rotation.y + PI
					break
		if frames == 6:
			_toggle_car()
		if player.vehicle and frames > 8:
			var c = player.vehicle
			if sk == "jet":
				c.throttle = 1.0
				c.stick = Vector2(0, -0.6 if frames > 16 and frames < 24 else (0.3 if frames > 30 and frames < 36 else 0.0))
			else:
				c.throttle = 1.0 if frames < 90 else 0.0
				c.stick = Vector2(0.0, 0.4 if frames > 90 else 0.0)
				cam_pitch = -0.35
			combat.fire_held = frames > 110 and frames < 160
			combat.missile_held = frames > 120 and frames < 150
		if frames % 5 == 0 and frames < 60:
			for c in cars:
				if c.get("subkind") == sk:
					print("JDB ", frames, " pos=", c.global_position.snapped(Vector3.ONE * 0.01), " hp=", c.hp, " dead=", c.dead, " v=", c.v, " drv=", c.driver != null, " anim=", vehanim.state)
		if frames % 30 == 0:
			print("ARM ", frames, " veh=", (player.vehicle.get("subkind") if player.vehicle else "-"), " armed=", hud.armed, " pos=", (player.vehicle.global_position if player.vehicle else player.global_position).snapped(Vector3.ONE), " wanted=", wanted, " rockets=", combat.rockets.size(), " btns=", hud.buttons.keys())
	if v == "vehrow":
		if frames == 4:
			var ks := ["bike", "moto", "sportbike", "van", "offroad", "super", "truck", "sport", "suv"]
			var road: float = -0.5 * city.CELL
			var base := Vector3(city._center(3), 0.0, road - 9.0)
			player.global_position = base + Vector3(0, 0.3, 0)
			for i in ks.size():
				var vc = _spawn_car(base + Vector3(-11.0 + i * 4.4 if i < 6 else -9.0 + (i - 6) * 9.0, 0.8, 7.0 if i < 6 else 13.0), PI * 0.5, palette_demo[i % palette_demo.size()], false, ks[i])
				vc.parked = true
			cam_yaw = PI
			cam_pitch = -0.2
	if v in ["fpcam", "fpcar", "farcam"]:
		if frames == 4:
			player.global_position = Vector3(city._center(3), 0.3, -0.5 * city.CELL + 6.0)
			cam_mode = 3 if v != "farcam" else 2
			cam_yaw = PI * 0.5
		if v == "fpcar" and frames == 6:
			var fc = _spawn_car(Vector3(city._center(3), 0.7, -0.5 * city.CELL + 2.6), PI * 0.5, Color.RED, false, "sedan")
			player.global_position = fc.global_position
			vehanim.cancel()
			finish_enter(fc)
		if frames % 10 == 0:
			print("CAM ", frames, " mode=", cam_mode, " cam=", cam.global_position.snapped(Vector3.ONE * 0.1), " head_hidden=", _fp_hidden.size())
	if v == "hudedit":
		if frames == 6:
			ui.open_hud_editor(func(): pass)
		if frames == 12:
			hud.edit_sel = "fire"
			hud.layout_ovr["foot:fire"] = [-300.0, -150.0, 1.0]
			hud.edit_scale(1.3)
			hud.layout_ovr["minimap"] = [40.0, 30.0, 0.8]
			hud.root.queue_redraw()
		if frames == 30:
			print("HED ovr=", hud.layout_ovr, " fire=", hud.buttons.get("fire"))
		if frames == 34:
			ui._hed_close(true)
			print("HED saved=", ui.settings.get("hud_layout2"), " edit=", hud.edit_mode, " paused=", get_tree().paused)
	if v == "gangpop":
		var g: String = "g" if frames < 200 else "p"
		var gc: Vector3 = gangs.T[g].c
		if frames == 150 or frames == 200:
			player.global_position = gangs._free_spot(gc, 0.0, 10.0) + Vector3(0, 0.3, 0)
		if frames % 25 == 0:
			var pos := []
			for q in gangs.members[g]:
				if is_instance_valid(q):
					pos.append([snappedf(q.global_position.distance_to(gc), 1), snappedf(q.global_position.y, 0.1), q.visible, q.down, q.body.visible if q.body else null])
			print("GPOP ", frames, " g=", g, " n=", gangs.members[g].size(), " ", pos)
	if v == "hillclose":
		var hl: Array = city.hills[0]
		var c2: Vector2 = hl[0]
		if frames == 4:
			player.global_position = Vector3(c2.x + hl[1] * 0.4, city.hill_h(c2.x + hl[1] * 0.4, c2.y - hl[1] * 0.75) + 0.5, c2.y - hl[1] * 0.75)
		if frames > 5:
			cam_yaw = PI
			cam_pitch = -0.1
	if v == "motogap":
		# roda visual × chão (moto parada, andando e freando)
		if frames == 6:
			player.global_position = Vector3(world2.AIR_X, 0.3, 40.0)
			for i in 3:
				var mk: String = ["moto", "sportbike", "bike"][i]
				var c = _spawn_car(Vector3(world2.AIR_X - 10.0 + i * 8.0, 0.8, 0.0), 0.0, Color(0.2, 0.3, 0.8), false, mk)
				seat_npc(c)
				set_meta("mg%d" % i, c)
		if frames > 6:
			for i in 3:
				var c = get_meta("mg%d" % i)
				c.throttle = 0.6 if frames > 40 and frames < 120 else 0.0
				c.brake_in = 1.0 if frames >= 120 else 0.0
				if frames % 10 == 0:
					var gaps := []
					for w in c.spin:
						var wp: Vector3 = w.global_position
						var gy: float = ground_at(wp, [c.get_rid()], 0.2)
						gaps.append(snappedf(wp.y - c.wheel_r - gy, 0.005))
					var ys := []
					for w in c.wheels:
						ys.append(snappedf(c.to_local(w.global_position).y, 0.005))
					print("MGP ", frames, " ", c.variant, " gap=", gaps, " wl=", ys, " ride=", snappedf(c._ride_y, 0.005), " v=", snappedf(c.linear_velocity.length(), 0.1))
	if v == "crashparts":
		# dano por peça: 4 carros, cada um batido de um lado (frente, trás, lado do motorista, lado do passageiro)
		if frames == 6:
			player.global_position = Vector3(world2.AIR_X, 0.3, 40.0)
			var kinds := ["sedan", "suv", "hatch", "van"]
			for i in 4:
				var c = _spawn_car(Vector3(world2.AIR_X - 14.0 + i * 7.0, 0.8, 0.0), 0.0, Color(0.75, 0.12, 0.1), false, kinds[i])
				set_meta("cp%d" % i, c)
		if frames in [30, 45, 60]:
			for i in 4:
				var c = get_meta("cp%d" % i)
				var dirs := [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0.1), Vector3(-1, 0, 0.3)]
				c._impact_at(dirs[i], 16.0)
				print("CRP ", frames, " ", c.kind, " parts=", c.part_dmg, " hood_pop=", snappedf(c.hood_pop, 0.01), " ajar=", snappedf(c.door_ajar, 0.01), " trunk=", snappedf(c.trunk_pop, 0.01), " bent=", c.bent.size(), " bumpers_vis=", c.bumpers.values().map(func(b): return b.visible))
		if frames > 62 or (frames > 8 and OS.get_environment("CRPNEW") != ""):
			var i3: int = int(OS.get_environment("CRPI")) if OS.get_environment("CRPI") != "" else 0
			var c3 = get_meta("cp%d" % i3)
			var vw: Vector3 = [Vector3(2.2, 1.3, 5.0), Vector3(2.5, 1.6, -5.0), Vector3(5.2, 1.4, 1.0), Vector3(-5.2, 1.4, 1.5)][i3]
			cam.global_position = c3.global_transform * vw
			cam.look_at(c3.global_position + Vector3(0, 0.6, 0), Vector3.UP)
		if frames == 64 and OS.get_environment("CRPHIDE") != "":
			var cc = get_meta("cp2")
			for mi in cc.door_node.get_children():
				if mi is MeshInstance3D and mi.material_override is StandardMaterial3D and mi.material_override.albedo_color.r < 0.1 and mi.material_override.albedo_color.a > 0.9:
					mi.visible = false
					print("CRP hid inner")
			for mi in cc.door_node.get_children():
				if mi is MeshInstance3D:
					var ar = mi.mesh.surface_get_arrays(0)
					var nn := Vector3.ZERO
					var vv := Vector3.ZERO
					for k in ar[Mesh.ARRAY_NORMAL].size():
						nn += ar[Mesh.ARRAY_NORMAL][k]
						vv += ar[Mesh.ARRAY_VERTEX][k]
					print("CRP door mesh col=", mi.material_override.albedo_color, " n=", (nn / ar[Mesh.ARRAY_NORMAL].size()).snapped(Vector3.ONE * 0.01), " v=", (vv / ar[Mesh.ARRAY_VERTEX].size()).snapped(Vector3.ONE * 0.01), " vis=", mi.visible, " rot=", cc.door_node.rotation)
		if frames == 66 and OS.get_environment("CRPFIX") != "":
			for i in 4:
				get_meta("cp%d" % i).repair()
			print("CRP repaired")
	if v in ["gangbase", "gangview", "gangview2"]:
		var gg: String = "p" if v == "gangview2" else "g"
		var hq: Dictionary = city.gang_hq[gg]
		var st: Dictionary = gangs.safes[gg]
		if v != "gangbase":
			if frames == 4:
				player.global_position = hq.gate_out + Vector3(0, 0.3, 0) + hq.fwd * 6.0
			if frames > 5:
				var to: Vector3 = hq.c - player.global_position
				cam_yaw = atan2(-to.x, -to.z)
				cam_pitch = -0.25
		else:
			if frames == 4:
				gangs.skulls = 0
				for q in gangs.members[gg]:
					q.process_mode = Node.PROCESS_MODE_DISABLED     # só a mecânica do cofre
				print("GBS members=", gangs.members[gg].size(), " safe_code=", st.code, " note=", st.note.pos.snapped(Vector3.ONE * 0.1))
				player.global_position = st.note.pos + Vector3(0.8, 0.3, 0)
				if st.note.pos.y > 1.0:
					player.global_position = st.note.pos + Vector3(0, 0.3, 0)
			if frames == 12:
				print("GBS near=", loot_target.kind if loot_target else "-", " action=", shop_action, " label=", hud.shop_label)
				_shop_action()
				print("GBS known=", st.known)
			if frames == 16:
				var sl = gangs.loots.filter(func(l): return l.kind == "safe" and l.gang == gg)[0]
				player.global_position = sl.pos + Vector3(0, 0.3, 0)
			if frames == 20:
				print("GBS safe label=", hud.shop_label, " hint=", hud.hint.text)
				_shop_action()
				print("GBS open=", st.open, " cash=", st.cash)
			if frames == 60:
				var m0 := money
				_shop_action()
				print("GBS took=", money - m0, " cash=", st.cash, " safe_valid=", is_instance_valid(st.node))
			if frames == 70:
				st.open = false
				st.known = false
				st.cash = 3000
				combat.owned["grenade"] = true
				combat.ammo["grenade"] = 2
				print("GBS closed label=", hud.shop_label)
			if frames == 74:
				print("GBS closed label=", hud.shop_label, " hint=", hud.hint.text)
				_shop_action()
				player.global_position = hq.door + hq.fwd * 4.0 + Vector3(0, 0.3, 0)
				print("GBS charge=", st.charge, " gren=", combat.ammo["grenade"])
			if frames == 400:
				print("GBS after blast open=", st.open, " hp=", snappedf(hp, 1), " skulls=", gangs.skulls)
				hp = 100.0
				for q in gangs.members[gg]:
					q.process_mode = Node.PROCESS_MODE_INHERIT
			if frames > 400 and frames % 60 == 0:
				hp = 100.0
				for q in gangs.members[gg]:
					if is_instance_valid(q) and not q.down and frames % 120 == 0:
						q.damage(999.0, Vector3.FORWARD, false)
				var al: int = gangs.members[gg].filter(func(q): return is_instance_valid(q) and not q.down).size()
				print("GBS ", frames, " wave=", gangs.wave_n, " alive=", al, " skulls=", gangs.skulls, " hint=", hud.hint.text.left(70))
	if v == "bikes" and frames % 60 == 0:
		var out := []
		for a in traffic_sys.agents:
			var c = a.car
			if c.get("variant") in ["bike", "moto", "sportbike"] or c.kind == "moto":
				var ax: Vector3 = traffic_sys.node_pos(a.n)
				var lat: float = (c.global_position.x - ax.x) if a.d.x == 0 else (c.global_position.z - ax.z)
				out.append("%s lat=%.1f st=%s v=%.1f" % [c.get("variant"), lat, a.st, c.linear_velocity.length()])
		print("BIK ", frames, " ", out)
	if v == "uberwork":
		if frames == 4:
			var cr = _spawn_car(player.global_position + Vector3(3, 0.6, 0), 0.0, Color(0.1, 0.1, 0.12), false, "sedan")
			finish_enter(cr)
			missions.start_fares("uber")
			missions.uber_wait = 0.1
		if frames == 10:
			missions.uber.waiting = false
			if missions.uber.ped and is_instance_valid(missions.uber.ped):
				missions.uber.ped.queue_free()
				missions.uber.ped = null
			player.vehicle.global_position = missions.uber.pos + Vector3(3, 0.5, 0)
			player.vehicle.linear_velocity = Vector3.ZERO
		if frames == 20:
			missions.uber_msg("here")
			print("UBR chat=", missions.uber_chat, " come_t=", snappedf(missions.uber.come_t, 0.1))
		if frames == 150:
			player.vehicle.global_position = missions.obj_pos + Vector3(2, 0.5, 0)
			player.vehicle.linear_velocity = Vector3.ZERO
		if frames % 20 == 0:
			print("UBR ", frames, " state=", missions.uber.get("state", "-"), " ped=", missions.uber.get("ped") != null and is_instance_valid(missions.uber.get("ped")), " text=", missions.text.left(60), " money=", money, " pts=", uber_pts, " icon=", hud.rating_icon)
		if frames == 60:
			phone.open_uber()
		if frames == 64:
			get_viewport().get_texture().get_image().save_png(shot.replace(".png", "_app.png"))
			phone.close()
	if v in ["airport1", "airport2", "airramp"]:
		if frames == 4:
			god = true
			if v == "airport1":
				player.global_position = Vector3(-330.0, 0.5, 20.0)      # invadiu (a pé) e fica parado
			elif v == "airport2":
				player.global_position = Vector3(-300.0, 0.5, 20.0)      # invadiu e vai para o portão
			else:
				var cr = _spawn_car(Vector3(float(OS.get_environment("RX")) if OS.get_environment("RX") != "" else -200.0, 0.8, -22.0), -PI * 0.5, Color(0.8, 0.1, 0.1), false, "sport")
				player.global_position = cr.global_position
				finish_enter(cr)
		if v == "airport2" and frames > 20:
			var tgt := Vector3(airport.X1 + 6.0, 0.3, 0.0)
			player.move_input = Vector2.ZERO
			player.global_position = player.global_position.move_toward(Vector3(tgt.x, player.global_position.y, tgt.z), 0.12)
		if v == "airramp" and frames > 8 and player.vehicle:
			player.vehicle.throttle = 1.0
			player.vehicle.steer_in = 0.0
		if frames % 20 == 0:
			var broken: int = airport.segs.filter(func(sg): return not sg.alive).size()
			print("AIR ", frames, " state=", airport.state, " warn=", snappedf(airport.warn_t, 0.1), " gate=", snappedf(airport.gate_open, 0.01), " guards=", airport.guards.map(func(g): return [snappedf(g.global_position.distance_to(player.global_position), 1), g.searching] if is_instance_valid(g) else "x"), " hp=", snappedf(hp, 1), " broken=", broken, " p=", (player.vehicle.global_position if player.vehicle else player.global_position).snapped(Vector3.ONE), " v=", snappedf(player.vehicle.linear_velocity.length(), 1) if player.vehicle else 0.0)
	if v in ["busride2", "busjack2"]:
		if frames == 4:
			var b = null
			for a in traffic_sys.agents:
				if a.car.kind == "bus":
					b = a.car
			set_meta("bb", b)
			b.global_position = Vector3(city._center(1) - city.CELL * 0.5 - 2.6, 1.0, city._center(2))
			b.linear_velocity = Vector3.ZERO
			player.global_position = b.door_world()
		if frames == 8:
			get_meta("bb").linear_velocity = Vector3.ZERO
			hud.enter_held = true
			_toggle_car()
		if frames == 10 and v == "busride2":
			hud.enter_held = false
		if frames == 50 and v == "busjack2":
			hud.enter_held = false
		if v == "busride2" and frames > 20 and frames < 60:
			hud.joy = Vector2(0, -1)
		if v == "busride2" and frames == 60:
			hud.joy = Vector2.ZERO
			print("BUS near_seat=", _bus_near_seat(), " action=", shop_action)
		if v == "busride2" and frames == int(OS.get_environment("SIT") if OS.get_environment("SIT") != "" else "70"):
			if _bus_near_seat() < 0:
				bus_ride.lp = bus_seats(bus_ride.bus)[5] + Vector3(-0.5, 0, 0)
			shop_action = "bus_sit"
			_shop_action()
		if frames % 20 == 0:
			print("BUS ", frames, " ride=", not bus_ride.is_empty(), " lp=", (bus_ride.lp.snapped(Vector3.ONE * 0.1) if not bus_ride.is_empty() else Vector3.ZERO), " sit=", bus_ride.get("sit", -9), " veh=", player.vehicle != null, " anim=", vehanim.state, " hold=", not _enter_hold.is_empty(), " passenger=", hud.passenger, " btns=", hud.buttons.keys())
	if v == "gangcops":
		var gc2: Vector3 = gangs.T["g"].c
		if frames == 4:
			god = true
			player.global_position = gangs._free_spot(gc2, 0.0, 10.0) + Vector3(0, 0.3, 0)
		if frames == 30:
			# gangue em guerra atirando; o jogador não revida
			gangs.skulls = 1
			gangs.hunter = "g"
			gangs._arm_all()
			incidents.gang_resp = {}
			var m0 = gangs.members["g"][0]
			for k in 6:
				incidents.on_gang_shot(m0)
			print("INC resp=", not incidents.gang_resp.is_empty())
		if frames % 40 == 0 and not incidents.gang_resp.is_empty():
			var gr: Dictionary = incidents.gang_resp
			print("INC ", frames, " units=", gr.units.map(func(u): return [u.car.global_position.distance_to(gr.pos) if is_instance_valid(u.car) else -1, u.out]), " cops=", gr.cops.size(), " cop_tg=", gr.cops.map(func(c): return c.target != null and c.target != player if is_instance_valid(c) else "x"), " gang_alive=", incidents._gangsters_near(gr.pos, 55.0).size())
	if v == "hitrun":
		if frames == 20:
			god = true
			var best = null
			for a in traffic_sys.agents:
				if a.car.kind in ["sedan", "hatch", "suv"] and (best == null or a.car.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
					best = a.car
			set_meta("hr", best)
			player.global_position = best.global_position + Vector3(6, 0.5, 6)
			incidents._new_case(best)
			if OS.get_environment("WRECK") != "":
				best.take_damage(5000.0)
		if frames % 40 == 0 and incidents.cases.size() > 0:
			var cs: Dictionary = incidents.cases[0]
			print("INC ", frames, " state=", cs.state, " t=", snappedf(cs.t, 0.1), " car=", (cs.car.global_position.snapped(Vector3.ONE) if cs.car and is_instance_valid(cs.car) else "-"), " dead=", (cs.car.dead if cs.car and is_instance_valid(cs.car) else "-"), " unit_d=", (snappedf(cs.unit.global_position.distance_to(cs.car.global_position), 0.1) if is_instance_valid(cs.unit) and cs.car and is_instance_valid(cs.car) else -1.0), " cops=", cs.cops.size(), " suspect=", (cs.suspect.get_class() + " hp=%d tg=%s" % [cs.suspect.hp, str(cs.suspect.get("target") != null)] if cs.suspect and is_instance_valid(cs.suspect) else "-"), " cop_hp=", cs.cops.map(func(c): return int(c.hp) if is_instance_valid(c) else -1), " cop_d=", cs.cops.map(func(c): return snappedf(c.global_position.distance_to(cs.suspect.global_position), 0.1) if is_instance_valid(c) and cs.suspect and is_instance_valid(cs.suspect) else -1.0), " cop_v=", cs.cops.map(func(c): return snappedf(c.velocity.length(), 0.1) if is_instance_valid(c) else -1.0), " sus_y=", (snappedf(cs.suspect.global_position.y, 0.1) if cs.suspect and is_instance_valid(cs.suspect) else 0.0), " cop_tgt=", cs.cops.map(func(c): return c.target == cs.suspect if is_instance_valid(c) else false), " tow=", (cs.tow.global_position.distance_to(cs.car.global_position) if cs.tow and is_instance_valid(cs.tow) and cs.car and is_instance_valid(cs.car) else -1.0), " towing=", cs.tow != null and is_instance_valid(cs.tow) and cs.tow.get_meta("towing", null) != null)
		if frames % 40 == 0 and incidents.cases.is_empty():
			print("INC ", frames, " no cases; leaving=", incidents._leaving.size())
	if v == "gangwar":
		var gc: Vector3 = gangs.T["g"].c
		if frames == 4:
			player.global_position = gangs._free_spot(gc, 0.0, 10.0) + Vector3(0, 0.3, 0)
			print("GNG members g=", gangs.members["g"].size(), " p=", gangs.members["p"].size(), " loots=", gangs.loots.size())
		if frames % 10 == 0:
			print("GNG ", frames, " warn=", snappedf(gangs.warn_t, 0.1), " skulls=", gangs.skulls, " hunter=", gangs.hunter, " hp=", snappedf(hp, 1), " wanted=", wanted, " hint=", hud.hint.text.left(60))
		if frames == 90:
			var l = gangs.loots[0]
			player.global_position = l.pos + Vector3(1.2, 0.3, 0)
		if frames == 96:
			print("GNG loot_action=", shop_action, " money0=", money)
			_shop_action()
			print("GNG money1=", money, " skulls=", gangs.skulls)
	if v == "witness":
		if frames == 4:
			player.global_position = Vector3(city._center(3), 0.3, -0.5 * city.CELL + 6.0)
			combat.owned["pistol"] = true
			combat.weapon = "pistol"
		if frames == 10:
			var victim = null
			for q in peds:
				if is_instance_valid(q) and not q.down and q.mode == "" and (victim == null or q.global_position.distance_to(player.global_position) < victim.global_position.distance_to(player.global_position)):
					victim = q
			var other = null
			for q in peds:
				if is_instance_valid(q) and not q.down and q.mode == "" and q != victim:
					other = q
					break
			if other:
				other.global_position = player.global_position + Vector3(12, 0, 4)
			if victim:
				victim.global_position = player.global_position + Vector3(3, 0, 0)
				combat._damage(victim, 500.0, Vector3.FORWARD)
			print("WIT crime: pending=", crime_pending, " witness=", witness != null, " wanted=", wanted)
		if frames % 10 == 0 and frames > 10:
			print("WIT ", frames, " pending=", crime_pending, " wanted=", wanted, " knows=", police.knows, " zones=", hud.zones.size(), " wmode=", witness.mode if witness and is_instance_valid(witness) else "-")
	if v == "helicrew":
		if frames == 4:
			player.global_position = Vector3(city._center(3), 0.3, -0.5 * city.CELL)
			wanted = 4
			police.on_crime()
		var hh = police.heli
		if frames % 10 == 0:
			print("HEL ", frames, " heli=", hh != null and is_instance_valid(hh), " gunners=", hh.gunners.size() if hh and is_instance_valid(hh) else -1, " crew_dead=", hh.crew_dead if hh and is_instance_valid(hh) else false, " mode=", hh.ai_mode if hh and is_instance_valid(hh) else "", " fall=", hh._fall if hh and is_instance_valid(hh) else false, " hp=", snappedf(hp, 1), " cd=", snappedf(police.heli_cd, 1))
		if frames == 40 and hh and is_instance_valid(hh):
			for g in hh.gunners.duplicate():
				hh.hit_at(g.h.global_position + Vector3(0, 0.95, 0), 200.0)
	if v == "helipilot":
		if frames == 4:
			player.global_position = Vector3(city._center(3), 0.3, -0.5 * city.CELL)
			wanted = 4
			police.on_crime()
		var hh2 = police.heli
		if frames == 40 and hh2 and is_instance_valid(hh2):
			for k in 6:
				hh2.hit_at(hh2.global_transform * Vector3(0, 1.7, 1.6), 40.0)
		if frames % 10 == 0 and hh2 and is_instance_valid(hh2):
			print("HPL ", frames, " pilot=", hh2.pilot_hp, " fall=", hh2._fall, " dead=", hh2.dead, " y=", snappedf(hh2.global_position.y, 0.1))
	if v == "wheelie":
		if frames == 4:
			var mc = _spawn_car(Vector3(city._center(3), 0.7, -0.5 * city.CELL + 2.6), PI * 0.5, Color.RED, false, "sportbike")
			player.global_position = mc.global_position
			vehanim.cancel()
			finish_enter(mc)
		if player.vehicle and frames > 6:
			player.vehicle.throttle = 1.0
			player.vehicle.stick = Vector2(0, (-0.7 if frames < 50 else -1.0) if frames > 14 else 0.0)
		if frames % 4 == 0 and frames < 80:
			print("WHL ", frames, " w=", snappedf(player.vehicle.wheelie, 0.01) if player.vehicle else -1.0, " veh=", player.vehicle != null, " rag=", player.body.ragdolled, " spd=", snappedf(player.vehicle.forward_speed(), 0.1) if player.vehicle else 0.0)
	if v == "ride":
		if frames == 4:
			var rc = _spawn_car(Vector3(city._center(3), 0.7, -0.5 * city.CELL - 2.6), -PI * 0.5, Color.WHITE, false, "pickup")
			rc.unlocked = false
			player.global_position = rc.global_transform * (Vector3(0, 2.9, 0.0) if OS.get_environment("RWALK") != "" else Vector3(0, 2.0, -1.4))
			set_meta("rc", rc)
		var rcc = get_meta("rc", null)
		if frames > 20 and rcc and OS.get_environment("RWALK") == "":
			rcc.throttle = 0.5
		if OS.get_environment("RWALK") != "" and frames > 30 and frames < 80 and player.ride != null:
			player.ride_local.z -= 0.06       # anda do teto da cabine para a caçamba
		if frames % 6 == 0 and frames < 90 and rcc:
			print("RIDE ", frames, " ride=", player.ride != null, " rel=", (rcc.global_transform.affine_inverse() * player.global_position).snapped(Vector3.ONE * 0.1), " carv=", snappedf(rcc.linear_velocity.length(), 0.1), " down=", snappedf(combat.down_t, 0.1))
	if v == "crashreact":
		if frames == 4:
			var pc = _spawn_car(Vector3(city._center(3) - 30.0, 0.7, -0.5 * city.CELL + 2.6), PI * 0.5, Color.BLUE, false, "sedan")
			player.global_position = pc.global_position
			vehanim.cancel()
			finish_enter(pc)
		if frames == 8:
			var tot := {}
			for k in 40:
				var r := rng.randf()
				var key: String = "die" if r < 0.0 else ("break" if r < 0.16 else ("hostile" if r < 0.36 else ("run" if r < 0.52 else ("flee_car" if r < 0.76 else "chase"))))
				tot[key] = tot.get(key, 0) + 1
			# batida real: o carro do trânsito mais perto leva a batida
			var best = null
			for a in traffic_sys.agents:
				if is_instance_valid(a.car) and (best == null or a.car.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
					best = a.car
			if best:
				player.vehicle.global_position = best.global_position + Vector3(0, 0, 6)
				for k in 6:
					var cc = traffic_sys.agents[k].car
					cc.remove_meta("crash_react") if cc.has_meta("crash_react") else null
					_crash_reaction(cc, 12.0)
				print("CRR started tally=", tot)
		if frames == 40:
			var modes := []
			for a in traffic_sys.agents.slice(0, 6):
				modes.append(a.get("mode", "-"))
			print("CRR modes=", modes, " thugs=", missions.thugs.size(), " peds=", peds.size())
	if v == "fallrag":
		if frames == 4:
			player.global_position = Vector3(city._center(3), 30.0, -0.5 * city.CELL)
			cam_pitch = -0.5
		if frames % 6 == 0 and frames < 300:
			var _hy: float = player.body.parts[0].global_position.y if player.body.parts.size() > 0 and is_instance_valid(player.body.parts[0]) else 0.0
			print("FALL ", frames, " y=", snappedf(player.global_position.y, 0.1), " hipy=", snappedf(_hy, 0.1), " rag=", player.body.ragdolled, " down=", snappedf(combat.down_t, 0.1), " hp=", snappedf(hp, 0.1), " pose=", player.body.pose, " wounds=", player.body.wounds)
	if v == "autobench" and frames == 10:
		autobench.start()
	if v == "deathui":
		if frames == 6:
			hp = 0.0
		if frames % 8 == 0 and frames < 120:
			print("DTH ", frames, " ms=", Time.get_ticks_msec() - combat._dead_ms, " dead=", combat.dead, " ts=", snappedf(Engine.time_scale, 0.01), " btn=", ui._resp != null, " load=", ui._load != null)
		if frames == 40 and ui._resp:
			ui._resp.pressed.emit()
		# Lote 49: tempo de cada quadro depois de renascer (com a tela de carregamento ou não)
		if frames >= 38 and frames < 260:
			var nowu := Time.get_ticks_usec()
			var dq: int = nowu - int(get_meta("dfr", nowu))
			set_meta("dfr", nowu)
			if dq > 30000:
				print("DFR ", frames, " ms=", dq / 1000, " load=", ui._load != null, " cars=", cars.size(), " peds=", peds.size(), " nodes=", get_tree().get_node_count())
	if v == "safedoor":
		var hg: Vector3 = city.safehouse.door_hinge
		var outd := -signf(city.safehouse.spawn.z - hg.z)
		if frames == 4:
			player.global_position = hg + Vector3(0.6, 0.3, outd * 6.0)
			cam_yaw = 0.0 if outd < 0 else PI
		if frames == 20:
			player.global_position = hg + Vector3(0.6, 0.3, outd * 1.6)
		if frames % 10 == 0:
			print("DOOR ", frames, " ang=", snappedf(_door_a, 0.01), " d=", snappedf(player.global_position.distance_to(hg), 0.1))
		if frames == 50:
			player.global_position = hg + Vector3(0.6, 0.3, outd * 8.0)
	if v in ["tuning", "tuning2"]:
		var sh := shop_of("v_tuning" if OS.get_environment("VTUNE") == "1" else "tuning")
		if frames == 9 and OS.get_environment("VTUNE") == "1":
			tune_shop = sh
		if frames == 4:
			var out: Vector3 = sh.pos - sh.center
			out.y = 0
			out = out.normalized()
			var tc = _spawn_car(sh.pos + out * 12.0 + Vector3(0, 0.7, 0), atan2(-out.x, -out.z), Color(0.06, 0.2, 0.6), false, "sport" if v == "tuning" else "moto")
			player.global_position = tc.global_position
			vehanim.cancel()
			finish_enter(tc)
		if frames == 10:
			start_tuning()
			print("TUN start=", not tune.is_empty(), " action_ok=", shop_action)
		if frames == 70:
			print("TUN menu=", tune.get("menu", false), " paused=", get_tree().paused, " car=", tune.car.global_position.snapped(Vector3.ONE * 0.1) if not tune.is_empty() else Vector3.ZERO, " center=", sh.center.snapped(Vector3.ONE))
			if v == "tuning":
				money = 99999
				for k in [["wheels", 3], ["hood", 1], ["spoiler", 3], ["sticker", 1], ["fbumper", 1], ["rbumper", 2], ["tint", 2], ["susp", 2], ["interior", 2], ["engine", 3], ["armor", 2], ["trunk", 1], ["paint", Color(0.7, 0.03, 0.03).to_html()]]:
					ui._tune_set(k[0], k[1])
			else:
				money = 99999
				for k in [["wheels", 3], ["sticker", 2], ["engine", 2], ["paint", Color(0.92, 0.92, 0.93).to_html()]]:
					ui._tune_set(k[0], k[1])
			print("TUN cost=", TUNING.cost(ui._tune_old, ui._tune_new), " mods=", tune.car.mods)
		if frames == 74 and OS.get_environment("SUSPLV") != "":
			TUNING._susp(tune.car, int(OS.get_environment("SUSPLV")))
		if frames == 76:
			tune_cam(float(OS.get_environment("TANG")) if OS.get_environment("TANG") != "" else 0.9)
		if frames == 78 and OS.get_environment("SUSPLV") != "" and not tune.is_empty():
			var wy := 0.0
			for w in tune.car.wheels:
				wy += w.global_position.y - tune.car.global_position.y
			print("TSUSP lv=", OS.get_environment("SUSPLV"), " car_y=", snappedf(tune.car.global_position.y, 0.001), " wheel_rel=", snappedf(wy / 4.0, 0.001))
		if frames in [40, 70, 100, 130] and player.vehicle:
			var c0 = player.vehicle
			var wd := 0.0
			for w in c0.wheels:
				wd = maxf(wd, w.global_position.distance_to(c0.global_position))
			print("TUN2 ", frames, " car=", c0.global_position.snapped(Vector3.ONE * 0.1), " max_wheel_dist=", snappedf(wd, 0.01), " cine=", cine_cam, " tune=", not tune.is_empty(), " paused=", get_tree().paused)
		if frames == 80 and v == "tuning":
			ui._tune_set("wheels", 1)
			ui._tune_buy_btn(VBoxContainer.new(), "wheels")
			var p0 := money
			ui._tune_old["wheels"] = ui._tune_new.get("wheels", ui._tune_old.get("wheels"))
			print("TUN2 bought_wheels mods_old=", ui._tune_old.get("wheels"))
		if frames == 90:
			TUNING.apply(tune.car, ui._tune_old)
			ui._close()
			end_tuning()
		if frames > 92 and frames < 130 and player.vehicle:
			player.vehicle.throttle = 0.7
	if v == "boatride":
		if frames == 4:
			for c in cars:
				if c.kind == "boat" and c.get("subkind") == "boat" and c.get("npc_drv") == null and not c.has_meta("anchored"):
					player.global_position = c.global_position + Vector3(0, 1.4, -3.0)
					break
		if frames == 8:
			_toggle_car()
		if player.vehicle and frames > 8:
			player.vehicle.throttle = 1.0 if frames < 160 else 0.0
			player.vehicle.steer_in = 0.4 if frames > 100 else 0.0
		if frames == 220 and player.vehicle:
			_toggle_car()        # sair do barco: deve ficar em pé no convés
		if frames % 30 == 0 or (frames > 220 and frames % 10 == 0):
			print("BOAT ", frames, " veh=", player.vehicle.kind if player.vehicle else "-", " anim=", vehanim.state, " swim=", player.swimming, " ride=", player.ride != null, " pos=", (player.vehicle.global_position if player.vehicle else player.global_position).snapped(Vector3.ONE * 0.1))
	if v == "enter":
		if frames == 4:
			# ENTSIDE=p: do lado do passageiro (Lote 63); ENTSIDE=far: do outro lado com motorista
			var es := OS.get_environment("ENTSIDE")
			var sx := -3.0 if es == "p" else 3.0
			player.global_position = my_car.global_transform * Vector3(sx * 0.7, 0.3, 0.6)
			cam_yaw = 0.9
		if frames == 6:
			_toggle_car()
		if frames == 90:
			_toggle_car()
		if OS.get_environment("ENTSHOT") != "" and frames == int(OS.get_environment("ENTSHOT")):
			get_viewport().get_texture().get_image().save_png(shot.get_basename() + "_e%d.png" % frames)
		if frames % 6 == 0 and frames < 150:
			print("ENT ", frames, " st=", vehanim.state, " ps=", vehanim.pside, " pdoor=", snappedf(my_car.pdoor_open, 0.01), " veh=", player.vehicle != null, " door=", snappedf(my_car.door_open, 0.01), " seat=", (seated.position.snapped(Vector3.ONE * 0.01) if seated else Vector3.ZERO), " vis=", player.visible)
	if v == "interior":
		if frames == 4:
			player.global_position = city.shops[0].pos
		if frames == 8:
			_shop_action()
		if frames == 12:
			print("INT ", interior, " action=", shop_action, " pos=", player.global_position)
	if v == "interior2" and frames == 6:
		enter_interior("cars")
		cam_yaw = PI + 0.4
	if v == "explode":
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-9.0, 0, 6.0)
			cam_yaw = -2.2
		if frames == 30:
			my_car.take_damage(200.0)
		if frames % 20 == 0:
			print("EXP ", frames, " car_dead=", my_car.dead, " hp=", snappedf(hp, 1), " down=", snappedf(combat.down_t, 0.1))
	if v == "propbreak" and frames in [30, 60, 90]:
		# tempo de derrubar um poste/árvore (antes: tirava a colisão do corpo gigante da cidade = engasgo)
		var pi := -1
		for i in city.props.size():
			if city.props[i].alive and city.props[i].pos.distance_to(player.global_position) < 200.0:
				pi = i
				break
		var t0 := Time.get_ticks_usec()
		city.break_prop(pi, Vector3(8, 0, 0), null)
		await get_tree().physics_frame
		await get_tree().physics_frame
		print("PBK ", frames, " prop=", pi, " ms=", (Time.get_ticks_usec() - t0) / 1000, " shapes=", city.body.get_child_count())
	if v == "brakelight":
		# botões FREIO (só freia) e FAROL (liga/desliga a qualquer hora)
		if frames == 4:
			var bc = _spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color.RED, false, "sedan")
			player.global_position = bc.global_position
			vehanim.cancel()
			finish_enter(bc)
		if frames > 8 and frames < 90:
			hud.gas = true
		if frames == 90:
			hud.gas = false
			hud.hbrk = true
		if frames == 40:
			_toggle_lights()
		if player.vehicle and frames % 10 == 0:
			var lit_n := 0
			for cl in daynight.car_lights:
				if cl.car == player.vehicle and cl.l.visible: lit_n += 1
			print("BRL ", frames, " v=", snappedf(player.vehicle.forward_speed(), 0.1), " thr=", player.vehicle.throttle, " brk_in=", player.vehicle.brake_in, " lights_on=", hud.lights_on, " spot=", lit_n, " btns=", hud.buttons.has("hbrake"), hud.buttons.has("lights"))
	if v == "wanted" and frames == 3 and OS.get_environment("RGBENCH") != "":
		var rr := RandomNumberGenerator.new()
		rr.seed = 5
		route_path(Vector3.ZERO, Vector3(10, 0, 10))
		var tmax := 0
		var tsum := 0
		for i in 60:
			var a0 := Vector3(rr.randf_range(-250, 300), 0, rr.randf_range(-700, 400))
			var b0 := Vector3(rr.randf_range(-250, 300), 0, rr.randf_range(-700, 400))
			var t0 := Time.get_ticks_usec()
			route_path(a0, b0)
			var tt := Time.get_ticks_usec() - t0
			tsum += tt
			tmax = maxi(tmax, tt)
		var t1 := Time.get_ticks_usec()
		for i in 60:
			road_snap(Vector3(rr.randf_range(-250, 300), 0, rr.randf_range(-700, 400)))
		print("RGB nodes=", _rg_pts.size(), " segs=", _rg_segs.size(), " avg_us=", tsum / 60, " max_us=", tmax, " snap_us=", (Time.get_ticks_usec() - t1) / 60)
	if v == "wanted":
		if frames == 6 and OS.get_environment("SPTEST") != "":
			# (Lote 60) pontos de nascimento da polícia pelo mapa todo: altura acima do chão
			var rr := RandomNumberGenerator.new()
			rr.seed = 5
			var bad := 0
			var tot := 0
			for k in 400:
				var pp := Vector3(rr.randf_range(-560, 320), 0.5, rr.randf_range(-760, 600))
				if world2.sea_dist(pp.x, pp.z) > -5.0:
					continue
				for fn in ["dispatch", "spawn", "snap"]:
					var sp: Vector3
					if fn == "dispatch":
						sp = police.dispatch_point(pp)[0]
					elif fn == "spawn":
						var a: Array = police._spawn_point(pp, 90.0)
						if a.is_empty():
							continue
						sp = a[0]
					else:
						sp = road_snap(pp) + Vector3(0, 0.8, 0)
					tot += 1
					var q7 := PhysicsRayQueryParameters3D.create(sp + Vector3(0, 0.2, 0), sp + Vector3(0, -40, 0), 1)
					var r7 := get_world_3d().direct_space_state.intersect_ray(q7)
					var gap: float = 99.0 if r7.is_empty() else sp.y - r7.position.y
					var q6 := PhysicsRayQueryParameters3D.create(sp, sp + Vector3(0, 30, 0), 1)
					q6.hit_from_inside = true
					var r6 := get_world_3d().direct_space_state.intersect_ray(q6)
					var inside: bool = not r6.is_empty() and r6.position.distance_to(sp) < 0.05
					if gap > 1.6 or gap < 0.2 or inside:
						bad += 1
						print("SPB ", fn, " pp=", pp.snapped(Vector3.ONE), " sp=", sp.snapped(Vector3.ONE * 0.1), " gap=", snappedf(gap, 0.01), " inside=", inside, " col=", r7.get("collider"))
			print("SPT tot=", tot, " bad=", bad)
		if frames == 2 and OS.get_environment("WPOS") != "":
			var wp: PackedStringArray = OS.get_environment("WPOS").split(",")
			player.global_position = Vector3(float(wp[0]), 0.5, float(wp[1]))
		if frames == 4:
			_raise_wanted(int(OS.get_environment("WHEAT")) if OS.get_environment("WHEAT") != "" else 4)
			combat.weapon = "pistol"
			god = true

		if frames % 30 == 0:
			var dmin := 999.0
			for u in police.units:
				dmin = minf(dmin, u.car.global_position.distance_to(player.global_position))
			if police.units.size() > 0:
				var u0 = police.units[0]
				print("  U0 pos=", u0.car.global_position.snapped(Vector3.ONE), " v=", snappedf(u0.car.forward_speed(), 0.1), " thr=", u0.car.throttle, " str=", snappedf(u0.car.steer_in, 0.01), " brk=", u0.car.brake_in, " out=", u0.out, " nav=", u0.get("nav", {}).get("pts", []).slice(0, 3), " back=", u0.get("nav", {}).get("back", 0.0), " eng=", u0.car.engine_force, " dead=", u0.car.dead)
			print("WNT ", frames, " knows=", police.knows, " sk=", police._sk.global_position.snapped(Vector3.ONE), " pp=", player.global_position.snapped(Vector3.ONE), " nearest=", snappedf(dmin, 1), " stars=", wanted, " units=", police.units.size(), " cops=", police.cops.size(), " heli=", (snappedf(police.heli.global_position.distance_to(player.global_position), 1) if police.heli != null and is_instance_valid(police.heli) else -1), " hp=", snappedf(hp, 1), " seen=", police.seen)
	if v == "aimshot":
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
			cam_yaw = -PI
			cam_pitch = -0.05
			hud.aim = true
			combat.weapon = "rifle"
			combat.ammo["rifle"] = 50
			combat.owned["rifle"] = true
			combat._equip()
		if frames > 20 and frames < 30:
			combat.fire_held = true
	if v == "punch":
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
			shot_ped = Ped.new()
			add_child(shot_ped)
			var pp: Vector3 = player.global_position + Vector3(0, 0, 1.6)
			shot_ped.setup([pp, pp + Vector3(0, 0, 0.1), pp, pp], 0, rng)
			peds.append(shot_ped)
			combat.weapon = "fist"
			combat._equip()
			cam_yaw = PI
		if frames > 10 and frames < 200 and frames % 3 == 0:
			combat.combo_t = 0.5
			combat.shoot()
			print("PUN ", frames, " combo=", combat.combo, " ped_hp=", shot_ped.hp if is_instance_valid(shot_ped) else -1, " down=", shot_ped.down if is_instance_valid(shot_ped) else true, " stars=", wanted)
	if v == "wheel" and frames == 20:
		combat.owned = {"fist": true, "pistol": true, "rifle": true, "rpg": true, "grenade": true}
		combat.ammo = {"pistol": 30, "rifle": 90, "rpg": 3, "grenade": 4}
		combat.owned["molotov"] = true
		combat.ammo["molotov"] = 3
		combat.vown = {"pistol": ["40", "rev", "deagle"], "rifle": ["fal"]}
		combat.set_variant("pistol", "deagle")
		print("VAR pistol=", combat.vid("pistol"), " dmg=", combat.wd("pistol").dmg, " mag=", combat.mag_of("pistol"), " name=", combat.wd("pistol").name)
		combat.weapon = "grenade"
		print("VAR gren=", combat.owned_variants("grenade"), " vid=", combat.vid("grenade"), " -> ", combat.cycle_variant("grenade", 1), " weapon=", combat.weapon, " key=", combat.class_key("grenade"))
		print("VAR cycle=", combat.cycle_variant("pistol", 1), " ", combat.cycle_variant("pistol", 1), " ", combat.cycle_variant("pistol", -1), " rifle=", combat.cycle_variant("rifle", 1), " smg=", combat.cycle_variant("smg", 1))
		ui.show_wheel()
	if v == "rpg":
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-25.0, 0, 0.0)
			combat.owned["rpg"] = true
			combat.ammo["rpg"] = 3
			combat.weapon = "rpg"
			combat._equip()
			cam_yaw = PI * 0.5
			cam_pitch = -0.04
			hud.aim = true
		if frames == 20:
			cam_yaw = atan2(player.global_position.x - my_car.global_position.x, player.global_position.z - my_car.global_position.z)
		if frames == 40:
			combat.shoot()
		if frames % 20 == 0:
			print("RPG ", frames, " rockets=", combat.rockets.size(), " car_hp=", snappedf(my_car.hp, 1), " dead=", my_car.dead)
	if v == "taxi":
		if frames == 4:
			var tx = _near_kind("taxi")
			player.global_position = tx.door_world()
			set_meta("tx", tx)
		if frames == 6:
			vehanim.start_enter(get_meta("tx"))
		if frames == 70:
			print("TAXI action=", shop_action, " label=", hud.shop_label)
			_shop_action()
		if frames % 30 == 0:
			print("TAXI ", frames, " veh=", player.vehicle.kind if player.vehicle else "-", " active=", missions.active, " st=", missions.taxi_state, " obj=", missions.obj_pos, " text=", missions.text)
	if v in ["phone", "phonecam", "selfie", "fpphoto", "call190", "call192", "call666", "uber", "uberwork", "uberwall"]:
		if frames == 4:
			player.global_position = city._center(3) * Vector3(1, 0, 0) + Vector3(0, 0.3, city._center(3) - city.BLOCK * 0.5 + 1.6)
		if v == "phone" and frames == 10:
			phone.open_home()
		if v == "phone" and OS.get_environment("PGAR") != "":
			if frames == 12:
				money = 5000
				player.global_position = road_snap(Vector3(-100, 0, -100)) + Vector3(6, 0.3, 0)
			if frames == 16:
				phone.open_garage()
				var gs: Array = phone._garages()
				print("PGR garages=", gs.map(func(g): return [g[0], g[1].size()]), " price=", phone._deliver_price(my_car), " d0=", snappedf(my_car.global_position.distance_to(player.global_position), 1))
				phone._deliver(gs[0][1][0], phone._deliver_price(my_car))
			if frames == 60:
				print("PGR after d=", snappedf(my_car.global_position.distance_to(player.global_position), 1), " money=", money, " open=", phone.is_open(), " y=", snappedf(my_car.global_position.y, 0.1))
		if v in ["selfie", "fpphoto"] and frames == 10:
			phone.open_camera()
			if v == "selfie":
				phone_cam = 2
				phone._pose_i = int(OS.get_environment("POSE")) if OS.get_environment("POSE") != "" else 0
				phone._apply_pose()
		if v == "fpphoto" and OS.get_environment("PWALK") != "":
			if frames == 32:
				set_meta("pw0", player.global_position)
			if frames > 32 and frames < 92:
				phone._jid = 99
				phone.joy = Vector2(0, -1)
			if frames == 92:
				phone._jid = -1
				phone.joy = Vector2.ZERO
				print("PWK moved=", snappedf(player.global_position.distance_to(get_meta("pw0")), 0.01), " open=", phone.is_open(), " cam=", phone_cam)
		if v in ["selfie", "fpphoto"] and frames == 30:
			print("PHN cam=", phone_cam, " pose=", player.body.arm_pose, " campos=", cam.global_position.snapped(Vector3.ONE * 0.1), " head=", player.body.bones.head.global_position.snapped(Vector3.ONE * 0.1))
		if v == "phonecam" and frames == 10:
			phone.open_camera()
		if v == "phonecam" and frames == 12 and OS.get_environment("PZOOM") != "":
			phone_zoom = float(OS.get_environment("PZOOM"))
		if v == "phonecam" and frames == 16 and OS.get_environment("PZOOM") == "":
			phone._take_photo()
		if v == "phonecam" and frames == 24:
			print("PHN photos=", phone._photos().size())
			phone.close()
			phone.open_gallery()
		if v == "call190" and frames == 10:
			call_service("police")
		if v == "call192" and frames == 10:
			hp = 40.0
			call_service("ambulance")
		if v == "call666" and frames == 10:
			rng.seed = 1
			var tries := 0
			while _horror_t < 0.0 and tries < 60:
				tries += 1
				call_666()
			print("PHN 666 tries=", tries)
		# (Lote 57) Uber com rota forçada atravessando a obra: tem que perceber o muro, dar ré e achar outra rua
		if v == "uberwall" and frames == 10:
			player.global_position = Vector3(32, 1.0, -345)
			var cw = _spawn_car(Vector3(32, 0.8, -232), PI, Color(0.12, 0.12, 0.13), false, "sedan")
			cw.set_meta("uber", true)
			seat_npc(cw)
			missions.ride = {"car": cw, "dest": Vector3(-50, 0, -345), "name": "teste", "path": PackedVector3Array([Vector3(32, 0, -232), Vector3(32, 0, -330), Vector3(32, 0, -345)]), "i": 1, "state": "coming", "fare": 0}
		if v == "uberwall" and frames > 10 and frames % 80 == 0 and not missions.ride.is_empty():
			var rw = missions.ride.car
			print("UBW ", frames, " pos=", rw.global_position.snapped(Vector3.ONE), " v=", snappedf(rw.linear_velocity.length(), 0.1), " i=", missions.ride.i, "/", missions.ride.path.size(), " wall=", snappedf(rw.get_meta("dt_wall", 99.0), 0.1), " blocks=", rg_blocks.size(), " dpl=", snappedf(rw.global_position.distance_to(player.global_position), 1))
		if v == "uber" and frames == 10:
			missions.request_ride(city.hospital_pos, "Hospital")
		if v == "uber" and frames > 10 and missions.ride_car() != null and player.vehicle == null:
			var rc2 = missions.ride_car()
			if rc2.global_position.distance_to(player.global_position) < 20.0 and rc2.linear_velocity.length() < 1.0:
				player.global_position = rc2.global_position + rc2.global_transform.basis.x * -2.2
				_toggle_car()
		if frames % 40 == 0:
			var vs: Array = visits.map(func(x): return [x.kind, x.state, snappedf(x.car.global_position.distance_to(player.global_position), 1) if is_instance_valid(x.car) else -1, x.crew.size(), x.get("i", -1), x.path.size(), x.car.global_position.snapped(Vector3.ONE) if is_instance_valid(x.car) else null, (x.path[mini(x.i, x.path.size() - 1)].snapped(Vector3.ONE) if x.path.size() > 0 else null), snappedf(x.car.linear_velocity.length(), 0.1) if is_instance_valid(x.car) else 0.0, snappedf(x.car.throttle, 0.1) if is_instance_valid(x.car) else 0.0])
			print("PHN ", frames, " visits=", vs, " hp=", snappedf(hp, 1), " dead=", combat.dead, " horror=", snappedf(_horror_t, 0.1), " ride=", (missions.ride.state if not missions.ride.is_empty() else "-"), " rc=", ([missions.ride.car.global_position.snapped(Vector3.ONE), snappedf(missions.ride.car.linear_velocity.length(), 0.1), missions.ride.i, missions.ride.path.size(), missions.ride.car.freeze, snappedf(missions.ride.car.throttle, 0.1)] if not missions.ride.is_empty() else []), " pass=", passenger_ride, " pos=", player.global_position.snapped(Vector3.ONE))
	if v == "jobs":
		var seq := ["truck", "motojob", "gang_g", "gang_p"]
		var k: int = (frames - 4) / 40
		var ph: int = (frames - 4) % 40
		if frames >= 4 and k < seq.size():
			if ph == 0:
				missions._cleanup()
				player.global_position = missions._giver(seq[k]).pos + Vector3(0, 0.3, 0)
			if ph == 6:
				print("JOB ", seq[k], " action=", shop_action, " near=", missions.near_giver.get("id", ""))
				if not missions.near_giver.is_empty():
					missions.offer_options(missions.near_giver)[0][2].call()
			if ph == 30:
				print("JOB ", seq[k], " active=", missions.active, " text=", missions.text, " car=", missions.job_car.kind if missions.job_car and is_instance_valid(missions.job_car) else "-", " drops=", missions.drops.size(), " thugs=", missions.thugs.size(), " near_gang=", missions.near_gang_job(seq[k].substr(5) if seq[k].begins_with("gang") else "g", player.global_position))
	if v == "race":
		if frames == 4:
			money = 5000
			player.global_position = missions._giver("race").pos
		if frames == 10:
			print("RACE action=", shop_action, " near=", missions.near_giver.get("id", ""), " opts=", missions.offer_options(missions.near_giver).map(func(o): return o[0]))
			var oi := int(OS.get_environment("RENT")) if OS.get_environment("RENT") != "" else 1
			# (a opção agora abre a escolha do trajeto; o teste escolhe direto)
			missions.rent_i = oi
			missions.route_sel = int(OS.get_environment("RROUTE")) if OS.get_environment("RROUTE") != "" else 0
			if OS.get_environment("RCUSTOM") != "":
				var rp: Array = []
				for t in OS.get_environment("RCUSTOM").split(";"):
					var xy := t.split(",")
					rp.append(Vector2i(int(xy[0]), int(xy[1])))
				missions.custom_route = ui._route_full(rp).map(func(q): return [q.x, q.y])
				print("RACE custom=", missions.custom_route)
			if OS.get_environment("RMOTO") != "":
				var mc = _spawn_car(player.global_position + Vector3(3, 0.5, 0), 0.0, Color(0.2, 0.9, 0.3), false, "sportbike")
				mc.unlocked = true
				finish_enter(mc)
				missions.rent_i = -1
			missions._start("race")
		if frames == int(OS.get_environment("RFALL")) and player.vehicle:
			var vv: Vector3 = player.vehicle.linear_velocity
			eject_player(Vector3.ZERO)
			combat.knockdown(vv * 0.6 + Vector3(0, 3, 0), 2.6)
			print("RACE fall")
		if frames == int(OS.get_environment("RSTEAL")):
			for c in cars:
				if is_instance_valid(c) and c != missions.job_car and c != player.vehicle:
					player.global_position = c.global_position + c.global_transform.basis.x * (c.body_size.x * 0.5 + 0.8)
					break
		if frames == int(OS.get_environment("RSTEAL")) + 2:
			_toggle_car()
			print("RACE steal can_enter=", hud.can_enter, " busy=", vehanim.busy())
		if frames == int(OS.get_environment("RKILL")) and missions.racers.size() > 0:
			missions.racers[0].car.take_damage(5000.0)
			print("RACE kill racer0")
		if frames == int(OS.get_environment("RCP")):
			missions.race_to_checkpoint()
			print("RACE to checkpoint")
		if frames == 40:
			print("RACE top=", snappedf(missions.race_top, 0.1), " racer_vmax=", missions.racers.map(func(r): return snappedf(r.car.vmax_mult, 0.01)), " kind=", missions.race_kind, " rk=", missions.racers.map(func(r): return [r.kind, r.name, r.col.to_html(false)]))
		if frames > 20 and missions.active == "race" and player.vehicle:
			# o jogador "pilota" com o mesmo piloto automático dos NPCs
			var n: int = missions.checkpoints.size()
			var rt: float = missions.race_t
			if rt < 0.0:
				player.vehicle.throttle = 1.0       # tenta queimar a largada (deve ficar parado)
			elif rt < 0.4 and OS.get_environment("NITRO") != "":
				player.vehicle.throttle = 1.0 if (rt > 0.1 and rt < 0.2) or rt > 0.3 else 0.0
			else:
				missions.drive_to(player.vehicle, missions._dodge(player.vehicle, missions.lane_point(missions.cp_i, 3.0)), missions.lane_point(missions.cp_i + 1, 3.0), 30.0)
		if frames % 40 == 0:
			var rs: Array = missions.racers.map(func(r): return [r.lap, r.cp, snappedf(r.car.linear_velocity.length(), 1)] if is_instance_valid(r.car) else "x")
			if player.vehicle:
				print("RACE car v=", snappedf(player.vehicle.speed_kmh(), 1), "km/h hold=", player.vehicle.hold, " nitro=", snappedf(player.vehicle.nitro_t, 0.1), " draft=", snappedf(player.vehicle.draft, 0.01), " brake_in=", player.vehicle.brake_in, " rt=", snappedf(missions.race_t, 0.1))
			for r in missions.racers:
				if is_instance_valid(r.car):
					print("RACE r pos=", r.car.global_position.snapped(Vector3.ONE), " st=", snappedf(r.get("st", 0.0), 0.1), " thr=", snappedf(r.car.throttle, 0.1), " brk=", r.car.brake_in, " hold=", r.car.hold, " frz=", r.car.freeze, " steer=", snappedf(r.car.steer_in, 0.1))
			print("RACE ", frames, " active=", missions.active, " text=", missions.text, " money=", money, " racers=", rs, " veh=", player.vehicle != null, " hp=", int(hp), " dead=", combat.dead, " busted=", combat.busted_t, " wanted=", wanted, " pos=", player.global_position.snapped(Vector3.ONE))
	if v == "busjack":
		if frames == 4:
			var b = null
			for a in traffic_sys.agents:
				if a.car.kind == "bus":
					b = a.car
			set_meta("bj", b)
			player.global_position = b.door_world()
		if frames == 6:
			_toggle_car()
		if frames % 20 == 0:
			var bb = get_meta("bj")
			var kids: int = bb.get_children().filter(func(n): return n.has_method("set_far")).size()
			print("BJK ", frames, " veh=", player.vehicle != null, " anim=", vehanim.state, " humanoids_on_bus=", kids)
	if v == "mission":
		if frames == 4:
			player.global_position = missions.givers[1].pos
		if frames == 8:
			print("MIS action=", shop_action)
			missions.offer_options(missions.near_giver)[0][2].call()
		if frames % 30 == 0:
			print("MIS ", frames, " active=", missions.active, " text=", missions.text, " hostiles=", missions.hostiles().size(), " timer=", snappedf(missions.timer, 1))
	if v == "busride":
		if frames == 4:
			var b = null
			for a in traffic_sys.agents:
				if a.car.kind == "bus":
					b = a.car
			player.global_position = b.door_world()
		if frames == 6:
			_toggle_car()
		if player.vehicle and frames > 80:
			player.vehicle.throttle = 1.0
		if frames % 30 == 0:
			print("BUSR ", frames, " veh=", player.vehicle.kind if player.vehicle else "-", " anim=", vehanim.state, " v=", snappedf(player.vehicle.speed_kmh(), 1) if player.vehicle else 0.0)
	if v == "fall":
		if frames == 4:
			player.global_position = Vector3(city._center(2), 22.0, city._center(2) - city.BLOCK * 0.5 + 1.0)
		if frames % 15 == 0:
			print("FALL ", frames, " y=", snappedf(player.global_position.y, 0.1), " hp=", snappedf(hp, 1), " down=", snappedf(combat.down_t, 0.1), " rag=", player.body.ragdolled)
	if v == "traffic":
		if frames == 4:
			player.global_position = Vector3(city._center(2) - city.CELL * 0.5 + 9.0, 0.3, city._center(2) - city.CELL * 0.5 + 9.0)
			cam_yaw = PI * 0.25
			cam_pitch = -0.35
		if frames % 60 == 0:
			var mv := 0
			var st := 0
			for a in traffic_sys.agents:
				if a.car.linear_velocity.length() > 2.0: mv += 1
				if a.stuck > 1.0: st += 1
			if frames % 300 == 0:
				for a in traffic_sys.agents:
					if a.car.linear_velocity.length() < 1.0:
						var lim2: float = traffic_sys._ahead_limit(a.car, a.car.global_position)
						var bl = traffic_sys.last_block
						print("  STOP ", a.car.kind, " pos=", a.car.global_position.snapped(Vector3.ONE), " n=", a.n, " d=", a.d, " st=", a.st, " wps=", a.wps.size(), " lim=", snappedf(lim2, 0.1), " blk=", (bl.kind + str(bl.global_position.snapped(Vector3.ONE))) if bl and lim2 < 50 else "-", " thr=", snappedf(a.car.throttle, 0.01), " brk=", snappedf(a.car.brake_in, 0.01), " up=", snappedf(a.car.global_transform.basis.y.y, 0.01))
			print("TRF ", frames, " agents=", traffic_sys.agents.size(), " moving=", mv, " stuck=", st, " clock=", snappedf(Traffic.clock, 0.1), " ns_green=", Traffic.green("ns", Vector2i(3, 3)))
	if v == "motoseat":
		if frames == 4:
			var mo = null
			for c in cars:
				if c.kind == "moto" and not traffic_sys.is_agent(c):
					mo = c
					break
			player.global_position = mo.door_world()
			set_meta("moto", mo)
		if frames == 6:
			_toggle_car()
		if frames == 40:
			cam_yaw = get_meta("moto").rotation.y + PI * 0.5
			cam_idle = 999.0
			cam_pitch = -0.1
	if v == "l45":
		var sc := OS.get_environment("L45")
		if frames == 4:
			player.global_position = my_car.door_world()
		if sc == "home":
			if frames == 5:
				new_game()
			if frames == 25:
				var hv: Dictionary = city.estates.get("vila", {})
				print("L45 home vila=", hv.get("door", "-"), " spawn=", spawn_point().snapped(Vector3.ONE * 0.1), " owned=", estate.owned.keys(), " home=", estate.home, " start=", estate.start,
					" car=", my_car.kind, " ", my_car.global_position.snapped(Vector3.ONE * 0.1), " old=", my_car.has_meta("old"), " safe_owned=", estate.owns_safe())
				print("L45 act_safe=", estate.action_at(city.estates.safe.door), " act_bed=", estate.action_at(city.estates.vila.bed))
			if frames >= 25 and city.estates.has("vila"):
				var hv2: Dictionary = city.estates.vila
				var outd: Vector3 = (hv2.door - hv2.spawn)
				outd.y = 0
				outd = outd.normalized()
				var ppos: Vector3 = hv2.spawn + Vector3(0, 0.1, 0) if OS.get_environment("HOMEIN") != "" else hv2.door + outd * 7.0 + Vector3(0, 0.2, 0)
				player.global_position = ppos
				player.velocity = Vector3.ZERO
				var lk: Vector3 = (hv2.bed if OS.get_environment("HOMEIN") != "" else hv2.door) - ppos
				cam_yaw = atan2(lk.x, lk.z) + PI
				cam_pitch = 0.15
		if sc == "ev":
			var ek := OS.get_environment("EV")
			if frames == 3 and OS.get_environment("EVPOS") != "":
				var ep := OS.get_environment("EVPOS").split(",")
				player.global_position = Vector3(float(ep[0]), 0.3, float(ep[1]))
				player.global_position.y = ground_at(player.global_position + Vector3(0, 3, 0), [], 5.0) + 0.1
			if frames == 20:
				print("L45 ev force ", ek, " -> ", events.force(ek))
			if frames > 20 and frames % 20 == 0:
				var ss := []
				for e in events.list:
					var info: String = "%s/%s t=%.0f d=%.0f" % [e.kind, e.state, e.t, player.global_position.distance_to(e.get("pos", Vector3.ZERO))]
					if e.kind == "medic" and e.has("van") and is_instance_valid(e.van):
						info += " van_d=%.0f crew=%d" % [e.van.global_position.distance_to(e.pos), e.crew.size()]
					if e.kind in ["gangwar"]:
						info += " a=%d b=%d" % [e.ga.filter(func(x): return is_instance_valid(x) and not x.down).size(), e.gb.filter(func(x): return is_instance_valid(x) and not x.down).size()]
					if e.kind in ["gangcops"]:
						info += " g=%d c=%d" % [e.gs.filter(func(x): return is_instance_valid(x) and not x.down).size(), e.cops.filter(func(x): return is_instance_valid(x) and not x.down).size()]
					if e.kind == "race":
						info += " idx=%s" % str(e.idx)
					ss.append(info)
				print("L45 evs ", frames, " ", ss, " cases=", incidents.cases.size(), " money=", money, " wanted=", wanted)
			if frames == 60 and ek == "mug":
				for e in events.list:
					if e.kind == "mug":
						e.robber.global_position = player.global_position + Vector3(4, 0.3, 0)
		if frames == 6 and sc in ["side", "roof", "die"]:
			_toggle_car()
		if frames == 50 and sc in ["side", "roof"]:
			var b := Basis(Vector3(0, 0, 1), -PI * 0.5 if sc == "side" else PI)
			my_car.global_transform = Transform3D(b, my_car.global_position + Vector3(0, 1.2, 0))
			my_car.linear_velocity = Vector3.ZERO
			my_car.angular_velocity = Vector3.ZERO
			_on_flipped(my_car)
		if sc == "place":
			if frames == 8:
				print("L45 place start pp=", player.global_position, " r=", director.spawn("bld", "hut", "Casinha"))
			if frames > 10 and frames < 70:
				director.jv = Vector2(0.6, -1.0).limit_length(1.0)
			if frames == 70:
				director.jv = Vector2.ZERO
				print("L45 place mpos=", director._mpos, " dist=", snappedf(director._mpos.distance_to(player.global_position), 0.1), " hud=", hud.visible, " placing=", director.placing)
			if frames == 74:
				var n0: int = director.spawned.size()
				director.confirm_place()
				print("L45 place done spawned=", director.spawned.size() - n0, " placing=", director.placing, " hud=", hud.visible, " pp=", player.global_position)
			if frames == 80:
				director.spawn("ene", "gang_g", "Gangue Verde")
			if frames == 120:
				director.cancel_place()
				print("L45 place cancel placing=", director.placing, " hud=", hud.visible, " block=", hud.input_block)
		if sc == "god":
			if frames == 6:
				god = true
			if frames >= 20 and frames % 30 == 0 and frames < 200:
				explode_at(player.global_position + Vector3(1.5, 0.3, 0), 8.0, 400.0)
			if frames % 15 == 0:
				print("L45 god ", frames, " hp=", hp, " dead=", combat.dead, " down=", snappedf(combat.down_t, 0.1))
		if frames == 50 and sc == "die":
			combat.kill_now()
		if frames == 6 and sc == "cop":
			wanted = 2
			police._spawn_unit("moto", 1, player.global_position)
			police._spawn_unit("car", 1, player.global_position)
		if frames == 30 and sc == "cop":
			for u in police.units.duplicate():
				var hit: bool = police.shoot_driver(u.car, 60.0)
				print("L45 shot kind=", u.kind, " handled=", hit)
		# Lote 46: dupla na viatura (motorista + carona visíveis) e tiro que atravessa a lataria
		if sc == "pcar":
			if frames == 6:
				wanted = 1
				police.knows = true
				police._spawn_unit("car", 1, player.global_position)
			if frames == 10 and police.units.size() > 0:
				var c = police.units[0].car
				var f: Vector3 = -cam.global_transform.basis.z
				f.y = 0
				f = f.normalized()
				c.global_transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.z) + PI * float(OS.get_environment("PCROT") if OS.get_environment("PCROT") != "" else "0.5")), player.global_position + f * float(OS.get_environment("PCD") if OS.get_environment("PCD") != "" else "26") + Vector3(0, 0.6, 0))
				c.linear_velocity = Vector3.ZERO
				c.freeze = true
				print("L46 pcar drv=", c.has_meta("drv_node"), " pas=", c.has_meta("pas_node"), " crew=", police.units[0].crew)
				print("L46 seats drv=", c.get_meta("drv_node").position, " pas=", c.get_meta("pas_node").position, " seat=", c.seat)
			if frames == 40 and police.units.size() > 0:
				var c = police.units[0].car
				print("L46 car ", c.global_position, " frz=", c.freeze, " out=", police.units[0].out)
				for key in ["pas_node", "drv_node"]:
					if not c.has_meta(key):
						continue
					var tgt: Vector3 = c.get_meta(key).global_transform * Vector3(0, 0.9, 0)
					var from: Vector3 = player.global_position + Vector3(0, 1.4, 0)
					if OS.get_environment("PCFRONT") == "1":
						from = c.global_position + c.global_transform.basis.z * float(OS.get_environment("PCZ") if OS.get_environment("PCZ") != "" else "9") + Vector3(0, 1.0, 0)
					print("L46 dist ", key, " ", snappedf(from.distance_to(tgt), 0.01))
					var dir: Vector3 = (tgt - from).normalized()
					var h: Dictionary = combat._ray_hit(from, dir, 80.0)
					var vh: Dictionary = combat._vehicle_parts(from, dir, from.distance_to(h.pos) + 0.3, h.get("car"))
					print("L46 shot ", key, " ray_car=", h.get("car") == c, " part=", vh.get("kind", "-"), " hd=", snappedf(from.distance_to(h.pos), 0.01), " col=", h.get("col"), " who=", h.get("who"))
					if not vh.is_empty():
						combat._hit_vehicle_part(vh, 30.0)
			if frames > 10 and frames < 80 and police.units.size() > 0:
				police.units[0].car.freeze = true
			if frames == 70:
				print("L46 after units=", police.units.size(), " crew=", police.units[0].crew if police.units.size() > 0 else -1, " cops=", police.cops.size(), " wanted=", wanted, " kills=", cop_kills)
		if sc == "mall":
			var js: Dictionary = city.mall.jewel
			var cpj: Vector3 = js.counter + (js.counter - js.clerk).normalized() * 1.3
			if frames == 6:
				combat.owned["pistol"] = true
				combat.weapon = "pistol"
				player.global_position = cpj + Vector3(0, 0.3, 0)
			if frames == 12:
				print("L46 mall act=", shop_action, " near=", shop_near, " lbl=", hud.shop_label)
				if shop_action == "jewel_rob":
					_shop_action()
			if frames == 14:
				print("L46 mall rob=", not mall.rob.is_empty(), " wanted=", wanted, " heat=", heat, " money=", money)
			if frames >= 16 and frames < 16 + mall.VITRINES.size() * 3 and (frames - 16) % 3 == 0:
				var vi: int = (frames - 16) / 3
				player.global_position = mall.vits[vi].pos + Vector3(0, 0.3, 1.0)
			if frames >= 17 and frames < 17 + mall.VITRINES.size() * 3 and (frames - 17) % 3 == 0:
				print("L46 mall grab act=", shop_action, " money=", money)
				if shop_action == "jewel_grab":
					_shop_action()
			if frames == 40:
				print("L46 mall done money=", money, " wanted=", wanted, " left=", mall.vits.filter(func(x): return not x.taken).size())
				var sh: Dictionary = shop_of("mall_clothes")
				player.global_position = sh.counter + (sh.counter - sh.clerk).normalized() * 1.3 + Vector3(0, 0.3, 0)
			if frames == 44:
				print("L46 mall clothes act=", shop_action, " near=", shop_near)
				var sf: Dictionary = shop_of("mall_food")
				player.global_position = sf.counter + (sf.counter - sf.clerk).normalized() * 1.3 + Vector3(0, 0.3, 0)
			if frames == 48:
				print("L46 mall food act=", shop_action, " near=", shop_near)
				wanted = 0
				player.global_position = mall.ELEV + Vector3(0, 0.5, 0)
			if frames == 52:
				print("L46 mall elev act=", shop_action)
				if shop_action in PLACE_ACTS:
					_shop_action()
			if frames == 120 or frames == 200:
				print("L46 mall elev ", frames, " player_y=", snappedf(player.global_position.y, 0.01), " act=", shop_action)
		if sc == "ign":
			if frames == 6:
				_raise_wanted(8)
				police.knows = true
				police._spawn_unit("car", 3, player.global_position + Vector3(20, 0, 0))
				ai_ignore = true
				_raise_wanted(8)
			if frames % 60 == 0:
				print("L46 ign ", frames, " wanted=", wanted, " hp=", hp, " cops=", police.cops.size())
		if frames == 6 and sc == "fly":
			flyover.spawn(true)
			flyover.spawn(false)
		if sc == "dirwant":
			if frames == 8:
				_raise_wanted(14)
			if frames == 260:
				print("L45 dw start=", director.start(), " wanted=", wanted, " pp=", player.global_position.snapped(Vector3.ONE * 0.1))
			if frames > 262 and frames < 360:
				director.jv = Vector2(0.0, -1.0)
			if frames == 360:
				director.jv = Vector2.ZERO
			if frames % 40 == 0:
				var hd := -1.0
				var hc := -1.0
				if police.heli and is_instance_valid(police.heli):
					hd = police.heli.global_position.distance_to(player.global_position)
					hc = police.heli.global_position.distance_to(cam.global_position)
				print("L45 dw ", frames, " wanted=", wanted, " pp=", player.global_position.snapped(Vector3.ONE * 0.1), " cam=", cam.global_position.snapped(Vector3.ONE), " heli_pl=", snappedf(hd, 0.1), " heli_cam=", snappedf(hc, 0.1), " hp=", hp, " dead=", combat.dead)
		if sc == "dir":
			if frames == 10:
				print("L45 dir start=", director.start())
			if frames > 12 and frames < 70:
				director.jv = Vector2(0.3, -1.0)
			if frames == 70:
				director.jv = Vector2.ZERO
				director._pitch = -0.5
			if frames == 75:
				for it in [["veh", "sport"], ["ene", "gang_g"], ["ene", "gang_p"], ["ani", "javali"], ["obj", "stack"], ["bld", "hut"], ["wpn", "all"]]:
					print("L45 spawn ", it, " -> ", director.spawn(it[0], it[1], str(it[1])))
					if director.placing:
						director.confirm_place()
			if frames % 20 == 0 and frames > 75:
				var info := []
				for n in director.spawned:
					if is_instance_valid(n) and n.has_meta("fac"):
						info.append([n.get_meta("fac"), int(n.hp), n.get("down"), (n.alt_target != null) if "alt_target" in n else (n.foe != null)])
				print("L45 dir ", frames, " cam=", cam.global_position.snapped(Vector3.ONE * 0.1), " hud=", hud.visible, " pl_vis=", player.visible, " hp=", hp, " ", info)
		if sc == "fly" and frames % 10 == 0 and flyover.craft and is_instance_valid(flyover.craft):
			print("L45 fly ", frames, " ", flyover.kind, " pos=", flyover.craft.global_position.snapped(Vector3.ONE * 0.1))
			cam_pitch = 0.6
		if sc == "die" and frames >= 50 and frames <= 60:
			print("L45 die ", frames, " dead=", combat.dead, " veh=", player.vehicle != null, " seated=", is_instance_valid(seated), " slump=", seated.slumped if is_instance_valid(seated) else "-", " body_vis=", player.visible)
		if frames % 10 == 0 and frames > 40:
			var up: Vector3 = my_car.global_basis.y
			print("L45 ", frames, " anim=", vehanim.state, " veh=", player.vehicle != null, " seated=", is_instance_valid(seated), " slump=", seated.slumped if is_instance_valid(seated) else "-", " dead=", combat.dead, " up=", up.snapped(Vector3.ONE * 0.01), " pp=", player.global_position.snapped(Vector3.ONE * 0.1), " units=", police.units.size(), " drift=", traffic_sys.drifting.size() if "drifting" in traffic_sys else "-", " fly=", get_tree().get_nodes_in_group("tmp").filter(func(n): return n.get_parent() == flyover).size())
	if v == "exitcar":
		if frames == 4:
			player.global_position = my_car.door_world()
		if frames == 6:
			_toggle_car()
		if frames == 60:
			_toggle_car()
		if OS.get_environment("EXIT2") != "" and frames in [61, 62, 63, 64, 66, 70, 75, 80, 84]:
			_toggle_car()
		if frames % 10 == 0 and frames > 50:
			print("EXTB ", frames, " eng_vol=", snappedf(audio.eng_target_vol, 0.01), " in_car=", music._in_car, " station=", music.station, " seated=", seated != null)
			print("EXIT ", frames, " anim=", vehanim.state, " car_v=", snappedf(my_car.linear_velocity.length(), 0.01), " car_y=", snappedf(my_car.global_position.y, 0.01), " hp=", my_car.hp, " veh=", player.vehicle != null)
	if v == "bump":
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
			shot_ped = Ped.new()
			add_child(shot_ped)
			var pp: Vector3 = player.global_position + Vector3(0, 0, 4.0)
			shot_ped.setup([pp, pp + Vector3(0, 0, 0.1), pp, pp], 0, rng)
			shot_ped.speed = 0.0
			peds.append(shot_ped)
			cam_yaw = PI
		if frames > 6 and frames < 40:
			hud.joy = Vector2(0, -1)
			hud.sprint = true
		if frames == 40:
			hud.joy = Vector2.ZERO
		if frames % 10 == 0:
			print("BMP ", frames, " knocked=", snappedf(shot_ped.knocked, 0.1), " hp=", shot_ped.hp, " down=", shot_ped.down, " rag=", shot_ped.body.ragdolled if is_instance_valid(shot_ped.body) else "-")
	if v == "props":
		if frames == 4:
			var pr: Dictionary = city.props[0]
			for q in city.props:
				if q.type == "lamp":
					pr = q
					break
			set_meta("pr", pr)
			var c = _spawn_car(pr.pos + Vector3(0, 0.6, -30.0), 0.0, Color.RED, false, "sedan")
			c.linear_velocity = Vector3(0, 0, 14.0)
			set_meta("pc", c)
			player.global_position = pr.pos + Vector3(-8.0, 0, 5.0)
			cam_yaw = -PI * 0.5
		if frames % 10 == 0 and frames > 4:
			var c2 = get_meta("pc")
			c2.throttle = 1.0
			c2.steer_in = 0.0
			var fl0 = city._fallen[-1] if city._fallen.size() > 0 and is_instance_valid(city._fallen[-1]) else null
			print("PRP ", frames, " fallen=", (fl0.global_position.snapped(Vector3.ONE * 0.1) if fl0 else Vector3.ZERO), " up=", (snappedf(fl0.global_transform.basis.y.y, 0.01) if fl0 else 0.0), " pr=", get_meta("pr").pos, " lamp_alive=", get_meta("pr").alive, " car_v=", snappedf(c2.linear_velocity.length(), 0.1), " hp=", snappedf(c2.hp, 1), " z=", snappedf(c2.global_position.z, 0.1))
	if v == "motocrash":
		if frames == 4:
			var mo = null
			for c in cars:
				if c.kind == "moto" and not traffic_sys.is_agent(c):
					mo = c
					break
			player.global_position = mo.door_world()
			set_meta("moto", mo)
		if frames == 6:
			_toggle_car()
		if player.vehicle and frames > 70:
			player.vehicle.throttle = 1.0
			player.vehicle.steer_in = -1.0 if frames > 120 else 0.0
		if frames % 15 == 0:
			var mo2 = get_meta("moto")
			print("MCR ", frames, " veh=", player.vehicle.kind if player.vehicle else "-", " anim=", vehanim.state, " hp=", snappedf(hp, 1), " down=", snappedf(combat.down_t, 0.1), " v=", snappedf(mo2.speed_kmh(), 1), " pos=", mo2.global_position.snapped(Vector3.ONE), " thr=", mo2.throttle)

## Modo de captura para testes automáticos: --shot=arquivo.png --view=nome
func _shot_tick() -> void:
	if OS.get_environment("HUDAB") != "" and frames > 120:
		# A/B do custo de desenho do HUD: 0 tudo, 1 sem minimapa, 2 sem botões, 3 sem HUD
		var ph: int = ((frames - 120) / 150) % 4
		var us := Time.get_ticks_usec()
		if has_meta("hab_us"):
			set_meta("hab_acc", get_meta("hab_acc", 0.0) + (us - int(get_meta("hab_us"))) / 1000.0)
			set_meta("hab_n", get_meta("hab_n", 0) + 1)
		set_meta("hab_us", us)
		if (frames - 120) % 150 == 0:
			if get_meta("hab_n", 0) > 0:
				print("HAB ph=", get_meta("hab_ph", -1), " ms=", snappedf(get_meta("hab_acc") / get_meta("hab_n"), 0.01))
			set_meta("hab_acc", 0.0)
			set_meta("hab_n", 0)
			set_meta("hab_ph", ph)
			hud.visible = ph != 3
			hud.mm_group.visible = ph != 1
			hud.root.visible = ph != 2
	# teste da pausa (Lote 39): PAUSE=quadro abre a pausa; MGTEST=gym|bb liga um minijogo
	if OS.get_environment("PAUSE") != "" and frames == int(OS.get_environment("PAUSE")):
		ui.show_pause()
	if OS.get_environment("MGTEST") == "bb" and frames == 6:
		player.global_position = city.sports.spot + Vector3(0, 0.3, 0)
		places._start_bb()
	if OS.get_environment("ARROWS") == "0" and frames == 2:
		hud.arrows = false
	if frames == 5:
		match shot_view:
			"drive":
				_toggle_car()
	if shot_view == "combat":
		if frames == 4:
			player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
			shot_ped = Ped.new()
			add_child(shot_ped)
			var pp: Vector3 = player.global_position + Vector3(0, 0, 6.0)
			shot_ped.setup([pp, pp + Vector3(0, 0, 0.1), pp, pp], 0, rng)
			shot_ped.died.connect(_on_ped_died)
			peds.append(shot_ped)
			cam_yaw = -PI
			cam_pitch = -0.2
		if frames > 8 and frames < 40:
			combat.fire_held = true
		if frames % 60 == 0:
			print("CMB ", frames, " pedDown=", (shot_ped.down if is_instance_valid(shot_ped) else "removido"), " wanted=", wanted, " hp=", snappedf(hp, 1), " cops=", combat.cops.size(), " dead=", combat.dead, " money=", money, " cash=", combat.cash.size(), " pos=", player.global_position.snapped(Vector3.ONE), " pol=", police_car != null)
		if frames == 70:
			# vai até a nota de dinheiro
			if combat.cash.size() > 0:
				player.global_position = combat.cash[0].n.global_position
	if shot_view == "rag" and frames == 4:
		player.global_position = my_car.global_position + Vector3(-5.0, 0, 12.0)
		shot_ped = Ped.new()
		add_child(shot_ped)
		var pp: Vector3 = player.global_position + Vector3(0, 0, 5.5)
		shot_ped.setup([pp, pp + Vector3(0, 0, 0.1), pp, pp], 0, rng)
		peds.append(shot_ped)
		cam_yaw = -PI
		cam_pitch = -0.22
	if shot_view == "rag" and frames == 12:
		shot_ped.hit(my_car, Vector3(7, 0, 4), gore)
		audio.play("scream", shot_ped.global_position)
	if shot_view == "police" and frames == 6:
		_raise_wanted(2)
		set_meta("pd0", 0.0)
	if shot_view == "police" and frames == 20 and police_car:
		set_meta("pd0", police_car.global_position.distance_to(player.global_position))
	if shot_view == "walk" and frames > 5:
		hud.joy = Vector2(0, -1)
		if frames == 6:
			set_meta("p0", player.global_position)
			set_meta("c0", cam.global_position)
	if shot_view == "drive" and frames > 5 and player.vehicle:
		player.vehicle.throttle = 0.5 if frames < 120 else 0.15
		player.vehicle.steer_in = 0.0 if frames < 150 else 0.6
		if frames % 15 == 0: print("DRV ", frames, " yaw=", snappedf(my_car.rotation.y, 0.01), " pos=", my_car.global_position.snapped(Vector3.ONE*0.1), " v=", snappedf(my_car.forward_speed(), 0.1), " steer=", snappedf(my_car.steering, 0.01))
	if frames == 4:
		match shot_view:
			"street":
				cam_yaw = PI * 0.75
			"car":
				player.global_position = my_car.global_position + Vector3(-3.5, 0, -2.5)
			"aerial":
				cam_pitch = -0.6
			"drive":
				player.global_position = my_car.global_position + Vector3(2.0, 0, 0)
			"cars", "cars2":
				var base: Vector3 = my_car.global_position + Vector3(0, 0, 14)
				var ks := ["sedan", "hatch", "suv", "pickup", "sport", "police"]
				var cols := [Color(0.6, 0.05, 0.05), Color(0.9, 0.9, 0.9), Color(0.1, 0.25, 0.15), Color(0.2, 0.22, 0.25), Color(0.95, 0.6, 0.05), Color.WHITE]
				for q in ks.size():
					var cc = _spawn_car(base + Vector3(0, 0.6, q * 6.5), PI * 0.5, cols[q], ks[q] == "police", ks[q])
				player.global_position = base + Vector3(-9.0, 0, 14)
				cam_yaw = -PI * 0.5 if shot_view == "cars" else -PI * 0.25
				cam_pitch = -0.15
	if shot_view == "shop" and OS.get_environment("GKEEP") != "":
		if frames == 40:
			ui._gun_lsc.scroll_vertical = 150
			ui._gun_rsc.scroll_vertical = 220
			print("GKP before l=", ui._gun_lsc.scroll_vertical, " r=", ui._gun_rsc.scroll_vertical)
		if frames == 44:
			ui.show_guns(ui._gun_sel)
		if frames == 52:
			print("GKP after l=", ui._gun_lsc.scroll_vertical, " r=", ui._gun_rsc.scroll_vertical)
	if frames == 30 and shot_view == "settings":
		ui.show_settings(ui.show_main_menu)
	if frames == 30 and shot_view in ["shop", "cars_shop"]:
		money = 2500
		ui.show_shop("guns" if shot_view == "shop" else "cars")
		if OS.get_environment("GCUST") != "" and shot_view == "shop":
			# personalização: fuzil com pintura tigre, mira, silenciador e pente estendido
			combat.owned["rifle"] = true
			combat.ammo["rifle"] = 90
			combat.wmods["rifle"] = {"skin": int(OS.get_environment("GCUST")), "scope": true, "sil": true, "mag": true}
			ui._gun_custom = true
			ui.show_guns("rifle")
			print("GCU mag=", combat.mag_of("rifle"), " sil=", combat.wm("rifle"))
		if OS.get_environment("GVAR") != "" and shot_view == "shop":
			combat.owned["pistol"] = true
			combat.ammo["pistol"] = 60
			combat.vown["pistol"] = ["rev"]
			combat.set_variant("pistol", OS.get_environment("GVAR"))
			ui.show_guns("pistol")
			if OS.get_environment("GSCROLL") != "":
				for sc0 in ui._scrolls:
					if is_instance_valid(sc0):
						sc0.scroll_vertical = 999
	if shot_view == "buy":
		if frames == 10:
			new_game()
			money = 20000
			ui._buy_gun(ui.GUNS[0])
			ui._buy_gun(ui.GUNS[6])
			ui.car_color = 0
			ui._buy_car(ui.CARS[2])
			print("BUY money=", money, " owned=", combat.owned, " ammo=", combat.ammo, " armor=", armor, " cars=", owned_cars, " nodes=", _owned_nodes().size())
			combat._on_cop_shot(20.0, player.global_position)
			print("HIT hp=", hp, " armor=", armor)
		if frames == 20:
			new_game()
			print("NEW outfit=", player.outfit, " tod=", tod, " money=", money, " owned=", combat.owned, " nodes=", _owned_nodes().size())
			ui.save_game()
		if frames == 21:
			ui._clothes_begin()
			ui._set_outfit("hat", 2)
			ui._set_outfit("shirt", "a3141a")
			print("CLOTH cost=", ui._outfit_cost())
			ui._clothes_buy()
			ui._clothes_exit()
			tod = 21.25
			ui.save_game()
			print("CLOTH money=", money, " outfit=", player.outfit)
		if frames == 22:
			money = 20000
			ui._buy_car(ui.CARS[0])
			player.outfit = player.OUTFIT0.duplicate()
			tod = 3.0
			load_game()
			print("LOAD outfit=", player.outfit, " tod=", snappedf(tod, 0.01), " money=", money, " owned=", combat.owned, " weapon=", combat.weapon, " cars=", owned_cars.size(), " nodes=", _owned_nodes().size())
	if shot_view in ["night", "dusk", "nightcar"] and frames == 3:
		tod = {"night": 22.5, "dusk": 17.6, "nightcar": 23.0}[shot_view]
		daynight.set_process(false)
		daynight.apply(0.0, true)
	if shot_view == "nightcar" and frames == 4:
		player.global_position = my_car.global_position + Vector3(2.0, 0, 0)
	if shot_view == "nightcar" and frames == 5:
		_toggle_car()
		daynight.apply(0.0, true)
		cam_yaw = 0.3
		cam_idle = 999.0
	if shot_view == "night" and frames == 4:
		cam_yaw = PI * 0.75
		cam_pitch = -0.12
	if shot_view == "clothes" and frames == 20:
		player.global_position = city.shops[2].pos + Vector3(0, 0, -1.0)
	if shot_view == "clothes" and frames == 30:
		money = 900
		ui.show_shop("clothes")
		ui._set_outfit("jacket", "5a3a22")
		ui._set_outfit("hat", 1)
		ui._set_outfit("glasses", true)
	_test_views()
	if shot_view == "warm" and frames % 5 == 0 and frames < 40:
		print("WARM ", frames, " w=", daynight._warm, " omni=", daynight.lamp_lights.filter(func(l): return l.visible).size(), " spot=", daynight.car_lights.filter(func(c): return c.l.visible).size())
	if shot_view == "bus" and frames == 4 or shot_view == "bus" and frames == shot_at - 2:
		var b = traffic_sys.agents.filter(func(a): return a.car.kind == "bus")[0].car
		var bx: Vector3 = b.global_transform.basis.x
		var bz: Vector3 = b.global_transform.basis.z
		player.global_position = b.global_position + bx * 6.5 + bz * 7.0
		var away: Vector3 = (bx * 1.0 + bz * 0.25).normalized()
		cam_yaw = atan2(away.x, away.z)
		cam_pitch = -0.12
	if shot_view == "bus" and frames % 30 == 0:
		for a in traffic_sys.agents:
			if a.car.kind == "bus":
				print("  BA n=", a.n, " d=", a.d, " st=", a.st, " thr=", a.car.throttle, " brk=", a.car.brake_in, " stop_t=", a.stop_t, " lim=", traffic_sys._ahead_limit(a.car, a.car.global_position), " back=", a.back, " blk=", (str(traffic_sys.last_block.kind) + str(traffic_sys.last_block.global_position.snapped(Vector3.ONE)) + " agent=" + str(traffic_sys.is_agent(traffic_sys.last_block))) if traffic_sys.last_block else "-")
		print("BUS ", frames, " ", traffic_sys.agents.filter(func(a): return a.car.kind == "bus").map(func(x): return [x.n, snappedf(x.stop_t, 0.1), x.car.global_position.snapped(Vector3.ONE), snappedf(x.car.speed_kmh(), 1)]))
	if shot_view in ["moto", "motoride"] and frames == 4:
		var mo = cars.filter(func(c): return c.kind == "moto" and not traffic_sys.is_agent(c))[0]
		player.global_position = mo.global_position + Vector3(-1.2, 0, 0)
		cam_yaw = -PI * 0.5 - 0.6
		cam_pitch = -0.15
	if shot_view == "motoride" and frames == 6:
		_toggle_car()
		print("RIDE veh=", player.vehicle.kind if player.vehicle else "none")
	if shot_view == "motoride" and frames > 8 and player.vehicle:
		player.vehicle.throttle = 0.7
		player.vehicle.steer_in = 0.0 if frames < 100 else 0.7
		if frames % 20 == 0 or (frames > 100 and frames < 130): print("MOTO ", frames, " down=", player.vehicle.down, " roll=", snappedf(player.vehicle.global_transform.basis.x.y, 0.02), " v=", snappedf(player.vehicle.speed_kmh(), 1), " up=", snappedf(player.vehicle.global_transform.basis.y.y, 0.01), " pos=", player.vehicle.global_position.snapped(Vector3.ONE))
	if shot_view == "motoride" and frames > 8 and frames % 20 == 0:
		print("MOTO2 ", frames, " veh=", player.vehicle != null, " rag=", player.body.ragdolled if player.body else false)
		if player.vehicle:
			var vv = player.vehicle
			print("MOTO3 frz=", vv.freeze, " slp=", vv.sleeping, " ci=", vv.custom_integrator, " ef=", snappedf(vv.engine_force, 1), " brk=", snappedf(vv.brake, 1), " thr=", vv.throttle, " bin=", vv.brake_in, " hold=", vv.get("hold"), " pm=", vv.process_mode, " contacts=", vv.wheels.map(func(w): return w.is_in_contact()), " lv=", vv.linear_velocity.snapped(Vector3.ONE*0.01), " gp=", vv.global_position, " m=", vv.mass, " gs=", vv.gravity_scale, " lk=", [vv.axis_lock_linear_x, vv.axis_lock_linear_y, vv.axis_lock_linear_z], " tr=", vv.wheels.map(func(w): return [w.use_as_traction, w.wheel_friction_slip, w.engine_force, w.brake, snappedf(w.get_rpm(), 1)]), " st=", PhysicsServer3D.body_get_mode(vv.get_rid()), " pe=", vv.get_parent().name, " dm=", vv.disable_mode, " cnt=", vv.get_colliding_bodies().map(func(b): return b.name))
	if shot_view == "chute":
		if frames == 5:
			has_chute = true
			player.global_position = road_snap(Vector3(20, 0, 20)) + Vector3(0, 120, 0)
			player.velocity = Vector3.ZERO
			cam_yaw = PI
			cam_pitch = 0.3
		if frames == 14:
			print("CHT action=", shop_action, " h=", snappedf(height_above_ground(), 0.1), " rag=", player.body.ragdolled)
			_shop_action()
			print("CHT has_chute_after=", has_chute, " action_now=", shop_action)
		var chm := OS.get_environment("CHMODE")
		if frames > 14 and frames < 900:
			var mi: Vector2 = Vector2.ZERO if chm == "flare" else (Vector2(0.6, 0.3) if chm == "turn" else Vector2(0, 1))
			hud.joy = Vector2(mi.x, -mi.y)
			hud.sprint = chm == "dive"
		if frames == int(OS.get_environment("CUT")):
			print("CHT cut action=", shop_action)
			_shop_action()
		if frames == int(OS.get_environment("CSHOOT")):
			combat.owned["pistol"] = true
			combat.ammo["pistol"] = 30
			combat.weapon = "pistol"
			combat._equip()
			combat.shoot()
			print("CHT shooting=", player.chute_shooting, " pose=", player.body.arm_pose)
		if frames % 30 == 0:
			print("CHT ", frames, " y=", snappedf(player.global_position.y, 0.1), " vy=", snappedf(player.velocity.y, 0.1), " chute=", player.chute, " rag=", player.body.ragdolled, " hp=", snappedf(hp, 1), " floor=", player.is_on_floor())
	if shot_view == "base" and frames % 60 == 0 and armybase:
		print("ABS ", frames, " state=", armybase.state, " soldiers=", armybase.soldiers.size(), " alive=", armybase.soldiers.filter(func(x): return is_instance_valid(x) and not x.down).size(), " wanted=", wanted, " mil=", cars.filter(func(c): return is_instance_valid(c) and c.has_meta("military")).size())
		if frames == 120:
			player.global_position = world2.base_gate + Vector3(0, 0, 14)
		if frames == 360:
			var mc = cars.filter(func(c): return is_instance_valid(c) and c.has_meta("military") and c is VehicleBody3D)
			if mc.size() > 0:
				player.global_position = mc[0].global_position + Vector3(2.5, 0, 0)
				_steal(mc[0])
	if shot_view == "shopsign" and frames == 4:
		var sh: Dictionary = city.shops[0]
		player.global_position = sh.pos + Vector3(-3, 0, -6)
		cam_yaw = PI + 0.4
		cam_pitch = -0.1
	if frames == shot_at:
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot)
		var info := {"draws": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "prims": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), "fps": fps_show, "car_z": my_car.global_position.z, "car_x": my_car.global_position.x, "car_speed": my_car.linear_velocity.length(), "yaw": my_car.rotation.y, "up": my_car.global_transform.basis.y.y, "wanted": wanted, "police_d0": get_meta("pd0", -1.0), "pol": ([police_car.global_position, police_car.linear_velocity.length(), police_car.throttle] if police_car else []), "police_d": (police_car.global_position.distance_to(player.global_position) if police_car else -1.0), "walk": (player.global_position - get_meta("p0", player.global_position)), "camdir": (get_meta("p0", player.global_position) - get_meta("c0", cam.global_position))}
		print("SHOT ", JSON.stringify(info))
		get_tree().quit()


## caminho pelas ruas da grade (para o rastro do minimapa): perna até a rua mais próxima,
## segue pelas ruas (no máximo 2 curvas) e sai na rua mais próxima do destino
## ponto no meio da rua mais próxima (dentro da grade) — onde carros chamados pelo celular nascem
func road_snap(p: Vector3) -> Vector3:
	# rua mais próxima de QUALQUER rua (grade, distritos, pontes, vila); antes só a grade da cidade
	# = na ilha/vila a polícia ia até a borda da cidade e ficava rodando lá
	if _rg_pts.is_empty():
		_rg_build()
	var at := _rg_attach(Vector2(p.x, p.z), p.y)
	if at[0] >= 0:
		var ap: Vector2 = at[2]
		return Vector3(ap.x, city.road_y(Vector3(ap.x, 0, ap.y)) if _rg_segs[at[0]][3] else 0.0, ap.y)
	var ext: float = city.N * city.CELL * 0.5 - 8.0
	var q := Vector3(clampf(p.x, -ext, ext), 0, clampf(p.z, -ext, ext))
	var roads: Array = hud.map_roads
	var rx: float = roads[0]
	var rz: float = roads[0]
	for r in roads:
		if absf(r - q.x) < absf(rx - q.x):
			rx = r
		if absf(r - q.z) < absf(rz - q.z):
			rz = r
	return Vector3(rx, 0, q.z) if absf(q.x - rx) < absf(q.z - rz) else Vector3(q.x, 0, rz)

## GPS: grafo das ruas (grade + estradas dos distritos, pontes, viaduto) com caminho mínimo (Dijkstra).
## O rastro sai do jogador, entra na rua mais próxima, segue as ruas e só sai delas no fim
## (destino fora da rua = último trecho reto). Antes era um "L" pela grade que cortava quarteirões.
var _rg_pts: Array = []        # posições dos nós (Vector2)
var _rg_adj: Array = []        # [[vizinho, distância], ...]
var _rg_segs: Array = []       # [a, b, [[t, nó], ...] ordenado]
func _rg_node(p: Vector2, keys: Dictionary) -> int:
	var k := Vector2i(roundi(p.x * 0.5), roundi(p.y * 0.5))
	if keys.has(k):
		return keys[k]
	keys[k] = _rg_pts.size()
	_rg_pts.append(p)
	_rg_adj.append([])
	return _rg_pts.size() - 1

func _rg_link(i: int, j: int) -> void:
	if i == j:
		return
	var d: float = (_rg_pts[i] as Vector2).distance_to(_rg_pts[j])
	for e in _rg_adj[i]:
		if e[0] == j:
			return
	_rg_adj[i].append([j, d])
	_rg_adj[j].append([i, d])

func _rg_build() -> void:
	_rg_pts.clear()
	_rg_adj.clear()
	_rg_segs.clear()
	var ext: float = city.N * city.CELL * 0.5
	var segs := []
	var elev := []        # via elevada / túnel: só se liga às outras ruas nas pontas
	for r in hud.map_roads:
		segs.append([Vector2(r, -ext), Vector2(r, ext)])
		segs.append([Vector2(-ext, r), Vector2(ext, r)])
		elev.append(false)
		elev.append(false)
	for e in city.extra_roads:
		var ea: Vector3 = e[0]
		var eb: Vector3 = e[1]
		if Vector2(ea.x, ea.z).distance_to(Vector2(eb.x, eb.z)) > 2.0:
			segs.append([Vector2(ea.x, ea.z), Vector2(eb.x, eb.z)])
			elev.append(e.size() > 4 and e[4] == true)
	var ts := []
	for s0 in segs:
		ts.append([0.0, 1.0])
	var joins := []   # [seg, t, outro seg, t do outro]
	for i in segs.size():
		var a1: Vector2 = segs[i][0]
		var b1: Vector2 = segs[i][1]
		for j in range(i + 1, segs.size()):
			var a2: Vector2 = segs[j][0]
			var b2: Vector2 = segs[j][1]
			var ip = Geometry2D.segment_intersects_segment(a1, b1, a2, b2)
			if elev[i] or elev[j]:
				ip = null        # passa por cima/por baixo: não é cruzamento
			if ip != null:
				var t1: float = (ip - a1).length() / maxf(0.001, (b1 - a1).length())
				var t2: float = (ip - a2).length() / maxf(0.001, (b2 - a2).length())
				ts[i].append(t1)
				ts[j].append(t2)
				joins.append([i, t1, j, t2])
				continue
			# pontas que quase encostam (estrada que termina na beira de outra rua)
			for pair in [[i, j], [j, i]]:
				if elev[pair[0]]:
					continue          # ninguém entra na via elevada pelo meio (só pelas pontas dela)
				var sa: Vector2 = segs[pair[0]][0]
				var sb: Vector2 = segs[pair[0]][1]
				for te in [0.0, 1.0]:
					var ep: Vector2 = segs[pair[1]][0] if te == 0.0 else segs[pair[1]][1]
					var cp := Geometry2D.get_closest_point_to_segment(ep, sa, sb)
					if cp.distance_to(ep) < 12.0:
						var tc: float = (cp - sa).length() / maxf(0.001, (sb - sa).length())
						ts[pair[0]].append(tc)
						joins.append([pair[0], tc, pair[1], te])
	var keys := {}
	for i in segs.size():
		var a1: Vector2 = segs[i][0]
		var b1: Vector2 = segs[i][1]
		var lst: Array = ts[i]
		lst.sort()
		var nodes := []
		var last := -1
		for t in lst:
			var n := _rg_node(a1.lerp(b1, t), keys)
			if n == last:
				continue
			if last >= 0:
				_rg_link(last, n)
			nodes.append([t, n])
			last = n
		_rg_segs.append([a1, b1, nodes, elev[i]])
	for jn in joins:
		var p1: Vector2 = (segs[jn[0]][0] as Vector2).lerp(segs[jn[0]][1], jn[1])
		var p2: Vector2 = (segs[jn[2]][0] as Vector2).lerp(segs[jn[2]][1], jn[3])
		_rg_link(_rg_node(p1, keys), _rg_node(p2, keys))

## ponto da rua mais próximo: [segmento, t, ponto, distância]
## y = altura do ponto: via elevada/túnel só vale se o ponto estiver na altura dela (antes a ambulância
## que saía do hospital "grudava" no túnel que passa por baixo e ficava presa na superfície)
func _rg_attach(p: Vector2, y := 0.0) -> Array:
	var best := [-1, 0.0, p, 1e9]
	for i in _rg_segs.size():
		var sa: Vector2 = _rg_segs[i][0]
		var sb: Vector2 = _rg_segs[i][1]
		var cp := Geometry2D.get_closest_point_to_segment(p, sa, sb)
		if _rg_segs[i][3] and absf(city.road_y(Vector3(cp.x, 0, cp.y)) - y) > 3.0:
			continue
		var d := cp.distance_to(p)
		if d < best[3]:
			best = [i, (cp - sa).length() / maxf(0.001, (sb - sa).length()), cp, d]
	return best

## (Lote 57) trechos fechados (um carro da IA travou numa parede ali): o GPS evita por 90 s
var rg_blocks: Array = []      # [Vector2, expira_ms]
func rg_block(p: Vector3) -> void:
	var now := Time.get_ticks_msec()
	var q := Vector2(p.x, p.z)
	for bk in rg_blocks:
		if (bk[0] as Vector2).distance_to(q) < 8.0:
			bk[1] = now + 90000
			return
	rg_blocks.append([q, now + 90000])
	if rg_blocks.size() > 12:
		rg_blocks.pop_front()

func _rg_pen(u: Vector2, v: Vector2) -> float:
	for bk in rg_blocks:
		var cp := Geometry2D.get_closest_point_to_segment(bk[0], u, v)
		if cp.distance_to(bk[0]) < 11.0:
			return 2000.0
	return 0.0

func route_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not rg_blocks.is_empty():
		var now := Time.get_ticks_msec()
		rg_blocks = rg_blocks.filter(func(bk): return int(bk[1]) > now)
	var pen_on := not rg_blocks.is_empty()
	if _rg_pts.is_empty():
		_rg_build()
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var ta := _rg_attach(a2, a.y)
	var tb := _rg_attach(b2, b.y)
	out.append(a)
	if ta[0] < 0 or tb[0] < 0:
		out.append(b)
		return out
	var n := _rg_pts.size()
	var NA := n
	var NB := n + 1
	var pts: Array = _rg_pts.duplicate()
	pts.append(ta[2])
	pts.append(tb[2])
	var extra := {NA: [], NB: []}
	for pr in [[NA, ta], [NB, tb]]:
		var who: int = pr[0]
		var at: Array = pr[1]
		var nodes: Array = _rg_segs[at[0]][2]
		var lo := -1
		var hi := -1
		for nd in nodes:
			if nd[0] <= at[1]:
				lo = nd[1]
			elif hi < 0:
				hi = nd[1]
		for q in [lo, hi]:
			if q >= 0:
				var d: float = (pts[q] as Vector2).distance_to(at[2])
				extra[who].append([q, d])
				if not extra.has(q):
					extra[q] = []
				extra[q].append([who, d])
	if ta[0] == tb[0]:
		var dd: float = (ta[2] as Vector2).distance_to(tb[2])
		extra[NA].append([NB, dd])
		extra[NB].append([NA, dd])
	# Dijkstra (conjunto aberto pequeno)
	# fila de prioridade (heap binário) em vez de varrer o conjunto aberto a cada passo:
	# a polícia recalcula a rota de cada viatura a cada 1,5 s (custo caía no celular em perseguição)
	var dist := {NA: 0.0}
	var prev := {}
	var done := {}
	var hd: Array = [0.0]       # distâncias no heap
	var hn: Array = [NA]        # nós no heap
	while not hn.is_empty():
		var ud: float = hd[0]
		var u: int = hn[0]
		var ld: float = hd.pop_back()
		var ln: int = hn.pop_back()
		if not hn.is_empty():
			# desce o último elemento a partir da raiz
			var i := 0
			var nh := hn.size()
			while true:
				var l := i * 2 + 1
				if l >= nh:
					break
				var r := l + 1
				var m := l if (r >= nh or hd[l] <= hd[r]) else r
				if hd[m] >= ld:
					break
				hd[i] = hd[m]
				hn[i] = hn[m]
				i = m
			hd[i] = ld
			hn[i] = ln
		if done.has(u) or ud > float(dist.get(u, 1e18)):
			continue
		done[u] = true
		if u == NB:
			break
		var nb: Array = []
		if u < n:
			nb = _rg_adj[u]
		if extra.has(u):
			nb = nb + extra[u]
		for e in nb:
			var v: int = e[0]
			if done.has(v):
				continue
			var nd2: float = ud + float(e[1])
			if pen_on:
				nd2 += _rg_pen(pts[u], pts[v])
			if not dist.has(v) or nd2 < dist[v]:
				dist[v] = nd2
				prev[v] = u
				# sobe no heap
				var j := hd.size()
				hd.append(nd2)
				hn.append(v)
				while j > 0:
					var pj := (j - 1) / 2
					if hd[pj] <= nd2:
						break
					hd[j] = hd[pj]
					hn[j] = hn[pj]
					j = pj
				hd[j] = nd2
				hn[j] = v
	if not prev.has(NB) and NB != NA:
		out.append(b)
		return out
	var chain: Array = []
	var c := NB
	while c != NA:
		chain.push_front(c)
		c = prev[c]
	if float(ta[3]) > 1.0:
		out.append(Vector3(ta[2].x, 0, ta[2].y))
	for k in chain:
		var pp: Vector2 = pts[k]
		out.append(Vector3(pp.x, 0, pp.y))
	if float(tb[3]) > 1.0:
		out.append(b)
	return out

func _toggle_siren() -> void:
	var pv = player.vehicle
	if pv and has_siren(pv):
		pv.siren_on = not pv.siren_on
		pv.beacon = false
		audio.play("click", null, -4.0)

## farol do carro do jogador: o botão inverte o estado atual (automático = aceso à noite);
## meta "head" 1 = sempre aceso, 2 = sempre apagado
func _toggle_lights() -> void:
	var pv = player.vehicle
	if pv == null:
		return
	pv.set_meta("head", 2 if daynight.headlights_on(pv) else 1)
	daynight._assign()
	audio.play("click", null, -4.0)

## piso sob o jogador (som dos passos)
func _surface() -> String:
	var p: Vector3 = player.global_position
	if interior != "":
		return "road"
	if player.in_stream:
		return "water"
	if world2.is_water(p.x, p.z):
		return "water" if p.y < world2.WATER_Y - 0.1 else "wood"
	if p.y < world2.WATER_Y - 0.25 and world2.sea_dist(p.x, p.z) > -10.0:
		return "water"
	if p.x > world2.BEACH_X0:
		return "sand"
	var ext: float = city.N * city.CELL * 0.5 + 4.0
	if absf(p.x) < ext and absf(p.z) < ext:
		return "road"
	if p.x < world2.ISL_X0 + 30.0 and absf(p.z) < 14.0:
		return "road"       # pista do aeroporto
	if world2.sea_dist(p.x, p.z) > -26.0:
		return "road"       # costão de pedra
	return "grass"

# ---------------------------------------------------------------- população do mundo (recriada ao morrer)
var _pop_agents := 0
var _pop_peds := 30
var pop_level := 2
const POP_PEDS := [5, 15, 30, 46]     # pedestres andando pela cidade (muito baixo/baixo/médio/alto)
const POP_CARS := [4, 10, 20, 32]     # carros no trânsito
var _upkeep_t := 0.0

## carros estacionados, trânsito, ônibus, barcos, aviões, helicóptero, viaturas da delegacia e pedestres
func _spawn_population(first := true) -> void:
	# 1ª vez: mapa fixo; depois de morrer/ser preso: tudo sorteado de novo (carros, cores, posições)
	if first:
		rng.seed = 7
	else:
		rng.randomize()
	# carro do jogador na garagem da casa segura; motos na calçada em frente
	var sh: Dictionary = city.safehouse
	var spec := _my_car_spec()
	var old_car: bool = spec[0] != "safe"
	my_car = _spawn_car(spec[1][0], spec[1][1], Color(0.06, 0.2, 0.55), false, "hatch" if old_car else "sport")
	my_car.unlocked = true
	if old_car:
		_make_old_car(my_car)
	if not my_car_mods.is_empty():
		TUNING.apply(my_car, my_car_mods)
	var mcols := [Color(0.05, 0.05, 0.06), Color(0.95, 0.6, 0.05), Color(0.1, 0.3, 0.75)]
	var curb_z: float = city._center(2) - city.CELL * 0.5 + 5.9
	for k in 3:
		_spawn_car(Vector3(sh.door.x - 6.0 - k * 2.4, 0.6, curb_z), PI * 0.5, mcols[k], false, "moto")
	# carros estacionados SÓ junto ao meio-fio, no meio dos quarteirões (nunca em cruzamento/no meio da rua)
	var palette := [Color(0.55, 0.02, 0.03), Color(0.85, 0.85, 0.86), Color(0.05, 0.05, 0.06), Color(0.75, 0.45, 0.05), Color(0.2, 0.22, 0.25), Color(0.3, 0.4, 0.3)]
	# carros nas vagas ao lado das casas, obras e galpões
	for hs in city._house_spots:
		if rng.randf() < 0.16:
			var hc = _spawn_car(hs + Vector3(0, 0.1, 0), 0.0, palette[rng.randi() % palette.size()])
			hc.parked = true
	for k in 8:
		var road: float = (rng.randi_range(1, city.N - 1) - city.N * 0.5) * city.CELL       # rua interna da grade
		var mid: float = city._center(rng.randi_range(0, city.N - 1)) + rng.randf_range(-12.0, 12.0)
		var side: float = 1.0 if rng.randf() < 0.5 else -1.0
		var pos := Vector3(road + 5.9 * side, 0.6, mid) if k % 2 == 0 else Vector3(mid, 0.6, road + 5.9 * side)
		if pos.distance_to(spawn_point()) < 14.0 or pos.distance_to(player.global_position) < 18.0:
			continue
		var yaw: float = (0.0 if side > 0 else PI) if k % 2 == 0 else (PI * 0.5 if side > 0 else -PI * 0.5)
		var pc = _spawn_car(pos, yaw, palette[k % palette.size()])
		pc.parked = true
	_lprof("  pop: carros parados")
	await _pop_step()
	# pedestres
	# muito baixo: os poucos pedestres nascem perto do jogador
	var near_loops: Array = []
	if pop_level == 0:
		var pp0: Vector3 = player.global_position
		for i in city.walk_loops.size():
			if (city.walk_loops[i][0] as Vector3).distance_to(pp0) < 140.0:
				near_loops.append(i)
	var house_n: int = _pop_peds / 3
	for k in _pop_peds:
		var p := Ped.new()
		add_child(p)
		# um terço anda nas ruas de casas (norte e sul)
		var li0: int = rng.randi() % city.walk_loops.size()
		if not near_loops.is_empty():
			li0 = near_loops[rng.randi() % near_loops.size()]
		elif k >= _pop_peds - house_n and city.house_loops.size() > 0:
			li0 = city.house_loops[k % city.house_loops.size()]
		elif k < 4 and city.village_loops.size() > 0:
			li0 = city.village_loops[k % city.village_loops.size()]       # Vila do Farol
		var loopw: Array = city.walk_loops[li0]
		p.setup(loopw, rng.randi_range(0, 3), rng)
		p.position = loopw[p.idx].lerp(loopw[(p.idx + 1) % 4], rng.randf())
		peds.append(p)
	for p in peds:
		p.died.connect(_on_ped_died)
	_lprof("  pop: pedestres")
	await _pop_step()
	await _spawn_places()
	_lprof("  pop: lugares (hospital, festas, racha)")
	await _pop_step()
	if dogs == null:
		dogs = preload("res://scripts/dogs.gd").new()
		add_child(dogs)
		dogs.setup(self)
	if dogs:
		dogs.spawn(peds, city.walk_loops, 6, 7, 0 if first else randi())
	_lprof("  pop: cachorros")
	await _pop_step()
	_spawn_vehicles2()
	_lprof("  pop: veiculos/transito")
	await _pop_step()
	_spawn_bridge_traffic()

## carros que atravessam as pontes (vão e voltam pela rota, na mão direita)
const BRIDGE_ROUTES := [
	# ponte velha até a Vila do Farol e volta pelo anel de terra (laço: do último ponto volta ao índice 3)
	# (sentido anti-horário: a faixa da direita fica sempre do lado de dentro do anel, longe da beira da praia)
	[Vector3(130, 0, -400), Vector3(210, 0, -400), Vector3(210, 0, -560), Vector3(120, 0, -560), Vector3(120, 0, -640),
		Vector3(210, 0, -640), Vector3(280, 0, -640), Vector3(280, 0, -560), Vector3(210, 0, -560)],
	[Vector3(96, 0, 296), Vector3(96, 0, 286), Vector3(96, 0, -286), Vector3(96, 0, -324)],        # via expressa
	[Vector3(-128, 0, 296), Vector3(-128, 0, 292), Vector3(-128, 0, -296), Vector3(-128, 0, -324)]]    # túnel
var route_cars: Array = []
func _spawn_bridge_traffic() -> void:
	route_cars.clear()
	var cols := [Color(0.8, 0.8, 0.82), Color(0.1, 0.25, 0.6), Color(0.6, 0.05, 0.05), Color(0.15, 0.15, 0.16), Color(0.85, 0.7, 0.1)]
	var kinds := ["sedan", "hatch", "suv", "pickup", "van"]
	# vila: carros velhos rodando no laço (sempre no mesmo sentido; nunca param num canto)
	var vr: Array = BRIDGE_ROUTES[0]
	for k in 4:
		var i: int = 3 + k
		var a: Vector3 = vr[i - 1]
		var b: Vector3 = vr[i]
		var d: Vector3 = (b - a).normalized()
		var pos: Vector3 = a.lerp(b, 0.35) + Vector3(-d.z, 0, d.x) * 2.6
		pos.y = ground_at(pos, [], 14.0) + 0.8
		var c = _spawn_car(pos, atan2(d.x, d.z), VILLAGE.old_color(rng), false, ["hatch", "sedan", "pickup", "van"][k])
		VILLAGE.make_old(c, rng)
		traffic_sys._driver({"car": c})
		route_cars.append({"car": c, "rt": vr, "i": i, "dir": 1, "loop": 3})
	var spots: Array = VILLAGE.parked_spots()
	if city.village.has("police"):
		spots.append(city.village.police.cars[0] + ["rural"])
	if city.village.has("clinic"):
		spots.append(city.village.clinic.amb + ["medic"])
	for ps in spots:
		var pos2: Vector3 = ps[0]
		pos2.y = ground_at(pos2, [], 14.0) + 0.8
		var tag: String = ps[2] if ps.size() > 2 else ""
		var pc
		if tag == "rural":
			pc = _spawn_car(pos2, ps[1], Color(0.86, 0.86, 0.8), false, "pickup")     # viatura da vila
			pc.make_police()
			pc.set_meta("rural", true)
		elif tag == "medic":
			pc = _spawn_car(pos2, ps[1], Color(0.88, 0.86, 0.76), false, "van")       # ambulância da vila
			pc._light_bar()
			pc.set_meta("medic_v", true)
		else:
			pc = _spawn_car(pos2, ps[1], VILLAGE.old_color(rng), false, ["hatch", "sedan", "pickup", "van", "hatch"][rng.randi() % 5])
		VILLAGE.make_old(pc, rng)
		pc.parked = true
	for ri in range(1, BRIDGE_ROUTES.size()):
		var rt: Array = BRIDGE_ROUTES[ri]
		# via expressa e túnel: 6 carros espalhados pelo trecho longo, nos dois sentidos
		var long := ri > 0
		for k in (3 if ri == 0 else 6):
			var i: int = (2 if long else 1 + (k * 2) % (rt.size() - 1))
			var dirn: int = 1 if k % 2 == 0 else -1
			if long and dirn < 0:
				i = 2
			var a: Vector3 = rt[i - 1] if dirn > 0 else rt[i]
			var b: Vector3 = rt[i] if dirn > 0 else rt[i - 1]
			var d: Vector3 = (b - a).normalized()
			var pos: Vector3 = a.lerp(b, (0.1 + 0.8 * float(k) / 5.0) if long else 0.3) + Vector3(-d.z, 0, d.x) * 2.6
			pos.y = (city.road_y(pos) if long else ground_at(pos, [], 14.0)) + 0.8     # tabuleiro da via expressa / piso do túnel
			var c = _spawn_car(pos, atan2(d.x, d.z), cols[(ri * 3 + k) % cols.size()], false, kinds[(ri * 2 + k) % kinds.size()])
			traffic_sys._driver({"car": c})
			route_cars.append({"car": c, "rt": rt, "i": i if dirn > 0 else i - 1, "dir": dirn})

func _route_traffic_tick() -> void:
	var pp: Vector3 = player.global_position
	for rc in route_cars.duplicate():
		var c = rc.car
		if not is_instance_valid(c) or c.dead or c == player.vehicle or not c.has_meta("drv_node") or c.has_meta("tow_called"):
			route_cars.erase(rc)
			continue
		if c.global_position.distance_to(pp) > 260.0:
			c.throttle = 0.0
			continue
		var rt: Array = rc.rt
		var i: int = rc.i
		var prev: Vector3 = rt[clampi(i - rc.dir, 0, rt.size() - 1)]
		var d: Vector3 = (rt[i] - prev).normalized() if rt[i] != prev else c.global_transform.basis.z
		var tgt: Vector3 = rt[i] + Vector3(-d.z, 0, d.x) * 2.6
		if Vector2(c.global_position.x - tgt.x, c.global_position.z - tgt.z).length() < 7.0:
			var ni: int = i + rc.dir
			if rc.get("loop", -1) >= 0 and ni >= rt.size():
				rc.i = rc.loop
				continue
			if ni < 0 or ni >= rt.size():
				# fim da rota: fora da vista o carro reaparece no outro extremo, no mesmo sentido (o retorno
				# numa rua de 12 m travava nas calçadas/cercas); visto, espera parado no acostamento
				if police.hidden_from_player(c.global_position) or c.global_position.distance_to(pp) > 150.0:
					var st_i: int = 0 if rc.dir > 0 else rt.size() - 1
					var nx_i: int = st_i + rc.dir
					var dd: Vector3 = (rt[nx_i] - rt[st_i]).normalized()
					var sp: Vector3 = rt[st_i] + Vector3(-dd.z, 0, dd.x) * 2.6
					# vaga de chegada livre (até 3 posições ao longo da faixa)
					var busy := true
					var base_sp := sp
					var along := 0.0
					for kk in 3:
						along = 6.0 + kk * 14.0
						sp = base_sp + dd * along
						busy = false
						for o in route_cars:
							if is_instance_valid(o.car) and o.car != c and Vector2(o.car.global_position.x - sp.x, o.car.global_position.z - sp.z).length() < 10.0:
								busy = true
						if not busy:
							break
					if not busy and (police.hidden_from_player(sp) or sp.distance_to(pp) > 150.0):
						sp.y = maxf(city.road_y(sp), ground_at(sp, [c], 3.0)) + 0.8
						c.global_transform = Transform3D(Basis(Vector3.UP, atan2(dd.x, dd.z)), sp)
						c.linear_velocity = Vector3.ZERO
						c.angular_velocity = Vector3.ZERO
						rc.i = nx_i
						if along > rt[st_i].distance_to(rt[nx_i]) - 5.0:
							rc.i = clampi(nx_i + rc.dir, 0, rt.size() - 1)       # já passou do 1º ponto
						continue
				c.throttle = 0.0
				c.brake_in = 1.0
				continue
			rc.i = ni
			continue
		var ni2: int = clampi(i + rc.dir, 0, rt.size() - 1)
		if rc.get("loop", -1) >= 0 and i + rc.dir >= rt.size():
			ni2 = rc.loop
		# não bate no carro da frente (mesma rota) nem no jogador parado na pista
		var vmax := 13.0
		# curva fechada à frente: reduz (a van tombava virando a 50 km/h nas esquinas da vila)
		var dn: Vector3 = rt[ni2] - rt[i]
		if dn.length() > 0.1 and d.angle_to(dn.normalized()) > 0.7:
			var dw: float = Vector2(c.global_position.x - rt[i].x, c.global_position.z - rt[i].z).length()
			vmax = minf(vmax, 4.5 + maxf(0.0, dw - 6.0) * 0.4)
		# tombou: fora da vista, volta em pé na faixa
		if c.global_transform.basis.y.y < 0.45:
			rc["tip"] = rc.get("tip", 0.0) + 0.1
			if rc.tip > 3.0 and police.hidden_from_player(c.global_position):
				rc.tip = 0.0
				var up: Vector3 = Vector3(c.global_position.x, ground_at(c.global_position + Vector3(0, 3, 0), [c], 6.0) + 0.9, c.global_position.z)
				c.global_transform = Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)), up)
				c.linear_velocity = Vector3.ZERO
				c.angular_velocity = Vector3.ZERO
		else:
			rc["tip"] = 0.0
		var fwd: Vector3 = c.global_transform.basis.z
		for o in [player] + route_cars.map(func(x): return x.car):
			if o == c or not is_instance_valid(o):
				continue
			var rel: Vector3 = o.global_position - c.global_position
			var ah: float = rel.dot(fwd)
			if ah > 0.0 and ah < 14.0 and absf(rel.dot(Vector3(fwd.z, 0, -fwd.x))) < 2.2:
				vmax = minf(vmax, maxf(0.0, (ah - 6.0) * 1.2))
		missions.drive_to(c, tgt, rt[ni2], vmax)
		if vmax < 0.5:
			c.throttle = 0.0
			c.brake_in = 1.0

## pessoa parada (atendente/conversa/doente): Ped em modo "clerk" (olha para o jogador de perto)
func _static_ped(pos: Vector3, yaw: float, cols: Array, work := "") -> Ped:
	var q := Ped.new()
	add_child(q)
	q.setup([pos, pos + Vector3(0.01, 0, 0), pos, pos], 0, rng)
	for k in mini(cols.size(), 4):
		q._cols[k] = cols[k]
	if work != "":
		q.vex["work"] = work
		q.vex.erase("old")
		q.vex.erase("prop")
	q.body.queue_free()
	q._make_body()
	q.global_position = pos
	q.speed = 0.0
	q.mode = "clerk"
	q.body.rotation.y = yaw
	q.died.connect(_on_ped_died)
	peds.append(q)
	return q

var _extras: Array = []      # macas com feridos (Humanoid solto)
## alvos extras que levam tiro mas não são Ped/Cop (feridos nas macas, tripulantes da lancha da
## polícia): {"h": Humanoid, "cb": Callable(dir)} — combat._ray_hit testa o eixo do corpo
var shootables: Array = []
func add_shootable(h, cb: Callable) -> void:
	shootables = shootables.filter(func(x): return is_instance_valid(x.h))
	shootables.append({"h": h, "cb": cb})
## hospital (equipe, feridos nas macas, ambulâncias), ponto do racha (carros tunados, gente conversando)
## e os 2 gangsters da viela que passam serviços
func _spawn_places() -> void:
	for e in _extras:
		if is_instance_valid(e):
			e.queue_free()
	_extras = []
	var skin := [Color(0.78, 0.56, 0.38), Color(0.45, 0.3, 0.2), Color(0.92, 0.75, 0.6)]
	var hair := [Color(0.08, 0.06, 0.05), Color(0.35, 0.2, 0.1), Color(0.8, 0.7, 0.4)]
	var hs: Dictionary = city.hospital
	if not hs.is_empty():
		for k in hs.staff.size():
			var wc := Color(0.95, 0.96, 0.97) if k % 2 == 0 else Color(0.35, 0.65, 0.7)
			_static_ped(hs.staff[k], rng.randf() * TAU, [wc, wc, skin[k % 3], hair[k % 3]], "doctor" if k % 2 == 0 else "nurse")
		_static_ped(hs.reception, PI, [Color(0.35, 0.65, 0.7), Color(0.2, 0.25, 0.35), skin[1], hair[0]], "nurse")
		# feridos deitados nas macas (alguns com curativo vermelho)
		for k in hs.beds.size():
			if k % 3 == 2:
				continue
			var h := Humanoid.new()
			h.build(Color(0.7, 0.8, 0.95), Color(0.7, 0.8, 0.95), skin[k % 3], hair[(k + 1) % 3], {})
			add_child(h)
			h.add_to_group("tmp")
			# deitado de costas: pés no pé da maca, cabeça no travesseiro
			var byw: float = hs.get("bed_yaw", [])[k] if k < hs.get("bed_yaw", []).size() else 0.0
			h.global_position = hs.beds[k] + Vector3(0, 0.1, 0) + Basis(Vector3.UP, byw) * Vector3(0, 0, 0.88)
			h.rotation = Vector3(-PI * 0.5, byw, 0)
			h.set_far(40.0)
			if k % 2 == 0:
				var bd := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.36, 0.2, 0.12)
				bd.mesh = bm
				bd.material_override = M.plain(Color(0.95, 0.95, 0.95), 0.7)
				h.add_child(bd)
				bd.position = Vector3(0.0, 1.05 if k % 4 == 0 else 0.55, 0.12)
			_extras.append(h)
			add_shootable(h, func(dir: Vector3):
				# ferido baleado na maca: cai da maca, sangue e é crime (testemunhas na enfermaria)
				FX.blood_burst(self, h.global_position + Vector3(0, 0.6, 0), dir, 14)
				h.rag_alive = false
				h.ragdoll(dir * 2.5 + Vector3(0, 0.6, 0))
				_add_wanted(1))
		# helicóptero da polícia parado no heliponto da delegacia (é ele que decola com 4★; roubar = +2★)
		if not city.station.is_empty() and city.station.has("heli"):
			var ph = _spawn_arcade("heli", city.station.heli + Vector3(0, 0.6, 0), PI * 0.5, Color(0.1, 0.18, 0.45), true)
			if ph:
				ph.set_meta("station_heli", true)
		# helicóptero do hospital parado no heliponto
		var hh = _spawn_arcade("heli", hs.heli + Vector3(0, 0.6, 0), PI * 0.5, Color(0.95, 0.95, 0.96))
		if hh:
			hh.set_meta("medical", true)
			if hh.has_method("repaint"):
				pass
			var crs := MeshInstance3D.new()
			var cbm := BoxMesh.new()
			cbm.size = Vector3(0.05, 0.9, 0.9)
			crs.mesh = cbm
			crs.material_override = M.plain(Color(0.85, 0.08, 0.08), 0.6)
			var mr = hh.get("model_root")
			if mr:
				for sd in [-1.0, 1.0]:
					var c1: MeshInstance3D = crs.duplicate()
					mr.add_child(c1)
					c1.position = Vector3(sd * 1.05, 1.3, 0.3)
					var c2: MeshInstance3D = crs.duplicate()
					c2.mesh = BoxMesh.new()
					c2.mesh.size = Vector3(0.05, 0.3, 0.9)
					mr.add_child(c2)
					c2.position = Vector3(sd * 1.05, 1.3, 0.3)
					c2.rotation.x = PI * 0.5
		for a in hs.ambulances:
			var v = _spawn_car(a[0], a[1], Color(0.97, 0.97, 0.97), false, "van")
			v.parked = true
			v.set_meta("amb", true)
			v._light_bar()          # giroflex + sirene (o jogador liga ao dirigir)
	_lprof("  lugares: hospital")
	await _pop_step()
	# trabalhadores: operários/segurança na obra, seguranças na porta das lojas (sorteio próprio: o mapa não muda)
	var wr := RandomNumberGenerator.new()
	wr.seed = 913
	for ws in city.work_spots:
		var g := _static_ped(ws[0], ws[1], [Color.WHITE, Color.WHITE, skin[wr.randi() % 3], hair[wr.randi() % 3]], ws[2])
		g.set_meta("work", ws[2])
	# (seguranças na porta das lojas removidos a pedido do usuário; só a boate tem segurança)
	_lprof("  lugares: trabalhadores")
	await _pop_step()
	# racha: carros modificados e rodinhas de conversa
	var rl: Dictionary = city.race_lot
	if not rl.is_empty():
		var rk := ["sport", "super", "hatch", "sedan", "sport"]
		var rc := [Color(0.1, 0.9, 0.3), Color(0.95, 0.4, 0.05), Color(0.6, 0.1, 0.8), Color(0.05, 0.05, 0.06), Color(0.95, 0.95, 0.1)]
		for k in rl.cars.size():
			var c = _spawn_car(rl.cars[k][0], rl.cars[k][1], rc[k % rc.size()], false, rk[k % rk.size()])
			c.parked = true
			TUNING.apply(c, {"wheels": 1 + k % 5, "sticker": 1 + (k * 2) % 5, "spoiler": 1 + k % 3, "fbumper": 1 + k % 2, "rbumper": 1 + k % 2, "susp": 1 + k % 2, "tint": 2, "paint": rc[k % rc.size()].to_html()})
		var shirts := [Color(0.1, 0.1, 0.1), Color(0.85, 0.1, 0.1), Color(0.95, 0.95, 0.95), Color(0.1, 0.3, 0.7), Color(0.95, 0.6, 0.1)]
		for k in rl.people.size():
			_static_ped(rl.people[k][0], rl.people[k][1], [shirts[k % shirts.size()], Color(0.15, 0.17, 0.25), skin[k % 3], hair[k % 3]])
		_static_ped(rl.giver + Vector3(0, 0, 1.6), PI, [Color(0.05, 0.05, 0.05), Color(0.05, 0.05, 0.05), skin[0], hair[0]])
	_spawn_roof_party()
	_lprof("  lugares: racha/terraços")
	await _pop_step()
	# Shopping (Lote 46): carros no estacionamento e clientes parados (vitrines, mesas, 1º andar)
	var ml: Dictionary = city.mall
	if not ml.is_empty():
		var mk := ["sedan", "hatch", "suv", "sport", "pickup", "van", "super", "sedan"]
		for k in ml.cars.size():
			var sp: Array = ml.cars[k]
			var c = _spawn_car(sp[0], sp[1], Color.from_hsv(rng.randf(), rng.randf_range(0.0, 0.7), rng.randf_range(0.15, 0.95)), false, mk[rng.randi() % mk.size()])
			c.parked = true
		var mshirts := [Color(0.95, 0.95, 0.95), Color(0.1, 0.1, 0.12), Color(0.75, 0.15, 0.25), Color(0.2, 0.35, 0.7), Color(0.85, 0.75, 0.55)]
		for k in ml.people.size():
			var pr: Array = ml.people[k]
			var sq := _static_ped(pr[0] + Vector3(0, 0.05, 0), pr[1], [mshirts[k % mshirts.size()], Color(0.15, 0.15, 0.2), skin[k % 3], hair[k % 3]])
			sq.set_meta("shopper", Rect2(-57.0, -270.5, 22.0, 12.0))     # Lote 47: reage a briga/tiro
	_lprof("  lugares: shopping")
	await _pop_step()
	# viela das gangues: 2 gangsters passando serviço
	for g in city.gang_hq.keys():
		var hq: Dictionary = city.gang_hq[g]
		if not hq.has("alley_men"):
			continue
		var gc: Color = Color(0.1, 0.62, 0.22) if g == "g" else Color(0.95, 0.32, 0.68)
		for k in hq.alley_men.size():
			var q := _static_ped(hq.alley_men[k] + Vector3(0, 0.2, 0), hq.alley_yaw + PI * (0.6 if k == 0 else 1.4), [gc, Color(0.08, 0.08, 0.1), skin[(k + 1) % 3], hair[0]])
			q.set_meta("gang_giver", g)

## festa nos terraços (some com chuva/tempestade e volta quando para: `weather._party_tick`)
func _spawn_roof_party() -> void:
	var skin := [Color(0.78, 0.56, 0.38), Color(0.45, 0.3, 0.2), Color(0.92, 0.75, 0.6)]
	var hair := [Color(0.08, 0.06, 0.05), Color(0.35, 0.2, 0.1), Color(0.8, 0.7, 0.4)]
	# festas nos terraços
	var party_shirts := [Color(0.95, 0.3, 0.5), Color(0.2, 0.75, 0.9), Color(0.95, 0.85, 0.2), Color(0.95, 0.95, 0.95), Color(0.3, 0.85, 0.4), Color(0.9, 0.45, 0.1)]
	for rt in city.rooftops:
		for k in rt.people.size():
			var pr: Array = rt.people[k]
			var q := _static_ped(pr[0] + Vector3(0, 0.05, 0), pr[1], [party_shirts[(k + rt.people.size()) % party_shirts.size()], Color.from_hsv(rng.randf(), 0.5, 0.6), skin[k % 3], hair[k % 3]])
			q.beach = true
			q.body.queue_free()
			q._make_body()
			q.body.rotation.y = pr[1]
			q.start_party(rt.rect)
			q.set_meta("party", true)
			if k == rt.people.size() - 1:
				q.party_acts = ["talk"]          # o do churrasco fica na grelha
		# 2 nadando na piscina
		var ps: Vector2 = rt.pool_size
		for k in 2:
			var pc: Vector3 = rt.pool
			var sl := [pc + Vector3(-ps.x * 0.3, 0, -ps.y * 0.2 + k * ps.y * 0.4), pc + Vector3(ps.x * 0.3, 0, -ps.y * 0.2 + k * ps.y * 0.4)]
			var sw := Ped.new()
			add_child(sw)
			sw.setup(sl, k, rng)
			sw.beach = true
			sw._cols[1] = Color.from_hsv(rng.randf(), 0.65, 0.75)
			sw.body.queue_free()
			sw._make_body()
			sw.mode = "swim"
			sw.speed = rng.randf_range(0.5, 0.8)
			sw.swim_y = pc.y - 0.75
			sw.swim_area = Rect2(pc.x - ps.x * 0.5 + 0.5, pc.z - ps.y * 0.5 + 0.5, ps.x - 1.0, ps.y - 1.0)
			sw.position = Vector3(sl[k].x, sw.swim_y, sl[k].z)
			sw.died.connect(_on_ped_died)
			sw.set_meta("party", true)
			peds.append(sw)

## tira quem ainda está curtindo a festa (calmo, vivo); quem fugiu/morreu fica
func clear_roof_party() -> void:
	for p in peds.duplicate():
		if is_instance_valid(p) and p.has_meta("party") and not p.down and p.knocked <= 0.0 and p.flee <= 0.0 and p.hp > 0.0 and (p.mode == "party" or p.mode == "swim"):
			peds.erase(p)
			p.queue_free()

func _spawn_vehicles2() -> void:
	var road_x: float = city._center(2) - city.CELL * 0.5
	_spawn_car(Vector3(road_x + 5.9, 0.7, city._center(2) + 14.0), 0.0, Color.YELLOW, false, "taxi")
	_spawn_car(Vector3(city._center(1) - city.CELL * 0.5 - 5.9, 0.7, city._center(3)), PI, Color.YELLOW, false, "taxi")
	var palette := [Color(0.55, 0.02, 0.03), Color(0.85, 0.85, 0.86), Color(0.05, 0.05, 0.06), Color(0.75, 0.45, 0.05), Color(0.2, 0.22, 0.25), Color(0.1, 0.25, 0.55), Color(0.3, 0.4, 0.3)]
	var used := {str(Vector2i(1, 3)) + str(Vector2i(0, 1)): true, str(Vector2i(4, 2)) + str(Vector2i(0, -1)): true}
	var kinds := ["sedan", "hatch", "suv", "pickup", "sedan", "hatch", "taxi", "sport", "sedan", "suv", "moto", "moto", "moto", "hatch", "pickup", "taxi",
		"sedan", "suv", "hatch", "sport", "pickup", "moto", "taxi", "sedan", "van", "truck", "offroad", "super", "sportbike", "bike", "van", "truck"]
	# trânsito por qualidade (Baixo 18 · Médio 24 · Alto 30 carros)
	kinds.shuffle()
	kinds = kinds.slice(0, POP_CARS[pop_level])
	for k in kinds.size():
		var n := Vector2i(rng.randi_range(0, city.N), rng.randi_range(0, city.N))
		var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		var d: Vector2i = dirs[rng.randi() % 4]
		var tries := 0
		while (not traffic_sys._valid(n - d) or used.has(str(n) + str(d))) and tries < 40:
			n = Vector2i(rng.randi_range(0, city.N), rng.randi_range(0, city.N))
			d = dirs[rng.randi() % 4]
			tries += 1
		used[str(n) + str(d)] = true
		var c = _spawn_car(Vector3(0, 0.7, 0), 0.0, palette[k % palette.size()], false, kinds[k])
		traffic_sys.add_agent(c, n, d)
	for k in 2:
		var b = _spawn_car(Vector3(0, 0.9, 0), 0.0, [Color(0.1, 0.45, 0.2), Color(0.7, 0.12, 0.1)][k], false, "bus")
		traffic_sys.add_agent(b, Vector2i(1, 3) if k == 0 else Vector2i(4, 2), Vector2i(0, 1) if k == 0 else Vector2i(0, -1), true)
	var bcols := [Color(0.1, 0.3, 0.7), Color(0.75, 0.1, 0.1), Color(0.1, 0.5, 0.3)]
	for i in world2.boat_spots.size():
		var bs: Array = world2.boat_spots[i]
		_spawn_arcade("boat", bs[0], bs[1], bcols[i % 3])
	for i in world2.plane_spots.size():
		var ps: Array = world2.plane_spots[i]
		_spawn_arcade("plane", ps[0], ps[1], [Color(0.75, 0.1, 0.1), Color(0.1, 0.25, 0.6)][i % 2])
	for hs in world2.heli_spots:
		_spawn_arcade("heli", hs[0], hs[1], Color(0.85, 0.55, 0.05))
	# caça na cabeceira da pista e helicóptero de ataque no heliponto da base (roubar = 3 estrelas)
	var mj = _spawn_arcade("jet", Vector3(world2.AIR_X + 110.0, 0.0, 6.0), -PI * 0.5, Color(0.42, 0.45, 0.48))
	mj.set_meta("military", true)
	var ma = _spawn_arcade("attack", world2.base_heli + Vector3(0, 0.1, 0), 0.0, Color(0.3, 0.34, 0.24))
	ma.set_meta("military", true)
	# Lote 55: tanque estacionado na base (dirigível; roubar = 5 estrelas)
	if not world2.tank_parked.is_empty():
		var tk = _spawn_arcade("tank", world2.tank_parked[0], world2.tank_parked[1], Color(0.3, 0.34, 0.2))
		tk.set_meta("military", true)
		tk.parked = true
	# veículos do exército estacionados na base (roubar = 5 estrelas)
	for mv in world2.mil_vehicles:
		var mc = _spawn_car(mv[0], mv[1], Color(0.3, 0.33, 0.2), false, mv[2])
		mc.set_meta("military", true)
		mc.parked = true
		mc.unlocked = true
	# jet-ski no píer e embarcações com piloto dando a volta na ilha (dá para roubar)
	var js = world2.boat_spots[0]
	_spawn_arcade("jetski", js[0] + Vector3(0, 0, -11.0), js[1], Color(0.9, 0.85, 0.1))
	# barcos parados (ancorados) espalhados pelo mar todo
	var brng := RandomNumberGenerator.new()
	brng.seed = 515
	var bk := ["boat", "boat", "jetski", "boat", "ship", "boat", "jetski", "boat", "boat", "boat"]
	for i in bk.size():
		var bp := Vector3.ZERO
		for t in 30:
			var ang := brng.randf() * TAU
			var r := brng.randf_range(260.0, 1500.0)
			bp = Vector3(cos(ang) * r + 60.0, 0.4, sin(ang) * r)
			if world2.is_swim(bp.x, bp.z) and world2.sea_dist(bp.x, bp.z) > 80.0:
				break
		var ab = _spawn_arcade(bk[i], bp, brng.randf() * TAU, Color.from_hsv(brng.randf(), 0.6, 0.8) if bk[i] != "ship" else Color.WHITE)
		ab.set_meta("anchored", true)
	var specs := [["boat", 70.0, Color(0.8, 0.8, 0.82)], ["boat", 140.0, Color(0.1, 0.3, 0.6)], ["boat", 95.0, Color(0.7, 0.15, 0.1)], ["jetski", 45.0, Color(0.1, 0.7, 0.3)], ["jetski", 55.0, Color(0.9, 0.3, 0.6)], ["ship", 320.0, Color.WHITE],
		["boat", 420.0, Color(0.95, 0.95, 0.95)], ["boat", 650.0, Color(0.2, 0.2, 0.25)], ["ship", 900.0, Color(0.7, 0.2, 0.15)], ["boat", 260.0, Color(0.9, 0.6, 0.1)]]
	# rotas em volta de TODA a terra (ilha, península, base, ilha do sul, ilhotas) — antes cortavam
	# a base do exército e as ilhotas e os barcos ficavam presos lá dentro
	var lb: Rect2 = world2.land_rects()[0]
	for lr in world2.land_rects():
		lb = lb.merge(lr)
	for i in specs.size():
		var off: float = specs[i][1] + 40.0
		var x0: float = lb.position.x - off
		var x1: float = lb.end.x + off
		var z0: float = lb.position.y - off
		var z1: float = lb.end.y + off
		var path := [Vector3(x1, 0, z1), Vector3(x1, 0, z0), Vector3(x0, 0, z0), Vector3(x0, 0, z1)]
		if i % 2 == 1:
			path.reverse()
		var start: Vector3 = path[i % 4].lerp(path[(i + 1) % 4], 0.3 + 0.1 * i)
		var b = _spawn_arcade(specs[i][0], start + Vector3(0, 0.4, 0), 0.0, specs[i][2])
		b.ai_path = path
		b.ai_i = (i + 1) % 4
		var dh := Humanoid.new()
		dh.build(Color(0.9, 0.9, 0.88), Color(0.15, 0.2, 0.35), Color(0.78, 0.56, 0.38), Color(0.08, 0.06, 0.05))
		dh.sitting = true
		dh.scale = Vector3.ONE * 0.85
		dh.position = Vector3(b.seat.x, b.seat.y + 0.07 - 0.98 * 0.85, b.seat.z)
		b.model_root.add_child(dh)
		dh.animate(0, 0)
		dh.set_far(70.0)
		b.npc_drv = dh
	for sc in city.station_cars:
		var pc = _spawn_car(sc[0], sc[1], Color.WHITE, true)
		pc.parked = true
	# banhistas nadando no mar, perto da praia
	for k in 7:
		var sx: float = world2.SHORE_X + rng.randf_range(10.0, 48.0)
		var sz: float = rng.randf_range(world2.ISL_Z0 + 40.0, world2.ISL_Z1 - 40.0)
		var sl := [Vector3(sx, 0, sz), Vector3(sx + rng.randf_range(-6, 6), 0, sz + rng.randf_range(18, 40))]
		var sw := Ped.new()
		add_child(sw)
		sw.setup(sl, 0, rng)
		sw.beach = true
		sw._cols[1] = Color.from_hsv(rng.randf(), 0.65, 0.75)
		sw.body.queue_free()
		sw._make_body()
		sw.mode = "swim"
		sw.speed = rng.randf_range(0.7, 1.1)
		sw.swim_y = world2.WATER_Y - 1.15
		sw.position = Vector3(sx, sw.swim_y, sz)
		sw.died.connect(_on_ped_died)
		peds.append(sw)
	for k in 6:
		var p := Ped.new()
		add_child(p)
		p.setup(world2.beach_loop, k % 4, rng)
		p.position = world2.beach_loop[k % 4].lerp(world2.beach_loop[(k + 1) % 4], rng.randf())
		p.died.connect(_on_ped_died)
		peds.append(p)

	# polícia patrulhando: 2 viaturas e 1 moto no trânsito (sirene desligada) + 3 policiais a pé
	var pdirs := [[Vector2i(2, 1), Vector2i(1, 0)], [Vector2i(3, 4), Vector2i(0, -1)], [Vector2i(1, 2), Vector2i(0, 1)]]
	for k in 3:
		var pk: String = "moto" if k == 2 else ""
		var pc = _spawn_car(Vector3(0, 0.7, 0), 0.0, Color(0.92, 0.92, 0.93), pk == "", pk)
		if pk == "moto":
			pc.make_police()
		pc.siren_on = false
		pc.set_meta("patrol", true)
		if pk == "":
			police.add_partner(pc)
		traffic_sys.add_agent(pc, pdirs[k][0], pdirs[k][1])
	for k in 3:
		var cp = Cop.new()
		add_child(cp)
		cp.setup(900 + k, "cop")
		var loopw: Array = city.walk_loops[(k * 7 + 3) % city.walk_loops.size()]
		cp.global_position = loopw[0] + Vector3(0, 0.1, 0)
		cp.patrol = loopw
		police.patrol_cops.append(cp)
	police.spawn_station_staff()
	_spawn_clerks()
	_spawn_fishers()
	gangs.populate()
	_pop_agents = traffic_sys.agents.size()
	for i in owned_cars.size():
		var oc: Dictionary = owned_cars[i]
		_place_owned(oc.get("kind", "sedan"), Color.html(oc.get("color", "#2244aa")), i)
	if collect:
		collect.spawn_cars()

## reinicia o mundo do zero (morte ou prisão): todos os veículos, carcaças, pedestres, corpos,
## destroços, sangue, marcas, postes/árvores derrubados, polícia, exército e missão em andamento
## fim do racha: limpa o mundo (carros explodidos na rua derrubavam o FPS) e volta ao estacionamento
func race_reset_world(pos: Vector3) -> void:
	ui.loading(true, "Voltando ao estacionamento do racha...")
	await get_tree().process_frame
	await get_tree().process_frame
	if player.vehicle != null:
		eject_player(Vector3.ZERO)
	combat.reset_player_state(pos + Vector3(0, 0.3, 3.0))
	await reset_world_staged()
	ui.loading(false)

## Lote 49: renascer/preso/fim do racha sem travar. O mundo é refeito em ETAPAS, um pedaço por quadro
## (limpeza → carros parados → pedestres → lugares → cachorros → trânsito → pontes/aeroporto/base),
## sempre atrás da tela de carregamento, e a tela só sai depois de alguns quadros de "aquecimento"
## (o 1º desenho dos carros/pessoas novos, as malhas do LOD médio e a física assentando acontecem
## ainda com a tela). Antes tudo acontecia num quadro só e o 1º quadro depois da tela pagava o resto.
var _pop_async := false
func _pop_step() -> void:
	if _pop_async:
		await get_tree().process_frame
func reset_world_staged() -> void:
	_pop_async = true
	await reset_world()
	_pop_async = false
	var t0 := Time.get_ticks_msec()
	for i in 30:
		await get_tree().process_frame
		if i >= 6 and Time.get_ticks_msec() - t0 > 450:
			break
	_lprof("reset: aquecimento (%d ms)" % (Time.get_ticks_msec() - t0))

func reset_world() -> void:
	_lt = Time.get_ticks_msec()
	banana_reset()
	if director:
		director.stop()
		director.spawned.clear()
	if events:
		events.reset()
	vehanim.cancel()
	combat.release_hostage()
	combat._surrender.clear()
	if missions.active != "":
		if missions.active == "taxi":
			missions._taxi_end()
		else:
			missions._cleanup()
	police.clear()
	if incidents:
		incidents.clear()
	if minis:
		minis.reset()
	if jobs:
		jobs.reset()
	if mall:
		mall.reset()
	if places:
		places.reset()
		if vila:
			vila.reset()
	if fire:
		fire.reset()
	for c in cars:
		if is_instance_valid(c):
			c.queue_free()
	cars.clear()
	traffic_sys.agents.clear()
	traffic_sys.drifting.clear()
	for q in peds:
		if is_instance_valid(q):
			q.queue_free()
	peds.clear()
	for n in get_tree().get_nodes_in_group("tmp"):
		n.queue_free()
	combat.cash.clear()
	combat.rockets.clear()
	combat.grenades.clear()
	combat.carrying = null
	city.restore_props()
	traffic_sys.restore_poles()
	sea.reset()
	for sh in sharks:
		if is_instance_valid(sh.n):
			sh.n.queue_free()
	sharks.clear()
	deep_t = 0.0
	shark = null
	police_car = null
	act_target = null
	wanted = 0
	heat = 0.0
	cop_kills = 0
	breath = 100.0
	_lprof("reset: limpeza")
	await _pop_step()
	await _spawn_population(false)
	_lprof("reset: populacao")
	if airport and airport.main:
		airport.reset()          # cerca de pé, portão fechado, seguranças novos
	if islets and islets.main:
		islets.spawn_animals()
	if armybase and armybase.main:
		armybase.spawn_soldiers()
	_lprof("reset: aeroporto/ilhotas/base")

## manutenção (a cada 2 s): tira referências mortas, apaga o fogo e depois a carcaça dos veículos
## destruídos (longe e fora da tela) e repõe trânsito e pedestres que sumiram, sempre fora da vista
## OTIMIZAÇÃO: pedestres longe "dormem" (sem script, sem corpo, invisíveis); quem está parado
## (atendente, festa, pescador, banhista) dorme mais cedo. Acordam ao chegar perto de novo.
var _sleep_t := 0.0
const SLEEP_D := 130.0
const SLEEP_STATIC_D := 75.0
func _ab_set(g: String, off: bool) -> void:
	var pm := Node.PROCESS_MODE_DISABLED if off else Node.PROCESS_MODE_INHERIT
	var nodes: Array = []
	match g:
		"peds": nodes = peds.filter(func(q): return q.process_mode != Node.PROCESS_MODE_DISABLED or has_meta("abp" + str(q.get_instance_id())))
		"cars": nodes = cars.filter(func(c): return c != player.vehicle)
		"humanoids":
			for h in find_children("*", "Node3D", true, false):
				if h is Humanoid and h != player.body: nodes.append(h)
		"arcade":
			for h in find_children("*", "", true, false):
				if h.get_script() == Arcade: nodes.append(h)
		"cops":
			for h in find_children("*", "", true, false):
				if h.get_script() == Cop: nodes.append(h)
		"traffic": nodes = [traffic_sys]
		"police": nodes = [police]
		"gangs": nodes = [gangs]
		"incidents": nodes = [incidents]
		"weather": nodes = [weather]
		"hud": nodes = [hud]
		"dogs": nodes = [dogs]
		"sea": nodes = [sea]
		"daynight": nodes = [daynight]
		"music": nodes = [music]
		"voices": nodes = [voices]
		"vila": nodes = [vila]
		"islets": nodes = [islets]
		"places": nodes = [places, estate, club_sys, collect, minis, jobs]
		"airbase": nodes = [airport, armybase]
		"world2": nodes = [world2]
		"combat": nodes = [combat]
		"main":
			set_meta("ab_main", off)
			return
		"sleep":
			set_meta("ab_sleep", off)
			return
	for n in nodes:
		if n != null and is_instance_valid(n):
			if g == "peds":
				if off: set_meta("abp" + str(n.get_instance_id()), true)
				else: remove_meta("abp" + str(n.get_instance_id()))
			n.process_mode = pm

func _sleep_tick(dt: float) -> void:
	_sleep_t -= dt
	if _sleep_t > 0.0:
		return
	_sleep_t = 0.4
	var cp: Vector3 = cam.global_position if cam else player.global_position
	var woke := 0
	for q in peds:
		if not is_instance_valid(q):
			continue
		var asleep: bool = q.process_mode == Node.PROCESS_MODE_DISABLED
		var calm: bool = not q.down and q.knocked == 0.0 and q.flee <= 0.0 and q.mode in ["", "clerk", "party", "fish", "swim"] and q.talk_t <= 0.0
		var lim: float = SLEEP_STATIC_D if q.mode in ["clerk", "party", "fish"] else SLEEP_D
		var d2: float = q.global_position.distance_squared_to(cp)
		if not asleep and calm and d2 > lim * lim:
			q.process_mode = Node.PROCESS_MODE_DISABLED
			q.visible = q.mode in ["clerk", "party"] and d2 < SLEEP_D * SLEEP_D     # parado e meio perto: continua à vista
		elif asleep and (d2 < (lim - 12.0) * (lim - 12.0) or not calm):
			# Lote 49: chegando numa área cheia (entrar na cidade) acordavam dezenas no mesmo quadro;
			# agora no máximo 6 por checagem (0,4 s), menos quem foi assustado ou está perto (<45 m)
			if woke >= 6 and calm and d2 > 45.0 * 45.0:
				continue
			woke += 1
			q.process_mode = Node.PROCESS_MODE_INHERIT
			q.visible = true

func _upkeep(dt: float) -> void:
	_sleep_tick(dt)
	_upkeep_t -= dt
	if _upkeep_t > 0.0:
		return
	_upkeep_t = 2.0
	cars = cars.filter(func(c): return is_instance_valid(c))
	peds = peds.filter(func(q): return is_instance_valid(q))
	var pp: Vector3 = player.global_position
	for c in cars.duplicate():
		if not (c.get("dead") or c.has_meta("flipped")) or c == player.vehicle:
			continue
		var wt: float = c.get_meta("wreck_t", 0.0) + 2.0
		c.set_meta("wreck_t", wt)
		if wt > 20.0:
			for e in c.find_children("*", "CPUParticles3D", true, false):
				e.emitting = false
		if wt > 45.0 and c.global_position.distance_to(pp) > 60.0 and not _seen(c.global_position):
			cars.erase(c)
			c.queue_free()
	# corpos no chão: no máximo 10 (o mais antigo some antes dos 40 s normais)
	var dead_peds := peds.filter(func(q): return q.down)
	if dead_peds.size() > 10:
		dead_peds.sort_custom(func(a, b): return a._t > b._t)
		for q in dead_peds.slice(0, dead_peds.size() - 10):
			q._t = 39.9
	if interior != "" or combat.dead:
		return
	# trânsito: repõe carros que foram destruídos/roubados
	# população menor que a atual (mudou na configuração): tira 1 carro do trânsito longe e fora da vista
	if traffic_sys.agents.size() > POP_CARS[pop_level] + 4:      # (+4: ônibus e patrulhas também são agentes)
		for a in traffic_sys.agents:
			var cc = a.car
			if is_instance_valid(cc) and cc.kind != "bus" and not cc.has_meta("patrol") and cc.global_position.distance_to(pp) > 120.0 and not _seen(cc.global_position):
				traffic_sys.release(cc)
				cars.erase(cc)
				cc.queue_free()
				break
	if traffic_sys.agents.size() < mini(_pop_agents, POP_CARS[pop_level] + 4):
		var kinds := ["sedan", "hatch", "suv", "pickup", "taxi", "sport", "moto", "van", "truck", "offroad", "super", "sportbike", "bike"]
		var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		for t in 12:
			var n := Vector2i(rng.randi_range(0, city.N), rng.randi_range(0, city.N))
			var d: Vector2i = dirs[rng.randi() % 4]
			if not traffic_sys._valid(n - d):
				continue
			var mid: Vector3 = traffic_sys.node_pos(n - d).lerp(traffic_sys.node_pos(n), 0.5)
			if mid.distance_to(pp) < 90.0 or (mid.distance_to(pp) < 160.0 and _seen(mid)):
				continue
			var c = _spawn_car(Vector3(0, 0.7, 0), 0.0, Color.from_hsv(rng.randf(), rng.randf_range(0.2, 0.8), rng.randf_range(0.15, 0.85)), false, kinds[rng.randi() % kinds.size()])
			traffic_sys.add_agent(c, n, d)
			break
	# pedestres da cidade
	var alive := 0
	var walkers: Array = []
	for q in peds:
		if not q.down and not q.beach and q.mode == "":
			alive += 1
			walkers.append(q)
	# sobrando (configuração mudou) ou, no muito baixo, longe demais: some um de cada vez fora da vista
	var far_lim: float = 170.0 if pop_level == 0 else 1e9
	for q in walkers:
		var dq: float = q.global_position.distance_to(pp)
		if (alive > _pop_peds or dq > far_lim) and dq > 70.0 and not _seen(q.global_position) and not q.has_meta("party") and not q.has_meta("dog_owner"):
			peds.erase(q)
			q.queue_free()
			alive -= 1
			break
	if alive < _pop_peds:
		for t in 8:
			# perto das ruas de casas, repõe gente lá (antes ficavam vazias)
			var in_houses: bool = (pp.z > 250.0 or pp.z < -340.0) and city.house_loops.size() > 0
			var li: int = city.house_loops[rng.randi() % city.house_loops.size()] if in_houses and rng.randf() < 0.7 else rng.randi() % city.walk_loops.size()
			if VILLAGE.in_village(pp) and city.village_loops.size() > 0 and rng.randf() < 0.8:
				li = city.village_loops[rng.randi() % city.village_loops.size()]
			var loopw: Array = city.walk_loops[li]
			var k := rng.randi_range(0, 3)
			var pos: Vector3 = loopw[k]
			if pos.distance_to(pp) < 55.0 or (pos.distance_to(pp) < 120.0 and _seen(pos)):
				continue
			if pop_level == 0 and pos.distance_to(pp) > 140.0:
				continue          # muito baixo: só nasce perto do jogador
			var q := Ped.new()
			add_child(q)
			q.setup(loopw, k, rng)
			q.died.connect(_on_ped_died)
			peds.append(q)
			break

func _seen(p: Vector3) -> bool:
	return not cam.is_position_behind(p) and cam.global_position.distance_to(p) < 160.0

# ---------------------------------------------------------------- loja 24h, casa segura, oficina
var _rob_cd := 0.0
func _rob_store() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _rob_cd:
		_msg("O caixa está vazio. Volte mais tarde")
		return
	_rob_cd = now + 150.0
	var v := rng.randi_range(180, 650)
	money += v
	audio.play("cash")
	audio.play("scream", player.global_position + Vector3(0, 1, 2), -4.0)
	hud.banner("ASSALTO: +$%d" % v, Color(0.4, 1, 0.4))
	wanted = maxi(wanted, 2)
	police.on_crime()

## dormir na casa segura: tela escura, o tempo passa até a hora escolhida, vida cheia e jogo salvo
func sleep_until(hour: float) -> void:
	if wanted > 0:
		_msg("Não dá para dormir sendo procurado!", true)
		return
	ui.cinematic("BOA NOITE", "dormindo...", func():
		tod = hour
		daynight.apply(0.0, true)
		hp = 100.0
		banana_reset()
		ui.save_game()
		_msg("Jogo salvo · %02d:00" % int(hour), true))

func repair_vehicle(c) -> void:
	if c.has_method("repair"):
		c.repair()
	else:
		c.hp = 100.0

func spawn_point() -> Vector3:
	if estate and estate.spawn() != Vector3.INF:
		return estate.spawn()
	return city.safehouse.get("spawn", player.global_position)

## tipo "de verdade" da loja: tira o prefixo da vila (v_) e do shopping (mall_) e o sufixo _b
static func stype(t: String) -> String:
	return t.trim_prefix("v_").trim_prefix("mall_").trim_suffix("_b")

func shop_of(t: String) -> Dictionary:
	for sh in city.shops:
		if sh.type == t:
			return sh
	return city.shops[0]

# ---------------------------------------------------------------- atendentes das lojas
var clerks := {}       # tipo da loja -> Ped (caixa)
func _spawn_clerks() -> void:
	clerks.clear()
	var cols := [Color(0.85, 0.15, 0.15), Color(0.15, 0.45, 0.25), Color(0.95, 0.95, 0.95), Color(0.2, 0.3, 0.6)]
	for sh in city.shops:
		var q := Ped.new()
		add_child(q)
		var c: Vector3 = sh.clerk
		q.setup([c, c, c, c], 0, rng)
		q._cols[0] = cols[rng.randi() % cols.size()]
		q.body.queue_free()
		q._make_body()
		q.global_position = c
		q.mode = "clerk"
		q.body.rotation.y = atan2(sh.counter.x - c.x, sh.counter.z - c.z)
		q.died.connect(_on_ped_died)
		peds.append(q)
		clerks[sh.type] = q

## pescadores nos deques do costão: pedestres de verdade (morrem, fogem com tiro)
func _spawn_fishers() -> void:
	for fs in world2.fish_spots:
		var q := Ped.new()
		add_child(q)
		var c: Vector3 = fs[0] + Vector3(0, 0.1, 0)
		# ao fugir volta pelo deque até a terra e anda por lá (antes ficava preso batendo no deque)
		var o2 := Vector3(sin(fs[1]), 0, cos(fs[1]))
		var sd2 := Vector3(o2.z, 0, -o2.x)
		var land: Vector3 = c - o2 * 37.0
		land.y = 0.3
		q.setup([land, land + sd2 * 12.0, land - o2 * 8.0 + sd2 * 12.0, land - o2 * 8.0], 3, rng)
		q._cols[0] = Color.from_hsv(rng.randf(), 0.4, 0.6)
		q._cols[1] = Color(0.25, 0.3, 0.2)
		q.body.queue_free()
		q._make_body()
		q.global_position = c
		q.mode = "fish"
		q.body.rotation.y = fs[1]
		q.body.set_far(80.0)
		var rod := MeshInstance3D.new()
		var rb := BoxMesh.new()
		rb.size = Vector3(0.03, 0.03, 3.2)
		rod.mesh = rb
		rod.material_override = M.plain(Color(0.15, 0.12, 0.1), 0.5)
		rod.position = Vector3(0, 1.25, 1.3)
		rod.rotation.x = -0.55
		rod.name = "vara"
		q.body.add_child(rod)
		var line := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.008, 3.6, 0.008)
		line.mesh = lb
		line.material_override = M.plain(Color(0.9, 0.9, 0.9), 0.5)
		line.position = Vector3(0, -1.6, 1.5)
		rod.add_child(line)
		q.died.connect(_on_ped_died)
		peds.append(q)

## assalto ao caixa: reação sorteada do atendente
var _rob_cds := {}
func _rob_clerk(t: String) -> void:
	var q = clerks.get(t)
	if q == null or not is_instance_valid(q) or q.down or not (q.mode == "clerk" or (q.mode == "cower" and q.has_meta("staff_ret"))):
		_msg("Não tem ninguém no caixa")
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _rob_cds.get(t, 0.0):
		_msg("O caixa está vazio. Volte mais tarde")
		return
	_rob_cds[t] = now + 150.0
	pvoice.say("rob_npc")
	var cash := rng.randi_range(180, 650)
	var r := rng.randi() % 6
	# Lote 55: dono da loja de armas SEMPRE reage atirando (na hora, com espingarda)
	if stype(t) == "guns":
		police.on_crime()
		wanted = maxi(wanted, 1)
		_clerk_fight(q, 0.25)
		_msg("O dono da loja de armas reagiu!", true)
		return
	match stype(t):
		"food":
			cash = rng.randi_range(90, 320)
		"clothes", "clothes_b":
			cash = rng.randi_range(250, 900)
		"cars":
			cash = rng.randi_range(600, 1800)
	police.on_crime()
	match r:
		0:
			# reage e atira em você
			_clerk_fight(q, 0.4)
			_msg("O caixa reagiu!")
		1:
			_give_cash(cash)
			q.mode = "handsup"
			q.mode_t = 12.0
			q.body.arm_pose = "handsup"
			wanted = maxi(wanted, 1)
		2:
			_give_cash(cash)
			q.mode = "handsup"
			q.body.arm_pose = "handsup"
			_clerk_fight(q, 2.6)
			wanted = maxi(wanted, 1)
		3:
			_give_cash(cash)
			q.mode = "handsup"
			q.body.arm_pose = "handsup"
			get_tree().create_timer(2.0).timeout.connect(func(): _alarm(q))
		4:
			_alarm(q)
			q.mode = "handsup"
			q.body.arm_pose = "handsup"
		5:
			q.mode = ""
			q.body.arm_pose = ""
			q.loop = city.walk_loops[0]
			q.flee = 14.0
			audio.play("scream", q.global_position, -2.0)
			wanted = maxi(wanted, 1)
			_msg("O caixa fugiu!")

func _give_cash(v: int) -> void:
	money += v
	audio.play("cash")
	hud.banner("ASSALTO: +$%d" % v, Color(0.4, 1, 0.4))

func _alarm(q) -> void:
	if not is_instance_valid(q) or q.down:
		return
	audio.play("horn", q.global_position, 6.0)
	_msg("ALARME! A polícia está a caminho")
	wanted = maxi(wanted, 2)
	police.on_crime()

## Lote 47: segurança (de preto: obra, boate) que vê um crime perto saca a arma e atira no jogador.
## Vira um "Cop" hostil com a MESMA roupa (look) no mesmo lugar.
func _guards_react(pos: Vector3) -> void:
	if ai_ignore or (jobs and jobs.excuse_crime()):
		return
	for q in peds.duplicate():
		if not is_instance_valid(q) or q.down or q.mode != "clerk" or str(q.vex.get("work", "")) != "guard":
			continue
		var d: float = q.global_position.distance_to(pos)
		if d > 35.0 or absf(q.global_position.y - pos.y) > 4.0:
			continue
		if d > 8.0 and not sees_player(q.global_position + Vector3(0, 1.6, 0), 35.0, [q]):
			continue
		var gp: Vector3 = q.global_position
		var lk: Array = q.body.build_args.duplicate() if q.body else []
		peds.erase(q)
		q.queue_free()
		var cp = Cop.new()
		cp.look = lk
		add_child(cp)
		cp.setup(rng.randi(), "thug")
		cp.set_weapon("pistol")
		cp.hp = 150.0
		cp.global_position = gp
		cp.target = player
		cp.pref = 7.0
		cp.shot_player.connect(combat._on_cop_shot)
		missions.thugs.append(cp)
		if voices:
			voices.say(cp, "angry", 1.0)

## o caixa saca uma espingarda: vira um "capanga" hostil no mesmo lugar
func _clerk_fight(q, delay: float) -> void:
	get_tree().create_timer(delay).timeout.connect(func():
		if not is_instance_valid(q) or q.down or combat.dead:
			return
		var pos: Vector3 = q.global_position
		var cols: Array = q._cols
		var lk: Array = q.body.build_args.duplicate() if q.body else []
		peds.erase(q)
		q.queue_free()
		var cp = Cop.new()
		cp.look = lk                     # Lote 47: o caixa continua com a mesma roupa
		add_child(cp)
		cp.setup(rng.randi(), "thug")
		cp.global_position = pos
		cp.target = player
		cp.pref = 4.0
		cp.shot_player.connect(combat._on_cop_shot)
		missions.thugs.append(cp)
		audio.play("shot_shotgun", pos, 2.0)
		wanted = maxi(wanted, 1))


# Rollback de segurança: manter o fluxo de spawn de veículos validado no pass1.
