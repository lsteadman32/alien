
extends Control

var room_manager: Node
var current_room: GameRoom
var view_center_room: GameRoom
var selected_deck: int = 1
var available_decks: Array[int] = []
var deck_label: Label
var previous_button: Button
var next_button: Button

var is_dragging := false
var drag_start_position := Vector2.ZERO
var drag_start_offset := Vector2.ZERO
var map_pan_offset := Vector2.ZERO

var recenter_button: Button
var close_button: Button

const MAP_MARGIN := 60.0
const MAP_HEADER_HEIGHT := 90.0
const ROOM_RADIUS := 9.0
const SHIP_UMBILICAL := "docking_umbilical"

const COLOR_BACKGROUND := Color(0.02, 0.06, 0.05, 0.96)
const COLOR_CONNECTION := Color(0.2, 0.55, 0.42, 0.7)
const COLOR_ROOM := Color(0.4, 0.75, 0.6, 1.0)
const COLOR_CURRENT := Color(0.7, 1.0, 0.75, 1.0)
const COLOR_TEXT := Color(0.65, 0.85, 0.75, 1.0)
const COLOR_UNVISITED := Color(0.22, 0.38, 0.32, 0.75)
const COLOR_LOCKED := Color(0.706, 0.0, 0.0, 0.753)

func _ready() -> void:
	var header := HBoxContainer.new()
	header.anchor_left = 0.5
	header.anchor_right = 0.5
	header.anchor_top = 0.0
	header.anchor_bottom = 0.0
	header.offset_left = -235
	header.offset_right = 235
	header.offset_top = 20
	header.offset_bottom = 60
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 12)
	add_child(header)

	previous_button = Button.new()
	previous_button.text = "<"
	previous_button.custom_minimum_size = Vector2(42, 36)
	previous_button.focus_mode = Control.FOCUS_NONE
	previous_button.pressed.connect(_previous_deck)
	header.add_child(previous_button)

	deck_label = Label.new()
	deck_label.text = "DECK 01"
	deck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	deck_label.custom_minimum_size = Vector2(100, 36)
	header.add_child(deck_label)

	next_button = Button.new()
	next_button.text = ">"
	next_button.custom_minimum_size = Vector2(42, 36)
	next_button.focus_mode = Control.FOCUS_NONE
	next_button.pressed.connect(_next_deck)
	header.add_child(next_button)
	
	recenter_button = Button.new()
	recenter_button.text = "Current Room"
	recenter_button.custom_minimum_size = Vector2(80, 36)
	recenter_button.focus_mode = Control.FOCUS_NONE
	recenter_button.pressed.connect(_recenter_map)
	header.add_child(recenter_button)
	
	close_button = Button.new()
	close_button.text = "X"
	close_button.custom_minimum_size =Vector2(36, 36)
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.pressed.connect(_close_map)
	header.add_child(close_button)

func _refresh_available_decks() -> void:
	if current_room == null:
		return
		
	available_decks = room_manager.get_available_decks(current_room.ship_id)

	if available_decks.is_empty():
		available_decks.append(1)

	if not available_decks.has(selected_deck):
		selected_deck = available_decks[0]

	_update_deck_selector()


func _update_deck_selector() -> void:
	if deck_label == null:
		return

	var deck_index := available_decks.find(selected_deck)

	deck_label.text = "DECK %02d" % selected_deck
	previous_button.disabled = deck_index <= 0
	next_button.disabled = deck_index >= available_decks.size() - 1


func _previous_deck() -> void:
	var deck_index := available_decks.find(selected_deck)

	if deck_index > 0:
		set_deck(available_decks[deck_index - 1])


func _next_deck() -> void:
	var deck_index := available_decks.find(selected_deck)

	if deck_index < available_decks.size() - 1:
		set_deck(available_decks[deck_index + 1])

func setup(manager: Node) -> void:
	room_manager = manager
	queue_redraw()


func set_current_room(room: GameRoom) -> void:
	current_room = room
	var is_umbilical := room.ship_id == SHIP_UMBILICAL
	deck_label.visible = not is_umbilical
	previous_button.visible = not is_umbilical
	next_button.visible = not is_umbilical
	
	_refresh_available_decks()
	
	if available_decks.has(room.deck_number):
		selected_deck = room.deck_number
	
	_update_deck_selector()
	queue_redraw()

func center_on_current_room() -> void:
	if current_room == null:
		return
	
	view_center_room = current_room
	queue_redraw()

func _recenter_map() -> void:
	map_pan_offset = Vector2.ZERO
	center_on_current_room()

func set_deck(deck: int) -> void:
	if not available_decks.has(deck):
		return
	
	selected_deck = deck
	_update_deck_selector()
	queue_redraw()


func _draw() -> void:
	if room_manager == null or current_room == null:
		return
	
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_BACKGROUND, true)
	
	if current_room.ship_id == SHIP_UMBILICAL:
		_draw_umbilical_map()
		return

	var discovered_rooms: Array[GameRoom] = []

	# First, collect rooms the player has actually visited.
	for room in room_manager.get_rooms_on_deck(selected_deck, current_room.ship_id):
		if room.room_name.strip_edges() == "" or room.room_name == "Name":
			continue
		if room.visited or room == current_room:
			discovered_rooms.append(room)

# Start the visible map with discovered rooms.
	var visible_rooms: Array[GameRoom] = discovered_rooms.duplicate()

