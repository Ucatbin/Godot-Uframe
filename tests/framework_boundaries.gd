extends Node

## 框架边界回归，供 test_runner 调用。
## 覆盖缓存隔离、同步重入、批量事务、连续帧和音频请求；不负责性能计时。

class SingleItemInventory extends UFrameInventory:
	var allow_unique := true

	func get_stack_limit(item_id: StringName) -> int:
		if item_id == &"unique":
			return 1 if allow_unique else 0
		return super.get_stack_limit(item_id)

class TaggedInventory extends UFrameInventoryData:
	func _valid_record(stack: Dictionary) -> bool:
		return super._valid_record(stack) or (stack.get("tag") is String and stack.size() == 3)

class RedirectState extends UFrameState:
	var target: StringName
	var deferred := false
	var exits := 0

	func on_enter(_data: Dictionary = {}) -> void:
		if target.is_empty():
			return
		if deferred:
			state_machine.change_state.call_deferred(target)
		else:
			state_machine.change_state(target)

	func on_exit() -> void:
		exits += 1

class PhysicsBehavior extends UFrameBehavior:
	var calls := 0

	func on_physics_update(delta: float) -> void:
		super.on_physics_update(delta)
		calls += 1

class InheritedBehavior extends PhysicsBehavior:
	pass

class UpdateBehavior extends UFrameBehavior:
	var calls := 0

	func on_update(_delta: float) -> void:
		calls += 1

class UpdateState extends UFrameState:
	var calls := 0

	func on_update(delta: float) -> void:
		super.on_update(delta)
		calls += 1

class InheritedState extends UpdateState:
	pass

class PhysicsState extends UFrameState:
	var calls := 0

	func on_physics_update(_delta: float) -> void:
		calls += 1
		state_machine.change_state(&"Event")

class NativeBehavior extends UFrameBehavior:
	var calls := 0

	func _physics_process(_delta: float) -> void:
		calls += 1

class NativeMachine extends UFrameStateMachine:
	var calls := 0

	func _process(delta: float) -> void:
		super._process(delta)
		calls += 1

#region 运行时状态
var _failures := 0
#endregion

#region 测试入口
## 返回失败数量，由综合入口决定退出码。
func run() -> int:
	_test_event_snapshots()
	_test_stats_cache()
	_test_inventory_placement()
	_test_inventory_whole_delivery()
	_test_inventory_data()
	_test_inventory_rules()
	_test_inventory_limit_changes()
	_test_inventory_input()
	_test_inventory_totals()
	_test_inventory_batch()
	_test_health_notifications()
	_test_input_lifecycle()
	_test_camera_binding()
	_test_loot_batch_consumer()
	await _test_state_reentry()
	await _test_behavior_processing()
	await _test_state_processing()
	await _test_native_processing()
	await _test_audio_requests()
	return _failures
#endregion

#region 同步数据与生命周期
func _test_event_snapshots() -> void:
	var bus := UFrameEventBus.new()
	var nested := [false]
	var calls := [0]
	bus.subscribe(&"nested", func() -> void:
		if not nested[0]:
			nested[0] = true
			bus.publish(&"nested")
	)
	bus.subscribe(&"nested", func() -> void: calls[0] += 1, true)
	bus.publish(&"nested")
	_expect(calls[0] == 1, "嵌套发布不能重复消费后续 once 订阅")
	var values: Array[int] = []
	var late := func() -> void: values.append(2)
	bus.subscribe(&"replace", func() -> void:
		values.append(1)
		bus.unsubscribe(&"replace", late)
		bus.subscribe(&"replace", late)
	, true)
	bus.subscribe(&"replace", late)
	bus.publish(&"replace")
	_expect(values == [1], "取消并重订阅不能复活旧快照中的记录")
	bus.publish(&"replace")
	_expect(values == [1, 2], "新订阅应在下次发布生效")
	bus.subscribe(&"clear", func() -> void: bus.clear())
	bus.subscribe(&"clear", func() -> void: values.append(3))
	bus.publish(&"clear")
	_expect(values == [1, 2], "clear 应立即使快照剩余订阅失效")
	bus.free()

