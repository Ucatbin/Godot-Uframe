extends CenterContainer

## 打开 health_demo.tscn 查看按钮、信号和 UFrameHealth 的组合。
## 生命值只由 Health 修改，界面在首次显示和收到变化信号时更新。

#region 场景引用
## 在 Inspector 调整此节点的 Max Hp 后重新运行。
@onready var health: UFrameHealth = $Health
@onready var _life: ProgressBar = %Life
#endregion

#region 首次显示与信号
func _ready() -> void:
	health.hp_changed.connect(_on_health_hp_changed)
	health.max_hp_changed.connect(_show_health)
	_show_health()

func _on_health_hp_changed(_old_value: int, _new_value: int) -> void:
	_show_health()

func _show_health() -> void:
	var value := health.hp
	var maximum := health.get_effective_max_hp()
	_life.max_value = maximum
	_life.value = value
	%Amount.text = "%d / %d" % [value, maximum]
	%Hit.disabled = health.is_dead()
	%Heal.disabled = value == maximum
#endregion

#region 按钮与返回
func _on_hit_pressed() -> void:
	health.take_damage(25)

func _on_heal_pressed() -> void:
	health.heal(10)

func _on_reset_pressed() -> void:
	health.reset()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_on_back_pressed()

func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://examples/example_browser.tscn")
#endregion
