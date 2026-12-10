extends Node
## Central coordinator for game mode and high-level game state.
## Phase 1: minimal shell only. Gameplay systems are added later by the
## gameplay role; do not put farming, multiplayer, or AI logic here yet.

enum GameMode {
	SINGLE_PLAYER,
	COOP_HOST,
	COOP_CLIENT,
}

var current_mode: GameMode = GameMode.SINGLE_PLAYER
