extends Control


const InputResponse = preload("res://scenes/input_response.tscn")
const Response = preload("res://scenes/response.tscn")



@export var max_lines_remembered := 30

@onready var glow = $Settings/SettingsControl/Glow
@onready var history_rows = $TextEditorGUI/GUI/MarginContainer/Rows/GameInfo/Scroll/HistoryRows
@onready var scroll = $TextEditorGUI/GUI/MarginContainer/Rows/GameInfo/Scroll
@onready var command_processor: Node = $CommandProcessor
@onready var room_manager = $RoomManager
@onready var pause_menu = $PauseLayer
@onready var xenomorph: Xenomorph = $Xenomorph
@onready var map_display = $MapLayer/MapDisplay
@onready var smoke_particles: GPUParticles2D = $EnvironmentEffectsLayer/EffectsOverlay/SmokeParticles
@onready var scripted_spark_trails: Node2D = $EnvironmentEffectsLayer/EffectsOverlay/ScriptedSparkTrails
@onready var room_darkening: ColorRect = $EnvironmentEffectsLayer/EffectsOverlay/RoomDarkening
@onready var room_darkness_alpha: float = 0.60
@onready var room_darkness_fade_time: float = .5
@onready var crt_overlay: ColorRect = $TextEditorGUI/GUI/ScanLines
@onready var inventory_screen = $InventoryLayer/Inventory
@onready var objective_manager = $ObjectiveManager
@onready var objective_header: Label = $TextEditorGUI/GUI/ObjectivePanelPosition/ObjectivePanel/ObjectiveMargin/ObjectiveContent/ObjectiveHeader
@onready var primary_objective: Label = $TextEditorGUI/GUI/ObjectivePanelPosition/ObjectivePanel/ObjectiveMargin/ObjectiveContent/PrimaryObjective
@onready var secondary_objectives = $TextEditorGUI/GUI/ObjectivePanelPosition/ObjectivePanel/ObjectiveMargin/ObjectiveContent/SecondaryObjectives
@onready var ship_systems_manager = $ShipSystemsManager
@onready var objective_panel: PanelContainer = $TextEditorGUI/GUI/ObjectivePanelPosition/ObjectivePanel

var equipment_states: Dictionary = {}

var pending_xenomorph_events: Array[String] = []
var waiting_for_xenomorph_event := false
var paused = false

func _ready() -> void:
	crt_overlay.visible = SettingsManager.crt_enabled
	$PauseLayer/PauseRoot.resume_requested.connect(resume_game_input)
	$PauseLayer/PauseRoot.pause_requested.connect(pauseMenu)
	
	scroll.get_v_scroll_bar().changed.connect(_scroll_to_bottom)
	
	objective_panel.visible = false
	
	## glow effect
	glow.pivot_offset = glow.size / 2.0
	glow.modulate.a = 0.3
	var tween := create_tween().set_loops()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.set_parallel(true)
	tween.tween_property(glow, "modulate:a", 0.6, 4.0)
	tween.tween_property(glow, "scale", Vector2(2.05, 2.05), 10.0)
	tween.chain().tween_property(glow, "modulate:a", 0.3, 2.0)
	tween.tween_property(glow, "scale", Vector2.ONE, 2.0)

	objective_manager.objectives_updated.connect(_refresh_objectives)
	objective_manager.set_primary_objectives(
		"Locate Information",
		"You've awoken from cryosleep with a massive headache. All you can remember is your name. Explore your surroundings to determine your purpose on this vessel."
	)
	objective_manager.add_secondary_objective(
		"Investigate the Cryo Chamber",
		"Examine the damaged cryogenic equipment."
	)
	objective_manager.add_secondary_objective(
		"Access the Thessaly Database",
		"Locate a functioning terminal and review the ship's records."
	)
	_refresh_objectives()
	
	command_processor.response_generated.connect(handle_response_generated)
	command_processor.inventory_requested.connect(_open_inventory)
	inventory_screen.inventory_closed.connect(_return_to_terminal)
	inventory_screen.item_toggled.connect(_on_item_toggled)
	command_processor.player_moved.connect(xenomorph.on_player_moved)
	command_processor.player_made_noise.connect(xenomorph.report_noise)
	command_processor.player_moved.connect(_on_player_moved)
	xenomorph.xenomorph_event.connect(_on_xenomorph_event)
	ship_systems_manager.ship_power_failed.connect(_on_kinship_power_failed)
	ship_systems_manager.ship_power_restored.connect(_on_kinship_power_restored)
	
	var starting_room: GameRoom = room_manager.get_node("USCSS_Thessaly/Deck1/CryoChamber")
	smoke_particles.emitting = starting_room.smoke_enabled
	
	var loading_saved_game: bool = SaveManager.load_on_next_scene
	
	command_processor.initialize(starting_room, not loading_saved_game)
	xenomorph.initialize(starting_room)
	
	if not loading_saved_game:
		_update_room_sparks(starting_room)
	
	map_display.setup(room_manager)
	map_display.set_current_room((command_processor.current_room))
	
	if SaveManager.load_on_next_scene:
		SaveManager.load_on_next_scene = false
		call_deferred("_load_pending_save")
	
	#xenomorph.debug_pathfinding(
	#	room_manager.get_node("CryoChamber") as GameRoom
	#)

