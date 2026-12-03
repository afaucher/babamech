extends TestCase
## W1.3 / W1.4 logging, headless:
## 1. NetMission.note(text) appends "<shared clock %.3f> <text>" to this machine's notes sidecar (newlines flattened), and
##    keeps it in NetTelemetry.notes.
## 2. A test run stays out of the played rounds' records: its telemetry folder is Boot.test_telemetry_dir under
##    user://test_net (never NetTelemetry.DIR, user://net), this process logs through its own --log-file (never
##    user://logs), and RoundLog does not open under --run-test.
## 3. Round logs: RoundLog.prune keeps the newest N .log files in its folder (and nothing else there); begin() keeps the
##    last KEEP rounds including the new one, and the round's file receives what Godot prints.

var _root := ""


func setup() -> void:
	_root = "user://test_round_log/p%d" % OS.get_process_id()
	_note()
	_test_run_isolated()
	_prune_and_capture()
	_rm(_root)
	finish()


func _note() -> void:
	var t := NetTelemetry.new()
	t.dir = _root + "/net"
	check(t.open("host"), "a telemetry file opens in the test folder")
	var was := Session.telemetry
	Session.telemetry = t
	Session.mission.note("director hold\ndeck 1: no free group")
	Session.telemetry = was
	t.close()
	var np := t.path.get_basename() + ".notes.txt"
	check(FileAccess.file_exists(np), "note() wrote the notes sidecar next to the CSV")
	var lines := FileAccess.get_file_as_string(np).strip_edges().split("\n")
	var last := lines[lines.size() - 1]
	var m := RegEx.create_from_string("^-?\\d+\\.\\d{3} director hold \\| deck 1: no free group$").search(last)
	check(m != null, "the note line is '<t %%.3f> <text>' with newlines flattened (%s)" % last)
	eq(t.notes[t.notes.size() - 1], last, "the note is kept in NetTelemetry.notes too")
	# Without telemetry it only prints (no error).
	Session.telemetry = null
	Session.mission.note("no file: print only")
	Session.telemetry = was


func _test_run_isolated() -> void:
	check(Boot.test_telemetry_dir.begins_with(Boot.TEST_NET_DIR + "/test_round_log"),
		"this test's telemetry folder is its own (%s)" % Boot.test_telemetry_dir)
	eq(Session.telemetry_dir, Boot.test_telemetry_dir, "Session writes this test's telemetry there")
	check(not Session.telemetry_dir.begins_with(NetTelemetry.DIR + "/") and Session.telemetry_dir != NetTelemetry.DIR,
		"never user://net, where played rounds keep their CSV and notes")
	# Godot takes --log-file out of the cmdline args: check its effects instead. This process logs to test_logs/godot/...
	var own := ProjectSettings.globalize_path("res://test_logs/godot/test_round_log.log")
	check(FileAccess.file_exists(own) and FileAccess.get_file_as_string(own).contains("Running test: test_round_log"),
		"test_runner gave this process its own --log-file (%s)" % own)
	# (Not asserted: the player's godot.log mtime. Another session's game window may write it at any time.)
	eq(RoundLog.begin(1, "solo"), "", "RoundLog does not open under --run-test")
	check(RoundLog.current == null, "no round log is open in a test run")


func _prune_and_capture() -> void:
	var d := _root + "/rounds"
	DirAccess.make_dir_recursive_absolute(d)
	for k in 12:
		var f := FileAccess.open("%s/r%02d.log" % [d, k], FileAccess.WRITE)
		f.store_line("round %d" % k)
		f.close()
	var keep := FileAccess.open(d + "/notes.txt", FileAccess.WRITE)
	keep.store_line("not a round log")
	keep.close()
	RoundLog.prune(d, 10)
	var logs := _logs(d)
	eq(logs.size(), 10, "prune keeps 10 round logs")
	check(not logs.has("r00.log") and not logs.has("r01.log") and logs.has("r11.log"), "the oldest two went (%s)" % [logs])
	check(FileAccess.file_exists(d + "/notes.txt"), "prune leaves other files alone")
	# begin() keeps KEEP rounds including the new one, and captures what Godot prints.
	var was_dir := RoundLog.dir
	RoundLog.dir = d
	var p := RoundLog.begin(72245, "host", true)
	print("[Flow] round-log capture marker")
	RoundLog.end()
	RoundLog.dir = was_dir
	check(p != "" and FileAccess.file_exists(p), "begin() opened a round log (%s)" % p)
	check(p.get_file().contains("_72245_host_"), "named <date>_<seed>_<role>")
	eq(_logs(d).size(), RoundLog.KEEP, "the folder holds the last %d rounds" % RoundLog.KEEP)
	check(not _logs(d).has("r02.log"), "the oldest round made room for the new one")
	var text := FileAccess.get_file_as_string(p)
	check(text.contains("[Flow] round-log capture marker"), "the round's file got the printed line")
	check(RoundLog.current == null, "end() closed it")


func _logs(d: String) -> Array:
	return Array(DirAccess.get_files_at(d)).filter(func(f: String) -> bool: return f.ends_with(".log"))


func _rm(d: String) -> void:
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(d + "/" + f))
	for sub in DirAccess.get_directories_at(d):
		_rm(d + "/" + sub)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(d))
