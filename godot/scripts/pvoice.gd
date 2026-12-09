extends Node
## Lote 47 — falas gravadas do protagonista (pasta `voice/`, MP3 originais, sem alteração).
## - Uma voz por vez (1 AudioStreamPlayer): uma fala de prioridade maior pode cortar uma menor;
##   igual ou menor é descartada (nada de fila: evita falas atrasadas fora de contexto).
## - Sorteio por "saco embaralhado" em cada categoria: todas as falas saem antes de repetir e
##   nunca a mesma duas vezes seguidas (inclusive na troca de saco).
## - Tempo de espera por categoria + tempo mínimo global entre falas (sem loop em batida contínua,
##   queda ou dano em sequência).
## - Carregamento em segundo plano (ResourceLoader em thread) depois que o jogo abriu; até o
##   arquivo ficar pronto a fala é simplesmente pulada (nunca trava o quadro).

const DIR := "res://voice/"
# prioridade: 3 alta (queda, dano forte) · 2 média (batidas, roubos, polícia) · 1 normal (minijogos) · 0 baixa (parado)
const CATS := {
	"fall": {"pri": 3, "cd": 6.0, "files": ["AUD-20261208-WA0012", "AUD-20261208-WA0013", "AUD-20261208-WA0014", "AUD-20261208-WA0015"]},
	"hurt": {"pri": 3, "cd": 7.0, "files": ["AUD-20261208-WA0016", "AUD-20261208-WA0017", "AUD-20261208-WA0018", "AUD-20261208-WA0019", "AUD-20261208-WA0020", "AUD-20261208-WA0021"]},
	"crash_npc": {"pri": 2, "cd": 6.0, "files": ["AUD-20261208-WA0025", "AUD-20261208-WA0027", "AUD-20261208-WA0028"]},
	"crash_wall": {"pri": 2, "cd": 6.0, "files": ["AUD-20261208-WA0026", "AUD-20261208-WA0034"]},
	"police": {"pri": 2, "cd": 25.0, "files": ["AUD-20261209-WA0005", "AUD-20261209-WA0006", "AUD-20261209-WA0007"]},
	"steal_rare": {"pri": 2, "cd": 4.0, "files": ["AUD-20261209-WA0003", "AUD-20261209-WA0004"]},
	"rob_npc": {"pri": 2, "cd": 8.0, "files": ["AUD-20261208-WA0029", "AUD-20261208-WA0030"]},
	"steal_npc": {"pri": 2, "cd": 8.0, "files": ["AUD-20261208-WA0022", "AUD-20261208-WA0023", "AUD-20261208-WA0024"]},
	"steal_empty": {"pri": 2, "cd": 8.0, "files": ["AUD-20261209-WA0000", "AUD-20261209-WA0001", "AUD-20261209-WA0002"]},
	"mg_hit": {"pri": 1, "cd": 3.5, "files": ["AUD-20261208-WA0031", "AUD-20261208-WA0032", "AUD-20261208-WA0033"]},
	"mg_miss": {"pri": 1, "cd": 3.5, "files": ["AUD-20261208-WA0034", "AUD-20261208-WA0035", "AUD-20261208-WA0036"]},
	"idle": {"pri": 0, "cd": 90.0, "files": ["AUD-20261208-WA0037"]},
}
const GLOBAL_GAP := 2.2       # segundos de silêncio mínimo entre o fim de uma fala e a próxima
const IDLE_AFTER := 45.0      # parado (a pé, sem tocar em nada) por esse tempo = fala de tédio

var main: Node
var volume := 1.0             # Configurações → Volume da voz
var _p: AudioStreamPlayer
var _cur_pri := -1
var _next_ok := 0.0           # relógio (s) em que uma nova fala pode começar
var _cat_t := {}              # categoria → relógio em que libera de novo
var _bag := {}                # categoria → índices restantes
var _last := {}               # categoria → último arquivo tocado
var _streams := {}            # caminho → AudioStream
var _pending: Array = []      # caminhos pedidos ao ResourceLoader
var _clock := 0.0
var _start_t := 4.0           # começa a carregar 4 s depois de abrir (não disputa o carregamento)
var _idle_t := 0.0
var _idle_spoken := false
var _last_pos := Vector3.INF
var log_lines: Array = []     # testes: o que tocou / foi barrado

func setup(m: Node) -> void:
	main = m
	process_mode = Node.PROCESS_MODE_ALWAYS
	_p = AudioStreamPlayer.new()
	_p.bus = "Master"
	add_child(_p)
	_p.finished.connect(func():
		_cur_pri = -1
		_next_ok = _clock + GLOBAL_GAP)

func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	if _p and _p.playing:
		_p.volume_db = _db()

func _db() -> float:
	return linear_to_db(maxf(0.0005, volume)) + 2.0

func _path(f: String) -> String:
	return DIR + f + ".mp3"

