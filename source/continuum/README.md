# Continuum glue

Loads a [Continuum](https://github.com/codecustard/continuum) world as a zone and exports kit items as Continuum `thing` records. The addon in `addons/continuum/` is an unchanged copy (MIT); it isn't enabled as a plugin, only its static classes are used.

- `continuum_layout.gd`: `continuum.layout/0` in GDScript (where places, paths and things go on a grid).
- `continuum_zone.gd`: a `Map` built at load time from a baked world record. Same build on server and client.
- `lantern_mine.tscn` + `instance_collection/continuum/lantern_mine.tres`: the Lantern Mine zone. The portal to it is in `jail_room.tscn`.
- `continuum_export.gd`, `tools/export_item.tscn`: kit `Item` → `thing` record (`exports/wooden-pickaxe.thing.json`).
- `tests/test_layout.tscn`: layout conformance (5 cases).
- `tools/clip_driver.tscn`: demo driver (guest login → portal → mine). Not part of the game.

```sh
godot --headless --path . res://source/continuum/tests/test_layout.tscn
godot --headless --path . res://source/continuum/tools/export_item.tscn
```

Exports: add `*.json` to the client and world-server presets' include filters so the baked world ships.
