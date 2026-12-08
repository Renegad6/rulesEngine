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
swipl -q -g run_tests -t halt tests/rule_engine_tests.pl
```
