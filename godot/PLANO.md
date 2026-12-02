# Plano do Crazy Thief Dude (versão Godot)

Plano combinado com o usuário depois do Lote 23 (build 63, `b95770b6`). **Nada daqui foi feito ainda.**
Cada item é feito aos poucos, em lotes pequenos, testando no celular antes de seguir.
Responder sempre em português. Os detalhes técnicos do que já existe estão no `CLAUDE.md` (parágrafo da fatia Godot).

## Como trabalhar (aprovado pelo usuário)

- Seguir também as observações do Claude: cada item em **etapas pequenas**, testando no celular entre elas (ex.: no item 1, primeiro só o personagem do jogador, depois pedestres/polícia, depois carros).
- Se aparecerem erros em lugares sem relação com a mudança, **antecipar a parte técnica (item 5)** — separar o `main.gd` em módulos.

## Passo 0 — Lote 24 (FEITO no build seguinte ao 63; ver CLAUDE.md "Lote 24")

Relato do usuário jogando o build 63. Ordem: **bugs → ajustes simples → coisas novas** (se ficar grande, dividir em 24a/24b para testar no meio).

**Bugs**
- **Moto cai em toda curva** — provável causa: `main._moto_tip_tick` (Lote 23) confunde a inclinação da curva com moto tombada (`basis.y.y < 0,55`). Só valer parada/quase deitada no chão.
- **Ônibus**: dá para atravessar o vidro da frente (limite do corredor em `_bus_ride_tick`) e o jogador em pé é **atropelado dentro do ônibus** (`main._car_vs_player` não ignora o ônibus em que ele está).
- **Sair do barco = fica nadando em cima** (o `player.swimming` considera o mar embaixo; precisa respeitar o convés/`ride`).
- **Barcos/jet-skis flutuando dentro da base militar** (rotas/pontos de barco antigos ficaram dentro da base nova no noroeste).
- **Ilhotas só pelo mar**: remover as pontes norte e leste até as ilhotas (manter a ponte sul da ilha original e a rua z=−400 até ela) e as rotas de `BRIDGE_ROUTES` que iam para elas.

**Ajustes simples**
- Som **abafado debaixo d'água** (filtro no áudio com a câmera submersa).
- **Tubarão e baleia** mais lentos e matando em **3 mordidas** (não 1).
- **Remover o tubarão gigante com cena** (`sea.gd` `_squid_*`/boca gigante): o veículo para, afunda e vêm **vários tubarões** atacar.
- **Remover o guincho** (`incidents.call_tow`/`tows`, guincho dos casos de atropelamento); carro capotado/carcaça volta a sumir fora da vista.
- **Mirar com o arpão debaixo d'água** (mira/câmera submersa).

**Coisas novas**
- **Paraquedas**: abre ao pular de avião/helicóptero ou cair de altura, desce devagar, guiável pelo analógico, comprável. Pose simples agora; bonita no item 1.
- **Base militar de verdade**: soldados patrulhando; roubar/matar lá dentro = **5★ na hora**; cabanas, hangar menor, veículos militares (jipe, caminhão, tanque estacionado) e um **prédio de comando** pequeno e detalhado (estilo delegacia).
- **Dano por peça em avião/helicóptero**: asa → rola e cai; cauda/rotor de cauda → helicóptero gira descontrolado; hélice → perde potência.

**Deixar para o item 1:** cair na água em ragdoll — agora só corrigir o comportamento (fica na água e começa a nadar, não "levanta do chão"); a animação exclusiva de se recompor na água vem com o esqueleto novo. Bugs de corpo/pose/roupa/ragdoll também esperam o item 1.

## Ordem das atualizações (definida pelo usuário)

1. **Visual e animação**
2. **Som e vida**
3. **Variedade de gente**
4. **O que fazer com o dinheiro**
5. **Parte técnica**
6. **História** (campanha abaixo)
7. **Otimização completa e polimento**

## 1. Visual e animação

- **Carregamento** (abertura/morte/fim de missão) acelerado e ombro do corpo novo fechado (build seguinte ao 75).
- **Etapa 1a FEITA**: corpo de pele contínua com `Skeleton3D` só no jogador (ver CLAUDE.md).
- **Etapa 1b FEITA**: o mesmo corpo em pedestres/polícia/gangues/soldados/motoristas (cores por shader, malhas compartilhadas). 
- **Etapa 1c FEITA**: corrida, curvas, parado vivo, aterrissagem, queda longa, natação e recuperação na água. 
- **Etapa 1d FEITA**: carros com faróis/lanternas/grade/retrovisores/frisos/caixas de roda/limpadores/escapamento e rodas torneadas (mesmo gerador, sem custo de draw call). 
- **Etapa 1e FEITA**: clima (chuva com rua molhada, neblina de manhã, tempestade com raios e mar agitado, aderência menor no molhado, opção em Configurações). **Item 1 concluído.**

