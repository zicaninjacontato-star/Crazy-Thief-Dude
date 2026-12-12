extends Node
static var prof_on := false
static var prof_us := 0
## Item 2b — falas dos NPCs e rádio da polícia.
## - Vozes em "embromation" sintetizadas (pulso glotal + formantes) por humor: raiva, medo, conversa;
##   rádio da polícia com chiado. Banco de clipes gerado numa thread logo depois do carregamento.
## - `say(node, kind)`: o NPC fala (som 3D) e aparece um balão de fala em cima da cabeça (Label3D)
##   por ~2,6 s. No máximo 3 balões por vez; cada NPC tem intervalo próprio.
## - Comentários sobre a sua roupa: parado ou andando devagar perto de alguém, às vezes ele comenta
##   (máscara, praia, mergulho, chapéu, óculos, jaqueta, procurado...).
## - Rádio da polícia: com estrela, a central fala de tempos em tempos (direção que você vai, onde
##   está, o veículo e a cor, se perderam você de vista, reforços); legenda pequena embaixo do minimapa.

const SR := 22050.0

const LINES := {
	"angry": ["Ô, olha por onde anda!", "Tá maluco, mano?!", "Vai se ferrar!", "Qual é a tua, hein?!", "Sai da frente, animal!", "Quer apanhar?!"],
	"getup": ["Ai, minhas costas...", "Você vai ver só!", "Isso não vai ficar assim!", "Tá doido?!"],
	"scared": ["Socorro!!", "Ele tá armado!", "Corre, gente!", "Alguém chama a polícia!", "Meu Deus!"],
	"handsup": ["Não atira! Leva tudo!", "Calma, calma, mano!", "Por favor, eu tenho família!"],
	"call": ["Alô, polícia? Tem um maluco aqui!", "190? Vem rápido!", "Polícia! Tão atirando aqui!"],
	"brawl": ["Vem, vem que eu te pego!", "Vai encarar?!", "Agora você vai ver!"],
	"carjack": ["Meu carro!! Ladrão!", "Ei! Esse carro é meu!", "Socorro, roubaram meu carro!"],
	"crash": ["Aprende a dirigir!", "Você amassou meu carro!", "Cadê sua carteira, palhaço?!", "Olha o que você fez!"],
	"witness": ["Ele matou o cara!", "Meu Deus, chama a ambulância!", "Que horror!"],
}

const OUTFIT := {
	"mask": ["Por que essa máscara, mano?", "Hmm, máscara... vou ficar de olho em você.", "Tá indo assaltar o banco, é?"],
	"dive": ["Cadê o mar, mergulhador?", "Pé de pato na calçada? Sério?"],
	"beach": ["Tá indo pra praia, é?", "Sem camisa na rua, hein?", "Bronzeado bonito!"],
	"hat": ["Belo boné!", "Esse chapéu é de qual time?", "Gostei da touca."],
	"glasses": ["Óculos escuros... estilo, hein!", "Tá se achando o artista de cinema?"],
	"jacket": ["Essa jaqueta é top!", "Com esse calor, de jaqueta?"],
	"wanted": ["Ei... você não é aquele da TV?", "Vixe, a polícia tá atrás dele!", "Fica longe de mim, mano!"],
	"generic": ["Bom dia!", "E aí, beleza?", "Belo tênis!", "Que camisa feia, hein.", "Opa, licença.", "Você parece meu primo!", "Tá perdido?"],
}

var main: Node3D
var clips := {}            # "angry_0" → AudioStreamWAV
var _queue: Array = []
var _busy := false
var _bubbles: Array = []   # [{label, node, t}]
var _comment_t := 8.0
var _radio_t := 6.0
var _last_wanted := 0
var _radio_msg := ""
var _radio_show := 0.0
var _radio_p: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()
var _panel: Control
# voz falada de verdade: o TTS do aparelho (Android) em português; sem ele, a "embromation" sintetizada
var tts_voice := ""
var tts_fem := ""
var tts_male := ""
var use_tts := true
var _tts_try := 0
var _tts_wait := 3.0