func _test_stats_cache() -> void:
	var stats := UFrameStats.new()
	_expect(stats.get_stat("missing", 10.0) == 10.0, "缺少配置时使用本次默认值")
	_expect(stats.get_stat("missing", 20.0) == 20.0, "默认值不能被前次缓存覆盖")
	var mod := UFrameStatModifier.new()
	mod.stat_name = "missing"
	mod.value = 2.0
	stats.add_modifier(mod)
	_expect(stats.get_stat("missing", 20.0) == 22.0, "无基础配置的修正不能缓存通知阶段的零默认值")
	var source := {"speed": 10.0}
	stats.base_stats = source
	stats.get_stat("speed")
	source["speed"] = 99.0
	_expect(stats.get_stat("speed") == 10.0, "外部配置字典不能绕过属性修改入口")
	_expect(stats.base_stats.is_read_only(), "导出配置的查询快照不可直接修改")
	stats.set_base_stat("speed", 20.0)
	_expect(stats.get_stat("speed") == 20.0, "单项修改会使缓存失效")
	stats.base_stats = {"speed": 30.0}
	_expect(stats.get_stat("speed") == 30.0, "整体替换也会使缓存失效")
	var packed := PackedScene.new()
	stats.name = "Stats"
	_expect(packed.pack(stats) == OK, "Stats 的导出属性仍可场景序列化")
	var restored := packed.instantiate() as UFrameStats
	_expect(restored.get_stat("speed") == 30.0, "场景实例正确恢复基础值配置")
	restored.free()
	stats.free()

func _test_inventory_placement() -> void:
	var bag := UFrameInventory.new()
	bag.slot_count = 4
	bag.max_stack_size = 5
	bag.set_slots([{}, {"item_id": &"a", "count": 4}, {}, {"item_id": &"a", "count": 3}])
	var order: Array[int] = []
	bag.slot_changed.connect(func(index: int) -> void: order.append(index))
	_expect(bag.add_item(&"a", 15) == 13 and bag.get_count(&"a") == 20, "单种加入允许只放入能容纳的数量")
	_expect(order == [1, 3, 0, 2], "先按序填充同类堆叠，再按序使用多个空格")
	_expect(bag.add_item(&"a", 1) == 0 and order.size() == 4, "满包不重复通知")
	bag.free()

func _test_inventory_whole_delivery() -> void:
	# 相同的两个背包。木材每格 3 件，已有两堆共 3 件，还能补 3 件并在空格放 6 件。
	var pickup := UFrameInventory.new()
	var delivery := UFrameInventory.new()
	for bag: UFrameInventory in [pickup, delivery]:
		bag.slot_count = 5
		bag.max_stack_size = 8
		_expect(bag.set_stack_limit(&"wood", 3), "木材使用独立的堆叠上限")
		_expect(bag.set_slots([
			{}, {"item_id": &"wood", "count": 2}, {"item_id": &"apple", "count": 1},
			{}, {"item_id": &"wood", "count": 1},
		]), "装入交付前的格子")

	var changed: Array[int] = []
	var commits: Array[int] = []
	delivery.slot_changed.connect(func(index: int) -> void:
		changed.append(index)
		_expect(delivery.get_slots() == pickup.get_slots(), "第一格通知时所有格子已提交")
		_expect(delivery.get_all_items() == pickup.get_all_items(), "格子回调读到完整的数量缓存")
	)
	delivery.inventory_changed.connect(func() -> void: commits.append(delivery.get_total_count()))

	_expect(not delivery.try_add_item(&""), "整笔加入拒绝空 ID")
	_expect(not delivery.try_add_item(&"wood", 0), "整笔加入拒绝零数量")
	_expect(not delivery.try_add_item(&"wood", -1), "整笔加入拒绝负数量")
	_expect(not delivery.try_add_item(&"wood", 10), "只能装下 9 件时拒绝整笔 10 件交付")
	_expect(delivery.get_slots() == pickup.get_slots() and delivery.get_all_items() == pickup.get_all_items(),
		"失败时已有堆叠、空格和总数都保持原样")
	_expect(changed.is_empty() and commits.is_empty(), "失败时不发送格子和整体通知")

	_expect(pickup.add_item(&"wood", 10) == 9, "拾取 10 件时允许只装下 9 件")
	_expect(delivery.try_add_item(&"wood", 9), "交付 9 件可跨格恰好放满")
	_expect(not delivery.try_add_item(&"wood"), "满包再交付一件也应失败")
	_expect(changed == [1, 4, 0, 3] and commits == [13], "先补堆再用空格，每格一次，整笔一次")

	# 先对照普通拾取，再检查整笔交付后继续使用原有操作。
	_expect(pickup.consume_item(&"wood", 4) and delivery.consume_item(&"wood", 4), "两种加入方式都能跨格消耗")
	_expect(pickup.add_item(&"wood") == 1 and delivery.try_add_item(&"wood"), "省略数量时只补一件")
	_expect(pickup.add_item(&"wood", 4) == 3 and delivery.add_item(&"wood", 4) == 3, "交付后仍能部分拾取")
	_expect(delivery.get_slots() == pickup.get_slots() and delivery.get_count(&"wood") == 12,
		"连续消耗和补货后格子与数量一致")
	_expect(commits == [13, 9, 10, 13], "每次成功操作只发送一次完整的背包总量")
	pickup.free()
	delivery.free()

