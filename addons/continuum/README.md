# Continuum for Godot

Load levels, runs and worlds that other games published, check what they were remixed from, and publish your own. Godot 4, no dependencies, testnet.

```gdscript
var r = await Continuum.load_ref("sui:0x16fcaa609888c2e1088ead060b93abccb78b6646908613c10c422a85b38e395b")
if r.ok:
    print(Continuum.safe_text(r.record.name))
```

Install: copy this folder to `res://addons/continuum/` and enable **Continuum** under Project Settings → Plugins.

Static helpers that work without enabling the plugin: `ContinuumRecords` (make_record, safe_text), `ContinuumLayout` (lay a world out on a grid), `ContinuumMeaning` (what a place or thing is, before you draw it), `ContinuumValidate` (world, thing, chunk, envelope checks).

Game servers can also join a shared place (server mode): add a `ContinuumServerLink` node (connect, sign on its own thread, reconnect, signals for visitors), pure GDScript; see `godot/examples/shared_place_server.gd` and docs/godot.md. Server keys: Project > Tools > Continuum: new server key, or `ContinuumServer.new_key`.

## Updating from an older copy
0.2.0 (Dec 2026) ships `ContinuumLayout`, `ContinuumRecords` and `ContinuumServerLink`; 0.3.0 adds `ContinuumMeaning` (with its generated `meaning_data.gd`). If your game wrote its own copy of any of these (same `class_name`), **remove your copy** when you update: Godot refuses two scripts with one class name. Also new: `ContinuumServer.b64url_decode` (`ContinuumTakeout.b64url` still works), `new_key`, `write_new_key`, `read_key_file`; `make_record` takes `license` and `credit` and always writes `origin.parent`.

Full guide: [docs/godot.md](https://github.com/codecustard/continuum/blob/main/docs/godot.md). License: MIT.
