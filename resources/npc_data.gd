class_name NpcData
extends Resource
## A quest giver (resources/npcs/*.tres). tools/generate_world.py places one QuestGiver per NpcData at `position`.

@export var npc_id: StringName
@export var display_name: String = ""
## An assets/asset_manifest.json id; a coloured capsule shows when its model is missing.
@export var model_id: StringName = &""
@export var hub: String = ""
@export var position: Vector3
@export var placeholder_color: Color = Color(0.6, 0.5, 0.4)
## The character's skin (sRGB), written by the generators (maplib.skin_tone); alpha 0 keeps the manifest's "skin".
@export var skin_tone: Color = Color(0, 0, 0, 0)
