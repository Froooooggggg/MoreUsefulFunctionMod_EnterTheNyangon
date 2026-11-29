extends Node

## 两个 ENEMY MOD 的运行时实现（全部零改本体）：
##
##   1) 肌无力：跳跃 CD 3s + 0.1s 输入延迟；临战爱丽丝飞行耗能 ×1.3
##   2) 进化：重分配各兵种占比（总量不变）+ 高级兵种提前一回合露面 + 狙击手开火更快
##      （原「智慧」已并入进化）
##
## 依据：
##   · 跳跃：script/player.gd:330 置 is_jump_request、:530 jump_cd_timer.start()、
##           :375 在 CD > 0.1 时清空请求；JumpCDTimer 场景未设 wait_time（默认 1s）
##   · 飞行：scenes/player/aris_armed/aris_armed.gd:10 energy_drain_rate
##   · 生成数量：script/enemies_spawn.gd:12 enemy_spawn_num（整数数组）、
##           :139 `floor(enemy_spawn_num[i] + 时间加成) * round_mult`
##   · 生成器命名：scenes/enemies/enemies_spawn/enemies_spawn_lv_<N>[_helmet].tscn
##   · 生成动画：script/spawn_anim.gd:72 enemy_spawn_anim(card)，调用方需先
##           PoolManager.try_claim_spawn(id)（enemies_spawn.gd:146）
##   · 狙击手：scenes/enemies/automaton.gd:35 shoot_cd_time、:40 shoot_cd、:142 每次开火后重置

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")
const SPAWN_DIR := "res://scenes/enemies/enemies_spawn"
const SPAWN_ANIM := "res://script/spawn_anim.tscn"

## 0.1s 延迟期间压住跳跃请求
var _jump_delay_active: bool = false
var _jump_cd_player: Node = null
var _energy_player: Node = null
var _polled: float = 0.0

## 兵种 → 最早出现的关卡序号 / 该关的每波数量
var _first_lv: Dictionary = {}
var _wave_count: Dictionary = {}
var _scan_done: bool = false

## 当前回合的生成器（用于沿用 hp/damage 倍率）
var _spawner: Node = null
var _round: int = 0


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	ExtensionHooks.on_enemy_spawned = Callable(self, "_on_enemy_spawned")
	GameEvents.round_start.connect(_on_round_start)


func _process(delta: float) -> void:
	_polled += delta
	if _polled < 0.5:
		return
	_polled = 0.0
	var player := _player()
	if player != null:
		_apply_muscle_to_player(player)
	if _muscle_enabled():
		_handle_jump_delay(player)


func _on_round_start() -> void:
	_round = int(PlayerData.now_round)
	if _evolution_enabled():
		_schedule_early_waves()


# ---------------- 肌无力 ----------------

func _apply_muscle_to_player(player: Node) -> void:
	if not _muscle_enabled():
		return
	if _jump_cd_player != player:
		_jump_cd_player = player
		var timer = player.get("jump_cd_timer")
		if timer != null:
			timer.wait_time = Tuning.MUSCLE_JUMP_CD
	if _energy_player != player and player.get("energy_drain_rate") != null:
		_energy_player = player
		player.set("energy_drain_rate", float(player.get("energy_drain_rate")) * Tuning.MUSCLE_ENERGY_MULT)


## 0.1 秒输入延迟：把玩家刚置起的跳跃请求收走，延迟后再放回去。
## 本体在 jump_cd_timer.time_left > 0.1 时会自行清空请求，所以不需要额外判断 CD。
func _handle_jump_delay(player) -> void:
	if player == null or not is_instance_valid(player):
		return
	if _jump_delay_active:
		return
	if player.get("is_jump_request") != true:
		return
	player.set("is_jump_request", false)
	_jump_delay_active = true
	_release_jump_delay.call_deferred(player)


func _release_jump_delay(player) -> void:
	await get_tree().create_timer(Tuning.MUSCLE_JUMP_DELAY).timeout
	_jump_delay_active = false
	if player != null and is_instance_valid(player) and _muscle_enabled():
		player.set("is_jump_request", true)


# ---------------- 进化：数量重分配 ----------------

func _on_node_added(node: Node) -> void:
	if node == null or not node.has_method("enemy_spawn"):
		return
	if not _evolution_enabled():
		return
	_apply_evolution.call_deferred(node)


