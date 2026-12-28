extends RefCounted

## 无节点的格子背包。UFrameInventory 负责 Inspector 与通知，服务端可直接使用本模型。
## 一份格子对应一份总数索引。已发布的堆只读，改动时只替换受影响的格子。
class_name UFrameInventoryData

const Packing := preload("InventoryPacking.gd")

#region 背包数据
const EMPTY := {}
const MAX_TOTAL := 9223372036854775807
var _slots: Array[Dictionary] = []
var _totals: Dictionary[StringName, int] = {}
var _total_count := 0
var _id_field := "item_id"
var _limit_query: Callable
var _default_limit := 99
var _limits: Dictionary = EMPTY

## 默认上限。放不下时保留原值，需要判断结果时用 [method set_max_stack_size]。
var max_stack_size: int:
	get: return _default_limit
	set(value): set_max_stack_size(value)

## 只读的单项上限表。可整体赋值，修改一项用 [method set_stack_limit]。
var stack_limits: Dictionary:
	get: return _limits
	set(value): set_stack_limits(value)
#endregion

#region 创建与查询
## 创建固定数量的空格，无需入树。 [br][br]
## [param capacity] : 格子数，可为零
func _init(capacity: int = 64) -> void:
	_slots.resize(maxi(0, capacity))
	_slots.fill(EMPTY)

## 返回格数，含空格。
func size() -> int:
	return _slots.size()

## 查询单格上限，使用外部物品目录的子类可覆写，返回 0 表示拒绝该物品。 [br][br]
## [param item_id] : 物品 ID
func get_stack_limit(item_id: StringName) -> int:
	if _limit_query.is_valid():
		return _limit_query.call(item_id)
	return _configured_limit(item_id)

func _configured_limit(item_id: StringName) -> int:
	return _limits.get(item_id, _default_limit)

## 从数量索引读取，不展开物品内部数据。 [br][br]
## [param item_id] : 物品 ID
func get_count(item_id: StringName) -> int:
	return _totals.get(item_id, 0)

## 返回物品总数索引的独立副本。
func get_all_items() -> Dictionary[StringName, int]:
	return _totals.duplicate()

## 返回所有格子的物品总数。
func get_total_count() -> int:
	return _total_count

## 返回非空格数。
func get_used_slot_count() -> int:
	var used := 0
	for slot in _slots:
		if not slot.is_empty():
			used += 1
	return used

## 取格子的只读引用。无效下标和空格均返回空字典。 [br][br]
## [param index] : 格子下标
func peek(index: int) -> Dictionary:
	return _slots[index] if index >= 0 and index < size() else EMPTY

## 需要修改副本时使用，修改结果不会写回库存。 [br][br]
## [param index] : 格子下标
func get_stack(index: int) -> Dictionary:
	return peek(index).duplicate(true)

## 返回所有格子的可编辑副本。只需要读取时优先使用 [method snapshot]。
func get_slots() -> Array[Dictionary]:
	return _slots.duplicate(true)

## 共享不可变物品堆。后续写入不改变已经返回的快照。
func snapshot() -> Array[Dictionary]:
	var result := _slots.duplicate()
	result.make_read_only()
	return result

## 统一检查数量和上限。附加数据只允许用于独占一格的物品。 [br][br]
## [param stack] : 要写入一个格子的完整数据
func valid_stack(stack: Dictionary) -> bool:
	if stack.is_empty():
		return true
	if not stack.get("count") is int or stack.count < 1:
		return false
	var key: Variant = stack.get(_id_field)
	if not (key is StringName or key is String) or key.is_empty():
		return false
	var limit := get_stack_limit(key)
	if stack.count > limit or (stack.size() > 2 and limit != 1):
		return false
	return _valid_record(stack)

# 子类在这里验证 ID 的存储类型、附加字段与嵌套深度。此时尚未深拷贝输入。
func _valid_record(stack: Dictionary) -> bool:
	return stack.size() == 2 and stack[_id_field] is StringName
