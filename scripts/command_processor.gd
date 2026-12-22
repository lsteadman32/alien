extends Node

@onready var objective_manager = get_parent().get_node("ObjectiveManager")
@export var item_data: Array [ItemData] = []


signal response_generated(response_text)
signal player_moved(previous_room: GameRoom, new_room: GameRoom)
signal player_made_noise(intensity: int)
signal map_requested
signal inventory_requested
signal objective_completed(objective_title: String)

const COMMANDS := ["go", "climb", "wait","help", "look", "take", "get", "drop", "hide", "leave", "inventory", "examine", "map", "investigate", "inspect", "unlock", "lock", "use", "access", "back"]

var current_room: GameRoom
var previous_room: GameRoom
var inventory: Array[String] = []
var active_terminal: GameTerminal
var active_pda: bool = false
var pda_notes: Array[String] = []
var pda_documents: Dictionary = {
	"kinship_assignment": {
		"title": "KINSHIP INVESTIGATION ASSIGNMENT",
		"content": "RESTRICTED PERSONNEL FILE\n\nAssignment: Kinship Research Vessel\n\nThe USCSS Kinship has gone dark. No communications have been successful for 86 days.\nDue to the nature of the research conducted on the vessel, the use of caution is highly recommended.\nDetermine the cause of the communications blackout. Further instructions are pending."
	}
}
var player_name := ""
var awaiting_name := false
var item_lookup := {}
var pending_terminal: GameTerminal
var awaiting_password := false
var is_hiding: bool = false
var current_hiding_spot: String = ""
var pending_choice_type: String = ""
var pending_choices: Array[String] = []

func resolve_command(word: String, full_text: String) -> String:
	if word in ["i", "x"] or COMMANDS.has(word):
		return word
	var best := ""
	var best_score := 0.0
	for c in COMMANDS:
		var s: float = 0.9 if c.begins_with(word) else word.similarity(c)
		if s > best_score:
			best_score = s
			best = c
	return best if best_score >= 0.6 else word

func initialize(starting_room: GameRoom, request_name: bool = true):
	current_room = starting_room
	awaiting_name = request_name
	
	if request_name:
		emit_signal("response_generated", "----------------------------------------------------------------------\n\nIdentify yourself, crew member.\nEnter your name:")

func _ready() -> void:
	for d in item_data:
		item_lookup[d.id.to_lower()] = d

func process_command(_input: String) -> String:
	if awaiting_name:
		return set_player_name(_input)
	
	if active_pda:
		return pda_input(_input.strip_edges())
	
	var words = _input.split(" ", false)
	
	if active_terminal != null:
		return terminal_input(" ".join(words).to_lower())

	if awaiting_password:
		return check_password(_input)

	if words.size() == 0:
		return "Error: no words were parsed."
	
	var full_text := " ".join(words).to_lower()
	
	if pending_choice_type != "":
		return process_pending_choice(full_text)
	
	var matching_exit := current_room.find_exit_name(full_text)
	if words.size() == 1 and matching_exit.to_lower() == full_text:
		return go(full_text)
	
	var first_word = resolve_command(words[0].to_lower(), full_text)
	var second_word = " ".join(words.slice(1)).to_lower()
	
	match first_word:
		"back":
			return go("back")
		"go", "move":
			return go(second_word)
		"climb":
			return climb(second_word)
		"help":
			return help()
		"map":
			return "ACCESSING SHIP SCHEMATIC..."
		"unlock":
			return unlock(second_word)
		"lock":
			return lock(second_word)
		"take":
			return take(second_word)
		"hide":
			return hide(second_word)
		"leave":
			return leave_hiding_spot()
		"drop":
			return drop(second_word)
		"inventory", "i":
			inventory_requested.emit()
			return "ACCESSING PERSONNEL INVENTORY..."
		"wait":
			return wait_turn()
		"use", "access":
			if second_word.to_lower().contains(" on "):
				var use_parts = second_word.split(" on ", false, 1)
				return use_item_on_target(
					use_parts[0].strip_edges(),
					use_parts[1].strip_edges()
				)
			return use_terminal(second_word)
		"pda":
			return use_terminal("pda")
		"examine", "investigate", "inspect", "x":
			return examine(second_word)
		"look", "l":
			if second_word != "":
				return examine(second_word)
			return current_room.describe(true)
		"search":
			return current_room.search()
		_:
			if current_room.get_exit(full_text) != null:
				return go(full_text)
			return "Unrecognized command - please try again."

