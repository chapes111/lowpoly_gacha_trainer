# Lowpoly Gacha Trainer (Godot 4.7+, GDScript)

Third-person low-poly hub town with a tavern casino, a gacha shrine, and 14 wild areas around it with real-time,
WoW-like creature combat: one of your creatures fights at a time while the trainer explores. Quest givers in
six hubs send you through every area. Made for the desktop;
a web build exists for sharing.
Open this folder in Godot 4.7 or newer (Project Manager > Import) and press F5.

## Setup on a new machine
- **Tools:** Godot **4.7.2** with its export templates, git, and Claude Code. Godot 4.7.2 and the Terrain3D
  addon **1.1.0** (in `addons/`, MIT) are pinned: the smoke test and the web deploy fail on other versions.
- **Asset packs are NOT in the repo.** The files the game uses are already copied into `assets/`, so the game
  runs without them; you need the packs only to add new models or sounds, or to rerun `tools/make_sfx.py`.
  Put them in `~/game-assets/` (all CC0, see `CREDITS.md`):
  - Fantasy Props MegaKit [Standard] (Quaternius)
  - Medieval Village MegaKit [Standard] (Quaternius)
  - Ultimate Animated Character Pack (Quaternius)
  - Ultimate Monsters (Quaternius)
  - Kenney Nature Kit (`kenney_nature-kit`)
  - Kenney Casino Audio (`kenney_casino-audio`: `tools/make_sfx.py` reads `~/game-assets/kenney_casino-audio/Audio`)
- **After cloning:** `godot --headless --import`.
- **Python 3** runs the generators in `tools/` (standard library only), except `tools/bake_map.py`, which needs
  numpy and Pillow (`pip3 install numpy pillow`).
- **Save and settings** live in `~/.local/share/godot/app_userdata/Lowpoly Gacha Trainer/` (`savegame.tres`,
  `settings.cfg`). Copy them over to keep your progress.

