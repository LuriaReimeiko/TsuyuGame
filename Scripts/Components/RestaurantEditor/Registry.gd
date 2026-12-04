extends Node

var placeable_registry: Dictionary = {}  # { StringName(type_id): PlaceableData }

func get_placeable(id: StringName) -> PlaceableData:
	return placeable_registry.get(id)

func add_entry(data: PlaceableData) -> void:
	if data and data.is_valid():
		placeable_registry.set(data.id, data)