func _test_inventory_data() -> void:
	var data := UFrameInventoryData.new(2)
	data.max_stack_size = 4
	_expect(data.try_add_item(&"wood", 6), "无节点背包可以整笔跨格加入")
	var first := data.snapshot()
	_expect(first.is_read_only() and first[0].is_read_only(), "发布的快照与堆均为只读")
	var copy := data.fork() as UFrameInventoryData
	_expect(is_same(first[1], copy.peek(1)), "分支复用未修改的堆")
	_expect(not copy.try_add_item(&"wood", 3) and copy.add_item(&"wood", 3) == 2, "分支也支持两种加入方式")
	_expect(copy.get_count(&"wood") == 8 and data.get_count(&"wood") == 6 and first[1].count == 2,
		"分支独立维护格子和总量，旧快照不变")
	var editable := copy.get_slots()
	editable[0].count = 1
	_expect(copy.peek(0).count == 4 and copy.restore(editable) and copy.get_count(&"wood") == 5,
		"修改保存副本不影响库存，恢复后重新计算总量")
	_expect(copy.take(0, 2).is_empty() and copy.get_count(&"wood") == 5, "精确取物不截断数量")
	_expect(copy.clear() == [0, 1] and copy.get_total_count() == 0, "清空时同时清理总量")

func _test_inventory_rules() -> void:
	var custom := SingleItemInventory.new()
	custom.slot_count = 3
	custom.max_stack_size = 4
	_expect(not custom.try_add_item(&"unique", 4), "整笔加入遵循节点覆写的上限")
	_expect(custom.add_item(&"unique", 2) == 2 and custom.get_used_slot_count() == 2, "普通加入也遵循覆写")
	_expect(custom.try_add_item(&"wood", 4) and custom.sort_and_merge(), "节点的父类上限和整理仍可用")
	_expect(custom.get_slot(0).count == 1 and custom.get_slot(1).count == 1, "整理沿用覆写的上限")
	var before := custom.get_slots()
	custom.allow_unique = false
	_expect(not custom.sort_and_merge() and not custom.set_stack_limit(&"wood", 5),
		"目录暂时拒绝已有物品时，整理和调整规则都应安全退出")
	_expect(custom.get_slots() == before and custom.get_stack_limit(&"wood") == 4, "拒绝后原物品和配置仍在")
	custom.free()

	var tagged := TaggedInventory.new(1)
	var item := {"item_id": &"tool", "count": 1, "tag": "original"}
	_expect(not tagged.can_fit(item) and not tagged.insert(item), "独有数据不能用可合并的上限")
	_expect(not tagged.restore([item]) and not tagged.set_stack(0, item), "载入或覆写格子也遵循数据边界")
	tagged.max_stack_size = 1
	_expect(tagged.insert(item) and not tagged.insert(item), "独有物品每格一个")
	tagged.max_stack_size = 4
	_expect(tagged.max_stack_size == 1 and tagged.restore(tagged.snapshot()), "上限变更不能破坏独有数据的合法性")
	_expect(not tagged.try_add_item(&"tool") and tagged.add_items({&"tool": 2}).is_empty(),
		"即使后来上调上限，普通物品仍不得合入有独立数据的格子")
	_expect(tagged.peek(0) == item and tagged.get_count(&"tool") == 1, "失败时数据与数量都保留")

