extends RefCounted
## Însoțitorii rivalilor (C6): cel al rivalului pe care îl vizitezi sau cu care lupți apare pe partea lui de tablă (sus: coordonatele
## lui oglindite), cu plimbarea și emoțiile lui. Un om online își trimite destinațiile (`companion_move`) și emoțiile (`emote`);
## boții (locali sau online) primesc din cod o plimbare și reacții simple. Doar cosmetic: nimic de aici nu intră în reguli sau jurnal.

const AvatarView := preload("res://scripts/avatar_view.gd")
const WalkArea := preload("res://scripts/walk_area.gd")

const HOME := Vector2(-8.3, 3.0)       # unde stă un rival la început: pe margine, la vedere (oglindit: pe partea dreaptă, sus)
const BOT_WALK_MIN := 3.0
const BOT_WALK_MAX := 6.5
const TOP_LIMIT := -7.7                # oglindirea pervazului nu iese din zona liberă de decor din spate (WalkArea.FREE)
const BOT_INSET := 0.5                 # boții nu merg chiar pe muchia zonei, ca să rămână în cadru

var main: Node3D
var views := {}          # id → AvatarView
var goals := {}          # id → destinația (în coordonatele rivalului), din mesaje sau din bot
var shown_id := -1
var shown_foe := -1      # A4: însoțitorul de jos, în vizita la lupta a doi rivali
var walks_seen := 0      # câte plimbări ale rivalilor s-au pornit (teste)
var emotes_seen := 0     # câte emoții ale rivalilor s-au jucat (teste)
var _applied := {}       # id → ultima destinație pornită
var _emote_t := {}       # id → t-ul ultimei emoții redate
var _bot_next := {}      # id → secunda următoarei plimbări a botului
var _was_result := false
var collecting := {}     # A6: id → true cât timp însoțitorul își culege globurile (botul nu se mai plimbă la întâmplare)


static func mirror(p: Vector2) -> Vector3:
	return Vector3(-p.x, 0.0, maxf(-p.y, TOP_LIMIT))


func reset() -> void:
	for id in views:
		views[id].queue_free()
	views.clear()
	goals.clear()
	_applied.clear()
	_emote_t.clear()
	_bot_next.clear()
	shown_id = -1
	shown_foe = -1
	collecting.clear()


func is_bot(id: int) -> bool:
	var seat: Dictionary = main.state.seats.get(id, {})
	return not bool(seat.get("human", false))


## Cine se vede acum: rivalul vizitat, sau adversarul din luptă (și din panoul de rezultat), altfel nimeni (-1).
func target() -> int:
	if main.visited_id != 0:
		return main.visited_id
	var opp: Dictionary = main.state.opponent
	if opp != null and int(opp.id) > 0 and (main.state.phase == "combat" or main.result_shown) and main.fighters.size() > 0:
		return int(opp.id)
	return -1


func _view(id: int):
	if views.has(id):
		return views[id]
	var seat: Dictionary = main.state.seats.get(id, {})
	var v: Node3D = AvatarView.new()
	v.preview = true
	v.ground = main.ground_at_feet
	main.add_child(v)
	v.setup(AvatarView.kind_index(int(seat.get("avatar", id))))
	v.visible = false
	v.process_mode = Node.PROCESS_MODE_DISABLED
	views[id] = v
	return v


func _hide(id: int) -> void:
	if views.has(id):
		views[id].visible = false
		views[id].process_mode = Node.PROCESS_MODE_DISABLED


## Destinația venită online sau aleasă de bot.
func set_goal(id: int, p: Vector2) -> void:
	goals[id] = p


func on_emote(id: int, emote_id: String) -> void:
	if id == shown_id and views.has(id):
		views[id].stop()
		if views[id].emote(emote_id):
			emotes_seen += 1


