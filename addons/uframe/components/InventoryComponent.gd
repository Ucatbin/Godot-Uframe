extends Node

## 事务式格子背包组件。
##
## 格子、堆叠与数量由 [UFrameInventoryData] 统一处理。组件提供检查器配置、操作入口和提交后的信号。
## 不依赖物品 Resource 或 UI；View 只读取本模型并发送操作意图，不保存第二份背包规则。
## 打开 [code]examples/loot/loot_demo.tscn[/code] 可查看 64 格背包组件与格子 View 的组合。
class_name UFrameInventory

const InventoryData := preload("InventoryData.gd")
const Callbacks := preload("UpdateCallbacks.gd")

#region 信号
## 指定格子发生变化；批量操作会为每个受影响格子发出一次。 [br][br]
## [param index] : 格子下标，从 [code]0[/code] 开始
signal slot_changed(index: int)

## 一次完整背包操作提交后发出一次。
signal inventory_changed

## 堆叠配置实际改变时通知界面，包括物品数量未变的情况。
signal stack_limits_changed
#endregion

#region 背包模型
## 一份组件持有一份数据。所有入口共用这份库存，组件自己不保存格子副本。
var _data := InventoryData.new()
#endregion

#region Inspector 配置
## 背包格子数量，缩容不能丢弃非空格。
@export_range(1, 1024) var slot_count := 64:
	get: return _data.size()
	set(value):
		var requested := maxi(value, 1)
		if requested == _data.size():
			return
		if not _data._resize(requested):
			push_warning("[UFrameInventory] 缩容会丢失物品，已拒绝修改")
			return
		if is_inside_tree():
			inventory_changed.emit()

## 默认堆叠上限。降低上限无法容纳现有物品时保留原值。
@export_range(1, 1000000) var max_stack_size := 99:
	get: return _data.max_stack_size
	set(value):
		if maxi(value, 1) == _data.max_stack_size:
			return
		var changed: Array[int] = []
		if not _data.set_max_stack_size(value, changed):
			push_warning("[UFrameInventory] 新堆叠上限容量不足，已拒绝修改")
			return
		_emit_changes(changed)
		stack_limits_changed.emit()

## 物品 ID 到独立上限的只读映射。可整体替换，改一项用 [method set_stack_limit]。
@export var stack_limits: Dictionary = {}:
	get: return _data.stack_limits
	set(value):
		var previous := _data.stack_limits
		var changed: Array[int] = []
		if not _data.set_stack_limits(value, changed):
			push_warning("[UFrameInventory] 上限配置无效或容量不足，已保留原规则")
			return
		_emit_changes(changed)
		if not is_same(previous, _data.stack_limits):
			stack_limits_changed.emit()
#endregion

#region 生命周期
func _init() -> void:
	# 旧项目可能在节点子类里覆写上限。仅在这种情况下让模型回查节点。
	if Callbacks.overrides(get_script(), UFrameInventory, &"get_stack_limit"):
		_data._limit_query = get_stack_limit
#endregion

#region 背包操作
## 自动添加物品，优先填充同类堆叠，再使用空格。 [br]
## 返回实际加入数量。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 请求物品数量
func add_item(item_id: StringName, count: int = 1) -> int:
	var changed: Array[int] = []
	var added := _data.add_item(item_id, count, changed)
	_emit_changes(changed)
	return added

## 整笔加入，可跨多格。空间不足时返回 false，保留原有物品，不发变化信号。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 必须全部放入的数量
func try_add_item(item_id: StringName, count: int = 1) -> bool:
	var changed: Array[int] = []
	if not _data.try_add_item(item_id, count, changed):
		return false
	_emit_changes(changed)
	return true

## 批量添加“物品 ID → 请求数量”，返回实际加入的非零数量映射。 [br]
## 只扫描一次背包建立本次操作的空格与未满堆叠索引；不维护长期索引。 [br]
## 按输入字典顺序分配空格，容量不足时允许部分加入；忽略空 ID 和非正数数量。 [br]
## 全部写入后统一通知，每个变化格子一次、整体一次。适合集中掉落和初始化。 [br][br]
## [param items] : 物品 ID 到请求数量的映射
func add_items(items: Dictionary[StringName, int]) -> Dictionary[StringName, int]:
	var changed: Array[int] = []
	var added := _data.add_items(items, changed)
	_emit_changes(changed)
	return added

## 从 [param index] 格移除请求的 [param count] 个物品，并返回实际移除数量。 [br][br]
## [param index] : 格子下标，从 [code]0[/code] 开始 [br]
## [param count] : 请求物品数量
func remove_from_slot(index: int, count: int = 1) -> int:
	return take_from_slot(index, count).get("count", 0)