func _test_inventory_limit_changes() -> void:
	var one := UFrameInventoryData.new(1)
	one.max_stack_size = 10
	_expect(one.try_add_item(&"wood", 8), "初始规则允许一格放 8 件")
	var original := one.peek(0)
	one.max_stack_size = 5
	one.stack_limits = {&"wood": 5}
	_expect(one.max_stack_size == 10 and one.stack_limits.is_empty() and is_same(one.peek(0), original),
		"属性赋值容量不足时保留原规则及原格子")
	_expect(not one.set_stack_limit(&"wood", 5) and one.restore(one.snapshot()), "拒绝改规则后仍能恢复自己的快照")

	var two := UFrameInventoryData.new(2)
	two.max_stack_size = 5
	_expect(not two.can_fit({"item_id": &"wood", "count": 7}) and two.try_add_item(&"wood", 7),
		"完整堆必须符合单格格式，按数量交付可以跨格")
	var old := two.snapshot()
	var changed: Array[int] = []
	_expect(two.set_max_stack_size(4, changed) and changed == [0, 1], "降低默认上限后重排并报告变化下标")
	_expect(two.peek(0).count == 4 and two.peek(1).count == 3 and old[0].count == 5, "重排不改旧快照")
	_expect(not two.set_stack_limits({&"wood": 3}, changed) and changed.is_empty(), "替换规则失败不遗留变化下标")
	_expect(two.set_stack_limit(&"wood", 7) and two.peek(0).count == 7 and two.peek(1).is_empty(),
		"提高单项上限后可以合堆")
	var fork := two.fork() as UFrameInventoryData
	fork.stack_limits = {}
	_expect(fork.peek(0).count == 4 and two.peek(0).count == 7 and two.get_total_count() == 7, "分支独立调整规则")
	_expect(not two.set_stack_limits({&"wood": 8, &"stone": INF}) and two.get_stack_limit(&"wood") == 7,
		"规则表包含无效值时整批拒绝")
	_expect(not two.set_stack_limits({&"wood": 3.8}), "上限必须是整数，不能静默截断")
	_expect(two.set_stack_limits({"wood": "8", "stone": 2.0}) and two.get_stack_limit(&"wood") == 8,
		"保留旧配置中的整数文本和 JSON 数字")

	var node := UFrameInventory.new()
	node.slot_count = 2
	var config := {"wood": 10}
	node.stack_limits = config
	config.wood = 1
	_expect(node.stack_limits.is_read_only() and node.get_stack_limit(&"wood") == 10, "外部字典无法绕过容量检查")
	_expect(node.try_add_item(&"wood", 8), "旧的字符串键配置能继续使用")
	var events: Array[int] = []
	node.slot_changed.connect(func(i: int) -> void: events.append(i))
	node.inventory_changed.connect(func() -> void: events.append(-1))
	_expect(not node.set_stack_limit(&"wood", 3) and events.is_empty(), "拒绝时不发信号")
	node.stack_limits = {&"wood": 5}
	_expect(events == [0, 1, -1] and node.get_slot(1).count == 3, "整体替换后按格通知，再发一次整体通知")
	node.move_stack(0, 1, 1)
	events.clear()
	node.stack_limits = {&"wood": 5, &"stone": 1}
	_expect(events.is_empty() and node.get_slot(0).count == 4, "整体替换不重排仍然合法的手动布局")
	_expect(node.set_stack_limit(&"wood", 5) and events == [0, 1, -1] and node.get_slot(0).count == 5,
		"再次设置已有物品的单项上限仍会整理手动拆开的堆")
	events.clear()
	_expect(node.set_stack_limit(&"wood", 5) and events.is_empty(), "已整理的格子无需重复通知")
	var scene := PackedScene.new()
	_expect(scene.pack(node) == OK, "背包仍能保存为场景")
	var restored := scene.instantiate() as UFrameInventory
	_expect(restored.slot_count == 2 and restored.get_stack_limit(&"wood") == 5, "场景实例保留检查器规则")
	restored.free()
	node.free()

