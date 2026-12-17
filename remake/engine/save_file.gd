class_name SaveFile
extends RefCounted
## The remake's stand-in for the battery-backed RAM (docs/03 6): a block after a 32-bit magic in a file of user://, written
## through a temporary file renamed over the old one, so an interrupted write leaves the last block.


## Writes `magic` and `data` to `path`; false (with a warning naming `who`) when it cannot.
static func write(path: String, magic: int, data: PackedByteArray, who: String) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("%s: cannot write %s (%s)" % [who, tmp, error_string(FileAccess.get_open_error())])
		return false
	f.store_32(magic)
	f.store_buffer(data)
	f.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	if err != OK:
		push_warning("%s: cannot replace %s (%s)" % [who, path, error_string(err)])
		return false
	return true


## The `size` bytes after `magic` in `path`; empty when the file is missing, of another length or another magic (with a warning
## naming `who` when it exists).
static func read(path: String, magic: int, size: int, who: String) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	if f.get_length() == 4 + size and f.get_32() == magic:
		return f.get_buffer(size)
	push_warning("%s: %s is not its file, reset to the default" % [who, path])
	return PackedByteArray()