#endregion

#region 加入物品
## 尽量装入，返回实际装入数。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 请求数量 [br]
## [param changed] : 可选的变化下标输出，供节点一次通知
func add_item(item_id: StringName, count: int = 1, changed: Array[int] = []) -> int:
	return _add(item_id, count, false, changed)

## 全部能放下才写入，可以跨格。拒绝时不改库存，也没有变化下标。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 请求数量 [br]
## [param changed] : 可选的变化下标输出，供节点一次通知
func try_add_item(item_id: StringName, count: int = 1, changed: Array[int] = []) -> bool:
	return _add(item_id, count, true, changed) > 0

## 检查 [method insert] 使用的单格数据。数量超过单格上限时返回 false。
## 要跨格交付任意数量，直接用 [method try_add_item]，无需预查。 [br][br]
## [param stack] : 与格子同格式的物品堆
func can_fit(stack: Dictionary) -> bool:
	if stack.is_empty() or not valid_stack(stack) or stack.count > MAX_TOTAL - _total_count:
		return false
	var id: StringName = stack[_id_field]
	var targets: Array[int] = []
	return Packing.plan_add(_slots, id, stack.count, get_stack_limit(id), targets, _id_field, _totals.has(id)) == stack.count

## 完整放入一堆，保留不可堆叠物品的附加数据。默认使用整个背包。 [br][br]
## [param stack] : 含实际数量的单格数据 [br]
## [param start] : 首个可用格 [br]
## [param end] : 结束下标，不含该格，-1 表示直到末尾
func insert(stack: Dictionary, start: int = 0, end: int = -1) -> bool:
	if end == -1:
		end = size()
	if start < 0 or start >= end or end > size() or stack.is_empty() or not valid_stack(stack):
		return false
	return _add(stack[_id_field], stack.count, true, [], stack, start, end) > 0

# 两种数量入口和带附加数据的入口在此汇合，先只读选格，确定可提交数量后再写。
func _add(id: StringName, count: int, require_all: bool, changed: Array[int],
		stack: Dictionary = EMPTY, start: int = 0, end: int = -1) -> int:
	var slots := _slots if start == 0 and (end == -1 or end == size()) else _slots.slice(start, end)
	var limit := get_stack_limit(id)
	var requested := mini(count, MAX_TOTAL - _total_count)
	var added := Packing.plan_add(slots, id, requested, limit, changed, _id_field, _totals.has(id))
	if added == 0 or (require_all and added != count):
		changed.clear()
		return 0
	var remaining := added
	for offset in changed:
		var index := start + offset
		remaining -= _fill_slot(index, id, remaining, limit, stack)
	_change_total(id, added)
	return added

## 批量添加“物品 ID → 请求数量”，返回实际加入的非零数量映射。 [br]
## 只扫描一次背包建立本次操作的空格与未满堆叠索引。 [br]
## 按输入字典顺序分配空格，忽略空 ID 和非正数数量。 [br]
## 容量不足时只记录实际放入的数量。 [br][br]
## [param items] : 物品 ID 到请求数量的映射 [br]
## [param changed] : 写入有变化的下标
func add_items(items: Dictionary[StringName, int], changed: Array[int] = []) -> Dictionary[StringName, int]:
	changed.clear()
	var added: Dictionary[StringName, int] = {}
	if items.is_empty():
		return added
	var empty_slots: Array[int] = []
	var partial_stacks: Dictionary[StringName, Array] = {}
	for index in size():
		var slot := _slots[index]
		if slot.is_empty():
			empty_slots.append(index)
		elif slot.size() == 2 and items.get(slot[_id_field], 0) > 0 and slot.count < get_stack_limit(slot[_id_field]):
			var indices: Array = partial_stacks.get_or_add(slot[_id_field], [])
			indices.append(index)
	var next_empty := 0
	for item_id: StringName in items:
		var requested := mini(items[item_id], MAX_TOTAL - _total_count)
		if item_id.is_empty() or requested <= 0:
			continue
		var remaining := requested
		var limit := get_stack_limit(item_id)
		if limit <= 0:
			continue
		for index: int in partial_stacks.get(item_id, []):
			if remaining == 0:
				break
			remaining -= _fill_slot(index, item_id, remaining, limit)
			changed.append(index)
		while remaining > 0 and next_empty < empty_slots.size():
			var index := empty_slots[next_empty]
			next_empty += 1
			remaining -= _fill_slot(index, item_id, remaining, limit)
			changed.append(index)
		var amount := requested - remaining
		if amount > 0:
			added[item_id] = amount
			_change_total(item_id, amount)
	return added

