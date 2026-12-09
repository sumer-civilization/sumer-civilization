extends RefCounted
## Base class for headless tests. Subclass it in tests/test_<name>.gd and add methods named
## test_*. Run with tools/test.sh. Tests must not rely on autoloads or the scene tree.

var failures: Array[String] = []
var checks: int = 0
var _current := ""


func check(condition: bool, message: String = "") -> void:
	checks += 1
	if not condition:
		failures.append("%s: %s" % [_current, message if message != "" else "check failed"])


func check_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	checks += 1
	if actual != expected:
		failures.append("%s: %s expected <%s> got <%s>" % [_current, message, str(expected), str(actual)])


func check_near(actual: float, expected: float, tolerance: float = 0.0001, message: String = "") -> void:
	checks += 1
	if absf(actual - expected) > tolerance:
		failures.append("%s: %s expected ~%s got %s" % [_current, message, str(expected), str(actual)])


## Optional per-test setup.
func before_each() -> void:
	pass