## Controls
| Input | Action |
|---|---|
| W A S D | Move (relative to camera) |
| Space | Jump |
| Click in the game | Mouse look: the pointer locks and the camera follows the mouse; walking turns the character |
| Hold right mouse | Orbit camera and steer the character to face it (WoW style) |
| Mouse wheel | Zoom (SpringArm3D pulls in against walls) |
| E / F | Interact (slot machines, shrine, merchant, quest givers) |
| L | Quest log: quests by area, Track (up to 5 on the HUD), Show the way (gold beam), Abandon |
| P | Party screen: choose and order your 6 battle creatures (also from the shrine's Manage Party button) |
| Esc | Clear the combat target, free the mouse, or close an open menu (opening any menu also frees it). With nothing open and the mouse free: pause menu (Resume, Settings, Controls, Replay tutorial, New Game) |
| H | Controls: the full key list (ignored while another menu is open) |
| Tab / Shift+Tab | World combat: next / previous wild creature in front of the camera |
| 1-6 | World combat: the abilities of the creature you control (takes control of it). Face your target: hold right mouse to turn |
| Z / X / C | Make your 1st / 2nd / 3rd party creature the active one (not during combat) |
| T | World combat: throw your cheapest orb at the target (2.5 s; T again or moving cancels) |
| M | World map (Esc or M closes it). Right-click on it: set a waypoint for the gold beam; right-click it again to clear it |
| - / = | Minimap zoom (also the round buttons on its rim) |
| Shift+M | Mute / unmute (also in Settings) |
| F1 or ` | Debug panel (tokens, pity, heal, forced battle, grant creature, +500 XP / set lead level, print XP curve, teleport to each area and quest hub, force encounter, turn-based battle, print spawn table, log ability presses, +10 of every item, clear inventory, print economy report, finish focused quest, reset all quests, quest pacing report, reveal map, reset map discovery, restart tutorial, skip to tutorial step N, reset all tips, slot landing test, next spin jackpot, preview summon per tier, volume/mute, reduced effects, skip summon cinematics, save wipe, party test) |

## Desktop builds
Presets `macOS` (universal, signed ad hoc with the system `codesign`) and `Windows` (x86_64):
Project > Export, or from a terminal (create the folders first):
```
godot --headless --export-release "macOS" "build/mac/Lowpoly Gacha Trainer.app"
godot --headless --export-release "Windows" build/windows/LowpolyGachaTrainer.exe
```
They are not signed by a registered developer, so another computer warns on the first start. The desktop save is
separate from the browser one.

## Run in the browser
The project uses the Compatibility (WebGL 2) renderer, which is what Godot web exports require.

1. In Godot: **Editor > Manage Export Templates** and download the templates once.
2. **Project > Export**: a `Web` preset already exists. Export to `build/web/index.html`.
   Or from a terminal: `python3 tools/serve_web.py --export` (needs `godot` on PATH, or set `GODOT=/path/to/godot`).
3. Open http://localhost:8060 (served by `tools/serve_web.py`, caching disabled so refresh = latest build).

**Shareable link:** set Settings > Pages > Source to "GitHub Actions" in the GitHub repo, then start
Actions > Deploy Web Build > Run workflow. Pushing or merging publishes nothing. `.github/workflows/deploy-web.yml`
exports and publishes it, in the pinned image `barichello/godot-ci:4.7.2`. Its steps are in
`.github/scripts/web_build.sh`; an error from the addon or a script, or a missing web file, stops the deploy.

**Maps, world and terrain:** every map is a config module, `tools/maps/<id>.py` (Route 1: `tools/maps/route1.py`):
size, terrain shape, areas and camps, quest givers, hubs, quests, safe zones, scatter rules and its town. Every
generator takes `--map <id>` (default `route1`) and reads it through `tools/maplib.py`:
`tools/generate_heightmap.py` makes the hills, their tint and the grove list (`tools/make_ground_textures.py` packs
the painted textures, shared by every map), `godot --headless res://tools/bake_terrain3d.tscn -- map=<id>` turns
them into Terrain3D data, `tools/generate_camps.py` places the camps, `tools/generate_quests.py` writes the quests,
NPCs and the map's `MapData`, `tools/generate_world.py` writes the map's scene `scenes/maps/<id>.tscn` (built with
the shared kit in `tools/worldkit.py`) and the shell `scenes/main.tscn`, and `tools/bake_map.py` bakes its map
textures. Game code asks `WorldTerrain` for heights. Without the addon, plain placeholder ground is built instead.
For a map whose ground changed, run them in order:
```
python3 tools/generate_heightmap.py --map larkhaven
godot --headless res://tools/bake_terrain3d.tscn -- map=larkhaven
python3 tools/generate_camps.py --map larkhaven     # --check: compare only
python3 tools/generate_quests.py --map larkhaven    # --check, --table
python3 tools/generate_world.py --map larkhaven
godot --headless --import
```
`scenes/main.tscn` and `scenes/maps/*.tscn` are generated: change the config or the kit, never the scenes.

**Benchmark:** `godot res://tests/world_bench.tscn -- novsync`, or export the `WebBench` preset and run
`python3 tools/serve_bench.py`.

Web notes: saves persist in the browser (per site). Click the canvas first so it gets keyboard and pointer lock.
Esc releases the pointer; click the game to lock it again. The game also autosaves when the tab loses focus.

## First start and the tutorial
The game opens on a start menu: Continue (only when a save exists), New Game (asks before erasing a save,
then restarts the world), Settings (Volume, Mute, Reduced effects, Skip summon cinematics, Show minimap, Rotate
minimap with the camera, Replay tutorial;
the same values the F1 panel shows) and Controls. The first click is also what lets the browser play sound.

A new game starts a short tutorial: a goal panel under the token count (with Skip tutorial) and a gold beam
over the next place to go (a flat ring under Reduced effects). The goals are: move, visit the shrine, summon
once, head for Goldmeadow, win or catch a wild creature, visit the merchant. Finishing pays a one-time
bonus (`Economy.TUTORIAL_REWARD`, once per save even after a replay). One-time hint cards explain the battle
menu, the pity bar, fainting, level-ups, duplicates and rare summons. Saves from before the tutorial existed
load with it finished and with no hints.

When the tutorial ends (or is skipped), its last card and the gold beam send you to Elder Maren by the fountain,
the first quest giver. Two one-time tips follow: on the first accepted quest (L opens the log) and when a quest is
first ready to turn in. They also show on old saves that finished the tutorial. A third one-time tip, on the first
area or place found after the tutorial, explains the world map (M) and waypoints.

## Party test (dungeon stage 1)

Dungeons are fought with three creatures: you control one, the other two play their role. The team is party slots 1-3,
locked inside, and a creature that faints in a won fight gets up at 25% HP. No dungeon map exists yet, so F1 has a test:

- **Test trio (Lv 20):** a temporary Reefclaw (tank), Thornstag (healer) and Voltlynx (damage). Z/X/C or the party
  frames change who you control.
- **Test pack (x2):** three Lv 20 mobs with double HP and damage, ahead of the camera. Walk out of town first.
- **End test:** your own team, tokens, items and quests come back. Nothing is saved while a test runs (the screen says
  "TEST: not saving"), and quitting leaves your save as it was.

## Maps
- **One map at a time.** The world is a chain of maps joined by gates: Route 1 (1 km, Lv 3-18) and Larkhaven
  (512 m, Lv 18-20, east of Route 1). Walking into a gate asks "Travel to Larkhaven, Lv 18–20?"; Travel fades to a
  "Travelling to Larkhaven…" card while the next map loads (about 1.5 s on the desktop). Route 1's East Gate opens
  after Warden Sol's "The Road East"; you can't leave mid-fight. Larkhaven's East Gate is closed ("Road closed,
  coming soon"). A whiteout respawns you in the current map's town. F1 has "Open all gates" and "Travel to map".
- **Where you stand is saved**: the map, the spot and the facing, written from your last spot out of combat (a
  save never puts you in the middle of a fight). After a load, nearby mobs leave you alone for 3 s. Older saves
  and New Game start at Goldmeadow.
- **Minimap** (top right of the HUD, 180 px): the baked map of Route 1 around you, north up (Settings can rotate it
  with the camera), the current area's name under it. It shows the village, the quest hubs and the gate once found,
  the givers' quest marks (`!` / `?`) and a gold arrow on its rim towards your quest goal or waypoint. `-` / `=` zoom
  (80 to 300 m across, saved). Settings > Show minimap hides it.
- **World map** (M): the whole route with a title cartouche and a compass rose. Areas you haven't visited are grey
  "???"; visited ones show their name and level band (where labels would overlap, the name only: the levels are in
  the tooltip). Hover an area for its levels and species, or the village, a hub or the gate for its quest givers.
  A gold ring marks your focused quest's area. Right-click sets a waypoint (the gold beam follows it until you
  arrive); right-click it again to clear it. Like every menu it freezes the fight around you.