# Add only the immediate connections of discovered rooms.
	for room in discovered_rooms:
		for exit_name in room.exits.keys():
			if room.hidden_exits.has(exit_name):
				continue

			var connected_room: GameRoom = room.get_exit(exit_name)

			if connected_room == null:
				continue

			if connected_room.deck_number != selected_deck:
				continue
			
			if connected_room.ship_id != current_room.ship_id \
			and connected_room.ship_id != SHIP_UMBILICAL:
				continue
			
			if connected_room.room_name.strip_edges() == "" or connected_room.room_name == "Name":
				continue

			if not visible_rooms.has(connected_room):
				visible_rooms.append(connected_room)

	if visible_rooms.is_empty():
		draw_string(
			ThemeDB.fallback_font,
			Vector2(30, 50),
			"NO DISCOVERED LOCATIONS",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			16,
			COLOR_TEXT
		)
		return

	# Determine the spatial bounds of discovered rooms.
	var min_position := Vector2(INF, INF)
	var max_position := Vector2(-INF, -INF)
	var room_centers: Dictionary = {}

	for room in visible_rooms:
		var center := Vector2(room.map_position)
		room_centers[room] = center

		min_position.x = min(min_position.x, center.x)
		min_position.y = min(min_position.y, center.y)
		max_position.x = max(max_position.x, center.x)
		max_position.y = max(max_position.y, center.y)

	var available_size := size - Vector2(
		MAP_MARGIN * 2.0,
		MAP_HEADER_HEIGHT + MAP_MARGIN
	)
	var layout_size := max_position - min_position

	if layout_size.x < 1.0:
		layout_size.x = 1.0
	if layout_size.y < 1.0:
		layout_size.y = 1.0

	var scale_factor: float = minf(
		available_size.x / layout_size.x,
		available_size.y / layout_size.y
	)

	scale_factor = min(scale_factor, 1.0)

	var available_origin := Vector2(MAP_MARGIN, MAP_HEADER_HEIGHT)
	var available_center := available_origin + available_size /2.0
	
	var center_position := (min_position + max_position) / 2.0
	
	if view_center_room != null and room_centers.has(view_center_room):
		center_position = room_centers[view_center_room]
	
	var map_offset := available_center - (
		(center_position - min_position) * scale_factor
	)
	map_offset += map_pan_offset

	var draw_positions: Dictionary = {}

	for room in visible_rooms:
		var source_position: Vector2 = room_centers[room]
		var map_position := (source_position - min_position) * scale_factor
		draw_positions[room] = map_offset + map_position

	# Draw connections between discovered rooms.
	for room in visible_rooms:
		var start_position: Vector2 = draw_positions[room]

		for exit_name in room.exits.keys():
			if room.hidden_exits.has(exit_name):
				continue

			var connected_room := room.get_exit(exit_name)

			if connected_room == null:
				continue

			if not draw_positions.has(connected_room):
				continue

			var end_position: Vector2 = draw_positions[connected_room]
			
			var is_locked := (
				room.locked_exits.has(exit_name)
				or room.secured_exits.has(exit_name)
				or connected_room.locked_exits.has(room.room_name.to_lower())
				or connected_room.secured_exits.has(room.room_name.to_lower())
			)
			var connection_color := COLOR_LOCKED if is_locked else COLOR_CONNECTION
			
			if room.locked_exits.has(exit_name) or room.secured_exits.has(exit_name):
				connection_color = COLOR_LOCKED
				
			draw_line(
				start_position,
				end_position,
				connection_color,
				2.0
			)

	# Draw room markers and labels.
	for room in visible_rooms:
		var position: Vector2 = draw_positions[room]
		var is_current := room == current_room

		var marker_color := COLOR_ROOM
		
		if is_current:
			marker_color = COLOR_CURRENT
		elif not room.visited:
			marker_color = COLOR_UNVISITED
		
		var marker_radius := ROOM_RADIUS * 1.5 if is_current else ROOM_RADIUS

		draw_circle(position, marker_radius, marker_color)

		var label_position := position + Vector2(14, 5)
		var label_size := ThemeDB.fallback_font.get_string_size(
			room.room_name.to_upper(),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			14
		)

		var label_rect := Rect2(
			label_position + Vector2(-3, -14),
			label_size + Vector2(6, 6)
	)

		draw_rect(label_rect, COLOR_BACKGROUND, true)

		draw_string(
			ThemeDB.fallback_font,
			label_position,
			room.room_name.to_upper(),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			14,
			COLOR_TEXT
		)


func _draw_umbilical_map() -> void:
	var center_y := size.y * 0.5
	var left_x := size.x * 0.25
	var right_x := size.x * 0.75

	var left_point := Vector2(left_x, center_y)
	var right_point := Vector2(right_x, center_y)

	# Connection between the two airlocks.
	draw_line(
		left_point,
		right_point,
		COLOR_CONNECTION,
		3.0,
		true
	)

	# Airlock markers.
	draw_circle(left_point, ROOM_RADIUS, COLOR_ROOM)
	draw_circle(right_point, ROOM_RADIUS, COLOR_ROOM)

	# Airlock labels.
	var font := ThemeDB.fallback_font
	var font_size := 18

	draw_string(
		font,
		Vector2(left_x - 100, center_y + 40),
		"THESSALY AIRLOCK",
		HORIZONTAL_ALIGNMENT_CENTER,
		200,
		font_size,
		COLOR_TEXT
	)

	draw_string(
		font,
		Vector2(right_x - 100, center_y + 40),
		"KINSHIP AIRLOCK",
		HORIZONTAL_ALIGNMENT_CENTER,
		200,
		font_size,
		COLOR_TEXT
	)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				is_dragging = true
				drag_start_position = event.position
				drag_start_offset = map_pan_offset
			else:
				is_dragging = false
	
	elif event is InputEventMouseMotion and is_dragging:
		map_pan_offset = drag_start_offset + (
			event.position - drag_start_position
		)
		queue_redraw()

func _close_map() -> void:
	hide()
