# Bloop's Star Snack

A tiny original arcade game made for the EdVyro Game Development tasks,
built in Godot 4 with placeholder art. TASK-2 adds predictable state
management, level progression, pause/restart behavior, and local
persistence on top of the TASK-1 core loop.

## Play
1. Install **Godot 4.x** (free, godotengine.org).
2. Open the Godot project manager → **Import** → choose `project.godot`.
3. Press **F5** (or the Play button) to run.

## Controls
| Action | Keys |
|---|---|
| Move Bloop | Arrow keys |
| Start / resume / confirm | Enter, Space |
| Pause / resume | P or Esc |
| Restart run (from pause, win, lose) | R |
| Quit to title screen | Q |
| Toggle sound | M |

## Rules (clear and published in-game)
- Every run starts at **Level 1** with **3 lives** and **60 seconds** on the clock.
- Collect the level's star quota to clear it: **10 / 12 / 14 stars** across levels 1–3.
- Clearing a level: the clock resets to that level's budget (**60 / 55 / 50 s**),
  lives carry over, and a 3-second "Level Up" intermission follows.
- Each level adds more spikes (**5 / 6 / 8**) and makes them a little faster
  (+12 px/s per level); Bloop also gets slightly faster (+12 px/s per level).
- Touching a spike: **−1 life** plus 1.5 s of blinking invulnerability.
- **Win:** clear Level 3. **Lose:** 0 lives or the timer reaching 0.
- **Score:** 1 point per star, plus a **+1 per second left** time bonus on winning.

## What's in this repo
| File | Purpose |
|---|---|
| `scripts/state_machine.gd` | Table-driven finite state machine (all legal transitions in one dictionary) |
| `scripts/main.gd` | Game manager: wires the FSM to gameplay, HUD, overlay screens |
| `scripts/level_rules.gd` | Single source of truth for the difficulty curve (quotas, budgets, speeds) |
| `scripts/save_data.gd` | Persistence autoload — saves ONLY best score, best level, sound flag |
| `scripts/sound_manager.gd` | Pooled SFX player that respects the sound setting |
| `scripts/player.gd`, `star.gd`, `spike.gd` | Core loop behaviours (pause-aware) |
| `sfx/*.wav` | 7 tiny synthesized sound effects |
| `tests/test_game.gd` | Headless test suite (133 checks) — see below |
| `docs/DESIGN.md` | One-page design doc from TASK-1 |
| `art/` | Placeholder sprites (player, star, spike, background) |

## How this maps to the TASK-2 checklist

### 1. Start, playing, paused, win, lose, restart states
The game is always in exactly one state of `StateMachine.State`:
`START → PLAYING ⇄ PAUSED → WIN | LOSE → (restart) PLAYING or (quit) START`.

Every state change goes through `fsm.transition(event)` and is validated
against a transition table (`TRANSITIONS` in `state_machine.gd`) — the
single source of truth. Restart is modelled as a **guarded transition**
(PAUSED/WIN/LOSE --restart--> PLAYING) that resets every run variable,
not a separate state, because the game is never "in" restarting; it's an
edge. Pause uses Godot's tree pause: gameplay nodes are PROCESS_MODE_PAUSABLE,
the game manager is ALWAYS (so menus and the sound toggle keep working),
and the FSM guards stop the clock and all gameplay events.

### 2. Scoring, difficulty, level progression with clear rules
Score = stars collected (+1 each), plus a time bonus on winning
(+1 per second left on the final level's clock). The whole difficulty
curve lives in `level_rules.gd` as constants — quotas, clocks, spike
counts and speeds per level — and the rules are shown to the player on
the title screen and in the README above.

### 3. Persist only appropriate local settings or high scores
`save_data.gd` stores **exactly three values** in `user://save.json`:
`best_score`, `best_level` (the level reached in the best run), and
`sound_enabled`. Nothing else — no run-in-progress snapshots, no
checkpoints, no analytics. A run is ~2 minutes; losing it on purpose
keeps restarts honest. The loader validates and clamps every field, so a
corrupt or hand-edited save file falls back to defaults instead of
crashing. On the web export this maps to the browser's localStorage.

### 4. Tests (optional portfolio upgrade: rapid clicks, invalid transitions, reset)
`tests/test_game.gd` runs headlessly against the real scene and autoloads:

```
godot --headless --path . -s tests/test_game.gd
```

It covers (133 checks): the full legal transition walk; **invalid
transitions** (pause while paused, start while paused, win/lose from
title, unknown events — all refused, counted, never crash); **rapid
input** (30 bursts of every gameplay key pressed in the same frame, plus
60 rapid pause/resume toggles — the state must stay valid and the game
playable afterwards); pause really freezing the clock; level progression
and scoring (quotas, intermissions, time bonus); **reset behavior**
(restart from WIN / LOSE / PAUSED wipes score, lives, level and clock);
and persistence (records kept, worse runs don't lower them, sound flag
saved, corrupt file fallback, value clamping, and that the save file
contains only the three allowed keys).

The suite caught two real bugs during development: a missing
`is_win()`/`is_lose()` helper that crashed the input handler, and an
invulnerability timer that kept running down while the game was paused.

## Getting your one proof link
Push this folder to a **GitHub repository** and submit the repo URL
(enable *Settings → Pages* if you also export an HTML5 build and want it
playable in the browser). Alternatively, export to HTML5
(**Project → Export → Web**) and upload the zip to **itch.io** as a
browser game, then submit the itch.io page link. Either way, one link
contains everything: the work and the short explanation (this README).
