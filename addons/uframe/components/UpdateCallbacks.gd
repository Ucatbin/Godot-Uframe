extends RefCounted

## 只在装配阶段检查脚本。状态与行为共用这个判断，切换和每帧更新都只读取结果。
## [method Script.has_script_method] 只检查本层，继续向上查找中间类的实现，跳过框架的空回调。
## [br][br]
## [param script] : 实例的脚本 [br]
## [param base] : 不参与检查的框架基类 [br]
## [param callback] : 需要转发的回调名 [br]
## [param alternative] : 已有派生类也可能直接实现的引擎回调
static func overrides(script: Script, base: Script, callback: StringName, alternative: StringName = &"") -> bool:
	while script and script != base:
		if script.has_script_method(callback):
			return true
		if not alternative.is_empty() and script.has_script_method(alternative):
			return true
		script = script.get_base_script()
	return false
