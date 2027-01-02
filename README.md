# rulesEngine
rules engine prolog

## Desarrollo en Codespaces

Abre el repositorio en GitHub Codespaces y espera a que se construya el contenedor.
El contenedor instala SWI-Prolog, Python 3 y OpenSpiel, además de JAX, Flax,
Chex, Optax y Orbax Checkpoint para el entrenador AlphaZero. También incluye
el verificador de modelos Electrum (Java), disponible como `electrum` en el
`PATH`. Los paquetes Python
quedan en un entorno virtual que se activa automáticamente mediante `PATH`.

En la terminal, inicia SWI-Prolog con `swipl` y sal con `halt.`. Si cambias la
configuración o el Dockerfile del contenedor, reconstruye el Codespace desde la
paleta de comandos con **Codespaces: Rebuild Container**.

## Motor de reglas (MVP)

El motor admite hechos ground, reglas con varias premisas, encadenamiento hacia delante hasta que no se deriven hechos nuevos y consultas que pueden devolver variables. Las premisas se comprueban en orden; usa `test(Goal)` para condiciones Prolog como comparaciones aritméticas y `not(Goal)` para negación estratificada. Una premisa negada debe quedar ground al evaluarse, por lo que sus variables deben ligarse en premisas anteriores.

El motor rechaza ciclos de dependencias negativas. `test/1` es opaco para el análisis de estratos y debe reservarse para condiciones puras que no consulten hechos del motor. Las altas positivas amplían el cierre derivado sin borrar conclusiones; retirar un hecho usado por una regla, añadir uno usado bajo negación o cambiar reglas invalida el cierre afectado y lo reconstruye de forma diferida.
Registrar una regla idéntica más de una vez no crea duplicados.

Ejecuta el ejemplo con:

```sh
swipl -q -s examples/basic.pl
```

Debería mostrar `Clientes VIP: [alice]`. Para ejecutar las pruebas:

```sh
swipl -q -g run_tests -t halt tests/*.pl
```

## Motor de partidas de mesa

`board_game.pl` construye un modelo genérico de partidas sobre los hechos del
motor de inferencias. Una partida comienza en estado `waiting`; al iniciarla,
el primer jugador toma el turno 1. El orden de jugadores se repite por rondas.
Las acciones se guardan como hechos inmutables con el turno, su número dentro
del turno y el jugador que las realizó. Se puede finalizar con `winner(Player)`
o `draw`.

Ejecuta el ejemplo de partidas con:

```sh
swipl -q -s examples/board_game.pl
```

```prolog
?- create_game(chess, [alice, bob]),
   start_game(chess),
   current_player(chess, Player),
   record_action(chess, move(e2, e4)),
   advance_turn(chess),
   current_player(chess, NextPlayer).
Player = alice,
NextPlayer = bob.
```

Los hechos de partidas también se pueden usar directamente en reglas
personalizadas. Por ejemplo, `[game_action(Game, _, _, Player, _)]` puede ser
una premisa para inferir propiedades de los jugadores. `remove_fact/1` permite
al motor retirar un hecho ground concreto al actualizar estado mutable.

Cada `GameId` debe ser único dentro de la base de conocimiento. `clear_knowledge_base/0`
borra todas las partidas además de las reglas y hechos de la aplicación.

El reloj de simulación es independiente del turno lógico: cada acción registrada
avanza un tick; `advance_turn/1` solo cambia el turno. El jugador actual se
determina por el turno, no por el contador de ticks.

El motor base conserva un historial por partida en hechos
`engine_event(GameId, Tick, Sequence, Type, Data)`. Registra automáticamente las
altas y bajas de hechos base y los hechos derivados que tengan el `GameId` como
primer argumento; los derivados se registran con el tipo `fact_derived`.
Las derivaciones ya registradas no se duplican y la retirada de un hecho derivado
se maneja por recálculo, no como un evento de retirada.
`board_game` añade eventos semánticos como acciones registradas, cambios de
turno y finalización. Las reglas pueden consultar
`engine_event/5` como cualquier otro hecho, y `game_events/2` devuelve el historial
ordenado. Los eventos son inmutables hasta `clear_knowledge_base/0`; el reloj no
se puede reiniciar mientras haya historial, para mantener los ticks monotónicos.

`board_game:available_actions(GameId, Actions)` es la consulta común para todos
los juegos. El motor obtiene el jugador y turno actuales y usa `infer/1` para
consultar acciones derivadas con la forma
`legal_action(GameId, Turn, Player, Action)`. Cada juego define sus propias
reglas para derivar esos hechos; el motor no depende de la lógica particular
del juego.

## Tres en raya basado en reglas

