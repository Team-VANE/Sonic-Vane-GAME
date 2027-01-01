@tool
extends RefCounted

# Preset names map to property overrides on a common set of defaults.
static func configure(property: Dictionary, presets: Dictionary) -> void:
	property.hint_string = ",".join(["Custom"] + presets.keys())


static func apply(target: Object, defaults: Dictionary, presets: Dictionary, selection: String) -> void:
	if not presets.has(selection):
		return
	var overrides: Dictionary = presets[selection]
	for key in defaults:
		target.set(key, overrides.get(key, defaults[key]))
	target.notify_property_list_changed()


static func current(target: Object, defaults: Dictionary, presets: Dictionary) -> String:
	for label in presets:
		var overrides: Dictionary = presets[label]
		var matches: bool = true
		for key in defaults:
			var value: Variant = target.get(key)
			var expected: Variant = overrides.get(key, defaults[key])
			if value is float and is_equal_approx(value, expected):
				continue
			if value != expected:
				matches = false
				break
		if matches:
			return label
	return "Custom"