func _find_tts() -> void:
	if not ProjectSettings.get_setting("audio/general/text_to_speech", false) or OS.get_environment("NOTTS") != "":
		return
	var vs: Array = DisplayServer.tts_get_voices()
	# separa vozes masculinas e femininas pelo nome/id (Google: ptd = masculina; afs/pte = femininas;
	# Samsung: SMTm/SMTf); sem como saber, a mesma voz serve e o tom (pitch) faz a diferença
	var best_m := ""
	var best_f := ""
	var best_any := ""
	var sm := -1
	var sf := -1
	var sa := -1
	for v in vs:
		var lang: String = str(v.get("language", "")).to_lower().replace("-", "_")
		if not lang.begins_with("pt"):
			continue
		var sc := 1 + (2 if lang.contains("br") else 0)
		var nm: String = (str(v.get("name", "")) + " " + str(v.get("id", ""))).to_lower()
		if nm.contains("network") or nm.contains("online"):
			sc -= 1          # voz de rede pode atrasar / não funcionar offline
		var id := str(v.get("id", ""))
		var male := nm.contains("ptd") or nm.contains("smtm") or (nm.contains("male") and not nm.contains("female")) or nm.contains("masc")
		var fem := nm.contains("afs") or nm.contains("pte") or nm.contains("smtf") or nm.contains("female") or nm.contains("femin")
		if male and sc > sm:
			sm = sc
			best_m = id
		elif fem and sc > sf:
			sf = sc
			best_f = id
		if sc > sa:
			sa = sc
			best_any = id
	tts_voice = best_any
	tts_male = best_m
	tts_fem = best_f
	if best_any != "" or _tts_try == 0:
		print("TTS voices=", vs.size(), " pt=", best_any, " m=", best_m, " f=", best_f)

## O TTS nativo do Android pode gerar picos; durante direção/perseguição, prioriza o áudio sintetizado em cache.
func _tts_safe() -> bool:
	return main != null and main.player != null and main.player.vehicle == null and main.wanted <= 0 and not main.combat.dead

## TTS do aparelho pronto (ou ainda procurando): nesse caso nunca toca a "embromation" antiga
func tts_on() -> bool:
	if not use_tts or OS.get_environment("NOTTS") != "" or not ProjectSettings.get_setting("audio/general/text_to_speech", false):
		return false
	return tts_voice != "" or _tts_try < 10

## voz para um gênero: a voz própria quando existe; senão a mesma voz com o tom deslocado
func _voice_for(female: bool) -> Array:
	if female:
		if tts_fem != "":
			return [tts_fem, 1.0]
		if tts_male != "":
			return [tts_male, 1.45]
		return [tts_voice, 1.12]
	if tts_male != "":
		return [tts_male, 1.0]
	if tts_fem != "":
		return [tts_fem, 0.62]
	return [tts_voice, 0.72]

## fala uma frase (locutor da rádio, etc.) com voz masculina/feminina; true se o TTS falou
func speak_line(text: String, female := false, rate := 1.12, vol := 90, interrupt := true) -> bool:
	if tts_voice == "" or not use_tts:
		return false
	var vp: Array = _voice_for(female)
	DisplayServer.tts_speak(text.replace("“", "").replace("”", ""), vp[0], vol, clampf(float(vp[1]), 0.5, 1.8), rate, 0, interrupt)
	return true

func setup(m: Node3D) -> void:
	main = m
	_rng.randomize()
	_find_tts()
	# Não repetir consultas ao serviço TTS durante a partida: no Android elas podem bloquear a thread principal.
	# Se não houver voz PT instalada, usa o banco sintetizado já preparado em segundo plano.
	if tts_voice == "":
		_tts_try = 10
	# humor → [f0 base, sílabas, contorno]; 2 masculinas e 2 femininas de cada
	var k := 0
	for mood in ["angry", "scared", "chat"]:
		for g in 4:
			_queue.append({"key": "%s_%d" % [mood, g], "mood": mood, "fem": g >= 2, "seed": 900 + k})
			k += 1
	for g in 5:
		_queue.append({"key": "police_%d" % g, "mood": "police", "fem": g == 4, "seed": 950 + g})
	if OS.get_environment("MUSIC_SYNC") != "":
		while not _queue.is_empty():
			var j: Dictionary = _queue.pop_front()
			clips[j.key] = babble(j)
	_radio_p = AudioStreamPlayer.new()
	add_child(_radio_p)
	# efeito de rádio para a voz do aparelho (o TTS sai direto do sistema e não passa por filtro):
	# chiado + bipe antes, chiado de fundo enquanto fala, bipe duplo + chiado no fim
	_fx_p = AudioStreamPlayer.new()
	add_child(_fx_p)
	_crk_p = AudioStreamPlayer.new()
	add_child(_crk_p)
	_sq_in = _squelch(false)
	_sq_out = _squelch(true)
	_crk_p.stream = _crackle()
	_panel = Control.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.draw.connect(_draw_radio)
	main.hud.add_child(_panel)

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
	_radio_fx_tick(dt)
	if not _busy and not _queue.is_empty() and not tts_on():
		_busy = true
		var job: Dictionary = _queue.pop_front()
		WorkerThreadPool.add_task(func():
			var w = babble(job)
			call_deferred("_done", job.key, w), false, "vozes")
	_bubble_tick(dt)
	_comment_tick(dt)
	_police_tick(dt)