`tic_tac_toe.pl` implementa un tres en raya de dos jugadores. Las jugadas
disponibles, la aceptación de una jugada, la actualización del tablero, el
cambio de turno, la victoria y el tablero lleno se derivan con reglas del motor
de inferencia. `play/2` registra una solicitud; el motor la acepta solo si la
regla de jugada legal se cumple.

Ejecuta el ejemplo con:

```sh
swipl -q -s examples/tic_tac_toe.pl
```

```prolog
?- create_game(partida, [alice, bob]),
   board_game:available_actions(partida, Actions),
   play(partida, 5),
   current_player(partida, Player).
Actions = [play(partida, 1), play(partida, 2), ..., play(partida, 9)],
Player = bob.
```

Las casillas se numeran del 1 al 9, de izquierda a derecha y de arriba abajo.
`game_result/2` devuelve `winner(Player)` o `draw` cuando la partida termina.

### Prototipo de tres en raya dirigido por eventos

`tic_tac_toe_event_sourced.pl` es un prototipo aislado: el evento `start` deriva
el primer turno y el tablero inicial; cada evento `play(Cell)` incluye el ID de
juego y turno, y desencadena en cascada la validación, la nueva versión del
tablero, la victoria o el empate y, si corresponde, el siguiente turno. Las
reglas se ordenan por dependencias y versiones, no por efectos secundarios de
ejecución. El tres en raya existente no se reemplaza con este prototipo.

Ejecuta sus pruebas con:

```sh
swipl -q -s tests/tic_tac_toe_event_sourced_tests.pl -g run_tests -t halt
```

La regla de empate usa `not/1` sobre un predicado positivo que resume si hay
ganador. La cascada deriva un candidato a siguiente turno positivamente; la API
comprueba primero si hay resultado terminal y no ofrece acciones en ese caso.
Así evita introducir una dependencia negativa recursiva entre turnos. Las
condiciones `test/1` restantes son cálculos puros. La invalidación por retirada
o negación todavía reconstruye el cierre completo, no solo las conclusiones
afectadas.

Para enfrentar dos agentes que eligen al azar entre las acciones legales:

```sh
swipl -q -s examples/random_tic_tac_toe.pl
```

## Acceso desde Python

El cliente `python.GameEngine` mantiene un proceso SWI-Prolog abierto y usa un
protocolo JSON Lines local, sin dependencias Python externas. Requiere que
`swipl` esté disponible en el `PATH`. Toda la API del cliente y de
`python_bridge.pl` es genérica: catálogo (`available_games`), metadatos
(`game_info`), reconstrucción por historial (`replay_game` y
`replay_game_for_player`), acciones legales (`available_actions`), reinicio
(`reset`) y, cuando el juego la implementa, estado incremental
(`initial_state`, `apply_move` y `state_snapshot`).

La API incremental devuelve una lista de strings con el estado (por ejemplo,
`["empty", ..., "player_0"]` para tres en raya). `apply_move` recibe una casilla
de 1 a 9 y devuelve el nuevo estado; `state_snapshot` devuelve la observación,
el jugador actual (`-4` cuando la partida terminó), las acciones legales como
índices de 0 a 8, el carácter terminal y los retornos. El adaptador OpenSpiel
usa esta API para mantener el estado sin rejugar el historial cuando el juego
la implementa y es de información perfecta y determinista; si no, reconstruye
el estado aplicando el historial. `prolog_tic_tac_toe` la implementa;
`letters_from_whitechapel` no y usa la reconstrucción por historial.

Para obtener un snapshot filtrado para un jugador, usa
`GameEngine.replay_game_for_player(game_id, instance_id, moves, viewer)`. En
juegos de información imperfecta, la respuesta incluye solo la observación de
ese jugador, no las observaciones privadas de sus rivales.

Desde la raíz del repositorio, ejecuta el ejemplo con:

```sh
python3 -m examples.python_random_agents
```

También se puede usar directamente:

```python
from python import GameEngine

with GameEngine() as engine:
    games = engine.available_games()
    snapshot = engine.replay_game(games[0], "partida", [])
    print(snapshot["legal_actions"])
```

Las excepciones del motor Prolog se propagan como `PrologEngineError`. Para
ejecutar las pruebas del cliente:

```sh
python3 -m unittest discover -s tests -p 'test_*.py'
```

### Entrenamiento automático de juegos Prolog con OpenSpiel

`python.openspiel_game` convierte proveedores del registro Prolog en juegos
OpenSpiel secuenciales de dos jugadores y suma cero. El adaptador selecciona el
tipo OpenSpiel según información perfecta/imperfecta y azar determinista/
explícito. Cada proveedor define la codificación numérica de sus observaciones
y acciones; en juegos imperfectos, los tensores de observación son específicos
del jugador y el historial de información no incluye las acciones ocultas del
rival.