func _test_inventory_input() -> void:
	var bag := UFrameInventory.new()
	bag.slot_count = 2
	_expect(bag.set_slots([{"item_id": "wood", "count": 2.0}, null, {}]), "兼容字符串 ID、整数 JSON 数字和空格")
	var before := bag.get_slots()
	var events := [0]
	bag.inventory_changed.connect(func() -> void: events[0] += 1)
	for count in [-1, 0]:
		var empty := {"item_id": &"wood", "count": count}
		_expect(bag.place_stack(0, empty).is_empty() and not bag.set_slots([empty]), "无物品可放时没有余量，存档仍须为正数")
	for invalid: Dictionary in [{"item_id": 9, "count": 1}, {"item_id": "x", "count": 1, "tag": 7},
			{"id": "x", "count": 1}, {"item_id": "x", "count": 1.5}, {"item_id": "x", "count": true}]:
		_expect(not bag.set_slots([{}, invalid]), "拒绝异常存档，不丢弃字段或截断数量")
		_expect(bag.place_stack(1, invalid) == invalid, "不能放下时把整份物品交还调用方")
	_expect(not bag.set_slots([{}, {}, "bad"]) and bag.get_slots() == before and events[0] == 0, "越界脏数据不能覆盖原格子")
	_expect(bag.place_stack(0, {"item_id": "wood", "count": "3"}).is_empty() and bag.get_total_count() == 5,
		"兼容旧的整数文本")
	var key := func(_id: StringName) -> String:
		bag.add_item(&"stone")
		return ""
	_expect(not bag.sort_and_merge(key) and bag.get_slot(1).get("item_id") == &"stone" and bag.get_count(&"stone") == 1,
		"分类回调改变物品种类时停止本次排序，不能用旧物品列表覆盖新格子")
	bag.free()

func _test_inventory_totals() -> void:
	const MAXIMUM := 9223372036854775807
	var bag := UFrameInventoryData.new(3)
	bag.max_stack_size = MAXIMUM
	_expect(bag.try_add_item(&"a", MAXIMUM - 1) and not bag.try_add_item(&"b", 2), "跨种类也不能溢出总数")
	_expect(bag.add_item(&"a", 2) == 1 and bag.add_items({&"b": 1}).is_empty(), "部分与批量加入只使用可表示的容量")
	var one := {"item_id": &"a", "count": 1}
	_expect(not bag.can_fit(one) and not bag.insert(one) and not bag.set_stack(1, one), "单格写入遵循相同上限")
	_expect(not bag.restore([bag.peek(0), one, {}]) and bag.get_total_count() == MAXIMUM, "恢复拒绝溢出，保留原数据")
	var other := bag.fork() as UFrameInventoryData
	_expect(other.consume_item(&"a", 1) and other.insert(one) and other.get_total_count() == MAXIMUM, "分支扣除数量后可以补入")
	other.clear()
	_expect(other.get_total_count() == 0 and bag.get_total_count() == MAXIMUM, "清空分支不影响原背包")

func _test_inventory_batch() -> void:
	var batch := UFrameInventory.new()
	var individual := UFrameInventory.new()
	for inventory: UFrameInventory in [batch, individual]:
		inventory.slot_count = 4
		inventory.max_stack_size = 4
		inventory.set_slots([{"item_id": &"a", "count": 3}, {}, {"item_id": &"b", "count": 2}, {}])
	var changed: Array[int] = []
	var commits := [0]
	batch.slot_changed.connect(func(index: int) -> void: changed.append(index))
	batch.inventory_changed.connect(func() -> void: commits[0] += 1)
	var requested: Dictionary[StringName, int] = {&"a": 3, &"b": 5, &"c": 3, &"": 2, &"d": -1}
	var actual := batch.add_items(requested)
	var expected: Dictionary[StringName, int] = {}
	for id: StringName in requested:
		var added := individual.add_item(id, requested[id])
		if added > 0:
			expected[id] = added
	_expect(actual == expected and batch.get_slots() == individual.get_slots(), "批量加入按请求顺序复用堆叠，并与逐项结果相同")
	var unique: Dictionary = {}
	for index in changed:
		unique[index] = true
	_expect(unique.size() == changed.size() and commits[0] == 1, "批量操作每格通知一次、整体通知一次")
	batch.sort_and_merge()
	changed.clear()
	commits[0] = 0
	batch.sort_and_merge()
	_expect(changed.is_empty() and commits[0] == 0, "已经整理好的背包不重复发送变化通知")
	batch.add_items({&"": 1, &"a": 0})
	_expect(commits[0] == 0, "无效批量请求不产生通知")
	# 多轮不同堆叠和容量验证，覆盖空背包、满背包、不同物品请求顺序。
	var rng := RandomNumberGenerator.new()
	rng.seed = 915
	for iteration in 64:
		batch.clear()
		individual.clear()
		var limit := rng.randi_range(1, 16)
		batch.max_stack_size = limit
		individual.max_stack_size = limit
		requested.clear()
		for id: StringName in [&"a", &"b", &"c"]:
			var initial := rng.randi_range(0, 6)
			batch.add_item(id, initial)
			individual.add_item(id, initial)
			requested[id] = rng.randi_range(0, 20)
		batch.add_items(requested)
		for id: StringName in requested:
			individual.add_item(id, requested[id])
		_expect(batch.get_slots() == individual.get_slots(), "批量与逐项加入的容量边界一致：%d" % iteration)
	batch.free()
	individual.free()

