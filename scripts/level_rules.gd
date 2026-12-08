extends Node
## LevelRules (autoload singleton) — the single source of truth for the
## difficulty curve. All numbers live here so the rules stay in one place
## and the tests can verify them exactly.
##
## PROGRESSION RULES (shown to the player on the start screen and in the
## README — "clear rules" per the task):
##   * Every run starts at Level 1 with 3 lives and 60 seconds on the clock.
##   * Collect the level's star quota (see STAR_QUOTA) to finish the level.
##   * Finishing a level: +1 level, the clock resets to the level's time
##     budget (see TIME_BUDGET), lives carry over, and a 3-second "Level Up"
##     intermission follows. Spikes get a little faster each level.
##   * Clear Level 3 => YOU WIN.
##   * Lose all 3 lives OR run out of time => GAME OVER.
##   * Score = stars collected, plus a +1 time bonus per second left on the
##     clock at the moment the final level is cleared.

const LEVEL_COUNT := 3

## Stars needed to clear each level (index 0 => Level 1).
const STAR_QUOTA := [10, 12, 14]
## Clock budget per level, in seconds.
const TIME_BUDGET := [60.0, 55.0, 50.0]
## Spike count per level.
const SPIKE_COUNT := [5, 6, 8]
## Spike patrol speed at level 1 and the step per level (px/s).
const SPIKE_BASE_SPEED := 60.0
const SPIKE_SPEED_STEP := 12.0
## Player speed at level 1 and the step per level (px/s).
const PLAYER_BASE_SPEED := 240.0
const PLAYER_SPEED_STEP := 12.0
## Score awarded per second left when the game is won.
const TIME_BONUS_PER_SECOND := 1
## Seconds of the "Level Up!" intermission between levels.
const INTERMISSION := 3.0

const START_LIVES := 3


static func star_quota(level: int) -> int:
	assert(level >= 1 and level <= LEVEL_COUNT)
	return STAR_QUOTA[level - 1]


static func time_budget(level: int) -> float:
	assert(level >= 1 and level <= LEVEL_COUNT)
	return TIME_BUDGET[level - 1]


static func spike_count(level: int) -> int:
	assert(level >= 1 and level <= LEVEL_COUNT)
	return SPIKE_COUNT[level - 1]


static func spike_speed(level: int) -> float:
	return SPIKE_BASE_SPEED + SPIKE_SPEED_STEP * float(level - 1)


static func player_speed(level: int) -> float:
	return PLAYER_BASE_SPEED + PLAYER_SPEED_STEP * float(level - 1)


static func is_last_level(level: int) -> bool:
	return level == LEVEL_COUNT
