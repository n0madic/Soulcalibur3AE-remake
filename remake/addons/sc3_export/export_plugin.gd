@tool
extends EditorExportPlugin
## The streamed audio of res://assets/audio (convert.py --audio; a `.gdignore` keeps the editor's scan out, so the exporter would
## leave it behind): each WAV goes in as AudioFile's QOA copy `<name>.res` (AudioFile.compressed, read by AudioFile.load_stream),
## the lip-sync JSON beside it as it is.  The copies are cached under work/mobile/audio_cache (CACHE_VERSION names the conversion:
## change it with AudioFile.compressed), so only new or changed WAV files are converted again.

const AUDIO_DIR := "res://assets/audio/"
const CACHE_DIR := "../work/mobile/audio_cache"
const CACHE_VERSION := "qoa2"                  # qoa2: the loops sealed (AudioFile.seal_loop)


func _get_name() -> String:
	return "sc3_export"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var src := ProjectSettings.globalize_path(AUDIO_DIR)
	if not DirAccess.dir_exists_absolute(src):
		push_warning("sc3_export: no %s (make audio, make import): the export has no music and no voice lines" % AUDIO_DIR)
		return
	var cache := ProjectSettings.globalize_path("res://").path_join(CACHE_DIR).path_join(CACHE_VERSION).simplify_path()
	DirAccess.make_dir_recursive_absolute(cache)
	var names := DirAccess.get_files_at(src)
	var converted := 0
	var packed := 0
	var bytes := 0
	var t0 := Time.get_ticks_msec()
	for name in names:
		var data: PackedByteArray
		var to := AUDIO_DIR + name
		if name.ends_with(".wav"):
			var cached := cache.path_join(name.get_basename() + AudioFile.PACKED_EXT)
			if not FileAccess.file_exists(cached) \
					or FileAccess.get_modified_time(cached) < FileAccess.get_modified_time(src.path_join(name)):
				var st := AudioFile.compressed(src.path_join(name))
				if st == null or ResourceSaver.save(st, cached) != OK:
					push_error("sc3_export: %s did not convert" % name)
					continue
				converted += 1
			data = FileAccess.get_file_as_bytes(cached)
			to = AudioFile.packed_path(to)
		elif name.ends_with(".json"):
			data = FileAccess.get_file_as_bytes(src.path_join(name))
		else:
			continue
		add_file(to, data, false)
		packed += 1
		bytes += data.size()
	print("sc3_export: %d audio files packed (%.1f MB), %d converted to QOA, %.1f s" %
			[packed, bytes / 1048576.0, converted, (Time.get_ticks_msec() - t0) / 1000.0])
