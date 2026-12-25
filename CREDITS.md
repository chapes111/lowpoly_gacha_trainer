# Credits

All third-party art and audio is CC0 1.0 (public domain). Credit isn't required, but these creators deserve it.
Add a line here whenever you add an asset from a new source, and list which folder it lives in.

## 3D models
| Creator | Pack | License | Used in |
|---|---|---|---|
| Quaternius ([quaternius.com](https://quaternius.com)) | Ultimate Animated Character Pack | CC0 | `assets/models/characters/` (player: Elf; quest givers: Worker_Male, Worker_Female, OldClassy_Female, Knight_Male, Cowboy_Female) |
| Quaternius | Fantasy Props MegaKit (Standard) | CC0 | `assets/models/props/` (barrel, crate, banner, table, stool, bench, stalls) |
| Quaternius | Medieval Village MegaKit (Standard) | CC0 | `assets/models/village/` (wagon, fence) |
| Quaternius | Ultimate Monsters | CC0 | `assets/models/monsters/` (all 15 creatures) |
| Kenney ([kenney.nl](https://kenney.nl)) | Nature Kit | CC0 | `assets/models/nature/` (trees, pines, rocks, flowers, bush, mushrooms, log stack, logs, stumps, obelisk, dead tree) |

Textures in `props/` and `village/` were downscaled from 2048 to 1024 px. No other changes were made.

## Ground textures
| Creator | Asset | License | Used in |
|---|---|---|---|
| Drummyfish ([OpenGameArt](https://opengameart.org/content/4-hand-painted-ground-textures)) | 4 hand-painted ground textures: grass, dirt, pavement | CC0 | `assets/terrain/hills/textures/`: `grass_*`, `dirt_*`, `plaza.png` |
| rubberduck ([OpenGameArt](https://opengameart.org/content/handpainted-rock-textures)) | handpainted rock textures: rock_01 | CC0 | `assets/terrain/hills/textures/`: `rock_*` |

Downscaled to 512 px; displacement is packed into the colour alpha and roughness into the normal alpha.

## Addons (not CC0)
| Author | Addon | License | Used in |
|---|---|---|---|
| Cory Petkovsek, Roope Palmroos and contributors | [Terrain3D](https://github.com/TokisanGames/Terrain3D) 1.1.0 | MIT (keep `LICENSE.txt` with it) | `addons/terrain_3d/` (Linux, Windows x86_64, macOS and web no-threads binaries only) |

## Audio
| Creator | Pack | License | Used in |
|---|---|---|---|
| Kenney ([kenney.nl](https://kenney.nl)) | Casino Audio 1.1 | CC0 | `assets/audio/sfx/`: ui_click (chip-lay-1), ui_open (card-fan-1), ui_close (card-slide-1), reel_tick (chips-stack-2), reel_stop (card-place-2), coin (chips-collide-1), lever (dice-grab-1), lose (card-shove-2) |
| This project (synthesized with ffmpeg by `tools/make_sfx.py`) | - | CC0 | `assets/audio/sfx/`: win_small, win_big, jackpot, summon_charge, summon_flash_*, reveal_*, goal_complete |

The Kenney clips were converted to mono Ogg Vorbis with leading/trailing silence trimmed. No music is included.

## Code and design
Game code, scenes and placeholder art: this project (written with Claude Code).
