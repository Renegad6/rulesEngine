// Reglas del Tres en Raya (Tic Tac Toe) — formato Electrum
// Electrum = Alloy + lógica temporal sobre traces de estados.
// Fichero de texto plano (extensión .als, el formato fuente de Alloy/Electrum).
//
// Modela el juego como una secuencia de estados (State) ordenados mediante
// util/ordering, que es la base sobre la que Electrum añade operadores
// temporales como always, eventually, next, once, historically.

open util/ordering[State]

// ---------- Entidades estáticas del tablero ----------

sig Cell {}
one sig C1, C2, C3, C4, C5, C6, C7, C8, C9 extends Cell {}

abstract sig Player {}
one sig X, O extends Player {}

// ---------- Estado del juego en cada instante ----------

sig State {
    mark: Cell -> lone Player,   // marca en cada celda; ninguna = celda vacía
    turn: Player,                // jugador que debe mover
    winner: lone Player          // ganador al terminar; ninguno = activo o empate
}

fact Init {
    no first.mark
    first.turn = X
    no first.winner
}

-- El jugador p gana en el estado s si completa alguna de las 8 líneas
-- ganadoras (3 filas, 3 columnas, 2 diagonales) con su marca.
pred won[s: State, p: Player] {
    (s.mark[C1] = p and s.mark[C2] = p and s.mark[C3] = p)
    or (s.mark[C4] = p and s.mark[C5] = p and s.mark[C6] = p)
    or (s.mark[C7] = p and s.mark[C8] = p and s.mark[C9] = p)
    or (s.mark[C1] = p and s.mark[C4] = p and s.mark[C7] = p)
    or (s.mark[C2] = p and s.mark[C5] = p and s.mark[C8] = p)
    or (s.mark[C3] = p and s.mark[C6] = p and s.mark[C9] = p)
    or (s.mark[C1] = p and s.mark[C5] = p and s.mark[C9] = p)
    or (s.mark[C3] = p and s.mark[C5] = p and s.mark[C7] = p)
}

-- El tablero está completamente lleno
pred full[s: State] {
    all c: Cell | some s.mark[c]
}

// ---------- Transición entre estados ----------

-- De cada estado (excepto el último) se llega al siguiente con una jugada legal:
-- solo se juega mientras la partida no haya terminado (sin ganador y sin llenar);
-- el jugador del turno elige una celda vacía, coloca su marca y pasa al otro jugador.
-- El ganador es p si p acaba de completar una línea, none en caso contrario (empate o sigue).
fact Step {
    all s: State - last |
        no s.winner
        and all p: Player | s.turn = p =>
            some c: Cell |
                no s.mark[c]
                and next[s].mark = s.mark + c -> p
                and next[s].turn in Player - p
                and (won[next[s], p] => next[s].winner = p)
                and (not won[next[s], p] => next[s].winner = none)
}

// ---------- Propiedades verificables (Electrum / Alloy) ----------

-- Una vez que hay ganador, se conserva en todos los estados posteriores del trace.
assert WinnerPersists {
    all s: State | some s.winner =>
        all t: State | t in s.^(next) => some t.winner
}
check WinnerPersists for 10

-- Ejecución de ejemplo: generar traces válidos del tres en raya.
run {} for 10