func _apply_evolution(node: Node) -> void:
	if node == null or not is_instance_valid(node) or node.has_meta("_mca_evolution_applied"):
		return
	node.set_meta("_mca_evolution_applied", true)
	_spawner = node
	var cards = node.get("enemy")
	var nums = node.get("enemy_spawn_num")
	if not (cards is Array) or not (nums is Array):
		return
	var counts: Array[int] = []
	var ids: Array[String] = []
	for i in cards.size():
		var card = cards[i]
		ids.append(str(card.get("id")) if card != null else "")
		counts.append(int(nums[i]) if i < nums.size() else 0)
	var redistributed := _redistribute(ids, counts)
	if redistributed == counts:
		return
	node.set("enemy_spawn_num", redistributed)
	print("[more_content_addon] 进化：数量重分配 %s -> %s（总量 %d）"
		% [str(counts), str(redistributed), _sum(counts)])


## 按占比权重把「本关总数」重新分配到各兵种，总和严格不变。
## 规则：
##   · 权重 = 原数量 ×(1+占比变化)
##   · 原本存在的兵种至少保留 1 个（避免某一类直接被抹掉）
##   · 先按最大余数分配，多退少补到原总数
func _redistribute(ids: Array[String], counts: Array[int]) -> Array[int]:
	var total := 0
	var weights: Array[float] = []
	var sum_w := 0.0
	for i in counts.size():
		var n: int = counts[i]
		total += n
		var pct := float(Tuning.EVOLUTION_SHARE_PCT.get(ids[i], 0.0))
		var w: float = maxf(0.0, float(n) * (1.0 + pct))
		weights.append(w)
		sum_w += w
	var out: Array[int] = counts.duplicate()
	if total <= 0 or sum_w <= 0.0:
		return counts

	var alloc: Array[int] = []
	var remainders: Array = []
	var allocated := 0
	for i in weights.size():
		var exact: float = weights[i] / sum_w * float(total)
		var base_n: int = int(floor(exact))
		alloc.append(base_n)
		remainders.append({"i": i, "r": exact - float(base_n)})
		allocated += base_n

	# 原有兵种保底 1（被保底的类型不再参与余数补位，避免「本该下降的类型反而变多」）
	var clamped: Dictionary = {}
	for i in counts.size():
		if counts[i] > 0 and alloc[i] <= 0:
			alloc[i] = 1
			clamped[i] = true
			allocated += 1

	# 超出总数：从分配最多的类型里扣（不会扣到 0）
	while allocated > total:
		var idx := -1
		var best := 0
		for i in alloc.size():
			if alloc[i] > best:
				best = alloc[i]
				idx = i
		if idx < 0:
			break
		alloc[idx] -= 1
		allocated -= 1

	# 不足：按余数从大到小补（跳过被保底的）
	var pool: Array = []
	for item in remainders:
		if not clamped.has(int(item["i"])):
			pool.append(item)
	pool.sort_custom(func(a, b) -> bool: return float(a["r"]) > float(b["r"]))
	var k := 0
	while allocated < total and pool.size() > 0:
		var target := int(pool[k % pool.size()]["i"])
		alloc[target] += 1
		allocated += 1
		k += 1
		if k > 4096:
			break
	return alloc


# ---------------- 进化：高级兵种提前一回合 ----------------

## 扫描全部生成器，记下每个兵种最早在第几关出现、以及它那一关的每波数量。
func _ensure_scan() -> void:
	if _scan_done:
		return
	_scan_done = true
	var files := DirAccess.get_files_at(SPAWN_DIR)
	for f in files:
		var file_name := str(f)
		if not file_name.begins_with("enemies_spawn_lv_") or not file_name.ends_with(".tscn"):
			continue
		var lv := _level_from_name(file_name)
		if lv <= 0:
			continue
		var res = load(SPAWN_DIR + "/" + file_name)
		if res == null:
			continue
		# 属性在场景根节点上，PackedScene 本身取不到，必须实例化后读。
		var inst = res.instantiate()
		if inst == null:
			continue
		var cards = inst.get("enemy")
		var nums = inst.get("enemy_spawn_num")
		if not (cards is Array) or not (nums is Array):
			inst.free()
			continue
		for i in cards.size():
			var card = cards[i]
			if card == null:
				continue
			var id := str(card.get("id"))
			if id == "":
				continue
			if not _first_lv.has(id) or lv < int(_first_lv[id]):
				_first_lv[id] = lv
				_wave_count[id] = int(nums[i]) if i < nums.size() else 1
		inst.free()
	print("[more_content_addon] 进化：已扫描 %d 个文件，兵种 %d 类" % [files.size(), _first_lv.size()])