## pede todos os arquivos ao carregador em segundo plano (1,1 MB de MP3 no total)
func _request_all() -> void:
	var seen := {}
	for c in CATS:
		for f in CATS[c].files:
			var p := _path(f)
			if seen.has(p):
				continue
			seen[p] = true
			if ResourceLoader.exists(p):
				if ResourceLoader.load_threaded_request(p) == OK:
					_pending.append(p)

func _process(dt: float) -> void:
	_clock = Time.get_ticks_msec() / 1000.0
	if _start_t > 0.0:
		_start_t -= dt
		if _start_t <= 0.0:
			_request_all()
	# recolhe o que já terminou de carregar (sem bloquear)
	if not _pending.is_empty():
		for p in _pending.duplicate():
			var st := ResourceLoader.load_threaded_get_status(p)
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				_streams[p] = ResourceLoader.load_threaded_get(p)
				_pending.erase(p)
			elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				_pending.erase(p)
	if main != null and not get_tree().paused:
		_idle_tick(dt)

## pede uma fala; devolve true se tocou
func say(cat: String) -> bool:
	if not CATS.has(cat) or main == null:
		return false
	if main.get("director") != null and main.director.active:
		return false
	_clock = Time.get_ticks_msec() / 1000.0
	var info: Dictionary = CATS[cat]
	var pri: int = info.pri
	if _cat_t.get(cat, 0.0) > _clock:
		_note(cat, "espera da categoria")
		return false
	if _p.playing:
		if pri <= _cur_pri:
			_note(cat, "voz %d tocando" % _cur_pri)
			return false
	elif _clock < _next_ok and pri < 3:
		_note(cat, "intervalo global")
		return false
	var f := _pick(cat)
	var st = _streams.get(_path(f))
	if st == null:
		_note(cat, "ainda carregando")
		return false
	_p.stop()
	_p.stream = st
	_p.volume_db = _db()
	_p.play()
	_cur_pri = pri
	_cat_t[cat] = _clock + float(info.cd)
	_note(cat, "TOCOU " + f)
	return true

func _pick(cat: String) -> String:
	var files: Array = CATS[cat].files
	if files.size() == 1:
		return files[0]
	var bag: Array = _bag.get(cat, [])
	if bag.is_empty():
		bag = files.duplicate()
		bag.shuffle()
		# na virada do saco: a primeira nunca é a última que tocou
		if bag[0] == _last.get(cat, ""):
			bag.append(bag.pop_front())
	var f: String = bag.pop_front()
	_bag[cat] = bag
	_last[cat] = f
	return f

func _note(cat: String, why: String) -> void:
	if main and main.get("shot_view") != "" and main.shot_view != null:
		log_lines.append("%s:%s" % [cat, why])

## parado muito tempo: a pé, sem se mexer, sem menu, sem estrela, sem minijogo
func _idle_tick(dt: float) -> void:
	var pl = main.player
	if pl == null:
		return
	var pp: Vector3 = pl.global_position
	var moved: bool = _last_pos == Vector3.INF or pp.distance_to(_last_pos) > 0.15
	_last_pos = pp
	var busy: bool = pl.vehicle != null or main.combat.dead or main.wanted > 0 or main.hud.joy.length() > 0.1 \
		or (main.places != null and main.places.in_minigame())
	if moved or busy:
		_idle_t = 0.0
		_idle_spoken = false
		return
	_idle_t += dt
	if _idle_t > IDLE_AFTER and not _idle_spoken:
		_idle_spoken = true        # uma vez por "parada"; volta a valer depois que se mexer
		say("idle")

## testes: simula o jogador parado há muito tempo
func idle_force() -> void:
	_idle_t = IDLE_AFTER + 1.0
	_idle_spoken = false
	say("idle")

# ---------------------------------------------------------------- ganchos dos eventos do jogo
var _hp_t := 0.0
## dano no jogador (setter de main.hp): só pancada importante (≥ 9 de uma vez)
func damage(amount: float) -> void:
	if amount >= 9.0 and not main.combat.dead:
		say("hurt")

func minigame(good: bool) -> void:
	say("mg_hit" if good else "mg_miss")

## batida do carro do jogador: decide se foi em outro veículo ou em parede/árvore/poste
var _car_hit_t := -10.0
func car_hit_vehicle(rel: float) -> void:
	_car_hit_t = _clock
	if rel >= 7.0:
		say("crash_npc")

func car_crash(dv: float) -> void:
	if dv < 8.0:
		return
	# o evento de batida carro×carro chega junto: espera um instante para não falar duas coisas
	var t0 := _clock
	get_tree().create_timer(0.12).timeout.connect(func():
		if _car_hit_t < t0 - 0.3:
			say("crash_wall"))

## estrela: só quando ACENDE (0 → 1+); subir de 1 para 2 não fala
func wanted_changed(old: int, now: int) -> void:
	if old == 0 and now > 0:
		say("police")
