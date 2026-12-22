class_name Healer
extends QuestGiver
## An innkeeper: the NPC figure of a quest giver (its NpcData lives in the map scene, so it is no quest giver on the
## map screens), but [E] heals the whole team and saves. Placed by a map's build_town (tools/maps/<id>.py).

@export var rest_line: String = "Rest a while. Your team is healed."


func _ready() -> void:
	super._ready()
	remove_from_group(&"quest_giver")
	add_to_group(&"healer")
	prompt_text = "Rest (heal your team)"


func refresh_marker() -> void:
	if marker != null:
		marker.visible = false


func _on_interact(_player: PlayerController) -> void:
	GameManager.heal_all()
	GameManager.save_game()
	GameManager.toast("%s: \"%s\"" % [npc.display_name if npc != null else "Innkeeper", rest_line])
