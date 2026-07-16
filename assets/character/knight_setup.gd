extends Node3D
## KayKit character glbs ship with every weapon/shield variant attached to the
## hand slots at once. Keep one loadout and hide the rest.

const HAND_SLOT_PREFIX := "handslot"
const VISIBLE_HAND_ITEMS: Array[String] = ["1H_Sword", "Round_Shield"]


func _ready() -> void:
	_trim_hand_slots(self)


func _trim_hand_slots(node: Node) -> void:
	if node is BoneAttachment3D and String(node.name).begins_with(HAND_SLOT_PREFIX):
		for child in node.get_children():
			if child is MeshInstance3D:
				child.visible = String(child.name) in VISIBLE_HAND_ITEMS
		return
	for child in node.get_children():
		_trim_hand_slots(child)
