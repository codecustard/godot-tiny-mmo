extends SceneTree
## Base for your game's Continuum check (docs/games.md#writing-a-check): what a manifest's `check.command` runs.
##
##   # res://continuum/check.gd
##   extends "res://addons/continuum/check.gd"
##   func check(config) -> Dictionary:
##       var problems := []
##       ...run your game's own rules on `config` (await is fine)...
##       return {"ok": problems.is_empty(), "problems": problems, "metrics": {"win_rate": 0.5}}
##
##   "check": { "command": "godot --headless --path . --script res://continuum/check.gd -- {file}" }
##
## It takes care of what trips up a headless check:
## - autoloads aren't in the tree yet when a --script SceneTree starts: check() runs on the first frame, when they are;
## - the result is the LAST line on stdout, one JSON object {ok, problems: [{path, why}], metrics}; the exit code is 0 if ok;
## - a check that never returns (a script that failed to load, a scene that never ends) still answers: after
##   `timeout_s` it prints {ok: false, why: "timed out"} and quits;
## - {file} relative to the folder the command runs in (the folder with continuum.game.json), or res://.
## Config text is data written by other people: read it, never run it.
## No addon in your game? Copy just this file to res://addons/continuum/check.gd: it needs nothing else.

## Seconds of game time before the check gives up (with --fixed-fps that passes faster than wall time; wrap the
## command in `timeout` for a wall-clock limit). Override in your _init() for long simulations.
var timeout_s := 120.0
var _done := false

func _initialize() -> void:
	create_timer(timeout_s, true, false, true).timeout.connect(func() -> void:
		finish({"ok": false, "problems": [{"path": "", "why": "timed out after %ss (raise timeout_s, or a script failed to load: see stderr)" % timeout_s}]}))
	process_frame.connect(_start, CONNECT_ONE_SHOT)

## Override: run your game's rules on the config and return {ok, problems, metrics}.
func check(_config: Variant) -> Dictionary:
	return {"ok": false, "problems": [{"path": "", "why": "this check doesn't override check(config)"}]}

func _start() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		finish({"ok": false, "problems": [{"path": "", "why": "usage: godot --headless --path . --script <check.gd> -- <config.json>"}]})
		return
	var path := config_path(args[0])
	if not FileAccess.file_exists(path):
		finish({"ok": false, "problems": [{"path": "", "why": "no file at %s" % path}]})
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		finish({"ok": false, "problems": [{"path": "", "why": "not JSON: %s" % path}]})
		return
	var result: Variant = await check(parsed)
	finish(result if result is Dictionary else {"ok": false, "problems": [{"path": "", "why": "check() must return a Dictionary"}]})

## Where {file} is: absolute, res://, or relative to the folder the command runs in.
static func config_path(arg: String) -> String:
	if arg.begins_with("res://") or arg.begins_with("user://") or arg.is_absolute_path():
		return arg
	var cwd := OS.get_environment("PWD")
	if cwd != "" and FileAccess.file_exists(cwd.path_join(arg)):
		return cwd.path_join(arg)
	return "res://" + arg

## Print the result as the last stdout line and quit (0 if ok). Safe to call more than once: the first call wins.
func finish(result: Dictionary) -> void:
	if _done:
		return
	_done = true
	var out := {"ok": result.get("ok", false) == true, "problems": result.get("problems", []), "metrics": result.get("metrics", {})}
	print(JSON.stringify(out, "", false))
	quit(0 if out.ok else 1)