func _test_health_notifications() -> void:
	var health := UFrameHealth.new()
	add_child(health)
	var changes: Array = []
	health.hp_changed.connect(func(old: int, value: int) -> void: changes.append([old, value]))
	health.set_max_hp(200, true)
	health.set_max_hp(200, true)
	_expect(changes == [[100, 200]], "补满只在 HP 真正变化时通知")
	var stats := UFrameStats.new()
	stats.base_stats = {"max_hp": 50.0}
	health.set_stat_component(stats)
	_expect(health.hp == 50 and changes.back() == [200, 50], "切换属性依赖时限制 HP 并通知")
	health.set_stat_component(null, true)
	_expect(health.hp == 200 and changes.back() == [50, 200], "移除属性依赖时的补满同样通知")
	health.invincible_duration = 1.0
	health.hp_changed.connect(func(_a: int, _b: int) -> void: health.take_damage(99), CONNECT_ONE_SHOT)
	health.take_damage(5)
	_expect(health.hp == 195 and health.is_invincible(), "伤害信号内的第二击也受无敌保护")
	_expect(health.heal(9223372036854775807) == 5 and health.hp == 200, "超大治疗只恢复实际缺口")
	health.invincible_duration = 0.0
	health.reset()
	var deaths := [0]
	health.died.connect(func(_source: Node) -> void: deaths[0] += 1)
	health.damaged.connect(func(_amount: int, _source: Node) -> void: health.take_damage(200), CONNECT_ONE_SHOT)
	health.take_damage(5)
	_expect(health.is_dead() and deaths[0] == 1, "没有无敌时连锁伤害只由致命一击通知死亡")
	var hitbox := UFrameHitbox2D.new()
	hitbox.hit_once_per_activation = false
	hitbox.mark_hit(health, 1)
	_expect((hitbox.get("_hit_targets") as Dictionary).is_empty(), "不限次攻击不保存无用命中记录")
	hitbox.free()
	health.free()
	stats.free()

func _test_input_lifecycle() -> void:
	var service := UFrameInput.new()
	service.buffer_action("jump", 0.05)
	add_child(service)
	_expect(service.is_processing(), "入树前的输入缓冲继续计时")
	service._process(0.06)
	_expect(not service.is_action_buffered("jump") and not service.is_processing(), "最后一个缓冲过期后停止处理")
	service.buffer_action("jump")
	service.consume_buffer("jump")
	_expect(not service.is_processing(), "消耗最后一项时立即停止处理")
	service.buffer_action("jump")
	service.clear_all_buffers()
	_expect(not service.is_processing(), "清空时立即停止处理")
	service.free()

func _test_camera_binding() -> void:
	var camera := Camera2D.new()
	var service := UFrameCamera2D.new()
	add_child(camera)
	add_child(service)
	camera.offset = Vector2(3, 5)
	service.set_camera(camera)
	service.add_trauma(1.0)
	service._process(0.016)
	service.set_camera(camera)
	service.clear_trauma()
	_expect(camera.offset == Vector2(3, 5), "震动中重复绑定不能污染基准变换")
	service.free()
	camera.free()
#endregion