## 从源格子向目标格子移动堆叠。 [br]
## 目标为空时直接移动，同类合并至上限，异类仅整堆交换。 [br]
## 返回实际从源格移出的数量，失败返回 [code]0[/code]。 [br][br]
## [param from_index] : 源格子下标 [br]
## [param to_index] : 目标格子下标 [br]
## [param amount] : 请求移动数量；负数表示移动整个堆叠
func move_stack(from_index: int, to_index: int, amount: int = -1) -> int:
	var moved := _data.move_stack(from_index, to_index, amount)
	if moved > 0:
		_emit_changes([from_index, to_index])
	return moved

## 把 [param from_index] 中向下取整的一半移动到空的 [param to_index]；失败返回 [code]0[/code]。 [br][br]
## [param from_index] : 源格子下标 [br]
## [param to_index] : 目标格子下标
func split_half(from_index: int, to_index: int) -> int:
	if not _is_valid_index(from_index) or _slot_count(from_index) < 2:
		return 0
	if not _is_valid_index(to_index) or not is_slot_empty(to_index):
		return 0
	return move_stack(from_index, to_index, _slot_count(from_index) / 2)

## 尽可能把 [param from_index] 合并到同类 [param to_index]，是 [method move_stack] 的语义入口。 [br][br]
## [param from_index] : 源格子下标 [br]
## [param to_index] : 目标格子下标
func merge_stack(from_index: int, to_index: int) -> int:
	if _slot_id(from_index) != _slot_id(to_index):
		return 0
	return move_stack(from_index, to_index)

## 为 [param item_id] 设置独立堆叠上限 [param limit]。 [br]
## 新规则容量不足时返回 [code]false[/code]，并保持原规则和内容。 [br][br]
## [param item_id] : 物品 ID [br]
## [param limit] : 堆叠数量上限，最小为 [code]1[/code]
func set_stack_limit(item_id: StringName, limit: int) -> bool:
	var previous := _data.stack_limits
	var changed: Array[int] = []
	if not _data.set_stack_limit(item_id, limit, changed):
		return false
	_emit_changes(changed)
	if not is_same(previous, _data.stack_limits):
		stack_limits_changed.emit()
	return true

## 消耗 [param count] 个指定物品；总数量不足时不修改任何格子并返回 [code]false[/code]。 [br]
## 成功时只刷新一次总数缓存，并在完整操作结束后发出整体变化信号。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 请求物品数量
func consume_item(item_id: StringName, count: int = 1) -> bool:
	var changed: Array[int] = []
	if not _data.consume_item(item_id, count, changed):
		return false
	_emit_changes(changed)
	return true

## 从 [param index] 取出最多 [param amount] 个物品。 [br]
## 返回可由 [method place_stack] 放回的堆叠字典，失败时返回空字典。 [br][br]
## [param index] : 格子下标，从 [code]0[/code] 开始 [br]
## [param amount] : 最多取出的物品数量
func take_from_slot(index: int, amount: int = 1) -> Dictionary:
	var stack := _data.take(index, mini(amount, _slot_count(index)))
	if not stack.is_empty():
		_emit_changes([index])
	return stack

## 把外部堆叠放入指定格子，并返回未能放入的剩余堆叠。 [br]
## 目标为空或物品相同时可以放入，不同物品不会自动交换。 [br][br]
## [param index] : 格子下标，从 [code]0[/code] 开始 [br]
## [param stack] : 包含 [code]item_id[/code] 和 [code]count[/code] 的外部堆叠 [br]
## [param amount] : 本次尝试放入的数量；负数表示全部放入
func place_stack(index: int, stack: Dictionary, amount: int = -1) -> Dictionary:
	if not _is_valid_index(index) or stack.is_empty():
		return stack.duplicate()
	var entry := _standard_stack(stack)
	if entry.is_empty():
		return stack.duplicate()
	var item_id: StringName = entry.item_id
	var source_count: int = entry.count
	if source_count <= 0:
		return {}
	if not is_slot_empty(index) and _slot_id(index) != item_id:
		return stack.duplicate()
	var requested := source_count if amount < 0 else mini(amount, source_count)
	var free_space := get_stack_limit(item_id) - _slot_count(index)
	var placed := mini(requested, mini(free_space, InventoryData.MAX_TOTAL - get_total_count()))
	if placed <= 0:
		return stack.duplicate()
	if not _data.set_stack(index, {"item_id": item_id, "count": _slot_count(index) + placed}):
		return stack.duplicate()
	_emit_changes([index])
	var remaining := source_count - placed
	return {} if remaining == 0 else {"item_id": item_id, "count": remaining}

