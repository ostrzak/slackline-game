extends RefCounted


static func save(path: String, frames: Array[PackedByteArray], size: Vector2i, fps: int) -> Error:
	if frames.is_empty():
		return ERR_UNAVAILABLE

	var data := StreamPeerBuffer.new()
	var riff := _begin_chunk(data, "RIFF")
	_tag(data, "AVI ")
	_write_headers(data, frames, size, fps)
	_write_movie(data, frames)
	_end_chunk(data, riff)

	# Finish writing beside the destination before replacing an existing clip.
	var temporary := "%s.%d-%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_buffer(data.data_array)
	file.close()
	var error := DirAccess.rename_absolute(temporary, path) if written else ERR_FILE_CANT_WRITE
	if error != OK:
		DirAccess.remove_absolute(temporary)
	return error


static func _write_headers(
	data: StreamPeerBuffer, frames: Array[PackedByteArray], size: Vector2i, fps: int
) -> void:
	var largest_frame := 0
	for frame in frames:
		largest_frame = maxi(largest_frame, frame.size())

	var headers := _begin_list(data, "hdrl")
	var main := _begin_chunk(data, "avih")
	data.put_u32(roundi(1000000.0 / fps))
	data.put_u32((largest_frame + 9) * fps)
	data.put_u32(0) # Padding granularity.
	data.put_u32(0x10) # AVIF_HASINDEX.
	data.put_u32(frames.size())
	data.put_u32(0) # Initial frames.
	data.put_u32(1) # Video stream count.
	data.put_u32(largest_frame)
	data.put_u32(size.x)
	data.put_u32(size.y)
	_zeros(data, 4)
	_end_chunk(data, main)

	var stream := _begin_list(data, "strl")
	var stream_header := _begin_chunk(data, "strh")
	_tag(data, "vids")
	_tag(data, "MJPG")
	_zeros(data, 3) # Flags, priority/language, initial frames.
	data.put_u32(1) # Time scale.
	data.put_u32(fps)
	data.put_u32(0) # Start frame.
	data.put_u32(frames.size())
	data.put_u32(largest_frame)
	data.put_u32(0xffffffff) # Default quality.
	data.put_u32(0) # Variable sample size.
	data.put_u16(0)
	data.put_u16(0)
	data.put_u16(size.x)
	data.put_u16(size.y)
	_end_chunk(data, stream_header)

	var format := _begin_chunk(data, "strf")
	data.put_u32(40) # BITMAPINFOHEADER size.
	data.put_u32(size.x)
	data.put_u32(size.y)
	data.put_u16(1)
	data.put_u16(24)
	_tag(data, "MJPG")
	data.put_u32(size.x * size.y * 3)
	_zeros(data, 4)
	_end_chunk(data, format)
	_end_chunk(data, stream)
	_end_chunk(data, headers)


static func _write_movie(data: StreamPeerBuffer, frames: Array[PackedByteArray]) -> void:
	var movie := _begin_list(data, "movi")
	var offsets := PackedInt32Array()
	for frame in frames:
		offsets.append(data.get_position() - (movie + 4))
		var chunk := _begin_chunk(data, "00dc")
		data.put_data(frame)
		_end_chunk(data, chunk)
	_end_chunk(data, movie)

	var index := _begin_chunk(data, "idx1")
	for i in range(frames.size()):
		_tag(data, "00dc")
		data.put_u32(0x10) # Each Motion JPEG frame is a keyframe.
		data.put_u32(offsets[i])
		data.put_u32(frames[i].size())
	_end_chunk(data, index)


static func _begin_list(data: StreamPeerBuffer, kind: String) -> int:
	var size_offset := _begin_chunk(data, "LIST")
	_tag(data, kind)
	return size_offset


static func _begin_chunk(data: StreamPeerBuffer, kind: String) -> int:
	_tag(data, kind)
	var size_offset := data.get_position()
	data.put_u32(0)
	return size_offset


static func _end_chunk(data: StreamPeerBuffer, size_offset: int) -> void:
	var end := data.get_position()
	var size := end - size_offset - 4
	data.seek(size_offset)
	data.put_u32(size)
	data.seek(end)
	if size % 2:
		data.put_u8(0)


static func _tag(data: StreamPeerBuffer, value: String) -> void:
	data.put_data(value.to_ascii_buffer())


static func _zeros(data: StreamPeerBuffer, count: int) -> void:
	for i in range(count):
		data.put_u32(0)
