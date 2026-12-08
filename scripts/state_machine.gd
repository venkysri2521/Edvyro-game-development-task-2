class_name StateMachine
extends RefCounted
## An explicit, table-driven finite state machine for the game flow.
##
## Every state change in the game MUST go through transition(). The
## TRANSITIONS table below is the single source of truth for what is
## allowed; anything not in the table is rejected (returns false, state
## unchanged, rejected_count incremented) so gameplay code can never put
## the game into an impossible combination like "paused AND losing".
##
## States:
##   START    title screen, no player in the field
##   PLAYING  a run is in progress (timer ticks, input matters)
##   PAUSED   run frozen mid-flight (tree paused), resume keeps everything
##   WIN      the run was completed (all levels cleared)
##   LOSE     the run ended badly (0 lives or time out)

signal transitioned(from_state: int, to_state: int, event: String)

enum State { START, PLAYING, PAUSED, WIN, LOSE }

## from -> { event -> to }. Read as: "while in `from`, event `event`
## may move the machine to `to`". Everything else is an invalid transition.
const TRANSITIONS: Dictionary = {
	State.START: {
		"start_game": State.PLAYING,
	},
	State.PLAYING: {
		"pause": State.PAUSED,
		"win": State.WIN,
		"lose": State.LOSE,
	},
	State.PAUSED: {
		"resume": State.PLAYING,
		"restart": State.PLAYING,
		"quit_to_title": State.START,
	},
	State.WIN: {
		"restart": State.PLAYING,
		"quit_to_title": State.START,
	},
	State.LOSE: {
		"restart": State.PLAYING,
		"quit_to_title": State.START,
	},
}

const HISTORY_LIMIT := 32

var state: int = State.START
var rejected_count := 0
## Most recent transitions, oldest first (for debugging and tests).
var history: Array[String] = []


func can(event: String) -> bool:
	"""True if `event` is a legal transition from the current state."""
	return TRANSITIONS[state].has(event)


func transition(event: String) -> bool:
	"""Request a state change. Returns true if it was accepted.

	Invalid requests are refused, never crash, and never mutate state:
	rapid or spammy input can only ever produce the transitions listed
	in TRANSITIONS."""
	if not can(event):
		rejected_count += 1
		push_warning("StateMachine: rejected '%s' in state %s" % [event, state_name()])
		return false
	var from := state
	state = TRANSITIONS[state][event]
	history.append("%s-%s->%s" % [state_name(from), event, state_name(state)])
	if history.size() > HISTORY_LIMIT:
		history.pop_front()
	transitioned.emit(from, state, event)
	return true


func is_start() -> bool:
	return state == State.START


func is_playing() -> bool:
	return state == State.PLAYING


func is_paused() -> bool:
	return state == State.PAUSED


func is_win() -> bool:
	return state == State.WIN


func is_lose() -> bool:
	return state == State.LOSE


func state_name(s := -1) -> String:
	if s == -1:
		s = state
	match s:
		State.START:
			return "START"
		State.PLAYING:
			return "PLAYING"
		State.PAUSED:
			return "PAUSED"
		State.WIN:
			return "WIN"
		State.LOSE:
			return "LOSE"
	return "UNKNOWN"
