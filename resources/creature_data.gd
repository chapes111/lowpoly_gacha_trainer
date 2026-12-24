class_name CreatureData
extends Resource
## Static definition of a creature species.
## One .tres file per species lives in res://resources/creatures/.
## Drop a .glb (imported as PackedScene) into `model_scene` to replace the placeholder.

enum Tier { COMMON, RARE, EPIC, LEGENDARY }
enum Role { DAMAGE, TANK, HEALER }
enum Element { NORMAL, FIRE, WATER, GRASS, ELECTRIC, SHADOW }

## Creature level at which each kit entry unlocks. Computed from the level, so nothing is saved.
const KIT_UNLOCK_LEVELS: Array[int] = [1, 1, 3, 6, 10, 15]

const TIER_NAMES: Array[String] = ["Common", "Rare", "Epic", "Legendary"]
const TIER_COLORS: Array[Color] = [
	Color(0.75, 0.75, 0.78),
	Color(0.35, 0.62, 1.0),
	Color(0.72, 0.42, 1.0),
	Color(1.0, 0.78, 0.22),
]
const ELEMENT_NAMES: Array[String] = ["Normal", "Fire", "Water", "Grass", "Electric", "Shadow"]

## attacker element -> { defender element: damage multiplier }
const _TYPE_CHART: Dictionary = {
	Element.FIRE: {Element.GRASS: 2.0, Element.WATER: 0.5, Element.FIRE: 0.5},
	Element.WATER: {Element.FIRE: 2.0, Element.GRASS: 0.5, Element.WATER: 0.5},
	Element.GRASS: {Element.WATER: 2.0, Element.FIRE: 0.5, Element.GRASS: 0.5},
	Element.ELECTRIC: {Element.WATER: 2.0, Element.GRASS: 0.5, Element.ELECTRIC: 0.5},
	Element.SHADOW: {Element.NORMAL: 2.0, Element.ELECTRIC: 2.0, Element.SHADOW: 0.5},
	Element.NORMAL: {Element.SHADOW: 0.5},
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var tier: Tier = Tier.COMMON
@export var element: Element = Element.NORMAL
@export var role: Role = Role.DAMAGE
@export_group("Base Stats")
@export var base_hp: int = 45
@export var base_attack: int = 45
@export var base_defense: int = 45
@export var base_speed: int = 45
@export_group("Battle")
## Plain attack moves: used by wild mobs (the first two) and the turn-based zones.
@export var move_ids: PackedStringArray = PackedStringArray()
## World-combat abilities of an owned creature, in hotbar order. Entry i unlocks at KIT_UNLOCK_LEVELS[i];
## the list's length is the species' cap (Common 4, Rare 5, Epic and Legendary 6).
@export var kit_ids: PackedStringArray = PackedStringArray()
## Chance modifier when thrown an orb (before HP bonus). 0..1
@export_range(0.01, 1.0) var catch_rate: float = 0.5
## World combat reach in metres for an owned creature. -1 = its role's RoleData.default_range.
@export var attack_range: float = -1.0
@export_group("Spawning")
## Deprecated: only used by TallGrassZones without zone_data (the legacy global pool).
## Wild species, weights and levels now live in resources/zones/*.tres (WildZoneData).
@export var wild_weight: float = 0.0
@export var in_gacha_pool: bool = true
@export_group("Visuals")
@export var placeholder_color: Color = Color.WHITE
## Assign an imported .glb here later; UI/world code can instantiate it.
@export var model_scene: PackedScene
## World size against the standard fit (a wild mob 1.3 m, a companion 1.2 m on its longest side): rares and up are
## bigger. Collision is unchanged. Written by tools/generate_content.py (VISUALS).
@export var model_scale: float = 1.0
## Metres above a wild mob's feet where its HP bar sits (the nameplate floats just above it), at model_scale.
@export var plate_height: float = 1.9
## Painted detail preset for the painted look (assets/textures/painted/<preset>_256.png): fur, scale, skin, leather,
## cloth, metal or crystal.
@export var paint_preset: StringName = &"fur"


static func tier_name(t: Tier) -> String:
	return TIER_NAMES[t]


static func tier_color(t: Tier) -> Color:
	return TIER_COLORS[t]


static func element_name(e: Element) -> String:
	return ELEMENT_NAMES[e]


static func effectiveness(attacker: Element, defender: Element) -> float:
	var row: Dictionary = _TYPE_CHART.get(attacker, {})
	return float(row.get(defender, 1.0))


## Kit entries unlocked at `level`.
func unlocked_count(level: int) -> int:
	var n: int = 0
	for i: int in mini(kit_ids.size(), KIT_UNLOCK_LEVELS.size()):
		if level >= KIT_UNLOCK_LEVELS[i]:
			n += 1
	return n
