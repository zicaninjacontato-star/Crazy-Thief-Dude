extends Node
## Lote 41b — perfil de CPU por script, com o mínimo de interferência.
## Enquanto ligado, este nó "assume" os callbacks _physics_process/_process de todos os nós com script:
## desliga a chamada automática do motor com set_physics_process(false)/set_process(false) — o que NÃO
## tira o corpo da simulação física, ao contrário de process_mode — e chama cada um na mesma ordem
## (prioridade, depois ordem da árvore), cronometrando com o relógio monotônico. A cada 2 s devolve
## tudo e recoleta (pega quem nasceu/sumiu). O custo do próprio perfil é medido à parte (janelas com e
## sem perfil + calibração do cronômetro) e informado no relatório.
## Limitação: se um script desligar o próprio callback enquanto está "assumido", o perfil continua
## chamando até a próxima recoleta (2 s); nas cenas do teste isso não acontece.

var main: Node
var on := false
var _np: Array = []          # [nó, balde] na ordem em que o motor chamaria (_physics_process)
var _ni: Array = []          # idem _process
var _tp := PackedInt64Array()
var _ti := PackedInt64Array()
var _cp := PackedInt32Array()   # chamadas feitas (física)
var _ci := PackedInt32Array()
var acc := {}                # balde -> {"p": µs, "i": µs, "np": chamadas, "ni": chamadas, "nodes": máx. de nós}
var frames := 0              # quadros de _process enquanto ligado
var steps := 0               # passos de física enquanto ligado
var released := 0            # nós devolvidos porque o próprio jogo religou o callback
var _recol_t := 0
var exclude: Array = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1999999000            # logo depois do marcador de início do perfmon
	process_physics_priority = -1999999000

func start(clear := true) -> void:
	if clear:
		acc.clear()
		frames = 0
		steps = 0
		released = 0
		main._tp_acc.clear()
	on = true
	_collect()

func stop() -> void:
	_flush()
	_release_all()
	on = false

func _bucket(n: Node) -> String:
	var sc = n.get_script()
	var f: String = sc.resource_path.get_file() if sc else n.get_class()
	if main and main.player and (n == main.player.body or (n.get_parent() == main.player)):
		f = "humanoid.gd (jogador)"
	return f

func _collect() -> void:
	_flush()
	_release_all()
	var lp := {}
	var li := {}
	var count := {}
	for n in get_tree().root.find_children("*", "", true, false):
		if n == self or exclude.has(n) or n.get_script() == null:
			continue
		var b := _bucket(n)
		var took := false
		if n.is_physics_processing() and n.has_method("_physics_process"):
			n.set_physics_process(false)
			var pr: int = n.process_physics_priority
			if not lp.has(pr): lp[pr] = []
			lp[pr].append([n, b])
			took = true
		if n.is_processing() and n.has_method("_process"):
			n.set_process(false)
			var pr2: int = n.process_priority
			if not li.has(pr2): li[pr2] = []
			li[pr2].append([n, b])
			took = true
		if took:
			count[b] = count.get(b, 0) + 1
	_np = _ordered(lp)
	_ni = _ordered(li)
	_tp = PackedInt64Array(); _tp.resize(_np.size())
	_ti = PackedInt64Array(); _ti.resize(_ni.size())
	_cp = PackedInt32Array(); _cp.resize(_np.size())
	_ci = PackedInt32Array(); _ci.resize(_ni.size())
	for b in count:
		var e: Dictionary = acc.get(b, {"p": 0, "i": 0, "np": 0, "ni": 0, "nodes": 0})
		e.nodes = maxi(int(e.nodes), int(count[b]))
		acc[b] = e
	_recol_t = Time.get_ticks_msec()

static func _ordered(d: Dictionary) -> Array:
	var ks := d.keys()
	ks.sort()
	var out: Array = []
	for k in ks:
		out.append_array(d[k])
	return out