func _done(key: String, w) -> void:
	_busy = false
	clips[key] = w

# ---------------------------------------------------------------- falar
## o NPC (ou o corpo/humanoide) fala: som 3D + balão em cima da cabeça
func say(node: Node3D, kind: String, chance := 1.0) -> void:
	if node == null or not is_instance_valid(node) or main == null:
		return
	if chance < 1.0 and _rng.randf() > chance:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if node.has_meta("say_t") and now - float(node.get_meta("say_t")) < 6.0:
		return
	var cam: Camera3D = main.cam
	if cam == null or cam.global_position.distance_to(node.global_position) > 30.0:
		return
	_bubbles = _bubbles.filter(func(b): return is_instance_valid(b.label))
	if _bubbles.size() >= 3:
		return
	node.set_meta("say_t", now)
	var lines: Array = LINES.get(kind, LINES["angry"]) if not OUTFIT.has(kind) else OUTFIT[kind]
	var text: String = lines[_rng.randi() % lines.size()]
	if not _tts_say(text, _mood_of(kind), cam.global_position.distance_to(node.global_position), node.get_instance_id(), false, _is_female(node)):
		if not tts_on():
			_speak_audio(node.global_position + Vector3(0, 1.6, 0), _mood_of(kind))
	var lb := Label3D.new()
	lb.text = text
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.fixed_size = true
	lb.pixel_size = 0.0011
	lb.font_size = 34
	lb.outline_size = 10
	lb.outline_modulate = Color(0, 0, 0, 0.85)
	lb.modulate = {"angry": Color(1.0, 0.55, 0.45), "scared": Color(1.0, 0.95, 0.45), "chat": Color(1, 1, 1)}[_mood_of(kind)]
	lb.width = 420.0
	lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lb.add_to_group("tmp")
	main.add_child(lb)
	lb.global_position = node.global_position + Vector3(0, 2.3, 0)
	_bubbles.append({"label": lb, "node": node, "t": 2.6 + text.length() * 0.03})

## fala o texto com a voz do aparelho; volume cai com a distância, tom pela "pessoa" (id), ritmo pelo humor
func _tts_say(text: String, mood: String, dist: float, who: int, radio := false, female := false) -> bool:
	if tts_voice == "" or not use_tts:
		return false
	if not _tts_safe():
		return true # mantém o balão/legenda, sem bloquear a thread durante direção ou perseguição
	if not radio and DisplayServer.tts_is_speaking():
		return true            # já tem alguém falando: só o balão
	var clean := text.replace("!!", "!").replace("...", ",")
	var vp: Array = _voice_for(female)
	# variação pequena por pessoa (sem misturar: homem grave, mulher aguda)
	var pitch: float = float(vp[1]) * (0.92 + float(who % 5) * 0.04)
	var rate: float = {"angry": 1.18, "scared": 1.3, "chat": 1.05}.get(mood, 1.1)
	var vol := int(clampf(100.0 * (1.0 - dist / 34.0), 15.0, 100.0))
	if radio:
		vp = _voice_for(false)
		pitch = float(vp[1]) * 0.95
		rate = 1.22
		vol = 85
	DisplayServer.tts_speak(clean, vp[0], vol, clampf(pitch, 0.5, 1.8), rate, 0, radio)
	return true

