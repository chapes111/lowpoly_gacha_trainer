# Assets: free placeholders now, your own art later

The game runs with primitive placeholder meshes. To upgrade any piece, drop a `.glb` in `assets/models/`
and point to it in `assets/asset_manifest.json`. `ModelSlot` nodes load it at startup and hide the primitives.
Delete the file (or its manifest entry) and the placeholders come back.

```json
"tree": {"path": "res://assets/models/tree.glb", "scale": 1.0, "y_offset": 0.0, "yaw_degrees": 0.0}
```
If a model faces the wrong way, change `yaw_degrees` (try 180). If it floats or sinks, change `y_offset`.

Current asset ids: `player`, `tree`, `slot_machine`, `gacha_shrine`. To add more, put a `ModelSlot` node
(scripts/world/model_slot.gd) in a scene, set its `asset_id`, and list the sibling placeholder node names.

## Free (CC0 / permissive) sources that fit a fantasy low-poly look
Check each pack's license page before use. Names below are what I know of; availability can change.
- **Kenney** (kenney.nl, CC0): Fantasy Town Kit, Nature Kit, Castle Kit, Furniture Kit.
- **Quaternius** (quaternius.com, CC0): medieval village / fantasy props / monsters / nature packs.
- **Poly Pizza** (poly.pizza): mixed licenses, so check attribution per model.
- **Fonts**: Cinzel and MedievalSharp (SIL OFL) give a fantasy title look; set them on UI labels via a `Theme`.

## Look and feel tips (classic-MMO fantasy mood)
- Keep palettes saturated and warm: golden light, green meadows, red or blue roofs, gold trim.
- Chunky shapes and hand-painted-style flat textures beat realistic ones. Avoid PBR-heavy models.
- Prefer glb packs that share one texture atlas; it keeps the web build small.

## Creatures
Set `model_scene` on each creature `.tres`. The battle UI still draws colour panels; replace
`BattleUI._make_creature_panel()` with a SubViewportContainer to show 3D models.

Keep web builds light: aim for under about 30 MB of assets total for a quick first load.