## soma os tempos das listas atuais nos baldes
func _flush() -> void:
	for i in _np.size():
		var b: String = _np[i][1]
		var e: Dictionary = acc.get(b, {"p": 0, "i": 0, "np": 0, "ni": 0, "nodes": 0})
		e.p += _tp[i]
		e.np += _cp[i]
		acc[b] = e
	for i in _ni.size():
		var b: String = _ni[i][1]
		var e: Dictionary = acc.get(b, {"p": 0, "i": 0, "np": 0, "ni": 0, "nodes": 0})
		e.i += _ti[i]
		e.ni += _ci[i]
		acc[b] = e
	_tp.fill(0); _ti.fill(0); _cp.fill(0); _ci.fill(0)

func _release_all() -> void:
	for it in _np:
		var n = it[0]
		if is_instance_valid(n) and n.is_inside_tree():
			n.set_physics_process(true)
	for it in _ni:
		var n = it[0]
		if is_instance_valid(n) and n.is_inside_tree():
			n.set_process(true)
	_np = []
	_ni = []

func _physics_process(dt: float) -> void:
	if not on:
		return
	steps += 1
	var pdt := get_physics_process_delta_time()
	for i in _np.size():
		var n = _np[i][0]
		if not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion() or not n.can_process():
			continue
		if n.is_physics_processing():        # o jogo religou: o motor já chama; não chamar 2 vezes
			released += 1
			_np[i][0] = null
			continue
		var t0 := Time.get_ticks_usec()
		if n == main:
			main._tp_in = true
			n._physics_process(pdt)
			main._tp_in = false
		else:
			n._physics_process(pdt)
		_tp[i] += Time.get_ticks_usec() - t0
		_cp[i] += 1

func _process(dt: float) -> void:
	if not on:
		return
	frames += 1
	for i in _ni.size():
		var n = _ni[i][0]
		if not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion() or not n.can_process():
			continue
		if n.is_processing():
			released += 1
			_ni[i][0] = null
			continue
		var t0 := Time.get_ticks_usec()
		if n == main:
			main._tp_in = true
			n._process(dt)
			main._tp_in = false
		else:
			n._process(dt)
		_ti[i] += Time.get_ticks_usec() - t0
		_ci[i] += 1
	if Time.get_ticks_msec() - _recol_t > 2000:
		_collect.call_deferred()

## custo do cronômetro por chamada: mede N pares de leitura do relógio + chamada vazia
func calibrate(n := 20000) -> float:
	var d := _Dummy.new()
	var t0 := Time.get_ticks_usec()
	for i in n:
		var a := Time.get_ticks_usec()
		d._physics_process(0.016)
		var _b := Time.get_ticks_usec() - a
	var t1 := Time.get_ticks_usec()
	for i in n:
		d._physics_process(0.016)
	var t2 := Time.get_ticks_usec()
	d.free()
	return maxf(0.0, ((t1 - t0) - (t2 - t1)) / float(n))      # µs por chamada cronometrada

class _Dummy extends Node:
	func _physics_process(_dt: float) -> void:
		pass

## tabela: [balde, ms por quadro (física), ms por quadro (_process), nós, chamadas/quadro física, chamadas/quadro _process]
func table() -> Array:
	_flush()
	var out: Array = []
	var fr := maxi(frames, 1)
	for b in acc:
		var e: Dictionary = acc[b]
		out.append([b, e.p / 1000.0 / fr, e.i / 1000.0 / fr, int(e.nodes), e.np / float(fr), e.ni / float(fr)])
	out.sort_custom(func(x, y): return x[1] + x[2] > y[1] + y[2])
	return out

## seções internas do main.gd (marcas já existentes): M_* = física, P_* = _process
func main_sections() -> Array:
	var out: Array = []
	var fr := maxi(frames, 1)
	for k in main._tp_acc:
		out.append([k, main._tp_acc[k][0] / 1000.0 / fr])
	out.sort_custom(func(x, y): return x[1] > y[1])
	return out
