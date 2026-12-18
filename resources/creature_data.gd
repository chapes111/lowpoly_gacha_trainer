class_name CreatureData
extends Resource
## Static definition of a creature species.
## One .tres file per species lives in res://resources/creatures/.
## Drop a .glb (imported as PackedScene) into `model_scene` to replace the placeholder.

enum Tier { COMMON, RARE, EPIC, LEGENDARY }
enum Element { NORMAL, FIRE, WATER, GRASS, ELECTRIC, SHADOW }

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
@export_group("Base Stats")
@export var base_hp: int = 45
@export var base_attack: int = 45
@export var base_defense: int = 45
@export var base_speed: int = 45
@export_group("Battle")
@export var move_ids: PackedStringArray = PackedStringArray()
## Chance modifier when thrown an orb (before HP bonus). 0..1
@export_range(0.01, 1.0) var catch_rate: float = 0.5
## World combat reach in metres (melee by default; ranged species later).
@export var attack_range: float = 3.5
@export_group("Spawning")
## Deprecated: only used by TallGrassZones without zone_data (the legacy global pool).
## Wild species, weights and levels now live in resources/zones/*.tres (WildZoneData).
@export var wild_weight: float = 0.0
@export var in_gacha_pool: bool = true
@export_group("Visuals")
@export var placeholder_color: Color = Color.WHITE
## Assign an imported .glb here later; UI/world code can instantiate it.
@export var model_scene: PackedScene


static func tier_name(t: Tier) -> String:
	return TIER_NAMES[t]


static func tier_color(t: Tier) -> Color:
	return TIER_COLORS[t]


static func element_name(e: Element) -> String:
	return ELEMENT_NAMES[e]


static func effectiveness(attacker: Element, defender: Element) -> float:
	var row: Dictionary = _TYPE_CHART.get(attacker, {})
	return float(row.get(defender, 1.0))
