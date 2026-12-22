extends Node


signal ship_power_failed
signal ship_power_restored

var kinship_main_power: bool = true
var kinship_emergency_power: bool = true
var kinship_outage_triggered: bool = false
var kinship_undocking_available: bool = false
var kinship_coolant_valve_repaired: bool = false

func trigger_kinship_outage() -> void:
	if kinship_outage_triggered:
		return
	
	kinship_outage_triggered = true
	kinship_main_power = false
	
	ship_power_failed.emit()

func restore_kinship_power() -> void:
	if not kinship_outage_triggered:
		return
	
	if not kinship_coolant_valve_repaired:
		return
	
	if kinship_main_power:
		return
	
	kinship_main_power = true
	kinship_undocking_available = true
	
	ship_power_restored.emit()

func is_room_powered(room: GameRoom) -> bool:
	if room.ship_id == "kinship":
		return kinship_main_power
	
	return true