#region 连续帧与异步请求
func _test_loot_batch_consumer() -> void:
	var scene := load("res://examples/loot/loot_demo.tscn") as PackedScene
	var demo := scene.instantiate()
	add_child(demo)
	# 使用独立配置保证本轮有掉落，不修改示例共享 Resource。
	demo.loot_table = demo.loot_table.duplicate()
	demo.loot_table.no_drop_weight = 0.0
	var commits := [0]
	demo.inventory.inventory_changed.connect(func() -> void: commits[0] += 1)
	demo._roll_batch()
	_expect(demo.roll_count == 10 and commits[0] == 1, "十连示例一次提交所有合并掉落")
	demo._on_slot_right_clicked(0, false)
	var held: Dictionary = demo.cursor_stack.duplicate()
	var previous: Array = demo.inventory.get_slots()
	var saved: Array[Dictionary] = [{"item_id": &"missing", "count": 1}]
	_expect(not demo._replace_inventory(saved), "示例不能读入没有资料的物品")
	saved[0] = {"item_id": &"demo:wood", "count": 999}
	_expect(not demo._replace_inventory(saved), "示例也遵守单格上限")
	_expect(previous == demo.inventory.get_slots() and demo.cursor_stack == held, "失败保留原格子和鼠标携带的堆")
	demo.inventory.clear()
	demo.inventory.slot_count = 2
	demo._seed_inventory()
	_expect(demo.cursor_stack == held and demo.roll_count == 10 and demo.result_label.text.contains("无法"),
		"检查器修改容量后重置失败不能清空手持或谎报成功")
	demo.free()

func _test_state_reentry() -> void:
	var entity := Node.new()
	var machine := UFrameStateMachine.new()
	var a := RedirectState.new()
	a.name = "A"
	a.target = &"B"
	var b := RedirectState.new()
	b.name = "B"
	machine.initial_state = &"A"
	machine.add_child(a)
	machine.add_child(b)
	entity.add_child(machine)
	var changes: Array = []
	machine.state_changed.connect(func(previous: StringName, current: StringName) -> void:
		changes.append([previous, current, machine.get_current_state_name()])
	)
	add_child(entity)
	_expect(changes == [[&"", &"A", &"A"]], "同步重入被拒绝，通知与实际状态保持一致")
	machine.change_state(&"B")
	a.deferred = true
	machine.change_state(&"A")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(machine.is_in_state(&"B") and a.exits == 2, "延迟切换正常完成，并保持退出次数正确")
	_expect(not machine.is_processing() and not machine.is_physics_processing(), "纯事件状态延迟切换后不保留空更新")
	for change: Array in changes:
		_expect(change[1] == change[2], "每次通知时当前状态都与通知一致")
	entity.free()

func _test_behavior_processing() -> void:
	var entity := Node.new()
	var manager := UFrameBehaviorManager.new()
	var physics := InheritedBehavior.new()
	var update := UpdateBehavior.new()
	var events := UFrameBehavior.new()
	manager.add_child(physics)
	manager.add_child(update)
	manager.add_child(events)
	entity.add_child(manager)
	add_child(entity)
	_expect(not events.is_processing() and not events.is_physics_processing(), "纯事件行为不请求帧处理")
	_expect(not physics.is_processing() and physics.is_physics_processing(), "保留继承的物理更新")
	_expect(update.is_processing() and not update.is_physics_processing(), "只覆写普通更新时不请求物理帧")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_expect(physics.calls > 0 and update.calls > 0, "两种单独覆写的回调都能执行")
	manager.set_all_enabled(false)
	_expect(not physics.is_physics_processing() and not update.is_processing(), "禁用行为立即停止更新")
	var before := physics.calls
	manager.set_all_enabled(true)
	_expect(not physics.is_processing() and physics.is_physics_processing(), "重新启用只恢复所需帧")
	manager.remove_child(physics)
	_expect(not physics.is_physics_processing(), "离树期间不请求更新")
	manager.add_child(physics)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_expect(not physics.is_processing() and physics.calls > before, "离树再入后调用 super 仍保留物理更新")
	_expect(not events.is_processing() and not events.is_physics_processing(), "重新启用纯事件行为仍无需更新")
	entity.free()