## mulher? (pedestre com corpo feminino; policiais/soldados/gangsters são homens)
func _is_female(node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var vx = node.get("vex")
	if vx is Dictionary:
		return int(vx.get("body", 0)) in [1, 4]
	return false

func _mood_of(kind: String) -> String:
	if kind in ["angry", "getup", "brawl", "carjack", "crash"]:
		return "angry"
	if kind in ["scared", "handsup", "call", "witness", "wanted"]:
		return "scared"
	return "chat"

func _speak_audio(pos: Vector3, mood: String) -> void:
	var g := _rng.randi() % 4
	var key := "%s_%d" % [mood, g]
	if not clips.has(key):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = clips[key]
	p.unit_size = 7.0
	p.max_distance = 45.0
	p.volume_db = 2.0
	p.pitch_scale = _rng.randf_range(0.93, 1.08)
	p.add_to_group("tmp")
	main.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)

func _bubble_tick(dt: float) -> void:
	for b in _bubbles:
		if not is_instance_valid(b.label):
			continue
		b.t -= dt
		var n = b.node
		if is_instance_valid(n):
			var base: Vector3 = n.global_position
			# NPC em ragdoll: segue o quadril
			if n.get("body") != null and n.body != null and is_instance_valid(n.body) and n.body.ragdolled and n.body.parts.size() > 0 and is_instance_valid(n.body.parts[0]):
				base = n.body.parts[0].global_position - Vector3(0, 0.9, 0)
			b.label.global_position = base + Vector3(0, 2.3, 0)
		b.label.modulate.a = clampf(b.t / 0.4, 0.0, 1.0)
		if b.t <= 0.0:
			b.label.queue_free()
	_bubbles = _bubbles.filter(func(b): return is_instance_valid(b.label) and b.t > 0.0)

# ---------------------------------------------------------------- comentários da roupa
func _comment_tick(dt: float) -> void:
	_comment_t -= dt
	if _comment_t > 0.0:
		return
	_comment_t = 1.0
	var pl = main.player
	if pl.vehicle or main.combat.dead or pl.swimming or main.interior != "":
		return
	if pl.velocity.length() > 2.2:
		return
	var best = null
	var bd := 3.4
	for q in main.peds:
		if not is_instance_valid(q) or q.down or q.mode != "" or q.flee > 0.0 or q.knocked > 0.0:
			continue
		var d: float = q.global_position.distance_to(pl.global_position)
		if d < bd:
			bd = d
			best = q
	if best == null or _rng.randf() > 0.4:
		return
	_comment_t = _rng.randf_range(18.0, 30.0)
	var o: Dictionary = pl.outfit
	var opts: Array = []
	if main.wanted > 0:
		opts.append("wanted")
	if main.get("masked") == true:
		opts.append("mask")
	if str(o.get("style", "")) == "dive":
		opts.append("dive")
	elif str(o.get("style", "")) == "beach":
		opts.append("beach")
	if int(o.get("hat", 0)) > 0:
		opts.append("hat")
	if int(o.get("glasses", 0)) > 0:
		opts.append("glasses")
	if str(o.get("jacket", "")) != "" and str(o.get("style", "")) == "":
		opts.append("jacket")
	opts.append("generic")
	# vira para o jogador e fala
	if best.has_method("start_talk"):
		best.start_talk(pl)
	say(best, opts[_rng.randi() % opts.size()])

# ---------------------------------------------------------------- rádio da polícia
const KIND_NAME := {"sedan": "SEDÃ", "hatch": "HATCH", "suv": "SUV", "pickup": "PICAPE", "sport": "ESPORTIVO", "super": "SUPERCARRO", "van": "VAN", "offroad": "JIPE", "taxi": "TÁXI", "police": "VIATURA ROUBADA", "moto": "MOTO", "bus": "ÔNIBUS", "truck": "CAMINHÃO", "boat": "BARCO", "plane": "AVIÃO", "heli": "HELICÓPTERO"}

func _color_name(c: Color) -> String:
	if c.s < 0.22:
		return "BRANCO" if c.v > 0.8 else ("PRATA" if c.v > 0.55 else ("CINZA" if c.v > 0.25 else "PRETO"))
	var h := c.h * 360.0
	if h < 15.0 or h >= 340.0: return "VERMELHO"
	if h < 45.0: return "LARANJA"
	if h < 70.0: return "AMARELO"
	if h < 165.0: return "VERDE"
	if h < 255.0: return "AZUL"
	if h < 290.0: return "ROXO"
	return "ROSA"