- Personagem com **esqueleto e animações de verdade** (andar, correr, pular, entrar/sair do carro, atirar, nadar, cair, levantar), no lugar do corpo de cápsulas.
  - Risco alto: mexe em ragdoll (`humanoid.ragdoll`, `ragmuscle.gd`), roupas (`humanoid.build` ex), ferimentos/gore, sentar em veículo (`seat_pos`, `seat_npc`), natação, poses do celular (`arm_pose`) e LOD (`set_far`).
  - Fazer em etapas: **só o jogador → testar → pedestres e polícia → testar**.
- **Carros** com modelos 3D melhores (low-poly bem feito) no lugar dos gerados por código (`carmodel.gd`/`vehmodel.gd`), mantendo dano por peça, portas, tuning e motoristas.
- **Clima**: chuva com rua molhada, neblina de manhã, tempestade no mar (o ciclo dia/noite já existe em `daynight.gd`).

## 2. Som e vida

- **Etapa 2a FEITA**: rádio nos carros (5 estações com músicas geradas, locutor e legendas) e música dinâmica (perseguição/praia). 
- **Etapa 2b FEITA**: falas dos NPCs com balão (xingar, socorro, mãos para cima, ligação, roubo de carro, batida, testemunha, comentários da roupa) e rádio da polícia com legenda. **Item 2 concluído** (música dinâmica a pé foi retirada a pedido do usuário).

- **Rádio nos carros**: estações e locutor gerado.
- Mais **falas de NPCs** (xingar, pedir socorro, comentar a roupa) e **rádio da polícia** ("suspeito indo para o norte").
- **Música dinâmica**: tensão em perseguição, calma na praia.

## Lote 25 (correções e pedidos do teste do Build 91)
- **25a FEITO**: natação submersa, chuva vista de dentro, festa some na chuva, guarda-chuva, vozes faladas (TTS), praia sem buraco, táxi sem listra, pés no assoalho, GPS pelas ruas, minimapa limpo, sirene ao descer, ragdoll de policial, atropelamento (caixa, amassado, sangue no carro), sangue realista, moto explodida, falta de ar, 190/192, carona em cima.
- **25b FEITO**: asa quebra em prédio/poste e cai, destroço explodido cai girando, cerca do aeroporto tomba com física, semáforos com onda verde e postes quebráveis, telhados das casas e pedestres fora dos quintais. (Pedido do usuário: **não adicionar crianças**.)
- **25c FEITO**: polícia sai da delegacia (ou de longe, fora da vista), bloqueios na estrada e cerco, carros-fortes do exército e tanques chegando, caça abatido volta em ~15 s, soco com alvo travado, esquiva e nocaute (tela amarela/vermelha).
- **25d FEITO**: AMMU★NATION com personalização (cores, 6 pinturas especiais, mira telescópica, silenciador que esconde da polícia, pente estendido).
- **25e FEITO**: via expressa elevada atravessando a cidade (norte–sul, rampas para as ruas de casas e a avenida do sul), túnel norte–sul por baixo da cidade, serra com relevo, pinheiros, riacho, trilhas, pontezinhas e mirante; ilhotas com morro, mata densa e caverna escondida dentro do morro. (Mapa maior não foi preciso para encaixar o túnel; fica para depois se o usuário quiser.)

## 3. Variedade de gente

- **FEITO (Lote 26)**: tipos de corpo (homem, mulher, forte, magro, mulher forte), penteados (curto, comprido, coque, rabo de cavalo, careca), idosos (grisalhos, curvados, mais lentos, alguns de bengala), roupas de trabalho (médico, enfermeira, gari com vassoura, segurança, operário de capacete e colete) e cachorros (com dono na coleira e de rua; latem, fogem de tiros/explosões). **Sem crianças** (pedido do usuário).

## 4. O que fazer com o dinheiro

- ✅ **Imóveis à venda** (placa "VENDE-SE"): apartamento no terraço, casa de praia na ilha do sul, galpão-garagem para 6 carros. Cada um vira ponto de save, de começar o jogo e garagem. *(Lote 28a)*
- ✅ **Negócios**: oficina do Tio, lanchonete e loja 24h *(Lote 28a)* e boate *(Lote 28b)*.
  - Rendem **$ por dia de jogo**; o dinheiro é buscado no cofre do negócio.
  - **Eventos** de vez em quando: gangue ataca (defender) ou assalto (perseguir).
