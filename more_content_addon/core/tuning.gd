extends RefCounted

## 全部可调数值集中在这里，避免散落在逻辑里写死。
## 需求若有改动（例如稀有度三档系数），只改这个文件。

# ---- 概率权重 ----
## 概率提升：权重 ×7.5
const BOOST_MULT := 7.5
## 弱化态：拿到提升池装备后，3 回合内提升降到 ×2.5
const BOOST_WEAK_MULT := 2.5
## 弱化持续回合数（含获取当回合）
const BOOST_WEAK_ROUNDS := 3
## 从第几回合开始生效（1 = 首回合不生效）
const BOOST_START_ROUND := 2
## 概率降低：权重 ÷7.5（用户 2026-11-29 更正：不是 ÷7）
const REDUCE_DIV := 7.5

# ---- 辅助功能：ENEMY MOD 需求 +1 ----
## 虚线格（免费格）数量。只用这些格子不触发 +1。
const FREE_BOOST_SLOTS := 1
const FREE_REDUCE_SLOTS := 3
## 超过虚线格才触发：提升 >= 2 格，或降低 >= 4 格。
const TRIGGER_BOOST_MIN := FREE_BOOST_SLOTS + 1
const TRIGGER_REDUCE_MIN := FREE_REDUCE_SLOTS + 1
## 触发后给浩劫「ENEMY MOD 需求数量」加几。
## 为什么加需求而不是减计数：本体计数只加不减，减会显示负数；加需求是纯数据改动。
const REQUIREMENT_ADD := 1

# ---- 后勤缺陷：按稀有度降权 ----
## key = AbilityUpgrade.rare，value = 权重乘数。
## 已定稿（Q3）：蓝色(0) 不变 → 不在表里；橙(1) ×0.7；红(2) ×0.6。
const DEFECT_RARITY_MULT := {
	1: 0.7,
	2: 0.6,
}

# ---- 后勤缺陷：商店升级花费 ----
## 特殊武器（PS 卡）升到 2/3/4 级的额外金币：key = 当前档位 t_num。
const DEFECT_PS_COST_ADD := {
	0: 50,
	1: 200,
	2: 500,
}
## 装备卡升级花费乘数。
const DEFECT_EQUIP_COST_MULT := 1.10

# ---- 后勤缺陷的 GameMode id ----
## 与 defs/game_modes/ 下的资源 game_mode_id 必须一致。
const DEFECT_ID := "more_content_addon_logistics_defect"

# ---- 修饰器在权重管理器里的注册名 ----
## 用固定名字注册，重复注册会覆盖而不是叠加。
const MODIFIER_KEY := "more_content_addon_weights"

# ==================== 第二批：刷新道具 ====================

## 游戏机抵扣券（蓝）：最多 4 件，每件 -7.5% 刷新花费。
## 30% 上限达不到 50% 的保底，所以保底只作为极端配置的保护，不再写进文案。
const COUPON_ID := "more_content_addon_gaming_coupon"
const COUPON_MAX := 4
const COUPON_DISCOUNT := 0.075
const COUPON_MIN_RATIO := 0.5

## 工程部造的加压咖啡机（红，独特）：每次刷新 20% 抽到咖啡。
const COFFEE_MACHINE_ID := "more_content_addon_pressurized_coffee_machine"
const COFFEE_CHANCE := 0.20
## 咖啡：下个回合造成伤害 +20%，一回合最多叠 5 次。
const COFFEE_DAMAGE_BONUS := 0.20
const COFFEE_MAX_STACKS := 5

# ==================== 第二批：支援增强 ====================

## Kei：EX 范围 ×(1+0.015x)，继承子弹伤害 +0.015x，x = min(支援等级, 30)。
const KEI_RANGE_PER_LV := 0.015
const KEI_DAMAGE_PER_LV := 0.015
const KEI_LV_CAP := 30
## Kei 子弹自带穿透。
const KEI_PENETRATE_BONUS := 2
## Kei EX 结束结算：按支援等级取比例，伤害上限为目标的 30% 生命上限。
const KEI_EXECUTE_RATIOS := {
	10: 0.30,
	20: 0.45,
	30: 0.60,
}
const KEI_EXECUTE_CAP_RATIO := 0.30
const KEI_SCENE := "kei"
const KEI_EASTER_EGG_CHARS := ["aris", "aris_armed"]
const KEI_EASTER_EGG_ITEMS := ["little_kei", "robotic_vacuum_cleaner"]