func _place(p: Vector3) -> String:
	var w2 = main.world2
	if p.distance_to(main.city.hospital_pos) < 70.0:
		return "perto do HOSPITAL"
	if p.distance_to(main.city.police_pos) < 70.0:
		return "na frente da DELEGACIA"
	if w2 and w2.sea_dist(p.x, p.z) > -60.0:
		return "no MAR" if w2.sea_dist(p.x, p.z) > 4.0 else "perto da PRAIA"
	if p.x < -250.0 and absf(p.z) < 70.0:
		return "no AEROPORTO"
	if absf(p.x) < 120.0 and absf(p.z) < 120.0:
		return "no CENTRO"
	return "na zona " + _dir_name(Vector3(p.x, 0, p.z))

func _dir_name(v: Vector3) -> String:
	# norte = −Z, leste = +X (mapa grande)
	if absf(v.z) > absf(v.x):
		return "NORTE" if v.z < 0.0 else "SUL"
	return "LESTE" if v.x > 0.0 else "OESTE"

func _police_tick(dt: float) -> void:
	_radio_show = maxf(0.0, _radio_show - dt)
	_panel.visible = _radio_show > 0.0
	if _panel.visible:
		_panel.queue_redraw()
	var wv: int = main.wanted
	if wv > _last_wanted and wv > 0:
		_radio(["Central para todas as unidades: suspeito procurado, nível %d!" % wv, "Atenção, unidades: ocorrência %s." % _place(_pp()), "Nível %d de alerta. Câmbio." % wv][_rng.randi() % 3])
		_radio_t = _rng.randf_range(8.0, 12.0)
	_last_wanted = wv
	if wv <= 0 or main.combat.dead:
		return
	_radio_t -= dt
	if _radio_t > 0.0:
		return
	_radio_t = _rng.randf_range(9.0, 15.0)
	var pol = main.police
	var pl = main.player
	var opts: Array = []
	if pol.knows:
		var v: Vector3 = pl.vehicle.get("linear_velocity") if (pl.vehicle and pl.vehicle.get("linear_velocity") != null) else (pl.vehicle.velocity if pl.vehicle else pl.velocity)
		v.y = 0.0
		if v.length() > 3.0:
			opts.append("Suspeito seguindo para o %s, %s!" % [_dir_name(v), _place(_pp())])
		else:
			opts.append("Suspeito parado %s. Cerquem a área!" % _place(_pp()))
		if pl.vehicle:
			var c = pl.vehicle
			var kn: String = KIND_NAME.get(str(c.get("variant")) if c.get("variant") not in [null, ""] else str(c.kind), "VEÍCULO")
			var col: Color = c.get("paint_c") if c.get("paint_c") != null else Color.GRAY
			opts.append("Suspeito num %s %s. Cuidado!" % [kn, _color_name(col)])
		elif str(main.combat.weapon) != "fist":
			opts.append("Suspeito a pé e ARMADO! Atirem se necessário.")
		else:
			opts.append("Suspeito a pé, vamos pegar ele!")
	else:
		opts.append("Perdemos o suspeito de vista. Vasculhando a área.")
		opts.append("Alguém tem visual do suspeito? Câmbio.")
	if wv >= 3:
		opts.append("Central: mandando a SWAT!")
	if wv >= 4:
		opts.append("Águia 1, helicóptero a caminho!")
	if wv >= 5:
		opts.append("O EXÉRCITO assumiu a ocorrência!")
	_radio(opts[_rng.randi() % opts.size()])

func _pp() -> Vector3:
	var pl = main.player
	return pl.vehicle.global_position if pl.vehicle else pl.global_position

var _fx_p: AudioStreamPlayer
var _crk_p: AudioStreamPlayer
var _sq_in: AudioStreamWAV
var _sq_out: AudioStreamWAV
var _rfx_text := ""
var _rfx_t := -1.0         # atraso entre o chiado e a fala
var _rfx_talk := false
func _radio(text: String) -> void:
	_radio_msg = text
	_radio_show = 5.5
	var key := "police_%d" % (_rng.randi() % 5)
	# Em perseguições/direção, evita chamar o serviço TTS do Android (pode bloquear o frame).
	# O rádio continua funcionando com os clipes pré-sintetizados.
	if tts_voice != "" and use_tts and _tts_safe():
		_fx_p.stream = _sq_in
		_fx_p.volume_db = -6.0
		_fx_p.play()
		_rfx_text = text
		_rfx_t = 0.32
		return
	if clips.has(key):
		_radio_p.stream = clips[key]
		_radio_p.volume_db = -3.0
		_radio_p.play()

