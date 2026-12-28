extends RefCounted

## 用于需要按事件采样、可独立清空的键盘方向输入。每个控制器自己持有一份。
## 不注册全局监听，也不推进时间。直接读取全局即时方向时可使用 [method Input.get_vector]。
class_name UFrameDirectionInput

#region 运行时状态
var _actions: Array[StringName]
var _held: Dictionary[int, StringName] = {}
#endregion

#region 方向采样
## 指定 Input Map 中的四个方向，顺序与 [method Input.get_vector] 相同。 [br][br]
## [param negative_x] : 水平负向 [br]
## [param positive_x] : 水平正向 [br]
## [param negative_y] : 垂直负向 [br]
## [param positive_y] : 垂直正向
func _init(negative_x: StringName, positive_x: StringName, negative_y: StringName, positive_y: StringName) -> void:
	_actions = [negative_x, positive_x, negative_y, positive_y]

## 接收所属视口的按键事件。命中方向键时返回 true，忽略系统重复按键。 [br]
## 同一按键重复绑定时按构造顺序选择第一个方向。 [br][br]
## [param event] : 按下或松开事件
func feed(event: InputEventKey) -> bool:
	if event.echo:
		return false
	var key := event.physical_keycode if event.physical_keycode else event.keycode
	# 按住期间即使改了映射或松开修饰键，原按键也能正确释放。
	if not event.pressed and _held.erase(key):
		return true
	for action in _actions:
		if event.is_action(action):
			if event.pressed:
				_held[key] = action
			return true
	return false

## 返回未归一化的两轴值。相反方向抵消，同向多键只计一次，斜向限速由玩法决定。
func direction() -> Vector2:
	var x := _strength(_actions[1]) - _strength(_actions[0])
	var y := _strength(_actions[3]) - _strength(_actions[2])
	return Vector2(x, y)

## 清空本控制器的按键。返回是否有键仍按住，方便失焦时补发停止操作。
func clear() -> bool:
	var had_keys := not _held.is_empty()
	_held.clear()
	return had_keys

func _strength(action: StringName) -> float:
	return 1.0 if _held.find_key(action) != null else 0.0
#endregion
