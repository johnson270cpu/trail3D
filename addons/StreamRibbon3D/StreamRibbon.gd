@tool
extends Node3D
class_name StreamRibbon3D

# ============================================================
# PRESETS
# ============================================================
enum Preset { CUSTOM, NITRO, ROCKET, WIND }

# ============================================================
# EXPORTS
# ============================================================
@export var preset: Preset = Preset.CUSTOM:
	set(v): preset = v; _apply_preset(v)

@export var trail_length: int = 20:
	set(v): trail_length = max(2, v); if Engine.is_editor_hint(): clear()

@export var trail_width: float = 0.3:
	set(v): trail_width = max(0.01, v); if Engine.is_editor_hint(): _build()

@export var color: Color = Color.ORANGE:
	set(v): 
		color = v
		if _mat: _mat.albedo_color = v

@export var update_interval: int = 1:
	set(v): update_interval = max(1, v)

@export var max_polygons: int = 300:
	set(v): max_polygons = max(50, v)

@export var lod_distance: float = 50.0:
	set(v): lod_distance = max(0, v)

@export var use_texture: bool = false:
	set(v): 
		use_texture = v
		if _mat:
			_mat.albedo_texture = trail_texture if v else null

@export var trail_texture: Texture2D:
	set(v):
		trail_texture = v
		if _mat and use_texture:
			_mat.albedo_texture = v
			_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR

@export var camera_facing: bool = false:
	set(v): camera_facing = v; if Engine.is_editor_hint(): _build()

@export var fade_start: float = 0.3:
	set(v): fade_start = clamp(v, 0.0, 1.0); if Engine.is_editor_hint(): _build()

@export var emissive_strength: float = 0.0:
	set(v):
		emissive_strength = max(0.0, v)
		if _mat:
			_mat.emission_enabled = emissive_strength > 0.0
			_mat.emission = color * emissive_strength

@export var noise_amount: float = 0.0:
	set(v): noise_amount = max(0.0, v)

@export var noise_speed: float = 1.0:
	set(v): noise_speed = max(0.0, v)

@export var active: bool = true:
	set(v):
		active = v
		if not v:
			clear()
			if _mesh: _mesh.visible = false
		else:
			if _mesh: _mesh.visible = true

@export var fade_out_delay: float = 0.5:
	set(v): fade_out_delay = max(0.1, v)

# ============================================================
# INTERNAL
# ============================================================
var _history: Array[Vector3] = []
var _mesh: MeshInstance3D
var _mat: StandardMaterial3D
var _frame: int = 0
var _time: float = 0.0
var _fading: bool = false
var _fade_timer: float = 0.0
var _initialized: bool = false  # <--- CHANGED FROM _ready

# ============================================================
# LIFECYCLE
# ============================================================
func _ready():
	_setup()
	_apply_preset(preset)
	_initialized = true
	# Add initial position to start trail
	if Engine.is_editor_hint() or active:
		_history.push_front(global_position)

func _process(delta):
	if not _initialized: return  # <--- CHANGED
	_time += delta
	
	# --- FADE OUT ---
	if _fading:
		_fade_timer += delta
		if _fade_timer >= fade_out_delay:
			_fading = false
			active = false
			clear()
			if _mesh: _mesh.visible = false
			return
		var progress = _fade_timer / fade_out_delay
		var len = trail_length * (1.0 - progress)
		while _history.size() > len:
			_history.pop_back()
		_build()
		return
	
	# --- INACTIVE ---
	if not active:
		if _mesh and _mesh.visible: _mesh.visible = false
		return
	
	# --- EDITOR ---
	if Engine.is_editor_hint():
		_record()
		return
	
	# --- LOD ---
	if _is_far():
		if _mesh and _mesh.visible: _mesh.visible = false
		return
	elif _mesh and not _mesh.visible:
		_mesh.visible = true
	
	# --- UPDATE RATE ---
	_frame += 1
	if _frame % update_interval != 0: return
	_record()

func _exit_tree():
	if _mesh: _mesh.queue_free(); _mesh = null

# ============================================================
# CORE
# ============================================================
func _record():
	_history.push_front(global_position)
	while _history.size() > trail_length:
		_history.pop_back()
	_build()

