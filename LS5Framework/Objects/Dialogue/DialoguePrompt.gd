extends PanelContainer

const BindingGlyphs = preload("res://LS5Framework/Scripts/UI/InputBindingGlyphs.gd")
const FACE_GLYPHS: Dictionary = {
	"A": preload("res://LS5Framework/Images/Buttons/xbox/XB_FACE_BOTTOM.png"),
	"B": preload("res://LS5Framework/Images/Buttons/xbox/XB_FACE_RIGHT.png"),
	"X": preload("res://LS5Framework/Images/Buttons/xbox/XB_FACE_LEFT.png"),
	"Y": preload("res://LS5Framework/Images/Buttons/xbox/XB_FACE_TOP.png"),
}

## Input action displayed beside the prompt text.
@export var action: StringName = &"interact"
## Translation key or caption shown next to the glyph.
@export var caption: String = "Interact"

var _controller: bool = false
var _device: int = -1

@onready var _icon: TextureRect = $Row/Icon
@onready var _key: Label = $Row/Key
@onready var _caption: Label = $Row/Caption


func _ready() -> void:
	SettingsManager.input_bindings_changed.connect(_on_bindings_changed)
	Input.joy_connection_changed.connect(_on_device_changed)
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()


func _process(_delta: float) -> void:
	var controller: bool = SettingsManager.is_controller_input_active()
	var device: int = SettingsManager.preferred_joypad_device if controller else -1
	if controller != _controller or device != _device:
		_refresh()


func set_caption(value: String) -> void:
	caption = value
	if is_node_ready():
		_caption.text = tr(caption)


func set_input_action(value: StringName) -> void:
	if action != value:
		action = value
		if is_node_ready() and is_visible_in_tree():
			_refresh()


func _sync_visibility() -> void:
	set_process(is_visible_in_tree())
	if is_visible_in_tree():
		_refresh()


func _refresh() -> void:
	_controller = SettingsManager.is_controller_input_active()
	_device = SettingsManager.preferred_joypad_device if _controller else -1
	var connected_device: int = SettingsManager.get_preferred_joypad_device() if _controller else -1
	var glyph: Dictionary = BindingGlyphs.get_slot_glyph(action, _controller, BindingGlyphs.Style.AUTO, connected_device)
	var label: String = glyph.get("label", "")
	var texture: Texture2D = glyph.get("texture") as Texture2D
	if _controller and not texture:
		texture = FACE_GLYPHS.get(label) as Texture2D
	_icon.texture = texture
	_icon.visible = texture != null
	var suffix: String = ("%s %s" % [glyph.get("caption", ""), glyph.get("direction", "")]).strip_edges()
	_key.text = suffix if texture else label
	_key.visible = not _key.text.is_empty()
	_caption.text = tr(caption)


func _on_bindings_changed(changed_action: StringName) -> void:
	if (changed_action.is_empty() or changed_action == action) and is_visible_in_tree():
		_refresh()


func _on_device_changed(_device_id: int, _connected: bool) -> void:
	if is_visible_in_tree():
		_refresh()
