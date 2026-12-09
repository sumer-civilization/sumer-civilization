extends SceneTree
## Headless test runner: godot --headless --path . --script res://tests/run_tests.gd -- [filter]
## Loads every tests/test_*.gd (optionally only those whose file name contains the filter),
## runs each test_* method on a fresh instance, exits non-zero on any failure.


func _initialize() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var files: Array[String] = []
	for file in DirAccess.get_files_at("res://tests"):
		if file.begins_with("test_") and file.ends_with(".gd") and file != "test_case.gd":
			if filter == "" or file.contains(filter):
				files.append(file)
	files.sort()
	var total_checks := 0
	var total_tests := 0
	var all_failures: Array[String] = []
	for file in files:
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			all_failures.append(file + ": failed to load (parse error?)")
			continue
		var methods: Array[String] = []
		for m in script.get_script_method_list():
			if String(m["name"]).begins_with("test_") and not methods.has(m["name"]):
				methods.append(m["name"])
		var file_failures := 0
		for method in methods:
			var instance = script.new()
			instance._current = "%s::%s" % [file, method]
			instance.before_each()
			instance.call(method)
			if instance.checks == 0:
				instance.failures.append("%s: made no checks (aborted by a script error?)" % instance._current)
			total_tests += 1
			total_checks += instance.checks
			file_failures += instance.failures.size()
			all_failures.append_array(instance.failures)
		print("%s  %s (%d tests)" % ["FAIL" if file_failures > 0 else "ok  ", file, methods.size()])
	print("")
	for failure in all_failures:
		print("  FAILED ", failure)
	print("%d tests, %d checks, %d failures" % [total_tests, total_checks, all_failures.size()])
	quit(1 if all_failures.size() > 0 else 0)