## 绫音：EX 额外继承玩家子弹伤害的 0.025x，x = min(支援等级, 30)，向上取整。
const AYANE_INHERIT_PER_LV := 0.025
const AYANE_LV_CAP := 30
const AYANE_SCENE := "ayane"
## 绫音：每回合开始送 EX 充能 max(100, 5x)，x = min(支援等级, 20)。
const AYANE_ENERGY_BASE := 100
const AYANE_ENERGY_PER_LV := 5
const AYANE_ENERGY_LV_CAP := 20

## 绫音（削弱）：拾取医疗包不再立即补一个，改为计数；每 8 秒计数器 -1 并投放 1 个。
const AYANE_MEDKIT_INTERVAL := 8.0
const SERINA_SCENE := "serina"
## 芹奈：支援等级 10/20/30 → 开局装备卡起始档位 T1/T2/T3。
const SERINA_EQUIP_LEVELS := {
	10: 1,
	20: 2,
	30: 3,
}
## 芹奈专用医疗包：满血时给的金币固定为 10（治疗量不变）。
const SERINA_MEDKIT_COIN := 10
## 装备卡每升一级的 cost_mult 增量（镜像 ui/ability_shop_item_card.gd:172 的 +0.3）。
## 起始档位被抬高时必须同步抬高它，否则价格会停留在 T0→T1。
const EQUIP_COST_STEP := 0.3

# ==================== 第二批：ENEMY MOD ====================

const MOD_MUSCLE_ID := "more_content_addon_muscle_weakness"
## 进化已合并原「智慧」：高级兵种比例上升 + 狙击手开火更快。
const MOD_EVOLUTION_ID := "more_content_addon_evolution"

## 肌无力：跳跃 CD 3 秒 + 0.1 秒输入延迟；临战爱丽丝飞行耗能 ×1.3。
const MUSCLE_JUMP_CD := 3.0
const MUSCLE_JUMP_DELAY := 0.1
const MUSCLE_ENERGY_MULT := 1.3

## 进化：各类型在「本关总生成量」中的占比变化。
## 正数 = 占比上升，负数 = 占比下降；总量保持不变（按权重重新分配整数数量）。
const EVOLUTION_SHARE_PCT := {
	"droid_helmet_smg": 0.20,
	"enhanced_sweeper": 0.20,
	"lighttank_helmet": 0.15,
	"menacing_automaton": 0.15,
	"mystic_sweeper": 0.15,
	"red_sweeper": 0.15,
	"tester_automaton_shield": 0.15,
	"soldier_redhelmet_sr": 0.10,
	"soldier_helmet_ar": -0.25,
	"soldier_helmet_sg": -0.10,
	"sweeper": -0.30,
	"tester_automaton": -0.20,
	"tester_automaton_rl": -0.20,
	"modded_sweeper": -0.15,
	"mp_automaton": -0.05,
}

## 高级兵种（占比上升的那批，不含 BOSS）：会提前一回合露面。
const EVOLUTION_EARLY_TYPES := [
	"droid_helmet_smg",
	"enhanced_sweeper",
	"lighttank_helmet",
	"menacing_automaton",
	"mystic_sweeper",
	"red_sweeper",
	"tester_automaton_shield",
	"soldier_redhelmet_sr",
]

## 提前露面：只刷两波，分别在 20s / 40s 附近，各随机波动 ±10s。
const EARLY_WAVE_TIMES := [20.0, 40.0]
const EARLY_WAVE_JITTER := 10.0

## 智慧（已并入进化）：狙击手开火间隔 40 → 20 tick。
const WISDOM_SNIPER_SCENE := "soldier_redhelmet_sr.tscn"
const WISDOM_SNIPER_SHOOT_CD := 20

## 失明：玩家只能看到身边一圈，其余全黑。
## 半径单位是**世界像素**。本体 enemy_nav_field.gd:141 写明「一格宽通道约 32px」，
## 所以 1 格按 32px 折算；5 格 = 160px。
const MOD_BLINDNESS_ID := "more_content_addon_blindness"
const BLIND_RADIUS_PX := 160.0
## 边缘羽化宽度（像素）。0 = 硬边。
const BLIND_FEATHER_PX := 10.0