`examples.train_openspiel` selecciona el entrenador a partir de los metadatos:
AlphaZero para juegos deterministas de información perfecta y una política
directa REINFORCE para juegos estocásticos o de información imperfecta. Antes
de empezar, registra la decisión en una línea de log. La política directa juega
self-play con una red compartida por ambos jugadores; cada decisión usa solo la
observación del jugador actual y enmascara las acciones ilegales. Los nodos de
azar siguen las probabilidades declaradas por el juego.

Lista los juegos registrados y entrena uno por ejecución:

```sh
python3 -m examples.train_openspiel --list-games
python3 -m examples.train_openspiel \
    --game-id letters_from_whitechapel --episodes 1000
python3 -m examples.train_openspiel \
    --game-id prolog_tic_tac_toe --steps 10
```

El catálogo incluye `prolog_tic_tac_toe` y
`letters_from_whitechapel`. Este último codifica las acciones de Jack e
investigadores y sus observaciones privadas desde `whitechapel_game.pl`;
el selector elige REINFORCE por su información imperfecta.
`prolog_tic_tac_toe` selecciona AlphaZero.
Los modelos se guardan bajo `checkpoints/prolog_openspiel/<game-id>`:
`policy.msgpack` y `training_config.json` para REINFORCE. El parámetro
`--episodes` controla las partidas de self-play; `--steps` controla las
iteraciones de AlphaZero.

El entrenador AlphaZero también se puede ejecutar por separado con
`examples.train_openspiel_alpha_zero`; ese comando solo admite juegos
deterministas de información perfecta y conserva la opción
`--resume-checkpoint N`. Si el motor registra varios juegos, `--game-id` es
obligatorio. Guarda un checkpoint con número propio en cada paso para evitar
que los actores lean un checkpoint temporal mientras se está sobrescribiendo.

Para incorporar otro juego, sus reglas Prolog también deben publicar el contrato
de `prolog_game_registry`: `game_metadata/2` declara el ID, jugadores, tamaño
de acciones, forma del tensor de observación y propiedades del juego;
`game_snapshot/4` reconstruye el estado para un historial de acciones y devuelve
la observación numérica, el jugador actual, acciones legales como índices
enteros, estado terminal y retornos. El tensor devuelto debe ser una lista plana
de tamaño igual al producto de `observation_shape`; los índices de acción van de
0 a `num_distinct_actions - 1`, y `current_player` es el índice del jugador
actual (`-1` para azar, `-4` cuando la partida terminó). Para información
imperfecta, incluye `observations` en el mismo orden que `players`; en nodos de
azar, incluye `chance_outcomes`. `returns` contiene un valor por jugador en el
mismo orden que `players`. Importa el módulo proveedor nuevo desde
`python_bridge.pl`. Para usar la API incremental, el proveedor además define
`prolog_game_registry:initial_state/2`, `prolog_game_registry:apply_move/5` y
`prolog_game_registry:state_snapshot/3`; el adaptador solo las usa en juegos de
información perfecta y determinista en los que las tres funcionan. AlphaZero
requiere partidas secuenciales de dos jugadores,
información perfecta, suma cero y recompensas terminales; los juegos con
información imperfecta necesitan un algoritmo OpenSpiel compatible.

La búsqueda MCTS repite el historial de jugadas en Prolog para los juegos sin
API incremental, por lo que el entrenamiento puede ser lento; los juegos que la
implementan, como `prolog_tic_tac_toe`, mantienen el estado directamente. El
adaptador mantiene una caché LRU de hasta 4096 snapshots por proceso,
identificados por juego, instancia e historial, para reutilizar estados
repetidos durante la búsqueda.

### Jugar contra agentes Python

El motor Prolog sigue siendo la autoridad para las reglas, el estado y las
acciones legales. Puedes jugar desde la terminal contra minimax:

```sh
python3 -m examples.play_prolog_game \
    --game-id prolog_tic_tac_toe --player-0 human --player-1 minimax
```

Los jugadores pueden ser `human`, `minimax` o `alphazero`. Para usar la red,
indica el directorio del juego que contiene `config.json` y los checkpoints:

```sh
python3 -m examples.play_prolog_game \
    --game-id prolog_tic_tac_toe \
    --player-0 human --player-1 alphazero \
    --weights checkpoints/<entrenamiento>/prolog_tic_tac_toe
```

Puedes usar cualquier combinación de agentes en ambos lados. Minimax realiza
búsqueda alfa-beta usando estados y acciones legales reconstruidos por Prolog;
en tres en raya reutiliza posiciones repetidas con una tabla de transposiciones.
En juegos grandes, la búsqueda completa puede tardar mucho.
