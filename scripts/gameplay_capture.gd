extends Node

const MjpegAvi = preload("res://scripts/mjpeg_avi.gd")
const FRAME_SIZE := Vector2i(640, 360)
const FPS := 20
const MAX_FRAMES := FPS * 5

var _paused := false
var _elapsed := 0.0
var _frames: Array[PackedByteArray] = []


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	RenderingServer.frame_post_draw.connect(_capture_drawn_frame)


func set_paused(paused: bool) -> void:
	_paused = paused
	_elapsed = 0.0


func duration() -> float:
	return float(_frames.size()) / FPS


func save(path: String) -> Error:
	return MjpegAvi.save(path, _frames, FRAME_SIZE, FPS)


func _process(delta: float) -> void:
	if not _paused:
		_elapsed += delta


func _capture_drawn_frame() -> void:
	if _paused or not can_process():
		return
	var frames_due := floori(_elapsed * FPS)
	if frames_due < 1:
		return
	_elapsed -= float(frames_due) / FPS

	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		return
	var frame := _fit_frame(image).save_jpg_to_buffer(0.78)
	if frame.is_empty():
		return
	# Fill missed intervals at low render rates without speeding up playback.
	var previous: PackedByteArray = frame if _frames.is_empty() else _frames.back()
	for i in range(mini(frames_due, MAX_FRAMES) - 1):
		_frames.append(previous)
	_frames.append(frame)
	if _frames.size() > MAX_FRAMES:
		_frames = _frames.slice(_frames.size() - MAX_FRAMES)


func _fit_frame(image: Image) -> Image:
	var factor := minf(float(FRAME_SIZE.x) / image.get_width(), float(FRAME_SIZE.y) / image.get_height())
	var fitted_size := Vector2i(
		maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor))
	)
	image.convert(Image.FORMAT_RGB8)
	image.resize(fitted_size.x, fitted_size.y, Image.INTERPOLATE_BILINEAR)
	if fitted_size == FRAME_SIZE:
		return image
	var frame := Image.create_empty(FRAME_SIZE.x, FRAME_SIZE.y, false, Image.FORMAT_RGB8)
	frame.blit_rect(image, Rect2i(Vector2i.ZERO, fitted_size), (FRAME_SIZE - fitted_size) / 2)
	return frame
