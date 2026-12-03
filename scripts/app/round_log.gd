class_name RoundLog
extends RefCounted
## W1.3: a played round keeps its log. Each played mission (solo or crew; never a --run-test process) writes its own full
## log, everything Godot prints from the mission's start to its end (godot output, [Flow], [mission] director lines,
## CombatLog, HitchLog, [Net] notes, warnings and errors), to user://logs/rounds/<date>_<seed>_<role>.log. Godot's own
## godot.log rotation and tests never touch that folder; only begin() prunes it, keeping the last KEEP rounds.
##
## It listens through an OS Logger (Godot 4.5+), so nothing has to print twice: FlowLog / HitchLog / CombatLog / NetMission
## keep printing and land here too. MissionScene calls begin() in _ready and end() in _exit_tree.

const DIR := "user://logs/rounds"
const KEEP := 10              ## played rounds kept (the oldest beyond this go when a new round starts)

## Where round logs go (tests point it elsewhere to check pruning; the game never changes it).
static var dir := DIR
## The open round, null between rounds.
static var current: RoundLog = null

var path := ""
var lines := 0
var _file: FileAccess = null
var _mutex := Mutex.new()
var _sink: Sink = null


## Forwards every message Godot logs to the round's file (may be called from other threads: the file is locked).
class Sink extends Logger:
	var round: RoundLog

	func _log_message(message: String, _error: bool) -> void:
		if round != null:
			round.write(message)

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if round != null:
			var kind := "WARNING" if error_type == 1 else ("SCRIPT ERROR" if error_type == 2 else "ERROR")
			round.write("%s: %s\n   at: %s (%s:%d)\n" % [kind, rationale if rationale != "" else code, function, file, line])


## Start this round's log (closing a previous one). `role` is solo / host / client. "" (and nothing opened) under
## --run-test unless `force` (tests of this class), or when the file can't be written.
static func begin(seed_value: int, role: String, force: bool = false) -> String:
	end()
	if not force and OS.get_cmdline_user_args().has("--run-test"):
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	prune(dir, KEEP - 1)
	var r := RoundLog.new()
	r.path = "%s/%s" % [dir, file_name(Time.get_datetime_string_from_system(), seed_value, role, OS.get_process_id())]
	r._file = FileAccess.open(r.path, FileAccess.WRITE)
	if r._file == null:
		printerr("[RoundLog] could not open ", r.path)
		return ""
	r._file.store_line("# babamech round log: seed %d, %s, build %s, started %s" % [seed_value, role, BuildVersion.text(),
		Time.get_datetime_string_from_system()])
	r._file.flush()
	r._sink = Sink.new()
	r._sink.round = r
	OS.add_logger(r._sink)
	current = r
	print("[RoundLog] this round's log -> ", ProjectSettings.globalize_path(r.path))
	return r.path


## Close the round's log (the mission scene is going).
static func end() -> void:
	if current == null:
		return
	var r := current
	current = null
	if r._sink != null:
		OS.remove_logger(r._sink)
		r._sink.round = null
		r._sink = null
	r._mutex.lock()
	if r._file != null:
		r._file.flush()
		r._file = null
	r._mutex.unlock()


## <date>_<seed>_<role>.log; the process id keeps two rounds started in the same second (two windows) apart.
static func file_name(datetime: String, seed_value: int, role: String, pid: int) -> String:
	return "%s_%d_%s_p%d.log" % [datetime.replace(":", "-").replace("T", "_"), seed_value, role, pid]


## Delete the oldest *.log in `folder` until at most `keep` remain. Only that folder, only .log files.
static func prune(folder: String, keep: int) -> void:
	var files: Array = []   # [modified time, name]
	for f in DirAccess.get_files_at(folder):
		if f.ends_with(".log"):
			files.append([FileAccess.get_modified_time("%s/%s" % [folder, f]), f])
	if files.size() <= keep:
		return
	files.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[0]) < int(b[0]) or (int(a[0]) == int(b[0]) and str(a[1]) < str(b[1])))
	for i in files.size() - keep:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("%s/%s" % [folder, str(files[i][1])]))


## One message as Godot logged it (a print already ends with a newline). Flushed: a round under investigation often ends
## by being killed.
func write(message: String) -> void:
	_mutex.lock()
	if _file != null:
		_file.store_string(message if message.ends_with("\n") else message + "\n")
		_file.flush()
		lines += 1
	_mutex.unlock()
