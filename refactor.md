## Aggiornamento README: inserire il piano di refactor

### Summary
- Aggiornare il `README.md` in root con una nuova sezione dedicata al refactor.
- Riportare il piano già definito, senza modifiche tecniche al codice.

### Key Changes
- Aggiungere nel README una sezione (es. `## Refactor Plan`) con:
  - obiettivo della modularizzazione;
  - struttura target `lib/src/` per feature;
  - regole di dipendenza tra `TickUpGame`, componenti e overlay;
  - test plan (analyze + smoke test + regressioni);
  - assunzioni (no cambi funzionali, no nuove librerie/architetture).
- Mantenere il README conciso, in inglese o italiano coerente (consiglio inglese per allineamento naming codice).

### Proposed README Content
```md
## Refactor Plan: Logical modularization of the RPG minigame (no behavior changes)

### Summary
- Goal: split `lib/main.dart` into feature-based modules while preserving gameplay.
- Scope: modularization only.
- Constraints: no functional changes to timer, spawn, input, collisions, puzzles, overlays.

### Target Structure (`lib/src/`)
- `app/`: Flutter bootstrap (`TickUpApp`, `GameWidget` overlay map)
- `game/`: `TickUpGame` + shared config
- `features/player/`: player component and movement/animation logic
- `features/enemies/`: zombie component
- `features/pickups/`: ticket and heart components
- `features/crates/`: crate component and puzzle trigger
- `features/puzzles/`:
  - `models/`: `PuzzleType`, `MathPuzzleData`, `WiresPuzzleData`, `MemoryPuzzleData`
  - `ui/`: `PuzzleOverlay`, `PuzzleTimerBadge`
- `features/ui/`: `GameOverOverlay`

### Dependency Rules
- `TickUpGame` remains the central orchestrator.
- Components interact with game state through `gameRef`.
- Overlays read/write puzzle state via `TickUpGame`.
- No new state management layer in this iteration.

### Test Plan
- Run `flutter analyze` with no new warnings/errors.
- Smoke test: movement (WASD/arrows), attack (`P`), crate interaction (`E`), restart (`N`).
- Regression checks:
  - match timer and game over flow unchanged
  - puzzle freeze behavior unchanged
  - rewards/penalties unchanged
  - collisions unchanged
  - overlay open/close and focus restore unchanged

### Assumptions
- No gameplay/balance/UI changes.
- No new dependencies.
- No architecture migration (e.g. Bloc/Riverpod) in this phase.
```

### Assumptions
- File target: `README.md` in repository root.
- Existing generic README sections possono rimanere, con il nuovo piano aggiunto sotto.
