extends RefCounted

## 每个角色一份的抽选权重配置，落盘在 Mod 私有目录。
##
## 路径：user://mods/more_content_addon/UserItemData.json
## 结构：
## {
##   "schema_version": 1,
##   "characters": {
##     "<PlayerCard.id>": { "boost": ["id", ...], "reduce": ["id", ...] }
##   }
## }
##
## 约束（按需求）：boost 最多 3 条，reduce 最多 7 条；同一 id 不允许同时出现在两侧。
## 不做任何道具 id 的硬编码——列表里存什么由 UI 从运行时道具池写入。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

const MOD_DIR := "user://mods/more_content_addon"
const DATA_PATH := "user://mods/more_content_addon/UserItemData.json"
const SCHEMA_VERSION := 1

const SLOT_BOOST := "boost"
const SLOT_REDUCE := "reduce"

const MAX_BOOST := 3
const MAX_REDUCE := 7

## 读盘缓存：hard_gate 每 0.2s 轮询一次 load_all，裸读会把同一份小 JSON
## 每秒读+解析 5 次。缓存 1s（外部手改文件最多延迟 1s 生效），
## 自身写入（save_all）立即失效，保证写完立即可读。
const CACHE_TTL := 1.0

static var _cache: Dictionary = {}
static var _cache_age: float = 0.0
static var _cache_valid: bool = false


## 让缓存失效（save_all 成功后调用；外部改了文件最多等 CACHE_TTL 秒）。
static func invalidate_cache() -> void:
	_cache_valid = false
	_cache = {}


# ---------------- 读写 ----------------

## 读整份数据；文件缺失 / 损坏 / 版本不符时返回空表，不抛错、不崩。
## 带 1s TTL 缓存：所有返回路径（含空表）都进缓存，轮询路径零磁盘 I/O。
## 返回深拷贝：调用方（如 pick_panel 保存前会改结构）不能污染缓存。
static func load_all() -> Dictionary:
	var now := float(Time.get_ticks_msec()) / 1000.0
	if _cache_valid and now - _cache_age < CACHE_TTL:
		return (_cache.duplicate(true) as Dictionary)
	var data := _load_all_uncached()
	_cache = data
	_cache_age = now
	_cache_valid = true
	return (data.duplicate(true) as Dictionary)


static func _load_all_uncached() -> Dictionary:
	var empty := {"schema_version": SCHEMA_VERSION, "characters": {}}
	if not FileAccess.file_exists(DATA_PATH):
		return empty
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_warning("[more_content_addon] 无法打开配置：%s" % DATA_PATH)
		return empty
	var text := f.get_as_text()
	f.close()
	if text.strip_edges() == "":
		return empty

	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("[more_content_addon] 配置不是合法 JSON，已忽略：%s" % DATA_PATH)
		return empty

	var data: Dictionary = parsed
	# 版本不符时保留用户数据但按当前结构读，避免升级后整份配置丢失。
	if int(data.get("schema_version", 0)) != SCHEMA_VERSION:
		push_warning("[more_content_addon] 配置版本 %s 与当前 %s 不一致，按当前结构读取。"
			% [data.get("schema_version", "?"), SCHEMA_VERSION])
	if not (data.get("characters") is Dictionary):
		data["characters"] = {}
	data["schema_version"] = SCHEMA_VERSION
	return data


## 整份写回。先写临时文件再改名，避免写到一半崩溃留下半截 JSON。
static func save_all(data: Dictionary) -> bool:
	if not DirAccess.dir_exists_absolute(MOD_DIR):
		var mk := DirAccess.make_dir_recursive_absolute(MOD_DIR)
		if mk != OK:
			push_error("[more_content_addon] 无法创建目录 %s（err=%d）" % [MOD_DIR, mk])
			return false

	data["schema_version"] = SCHEMA_VERSION
	var text := JSON.stringify(data, "\t")

	var tmp := DATA_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("[more_content_addon] 无法写入 %s" % tmp)
		return false
	f.store_string(text)
	f.close()

	if FileAccess.file_exists(DATA_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DATA_PATH))
	var err := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(DATA_PATH))
	if err != OK:
		push_error("[more_content_addon] 配置改名失败（err=%d）" % err)
		return false
	# 写完立即失效缓存，保证随后一次 load_all 读到新值
	invalidate_cache()
	return true


# ---------------- 单角色 ----------------

static func get_character(data: Dictionary, char_id: String) -> Dictionary:
	var chars: Dictionary = data.get("characters", {})
	var entry = chars.get(char_id, null)
	if entry is Dictionary:
		return _sanitize(entry)
	return {SLOT_BOOST: [], SLOT_REDUCE: []}


static func set_character(data: Dictionary, char_id: String, entry: Dictionary) -> void:
	if char_id == "":
		return
	if not (data.get("characters") is Dictionary):
		data["characters"] = {}
	data["characters"][char_id] = _sanitize(entry)


## 某个槽位的 id 列表（副本，外部改动不会污染原数据）。
static func get_slot(entry: Dictionary, slot: String) -> Array[String]:
	var out: Array[String] = []
	var raw = entry.get(slot, [])
	if raw is Array:
		for v in raw:
			var s := str(v)
			if s != "" and not out.has(s):
				out.append(s)
	return out


## 把某道具放进指定槽位；会自动从另一侧移除（互斥），并按上限截断。
## 返回 true 表示数据有变化。
static func assign(entry: Dictionary, slot: String, item_id: String) -> bool:
	if item_id == "":
		return false
	var other := SLOT_REDUCE if slot == SLOT_BOOST else SLOT_BOOST
	var cur := get_slot(entry, slot)
	var opp := get_slot(entry, other)

	if cur.has(item_id):
		return false
	var cap := MAX_BOOST if slot == SLOT_BOOST else MAX_REDUCE
	if cur.size() >= cap:
		return false

	cur.append(item_id)
	opp.erase(item_id)
	entry[slot] = cur
	entry[other] = opp
	return true


## 从指定槽位移除。
static func unassign(entry: Dictionary, slot: String, item_id: String) -> bool:
	var cur := get_slot(entry, slot)
	if not cur.has(item_id):
		return false
	cur.erase(item_id)
	entry[slot] = cur
	return true


## 触发条件：超出虚线格才触发 —— 提升 >= 2 格，或降低 >= 4 格。
## 阈值全部来自 tuning（TRIGGER_* = FREE_* + 1），这里只做比较，不写死数字。
static func triggers_defect(entry: Dictionary) -> bool:
	return get_slot(entry, SLOT_BOOST).size() >= Tuning.TRIGGER_BOOST_MIN \
		or get_slot(entry, SLOT_REDUCE).size() >= Tuning.TRIGGER_REDUCE_MIN


# ---------------- 内部 ----------------

## 清洗：去重、剥离互斥、截断上限。读盘与写入都过一遍，防止手改 JSON 越界。
static func _sanitize(entry: Dictionary) -> Dictionary:
	var boost := get_slot(entry, SLOT_BOOST)
	var reduce := get_slot(entry, SLOT_REDUCE)

	var clean_boost: Array[String] = []
	for id in boost:
		if clean_boost.size() >= MAX_BOOST:
			break
		if reduce.has(id):
			continue
		clean_boost.append(id)

	var clean_reduce: Array[String] = []
	for id in reduce:
		if clean_reduce.size() >= MAX_REDUCE:
			break
		if clean_boost.has(id):
			continue
		clean_reduce.append(id)

	return {SLOT_BOOST: clean_boost, SLOT_REDUCE: clean_reduce}
