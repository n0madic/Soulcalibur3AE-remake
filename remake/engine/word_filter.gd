class_name WordFilter
extends RefCounted
## The ranking name entry's word filter (FUN_00205378 -> FUN_002053b8 [B03]; docs/03-engine-and-game-flow.md 2.4 "The ranking
## name entry"): a name it blocks is replaced by the fighter's.  Its four word lists are the executable's pointer tables 0x437c20,
## 0x438088, 0x437ba0 and 0x437c40, the same words as the a2 files 0267 .. 0270 (tools/text_bank.py); they are read at run time from
## the generated word_filter.glb (`extras.sc3_word_lists`) and never written into the sources.  Without the file the rules that
## need no list still hold.  [C code]
##
## FUN_002053b8(name): leading blanks skipped, trailing ones cut; blocked when that leaves nothing or one character more than three
## times over; then, in order, when a blank-separated word equals a word of list 0 (FUN_00205120 / FUN_00205088: strstr at the
## start and the same length), when a word of the name with every character but A .. Z turned into a blank equals one of list 1,
## when the name without blanks contains a word of list 2 (FUN_003702f8: strstr), and when its letters alone (the rest dropped)
## equal a word of list 1 or contain one of list 3.

const PATH := "res://assets/word_filter.glb"
const LISTS := 4
const RUN := 3                              # one character repeated more than this many times is blocked

static var _shared: WordFilter

var lists: Array = []                       # [[words], ..] in the order of the tables above
var ok := false


static func shared() -> WordFilter:
	if _shared == null:
		_shared = WordFilter.new()
		_shared._load()
	return _shared


func _load() -> void:
	if not ResourceLoader.exists(PATH):
		return
	var sc := (load(PATH) as PackedScene).instantiate()
	for n in [sc] + sc.find_children("*", "", true, false):
		var e = n.get_meta("extras") if n.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_word_lists"):
			set_lists(e.sc3_word_lists)
			break
	sc.free()


func set_lists(l: Array) -> void:
	lists = []
	for w in l:
		lists.append(PackedStringArray(w))
	ok = lists.size() == LISTS


func _list(i: int) -> PackedStringArray:
	return lists[i] if i < lists.size() else PackedStringArray()


## FUN_002053b8: true when the name is blocked.
func blocked(name: String) -> bool:
	var s := name.lstrip(" ").rstrip(" ")
	if s.is_empty():
		return true
	if s.length() > RUN and s == s[0].repeat(s.length()):
		return true
	if _any_word(s, _list(0)) or _any_word(letters(s), _list(1)):
		return true
	var packed := s.replace(" ", "")
	if _contains(packed, _list(2)):
		return true
	var only := letters(packed).replace(" ", "")
	return _list(1).has(only) or _contains(only, _list(3))


## Every character but A .. Z as a blank (the loops at B03 0x2054e8 / 0x2055a0).
static func letters(s: String) -> String:
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		out += char(c) if c >= 0x41 and c <= 0x5a else " "
	return out


## FUN_00205120: a blank-separated word of `s` equals a word of the list (FUN_00205088).
static func _any_word(s: String, words: PackedStringArray) -> bool:
	for w in s.split(" ", false):
		if words.has(w):
			return true
	return false


## The loops over the tables 0x437ba0 / 0x437c40: `s` contains a word of the list (FUN_003702f8, strstr).
static func _contains(s: String, words: PackedStringArray) -> bool:
	for w in words:
		if w != "" and s.contains(w):
			return true
	return false
