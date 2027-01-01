extends RefCounted
## v82：家具座面 / 床面高度（米，相对地面）。数值按 KayKit 模型缩放后估算，⚠ 由用户实机微调
## 纯静态数据 + 换算：sit_lift / lie_lift 返回角色根节点需要的竖直偏移（动画臀高与真实座高之差）。

const SEAT_TOP := {"chair": 0.48, "stool": 0.66, "sofa": 0.44, "bench": 0.46, "bean_bag": 0.30, "pod_seat": 0.50}
const BED_TOP := {"bed": 0.55, "exam_bed": 0.80, "hospital_bed": 0.70}
## Sit_Chair_Idle 动画里臀部离脚底的高度（KayKit 1.8m 角色），⚠ 实机微调
const ANIM_SEAT_H := 0.48
const ANIM_LIE_H := 0.15


static func sit_lift(fk: String) -> float:
	return float(SEAT_TOP.get(fk, ANIM_SEAT_H)) - ANIM_SEAT_H


static func lie_lift(fk: String) -> float:
	return float(BED_TOP.get(fk, 0.55)) - ANIM_LIE_H
