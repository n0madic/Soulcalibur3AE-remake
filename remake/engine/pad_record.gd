class_name PadRecord
extends RefCounted
## A bout's pads tick by tick (Bout.step's only outside input): a text file with one line per tick, the raw pad bits of P1 and
## P2 (FighterMotion.PAD_*) as hex words ("0x0040 0x0200"); a line with one word holds that word for both sides.  The viewer
## records a bout with --record-pads=<file> and plays a side from one with --p2-pad=<file>; past the last line the pad is 0.

var ticks: Array[PackedInt32Array] = []


## The pads of `path` (res:// or an absolute path); empty when the file cannot be read.
static func load_file(path: String) -> PadRecord:
	var r := PadRecord.new()
	var text := FileAccess.get_file_as_string(path)
	for line in text.split("\n", false):
		var words := line.strip_edges().split(" ", false)
		if words.is_empty() or words[0].begins_with("#"):
			continue
		var p1 := _word(words[0])
		r.ticks.append(PackedInt32Array([p1, _word(words[1]) if words.size() > 1 else p1]))
	return r


static func _word(w: String) -> int:
	return w.hex_to_int() if w.begins_with("0x") else w.to_int()


## The pad of `side` (0 P1, 1 P2) at tick `t`.
func pad(side: int, t: int) -> int:
	return ticks[t][side] if t >= 0 and t < ticks.size() else 0


func add(pads: PackedInt32Array) -> void:
	ticks.append(PackedInt32Array([pads[0] if pads.size() > 0 else 0, pads[1] if pads.size() > 1 else 0]))


func save(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	for p in ticks:
		f.store_line("0x%04x 0x%04x" % [p[0], p[1]])
	return true