func go(second_word: String) -> String:
	if second_word == "":
		return "Go where?"
	if second_word in ["up", "down"]:
		return climb(second_word)
	if second_word == "back":
		if previous_room == null:
			return "There's nowhere to go back to"
		return move_to(previous_room)
	var exit_name := current_room.find_exit_name(second_word)
	if exit_name == "":
		return "You can't go that way."
	if current_room.locked_exits.has(exit_name):
		return "The way to %s is locked." % exit_name
	if current_room.secured_exits.has(exit_name):
		return "The door to %s is securely fastened." % exit_name
	return move_to(current_room.get_exit((exit_name)))

func climb(direction: String) -> String:
	if direction not in ["up", "down"]:
		return "Go where? Try 'go up' or 'go down'."

	var destination: GameRoom = null

	# Check ladders first.
	for exit_name in current_room.ladder_exits:
		var target: GameRoom = current_room.get_exit(exit_name)

		if target == null:
			continue

		if direction == "up" and target.deck_number > current_room.deck_number:
			destination = target
			break

		if direction == "down" and target.deck_number < current_room.deck_number:
			destination = target
			break

	# If no ladder is available, check stairs.
	if destination == null:
		for exit_name in current_room.stair_exits:
			var target: GameRoom = current_room.get_exit(exit_name)

			if target == null:
				continue

			if direction == "up" and target.deck_number > current_room.deck_number:
				destination = target
				break

			if direction == "down" and target.deck_number < current_room.deck_number:
				destination = target
				break

	if destination == null:
		return "There is no way leading %s from here." % direction

	return move_to(destination)


func lock(target: String) -> String:
	if target == "":
		return "Secure which door?"
	
	if current_room.secure_exit(target):
		return "You manually secure the door to %s." % target
	
	var exit_name := current_room.find_exit_name(target)
	
	if exit_name == "":
		return "there is no door like that here."
	
	if not current_room.lockable_exits.has(exit_name):
		return "That door cannot be manually secured."
	
	return "That door is already secured."

func unlock(target: String) -> String:
	var exit_name := current_room.find_exit_name(target)
	
	if exit_name == "":
		return "There's nothing like that to unlock."
	
	if current_room.secured_exits.has(exit_name):
		if current_room.unsecure_exit(exit_name):
			return "You release the manual security on the door to %s." % exit_name
	
	if not current_room.locked_exits.has(exit_name):
		return "It isn't locked or secured."
	
	var key_id: String = current_room.locked_exits[exit_name]
	
	if not inventory.has(key_id):
		return "You don't have anything that opens it."
	
	current_room.unlock_exit(exit_name)
	return "You unlock the way to %s." %exit_name

func move_to(room: GameRoom) -> String:
	if is_hiding:
		return "You need to leave your hiding spot first."
	var old_room := current_room
	
	previous_room = current_room
	current_room = room
	
	print("moved from", previous_room.room_name, " to ", room.room_name)
	
	player_moved.emit(old_room, current_room)
	player_made_noise.emit(25)
	
	return room.enter()

func take(item: String) -> String:
	if is_hiding:
		return "You have to leave your hiding spot to reach the item."
		
	if item == "":
		if current_room.items.is_empty():
			return "There is nothing here to take."
		
		pending_choice_type = "take"
		pending_choices = current_room.items.duplicate()
		return "What would you like to take? " + ", ".join(pending_choices).to_upper()
	
	
	
	var id := Fuzzy.best_match(item, current_room.items)
	if id != "" and current_room.take_item(id):
		inventory.append(id)
		return "You take the %s." % id
	return "You don't see that here."

func find_entry(term: GameTerminal, text: String) -> TerminalEntry:
	var names: Array = []
	for e in term.entries:
		if e == null:
			continue
		names.append(e.command.strip_edges().to_lower())
	var hit := Fuzzy.best_match(text, names)
	print("find_entry text=[", text, "] names=", names, "hit=[", hit, "]")
	if hit == "":
		return null
	for e in term.entries:
		if e != null and e.command.strip_edges().to_lower() == hit:
			return e
	return null

func find_item_id(query: String) -> String:
	return Fuzzy.best_match(query, inventory)

func examine(query: String) -> String:
	var id := find_item_id(query)
	if query == "":
		return "Examine what?"
	if id == "":
		return "You aren't carrying that."
	if not item_lookup.has(id):
		return "You see nothing special about the %s." % id
	var data: ItemData = item_lookup[id]
	print("desc=[", data.item_description, "]")

	return data.item_description.replace("{name}", player_name)

