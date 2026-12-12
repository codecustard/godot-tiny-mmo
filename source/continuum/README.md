# Continuum glue

Uses the addon's `ContinuumLayout`, `ContinuumRecords` and `ContinuumServerLink`. Loads a [Continuum](https://github.com/codecustard/continuum) world as a zone and exports kit items as Continuum `thing` records. The addon in `addons/continuum/` is an unchanged copy (MIT); it isn't enabled as a plugin, only its static classes are used.

- `continuum_zone.gd`: a `Map` built at load time from a baked world record. Same build on server and client.
- Each place's look comes from `ContinuumMeaning`: outdoor → forest grass, indoor → buildings-inside floor + castle walls, underground → mining-cave, water → forest grass with a blue tint (the kit has no water tiles), unknown → dungeon. Dark when not lit, blue tint at night.
- `tools/meaning_notes.tscn --cases=<continuum>/conformance/cases/meaning.json --out=<dir>`: what the zone understood, for `evals/meaning/check.ts`.
- `lantern_mine.tscn` + `instance_collection/continuum/lantern_mine.tres`: the Lantern Mine zone. The portal to it is in `jail_room.tscn`.
- `continuum_export.gd`, `tools/export_item.tscn`: kit `Item` → `thing` record (`exports/wooden-pickaxe.thing.json`).
- `tests/test_layout.tscn`: layout conformance (5 cases).
- `tools/clip_driver.tscn`: demo driver (guest login → portal → mine). Not part of the game.

```sh
godot --headless --path . res://source/continuum/tests/test_layout.tscn
godot --headless --path . res://source/continuum/tools/export_item.tscn
```

Exports: add `*.json` to the client and world-server presets' include filters so the baked world ships.

## Shared place (server mode)

The world server can join a Continuum shared place for the Lantern Mine. Players in the shared room (`tunnel`, the cart tunnel) show up in other games; their players show up here as visitor figures (move, wave, jump; no chat, combat or trade; never saved). Off unless started with:

```sh
godot --headless --path . --mode=world-server \
  --continuum-relay=ws://127.0.0.1:8787 --continuum-key=user://continuum-tiny-<time>.key   # server only
```

- `continuum_bridge.gd`: the kit's mapping on `ContinuumServerLink` (which does join, signing thread, reconnect, re-send). Joins as `tiny`; enter/move/exit at most 4 Hz.
- `continuum_visitor.gd`: the visitor figure. Fixed slots in the zone's `ReplicatedPropsContainer`, so the kit's own prop sync carries them to clients.
- Key: Project > Tools > Continuum: new server key (writes to `user://`, never the repo); put the printed entry in the relay's place list.