func _fill_slot(index: int, item_id: StringName, count: int, limit: int, source: Dictionary = EMPTY) -> int:
	var previous: int = _slots[index].get("count", 0)
	var moved := mini(count, limit - previous)
	if source.size() > 2:
		_slots[index] = _with_count(source, moved)
	else:
		_slots[index] = _plain_stack(item_id, previous + moved)
	return moved
#endregion

#region 单格与整包事务
## 覆盖一格，传入空字典可清空。 [br][br]
## [param index] : 格子下标 [br]
## [param stack] : 完整的新物品堆
func set_stack(index: int, stack: Dictionary) -> bool:
	if index < 0 or index >= size() or not valid_stack(stack):
		return false
	var old := _slots[index]
	if stack.get("count", 0) - old.get("count", 0) > MAX_TOTAL - _total_count:
		return false
	if not old.is_empty():
		_change_total(old[_id_field], -old.count)
	_slots[index] = _copy_stack(stack)
	if not stack.is_empty():
		_change_total(stack[_id_field], stack.count)
	return true

## 从一格取出指定数量，数量不足时返回空字典，不扣除。 [br][br]
## [param index] : 格子下标 [br]
## [param count] : 必须全数取出的数量
func take(index: int, count: int) -> Dictionary:
	var slot := peek(index)
	if slot.is_empty() or count < 1 or count > slot.count:
		return {}
	var result := slot.duplicate(true)
	result.count = count
	_decrease_slot(index, count)
	_change_total(slot[_id_field], -count)
	return result

## 在同一库存中移动物品。完整异类堆交换位置，同类普通堆按上限合并。 [br][br]
## [param from_index] : 来源格 [br]
## [param to_index] : 目标格 [br]
## [param amount] : 请求数量，负数表示整堆
func move_stack(from_index: int, to_index: int, amount: int = -1) -> int:
	var source := peek(from_index)
	if source.is_empty() or from_index == to_index or to_index < 0 or to_index >= size():
		return 0
	var target := _slots[to_index]
	var id: StringName = source[_id_field]
	var requested := int(source.count) if amount < 0 else mini(amount, source.count)
	if requested <= 0:
		return 0
	if not target.is_empty() and (target[_id_field] != id or target.size() > 2 or source.size() > 2):
		if requested != source.count or (target[_id_field] == id and target == source):
			return 0
		_slots[to_index] = source
		_slots[from_index] = target
		return requested
	var limit := get_stack_limit(id)
	var moved := mini(requested, limit - int(target.get("count", 0)))
	if moved <= 0:
		return 0
	if moved == source.count and target.is_empty():
		_slots[to_index] = source
	else:
		_fill_slot(to_index, id, moved, limit, source)
	_decrease_slot(from_index, moved)
	return moved