func _test_state_processing() -> void:
	var machine := UFrameStateMachine.new()
	var update := InheritedState.new()
	var physics := PhysicsState.new()
	var events := UFrameState.new()
	update.name = "Update"
	physics.name = "Physics"
	events.name = "Event"
	machine.initial_state = &"Update"
	machine.add_child(update)
	machine.add_child(physics)
	machine.add_child(events)
	add_child(machine)
	_expect(machine.is_processing() and not machine.is_physics_processing(), "初始状态只转发继承的普通帧")
	await get_tree().process_frame
	await get_tree().process_frame
	var before := update.calls
	_expect(before > 0 and physics.calls == 0, "仅当前状态收到更新")
	machine.change_state(&"Physics")
	_expect(not machine.is_processing() and machine.is_physics_processing(), "切换状态同步更换更新类型")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_expect(physics.calls == 1 and machine.is_in_state(&"Event"), "物理帧内切换后不再转发旧状态")
	remove_child(machine)
	add_child(machine)
	_expect(not machine.is_processing() and not machine.is_physics_processing(), "纯事件状态离树再入仍不需要更新")
	_expect(update.calls == before, "非当前状态不能收到更新")
	machine.change_state(&"Update")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(update.calls > before and not machine.is_physics_processing(), "切回调用 super 的状态只恢复普通更新")
	machine.free()

func _test_native_processing() -> void:
	var manager := UFrameBehaviorManager.new()
	var behavior := NativeBehavior.new()
	manager.add_child(behavior)
	add_child(manager)
	var machine := NativeMachine.new()
	var events := UFrameState.new()
	events.name = "Event"
	machine.initial_state = &"Event"
	machine.add_child(events)
	add_child(machine)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_expect(behavior.calls > 0 and not behavior.is_processing(), "派生行为可以直接覆写物理帧")
	_expect(machine.calls > 0 and not machine.is_physics_processing(), "纯事件状态仍保留派生状态机的原生回调")
	manager.free()
	machine.free()

func _test_audio_requests() -> void:
	var service := UFrameAudio.new()
	add_child(service)
	var stream_a := AudioStreamWAV.new()
	stream_a.format = AudioStreamWAV.FORMAT_8_BITS
	stream_a.mix_rate = 8000
	stream_a.data = PackedByteArray([128, 128, 128, 128, 128, 128, 128, 128])
	stream_a.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream_a.loop_end = 8
	var stream_b := stream_a.duplicate() as AudioStreamWAV
	service.play_bgm(stream_a, 0.0)
	service.play_bgm(stream_b, 0.08)
	service.master_volume = 0.5
	service.muted = true
	await get_tree().create_timer(0.18).timeout
	var player := service.get("_bgm_player") as AudioStreamPlayer
	_expect(player.stream == stream_b and player.volume_db <= -79.0, "静音和音量设置不取消淡出阶段的切歌")
	service.muted = false
	_expect(is_equal_approx(player.volume_db, linear_to_db(0.5)), "淡入结束后使用当前用户音量")
	service.stop_bgm(0.05)
	service.bgm_volume = 0.8
	await get_tree().create_timer(0.12).timeout
	_expect(player.stream == null and not player.playing, "调节音量不取消停止音乐请求")
	service.play_bgm(stream_a, 0.05)
	service.play_bgm(stream_b, 0.05)
	service.play_bgm(stream_a, 0.05)
	await get_tree().create_timer(0.15).timeout
	_expect(player.stream == stream_a, "连续播放请求只执行最新切歌")
	var stream_ids: Array[int] = [stream_a.get_instance_id(), stream_b.get_instance_id()]
	stream_a = null
	stream_b = null
	service.free()
	var released := await wait_for_audio_release(get_tree(), stream_ids)
	_expect(released, "释放服务后应释放当前和被替换的音频流")

## 等待测试流真正释放。固定帧率下，场景计时器可能远快于音频线程。 [br][br]
## [param tree] : 让主线程继续处理释放队列 [br]
## [param stream_ids] : 仅传实例 ID，避免测试持有音频流
static func wait_for_audio_release(tree: SceneTree, stream_ids: Array[int]) -> bool:
	var deadline := Time.get_ticks_usec() + 2_000_000
	for id in stream_ids:
		while is_instance_id_valid(id):
			var remaining := deadline - Time.get_ticks_usec()
			if remaining <= 0:
				return false
			# 等到下一次混音再检查，避免无窗口运行时空转数千帧。
			var next_mix := int(AudioServer.get_time_to_next_mix() * 1_000_000)
			OS.delay_usec(clampi(next_mix, 0, remaining))
			await tree.process_frame
	return true
#endregion

#region 结果检查
func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("[UFrameBoundaryTest] %s" % message)
#endregion