## legenda do rádio da polícia, pequena, no topo da tela
func _draw_radio() -> void:
	var a := clampf(_radio_show / 0.5, 0.0, 1.0)
	var f := ThemeDB.fallback_font
	var w := 430.0
	# topo, no centro (embaixo do botão de pausa): não cobre minimapa, velocímetro nem botões
	var o := Vector2(_panel.get_viewport_rect().size.x * 0.5 - w * 0.5, 104.0)
	var full := f.get_string_size(_radio_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var lines := 1 if full <= w - 16.0 else 2
	var box := Rect2(o, Vector2(w, 30.0 + 21.0 * lines))
	_panel.draw_rect(box, Color(0.02, 0.04, 0.1, 0.65 * a))
	var blink := 1.0 if fmod(Time.get_ticks_msec() / 1000.0, 0.6) < 0.3 else 0.35
	_panel.draw_circle(o + Vector2(12, 13), 5, Color(1.0, 0.15, 0.15, a * blink))
	_panel.draw_circle(o + Vector2(26, 13), 5, Color(0.2, 0.45, 1.0, a * (1.35 - blink)))
	_panel.draw_string(f, o + Vector2(38, 18), "RÁDIO DA POLÍCIA", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.6, 0.75, 1.0, a))
	_panel.draw_multiline_string(f, o + Vector2(8, 40), _radio_msg, HORIZONTAL_ALIGNMENT_LEFT, w - 16.0, 16, 2, Color(0.9, 0.95, 1.0, a))

# ---------------------------------------------------------------- síntese ("embromation" por humor)
static func babble(job: Dictionary) -> AudioStreamWAV:
	var mood: String = job.mood
	var fem: bool = job.fem
	var V := [[800.0, 1200.0, 2700.0], [480.0, 850.0, 2600.0], [340.0, 750.0, 2500.0], [520.0, 1750.0, 2600.0], [310.0, 2250.0, 3000.0]]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(job.seed)
	var f0b := (rng.randf_range(195.0, 235.0) if fem else rng.randf_range(100.0, 130.0))
	var syl_d := Vector2(0.09, 0.15)
	var nsyl := rng.randi_range(5, 8)
	var rise := 0.0      # contorno da frase
	var vib := 0.04
	var gain := 1.0
	match mood:
		"angry":
			f0b *= 1.15
			syl_d = Vector2(0.08, 0.13)
			rise = -0.35
			gain = 1.2
		"scared":
			f0b *= 1.45
			syl_d = Vector2(0.07, 0.11)
			rise = 0.25
			vib = 0.09
		"chat":
			rise = 0.15 if rng.randf() < 0.5 else -0.15
		"police":
			nsyl = rng.randi_range(9, 13)
			syl_d = Vector2(0.08, 0.12)
			rise = -0.1
	var syl := []
	var t := 0.08 if mood == "police" else 0.02
	for s in nsyl:
		var d := rng.randf_range(syl_d.x, syl_d.y)
		syl.append({"t": t, "d": d, "v": rng.randi_range(0, 4), "c": rng.randf() < 0.7, "k": float(s) / nsyl})
		t += d
		if mood == "police" and s == nsyl / 2:
			t += 0.12
	var dur := t + (0.18 if mood == "police" else 0.08)
	var n := int(dur * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	var st := [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0]]
	var ph := 0.0
	var nb := 0.0
	var si := 0
	for i in n:
		var tt := i / SR
		while si < syl.size() - 1 and tt > syl[si].t + syl[si].d:
			si += 1
		var sy: Dictionary = syl[si]
		var lt: float = (tt - sy.t) / sy.d
		var inside: bool = lt >= 0.0 and lt <= 1.0
		var f0: float = f0b * (1.0 + rise * (sy.k - 0.5) * 2.0 + (0.25 if mood == "angry" and sy.k < 0.2 else 0.0)) * (1.0 + vib * sin(tt * 11.0))
		ph += f0 / SR
		var g := fmod(ph, 1.0)
		var src := ((0.5 - 0.5 * cos(PI * g / 0.6)) if g < 0.6 else cos(PI * (g - 0.6) / 0.8)) * 2.0 - 0.6
		nb += 0.6 * ((rng.randf() * 2.0 - 1.0) - nb)
		var cons: bool = sy.c and lt < 0.22
		var env := 0.0
		if inside:
			env = minf(1.0, lt / 0.12) * minf(1.0, (1.0 - lt) / 0.2)
		var exc := nb * 0.9 if cons else src + nb * (0.25 if mood in ["scared", "angry"] else 0.08)
		var s2 := 0.0
		var fv: Array = V[sy.v]
		for j in 3:
			var fa: float = fv[j] * (1.13 if fem else 1.0)
			var r := exp(-PI * [80.0, 100.0, 150.0][j] / SR)
			var w := TAU * fa / SR
			var yv: float = (1.0 - r) * exc + 2.0 * r * cos(w) * st[j][0] - r * r * st[j][1]
			st[j][1] = st[j][0]
			st[j][0] = yv
			s2 += yv * [1.0, 0.6, 0.25][j]
		out[i] = s2 * env
	var mx := 0.001
	for v in out:
		mx = maxf(mx, absf(v))
	for i in n:
		out[i] = tanh(out[i] / mx * (1.4 * gain)) * 0.85
	if mood == "police":
		# rádio: banda estreita + chiado no começo e no fim ("kshh")
		var lp := 0.0
		var hp := 0.0
		for i in n:
			lp += 0.4 * (out[i] - lp)
			hp += 0.05 * (lp - hp)
			var tt2 := i / SR
			var sq := 0.0
			if tt2 < 0.07 or tt2 > dur - 0.15:
				sq = (rng.randf() * 2.0 - 1.0) * 0.35
			out[i] = clampf((lp - hp) * 1.8 + sq + (rng.randf() * 2.0 - 1.0) * 0.03, -1.0, 1.0)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(out[i], -1.0, 1.0) * 30000.0))
	var wv := AudioStreamWAV.new()
	wv.format = AudioStreamWAV.FORMAT_16_BITS
	wv.mix_rate = int(SR)
	wv.data = data
	return wv


