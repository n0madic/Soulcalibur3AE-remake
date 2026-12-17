class_name TouchLatch
extends RefCounted
## The touch controls' pad bits as each reader sees them.  The fingers' events come in a batch at the start of a rendered frame,
## while the readers (the flow, the bout, the menus) poll on their own game frames, the bout twice or more in a rendered frame on
## a slow device: a tap shorter than a frame would fall between two polls, and a quick "press, let go, press" (a direction's
## double tap) would merge into one hold.  So every change of the bits is logged, and each reader takes the log's changes one per
## poll from its own cursor: a tap is held for at least one poll of every reader, and a double tap stays two presses.  A reader
## that falls behind skips the changes older than TIMEOUT_MS (an old tap does not show up on a new screen) and all but its last
## MAX_BEHIND changes (a finger trembling on a border of the stick's sectors changes the bits faster than a slow device's bout
## polls: the reader stays a double tap's four changes behind the fingers at most), and a new reader starts at the log's end.
## A leaf script: Pad keeps one (Pad.touch).

const TIMEOUT_MS := 500
const MAX_BEHIND := 4
const LOG_MAX := 64

var bits := 0                              # the fingers' bits now
var _bits := PackedInt32Array()            # the changes' bits, oldest first ..
var _times := PackedInt64Array()           # .. and their times (ms: past 2^31 after 24.8 days of uptime, so 64 bits)
var _first := 0                            # the serial of _bits[0]
var _cursors := {}                         # reader -> the serial of the next change it takes


## The fingers' bits are `b` from `now_ms` on.
func set_bits(b: int, now_ms: int) -> void:
	if b == bits:
		return
	bits = b
	_bits.append(b)
	_times.append(now_ms)
	if _bits.size() > LOG_MAX:
		_bits.remove_at(0)
		_times.remove_at(0)
		_first += 1


## The serial after the log's last change.
func _end() -> int:
	return _first + _bits.size()


## Reader `reader`'s bits this poll: its next change not yet taken (not older than TIMEOUT_MS, one of the last MAX_BEHIND),
## else the bits now.  The empty name reads the bits now and moves no cursor.
func read(reader: StringName, now_ms: int) -> int:
	if reader == &"":
		return bits
	var c: int = maxi(maxi(_cursors.get(reader, _end()), _first), _end() - MAX_BEHIND)
	while c < _end() and now_ms - _times[c - _first] > TIMEOUT_MS:
		c += 1
	if c >= _end():
		_cursors[reader] = _end()
		return bits
	_cursors[reader] = c + 1
	return _bits[c - _first]


## A menu's start or end: every reader starts again at the log's end (its next poll takes the bits now), so the presses made in
## a menu are no presses of the readers that did not poll meanwhile (the bout, the flow), nor old presses of the menu's own.
func restart() -> void:
	for reader in _cursors:
		_cursors[reader] = _end()


## Every finger let go and nothing left to take: the changes not yet taken are dropped for every reader.
func reset() -> void:
	bits = 0
	_first = _end()
	_bits.clear()
	_times.clear()
