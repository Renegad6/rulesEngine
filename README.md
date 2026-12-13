# rulesEngine
rules engine prolog

## Desarrollo en Codespaces

Abre el repositorio en GitHub Codespaces y espera a que se construya el contenedor. En la terminal, inicia SWI-Prolog con `swipl` y sal con `halt.`. Si cambias la configuración o el Dockerfile del contenedor, reconstruye el Codespace desde la paleta de comandos con **Codespaces: Rebuild Container**.

## Motor de reglas (MVP)

El motor admite hechos ground, reglas con varias premisas, encadenamiento hacia delante hasta que no se deriven hechos nuevos y consultas que pueden devolver variables. Las premisas se comprueban en orden; usa `test(Goal)` para condiciones Prolog como comparaciones aritméticas.

Esta primera versión está pensada para reglas que derivan un conjunto finito de hechos; todavía no incluye negación ni prioridades de reglas.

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