# ---------------------------------------------------------------- efeito de rádio na voz do aparelho
func _radio_fx_tick(dt: float) -> void:
	if _rfx_t >= 0.0:
		_rfx_t -= dt
		if _rfx_t < 0.0:
			_tts_say(_rfx_text, "police", 0.0, 0, true)
			_rfx_talk = true
			_crk_p.volume_db = -17.0
			_crk_p.play()
			_rfx_t = -1.0
			_talk_wait = 0.4
		return
	if _rfx_talk:
		_talk_wait -= dt
		if _talk_wait <= 0.0 and not DisplayServer.tts_is_speaking():
			_rfx_talk = false
			_crk_p.stop()
			_fx_p.stream = _sq_out
			_fx_p.volume_db = -6.0
			_fx_p.play()
var _talk_wait := 0.0

## chiado de abertura (ruído em faixa de rádio + bipe) ou de fechamento (bipe duplo + "kssh")
func _squelch(out: bool) -> AudioStreamWAV:
	var sr := 16000
	var n := int(sr * (0.42 if out else 0.3))
	var data := PackedByteArray()
	data.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 77 if out else 55
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / sr
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.35
		hp = lp - hp * 0.0
		var v := 0.0
		if out:
			# bipe duplo 1,4 kHz e depois o chiado
			if t < 0.07 or (t > 0.1 and t < 0.17):
				v += sin(TAU * 1400.0 * t) * 0.45
			if t > 0.18:
				v += lp * 0.7 * (1.0 - (t - 0.18) / 0.24)
		else:
			v += lp * 0.65 * clampf(1.0 - t / 0.22, 0.0, 1.0)
			if t > 0.2 and t < 0.28:
				v += sin(TAU * 1050.0 * t) * 0.4
		var s16 := int(clampf(v, -1.0, 1.0) * 26000.0)
		data.encode_s16(i * 2, s16)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = sr
	w.data = data
	return w

## chiado de fundo do rádio (laço): ruído abafado com estalos
func _crackle() -> AudioStreamWAV:
	var sr := 16000
	var n := sr * 2
	var data := PackedByteArray()
	data.resize(n * 2)
	var r := RandomNumberGenerator.new()
	r.seed = 91
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.5
		lp2 += (lp - lp2) * 0.2
		var v := (lp - lp2) * 0.5
		if r.randf() < 0.002:
			v += r.randf_range(-0.8, 0.8)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 22000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = sr
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w
