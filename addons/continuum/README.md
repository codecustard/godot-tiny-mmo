# Continuum for Godot

Load levels, runs and worlds that other games published, check what they were remixed from, and publish your own. Godot 4, no dependencies, testnet.

```gdscript
var r = await Continuum.load_ref("sui:0x16fcaa609888c2e1088ead060b93abccb78b6646908613c10c422a85b38e395b")
if r.ok:
    print(Continuum.safe_text(r.record.name))
```

Install: copy this folder to `res://addons/continuum/` and enable **Continuum** under Project Settings → Plugins.

Static helpers that work without enabling the plugin: `ContinuumRecords` (make_record, safe_text), `ContinuumLayout` (lay a world out on a grid), `ContinuumValidate` (world, thing, chunk, envelope checks).

Game servers can also join a shared place (server mode): add a `ContinuumServerLink` node (connect, sign on its own thread, reconnect, signals for visitors), pure GDScript; see `godot/examples/shared_place_server.gd` and docs/godot.md. Server keys: Project > Tools > Continuum: new server key, or `ContinuumServer.new_key`.

Full guide: [docs/godot.md](https://github.com/codecustard/continuum/blob/main/docs/godot.md). License: MIT.
