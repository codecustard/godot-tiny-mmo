# Continuum for Godot

Load levels, runs and worlds that other games published, check what they were remixed from, and publish your own. Godot 4, no dependencies, testnet.

```gdscript
var r = await Continuum.load_ref("sui:0x16fcaa609888c2e1088ead060b93abccb78b6646908613c10c422a85b38e395b")
if r.ok:
    print(Continuum.safe_text(r.record.name))
```

Install: copy this folder to `res://addons/continuum/` and enable **Continuum** under Project Settings → Plugins.

Static helpers that work without enabling the plugin: `ContinuumRecords` (make_record, safe_text), `ContinuumLayout` (lay a world out on a grid), `ContinuumMeaning` (what a place or thing is, before you draw it), `ContinuumValidate` (world, thing, chunk, envelope checks).

Make your game composable: `check.gd` is the base for your game manifest's headless `check` (override `check(config)`; it waits for autoloads, prints the result as the last line, exits 0/1, times out). See docs/games.md#writing-a-check.

Game servers can also join a shared place (server mode): add a `ContinuumServerLink` node (connect, sign on its own thread, reconnect, signals for visitors), pure GDScript; see `godot/examples/shared_place_server.gd` and docs/godot.md. Server keys: Project > Tools > Continuum: new server key, or `ContinuumServer.new_key`.

## Updating from an older copy
**Which version you have:** `plugin.cfg` (`version=`). Copied the addon a while ago? Compare it with the latest and copy the whole folder again. 0.5.1 (Dec 12, 2026): `ContinuumServerLink.bbcode_handles` (false = plain handles for a `Label`); `moved`/`acted` carry `handle`. 0.5.0 (Dec 11, 2026): `ContinuumServerLink.start_watch` (read-only, no key), joins sign the relay's `hello` nonce, reconnect capped at 5 s with jitter, unplaced visitors at `spawn_room`/`spawn_at`; `ContinuumServer.join_body`, `check_join`, `spawn_spot`, `can_travel`. 0.4.0 (Dec 11, 2026): `check.gd` (a manifest's headless check), `ContinuumServerLink` `heartbeat` / `join_timeout`, visitors `exited` (`lost: true`) when the line drops, `disconnected` once per outage, visitor events only for `id@server` addresses and after `entered`. 0.2.0 (Dec 2026) ships `ContinuumLayout`, `ContinuumRecords` and `ContinuumServerLink`; 0.3.0 adds `ContinuumMeaning` (with its generated `meaning_data.gd`). If your game wrote its own copy of any of these (same `class_name`), **remove your copy** when you update: Godot refuses two scripts with one class name. Also new: `ContinuumServer.b64url_decode` (`ContinuumTakeout.b64url` still works), `new_key`, `write_new_key`, `read_key_file`; `make_record` takes `license` and `credit` and always writes `origin.parent`.

Full guide: [docs/godot.md](https://github.com/codecustard/continuum/blob/main/docs/godot.md). License: MIT.