- **Discovery**: walking within 40 m of a hub or the gate finds it ("Discovered ..."), and areas count as found
  when you enter them. Both are saved (`SaveData.discovered_pois`, `visited_zones`); the village is always known.
- **Quests across maps**: a goal on another map points the gold beam at the gate towards it, and the quest log adds
  the map's name ("Talk to Reeve Corvin (Larkhaven)").
- **Data**: one `MapData` per map (`resources/maps/<id>.tres`, written by `tools/generate_quests.py`) with its
  bounds, places, safe zones, gates, respawn point and two textures, both baked by `tools/bake_map.py`: the world map is a painted map (hill and
  tree glyphs, inked ridges and road, parchment), the minimap an orthographic render of the real world
  (`tests/world_bench.tscn -- only=ortho`, then `bake_map.py --render`). Lossless WebP masters in git, imported
  as lossy WebP (0.9 and 0.85). Rerun both when the ground changes.

**The Mournbriar** (dungeon, stage 2: walk only, no creatures yet). The Briar Gate on Larkhaven's north edge opens
after "Thinning the Moor" (or F1: "Open all gates", or pick the map and Travel). You go in with party slots 1-3. A
forest maze with a chest loop and two dead ends; glowing mushrooms mark the main path. F1 "Dungeon light" switches
between dim and bright. A save made inside loads you at the entrance. The layout is `tools/maps/mournbriar.py`
(`walkable()` drives the banks, the trees and the path grid); rebuild with `generate_heightmap.py`,
`generate_quests.py`, `tools/bake_terrain3d.tscn`, `generate_camps.py` and `generate_world.py`, then the map images.
`godot --resolution 1920x1080 res://tests/world_bench.tscn -- only=dungeon novsync shots=DIR` takes screenshots and
measures fps.

## Where things are
- **Tavern** (west, door faces south): 3 slot machines against the back wall.
- **Shrine** (plaza, east of the tavern): summon creatures, view roster, free team heal.
- **Merchant** (plaza, west of the fountain): buy orbs and potions, sell items back at half price.
- **Wild areas**: 14 themed areas around the village, from Goldmeadow (Lv 3-5, north-east of the gate) to
  Thornreach (Lv 16-18, far south-east). A sign with the levels stands where you arrive; the land between is empty.
  - All of them use **world combat**: wild creatures live in camps of one or two, about 30 m apart. Tab picks a target and 1-6 or a creature
    attacking you hands control and the camera to your lead creature, which auto-attacks in range. Your
    creature must face its target (the front half, `CombatConfig.FACING_HALF_ANGLE`) to swing, start an
    ability or throw; turning in place never interrupts a cast, moving does. The target has a red ring
    under it, and every nearby, hurt or fighting mob shows an HP bar under its name (red border on your
    target). Kills pay tokens and XP (less XP from creatures 3 or more levels under yours, see
    `CombatConfig.xp_level_share`), T throws an orb. A fainted creature swaps to the next one; with none
    left you white out. Mobs give up past 30 m from home or at the village edge (the village is a safe zone).
  - The old turn-based battle opens only from F1 ("Turn-based battle").
- **Quest hubs**: Elder Maren at the fountain, then six hubs with crates, barrels and torches: Brightfield
  Farmstead (on the path east), Millbrook Mill (west), Greenwood Lodge (far west), Northwatch Camp (north),
  Saltmarsh Landing (south-east) and Eastwatch Post (east, with Warden Sol at the east gate). F1 teleports to each.
