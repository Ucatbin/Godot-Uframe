# UFrame 0.4

UFrame 是面向 Godot 4.7 的轻量 2D 游戏基础插件。它只注册一个 `UFrame` Autoload；其余能力是可选服务、局部组件或 Resource。

本 README 随插件目录独立分发，包含安装、配置、组合边界和主要公共用法。

## 第一次用，先让按钮扣掉 25 点生命

如果打开的是 UFrame 示例工程，按 F5，点页头的「入门 · 生命组件」。也可以打开 `res://examples/basics/health_demo.tscn` 按 F6。先点「受伤」，再点「治疗」，数字从 100 变成 75、85。选中 Health，改 Max Hp 后重新运行，看看初始值和进度条上限是否一起变化。

如果只复制了插件，按下方[安装](#安装)操作后，新建一个 Control 场景。在它下面添加三个直接子节点，分别是命名为 Health 的 UFrameHealth、命名为 Hit 的 Button 和命名为 Amount 的 Label。给按钮填上「受伤」，把标签摆到按钮旁。在根节点挂下面的脚本，保存场景并按 F6。

```gdscript
extends Control

@onready var health: UFrameHealth = $Health

func _ready() -> void:
	$Hit.pressed.connect(_on_hit_pressed)
	health.hp_changed.connect(_on_health_hp_changed)
	$Amount.text = str(health.hp)

func _on_hit_pressed() -> void:
	health.take_damage(25)

func _on_health_hp_changed(_old_value: int, new_value: int) -> void:
	$Amount.text = str(new_value)
```

子节点先完成初始化，父节点在 `_ready()` 读取一次当前值。以后只有生命真的改变，标签才需要更新。想练习编辑器连线，可以从 Hit 的「信号」面板连接 `pressed`，同时删掉上面对应的 `connect`，避免重复连接。此例无需可选服务。

| 接下来想做什么 | 从哪里开始 | 哪些工作交给框架 |
|---|---|---|
| 让角色同时移动和闪烁 | 实体下放 BehaviorManager，再添加两个 Behavior | 注入实体，按需启停更新 |
| 站立、跑动、腾空互斥 | 实体下放 StateMachine，设置 Initial State 和同名子状态 | 保证退出、进入、通知的顺序 |
| 展示物品 | 先用 Inventory 的 `add_item` 和 `slot_changed` | 统一处理数量、容量与批量通知 |
| 复用同一场景 | 多次实例化同一 PackedScene。跨场景按 ID 查模板时使用 Registry | 保存模板，不持有某一局的实体状态 |
| 限制大量临时实例 | 确认有创建开销或容量要求后再用 Pool | 预热、复用与容量控制。实例负责清理自己的状态 |

## 设计边界

| 区域 | 负责 | 明确不负责 |
|---|---|---|
| `core/` | 游戏运行时入口、低频跨系统事件、内容注册 | EditorPlugin、实体战斗与 UI |
| `services/` | 跨场景且确实需要全局唯一的能力 | 玩家局部状态 |
| `components/` | 可挂载到实体的局部规则 | 项目专属画面与物品定义 |
| `resources/` | 可序列化的静态配置与存档数据 | 场景树生命周期 |

框架不再提供 Godot 已有等价 API 的 `MathUtil`、`ColorUtil`、`NodeUtil`、`TimeUtil` 或自制 Easing；直接使用引擎原生函数更短、更快，也更容易查文档。

所有公开全局类都使用 `UFrame*` 前缀，降低插件与宿主项目、其他插件发生全局类名冲突的概率。

## 场景优先的组件组合

UFrame 的推荐用法不是在 `_ready()` 中把实体拼出来，而是让场景树直接表达架构：

```text
Player (CharacterBody2D)       # Entity：可复用玩家场景
├── HealthComponent           # Component：UFrameHealth
├── TeamComponent             # Component：UFrameTeam
├── HurtboxComponent          # Component：UFrameHurtbox2D
│   └── CollisionShape2D
├── BehaviorManager           # 并行行为容器：UFrameBehaviorManager
│   ├── Movement              # UFrameBehavior 子类
│   └── DamageFeedback
└── StateMachine              # 互斥状态容器：UFrameStateMachine
	├── Idle                  # UFrameState 子类
	├── Run
	└── Air
```

- 稳定存在且需要 Inspector 配置的实体、组件、行为、状态、碰撞体和对象池写入 `.tscn`；
- 物品、掉落表等静态数据写入 `.tres`；
- 子弹、敌人、粒子、伤害数字和洗牌后的重复 Card View 等数量、身份或生命周期由运行时决定的对象，通过 PackedScene 或对象池生成；
- Autoload 只保留真正跨场景且全局唯一的服务，不充当所有实体的容器。

这种方式是向 ECS 思维过渡的“节点组件组合”：规则被拆成可独立挂载的组件，实体由组合产生，而不是依靠庞大的继承树。它刻意不冒充数据导向的完整 ECS，因此不需要额外的 World、Archetype 或查询框架，也保持了 Godot 初学者熟悉的场景工作流。

## 安装

只需把整个插件目录复制到：

```text
res://addons/uframe/
```

然后在 **项目设置 → 插件** 中启用 UFrame，不需要手动创建节点、Autoload 或项目设置，也不需要重启编辑器。首次启用会自动：

1. 注册唯一的 `UFrame` Autoload；
2. 在 **项目设置 → UFrame** 中补齐模块开关和日志设置；
3. 保留宿主项目已经存在的全部 UFrame 设置，不用默认值覆盖开发者选择。

编辑器关闭、重启或插件脚本重载不会撤销这些配置。只有开发者在插件面板中明确禁用 UFrame 时，插件才移除仍指向自身运行时脚本的 `UFrame` Autoload；模块设置会保留，方便之后重新启用。

若宿主已经拥有其他路径的同名 `UFrame` Autoload，插件会给出警告，并且在启用、禁用和重启过程中都不会覆盖或删除它。卸载文件前应先在插件面板中禁用 UFrame。

## 可选模块

在 **项目设置 → UFrame → Modules** 中开关模块，重新运行后生效：

| 设置 | 默认 | 入口 | 单一职责 |
|---|---:|---|---|
| registry | 开 | `UFrame.registry` | ID → 内容映射 |
| save | 开 | `UFrame.save` | Resource 存档与中断恢复 |
| audio | 开 | `UFrame.audio` | BGM 与非空间音效播放器复用 |
| scene | 开 | `UFrame.scenes` | 主场景和叠加场景生命周期 |
| transition | 开 | `UFrame.transitions` | 全屏淡入淡出；加载委托给 SceneService |
| input | 关 | `UFrame.input` | 短时输入缓冲与本服务查询层锁定 |
| camera | 关 | `UFrame.camera` | Camera2D trauma 震动合成 |

表中是插件首次补充设置时的默认值。Transition 的场景切换功能依赖 Scene 模块，单独的遮罩淡入淡出不依赖场景加载。

禁用模块时对应字段为 `null`：

```gdscript
if UFrame.camera:
	UFrame.camera.add_trauma(0.2)
```

### 按 ID 复用场景模板

只用一个固定场景时直接用 `preload`。多个入口需要按同一 ID 取模板时，开启 Registry，把下面的脚本挂在父节点，在检查器中选一个面板场景。

```gdscript
extends Node

@export_file("*.tscn") var panel_path: String

func _ready() -> void:
	var panel := UFrame.registry.get_or_load_scene(&"ui", &"bag", panel_path)
	if panel:
		add_child(panel.instantiate())
```

首次按路径载入，之后按分类和 ID 复用。不同父节点各自拥有面板实例。移除注册后才会重新按路径查找。已有值类型不符、找不到资源或模板不可实例化时返回 `null`，保留原有注册。

### 场景切换与过渡

需要等待新场景真正就绪时，使用带确认的方法；它有有限等待和错误返回，不会无限卡住：

```gdscript
var error := await UFrame.scenes.change_scene_confirmed("res://levels/level_01.tscn")
if error != OK:
	push_error("场景切换失败：%d" % error)
```

需要黑幕淡入淡出时直接使用过渡服务。即使加载失败，遮罩也会恢复透明：

```gdscript
var succeeded := await UFrame.transitions.change_scene("res://levels/level_01.tscn")
```

只想提交切换、不等待结果时，才使用同步的 `UFrame.scenes.change_scene()`。

场景就绪由 Godot 原生 `SceneTree.scene_changed` 确认；较新请求覆盖旧请求时，旧请求返回 `ERR_SKIP`。`current_scene_path` 直接反映当前主场景，包括使用原生 API 切换的场景；替换间隙可能为空。

存档读取失败时 `UFrame.save.load()` 返回 `null`。调用方决定创建哪个新游戏数据类型，例如 `var data := UFrame.save.load("slot_1") as MySaveData`，然后在 `data == null` 时创建 `MySaveData.new()`。

## 高频局部组件

### 方向输入

一般移动直接用 Godot 的 `Input.get_vector()`。需要按视口收键、在固定逻辑步集中消费、失焦或菜单打开时清空本地状态，可用 [UFrameDirectionInput](components/DirectionInput.gd)。它是每个控制器单独持有的 RefCounted，无需打开全局 Input 服务。

```gdscript
extends Node

var keys := UFrameDirectionInput.new(&"ui_left", &"ui_right", &"ui_up", &"ui_down")

func _input(event: InputEvent) -> void:
	if event is InputEventKey and keys.feed(event):
		var direction := keys.direction()
		print(direction)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		keys.clear()
```

这段代码挂到 Node 上即可用方向键观察结果。按键映射取自「项目设置 → 输入映射」。相反方向抵消，同方向多键只记一次，斜向返回原始两轴分量。若控制器已向外发送持续移动，失焦时还要通知接收方停止。该组件只处理键盘，模拟摇杆仍可使用原生输入。

### 生命与碰撞

```text
Player (CharacterBody2D)
├── HealthComponent       # 脚本类 UFrameHealth
└── HurtboxComponent      # 脚本类 UFrameHurtbox2D
	└── CollisionShape2D
```

`UFrameHealth.take_damage()` 返回实际扣除量。无敌状态在伤害通知前生效，连锁伤害只由致命一击通知死亡。界面用 `hp_changed` 更新当前生命，用 `max_hp_changed` 跟随上限调整，`get_effective_max_hp()` 会考虑已绑定的属性组件。

`UFrameHurtbox2D` 只有在伤害真正生效后才确认命中。高频反馈可以监听本地信号。

```gdscript
$Bullet.hit_confirmed.connect(_spawn_hit_effect)
$HealthComponent.damaged.connect(_on_damaged)
```

双方都挂有 `UFrameTeam` 时，Hurtbox 默认会过滤友军；任一方没有 Team 时仍保持独立可用。池化实体重新取出时可调用 `UFrameHealth.reset()`，它会补满生命并清除旧无敌计时。

命中后的实体生命周期由实体脚本处理：监听 `hit_confirmed` 后调用 `queue_free()`、归还对象池或继续穿透。Hitbox 不再提供 `destroy_on_hit`；关闭单次命中限制时也不会保存命中集合。设置最大生命并补满、切换 Health 的 Stats 依赖时，实际 HP 变化会发送 `hp_changed`。

### 对象池

```gdscript
var bullet := $BulletPool.acquire()
if bullet:
	bullet.launch(global_position, direction, self)

$BulletPool.release(bullet)
```

`UFramePool` 会拒绝重复归还和外部对象，并清理被外部释放的实例。归还时只将场景根节点设为 `PROCESS_MODE_DISABLED` 并隐藏；使用 Godot 默认配置时，后代碰撞对象会通过 `DISABLE_MODE_REMOVE` 自动退出物理模拟，取出时自动恢复，不需要改写碰撞层、遮罩或 Area 配置。创建、取出、归还钩子与对应信号都是同步生命周期事务；事务结束前不能再次修改同一个 Pool，需要继续 `acquire()`、`release()` 或 `clear()` 时应使用 `call_deferred()`。

池化场景的根节点和后代应保留默认的 `Process Mode = Inherit`，`CollisionObject2D/3D` 应保留默认的 `Disable Mode = Remove`。含有画面内容时，场景根节点应为 `CanvasItem`（例如 `Node2D`、`Control`）或 `Node3D`，这样根节点隐藏会自然作用于可视后代。需要停止音频、计时器、粒子或重置游戏数据时，实现 `_on_pool_acquire()` 与 `_on_pool_release()`。

容量在 Inspector 中直接配置：

- `Initial Size`：场景启动时预热多少个实例；
- `Maximum Size = 0`：不限制总实例数，也就是关闭上限；
- `Maximum Size > 0`：限制池拥有的总实例数；满载且没有空闲实例时，自动完整停用最早活跃实例并发出 release 信号，随后立即复用同一 Node。

“最早”指当前仍在使用的实例中，最近一次成功 `acquire()` 最早者；复用后会成为最新。有限容量意味着活跃生命周期允许被提前结束；不能中断的任务对象应使用 `Maximum Size = 0`。带有延迟归还操作的对象必须在 release 钩子中取消旧请求，避免旧回调影响复用后的新生命周期。

### 唯一背包模型

**先动手**　完整 UFrame 示例工程按 F5 选「入门 · 两格背包」，或打开 `res://examples/basics/inventory_demo.tscn` 按 F6。依次点「交付 7 件」「交付 4 件」「拾取 4 件」，总量应为 7、7、10，整体通知次数依次为 1、1、2。点「重置」，把 Inventory 的 Max Stack Size 改成 6 再运行，试着先猜结果。

在场景里添加一个 `UFrameInventory` 节点，命名为 Inventory。把下面的脚本挂到它的父节点，运行这个场景。

```gdscript
extends Node

@onready var bag: UFrameInventory = $Inventory

func _ready() -> void:
	bag.slot_count = 2
	bag.max_stack_size = 5
	var delivered := bag.try_add_item(&"wood", 7)
	var accepted := bag.try_add_item(&"wood", 4)
	var picked_up := bag.add_item(&"wood", 4)
	print(delivered, " ", accepted, " ", picked_up, " ", bag.get_count(&"wood"))
```

预期输出 `true false 3 10`。两格共能放 10 件，第一笔 7 件全部加入，第二笔 4 件放不下，最后一次拾取只收到剩下能装的 3 件。

| 场景 | 入口 | 返回值 |
|---|---|---|
| 地面拾取，剩余的物品留在原处 | `add_item(id, count)` | 实际装入的数量 |
| 交付或购买，必须全部装下 | `try_add_item(id, count)` | 成功为 true，失败时格子和总数不变，不发信号 |

两种方式都能跨格，优先填同类堆。组件在整笔写完后发出每个变化格的 `slot_changed` 和一次 `inventory_changed`。若还要同时扣钱或移除世界对象，调用方负责这些游戏规则。

#### 调整上限时会发生什么

节点与无节点模型共用堆叠规则。在上面自己搭建的场景里，保留 `@onready` 那一行，将 `_ready()` 换成以下内容。

```gdscript
func _ready() -> void:
	bag.slot_count = 1
	bag.max_stack_size = 10
	bag.try_add_item(&"wood", 8)
	print(bag.set_stack_limit(&"wood", 5))  # false，原上限和 8 件木材都保留
	bag.slot_count = 2
	print(bag.set_stack_limit(&"wood", 5))  # true，两格分别装 5 件和 3 件
	print(bag.get_slots())
```

| 我想修改 | 使用方式 |
|---|---|
| 默认上限 | 选中节点改 Max Stack Size，或写 `bag.max_stack_size = 5` |
| 单个物品 | 用 `bag.set_stack_limit(&"wood", 5)` 并检查返回值 |
| 全部单项规则 | 写 `bag.stack_limits = {&"wood": 5, &"sword": 1}`，空字典会清除单项规则 |

读到的 `stack_limits` 是只读字典。已有脚本若逐项改写 `bag.stack_limits[id]`，请改用 `set_stack_limit(id, limit)`。一次改多项时先用 `duplicate()` 取得副本，编辑后整体赋回。整体替换会保留合法的格子布局。规则放不下现有物品时会整笔拒绝。

需要自定义堆叠上限和移动格子时，可以继续使用组件的格子接口。

```gdscript
var inventory := UFrameInventory.new()
inventory.slot_count = 64
inventory.set_stack_limit(&"material", 64)
inventory.set_stack_limit(&"potion", 16)
inventory.set_stack_limit(&"sword", 1)

inventory.add_item(&"potion", 20)
inventory.move_stack(0, 8)
inventory.split_half(8, 9)
inventory.sort_and_merge()
```

集中掉落或装载大量物品使用批量入口，只扫描一次背包建立本次操作所需的索引：

```gdscript
var requested: Dictionary[StringName, int] = {&"potion": 20, &"sword": 2}
var added := inventory.add_items(requested)
# 容量不足时允许部分加入，调用方使用 added 判断剩余掉落。
```

批量请求按字典顺序分配空格；每个变化格子只通知一次，整体只通知一次。整理也只通知实际变化的格子，已经整理好时不发送变化信号。

修改规则后，界面可监听 `stack_limits_changed` 更新格子上限。物品没有移动时不会多发 `slot_changed` 或 `inventory_changed`。整理时每种物品只调用一次分类函数，同类按 ID 排列。分类函数只应读取物品资料，若它改变了物品种类，本次整理会取消。

节点的 `set_slots()` 和 `place_stack()` 共用普通物品格式 `{"item_id": &"wood", "count": 3}`。兼容字符串 ID、整数文本和整数值的 JSON 数字。读档可用空字典或 null 表示空格。小数数量、未知字段和超出容量的非空格会使整次恢复失败，旧背包保持原样。放回失败时要保留 `place_stack()` 返回的剩余堆。带附加字段的物品使用能校验这些字段的数据模型。

所有格子的合计数量须能用 Godot 的有符号 64 位整数表示。达到上限时，部分加入返回可接收的数量，整笔加入和恢复会拒绝超出的请求。

宿主项目可以另外创建静态物品 Resource 和格子 View；它们只负责内容定义与显示，不保存背包内容或移动规则，因此不会形成第二套 Inventory。

### 状态机与行为

只写需要的回调。只实现 `on_physics_update` 时不分发普通帧，只响应事件时两类帧都可以省略。装配时由 [UpdateCallbacks](components/UpdateCallbacks.gd) 检查继承链，支持继承的实现和 `super`。切换状态时按新状态启停，运行中替换脚本需重新装配。组件直接覆写的原生帧回调仍会保留。

- `UFrameStateMachine` + `UFrameState`：唯一节点式状态机；直接挂在实体下，状态作为它的子节点。状态机先收集全部状态，再注入状态机与实体并调用一次 `on_setup()`，适合缓存强类型引用或校验长期依赖；`on_enter()` 仍在每次进入状态时执行。状态机自动转发普通帧与物理帧更新，每个状态只需覆写需要的回调。使用 `connect_state_changed()` 连接状态回调，无论连接发生在初始化前后都会同步到初始状态。
- `UFrameBehaviorManager` + `UFrameBehavior`：Manager 直接挂在实体下，Behavior 只放在 Manager 下，节点名就是查询 ID。Manager 不进入逐帧循环，只负责整理层级、注入实体引用和统一启停；行为只需覆写需要的回调，禁用后停止两种帧更新。

```gdscript
var movement := $BehaviorManager.get_behavior(&"Movement")
$BehaviorManager.set_behavior_enabled(&"Movement", false)
```

状态切换回调（`on_enter`、`on_exit`、`state_changed`）内不允许同步再次切换，需要继续转换时使用 `state_machine.change_state.call_deferred(&"next_state")`。Behavior 直接设置 `enabled`，不再提供同义的 `set_enabled()`。
- `UFrameStats` + `UFrameStatModifier`：按属性缓存计算结果；运行期加入限时修改器后按需进入帧循环。单项变化使用 `add_modifier()` / `remove_modifier()`；初始化装备、读档或同帧到期等集中变化使用 `add_modifiers()` / `remove_modifiers()`，每个受影响属性只排序、重算并发送一次 `stat_changed`。同一个 Modifier Resource 实例不能重复加入，需要独立层数时应为每层创建或复制独立实例。修正生效期间视为不可变；需要修改字段时先移除、修改，再重新加入。生命周期或 `stat_changed` 监听器若要继续增删同一个 Stats，应使用 `call_deferred()`。

```gdscript
var modifiers: Array[UFrameStatModifier] = [weapon_modifier, buff_modifier]
var added_count := $Stats.add_modifiers(modifiers)
```

`base_stats` 仍可在 Inspector 配置。运行时读取返回只读快照：单项修改使用 `$Stats.set_base_stat("speed", 200.0)`；整体替换使用 `$Stats.base_stats = {...}`。组件复制输入字典，避免外部引用绕过缓存失效。基础值与修正的同步通知期间，后续修改都需要 `call_deferred()`。未配置属性的默认值仅用于本次查询，不进入共享缓存。

移除修正由 Stats 从基础值重新计算，已删除无法可靠支持全部运算的 `StatModifier.revert()`。

## 数据 Resource

- `UFrameResourceData`：物品、武器等静态数据的可选基类。
- `UFrameLootEntry` + `UFrameLootTable`：加权掉落、空掉落和保底。
- `UFrameRunData`：存档基类；正式项目应创建自己的强类型子类。

`UFrameLootTable` 是纯配置，不在共享 Resource 内保存保底计数。调用者显式传回 `miss_count`：

```gdscript
var result := loot_table.roll(miss_count)
miss_count = result.miss_count
if result.count > 0:
	inventory.add_item(result.content_id, result.count)
```

这样多个敌人、玩家或掉落来源可以共享一张表，却各自拥有独立保底进度。

## 性能约束

[InventoryData](components/InventoryData.gd) 统一持有格子与总数，[InventoryPacking](components/InventoryPacking.gd) 负责选格与整理。组件提供检查器与提交后的信号。批量加入优先用 `add_items`，本批只扫描一次，普通使用者无需维护索引。

无场景树的服务端可直接用 `var bag := UFrameInventoryData.new(27)`。两种按数量加入的方法与节点一致。模型的 `set_max_stack_size()`、`set_stack_limit()` 和 `set_stack_limits()` 都返回是否接受新规则。

- **数量与物品堆**　两个空格每格最多 5 件时，`can_fit({"item_id": &"wood", "count": 7})` 返回 false，因为 `insert(stack)` 的输入必须是一份合法的单格数据。按数量交付 7 件直接调用 `try_add_item(&"wood", 7)`，它能跨格放下，无需先调用 `can_fit()`。
- **读取与交易**　只读一个格子用 `peek(index)`，需要编辑副本用 `get_stack(index)`。用 `snapshot()` 发布完整只读视图，用 `fork()` 试做跨对象交易。`take(index, count)` 要求数量足够，场景组件的 `take_from_slot()` 仍按可用量取出。
- **特殊物品**　已有物品目录时可在子类覆写上限和单格校验。带附加数据的物品须禁止堆叠，并在校验里拒绝循环或过深的嵌套，之后用 `insert(stack)` 原样整堆交付。自定义 ID 字段或含附加数据的背包只接受不破坏当前布局的规则，避免按总量重建时丢失内容。

- 无敌计时、输入缓冲和相机震动只在激活期间进入帧循环；运行期加入限时属性后才启用 Stats 计时，批量修正按属性合并排序、重算和变化通知。
- 高频战斗使用局部 signal；`UFrame.events` 只用于关卡完成等低频跨系统消息。
- 对象池的计数查询为 O(1)，普通空闲复用和正常满载溢出都不扫描全池；满载时直接回收最早活跃实例，只有内部容量账本出现矛盾时才执行完整修复扫描。
- 对象池不会自动猜测业务状态，实例自行实现池生命周期钩子；`Maximum Size = 0` 关闭容量回收，正数触顶时使用固定的最早实例回收规则。
- Registry 只保存调用方注册的非空值，不扫描场景树；目录扫描只在显式调用时执行。
- UI、图标、粒子和玩法逻辑全部留在宿主项目中，插件运行时不会加载它们。

## 安装验证

启用后可在任意场景脚本中进行最小检查：

```gdscript
func _ready() -> void:
	assert(UFrame.events != null)
	assert(UFrame.is_module_enabled("registry") == (UFrame.registry != null))
```

同时确认 **项目设置 → 自动加载** 中只有一个 `UFrame`，并在 **项目设置 → UFrame** 中按当前项目需要关闭不使用的模块。宿主项目若提供自动化测试，应把实际启用组合、场景切换、存档和池化生命周期纳入自己的回归入口。