func _build():
	if not _mesh:
		return
	
	if _history.size() < 2:
		_mesh.mesh = null
		return
	
	# Performance skip
	if _history.size() == trail_length and _mesh.mesh:
		if Engine.get_frames_drawn() % 3 != 0 and not Engine.is_editor_hint():
			return
	
	var verts = PackedVector3Array()
	var uvs = PackedVector2Array()
	var idx = PackedInt32Array()
	var total = _history.size() - 1
	
	# Polygon cap
	var max_quads = max_polygons / 2
	var step = 1
	if total > max_quads:
		step = ceil(float(total) / max_quads)
	
	var cam = get_viewport().get_camera_3d() if camera_facing else null
	var count = 0
	
	for i in range(0, total, step):
		if count >= max_quads: break
		
		var p1 = _history[i]
		var p2 = _history[i + step] if i + step < _history.size() else _history[_history.size() - 1]
		
		# Noise
		if noise_amount > 0.0:
			var n = sin(_time * noise_speed + i * 0.5) * noise_amount
			var off = Vector3(n, 0, n * 0.3)
			p1 += off; p2 += off
		
		# Direction & right vector
		var dir = (p2 - p1).normalized()
		var right: Vector3
		if cam:
			var cam_dir = (p1 - cam.global_position).normalized()
			right = cam_dir.cross(dir).normalized()
			if right.length() < 0.001: right = Vector3.RIGHT
		else:
			right = dir.cross(Vector3.UP)
			if right.length() < 0.001: right = Vector3.RIGHT
		right = right.normalized()
		
		# Width with fade
		var t = float(i) / _history.size()
		var w = trail_width * (1.0 - t * 0.6)
		if t > fade_start:
			w *= 1.0 - (t - fade_start) / (1.0 - fade_start)
		
		# Convert to local space
		p1 = to_local(p1); p2 = to_local(p2)
		
		# Quad corners
		var v1 = p1 + right * w
		var v2 = p1 - right * w
		var v3 = p2 + right * w
		var v4 = p2 - right * w
		
		var base = verts.size()
		verts.append_array([v1, v2, v3, v4])
		uvs.append_array([Vector2(0, t), Vector2(1, t), Vector2(0, t + 0.01), Vector2(1, t + 0.01)])
		idx.append_array([base, base+1, base+2, base+1, base+3, base+2])
		count += 1
	
	# Build mesh
	var arr = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_mesh.mesh = mesh

func clear():
	_history.clear()
	if _mesh: _mesh.mesh = null
	_fading = false
	_fade_timer = 0.0

# ============================================================
# SETUP
# ============================================================
func _setup():
	if not _mesh:
		_mesh = MeshInstance3D.new()
		add_child(_mesh)
		_mesh.owner = get_tree().edited_scene_root if Engine.is_editor_hint() else self
	
	if not _mat:
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = color
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.emission_enabled = emissive_strength > 0.0
		_mat.emission = color * emissive_strength
		if use_texture and trail_texture:
			_mat.albedo_texture = trail_texture
			_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_mesh.material_override = _mat

# ============================================================
# PRESETS
# ============================================================
func _apply_preset(p: Preset):
	match p:
		Preset.NITRO:
			trail_length = 25; trail_width = 0.5
			color = Color(1.0, 0.5, 0.0); update_interval = 1
			lod_distance = 30.0; camera_facing = true
			fade_start = 0.4; emissive_strength = 2.0
			noise_amount = 0.05; noise_speed = 2.0
			use_texture = false
		Preset.ROCKET:
			trail_length = 40; trail_width = 0.8
			color = Color(0.0, 0.6, 1.0); update_interval = 2
			lod_distance = 60.0; camera_facing = false
			fade_start = 0.2; emissive_strength = 3.0
			noise_amount = 0.02; noise_speed = 1.0
			use_texture = false
		Preset.WIND:
			trail_length = 15; trail_width = 0.2
			color = Color(0.8, 0.8, 1.0); update_interval = 3
			lod_distance = 20.0; camera_facing = true
			fade_start = 0.6; emissive_strength = 0.0
			noise_amount = 0.2; noise_speed = 3.0
			use_texture = false
		_:
			return
	
	if _mat:
		_mat.albedo_color = color
		_mat.emission_enabled = emissive_strength > 0.0
		_mat.emission = color * emissive_strength
		_mat.albedo_texture = trail_texture if use_texture else null
	clear()
	if Engine.is_editor_hint():
		_history.push_front(global_position)
		call_deferred("_build")

# ============================================================
# PUBLIC API
# ============================================================
func activate():
	if not active:
		active = true; _fading = false; _fade_timer = 0.0
		if _mesh: _mesh.visible = true
		_history.push_front(global_position)
		_build()

func deactivate(instant: bool = false):
	if instant:
		active = false; _fading = false; _fade_timer = 0.0
		clear(); if _mesh: _mesh.visible = false
	elif active:
		_fading = true; _fade_timer = 0.0

func toggle():
	if active: deactivate()
	else: activate()

func is_emitting() -> bool:
	return active

func set_emitting(v: bool):
	if v: activate()
	else: deactivate()

func burst(duration: float = 0.5):
	activate()
	var t = Timer.new()
	t.wait_time = duration; t.one_shot = true
	add_child(t)
	t.timeout.connect(func(): deactivate(); t.queue_free())
	t.start()

func set_color(c: Color):
	color = c
	if _mat:
		_mat.albedo_color = c
		if emissive_strength > 0.0:
			_mat.emission = c * emissive_strength

func set_width(w: float):
	trail_width = max(0.01, w)
	_build()

# ============================================================
# HELPERS
# ============================================================
func _is_far() -> bool:
	if Engine.is_editor_hint(): return false
	var cam = get_viewport().get_camera_3d()
	return cam and global_position.distance_to(cam.global_position) > lod_distance

func _get_configuration_warning() -> String:
	return "" if get_parent() else "Place as child of a moving object."
