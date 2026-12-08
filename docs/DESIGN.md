    # Bloop's Star Snack — Game Design Document (one page)

    **Genre:** top-down arcade collector · **Engine:** Godot 4 · **Session length:** ~1 minute

    ## Original character
    **Bloop** is a small, round forest blob with a sprout on its head. Bloop glows faintly
    in the dark and snacks on fallen stars. Art is placeholder (flat shapes drawn in code),
    designed to be swapped for final art later.

    ## Audience
    Beginners and casual players aged 8+; anyone learning game development. Rules are
    readable at a glance, the session is one minute long, and failure is cheap (instant
    restart with one key).

    ## Goal
    Bloop is hungry! Collect **10 stars before the 60-second timer runs out**, while
    avoiding the patrolling spikes in the meadow.

    ## Rules
    - The meadow contains stars (collectibles) and spikes (hazards) that patrol up/down or left/right.
    - Touching a star: **+1 star**, a new star appears somewhere else, "+1 ★" pops up.
    - Touching a spike: **−1 life** and 1.5 s of invulnerability (Bloop blinks). You have **3 lives**.
    - **Win:** collect 10 stars. **Lose:** 0 lives or the timer reaches 0.

    ## Controls
    | Action | Keys |
    |---|---|
    | Move Bloop | Arrow keys (Godot `ui_*` defaults) |
    | Restart (after win/lose) | Space / Enter |

    ## Core loop
    Spot a star → dodge spikes → grab star → score goes up, field changes → repeat under
    time pressure → win at 10 stars or lose → instant restart.

    ## Screens & feedback states
See `docs/sketch_main_screen.png` and `docs/sketch_feedback_states.png`.
    - **Main screen:** HUD (stars / lives / time) on top, play field below.
    - **Collect:** "+1 ★" popup message.
    - **Hit:** red screen flash + "Ouch! −1 ♥" + blinking invulnerability.
    - **End:** win (gold "YOU WIN") or lose (red "GAME OVER") panel with restart hint.

    ## Scope note (prototype)
    One mechanic only: risk/reward collecting under time pressure. Placeholder art,
    one scene, three short scripts (~150 lines total).
