class_name MoveData
extends Resource
## A battle move or world-combat ability. One .tres per move in res://resources/moves/.
## `kind` and `target` only matter in world combat; the defaults make a plain damage move.

enum Kind { DAMAGE, HEAL, HOT, TAUNT, MITIGATE, BUFF_DAMAGE }
enum Target { ENEMY, ALLY, SELF }

@export var id: StringName = &""
@export var display_name: String = ""
@export var element: CreatureData.Element = CreatureData.Element.NORMAL
@export var power: int = 40
@export_range(0.0, 1.0) var accuracy: float = 1.0

@export_group("World combat")
@export var kind: Kind = Kind.DAMAGE
@export var target: Target = Target.ENEMY
## HEAL / HOT: share of the caster's max HP (HOT: over the whole duration). MITIGATE: share of damage removed.
## BUFF_DAMAGE: share of damage added. Unused by DAMAGE and TAUNT.
@export var magnitude: float = 0.0
## Seconds an effect lasts (HOT, TAUNT, MITIGATE, BUFF_DAMAGE).
@export var duration: float = 0.0
## Flat threat added on top of the ability's normal threat (scaled HP units).
@export var threat_bonus: float = 0.0
## Real-time ability tuning. -1 = derive from power (CombatMath.cooldown/cast_time/focus_cost); the .tres files keep -1.
@export var cooldown: float = -1.0
@export var focus_cost: float = -1.0
@export var cast_time: float = -1.0
## Metres. -1 = the attacker's own reach (CombatMath.attack_range).
@export var ability_range: float = -1.0


## Facing and an enemy target are needed only for these.
func needs_enemy() -> bool:
	return target == Target.ENEMY