- **Larkhaven** (through Route 1's East Gate): a small town round a cobbled square. The Sleeping Lark inn
  (Innkeeper Mabry heals your team and saves; the inn's door is where you respawn), a merchant, a gacha shrine, a
  well, market stalls and cottages. Givers: Gatewarden Ilse (West Gate), Reeve Corvin (square), Scout Tamsin (East
  Gate), with three quests. Outskirts: North Moor, South Fen and East Scrub, Lv 18-20.

## Folder structure
```
res://
├── project.godot
├── autoload/
│   └── game_manager.gd            # Autoload: tokens, inventory, pity, roster, save/load, UI input lock, event signals
├── resources/
│   ├── creature_data.gd           # CreatureData  (species .tres)
│   ├── creature_instance.gd       # CreatureInstance (owned creature: level, XP, HP, duplicates)
│   ├── move_data.gd               # MoveData (.tres)
│   ├── item_data.gd               # ItemData: orb / heal / revive / quest item
│   ├── wild_zone_data.gd          # WildZoneData: a wild area's encounter table (+ wild_entry.gd: species, weight, levels)
│   ├── quest_data.gd, objective_data.gd, npc_data.gd  # quests, their objectives, quest givers
│   ├── map_data.gd, map_poi.gd    # MapData (bounds, texture, places) and MapPoi (village, hub, gate)
│   ├── maps/<id>.tres             # each map's data: Route 1, Larkhaven, the Mournbriar (tools/generate_quests.py)
│   ├── save_data.gd               # SaveData (saved to user://savegame.tres)
│   ├── creatures/*.tres           # 15 species (5 Common, 4 Rare, 3 Epic, 3 Legendary)
│   ├── moves/*.tres               # 17 moves
│   ├── items/*.tres               # 6 shop items + 4 quest items (route1.*)
│   ├── quests/*.tres, npcs/*.tres # 18 + 3 quests, 9 + 3 givers (Route 1, Larkhaven; tools/generate_quests.py)
│   ├── areas/*.tres               # 14 AreaData with their SpawnCamps (tools/generate_camps.py)
│   └── zones/*.tres               # turn-based tables: goldmeadow_grass, whisperwood, thornreach
├── export_presets.cfg             # Web, WebBench, macOS and Windows export presets
├── .github/workflows/deploy-web.yml  # publish to GitHub Pages (started by hand)
├── assets/                        # models/ + asset_manifest.json (see assets/README.md); map/route1{,_minimap}.webp (tools/bake_map.py)
├── scenes/
│   ├── main.tscn                  # the shell: the current map as "Map", player, HUD, menus, combat (tools/generate_world.py)
│   ├── maps/<id>.tscn             # one per map: terrain, town, wild areas, givers, gates, scatter (tools/generate_world.py)
│   ├── player/player.tscn
│   ├── props/lowpoly_tree.tscn
│   ├── interactables/slot_machine_station.tscn
│   ├── interactables/gacha_shrine.tscn
│   ├── interactables/merchant.tscn
│   ├── world/tall_grass_zone.tscn
│   ├── world/wild_mob.tscn         # pooled wild mob shell (model and nameplate built in code)
│   └── ui/{hud,slot_machine_ui,gacha_ui,battle_ui,party_ui,shop_ui,debug_panel,onboarding,start_menu,settings_panel,controls_panel}.tscn
├── scripts/
│   ├── data/creature_db.gd        # scans resources/ for creatures + moves
│   ├── data/economy.gd            # Economy: pull cost, rewards, bonuses, starter kit, economy report
│   ├── data/leveling.gd           # Leveling: XP curve, rewards, tuning constants
│   ├── player/{player_controller,camera_rig,locomotion}.gd
│   ├── interaction/interactable.gd
│   ├── casino/{slot_machine_logic,slot_machine_ui,slot_machine_station,slot_reels_3d,slot_symbols}.gd
│   ├── gacha/{gacha_system,gacha_ui,gacha_shrine}.gd
│   ├── shop/{merchant,shop_ui}.gd
│   ├── onboarding/{tutorial_steps,onboarding,goal_marker}.gd  # tutorial goals, tracker, marker, hint cards
│   ├── quests/quest_rules.gd      # QuestRules: states, progress, markers (pure, tested)
│   ├── quests/{quest_manager,quest_giver,quest_dialog,quest_log,quest_tracker}.gd
│   ├── map/{map_math,map_settings,map_icons}.gd  # map coordinates (pure, tested), minimap settings, map icons
│   ├── map/{minimap,world_map}.gd, map/minimap.gdshader  # HUD minimap and the world map (M)
│   ├── battle/{battle_state,battle_ui,battle_rewards,tall_grass_zone}.gd
│   ├── combat/{combat_config,combat_math,combat_unit,combat_sim}.gd  # world combat rules (pure, tested)
│   ├── combat/{combat_rules,threat_table,status_effect,companion_ai}.gd  # party rules (pure, tested)
│   ├── combat/companion_driver.gd  # plays the creatures you don't control
│   ├── combat/{world_combat,creature_avatar,wild_mob,mob_spawner,combat_text,target_ring,overhead_bar}.gd
│   ├── ui/{ui_kit,modal_ui,game_hud,party_ui,debug_panel,fx_settings}.gd
│   ├── ui/{start_menu,settings_panel,controls_panel,combat_hud}.gd
│   └── world/main.gd
├── tests/smoke_test.{tscn,gd}    # headless smoke test (see Testing)
├── tests/fixtures/pre_xp_save.tres  # save from before levelling (old-save compatibility check)
├── tools/bake_map.py              # bakes the world map (and, from a render, the minimap) textures (--check: up to date?)
├── tools/maps/<id>.py, maplib.py  # per-map config read by every generator (--map <id>); worldkit.py = shared building kit
└── tools/{generate_content.py,generate_quests.py,generate_world.py,make_sfx.py,serve_web.py}   # regenerate .tres / scenes / sound effects (make_sfx.py <id> = only that one), serve web build
```

## Scene trees
```
Main (Node3D, main.gd)          # scenes/main.tscn: the shell, loaded once
├── Map (MapRoot, map_root.gd)  # the current map: an instance of scenes/maps/<id>.tscn (Route 1 at start)
│   ├── WorldEnvironment        # procedural sky + fog
│   ├── Sun (DirectionalLight3D)
│   ├── SpawnPoint (Marker3D)   # whiteouts, falls and new games land here
│   ├── Terrain
│   │   ├── WorldTerrain        # terrain3d_backend.gd: the map's Terrain3D ground (layer 1 "world") or placeholder
│   │   ├── TownPlaza, FarGround
│   │   └── WorldBounds         # invisible walls
│   ├── Backdrop                # mountain ring outside the map's edge
│   ├── Town
│   │   ├── Tavern              # Floor, Walls (StaticBody3D), Roof, BarCounter, Tables, lights
│   │   │   └── SlotMachine0..2 # instances of slot_machine_station.tscn
│   │   ├── GachaShrine         # instance of gacha_shrine.tscn
│   │   ├── HouseA..C, LampPosts, Gate, Trees
│   ├── WildZone
│   │   ├── Grass_<area id>_<n> # grass to look at (tall_grass_zone.tscn, encounters off)
│   │   ├── Sign_<area id>      # sign: name + level range
│   │   └── WildTree*, Rock*, Decor*, DeadTree*
│   ├── TeleportPoints          # Marker3Ds: Town, one per area and one per hub (F1 teleports)
│   ├── Quests                  # Hub_<name> (props) with Giver_<npc> (quest_giver.gd, an Interactable)
│   └── Scatter                 # world_scatter.gd: trees, bushes and rocks (MultiMeshes per cell)
├── MapManager (Node)           # the current map's MapData: safe zones, town name, spawn point
├── MobSpawner                  # fills the current map's spawn camps near the player with WildMobs (layer 7 "mob")
├── Player                      # instance of player.tscn
├── HUD (CanvasLayer)           # layer 5 (TrackerSlot under the stats holds the tutorial goal panel; Minimap top right)
├── BattleUI (CanvasLayer)      # layer 10, listens to GameManager.wild_battle_requested
├── DebugPanel, PartyUI
├── Onboarding (Node)           # tutorial: listens to GameManager.game_event; GoalMarker + TipLayer (layer 25)
├── StartMenu (CanvasLayer)     # layer 30: boot menu and Esc pause menu
├── SettingsPanel, ControlsPanel  # layer 31
├── WorldMap (CanvasLayer)      # layer 12: the world map (M), a ModalUI
├── QuestManager (Node)         # quest state; builds QuestDialog, QuestLog and QuestTracker (+ QuestBeam, waypoint)
├── WorldCombat (Node)          # last, so its input runs first (Esc clears a target before the pause menu);
│                               #   CreatureAvatar (layer 6 "creature"), TargetRing, CombatText
└── CombatHUD (CanvasLayer)     # layer 6: target / creature frames, hotbar, cast bar

Player (CharacterBody3D, player_controller.gd)       layer 2 "player", mask 1
├── CollisionShape3D (Capsule)
├── ModelPivot (Node3D)         # rotates to face movement / camera
│   ├── ModelSlot (Node3D)      # <-- drop your player .glb here
│   ├── PlaceholderBody (MeshInstance3D, capsule)
│   └── PlaceholderNose (MeshInstance3D)  # marks the -Z forward direction
├── CameraRig (Node3D, camera_rig.gd)   # top_level; follows the trainer, or the creature in world combat
│   └── SpringArm3D                      # pitch + zoom + wall collision
│       └── Camera3D
└── InteractionSensor (Area3D)  # mask = layer 4; finds the nearest Interactable

SlotMachineStation (Area3D, Interactable)   layer 4 "interactable"
├── ModelSlot, Cabinet, Screen, Lever, LeverKnob
├── Solid (StaticBody3D) / CollisionShape3D
├── TriggerShape (CollisionShape3D)
└── SlotMachineUI (CanvasLayer)   # Control tree built in code

GachaShrine (Area3D, Interactable)
├── ModelSlot, Base, Pillars A-D, Crystal (+OmniLight3D)
├── Solid, TriggerShape
└── GachaUI (CanvasLayer)

TallGrassZone (Area3D)            layer 5 "encounter_zone", mask 2
└── CollisionShape3D              # box shape + grass tufts + ground patch built in _ready()
```

## Systems at a glance
- **GameManager**: `add_tokens / spend_tokens`, pity get/set, `add_creature` (a duplicate species adds +5% stats
  to the owned one instead of a second copy; catching one at a higher level also raises the owned one to that level,
  summoning doesn't), `get_party()` (first 6 roster entries), `get_storage()` (the rest),
  `swap_roster(a, b)` / `move_roster_to_front(i)` (reorder and save), `save_game / load_game`
  (a `SaveData` .tres in `user://`), `push_ui_lock / pop_ui_lock` (freezes player + camera while menus are open).
  `game_event(id, data)` is a decoupled event signal (moved, shrine_opened, pull_done, area_entered,
  battle_started, battle_won, creature_caught, creature_fainted, level_up, shop_opened, slots_opened,
  item_gained, npc_talked, quest_accepted, quest_ready, quest_turned_in); gameplay code only emits it. World
  `battle_won` and `creature_caught` carry `species_id`, `level`, `area_id` and `camp_id`.
- **Onboarding** (`Onboarding`, `TutorialSteps`): the step lives in `SaveData.tutorial_step` (old saves load as
  done). `pull_done` is sent when the pull is committed; during a summon cinematic the tutorial still advances
  and saves at once but holds its chime, tracker update and cards until the cinematic ends. If a replayed
  tutorial reaches the summon goal short of tokens, the shrine lends the difference once per save; after that
  the goal is passed instead, so no step can stall.
- **Slots**: weights 32/24/18/13/8/5, triple payouts x8/14/28/55/130/350, pair on reels 1-2 pays x0.5.
  Theoretical return is about 93% (the game prints the exact RTP at startup). Bets 10/20/50/100.
  The reels are 3D drums with 3D symbols (`SlotSymbols`, text labels as fallback), a lever, a marquee and a
  win light. Teasing: when reels 1-2 match, reel 3 slows down and stops later (+1.0 s, +1.6 s for Orb/Gem/Seven),
  with chasing lights and sparks. It is visual only: the result is rolled before the reels move. Wins spark
  (`CPUParticles3D`, at most 132 at once), a jackpot adds a coin shower. F1 > Reduced effects (saved in
  `settings.cfg`) turns off sparks and flashing. Triples and jackpots print a `SlotFX` frame-time line.
- **Gacha**: 50 tokens per pull (x10 = 500). Rates Common 60 / Rare 28 / Epic 9 / Legendary 3. The pity counter counts pulls
  since the last Legendary; pull #50 is a guaranteed Legendary. New creatures start at Lv 5/10/15/20 by tier.
  After the pull is decided and saved, a summon cinematic plays (`SummonCinematic`; timings in
  `resources/summon/`): Common 2 s, Rare 3 s, Epic 4.5 s, Legendary 7 s with a light beam and a title card. The
  creature appears on the pedestal with a name plate. An x10 plays a shorter build-up, then up to 3 Epic/Legendary
  highlights, best last. Esc, Space, a click or the Skip button skips straight to the results. It is visual only.
  "Skip cinematics" (shrine menu or F1) turns it off. Reduced effects makes it shorter, with no particles or shake.
  Each cinematic prints a `SummonFX` frame-time line.
- **Turn-based battles** (F1 only, kept for a later mini-game): Speed decides turn order. Type chart, accuracy,
  same-element bonus. Orbs come from your inventory (Basic x1.0, Great x1.5, Ultra x2.2 catch chance), and the
  catch chance rises as the wild creature's HP drops. Items (Potion, Super Potion, Revive Herb) cost your turn.
  Winning pays tokens; losing the whole team costs 20 tokens and sends you back to town (team healed).
- **Shop and inventory** (`Merchant`, `ShopUI`, `ItemData`): counts are saved in `SaveData.inventory`.

  | Item | Effect | Price | Sells for |
  |---|---|---|---|
  | Basic Orb | catch x1.0 | 8 | 4 |
  | Great Orb | catch x1.5 | 20 | 10 |
  | Ultra Orb | catch x2.2 | 45 | 22 |
  | Potion | +40 HP (not fainted) | 12 | 6 |
  | Super Potion | +120 HP (not fainted) | 30 | 15 |
  | Revive Herb | fainted only, back at 50% HP | 40 | 20 |

  New games start with 250 tokens, 5 Basic Orbs and 2 Potions (old saves keep what they have; no kit).
  Heal items also work from the party screen (P > select > Use item). The HUD shows orb and potion counts.
- **Economy** (`Economy`, scripts/data/economy.gd): a win pays `round((8 + 1.25 * wild level) * tier)` + 0-4
  tokens (Common 1 / Rare 1.25 / Epic 1.6). The first visit to each wild zone pays 25 / 50 / 100 once per save.
  With casual item use that is a summon every ~4 battles (Goldmeadow 4.5, Whisperwood 3.9, Thornreach 3.7);
  F1 > Print economy report shows the full table and the assumptions. Slots are unchanged (RTP about 93%).
- **Party** (P, `PartyUI`): the party is the first 6 roster entries, so order is saved with no extra data.
  Click one creature, then another, to swap them (within the party or with storage). Each creature shows its role
  and its abilities (Focus, cooldown, cast time, range, unlock level). Set as active moves the selection to slot 1
  and puts it in the world (not during combat).
- **Roles and solo combat** (`RoleData`, kits in `tools/generate_content.py`): every creature is a tank, healer or
  damage dealer with its own ability kit (unlocks at Lv 1, 1, 3, 6, 10, 15). In the open world one creature fights
  (`CombatConfig.ACTIVE_PARTY_SIZE` 1); when it faints the next living party member steps in on the spot. Each role
  is tuned to fight alone: median fight against one same-level wild creature, damage 18 s, tank 21 s, healer 23 s
  (the smoke test holds the bands 12-20, 18-26 and 18-28 s). The 3-creature party with threat, companions and party
  frames is built but off, kept for dungeons (`WorldCombat.party_size = 3`). A mob brings only its camp partner.
- **Areas and camps** (`AreaData`, `SpawnCamp`, `resources/areas/*.tres`): each area is a circle with a level band
  and its camps (place, species and weights, levels, one mob or a pair). `python3 tools/generate_camps.py` writes
  them from the `AREAS` table in the map's config (`tools/maps/route1.py`): at least 24 m apart, under 25 degrees, 20 m off the path, never near the village.
  To place a camp by hand, edit it and set `locked`; the generator then keeps it. `MobSpawner` wakes camps within
  110 m and puts them to sleep beyond 150 m; a camp refills 30 s after a kill. Epics are 2% of three far areas,
  Legendaries are summon-only.
- **Turn-based zone tables** (`WildZoneData`, `resources/zones/*.tres`), used by the old battle and the economy and
  XP reports: each TallGrassZone with encounters on points at a zone that lists its
  species (weight, min/max level), encounter chance and step distance. Patches without `zone_data` use the old
  global pool (`CreatureData.wild_weight`, deprecated) and their own exported levels and chance.

  | Zone | Levels | Chance | Species |
  |---|---|---|---|
  | Goldmeadow Grass | 3-7 | 12% | Commons only: Leafkit, Pebblepup, Sparkmouse, Splashling, Emberpup |
  | Whisperwood | 8-14 | 12% | Emberpup, Splashling, Sparkmouse, Pebblepup; Rares (Cinderfox, Reefclaw, Thornstag, Voltlynx) 18.5% |
  | Thornreach | 12-20 | 14% | Rares 88%, Pebblepup 10%, Epics (Duskwolf, Magmadrake, Tideserpent) 2% at Lv 17-20 |

  Legendaries are gacha-only. The banner shows the area you are in with its level range ("Wilds" between
  areas after 1.5 s, "Goldmeadow Village" inside the gate), and the first visit to each zone per session shows a toast.
- **Quests** (`QuestData`, `QuestRules`, `QuestManager`; ids `route1.<name>`): a giver shows a yellow "!" for a
  quest you can take, a grey "!" for one you are too low for (the active creature's level), a grey "?" while
  in progress and a yellow "?" when ready; markers show within 40 m. Objectives: kill, collect (quest items drop
  only while the objective is open), catch, visit an area and talk to an NPC; kills and catches count only
  inside the quest's area. Progress is saved in `SaveData.quests`, turned-in ids in `completed_quests`.
  Turn-in pays XP to the active creature, tokens and items, once. Rewards follow formulas: tokens are 25% of what
  same-level kills pay in the time the quest takes (`Economy.QUEST_TOKEN_SHARE`), XP is 1 same-level kill
  (`Leveling.QUEST_XP_KILLS`). The HUD tracker lists up to 5 tracked quests under the tutorial goal and folds
  them to one line each when space runs out; the gold beam points to the focused quest's next objective.
  Quest items are never sold or used and are removed on turn-in or abandon. Givers animate only within 60 m.
- **Levelling** (`Leveling`, `CreatureInstance.add_xp`): max Lv 50. XP to the next level is
  `round(4.7 * level^1.8)` (Lv5 needs 85, Lv20 needs 1,033). A win pays `3.5 * wild level` XP times the tier
  (Common 1 / Rare 1.5 / Epic 2.2 / Legendary 3), +/-10%, to every creature that was active at any point in the
  battle, fainted ones included. A capture pays half; fleeing or losing pays nothing. A level-up adds the
  max-HP gain to current HP (no full heal; fainted creatures stay fainted). F1 > Print XP curve shows the table.

## Swapping in your own art
See `assets/README.md`. Short version: drop a `.glb` in `assets/models/` and edit `assets/asset_manifest.json`.
- **Player / stations / trees**: handled by `ModelSlot` nodes + the manifest (no scene editing needed).
- **Creatures**: set `model_scene` on a creature `.tres`; the battle screen shows it (`CreatureView`). Its world size,
  HP-bar height and painted preset are `model_scale`, `plate_height` and `paint_preset` (`tools/generate_content.py`,
  `VISUALS`).
- **Painted look**: characters (manifest entries with `"painted": true`) and every creature model wear
  `scripts/fx/painted_character.gdshader` through `PaintedLook`: baked vertex AO (`tools/import/character_ao.gd`,
  the glTFs' import script), a soft light ramp, a warm rim and a painted detail from
  `tools/gen_painted_textures.py`. Settings > Outlines adds a thin outline; F1 > Painted look switches it off to
  compare.
- **UI look**: all code-built menus share `scripts/ui/ui_kit.gd`. Assign a `Theme` there or on the CanvasLayers' children.

## Adding content
- New creature: duplicate any file in `resources/creatures/`, edit it in the Inspector. It joins the gacha pool of its
  tier automatically. To make it appear in the wild, add it to an area in `tools/generate_camps.py`.
- New wild area: add a line to `AREAS` in the map's config, `tools/maps/<id>.py` (place, radius, levels, species, grass colour),
  run it, then run `tools/generate_world.py` (grass, sign, props, teleport point).
- New move: duplicate a file in `resources/moves/` and reference its id in a creature's `move_ids`.
- Tune the economy in `Economy` (pull cost, rewards, bonuses), `GachaSystem` (rates, pity), item prices in
  `resources/items/*.tres`, and `SlotMachineLogic` (weights, payouts).
- New item: duplicate a `resources/items/*.tres` and give it a new `id`; it appears in the shop automatically.
- New quest, quest giver or hub: edit the tables in the map's config, `tools/maps/<id>.py` (rewards come from the formulas in `tools/generate_quests.py`),
  run it (`--check` validates only, `--table` prints the quest table), then run `tools/generate_world.py`.

## Testing
Tested headless on Godot 4.7.2: no errors or GDScript warnings.
Run the smoke test after changes:

```
godot --headless res://tests/smoke_test.tscn
```

It checks the creature/move data, slot RTP, gacha rates/pity/duplicates, 200 random battles, save/load,
and drives every menu (slots, shrine, debug panel, a battle win and a whiteout). For world combat it checks
the damage formula against the turn-based one, hit/crit rates, timers, time-to-kill bands, mob aggro/leash/
safe zone/pooling, camp streaming and the camp rules, solo role bands, the one-creature open world and the
3-creature mode, every ability press and its reason, Tab targeting (also with a focused button), possession, rewards,
whiteout, orb throws, the HUD, facing, the target ring, HP bars, stable resource counts during a fight and
the tutorial walkthrough in Goldmeadow. For quests it checks states, gating, progress and kill credit by
area, drops, rewards paid once, abandon, save and reload, givers and markers, the dialog, log, tracker and beam,
the HUD layout with five tracked quests, the one-time tips and every Route 1 quest's targets, levels and hub
spacing. For maps it checks the coordinates, the baked texture and bounds, discovery (save, reload, old saves),
minimap icons against the quest markers, zoom, settings, no per-frame allocations, the world map's labels at
1280x720 and 1920x1080, tooltips, the objective ring, waypoints and the M / Shift+M keys. It prints PASS/FAIL per check
and exits 1 on any failure. It writes only to `user://smoke_test_save.tres` (via `GameManager.save_path`)
and deletes it afterwards, so your real save is never touched.

For a stricter pass, run it with an `override.cfg` that turns warnings into errors (see CLAUDE.md).
Movement, camera, pointer lock and how the areas feel still need a manual play session (see ROADMAP.md).