func use_item_on_target(item_target: String, object_target: String) -> String:
	if current_room.room_name != "Coolant Filtration Plant":
		return "There is nothing here that requires that."
	
	if not current_room.has_interactable_object("coolant valve"):
		return "There is no coolant valve here."
	
	if item_target.to_lower() != "wrench" or object_target.to_lower() not in ["coolant valve", "valve"]:
		return "That doesn't seem to work."
	
	var systems = get_parent().get_node_or_null("ShipSystemsManager")
	
	if systems == null:
		return "ERROR: Ship systems unavailable."
	
	if systems.kinship_coolant_valve_repaired:
		return "The coolant valve has already been secured."
	
	if not inventory.has("wrench"):
		return "You don't have the necessary tool."
	
	systems.kinship_coolant_valve_repaired = true
	return "You use the wrench to tighten the coolant valve. The fitting holds firm. Coolant pressure should now be stable enough for the reactor to cycle."

func use_terminal(target: String) -> String:
	if target == "pda":
		if not inventory.has("pda"):
			return "You aren't carrying a PDA."
		active_pda = true
		return "WEYLAND-YUTANI PERSONNEL DATA ASSISTANT\n" + \
		"----------------------------------------------\n" + \
		"PERSONAL NOTES\n\n" + \
		"Commands:\n" + \
		"documetns - View archived personnel documents\n" + \
		"notes - View saved notes\n" + \
		"note add [text] - Write a note\n" + \
		"note delete [number] - Delete a note\n" + \
		"close - Close PDA session"
	
	var term := current_room.find_terminal(target)
	if term == null:
		return "There's nothing like that to use."
	if term.required_item != "" and not inventory.has(term.required_item):
		return "ACCESS DENIED. Authorization required."
	if term.password != "":
		pending_terminal = term
		awaiting_password = true
		return "%s\n ENTER PASSWORD (or type cancel):" % term.terminal_name
	return open_terminal(term)

func open_terminal(term: GameTerminal) -> String:
	active_terminal = term
	var greeting := term.greeting.replace("{name}", player_name)
	return "%s\nAvailable: %s\n\nType 'logout' to leave session.\nREMEMBER\nCompany information is private information." % [greeting, list_entries(term)]


func check_password(text: String) -> String:
	awaiting_password = false
	var term := pending_terminal
	pending_terminal = null
	var attempt := text.strip_edges().to_lower()
	if attempt == "cancel":
		return "You step away from the terminal."
	if attempt == term.password.to_lower():
		return open_terminal(term)
	return "ACCESS DENIED.\nIncorrect password. Please try again."

func terminal_input(text: String) -> String:
	if text == "logout" or text == "exit":
		active_terminal = null
		return "You step away from the terminal."
	var e := find_entry(active_terminal, text)
	if e == null:
		return "Unkown entry. Available: " + list_entries(active_terminal)
	var result: String = e.text.replace("{name}", player_name)
	
	if e.action == "restore_kinship_power":
		var systems = get_parent().get_node_or_null("ShipSystemsManager")
		
		if systems == null:
			return "ERROR: Ship systems unavailable."
		
		if not systems.kinship_coolant_valve_repaired:
			return "MAIN POWER CYCLING ABORTED.\nCOOLANT PRESSURE BELOW MINIMUM THRESHOLD.\nINSPECT COOLANT FILTRATION VALVE BEFORE PROCEEDING."
		
		systems.restore_kinship_power()
	
	if e.unlocks_exit != "":
		var target: GameRoom = current_room
		if e.unlocks_room != "":
			target = find_room(e.unlocks_room)
		if target != null and target.unlock_exit(e.unlocks_exit):
			result += "\n[ACCESS GRANTED: %s unlocked]" % e.unlocks_exit
		else:
			result += "\n[%s is already unlocked]" % e.unlocks_exit
	return result


func drop(item: String) -> String:
	var id := Fuzzy.best_match(item, inventory)
	if id == "":
		return "You aren't carrying that."
	inventory.erase(id)
	current_room.drop_item(id)
	return "You drop the %s" % id

func show_inventory() -> String:
	if inventory.is_empty():
		return "You aren't carrying anything."
	return "You are carrying: " + ", ".join(inventory)

func help() -> String:
	return "You can use these commands: go [location], take [item], drop [item], inventory or i, help"

func change_room(new_room: GameRoom):
	current_room = new_room
	emit_signal("response_generated", new_room.enter())

func set_player_name(text: String) -> String:
	var cleaned := text.strip_edges()
	if cleaned == "":
		return "Please enter a name."
	player_name = cleaned.substr(0, 24)
	awaiting_name = false
	return "Good morning, %s.\n\n%s" % [player_name, current_room.enter()]

func list_entries(term: GameTerminal) -> String: 
	var names: Array[String] = []
	for e in term.entries:
		names.append(e.command)
	return ",".join(names)