## Rezultatul luptei mele: rivalul din fața mea sărbătorește sau rămâne abătut.
func on_result(winner: String) -> void:
	if shown_id < 0 or not views.has(shown_id):
		return
	if winner == "away":
		views[shown_id].cheer()
	elif winner == "home":
		views[shown_id].lose_pose()


func process(now: float) -> void:
	var id := target()
	if id != shown_id:
		if shown_id >= 0 and shown_id != shown_foe:
			_hide(shown_id)
		shown_id = id
		if id >= 0:
			_show(id, true, now)
	var foe := foe_target()
	if foe != shown_foe:
		if shown_foe >= 0 and shown_foe != shown_id:
			_hide(shown_foe)
		shown_foe = foe
		if foe >= 0:
			_show(foe, false, now)
	if id >= 0:
		_drive(id, true, now)
	if foe >= 0:
		_drive(foe, false, now)


## A4: în vizita la o luptă, adversarul rivalului vizitat (alt rival) stă jos, pe partea ta, cu coordonatele lui neoglindite.
func foe_target() -> int:
	var w = main.watch
	if w == null or w.battle == null or int(w.foe) <= 0 or int(w.foe) == target():
		return -1
	return int(w.foe)


## Poziția pe scenă a unui punct din coordonatele rivalului: sus (oglindit) sau jos, ca însoțitorul tău.
static func place(p: Vector2, mirrored: bool) -> Vector3:
	return mirror(p) if mirrored else Vector3(p.x, 0.0, p.y)


func _show(id: int, mirrored: bool, now: float) -> void:
	var v = _view(id)
	var at: Vector2 = goals.get(id, HOME)
	v.teleport(place(at, mirrored))
	v.face(place(at, mirrored) + Vector3(0, 0, 4.0))   # privește spre jos, spre cameră
	v.process_mode = Node.PROCESS_MODE_INHERIT
	v.visible = true
	_applied[id] = at
	_bot_next[id] = now / 1000.0 + 1.5


func _drive(id: int, mirrored: bool, now: float) -> void:
	var view = views[id]
	if is_bot(id) and not main.result_shown and not collecting.has(id):   # la rezultat botul stă și reacționează; A6: își culege globurile
		_bot(id, now / 1000.0)
	var goal: Vector2 = goals.get(id, HOME)
	if (not _applied.has(id) or _applied[id] != goal) and view.mode != "cheer" and view.mode != "emote":
		_applied[id] = goal
		var area = WalkArea.standard()
		var from := Vector2(-view.position.x, -view.position.z) if mirrored else Vector2(view.position.x, view.position.z)
		var target_pt: Vector2 = area.nearest(goal)
		var via: Array = []
		for q in area.path(from if area.contains(from) else area.nearest(from), target_pt):
			via.append(place(q, mirrored))
		view.walk_to(place(target_pt, mirrored), via)
		walks_seen += 1
	# emoția unui om, primită online
	var e = main.rival_emotes.get(id)
	if e != null and int(e.t) != int(_emote_t.get(id, -1)):
		_emote_t[id] = int(e.t)
		if Time.get_ticks_msec() - int(e.t) < 3000:
			view.stop()
			if view.emote(String(e.id)):
				emotes_seen += 1


## Un loc oarecare de pe platformă (cu tabla), pentru plimbarea unui bot.
static func bot_spot(u: float, v: float) -> Vector2:
	var area = WalkArea.standard()
	var r: Rect2 = area.outer.grow(-BOT_INSET)
	return area.nearest(r.position + Vector2(u, v) * r.size)


## Boții: din când în când merg într-un loc de pe platformă și salută sau dansează.
func _bot(id: int, now_s: float) -> void:
	if now_s < float(_bot_next.get(id, 0.0)):
		return
	_bot_next[id] = now_s + randf_range(BOT_WALK_MIN, BOT_WALK_MAX)
	goals[id] = bot_spot(randf(), randf())
	if randf() < 0.3:
		var v = views.get(id)
		if v != null and v.emote(["greet", "dance", "jump"][randi() % 3]):
			emotes_seen += 1
