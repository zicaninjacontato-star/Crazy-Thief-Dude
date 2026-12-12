extends RefCounted

## Lote 55: códigos digitados. O jogador digita o nome (sem diferença de acento, maiúscula ou
## pontuação); o código fica desbloqueado para sempre (settings.json) e depois é só ligar/desligar.
## Códigos "de uma vez" (dinheiro, estrelas) viram um botão que aplica de novo.

const LIST := [
	{"id": "god", "name": "Vida infinita", "code": "IMORTAL", "toggle": true},
	{"id": "money", "name": "Dinheiro $1.000.000.000", "code": "Quem Quer Dinheiro?", "toggle": false},
	{"id": "jump", "name": "Super pulo", "code": "Bixo Piruleta", "toggle": true},
	{"id": "speed", "name": "Super velocidade", "code": "Corre Berg!", "toggle": true},
	{"id": "punch", "name": "Super soco", "code": "Porrada Neles!", "toggle": true},
	{"id": "up", "name": "Aumentar nível de procurado", "code": "Vem Tranquilo!", "toggle": false},
	{"id": "down", "name": "Diminuir nível de procurado", "code": "Não vai dar não!", "toggle": false},
	{"id": "boom", "name": "Tiros explosivos", "code": "OLHA A BOMBA!", "toggle": true},
]

var main
var unlocked: Array = []        # ids desbloqueados (salvos nas configurações)
var on := {}                    # id → ligado (códigos de liga/desliga)

func _init(m) -> void:
	main = m

static func norm(s: String) -> String:
	var a := "áàâãäéèêëíìîïóòôõöúùûüçñ"
	var b := "aaaaaeeeeiiiiooooouuuucn"
	var out := ""
	for ch in s.to_lower():
		var i := a.find(ch)
		if i >= 0:
			ch = b[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out

static func find(text: String) -> Dictionary:
	var n := norm(text)
	if n == "":
		return {}
	for c in LIST:
		if norm(c.code) == n:
			return c
	return {}

func load_from(d: Dictionary) -> void:
	unlocked = []
	for id in d.get("codes", []):
		if str(id) not in unlocked:
			unlocked.append(str(id))

func is_on(id: String) -> bool:
	if id == "god":
		return main.god
	return on.get(id, false)

func set_on(id: String, v: bool) -> void:
	if id == "god":
		main.god = v
	else:
		on[id] = v

## digitou um código: desbloqueia (e liga / aplica). Devolve o código ou {} se não existe.
func enter(text: String) -> Dictionary:
	var c := find(text)
	if c.is_empty():
		return c
	var first: bool = c.id not in unlocked
	if first:
		unlocked.append(c.id)
	if c.toggle:
		set_on(c.id, true)
	else:
		apply(c.id)
	return c

func apply(id: String) -> void:
	match id:
		"money":
			main.money += 1000000000
			main.audio.play("cash")
		"up":
			if main.wanted < 5:
				var w: int = main.wanted + 1
				var was: bool = main.ai_ignore
				main.ai_ignore = false
				main.wanted = w
				main.heat = maxf(main.heat, main.HEAT[w])
				if w >= 5:
					main.cop_kills = maxi(main.cop_kills, main.ARMY_COP_KILLS)
				main.ai_ignore = was
				main.police.knows = true
				main.police.on_crime()
		"down":
			if main.wanted > 0:
				var w2: int = main.wanted - 1
				main.wanted = w2
				main.heat = main.HEAT[w2]
				if w2 == 0:
					main.wanted_timer = 0.0

## multiplicadores usados pelo jogador/combate
func jump_mult() -> float:
	return 2.6 if is_on("jump") else 1.0

func speed_mult() -> float:
	return 2.3 if is_on("speed") else 1.0
