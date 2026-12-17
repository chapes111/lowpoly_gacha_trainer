class_name SummonStyle
extends Resource
## Staging for one tier of the shrine summon cinematic (resources/summon/<tier>.tres). All times are in
## seconds from the start of the sequence at normal speed. SummonCinematic scales them for reduced effects
## (to reduced_duration) and for an x10 build-up. A missing file falls back to these defaults.

@export var tier: CreatureData.Tier = CreatureData.Tier.COMMON
@export var duration: float = 2.0
@export var color: Color = Color(0.75, 0.75, 0.78)

@export_group("Timeline")
## Charge ends and the flash fires here.
@export var flash_at: float = 0.8
## The creature appears here and takes reveal_time to arrive.
@export var reveal_at: float = 0.9
@export var reveal_time: float = 0.25
## The camera pulls back to the reveal shot from here to the end.
@export var pullback_at: float = 1.2
## Title card with name and tier (< 0: none).
@export var title_at: float = -1.0
## Sky beam fades in from here (< 0: no beam).
@export var beam_at: float = -1.0

@export_group("Camera")
@export var dolly_time: float = 0.8
## How far the camera travels from CamStart toward CamClose (0..1).
@export_range(0.0, 1.0) var dolly_amount: float = 0.5
## Orbit around the shrine during the charge (degrees).
@export var orbit_degrees: float = 0.0
## Tilt up to the sky while the beam comes down.
@export var sky_tilt: bool = false
@export var shake_time: float = 0.0
@export var shake_strength: float = 0.0

@export_group("Effects")
## Peak alpha of the single soft screen flash.
@export_range(0.0, 1.0) var flash_alpha: float = 0.45
@export var light_energy: float = 3.0
## Particle budgets (CPUParticles3D amounts). Their sum must stay <= SummonCinematic.MAX_PARTICLES.
@export var motes: int = 12
@export var ring: int = 0
@export var vortex: int = 0
@export var burst: int = 16
@export var beam_motes: int = 0

@export_group("Sound")
@export var charge_sound: StringName = &"summon_charge"
## Replays the charge sound at rising pitch during the build-up.
@export var rising_pitch: bool = false
@export var flash_sound: StringName = &"summon_flash_common"
@export var reveal_sound: StringName = &"reveal_common"

@export_group("Reduced effects")
## Total length with reduced effects on (everything is scaled to fit).
@export var reduced_duration: float = 1.2


func particle_budget() -> int:
	return motes + ring + vortex + burst + beam_motes
