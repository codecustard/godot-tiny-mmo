# Continuum for Godot

Load levels, runs and worlds that other games published, check what they were remixed from, and publish your own. Godot 4, no dependencies, testnet.

```gdscript
var r = await Continuum.load_ref("sui:0x16fcaa609888c2e1088ead060b93abccb78b6646908613c10c422a85b38e395b")
if r.ok:
    print(Continuum.safe_text(r.record.name))
```

Install: copy this folder to `res://addons/continuum/` and enable **Continuum** under Project Settings → Plugins.

Game servers can also join a shared place (server mode): `ContinuumServer` and `ContinuumEd25519.sign`, pure GDScript; see `godot/examples/shared_place_server.gd`.

Full guide: [docs/godot.md](https://github.com/codecustard/continuum/blob/main/docs/godot.md). License: MIT.
