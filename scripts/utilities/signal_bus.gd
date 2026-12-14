extends Node
## Central place for cross-system signals.
## Signal names and argument types are agreed in the project specification.
## Phase 1: declarations only. Emitters/listeners are added by their owners.

signal inventory_updated
signal money_changed(new_amount: int)
signal day_changed(new_day: int)
signal time_changed(new_time: String)
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal ai_response_received(peer_id: int, response: String)