func show_objective_panel() -> void:
	objective_panel.visible = true
	
	objective_panel.offset_top = -220.0
	objective_panel.offset_bottom = -20.0
	
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_OUT)
	tween.set_parallel(true)
	
	tween.tween_property(objective_panel, "offset_top", 20.0, 0.8)
	tween.tween_property(objective_panel, "offset_bottom", 220.0, 0.8)

func _on_kinship_power_failed() -> void:
	print("KINSHIP ALERT: MAIN POWER FAILURE DETECTED")
	
	_update_room_sparks(command_processor.current_room)
	
	objective_manager.complete_primary_objective()
	objective_manager.set_primary_objectives(
		"Restore Main Power to the Kinship",
		"Locate the power distribution system and restore the Kinship's main electrical systems."
	)

func _on_kinship_power_restored() -> void:
	print("KINSHIP ALERT: MAIN POWER RESTORED")
	
	_update_room_sparks(command_processor.current_room)
	
	objective_manager.complete_primary_objective()
	objective_manager.set_primary_objectives(
		"Undock from the Kinship",
		"Restore the connection between the Kinship and Thessaly's docking systems, then initiate undocking."
	)

func _load_pending_save() -> void:
	if load_game():
		map_display.set_current_room(command_processor.current_room)
		_update_room_sparks(command_processor.current_room)
		print("Game: Saved game restored successfully.")
		print("Restored room: ", command_processor.current_room.room_name)
		print("Restored inventory: ", command_processor.inventory)
		print("Restored player: ", command_processor.player_name)
	else:
		push_error("Game: Failed to restore saved game.")

func _on_xenomorph_event(message: String) -> void:
	pending_xenomorph_events.append(message)

func display_next_xenomorph_event() -> void:
	if pending_xenomorph_events.is_empty():
		return
	
	waiting_for_xenomorph_event = true
	
	var message: String = pending_xenomorph_events.pop_front()
	
	handle_response_generated(message)

func _close_map() -> void:
	map_display.hide()
	
	await get_tree().process_frame
	
	var input_field: LineEdit = $TextEditorGUI/GUI/MarginContainer/Rows/InputArea/HBoxContainer/Input
	
	get_viewport().gui_release_focus()
	
	input_field.editable = true
	input_field.grab_focus()
	input_field.call_deferred("grab_focus")
	print("Focus owner: ", get_viewport().gui_get_focus_owner())

func pauseMenu():
	if paused:
		resume_game_input()
	else:
		pause_menu.show()
		get_tree().paused = true
		paused = true
	

func resume_game_input() -> void:
	pause_menu.hide()
	paused = false
	get_tree().paused = false
	
	await get_tree().process_frame
	
	var input_field: LineEdit = $TextEditorGUI/GUI/MarginContainer/Rows/InputArea/HBoxContainer/Input
	get_viewport().gui_release_focus()
	input_field.editable = true
	input_field.grab_focus()
	input_field.call_deferred("grab_focus")

func _on_input_text_submitted(_new_text: String) -> void:
	get_tree().call_group("typewriter", "skip")
	
	if _new_text.is_empty():
		return
	
	var player_turn_started: bool = not command_processor.awaiting_name
	var is_map_command: bool = _new_text.strip_edges().to_lower() == "map"
	
	var input_response = InputResponse.instantiate()
	var masked: bool =  command_processor.awaiting_password
	var was_awaiting_name: bool = command_processor.awaiting_name
	

	
	var response = command_processor.process_command(_new_text)
	var response_label = input_response.get_node("Response")
	
	if was_awaiting_name and not command_processor.awaiting_name:
		show_objective_panel()
	
	if response_label.has_signal("typing_finished"):
		response_label.typing_finished.connect(
			display_next_xenomorph_event
		)
	
	if is_map_command:
		response_label.typing_finished.connect(_open_map)
	
	input_response.set_text("*".repeat(_new_text.length()) if masked else _new_text, response)

	if command_processor.active_terminal != null:
		var label = input_response.get_node("Response")
		label.add_theme_color_override("font_color", command_processor.active_terminal.text_color)
	add_response_to_game(input_response)
	
	if player_turn_started and not is_map_command:
		xenomorph.advance_turn()
		