func _level_from_name(file_name: String) -> int:
	var rest := file_name.substr("enemies_spawn_lv_".length())
	var digits := ""
	for i in rest.length():
		var ch := rest.substr(i, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
		else:
			break
	return int(digits) if digits != "" else 0


## 只在「下一关才首次出现」的高级兵种上触发；每波数量沿用它的常规每波数量。
func _schedule_early_waves() -> void:
	_ensure_scan()
	var due: Array[String] = []
	for id in Tuning.EVOLUTION_EARLY_TYPES:
		if not _first_lv.has(id):
			continue
		if int(_first_lv[id]) != _round + 1:
			continue
		due.append(str(id))
	if due.is_empty():
		return
	for id in due:
		var count: int = maxi(1, int(_wave_count.get(id, 1)))
		for base_time in Tuning.EARLY_WAVE_TIMES:
			var delay: float = float(base_time) + randf_range(-Tuning.EARLY_WAVE_JITTER, Tuning.EARLY_WAVE_JITTER)
			_spawn_wave(id, count, delay)
	print("[more_content_addon] 进化：提前露面 %s（第 %d 关）" % [str(due), _round])


func _spawn_wave(id: String, count: int, delay: float) -> void:
	await get_tree().create_timer(maxf(0.5, delay)).timeout
	if not _evolution_enabled():
		return
	for i in count:
		_spawn_one(id)


func _spawn_one(id: String) -> void:
	var card = _enemy_card(id)
	if card == null:
		return
	if not PoolManager.try_claim_spawn(id):
		return
	var pos := _pick_spawn_position()
	if not pos.is_finite():
		PoolManager.release_spawn_claim(id)
		return
	var root := get_tree().get_first_node_in_group("EnemiesRoot")
	if root == null:
		PoolManager.release_spawn_claim(id)
		return
	var anim = PoolManager.get_pool("spawn_anim")
	if anim == null or anim.get("is_idle") == 0:
		var scene: PackedScene = load(SPAWN_ANIM)
		if scene == null:
			PoolManager.release_spawn_claim(id)
			return
		anim = scene.instantiate()
		root.add_child(anim)
	anim.position = pos
	anim.hp_mult = _spawner_mult("hp_mult")
	anim.damage_mult = _spawner_mult("damage_mult")
	anim.active_state()
	anim.enemy_spawn_anim(card)


func _spawner_mult(prop: String) -> float:
	if _spawner == null or not is_instance_valid(_spawner):
		return 1.0
	var v = _spawner.get(prop)
	return float(v) if v != null else 1.0


func _enemy_card(id: String):
	for card in ModAPI.get_content("enemies"):
		if card != null and str(card.get("id")) == id:
			return card
	var path := "res://resources/enemy/%s.tres" % id
	if ResourceLoader.exists(path):
		return load(path)
	return null


## 复用本体那套「地面格 + 非 solid + body-safe」的选点思路（见 pick_item_manager._random_medkit_position）。
func _pick_spawn_position() -> Vector2:
	var map := get_tree().get_first_node_in_group("Map")
	if map == null or not map.has_method("get_used_cells"):
		return Vector2.INF
	var cells: Array = map.get_used_cells(0)
	if cells.is_empty():
		return Vector2.INF
	var nav_ready := EnemyNavField.ensure_topology()
	for attempt in 16:
		var cell = cells[randi_range(0, cells.size() - 1)]
		if not (cell is Vector2i):
			continue
		var candidate: Vector2 = map.to_global(map.map_to_local(cell))
		if nav_ready and EnemyNavField.is_solid(candidate):
			continue
		if nav_ready and not EnemyNavField.is_body_safe(candidate, 1):
			continue
		return candidate
	return Vector2.INF


# ---------------- 智慧（并入进化） ----------------

func _on_enemy_spawned(body, scene_path: String) -> void:
	if not _evolution_enabled():
		return
	if body == null or not is_instance_valid(body):
		return
	if not scene_path.ends_with(Tuning.WISDOM_SNIPER_SCENE):
		return
	# shoot_cd 在 _ready 里已按旧值固定，必须一起写，否则第一枪仍是旧间隔
	body.set("shoot_cd_time", Tuning.WISDOM_SNIPER_SHOOT_CD)
	body.set("shoot_cd", Tuning.WISDOM_SNIPER_SHOOT_CD)


# ---------------- 工具 ----------------

func _sum(arr: Array[int]) -> int:
	var s := 0
	for v in arr:
		s += v
	return s


func _player() -> Node:
	return get_tree().get_first_node_in_group("Player")


func _has_mode(id: String) -> bool:
	var modes = PlayerData.get("game_mode")
	return modes is Array and modes.has(id)


func _muscle_enabled() -> bool:
	return _has_mode(Tuning.MOD_MUSCLE_ID)


func _evolution_enabled() -> bool:
	return _has_mode(Tuning.MOD_EVOLUTION_ID)