## 先用数量索引检查，再按格序扣除。 [br][br]
## [param item_id] : 物品 ID [br]
## [param count] : 一次必须扣足的数量 [br]
## [param changed] : 可选的变化下标输出
func consume_item(item_id: StringName, count: int = 1, changed: Array[int] = []) -> bool:
	changed.clear()
	if count <= 0 or get_count(item_id) < count:
		return false
	var remaining := count
	for index in size():
		var slot := _slots[index]
		if slot.is_empty() or slot[_id_field] != item_id:
			continue
		var removed := mini(remaining, slot.count)
		_decrease_slot(index, removed)
		remaining -= removed
		changed.append(index)
		if remaining == 0:
			break
	_change_total(item_id, -count)
	return true

## 验证所有格子，通过后整体替换。 [br][br]
## [param slots] : 与背包等长的格子数组
func restore(slots: Array) -> bool:
	if slots.size() != size():
		return false
	var next: Array[Dictionary] = []
	var total := 0
	for slot in slots:
		if not slot is Dictionary or not valid_stack(slot):
			return false
		var count: int = slot.get("count", 0)
		if count > MAX_TOTAL - total:
			return false
		total += count
		next.append(_copy_stack(slot))
	_slots = next
	_rebuild_totals()
	return true

## 创建独立候选库存。只复制格子引用和数量索引，供多步操作成功后整体替换。
func fork() -> RefCounted:
	var copy := _empty_copy()
	copy._slots = _slots.duplicate()
	copy._totals = _totals.duplicate()
	copy._total_count = _total_count
	return copy

# 有额外构造参数的子类在这里复制规则，格子与总量仍由 fork() 统一复制。
func _empty_copy() -> RefCounted:
	var copy = get_script().new(0)
	copy._default_limit = _default_limit
	copy._limits = _limits
	return copy
#endregion

#region 堆叠规则与容量
## 修改默认上限，容量不足返回 false 并保留原状。 [br][br]
## [param limit] : 新的默认上限，最小为 1 [br]
## [param changed] : 输出重排时发生变化的格子下标
func set_max_stack_size(limit: int, changed: Array[int] = []) -> bool:
	return _apply_limits(maxi(limit, 1), _limits, changed)

## 修改一种物品的上限。背包装不下时不改规则和格子。 [br][br]
## [param item_id] : 物品 ID [br]
## [param limit] : 新的单格上限，最小为 1 [br]
## [param changed] : 输出重排时发生变化的格子下标
func set_stack_limit(item_id: StringName, limit: int, changed: Array[int] = []) -> bool:
	if item_id.is_empty():
		changed.clear()
		return false
	# 手动移动后再次设置相同的单项上限，仍按原组件约定整理已有物品。
	limit = maxi(limit, 1)
	if _limits.get(item_id) == limit:
		return _apply_limits(_default_limit, _limits, changed, item_id)
	var next := _limits.duplicate()
	next[item_id] = limit
	next.make_read_only()
	return _apply_limits(_default_limit, next, changed, item_id)

## 整体替换单项规则。保留仍合法的格子布局，空字典恢复默认上限。无效配置或容量不足返回 false。 [br][br]
## [param limits] : 物品 ID 到上限的映射，调用后可继续编辑原字典 [br]
## [param changed] : 输出重排时发生变化的格子下标
func set_stack_limits(limits: Dictionary, changed: Array[int] = []) -> bool:
	changed.clear()
	var next := {}
	for id in limits:
		if not (id is StringName or id is String) or id.is_empty():
			return false
		var limit: Variant = _integer(limits[id])
		if limit == null:
			return false
		next[id] = maxi(limit, 1)
	next.make_read_only()
	return _apply_limits(_default_limit, next, changed)

