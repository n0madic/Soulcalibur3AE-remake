class_name TextBank
extends RefCounted
## The system text bank 6 (docs/04 4.1 / 5.1, docs/05 4 "Text pipeline"; tools/text_bank.py writes `select/text_bank.glb` from
## the executable): text id 0x6000001 + i is string i of the Japanese or the English table, which the board's area picks
## (OperatorSettings.english, DAT_0055bd55; the arcade sets `english` from its settings).  A Japanese string keeps each two-byte
## glyph code c as the character CODE_BASE + c: only the second text engine draws those (KanjiFont; the game's text dispatch
## sends every text with such a code there, docs/05 4.3), its ASCII bytes stay characters.
## The executable's names come with the bank (`names`, tools/text_bank.py), so the sources hold none (docs/08 section 2): each
## fighter id's name in capitals (the profile record's +4, sc3_profile_name_upper), the ranking reset's ten default names
## (sc3_rank_name_list) and the name entry's literal for fighter 2 (FUN_001a2750).  The stage names are texts of the bank.

const PATH := "res://assets/text_bank.glb"
const ID_BASE := 0x6000001
const CODE_BASE := 0xF0000

static var _shared: TextBank

var ok := false
var english := true                       # the language of `text`: DAT_0055bd55
var _ja := PackedStringArray()
var _en := PackedStringArray()
var _fighters := PackedStringArray()      # by fighter id: the profile record's name in capitals, "" without a record
var _rank_defaults := PackedStringArray()
var _mina := ""


## The bank of text_bank.glb, loaded once.
static func shared() -> TextBank:
	if _shared == null:
		_shared = TextBank.new()
		_shared._load()
	return _shared


## Puts `bank` in the shared one's place and returns the one it replaced (tests: their own names and texts, then the real ones back).
static func swap(bank: TextBank) -> TextBank:
	var was := shared()
	_shared = bank
	return was


func _load() -> void:
	if not ResourceLoader.exists(PATH):
		push_warning("text_bank: no %s (its source is SC3AC10.BIN: make extract, make assets, make import); the texts stay English" % PATH)
		return
	var scene := load(PATH) as PackedScene
	if scene == null:
		push_warning("text_bank: %s does not load as a scene (run make import again); the texts stay English" % PATH)
		return
	var n := scene.instantiate()
	var d := {}
	for c in [n] + n.find_children("*", "", true, false):
		var e = c.get_meta("extras") if c.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_text_bank"):
			d = e.sc3_text_bank
			break
	n.free()
	set_data(d)


## The extras {"ja": [..], "en": [..], "names": {"fighters": [..], "rank_defaults": [..], "mina": ".."}} (tests pass their own).
func set_data(d: Dictionary) -> void:
	_ja = PackedStringArray(d.get("ja", []))
	_en = PackedStringArray(d.get("en", []))
	ok = not _ja.is_empty() and _ja.size() == _en.size()
	var n: Dictionary = d.get("names", {})
	_fighters = PackedStringArray(n.get("fighters", []))
	_rank_defaults = PackedStringArray(n.get("rank_defaults", []))
	_mina = String(n.get("mina", ""))


## Text `id` (0x6000001 + i) in the bank's language; `fallback` (the caller's English copy) without the bank or for an id outside it.
func text(id: int, fallback := "") -> String:
	return text_in(id, english, fallback)


## Text `id` in English (`en`) or Japanese, whatever the bank's language (the remake's own labels: English).
func text_in(id: int, en: bool, fallback := "") -> String:
	var t := _en if en else _ja
	var i := id - ID_BASE
	return t[i] if ok and i >= 0 and i < t.size() else fallback


## Fighter `id`'s name in capitals (sc3_profile_name_upper), "" without the bank or a profile record.
func fighter_name(id: int) -> String:
	return _fighters[id] if id >= 0 and id < _fighters.size() else ""


## The ranking reset's default names (sc3_rank_name_list), in its order (Rankings.DEFAULT_IDS); empty without the bank.
func rank_defaults() -> PackedStringArray:
	return _rank_defaults


## The name entry's name for fighter 2 (FUN_001a2750's literal), "" without the bank.
func mina() -> String:
	return _mina


## Whether `s` holds a two-byte glyph code (only the second text engine draws it).
static func wide(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) >= CODE_BASE:
			return true
	return false
