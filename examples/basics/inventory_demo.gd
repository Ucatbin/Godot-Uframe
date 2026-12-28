extends CenterContainer

## 在 inventory_demo.tscn 中比较整笔交付和部分拾取。
## 按钮显示操作结果，格子和总量只从 Inventory 读取。

const UPDATE_TEXT := "inventory_changed 已收到 %d 次"

#region 场景引用
## 选中 Inventory 节点即可查看格数和堆叠上限。
@onready var bag: UFrameInventory = $Inventory
@onready var _slots: Array[Label] = [%FirstSlot, %SecondSlot]
@onready var _result: Label = %Result
@onready var _hint: String = _result.text
#endregion

#region 观察信号
## 用来观察一次操作触发几次整体通知。重置后重新计数。
var _updates := 0

func _ready() -> void:
	bag.inventory_changed.connect(_on_inventory_changed)
	bag.stack_limits_changed.connect(_show_inventory)
	_show_inventory()

func _on_inventory_changed() -> void:
	_updates += 1
	%Updates.text = UPDATE_TEXT % _updates
	_show_inventory()

# 两格一起显示。只改堆叠上限也要更新数字，但不增加物品通知次数。
func _show_inventory() -> void:
	var limit := bag.get_stack_limit(&"wood")
	for index in _slots.size():
		var count: int = bag.get_slot(index).get("count", 0)
		_slots[index].text = "第 %d 格     %d / %d" % [index + 1, count, limit]
	%Total.text = "%d 件木材" % bag.get_count(&"wood")
#endregion

#region 交付与拾取
# 两个交付按钮的 pressed 信号分别在场景中绑定了 7 和 4。
func _on_delivery_pressed(count: int) -> void:
	if bag.try_add_item(&"wood", count):
		_result.text = "try_add_item() → true    本次交付的 %d 件已全部装入。" % count
	else:
		_result.text = "try_add_item() → false    空间不足，背包保持原样。"

func _on_pickup_pressed() -> void:
	var added := bag.add_item(&"wood", 4)
	_result.text = "add_item() → %d    拾取了 %d 件，剩余 %d 件。" % [added, added, 4 - added]

func _on_reset_pressed() -> void:
	bag.clear()
	_updates = 0
	%Updates.text = UPDATE_TEXT % _updates
	_result.text = _hint
#endregion

#region 返回
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_on_back_pressed()

func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://examples/example_browser.tscn")
#endregion