# 兼容 JSON 整数和旧版整数文本，避免把小数、布尔或无效文本静默截成整数。
static func _integer(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_finite(value) and float(int(value)) == value:
		return int(value)
	if value is String and value.is_valid_int():
		return int(value)
	return null

# 子类可通过 super 查询默认配置。先让上限查询看到候选规则，校验失败只需还原默认值和规则表。
func _apply_limits(limit: int, limits: Dictionary, changed: Array[int], item_id: StringName = &"") -> bool:
	changed.clear()
	if item_id.is_empty() and limit == _default_limit and limits == _limits:
		return true
	var previous_default := _default_limit
	var previous_limits := _limits
	_default_limit = limit
	_limits = limits
	if _totals.is_empty() or (not item_id.is_empty() and not _totals.has(item_id)):
		return true
	# 整表赋值也用于加载已有场景。格子仍然合法时保留玩家手动摆放的位置。
	if item_id.is_empty() and limit == previous_default and _slots.all(valid_stack):
		return true
	if _try_repack(changed):
		return true
	_default_limit = previous_default
	_limits = previous_limits
	return false

# 组件可在检查器中调节容量。宿主的固定格背包只在构造时指定格数。
func _resize(capacity: int) -> bool:
	if capacity < 0:
		return false
	var previous := size()
	for i in range(capacity, previous):
		if not _slots[i].is_empty():
			return false
	_slots.resize(capacity)
	for i in range(previous, capacity):
		_slots[i] = EMPTY
	return true

# 自定义格式或带附加数据的格子不能按总量重建。只有原布局仍合法时才接受新配置。
func _try_repack(changed: Array[int], sort_key: Callable = Callable()) -> bool:
	# 分类回调可能改变库存。先排好 ID，再核对种类，数量和上限以回调结束后为准。
	var by_category := sort_key.is_valid()
	var ids: Array
	if by_category:
		ids = Packing.ordered_ids(_totals.keys(), sort_key)
		if ids.size() != _totals.size() or not _totals.has_all(ids):
			return false
	if _id_field != "item_id" or _slots.any(func(slot: Dictionary) -> bool: return slot.size() > 2):
		return _slots.all(valid_stack)
	if not Packing.fits(_totals, size(), get_stack_limit):
		return false
	if by_category:
		Packing.repack_ordered(_slots, _totals, get_stack_limit, ids, changed)
	else:
		Packing.repack(_slots, _totals, get_stack_limit, sort_key, changed)
	for index in changed:
		_slots[index].make_read_only()
	return true

## 清空库存，返回原先非空的下标。
func clear() -> Array[int]:
	var changed: Array[int] = []
	for index in size():
		if not _slots[index].is_empty():
			_slots[index] = EMPTY
			changed.append(index)
	_totals.clear()
	_total_count = 0
	return changed
#endregion

#region 只读堆与数量索引
func _plain_stack(item_id: StringName, count: int) -> Dictionary:
	var result := _make_stack(item_id, count)
	result.make_read_only()
	return result

func _make_stack(item_id: StringName, count: int) -> Dictionary:
	return {"item_id": item_id, "count": count}

func _with_count(stack: Dictionary, count: int) -> Dictionary:
	if count == 0:
		return EMPTY
	var has_extra := stack.size() > 2
	var result := stack.duplicate(has_extra)
	result.count = count
	if has_extra:
		_freeze(result)
	else:
		result.make_read_only()
	return result

func _copy_stack(stack: Dictionary) -> Dictionary:
	return EMPTY if stack.is_empty() else _with_count(stack, stack.count)

static func _freeze(value: Variant) -> void:
	if value is Dictionary:
		for key in value:
			_freeze(value[key])
		value.make_read_only()
	elif value is Array:
		for child in value:
			_freeze(child)
		value.make_read_only()

func _decrease_slot(index: int, amount: int) -> void:
	var old := _slots[index]
	_slots[index] = _with_count(old, old.count - amount)

func _change_total(item_id: StringName, delta: int) -> void:
	_total_count += delta
	var total := get_count(item_id) + delta
	if total > 0:
		_totals[item_id] = total
	else:
		_totals.erase(item_id)

func _rebuild_totals() -> void:
	_totals.clear()
	_total_count = 0
	for slot in _slots:
		if not slot.is_empty():
			_change_total(slot[_id_field], slot.count)
#endregion
