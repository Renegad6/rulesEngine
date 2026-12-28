// Letters from Whitechapel — formato Electrum
// Modelo simplificado de la lógica del juego.

open util/ordering[State]

sig Circle {}
one sig C1, C2, C3, C4, C5, C6, C7, C8, C9, C10,
        C11, C12, C13, C14, C15, C16, C17, C18, C19, C20 extends Circle {}

sig Crossing {}
one sig X1, X2, X3, X4, X5, X6, X7, X8, X9, X10, X11, X12 extends Crossing {}

abstract sig Player {}
one sig Jack, Investigators extends Player {}

sig State {
    jackPos: Circle,
    hideout: Circle,
    investigatorPos: Crossing -> lone Int,
    night: Int,
    phase: Int,
    winner: lone Player
}

fact Init {
    first.jackPos = C1
    first.hideout = C1
    no first.investigatorPos
    first.night = 1
    first.phase = 0
    no first.winner
}

pred adjacentCircle[a, b: Circle] { a != b }

pred legalMove[s: State, c: Circle] {
    adjacentCircle[s.jackPos, c]
}

fact Step {
    all s: State - last |
        no s.winner =>
        (some c: Circle |
            legalMove[s, c] and
            next[s].jackPos = c and
            next[s].hideout = s.hideout and
            next[s].night = s.night and
            next[s].phase = s.phase and
            next[s].winner = none)
}

assert WinnerPersists {
    all s: State | some s.winner =>
        all t: State | t in s.^(next) => some t.winner
}
check WinnerPersists for 5

run {} for 5