## 整理并合并全部堆叠；同一分类内按物品 ID 排列。 [br]
## 当前规则容量不足时返回 [code]false[/code]，且不修改任何格子。 [br]
## 已经有序且堆叠不变时不写入数据，也不发送变化信号。 [br][br]
## [param sort_key] : 可选分类回调，接收物品 ID 并返回分类字符串；为空时按 ID 排列
func sort_and_merge(sort_key: Callable = Callable()) -> bool:
	var changed: Array[int] = []
	if not _data._try_repack(changed, sort_key):
		return false
	_emit_changes(changed)
	return true

## 清空全部格子；背包已经为空时不会发出变化信号。
func clear() -> void:
	_emit_changes(_data.clear())

## 从 [param saved_slots] 恢复全部格子，输入通常来自 [method get_slots]。 [br]
## 非法、超上限或超出容量的内容会使整个操作失败，原背包保持不变。 [br][br]
## [param saved_slots] : 待恢复的格子数组，通常来自 [method get_slots]
func set_slots(saved_slots: Array) -> bool:
	var next_slots: Array[Dictionary] = []
	next_slots.resize(slot_count)
	next_slots.fill(InventoryData.EMPTY)
	for index in saved_slots.size():
		var slot: Variant = saved_slots[index]
		if slot == null or (slot is Dictionary and slot.is_empty()):
			continue
		if index >= slot_count or not slot is Dictionary:
			return false
		next_slots[index] = _standard_stack(slot)
		if next_slots[index].is_empty():
			return false
	if not _data.restore(next_slots):
		return false
	_emit_all_slots_changed()
	return true
#endregion

#region 背包查询
## 获取 [param index] 的格子副本；无效下标或空格返回空字典。 [br][br]
## [param index] : 格子下标，从 [code]0[/code] 开始
func get_slot(index: int) -> Dictionary:
	return _data.get_stack(index)

## 判断 [param index] 是否为空；无效下标也视为空。 [br][br]
## [param index] : 格子下标，从 [code]0[/code] 开始
func is_slot_empty(index: int) -> bool:
	return _data.peek(index).is_empty()

## 获取 [param item_id] 的有效堆叠上限。 [br][br]
## [param item_id] : 物品 ID
func get_stack_limit(item_id: StringName) -> int:
	return _data._configured_limit(item_id)

## 从缓存获取 [param item_id] 的总数量，调用成本固定。 [br][br]
## [param item_id] : 物品 ID
func get_count(item_id: StringName) -> int:
	return _data.get_count(item_id)

## 判断是否拥有至少 [param count] 个 [param item_id]。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 请求物品数量
func has_item(item_id: StringName, count: int = 1) -> bool:
	return count > 0 and get_count(item_id) >= count

## 获取背包中全部物品的总数量。
func get_total_count() -> int:
	return _data.get_total_count()

## 获取“物品 ID → 总数量”的缓存副本，适合不关心格子位置的界面。
func get_all_items() -> Dictionary[StringName, int]:
	return _data.get_all_items()

## 获取可保存的格子数组深层副本。
func get_slots() -> Array[Dictionary]:
	return _data.get_slots()

## 获取当前已占用的格子数量。
func get_used_slot_count() -> int:
	return _data.get_used_slot_count()
#endregion

#region 格位与通知
# 节点只接收普通物品。附加数据交给能解释它的模型，不能在放回或读档时丢弃。
static func _standard_stack(stack: Dictionary) -> Dictionary:
	var id: Variant = stack.get("item_id")
	if stack.size() != 2 or not (id is String or id is StringName) or id.is_empty():
		return {}
	var count: Variant = InventoryData._integer(stack.get("count"))
	if count == null:
		return {}
	return {"item_id": StringName(id), "count": count}

func _is_valid_index(index: int) -> bool:
	return index >= 0 and index < slot_count

func _slot_id(index: int) -> StringName:
	return _data.peek(index).get("item_id", &"")

func _slot_count(index: int) -> int:
	return _data.peek(index).get("count", 0)

func _emit_changes(indices: Array[int]) -> void:
	for index in indices:
		slot_changed.emit(index)
	if not indices.is_empty():
		inventory_changed.emit()

## 为全部格子发出变化信号，再发出一次整体变化信号。

func _emit_all_slots_changed() -> void:
	for index in slot_count:
		slot_changed.emit(index)
	inventory_changed.emit()
#endregion
