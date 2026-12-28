extends RefCounted

## 背包选格与整理算法。直接处理调用方传入的格子，不持有组件、缓存或界面。
## 选格只读，整理先检查容量再原地合并。信号由 UFrameInventory 在完整操作后发出。

#region 单种物品入包
## 按格序先补同类未满堆，再用空格。只写入目标下标，返回实际能放入的总数。 [br]
## 调用方可据此整笔拒绝或按顺序放入，每格最多补到上限。无需先复制库存。 [br][br]
## [param slots] : 已校验的格子，空格为 {}，物品数量字段为 count [br]
## [param item_id] : 物品 ID [br]
## [param count] : 请求数量 [br]
## [param limit] : 每格堆叠上限 [br]
## [param targets] : 由调用方提供，先清空再按填充顺序写入下标 [br]
## [param id_field] : 格子存放 ID 的字段名 [br]
## [param has_existing] : 已确认没有同类物品时可传 false，跳过合堆查找
static func plan_add(slots: Array[Dictionary], item_id: StringName, count: int, limit: int,
		targets: Array[int], id_field := "item_id", has_existing := true) -> int:
	targets.clear()
	if item_id.is_empty() or count <= 0 or limit <= 0:
		return 0
	var remaining := count
	var first_empty := 0
	if has_existing and limit > 1:
		first_empty = slots.size()
		for index in slots.size():
			var slot := slots[index]
			if slot.is_empty():
				first_empty = mini(first_empty, index)
			elif slot.size() == 2 and slot[id_field] == item_id and slot.count < limit:
				targets.append(index)
				remaining -= mini(remaining, limit - slot.count)
				if remaining == 0:
					return count
	# 一堆只需回到记住的首个空格。更大的请求可以继续使用后面的空格。
	for index in range(first_empty, slots.size()):
		if slots[index].is_empty():
			targets.append(index)
			remaining -= mini(remaining, limit)
			if remaining == 0:
				break
	return count - remaining
#endregion

#region 容量与整理
## 按物品各自的堆叠上限计算所需格数，容量不够时提前返回。 [br][br]
## [param totals] : 每种物品已有的数量 [br]
## [param capacity] : 可以使用的格数 [br]
## [param limit_for] : 组件提供的有效堆叠上限查询
static func fits(totals: Dictionary[StringName, int], capacity: int, limit_for: Callable) -> bool:
	var required := 0
	for item_id: StringName in totals:
		var limit: int = limit_for.call(item_id)
		if limit <= 0:
			return false
		@warning_ignore("integer_division")
		required += 1 + (totals[item_id] - 1) / limit
		if required > capacity:
			return false
	return true

## 容量已确认后原地整理，返回实际变化的下标。有序时复用原格子并返回空数组。 [br][br]
## [param slots] : 唯一的格子数组 [br]
## [param totals] : 每种物品已有的数量 [br]
## [param limit_for] : 与容量检查相同的上限查询 [br]
## [param sort_key] : 可选分类回调 [br]
## [param changed] : 可复用调用方的变化下标数组
static func repack(slots: Array[Dictionary], totals: Dictionary[StringName, int],
		limit_for: Callable, sort_key: Callable, changed: Array[int] = []) -> Array[int]:
	return repack_ordered(slots, totals, limit_for, ordered_ids(totals.keys(), sort_key), changed)

## 按已核对的 ID 顺序写入，写入期间不再调用分类函数。
static func repack_ordered(slots: Array[Dictionary], totals: Dictionary[StringName, int],
		limit_for: Callable, ids: Array, changed: Array[int]) -> Array[int]:
	changed.clear()
	var write_index := 0
	for item_id: StringName in ids:
		var remaining := totals[item_id]
		var limit: int = limit_for.call(item_id)
		while remaining > 0:
			var packed_count := mini(remaining, limit)
			var slot := slots[write_index]
			if slot.is_empty() or slot.item_id != item_id or slot.count != packed_count:
				slots[write_index] = {"item_id": item_id, "count": packed_count}
				changed.append(write_index)
			remaining -= packed_count
			write_index += 1
	for index in range(write_index, slots.size()):
		if not slots[index].is_empty():
			slots[index] = {}
			changed.append(index)
	return changed
#endregion

#region 分类排序
## 原地排列 ID。每种物品只求一次分类，分类相同时按 ID 排列。
static func ordered_ids(item_ids: Array, sort_key: Callable) -> Array:
	if not sort_key.is_valid():
		item_ids.sort()
		return item_ids
	var keys := {}
	for item_id: StringName in item_ids:
		keys[item_id] = String(sort_key.call(item_id))
	item_ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var a_key: String = keys[a]
		var b_key: String = keys[b]
		return String(a) < String(b) if a_key == b_key else a_key < b_key
	)
	return item_ids
#endregion