func find_room(room: String) -> GameRoom:
	for r in current_room.get_parent().get_children():
		if r is GameRoom and r.room_name.to_lower() == room.to_lower():
			return r
	return null

func pda_input(text: String) -> String:
	var clean_text := text.strip_edges()
	var command := text.to_lower()
	
	if command in ["close", "logout", "exit"]:
		active_pda = false
		return "PDA session terminated."
		
	if command in ["help", "menu", "home"]:
		return "WEYLAND-YUTANI PERSONNEL DATA ASSISTANT\n" + \
		"----------------------------------------------\n" + \
		"PERSONAL NOTES\n\n" + \
		"Commands:\n" + \
		"documents - View archived personnel documents\n" + \
		"notes - View saved notes\n" + \
		"note add [text] - Write a note\n" + \
		"note delete [number] - Delete a note\n" + \
		"close - Close PDA session"
	
	if command in ["documents", "archives", "archived documents"]:
		var response := "ARCHIVED DOCUMENTS\n\n"
		
		for document_id in pda_documents:
			var document: Dictionary = pda_documents[document_id]
			response += "- " + document["title"] + "\n"
		
		response += "\nType 'read' followed by the document name to access the desired document."
		return response
		
	if command == "notes" or command == "view notes" or command == "list notes":
		if pda_notes.is_empty():
			return "PERSONAL NOTES\n\nNo notes recorded."
			
		var output := "PERSONAL NOTES\n\n"
		for i in range(pda_notes.size()):
			output += "%d. %s\n" % [i + 1, pda_notes[i]]
		return output
		
	if command.begins_with("note add "):
		var note_text := text.substr(9).strip_edges()
		
		if note_text == "":
			return "Enter the text you want to record."
			
		pda_notes.append(note_text)
		return "NOTE SAVED."
	
	if command.begins_with("note delete"):
		var number_text := text.substr(12).strip_edges()
		
		if not number_text.is_valid_int():
			return "Specify the number of the note to delete."
		
		var index := int(number_text) - 1
		
		if index < 0 or index >= pda_notes.size():
			return "No note exists with that number."
		
		pda_notes.remove_at(index)
		return "NOTE DELETED."
	
	if command in ["read assignment", "read kinship assignment", "read kinship investigation assignment"]:
		if not pda_documents.has("kinship_assignment"):
			return "DOCUMENT NOT FOUND."
		
		objective_manager.complete_primary_objective()
		objective_manager.set_primary_objectives(
			"Investigate the Kinship",
			"The assignment file identifies the Kinship as your destination. Explore the Thessaly to find a way into the USCSS Kinship Research Vessel."
		)
		return pda_documents["kinship_assignment"]["content"]
		
	return "Unrecognized PDA command. Type 'help' for available commands."
	

func hide(target: String = "") -> String:
	if is_hiding:
		return "You are hiding in %s." % current_hiding_spot
	
	if current_room.hiding_spots.is_empty():
		return "There is nowhere suitable to hide here."
	
	var selected_spot := ""
	
	if target.strip_edges() == "":
		if current_room.hiding_spots.size() > 1:
			pending_choice_type = "hide"
			pending_choices = current_room.hiding_spots.duplicate()
			return "Choose a hiding spot: " + ", ".join(pending_choices)
			
		selected_spot = current_room.hiding_spots[0]
		
	else:
		for spot in current_room.hiding_spots:
			if spot.to_lower() == target.strip_edges().to_lower():
				selected_spot = spot
				break
		if selected_spot == "":
			return "You can't find that hiding spot. Available: " + ", ".join(current_room.hiding_spots)
			
	current_hiding_spot = selected_spot
	is_hiding = true
	
	return "You slip into %s. You hold your breath... and you listen..." % current_hiding_spot
	

func wait_turn() -> String:
	return "You wait quietly, listening to the sounds of the ship..."

func leave_hiding_spot() -> String:
	if not is_hiding:
		return "You aren't hiding."
	
	var spot := current_hiding_spot
	is_hiding = false
	current_hiding_spot = ""
	
	return "You climb out of %s." %spot

func process_pending_choice(selection: String) -> String:
	if selection == "cancel":
		pending_choice_type = ""
		pending_choices.clear()
		return "Selection cancelled."
	
	var selected := ""
	
	for choice in pending_choices:
		if choice.to_lower() == selection.to_lower():
			selected = choice
			break
	
	if selected == "":
		return "Please choose one of: " + ", ".join(pending_choices)
		
	var action := pending_choice_type
	pending_choice_type = ""
	pending_choices.clear()
	
	match action:
		"take":
			return take(selected)
		"hide":
			return hide(selected)
	
	return "Selection unavailable."
	