- ✅ **Coleções**: relíquias escondidas, carros raros escondidos, fotos de lugares com o celular *(Lote 28b)*.
- ✅ Outros lugares para entrar: boate com dança *(Lote 28b)*; academia (força/fôlego), quadra de basquete com mini-jogo, posto de gasolina (assalto e bombas que explodem) e trem elevado com 3 estações *(Lote 29b)*; trem em anel pela cidade toda com 4 estações e quadra grátis com alambrado *(Lote 30)*.
- Save com mais coisas do mundo: imóveis, negócios, progresso.

## 5. Parte técnica

- Separar o `main.gd` (mais de 5 mil linhas) em módulos menores. Se surgirem erros em lugares sem relação com a mudança, **antecipar este item**.
- Teste de desempenho direto no celular do usuário (FPS e o que pesa) para guiar o item 7.
- Lembrete: os testes da sessão são só no PC, com renderização por software (`run7.sh`, vistas `--view=`).

## 6. História — campanha (aprovada pelo usuário)

**Premissa:** o **Dude** sai da cadeia sem nada. O **Tio Bigode** (dono da oficina, amigo da família) dá abrigo na casa segura em troca de favores. A cidade é dividida entre a **gangue Verde** e a **gangue Rosa**, e a polícia está comprada por alguém de cima. O Dude quer subir de ladrão de rua a dono da cidade e descobrir quem armou a prisão dele.

### Ato 1 — Ladrão de rua (só a cidade liberada)
1. **Liberdade** (tutorial): sair da delegacia, ir à casa segura, pegar o carro na garagem. Ensina dirigir, minimapa e salvar dormindo.
2. **Primeiro serviço**: roubar um carro específico estacionado e levar à oficina do Tio. Ensina roubo (vidro/mixa) e oficina.
3. **Lição de rua**: assaltar a loja 24h com a pistola que o Tio dá, fugir de 2★ e usar a máscara. Ensina procurado, zona amarela e máscara.
4. **Racha da verdade**: o Tio aposta em você; precisa ficar em 1º. Libera a **ponte norte** e a ilhota norte.

### Ato 2 — Entre duas gangues (libera ilhotas e aeroporto)
5. **Recado da Verde**: entregar drogas em 3 pontos com policial patrulhando.
6. **Recado da Rosa**: eliminar um alvo numa festa no terraço. **Escolha moral**: matar ou deixar fugir (muda quem ajuda no final).
7. **O cofre**: invadir o esconderijo da gangue escolhida (ou da outra), abrir o cofre (senha ou explosivo) e aguentar as ondas.
8. **Tesouro afundado**: mapa do cofre leva ao baú no fundo do mar da ilhota leste. Exige roupa de mergulho e arpão; tubarão no caminho. Libera a **ponte leste**.
9. **Pista privada**: invadir o aeroporto (rampa escondida ou portão) e roubar um avião com carga. Descobre que quem armou foi o **Delegado Vargas**.

### Ato 3 — Contra a polícia (libera armas pesadas e a base)
10. **Prova**: fotografar com o celular o Vargas recebendo dinheiro de uma gangue, sem ser visto (furtivo, distância, máscara).
11. **Fuga do hospital**: o Tio leva um tiro e está no hospital com a polícia chegando; tirá-lo pelo heliponto ou pela escada.
12. **Arsenal**: roubar a base do exército (helicóptero de ataque ou caça).
13. **Final — Cidade sem dono**: invadir a delegacia e enfrentar o Vargas no telhado, com 5★ e o exército atrás. **Dois finais** conforme a escolha da missão 6 (gangue aliada ajuda ou termina sozinho).

**Pós-jogo:** cidade toda liberada, gangues aliadas/inimigas permanentes, missões repetíveis, o Tio entrega os negócios.

### Como aparece na tela
- Marcador **"★" amarelo** no mapa para a missão da história (separado das paralelas).
- **Cena de abertura curta** por missão (câmera de cinema + faixas pretas + diálogo em legenda; o sistema de cinema já existe em `ui.cinematic`/`main.cine_cam`).
- **Telefonemas** pelo celular (`phone.gd`): o Tio liga para passar a próxima missão.
- **Áreas travadas** com aviso ("Ponte em obras — volte depois") até liberar.
- Progresso salvo: missão atual, escolhas, o que está liberado.

### Decisões do usuário
- Nomes: **Dude, Tio Bigode, Delegado Vargas** (aprovados).
- Tom **misturado**: algumas missões sérias (crime, traição, o Vargas, Fuga do hospital, Final) e outras zoeira/engraçadas (ex.: Primeiro serviço, Lição de rua, Racha da verdade, Recado da Verde, Tesouro afundado). Diálogos com humor nas leves e drama nas pesadas.
- Campanha feita **por atos**: Ato 1 → testar no celular → Ato 2 → testar → Ato 3.

## 7. Otimização completa e polimento

- Medir no celular e atacar o que mais pesa (CPU de física/IA, draw calls, sombras).
- Polir: bugs restantes, sons, textos, menus, transições.
