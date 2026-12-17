extends SceneTree
## Tests of remake/engine/word_filter.gd (WordFilter: the ranking name entry's filter FUN_002053b8, docs/03 2.4 "The ranking
## name entry").
##
##   godot --headless --path remake --script res://tests/test_word_filter.gd
##
## Without assets: each rule on made-up lists (FOO / BAR / BAZ / QUX).  With word_filter.glb (make assets + make import):
## the four lists load, and the names the game puts in the rankings itself (the default rows, the fighters' names) pass.  The
## lists' words are never printed.

var failures := 0


func _initialize() -> void:
	_rules()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _rules() -> void:
	var w := WordFilter.new()
	w.set_lists([["FOO"], ["BAR"], ["BAZ"], ["QUX"]])
	check(w.ok, "four lists")
	var cases := [
		["", true], ["          ", true], ["AAAA      ", true], ["  AAAA", true], ["AAA", false], ["AAAA B", false],
		["FOO       ", true], ["X FOO", true], ["  FOO  ", true], ["FOOD", false], ["F OO", false],
		["BAR", true], ["BAR1", true], ["1BAR2", true], ["B.A.R", true], ["BARN", false],
		["XBAZY", true], ["B AZ", true], ["BA.Z", false],
		["QUX", true], ["Q.UX", true], ["AQUXB", true], ["Q UX", true],
		["HEROIC    ", false], ["TWO WORDS", false], ["123", false], ["!?.", false]]
	var bad := cases.filter(func(c: Array) -> bool: return w.blocked(c[0]) != c[1])
	check(bad.is_empty(), "the rules: trimmed, empty, a run over 3, list 0 words, list 1 letter words and letters, list 2 in the "
			+ "blank-less name, list 3 in its letters (%s)" % [bad])
	check(WordFilter.letters("A1b-C") == "A   C", "letters: A .. Z kept, the rest blanks")
	var none := WordFilter.new()
	none.set_lists([])
	check(not none.ok and none.blocked("") and none.blocked("ZZZZ") and not none.blocked("FOO"), "without the lists the rules alone")
	var e := NameEntry.new()
	e.arm(NameEntry.MASK_MODE, 0, 6)
	e.blocked = w.blocked
	e.state = NameEntry.ENTRY
	e.name = "FOO"
	e.step(NameEntry.PAD_START, NameEntry.PAD_START)
	check(e.name == NameEntry._pad(Roster.name_of(6).to_upper()), "the entry replaces a blocked name: '%s'" % e.name)


func _real() -> void:
	if not ResourceLoader.exists(WordFilter.PATH):
		print("word_filter.glb checks skipped (make assets, make import)")
		return
	var w := WordFilter.shared()
	var sizes := w.lists.map(func(l: PackedStringArray) -> int: return l.size())
	check(w.ok and sizes.all(func(n: int) -> bool: return n > 0), "the four lists load, none empty (%s words)" % [sizes])
	var names := range(Rankings.DEFAULT_IDS.size()).map(func(i: int) -> String: return Rankings.default_name(i)) + [NameEntry.mina_name()]
	for id in Rankings.ROSTER:
		names.append(Roster.name_of(id).to_upper())
	var bad := names.filter(func(n: String) -> bool: return w.blocked(NameEntry._pad(n)))
	check(bad.is_empty(), "the default rows and the fighters' names pass (%d of %d blocked)" % [bad.size(), names.size()])