func handle_response_generated(response_text: String):
	var response = Response.instantiate()
	response.text = response_text
	add_response_to_game(response)

func _scroll_to_bottom() -> void:
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)

func add_response_to_game(response: Control):
	var response_label: Label
	
	if response is Label:
		response_label = response
	elif response.has_node("Response"):
		response_label = response.get_node("Response")
	
	if response_label != null:
		response_label.text += "\n\n----------------------------------------------------------------------"
	
	history_rows.add_child(response)
	await get_tree().process_frame
	await get_tree().process_frame
	_scroll_to_bottom()
	delete_history_beyond_limit()

func delete_history_beyond_limit():
	if history_rows.get_child_count() > max_lines_remembered:
		var rows_to_forget = history_rows.get_child_count() - max_lines_remembered
		for i in range(rows_to_forget):
			history_rows.get_child(i).queue_free()

func save_game() -> bool:
	return SaveManager.save_game(self)

func load_game() -> bool:
	return SaveManager.load_game(self)

func _toggle_map() -> void:
	map_display.visible = not map_display.visible
	
	if map_display.visible:
		map_display.set_current_room(command_processor.current_room)
		map_display.center_on_current_room()
	
func _on_player_moved(_previous_room: GameRoom, new_room: GameRoom) -> void:
	map_display.set_current_room(new_room)
	smoke_particles.emitting = new_room.smoke_enabled
	_update_room_sparks(new_room)
	
	if new_room.ship_id == "kinship" and new_room.room_name == "Xenobiology Lab":
		ship_systems_manager.trigger_kinship_outage()

func _open_map() -> void:
	map_display.show()
	map_display.set_current_room(command_processor.current_room)
	map_display.center_on_current_room()

func _update_room_sparks(room: GameRoom) -> void:
	if room.sparks_enabled and not room.sparks_played:
		scripted_spark_trails.trigger_screen_burst()
		room.sparks_played = true
	
	var room_is_dark: bool = (
		room.darkness_enabled
		or not ship_systems_manager.is_room_powered(room)
	)
	
	_set_room_darkness(room_is_dark)

func _set_room_darkness(enabled: bool) -> void:
	print("DARKNESS FUNCTION: Enabled = ", enabled)
	var headlamp_active: bool = equipment_states.get("headlamp", false)
	var target_alpha: float = 0.0
	if enabled:
		target_alpha = 0.18 if headlamp_active else room_darkness_alpha
	var target_color := Color(0.0, 0.0, 0.0, target_alpha)
	
	var tween := create_tween()
	tween.tween_property(
		room_darkening,
		"color",
		target_color,
		room_darkness_fade_time
	)
	print("DARKNESS TARGET: ", target_color)
	print("COLORRECT CURRENT COLOR: ", room_darkening.color)

func _open_inventory() -> void:
	inventory_screen.populate_inventory(
		command_processor.inventory,
		command_processor.item_lookup,
		command_processor.player_name
	)
	inventory_screen.show()
	get_viewport().gui_release_focus()

func _return_to_terminal() -> void:
	await get_tree().process_frame
	
	var input_field: LineEdit = $TextEditorGUI/GUI/MarginContainer/Rows/InputArea/HBoxContainer/Input
	
	get_viewport().gui_release_focus()
	input_field.editable = true
	input_field.grab_focus()

func _on_item_toggled(item_id: String, is_active: bool) -> void:
	equipment_states[item_id] = is_active
	
	if item_id == "headlamp":
		_set_room_darkness(command_processor.current_room.darkness_enabled)

func _refresh_objectives() -> void:
	if objective_manager.primary_objective.is_empty():
		primary_objective.text = "Awaiting mission parameters . . ."
	else:
		var primary = objective_manager.primary_objective
		var status = "[COMPLETE] " if primary["completed"] else ""
		primary_objective.text = status + primary["title"] + "\n" + primary["description"]
	
	for child in secondary_objectives.get_children():
		child.queue_free()
	
	for objective in objective_manager.secondary_objectives:
		var objective_label = Label.new()
		
		var status = "[COMPLETE] " if objective["completed"] else "• "
		objective_label.text = status + objective["title"] + "\n" + objective["description"]
		objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD
		objective_label.add_theme_color_override("font_color", Color("#D0D8CC"))
		objective_label.add_theme_font_size_override("font_size", 12)
		
		secondary_objectives.add_child(objective_label)
