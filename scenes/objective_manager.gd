extends Node

signal objectives_updated

var primary_objective: Dictionary = {}
var secondary_objectives: Array[Dictionary] = []

func set_primary_objectives(title: String, description: String) -> void:
	primary_objective = {
		"title": title,
		"description": description,
		"completed": false
	}
	objectives_updated.emit()

func add_secondary_objective(title: String, description: String) -> void:
	secondary_objectives.append({
		"title": title,
		"description": description,
		"completed": false
	})
	objectives_updated.emit()

func complete_primary_objective() -> void:
	if primary_objective.is_empty():
		return
	
	primary_objective["completed"] = true
	objectives_updated.emit()

func complete_secondary_objective(title: String) -> void:
	for objective in secondary_objectives:
		if objective["title"] == title:
			objective["completed"] = true
			objectives_updated.emit()
			return
