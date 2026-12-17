# rulesEngine
rules engine prolog

## Desarrollo en Codespaces

Abre el repositorio en GitHub Codespaces y espera a que se construya el contenedor.
El contenedor instala SWI-Prolog, Python 3 y OpenSpiel, además de JAX, Flax,
Chex, Optax y Orbax Checkpoint. El entrenamiento self-play descrito abajo usa
el motor Prolog del proyecto y JAX/Flax/Optax; no importa ni usa OpenSpiel.
Los paquetes Python quedan en un entorno virtual que se activa automáticamente
mediante `PATH`.

En la terminal, inicia SWI-Prolog con `swipl` y sal con `halt.`. Si cambias la
configuración o el Dockerfile del contenedor, reconstruye el Codespace desde la
paleta de comandos con **Codespaces: Rebuild Container**.

## Motor de reglas (MVP)

El motor admite hechos ground, reglas con varias premisas, encadenamiento hacia delante hasta que no se deriven hechos nuevos y consultas que pueden devolver variables. Las premisas se comprueban en orden; usa `test(Goal)` para condiciones Prolog como comparaciones aritméticas.

Esta primera versión está pensada para reglas que derivan un conjunto finito de hechos; todavía no incluye negación ni prioridades de reglas.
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

Para enfrentar dos agentes que eligen al azar entre las acciones legales:

```sh
swipl -q -s examples/random_tic_tac_toe.pl
```

## Acceso desde Python

El cliente `python.GameEngine` mantiene un proceso SWI-Prolog abierto y usa un
protocolo JSON Lines local, sin dependencias Python externas. Requiere que
`swipl` esté disponible en el `PATH`. Por ahora expone las operaciones del
tres en raya: crear una partida, consultar acciones y jugador, jugar, consultar
el tablero y obtener el estado o resultado.

Desde la raíz del repositorio, ejecuta el ejemplo con:

```sh
python3 -m examples.python_random_agents
```

También se puede usar directamente:

```python
from python import GameEngine

with GameEngine() as engine:
    engine.create_tic_tac_toe("partida", ["alice", "bob"])
    acciones = engine.available_actions("partida")
    engine.play("partida", acciones[0]["cell"])
    print(engine.board("partida"))
```

Las excepciones del motor Prolog se propagan como `PrologEngineError`. Para
ejecutar las pruebas del cliente:

```sh
python3 -m unittest discover -s tests -p 'test_*.py'
```

### Entrenamiento self-play con el juego Prolog

`examples.train_prolog_self_play` entrena una red neuronal de política/valor
mediante self-play. Ambos lados usan la misma red; el tablero, las jugadas
legales y el resultado de cada partida los proporciona el motor Prolog mediante
`python.GameEngine`. Este entrenamiento no importa ni llama a OpenSpiel.

Desde la raíz del repositorio, ejecuta:

```sh
python3 -m examples.train_prolog_self_play --steps 10 --games-per-step 16
```

El modelo y las métricas se guardan en `checkpoints/prolog_self_play`. Se puede
seleccionar otra ruta con `--path`.
El módulo anterior `examples.train_openspiel_alpha_zero` se conserva como alias
compatible y ejecuta este mismo entrenamiento Prolog, sin importar OpenSpiel.

### Integración opcional con OpenSpiel

`python.openspiel_tic_tac_toe` registra el juego `prolog_tic_tac_toe` en
PySpiel. Cada estado guarda el historial de jugadas y consulta a Prolog para
reconstruir el tablero, las acciones legales y el resultado. Esto permite que
OpenSpiel clone estados durante su búsqueda sin depender de un único estado
mutable de Prolog. Como cada transición vuelve a reproducir el historial a
través de un proceso SWI-Prolog, esta integración prioriza reutilizar las
reglas sobre el rendimiento; la búsqueda MCTS y el entrenamiento serán mucho
más lentos que con el Tic-Tac-Toe nativo de OpenSpiel.

Esta integración es independiente del entrenamiento self-play anterior. Para
cargar el juego en código propio, importa `python.openspiel_tic_tac_toe` antes
de llamar `pyspiel.load_game("prolog_tic_tac_toe")`; la importación registra el
juego.
