extends SceneTree
## Tests of remake/engine/text_bank.gd (TextBank: the system text bank 6, docs/04 4.1 / 5.1): the ids, the language, the
## fallback and the wide codes on synthetic tables; with res://assets/text_bank.glb (make import) the real banks, drawn by
## KanjiFont when kanji_font.glb is there too.
##
##   godot --headless --path remake --script res://tests/test_text_bank.gd

var failures := 0


func _initialize() -> void:
	_synthetic()
	_real()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _synthetic() -> void:
	var b := TextBank.new()
	check(not b.ok and b.text(0x6000001, "STANDARD MODE") == "STANDARD MODE", "no bank: the caller's copy")
	var code := char(TextBank.CODE_BASE + 0x9a07)
	b.set_data({"ja": ["STANDARD MODE", code + "A"], "en": ["STANDARD MODE", "Hello"]})
	check(b.ok and b.english, "a bank, English by default")
	check(b.text(0x6000002) == "Hello" and b.text(0x6000001) == "STANDARD MODE", "id 0x6000001 + i -> string i")
	check(b.text(0x6000003, "x") == "x" and b.text(0x6000000, "y") == "y", "an id outside the bank: the copy")
	b.english = false
	check(b.text(0x6000002) == code + "A", "Japanese: the other table")
	check(TextBank.wide(b.text(0x6000002)) and not TextBank.wide("Hello"), "a two-byte code makes a text wide")
	b.set_data({"ja": ["a"], "en": []})
	check(not b.ok, "tables of different sizes are refused")


func _real() -> void:
	if not ResourceLoader.exists(TextBank.PATH):
		print("skip: no ", TextBank.PATH)
		return
	var b := TextBank.new()
	b._load()
	check(b.ok, "text_bank.glb loads")
	check(b.text(0x6000002) == "TRAINING MODE" and b.text(0x6000044) == "Please select your opponent.", "the English texts")
	b.english = false
	check(b.text(0x6000002) == "TRAINING MODE", "the mode names are ASCII in Japanese too")
	var ja := b.text(0x6000044)
	check(TextBank.wide(ja) and ja.length() < 20, "the Japanese prompt is wide (%d characters)" % ja.length())
	if not ResourceLoader.exists(KanjiFont.PATH):
		return
	var f := KanjiFont.shared()
	var g := f.glyphs(ja, Vector2.ZERO)
	check(g.quads.size() == ja.length() and g.end.x > 200.0 and g.end.x < 400.0,
		"KanjiFont draws every glyph of the prompt (%d quads, %.0f px)" % [g.quads.size(), g.end.x])
