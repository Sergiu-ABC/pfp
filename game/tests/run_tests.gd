extends SceneTree
## Teste de reguli (economie, magazin, bancă, stoc comun). Rulare:
##   godot --headless --path game --script res://tests/run_tests.gd      (sau: npm run test:game)
## Fiecare metodă `test_*` e un test; cod de ieșire 0 = toate trecute. Etaloanele JS au runnerul lor (run_etalons.gd).

const Logic := preload("res://scripts/game_logic.gd")
const Loc := preload("res://scripts/loc.gd")
const BattleSummary := preload("res://scripts/battle_summary.gd")
const BoardGeometry := preload("res://scripts/board_geometry.gd")

var checks := 0
var failures: Array = []
var current := ""


func _initialize() -> void:
	await process_frame   # arborele rulează: scena principală poate fi instanțiată (test de redare)
	Logic.load_data()
	var names: Array = []
	var only := ""   # --only=<subșir>: doar testele care conțin subșirul (rulări rapide în timpul lucrului)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	for m in get_method_list():
		if str(m.name).begins_with("test_") and (only == "" or str(m.name).contains(only)):
			names.append(str(m.name))
	names.sort()
	for n in names:
		current = n
		var before := failures.size()
		if Logic.v1_active:
			Logic.reload_data()   # un test v1 căzut la mijloc nu lasă profilul v1 încărcat pentru testele clasice de după
		call(n)
		print("%s %s" % ["ok  " if failures.size() == before else "FAIL", n])
	print("teste: %d, verificări: %d" % [names.size(), checks])
	if failures.is_empty():
		print("OK: toate testele au trecut.")
	else:
		print("EȘEC: %d verificări căzute" % failures.size())
		for f in failures.slice(0, 40):
			print("  " + f)
	quit(0 if failures.is_empty() else 1)


# ───────────────────────── ajutoare ─────────────────────────

func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures.append("[%s] %s" % [current, msg])


func eq(got, want, msg: String) -> void:
	checks += 1
	if got != want:
		failures.append("[%s] %s: obținut %s, așteptat %s" % [current, msg, str(got), str(want)])


func balanced(state: Dictionary, msg: String) -> void:
	checks += 1
	if not Logic.stock_balanced(state):
		failures.append("[%s] invariant stoc încălcat (%s): %s" % [current, msg, JSON.stringify(Logic.stock_report(state))])


## Stare goală: jucătorul și boții fără unități și fără oferte, jucătorul fără obiecte. Stocul se recalculează.
func blank(seed_value := 1) -> Dictionary:
	var s := Logic.create(seed_value)
	s.board.fill(null)
	s.bench.fill(null)
	s.bag = []
	for id in s.seats:
		s.seats[id].board.fill(null)
		s.seats[id].bench.fill(null)
		s.seats[id].shop.fill(null)
	Logic.recount_stock(s)
	return s


func put(s: Dictionary, zone: String, slot: int, line: String, rank := 0, item = null) -> Dictionary:
	var unit := {"id": str(s.nextId), "line": line, "rank": rank, "item": item}
	s.nextId += 1
	s[zone][slot] = unit
	Logic.recount_stock(s)
	return unit


func set_shop(s: Dictionary, offers: Array) -> void:
	Logic.release_offers(s)
	for i in offers.size():
		s.shop[i] = offers[i]
		if offers[i] != null:
			s.pool[offers[i]] -= 1


## Partidă cu magazinul de start al etalonului (Coralici, Coralici, Mușchiel, Strigăfulg, Jărăluș). De la pasul 11
## jucătorul își trage magazinul de start din stoc, ca boții; testele care fixează primele cumpărări îl repun.
func etalon_start(seed_value := 1) -> Dictionary:
	var s := Logic.create(seed_value)
	set_shop(s, Logic.rules.start.shop)
	return s


func count_units(s: Dictionary) -> int:
	return Logic.owned(s).size()


func offers_of(s: Dictionary) -> int:
	var n := 0
	for o in s.shop:
		if o != null:
			n += 1
	return n


## O rundă completă: luptă + rezultat + avansare. Întoarce false dacă partida s-a încheiat.
func play_round(s: Dictionary) -> bool:
	if Logic.market_due(s):
		Logic.market_run(s)   # v1 (A5): Târgul de deschidere și cele de la 3-1…, cu alegeri automate
	if Logic.pact_due(s):
		Logic.pact_open(s)
		Logic.pact_step(s)
	if Logic.deployed(s).is_empty():
		var any: Dictionary = {}
		for i in s.bench.size():
			if s.bench[i] != null:
				any = s.bench[i]
				break
		if any.is_empty():
			return false
		Logic.move(s, any.id, "board", 3)
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	if s.phase == "complete":
		return false
	Logic.advance(s)
	return true


# ───────────────────────── economie ─────────────────────────

func test_start_state() -> void:
	var s := Logic.create(1)
	eq(s.gold, 8, "aur de start")
	eq(s.level, 3, "nivel de start")
	eq(s.xp, 0, "XP de start")
	eq(offers_of(s), 5, "oferte la start")
	balanced(s, "start")
	for seed_value in [2, 3, 99, 12345]:
		balanced(Logic.create(seed_value), "semință %d" % seed_value)


func test_shop_odds_per_level() -> void:
	# Șansele din date: fiecare nivel însumează 100, iar frecvența ofertelor trase le urmează (±4 puncte, 2000 oferte/nivel).
	for level in range(3, 10):
		var weights: Array = Logic.rules.shopOdds[str(level)]
		var sum := 0
		for w in weights:
			sum += w
		eq(sum, 100, "șansele nivelului %d însumează 100" % level)
		var s := blank(level * 7)
		s.level = level
		var tiers := [0, 0, 0]
		var total := 0
		for _i in 400:
			Logic.refill_shop(s)
			for line in s.shop:
				if line != null:
					tiers[Logic.species[line].cost - 1] += 1
					total += 1
		check(total >= 1900, "nivel %d: aproape toate ofertele sunt umplute (%d)" % [level, total])
		for t in 3:
			var freq: float = 100.0 * tiers[t] / maxf(1.0, total)
			check(absf(freq - weights[t]) <= 4.0, "nivel %d, cost %d: %.1f%% vs %d%%" % [level, t + 1, freq, weights[t]])
		balanced(s, "după eșantionare, nivel %d" % level)
	var s3 := blank(5)
	for _i in 100:
		Logic.refill_shop(s3)
		for line in s3.shop:
			check(line == null or Logic.species[line].cost != 3, "nivel 3 nu oferă cost 3")


func test_reroll() -> void:
	var s := Logic.create(1)
	var r := Logic.reroll(s)
	check(r.ok, "reroll reușit")
	eq(s.gold, 8 - Logic.rules.rerollCost, "reroll costă rerollCost")
	eq(Logic.rules.rerollCost, 2, "reroll costă 2 aur în date")
	eq(offers_of(s), 5, "cinci oferte noi")
	balanced(s, "după reroll")
	s.gold = 1
	var shop_before: Array = s.shop.duplicate()
	r = Logic.reroll(s)
	check(not r.ok, "reroll fără aur refuzat")
	eq(s.gold, 1, "aurul neatins")
	eq(s.shop, shop_before, "ofertele neschimbate")


func test_buy_xp() -> void:
	var s := Logic.create(1)
	var r := Logic.buy_xp(s)
	check(r.ok, "XP cumpărat")
	eq(s.gold, 4, "4 aur pentru XP")
	eq(s.xp, 4, "4 XP")
	eq(s.level, 3, "încă nivel 3")
	r = Logic.buy_xp(s)
	check(r.ok, "al doilea XP")
	eq(s.level, 4, "4+4=8 ≥ 6 → nivel 4")
	eq(s.xp, 2, "restul XP-ului")
	s.gold = 3
	r = Logic.buy_xp(s)
	check(not r.ok, "aur insuficient pentru XP")
	eq(s.gold, 3, "aurul neatins")
	s.gold = 50
	s.level = Logic.rules.maximumLevel
	r = Logic.buy_xp(s)
	check(not r.ok, "nivel maxim: XP refuzat")
	eq(s.gold, 50, "fără taxă la nivel maxim")


func test_passive_xp_and_level_up() -> void:
	var s := Logic.create(1)
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	Logic.advance(s)
	eq(s.xp, Logic.rules.xpPerRound, "XP pasiv după rundă")
	s.xp = 5
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	Logic.advance(s)
	eq(s.level, 4, "5+2=7 ≥ 6: nivel 4 din XP pasiv")
	eq(s.xp, 1, "restul")


func test_unit_cap_follows_level() -> void:
	var s := blank()
	for i in 4:
		put(s, "bench", i, ["spinoc", "bursucel", "zbarnel", "starcel"][i])
	for i in 3:
		check(Logic.move(s, s.bench[i].id, "board", i).ok, "pe tablă %d/3" % (i + 1))
	var r := Logic.move(s, s.bench[3].id, "board", 5)
	check(not r.ok, "tablă plină la nivel 3")
	eq(Logic.deployed(s).size(), 3, "încă 3 pe tablă")
	s.level = 4
	check(Logic.move(s, s.bench[3].id, "board", 5).ok, "nivel 4 permite a patra unitate")
	balanced(s, "mutări")


func test_move_and_swap_at_limit() -> void:
	var s := blank()
	put(s, "board", 0, "coralici")
	put(s, "board", 1, "jaralus")
	put(s, "board", 2, "musciel")
	put(s, "bench", 0, "spinoc")
	put(s, "bench", 1, "bursucel")
	var spinoc: Dictionary = s.bench[0]
	var bulb: Dictionary = s.board[2]
	check(not Logic.move(s, spinoc.id, "board", 9).ok, "bancă → tablă goală refuzat la plafon")
	check(Logic.move(s, spinoc.id, "board", 2).ok, "schimb bancă ↔ tablă ocupată permis la plafon")
	eq(s.board[2].id, spinoc.id, "Spinoc pe tablă")
	eq(s.bench[0].id, bulb.id, "Mușchiel pe bancă")
	eq(Logic.deployed(s).size(), 3, "tot 3 pe tablă")
	check(Logic.move(s, s.board[0].id, "board", 9).ok, "mutare tablă → tablă goală permisă la plafon")
	check(Logic.move(s, s.board[9].id, "bench", 4).ok, "tablă → bancă goală (eliberează loc)")
	eq(Logic.deployed(s).size(), 2, "2 pe tablă")
	check(not Logic.move(s, "nu-exista", "bench", 0).ok, "unitate inexistentă")
	check(not Logic.move(s, s.board[1].id, "bench", 99).ok, "loc invalid")
	check(not Logic.move(s, s.board[1].id, "altceva", 0).ok, "zonă invalidă")
	balanced(s, "mutări")
	s.phase = "combat"
	check(not Logic.move(s, s.board[1].id, "bench", 0).ok, "mutarea refuzată în afara pregătirii")


func test_sell_values_and_stock() -> void:
	var s := blank()
	var u0 := put(s, "bench", 0, "coralici", 0)
	var u1 := put(s, "bench", 1, "coralici", 1, "gheara")
	var u2 := put(s, "bench", 2, "coralici", 2)
	var u3 := put(s, "bench", 3, "strigafulg", 1)
	var stock_before: int = s.pool.coralici
	var gold := 0
	eq(Logic.sell_value(u0), 1, "rang 0 cost 1")
	eq(Logic.sell_value(u1), 3, "rang 1 cost 1: 3 copii")
	eq(Logic.sell_value(u2), 9, "rang 2 cost 1: 9 copii")
	eq(Logic.sell_value(u3), 5, "rang 1 cost 2: 6 − 1 penalizare")
	var r := Logic.sell(s, u1.id)
	check(r.ok, "vânzare reușită")
	gold += 3
	eq(s.gold, 8 + gold, "aur primit")
	eq(s.bag, ["gheara"], "obiectul se întoarce în inventar")
	eq(s.pool.coralici, stock_before + 3, "Recifon întoarce 3 copii în stoc")
	balanced(s, "după vânzarea rangului 1")
	Logic.sell(s, u2.id)
	eq(s.pool.coralici, stock_before + 3 + 9, "Atolarh întoarce 9 copii")
	balanced(s, "după vânzarea rangului 2")
	check(not Logic.sell(s, "nu-exista").ok, "vânzarea unei unități inexistente")
	s.phase = "result"
	check(not Logic.sell(s, u0.id).ok, "vânzare refuzată în afara pregătirii")


func test_income_interest_streak_win() -> void:
	var cases := [
		# [aur, serie, victorie, total așteptat]
		[0, 0, false, 5], [9, 0, false, 5], [10, 0, false, 6], [29, 0, false, 7], [50, 0, false, 10], [99, 0, false, 10],
		[0, 0, true, 6], [0, 1, true, 6], [0, 2, true, 7], [0, 3, true, 7], [0, 4, true, 8], [0, 5, true, 9], [0, 9, true, 9],
		[0, -2, false, 6], [0, -3, false, 6], [0, -4, false, 7], [0, -5, false, 8], [0, -9, false, 8],
		[30, 5, true, 5 + 3 + 3 + 1],
	]
	var s := Logic.create(1)
	for c in cases:
		s.gold = c[0]
		s.streak = c[1]
		eq(Logic.income(s, c[2]).total, c[3], "aur %d, serie %d, victorie %s" % [c[0], c[1], str(c[2])])
	s.gold = 25
	s.streak = 3
	var inc := Logic.income(s, true)
	eq([inc.base, inc.interest, inc.streak, inc.win], [5, 2, 1, 1], "componentele venitului")


func test_income_paid_on_advance() -> void:
	var s := Logic.create(1)
	s.gold = 30
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	var inc: Dictionary = s.result.income
	eq(inc.interest, 3, "dobânda din aurul rămas înainte de venit")
	Logic.advance(s)
	eq(s.gold, 30 + inc.total, "venitul se adaugă la avansare")


func test_streak_tracking() -> void:
	var s := Logic.create(1)
	s.streak = -3
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	if s.result.winner == "home":
		eq(s.streak, 1, "victoria după pierderi pornește seria la 1")
	elif s.result.winner == "away":
		eq(s.streak, -4, "înfrângerea prelungește seria")
	else:
		eq(s.streak, 0, "remiza resetează seria")


# ───────────────────────── cumpărare și bancă ─────────────────────────

func test_buy_insufficient_funds() -> void:
	var s := Logic.create(1)
	set_shop(s, ["starcel", "coralici", null, null, null])
	s.gold = 2
	var before := JSON.stringify([s.gold, s.shop, s.bench, s.board, s.pool])
	var r := Logic.buy(s, 0)
	check(not r.ok, "starcel (3) cu 2 aur")
	eq(r.message, "Aur insuficient.", "mesaj")
	eq(JSON.stringify([s.gold, s.shop, s.bench, s.board, s.pool]), before, "nimic nu se schimbă")
	check(not Logic.buy(s, 2).ok, "ofertă goală refuzată")
	check(not Logic.buy(s, 9).ok, "slot inexistent refuzat")
	s.phase = "combat"
	check(not Logic.buy(s, 1).ok, "cumpărare refuzată în afara pregătirii")


func test_buy_with_full_bench() -> void:
	var s := blank()
	var fillers := ["spinoc", "spinoc", "bursucel", "bursucel", "zbarnel", "zbarnel", "starcel", "starcel", "strigafulg"]
	for i in 9:
		put(s, "bench", i, fillers[i])
	set_shop(s, ["musciel", null, null, null, null])
	var before := JSON.stringify([s.gold, s.shop, s.bench, s.pool])
	var r := Logic.buy(s, 0)
	check(not r.ok, "banca plină refuză o ofertă fără evoluție")
	eq(r.message, "Banca este plină.", "mesaj")
	eq(JSON.stringify([s.gold, s.shop, s.bench, s.pool]), before, "nimic nu se schimbă")
	# Cu banca plină, o cumpărare care evoluează e permisă: cele două copii existente fac loc.
	var s2 := blank()
	put(s2, "bench", 0, "coralici")
	put(s2, "bench", 1, "coralici")
	for i in range(2, 9):
		put(s2, "bench", i, fillers[i])
	set_shop(s2, ["coralici", null, null, null, null])
	r = Logic.buy(s2, 0)
	check(r.ok, "cumpărare cu banca plină care duce la evoluție")
	eq(Logic.describe(s2.bench[0]).name, "Recifon", "Recifon ocupă locul primei copii")
	eq(s2.bench[1], null, "locul celei de-a doua copii s-a eliberat")
	balanced(s2, "evoluție cu banca plină")


func test_two_buys_evolve() -> void:
	var s := etalon_start(1)
	var board_anchor: Dictionary = s.board[3]
	check(Logic.buy(s, 0).ok, "prima cumpărare")
	eq(s.gold, 7, "aur după prima")
	check(s.bench[1] != null and s.bench[1].line == "coralici", "prima copie intră în bancă")
	balanced(s, "după prima")
	check(Logic.will_evolve(s, "coralici"), "a doua cumpărare va evolua")
	check(Logic.buy(s, 1).ok, "a doua cumpărare")
	eq(s.gold, 6, "aur după a doua")
	eq(s.board[3].id, board_anchor.id, "Recifon păstrează poziția și identitatea ancorei")
	eq(Logic.describe(s.board[3]).name, "Recifon", "formă evoluată")
	eq(s.bench[1], null, "banca eliberată")
	eq(Logic.owned(s).size(), 3, "3 unități rămase (Recifon, Jărăluș, Mușchiel)")
	balanced(s, "după evoluție")


func test_evolution_keeps_item_and_chain() -> void:
	var s := blank()
	put(s, "board", 3, "coralici", 1, "boaba")
	put(s, "bench", 0, "coralici", 1, "gheara")
	put(s, "bench", 2, "coralici", 0)
	put(s, "bench", 3, "coralici", 0)
	set_shop(s, ["coralici", null, null, null, null])
	var anchor_id: String = s.board[3].id
	var r := Logic.buy(s, 0)
	check(r.ok, "cumpărare cu lanț")
	eq(count_units(s), 1, "totul s-a topit într-o unitate")
	eq(s.board[3].id, anchor_id, "ancora rămâne pe tablă")
	eq(s.board[3].rank, 2, "Recifon×3 → Atolarh (lanț)")
	eq(s.board[3].item, "boaba", "obiectul ancorei rămâne")
	eq(s.bag, ["gheara"], "obiectul excedentar revine în inventar")
	balanced(s, "lanț de evoluții")
	# Rang maxim: două Atolarh + o ofertă Coralici nu mai evoluează.
	put(s, "bench", 0, "coralici", 2)
	set_shop(s, ["coralici", null, null, null, null])
	Logic.buy(s, 0)
	check(s.board[3].rank == 2 and s.bench[0].rank == 2, "rangul 2 e maxim: nu se fuzionează")
	balanced(s, "rang maxim")


func test_stock_exhausted() -> void:
	var s := blank()
	Logic.release_offers(s)
	# Un bot ține tot stocul rămas (ca oferte rezervate în magazinul lui).
	var hold: Array = s.seats[1].shop
	for line in Logic.lines:
		for _k in s.pool[line]:
			hold.append(line)
		s.pool[line] = 0
	balanced(s, "stoc golit de boți")
	eq(Logic.reroll(s).ok, true, "reroll cu stoc gol reușește (se plătește)")
	eq(offers_of(s), 0, "nicio ofertă când stocul e gol")
	balanced(s, "după reroll cu stoc gol")
	# Două copii Strigăfulg în stoc: cel mult două oferte Strigăfulg, restul goale.
	hold.erase("strigafulg")
	hold.erase("strigafulg")
	s.pool.strigafulg = 2
	s.gold = 20
	Logic.reroll(s)
	var strigafulgs := 0
	for line in s.shop:
		if line == "strigafulg":
			strigafulgs += 1
		else:
			check(line == null, "doar Strigăfulg sau gol")
	eq(strigafulgs, 2, "exact cele două copii rămase")
	eq(s.pool.strigafulg, 0, "stocul Strigăfulg epuizat")
	balanced(s, "stoc aproape epuizat")
	check(Logic.buy(s, s.shop.find("strigafulg")).ok, "cumpărarea unei oferte rezervate merge")
	balanced(s, "după cumpărare")
	# Vânzarea restituie stocul, iar următorul reroll îl poate trage din nou.
	var bought: Dictionary = Logic.owned(s)[0].unit
	Logic.sell(s, bought.id)
	eq(s.pool.strigafulg, 1, "copia vândută revine în stoc (cealaltă ofertă e încă afișată)")
	balanced(s, "după vânzare")


func test_stock_follows_offers_and_returns() -> void:
	var s := Logic.create(3)
	var report0 := Logic.stock_report(s)
	var total_offers := 0
	for line in report0:
		total_offers += report0[line].offers
	eq(total_offers, 5, "cinci oferte rezervate")
	# Cumpărarea unei oferte nu schimbă stocul (copia trece de la ofertă la jucător).
	var line: String = s.shop[0]
	var stock_before: int = s.pool[line]
	Logic.buy(s, 0)
	eq(s.pool[line], stock_before, "cumpărarea nu atinge stocul")
	balanced(s, "după cumpărare")
	# Reroll: ofertele nefolosite se întorc, apoi se trag altele.
	s.gold = 20
	Logic.reroll(s)
	balanced(s, "după reroll")
	eq(offers_of(s), 5, "oferte noi")


func test_locked_shop_across_round() -> void:
	var s := Logic.create(2)
	check(Logic.toggle_lock(s).ok, "blocare")
	var offers: Array = s.shop.duplicate()
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	Logic.advance(s)
	eq(s.shop, offers, "ofertele blocate se păstrează la trecerea rundei")
	eq(s.locked, false, "blocarea durează o singură trecere")
	balanced(s, "după trecerea cu magazin blocat")
	check(Logic.toggle_lock(s).ok, "re-blocare")
	Logic.reroll(s)
	eq(s.locked, false, "rerollul deblochează")
	# Magazin neblocat: ofertele nefolosite se întorc în stoc și se trag altele.
	var s2 := Logic.create(2)
	Logic.begin_battle(s2)
	Logic.finish_battle(s2)
	Logic.advance(s2)
	eq(offers_of(s2), 5, "oferte noi")
	balanced(s2, "trecere fără blocare")
	var s3 := Logic.create(2)
	check(not (Logic.toggle_lock(s3).ok and Logic.toggle_lock(s3).ok and s3.locked), "blocare dublă = deblocare")
	s3.phase = "combat"
	check(not Logic.toggle_lock(s3).ok, "blocarea refuzată în afara pregătirii")


# ───────────────────────── stoc comun, boți, eliminare ─────────────────────────

func test_bots_own_real_copies() -> void:
	var s := Logic.create(1)
	eq(s.seats.size(), 7, "șapte locuri de boți")
	for id in s.seats:
		var seat: Dictionary = s.seats[id]
		eq(Logic.owned(seat).size(), 3, "botul %d începe cu aceleași 3 unități ca jucătorul" % id)
		eq(seat.gold, 8, "botul %d începe cu 8 aur" % id)
		eq(offers_of(seat), 5, "botul %d are cinci oferte din stocul comun" % id)
		check(is_same(seat.pool, s.pool), "botul %d folosește același stoc" % id)
	balanced(s, "start cu boți")
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	balanced(s, "după pregătirea boților și luptă")
	Logic.advance(s)
	balanced(s, "runda 2")
	# Un bot eliminat își întoarce unitățile și ofertele.
	var before_stock := 0
	for line in s.pool:
		before_stock += s.pool[line]
	var report_before := Logic.stock_report(s)
	var seat3: Dictionary = s.seats[3]
	var bot_total := offers_of(seat3)
	for entry in Logic.owned(seat3):
		bot_total += Logic.copies(entry.unit)
	Logic.eliminate(s, 3)
	var after_stock := 0
	for line in s.pool:
		after_stock += s.pool[line]
	eq(after_stock, before_stock + bot_total, "copiile botului eliminat revin în stoc")
	eq(Logic.owned(seat3).size() + offers_of(seat3), 0, "botul eliminat nu mai ține nimic")
	check(report_before.coralici.total == Logic.stock_report(s).coralici.total, "totalul nu se schimbă")
	balanced(s, "după eliminarea unui bot")


func test_oracle_mode_has_no_seats() -> void:
	Logic.economy.match.realBots = false
	var s := Logic.create(1)
	Logic.economy.match.realBots = true
	eq(s.seats.size(), 0, "fără locuri de boți în modul de comparație cu oracolul")
	eq(Logic.team_of(s, s.players[2]).size(), Logic.rival_team(s.players[2], 1).size(), "echipele generate")
	balanced(s, "boți generați")


func test_evolved_forms_count_as_copies() -> void:
	var s := blank()
	var wart := put(s, "board", 3, "coralici", 1)
	var blas := put(s, "board", 4, "coralici", 2)
	var pika := put(s, "bench", 0, "strigafulg", 1)
	eq(Logic.copies(wart), 3, "rang 1 = 3 copii")
	eq(Logic.copies(blas), 9, "rang 2 = 9 copii")
	eq(Logic.copies(pika), 3, "Tunestrig = 3 copii")
	var report := Logic.stock_report(s)
	eq(report.coralici.owned, 12, "Coralici: 3 + 9 copii deținute")
	eq(report.strigafulg.owned, 3, "Strigăfulg: 3 copii deținute")
	balanced(s, "formele evoluate")


func test_invariant_through_play() -> void:
	# Joc scriptat cu hazard fix: cumpărări, rerolluri, vânzări, XP, plasări, lupte, trecerea rundelor.
	for seed_value in [1, 7, 42, 2026]:
		var s := Logic.create(seed_value)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for round_no in 14:
			if s.phase != "planning":
				break
			s.gold += 30
			for _a in 8:
				var pick := rng.randi() % 6
				match pick:
					0, 1, 2:
						Logic.buy(s, rng.randi() % 5)
					3:
						Logic.reroll(s)
					4:
						var all := Logic.owned(s)
						if all.size() > 2:
							Logic.sell(s, all[rng.randi() % all.size()].unit.id)
					5:
						Logic.buy_xp(s)
				balanced(s, "semința %d, runda %d, acțiunea %d" % [seed_value, round_no, pick])
				if rng.randf() < 0.3:
					Logic.toggle_lock(s)
				for i in s.bench.size():
					if s.bench[i] != null and Logic.deployed(s).size() < s.level:
						Logic.move(s, s.bench[i].id, "board", 3 + rng.randi() % 20)
			if not play_round(s):
				break
			balanced(s, "semința %d după runda %d" % [seed_value, round_no])


func test_determinism() -> void:
	var a := Logic.create(77)
	var b := Logic.create(77)
	for s in [a, b]:
		s.gold = 40
		Logic.reroll(s)
		Logic.buy(s, 0)
		Logic.begin_battle(s)
		Logic.finish_battle(s)
		Logic.advance(s)
	eq(JSON.stringify([a.shop, a.pool, a.seats, a.gold, a.players]), JSON.stringify([b.shop, b.pool, b.seats, b.gold, b.players]), "aceeași sămânță, aceeași stare")


func test_player_elimination_returns_everything() -> void:
	var s := Logic.create(5)
	s.round = 20
	s.players[0].hp = 1
	for i in s.bench.size():
		s.bench[i] = null
	s.board.fill(null)
	put(s, "board", 3, "coralici")
	put(s, "bench", 0, "strigafulg", 1)
	put(s, "bench", 1, "spinoc")
	Logic.recount_stock(s)
	balanced(s, "înainte de luptă")
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	eq(s.players[0].hp, 0, "jucătorul pierde ultimul PV")
	eq(s.phase, "complete", "partida s-a încheiat")
	check(s.result.placement != null and s.result.placement > 1, "loc după eliminare")
	eq(count_units(s), 0, "tabla și banca sunt goale")
	eq(offers_of(s), 0, "ofertele s-au întors în stoc")
	balanced(s, "după eliminarea jucătorului")
	var report := Logic.stock_report(s)
	for line in report:
		eq(report[line].owned + report[line].offers, 0, "%s: jucătorul nu mai deține nimic" % line)


func test_phase_gating() -> void:
	var s := Logic.create(1)
	Logic.begin_battle(s)
	eq(s.phase, "combat", "luptă")
	check(not Logic.reroll(s).ok, "reroll refuzat în luptă")
	check(not Logic.buy_xp(s).ok, "XP refuzat în luptă")
	check(not Logic.buy(s, 0).ok, "cumpărare refuzată în luptă")
	check(not Logic.advance(s).ok, "avansare refuzată înainte de rezultat")


# ───────────────────────── luptă (pasul 05) ─────────────────────────

func unit(id: String, line: String, rank := 0, item = null) -> Dictionary:
	return {"id": id, "line": line, "rank": rank, "item": item}


## specs: [[linie, slot, rang], ...] → echipă pentru Logic.combat, în ordinea dată (ordinea formației).
func team(prefix: String, specs: Array) -> Array:
	var out: Array = []
	for i in specs.size():
		var s: Array = specs[i]
		out.append({"unit": unit("%s%d" % [prefix, i], s[0], s[2] if s.size() > 2 else 0, s[3] if s.size() > 3 else null), "slot": s[1]})
	return out


func reach_of(actor: Dictionary) -> int:
	return Logic.describe({"line": actor.line, "rank": actor.rank}).reach


## Reia jurnalul și verifică regulile din DESIGN.md („Lupta”): un hexagon per unitate, pași de un hexagon spre
## hexagoane libere, `wait` doar fără traseu spre niciun inamic, ținta = cel mai apropiat inamic viu (egalitate:
## ordinea formației), lovituri doar în rază, morții nu mai acționează și nu mai sunt ținte, starea finală = jurnalul.
func fight_errors(b: Dictionary) -> Array:
	var errs: Array = []
	var pos := {}
	var occ := {}
	var hp := {}
	var info := {}
	for a in b.actors:
		if occ.has(a.tile):
			errs.append("start: două unități pe %d" % a.tile)
		pos[a.id] = a.tile
		occ[a.tile] = a.id
		hp[a.id] = a.hp
		info[a.id] = a
	for i in b.events.size():
		var e: Dictionary = b.events[i]
		if e.t > Logic.rules.battleTicks:
			errs.append("#%d după limita de timp" % i)
		if e.type in ["move", "wait", "attack", "cast", "shield"] and hp[e.id] <= 0:
			errs.append("#%d %s de la unitatea moartă %s" % [i, e.type, e.id])
		match e.type:
			"move":
				if pos[e.id] != e.from or Logic.distance(e.from, e.to) != 1 or occ.has(e.to):
					errs.append("#%d mutare invalidă %s %d→%d" % [i, e.id, e.from, e.to])
				occ.erase(e.from)
				occ[e.to] = e.id
				pos[e.id] = e.to
			"wait":
				for en in _enemies(b, info, hp, e.id):
					if Logic.path_step({"tile": pos[e.id], "stats": {"reach": reach_of(info[e.id])}}, {"tile": pos[en.id]}, occ) != null:
						errs.append("#%d %s așteaptă deși are traseu spre %s" % [i, e.id, en.id])
			"attack", "cast":
				if hp[e.target] <= 0:
					errs.append("#%d ținta %s e moartă" % [i, e.target])
				if Logic.distance(pos[e.id], pos[e.target]) > reach_of(info[e.id]):
					errs.append("#%d lovitură în afara razei" % i)
				var best = null
				for en in _enemies(b, info, hp, e.id):
					if best == null or Logic.distance(pos[e.id], pos[en.id]) < Logic.distance(pos[e.id], pos[best.id]):
						best = en
				if best == null or best.id != e.target:
					errs.append("#%d %s lovește %s, nu ținta regulii %s" % [i, e.id, e.target, best.id if best != null else "-"])
			"damage":
				if hp[e.id] <= 0:
					errs.append("#%d daune pe unitatea moartă %s" % [i, e.id])
				hp[e.id] -= int(e.amount)
			"heal":
				hp[e.id] += int(e.amount)
			"death":
				if hp[e.id] != 0:
					errs.append("#%d moarte cu %d PV" % [i, hp[e.id]])
				occ.erase(pos[e.id])
			"end":
				if i != b.events.size() - 1:
					errs.append("`end` nu e ultimul")
	for f in b.final:
		if f.hp != hp[f.id] or f.tile != pos[f.id]:
			errs.append("final %s: %d PV pe %d, jurnalul dă %d pe %d" % [f.id, f.hp, f.tile, hp[f.id], pos[f.id]])
	return errs


## Inamicii vii ai unei unități, în ordinea formației (ordinea din `actors`).
func _enemies(b: Dictionary, info: Dictionary, hp: Dictionary, id: String) -> Array:
	var out: Array = []
	for a in b.actors:
		if a.side != info[id].side and hp[a.id] > 0:
			out.append(a)
	return out


func outcome_of(b: Dictionary) -> String:
	return JSON.stringify([b.winner, b.reason, b.ticks, b.homeAlive, b.awayAlive, b.final])


## Verificări comune: reguli, reluare identică, rezultat identic fără captura jurnalului.
func check_fight(home: Array, away: Array, label: String) -> Dictionary:
	var b := Logic.combat(home, away)
	var errs := fight_errors(b)
	check(errs.is_empty(), "%s: %s" % [label, str(errs.slice(0, 5))])
	eq(JSON.stringify(Logic.combat(home.duplicate(true), away.duplicate(true)).events), JSON.stringify(b.events), label + ": reluarea dă același jurnal")
	var quiet := Logic.combat(home, away, false)
	eq(outcome_of(quiet), outcome_of(b), label + ": fără captură, același rezultat")
	eq(quiet.events.size(), 0, label + ": fără captură, fără evenimente")
	return b


func count_type(b: Dictionary, type: String) -> int:
	return b.events.filter(func(e): return e.type == type).size()


func events_of(b: Dictionary, id: String) -> Array:
	return b.events.filter(func(e): return e.get("id") == id)


func test_combat_duel() -> void:
	var b := check_fight(team("h", [["jaralus", 17]]), team("a", [["coralici", 3]]), "duel")
	eq(b.reason, "elimination", "duelul se termină prin eliminare")
	check(b.winner != null, "duelul are un câștigător")
	check(count_type(b, "move") > 0 and count_type(b, "cast") > 0, "duelul conține mișcare și abilitate")


func test_combat_5v5() -> void:
	var b := check_fight(
		team("h", [["coralici", 3], ["bursucel", 2], ["jaralus", 9], ["strigafulg", 10], ["musciel", 11]]),
		team("a", [["spinoc", 3], ["coralici", 4], ["zbarnel", 10], ["starcel", 9], ["jaralus", 8]]), "5v5")
	check(b.winner != null, "5v5 are un câștigător")
	check(count_type(b, "death") >= 5, "5v5: cel puțin o echipă eliminată")


func test_combat_9v9_crowded() -> void:
	var lines := ["coralici", "bursucel", "spinoc", "jaralus", "zbarnel", "musciel", "strigafulg", "starcel", "coralici"]
	var hs: Array = []
	var aw: Array = []
	for i in 9:
		hs.append([lines[i], i, i % 2])
		aw.append([lines[8 - i], i, (i + 1) % 2])
	var b := check_fight(team("h", hs), team("a", aw), "9v9")
	check(count_type(b, "wait") > 0, "9v9: unele unități rămân blocate")
	# Moarte în mijlocul unui tick: cei care urmează în același tick aleg altă țintă (verificat de fight_errors).
	var mid := 0
	for i in b.events.size() - 1:
		if b.events[i].type == "death" and b.events[i + 1].t == b.events[i].t and b.events[i + 1].type != "end":
			mid += 1
	check(mid > 0, "9v9: există morți urmate de alte acțiuni în același tick")


func test_combat_blocked_completely() -> void:
	var corner := -1
	for t in range(Logic.side_size, Logic.field_size):
		if corner < 0 or Logic.neighbors[t].size() < Logic.neighbors[corner].size():
			corner = t
	var hs: Array = [["coralici", corner - Logic.side_size]]
	for t in Logic.neighbors[corner]:
		hs.append(["coralici", t - Logic.side_size])
	var b := check_fight(team("h", hs), team("a", [["spinoc", 3]]), "blocat")
	var mine := events_of(b, "h0")
	eq([mine[0].type, mine[0].t, mine[0].get("tile")], ["wait", 1, corner], "unitatea înconjurată așteaptă pe loc în tickul 1")
	var moved: Array = mine.filter(func(e): return e.type == "move")
	check(moved.size() > 0 and moved[0].t == 1 + Logic.rules.moveTicks, "pornește la următoarea acțiune, după ce s-a eliberat loc")


func test_combat_retargets_when_nearest_enclosed() -> void:
	var e1 := Logic.away_tile(0)
	var hs: Array = [["coralici", -1]]
	var aw: Array = [["spinoc", 0]]
	var blockers: Array = []
	var used := {e1: true}
	for t in Logic.neighbors[e1]:
		used[t] = true
		if t >= Logic.side_size:
			hs.append(["coralici", t - Logic.side_size])
		else:
			aw.append(["bursucel", Logic.side_size - 1 - t])
			blockers.append(t)
	for t in range(Logic.side_size, Logic.field_size):
		var d := Logic.distance(t, e1)
		var ok: bool = not used.has(t) and d >= 2
		for bt in blockers:
			ok = ok and d <= Logic.distance(t, bt)
		if ok:
			hs[0][1] = t - Logic.side_size
			break
	check(hs[0][1] >= 0, "există o poziție din care ținta cea mai apropiată e cea înconjurată")
	var b := check_fight(team("h", hs), team("a", aw), "retarget")
	eq(events_of(b, "h0")[0].type, "move", "ținta înconjurată e inaccesibilă: unitatea merge spre următorul inamic, nu așteaptă")


func test_combat_immunity() -> void:
	var b := check_fight(team("h", [["strigafulg", 3, 1]]), team("a", [["bursucel", 3]]), "imunitate")
	var casts := 0
	var mana := 0
	for i in b.events.size():
		var e: Dictionary = b.events[i]
		if e.type == "cast" and e.id == "h0":
			casts += 1
			var hit: Dictionary = b.events[i + 1]
			eq([hit.type, hit.id, hit.amount, hit.affinity, hit.mana], ["damage", "a0", 0, 0.0, mana], "Fulger pe Lut: 0 daune, fără mană")
		if e.get("id") == "a0" and e.has("mana"):
			mana = e.mana
	check(casts > 0, "Strigăfulg folosește abilitatea")


func test_combat_time_limit() -> void:
	var limit: int = Logic.rules.battleTicks
	Logic.rules.battleTicks = 12
	var b := check_fight(team("h", [["coralici", 3]]), team("a", [["spinoc", 3]]), "limită")
	Logic.rules.battleTicks = limit
	eq([b.winner, b.reason, b.ticks, b.homeAlive, b.awayAlive], [null, "timeout", 12, 1, 1], "limita de timp: remiză cu ambele echipe în viață")
	eq([b.events[-1].type, b.events[-1].t], ["end", 12], "`end` la ultimul tick")
	var home := {"hp": 50}
	var away := {"hp": 50}
	var dmg := Logic.apply_round_damage(1, b, home, away, false)
	check(dmg.homeDamage > 0 and dmg.awayDamage > 0 and home.hp < 50 and away.hp < 50, "remiza costă PV ambele părți")


func test_battle_summary_counts_actual_hp_lost_by_actor() -> void:
	var home := Logic.make_actors(team("h", [["strigafulg", 3], ["coralici", 4]]), "home")
	var away := Logic.make_actors(team("a", [["bursucel", 3], ["spinoc", 4]]), "away")
	var actors := (home + away).map(Logic.snapshot)
	var log := {"t": 1, "events": []}
	home[0].mana = Logic.rules.mana.castAt
	Logic.strike(home[0], away[0], [away[0]], log.t, log)
	eq(log.events[1].affinity, 0.0, "abilitate imună în jurnalul de luptă")
	away[0].hp = 40
	away[0].shield = 24
	Logic.damage(away[0], 10, log, "h0", 1.0, false)
	eq(log.events[-1].amount, 0, "scutul absoarbe complet lovitura")
	Logic.damage(away[0], 19, log, "h0", 1.0, false)
	eq(log.events[-1].amount, 5, "scutul absoarbe 14, iar ținta pierde 5 PV")
	var battle := {"actors": actors, "events": log.events}
	eq(BattleSummary.build(battle).first_death, {}, "fără eliminări în jurnal")
	log.t = 2
	Logic.damage(away[0], 500, log, "h1", 1.0, false)
	away[1].hp = 3
	Logic.damage(away[1], 500, log, "h1", 1.0, true)
	var snapshot := JSON.stringify(battle)
	var summary := BattleSummary.build(battle)
	eq(summary.units.home.map(func(u): return [u.id, u.damage]), [["h1", 38], ["h0", 5]],
		"daune pe autor; loviturile letale și cea în zonă contorizează PV rămase o singură dată")
	eq(summary.units.away.map(func(u): return u.damage), [0, 0], "inclusiv actorii cu 0 daune")
	eq([summary.first_death.victim.id, summary.first_death.source.id, summary.first_death.tick], ["a0", "h1", 2],
		"prima eliminare în ordinea jurnalului, inclusiv când două au același tick")
	eq(JSON.stringify(battle), snapshot, "rezumatul nu modifică jurnalul sau instantaneul actorilor")
	for event in log.events:
		if event.type == "death":
			event.erase("source")
	eq(BattleSummary.build(battle).first_death.source, {}, "eliminarea fără sursă rămâne vizibilă")


func test_combat_replay_and_bots_same_simulation() -> void:
	var runs: Array = []
	for k in 2:
		var s := Logic.create(5)
		Logic.begin_battle(s)
		Logic.finish_battle(s)
		runs.append(JSON.stringify([s.battle.events, s.players]))
	eq(runs[1], runs[0], "aceeași sămânță și aceleași formații: același jurnal și aceleași PV")
	var s := Logic.create(5)
	for pair in Logic.matchups(s):
		var h: Array = Logic.deployed(s) if pair.home.id == 0 else Logic.rival_team(pair.home, s.round)
		check_fight(h, Logic.rival_team(pair.away, s.round), "boți %d-%d" % [pair.home.id, pair.away.id])


func test_playback_speed_and_skip_same_result() -> void:
	var results: Array = []
	for mode in ["1", "2", "4", "skip"]:
		var scene: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(scene)
		scene.set_process(false)
		if mode != "skip":
			scene.speed = float(mode)
		scene.act_fight()
		var journal := JSON.stringify(scene.state.battle)
		var frames := 0
		if mode == "skip":
			scene.act_skip()
		else:
			while not scene.result_shown and frames < 20000:
				scene._step_playback(1000.0 / 60.0)
				frames += 1
		check(scene.result_shown, mode + ": rezultatul apare")
		var shown := {}
		for id in scene.fighters:
			var v: Dictionary = scene.fighters[id]
			shown[id] = [v.hp, v.shield, v.tile, v.dead]
		var want := {}
		for f in scene.state.battle.final:
			want[f.id] = [f.hp, f.shield, f.tile, f.hp <= 0]
		eq(JSON.stringify(shown), JSON.stringify(want), mode + ": ecranul ajunge la starea finală a simulării")
		eq(JSON.stringify(scene.state.battle), journal, mode + ": jurnalul redat rămâne intact")
		check(not scene.summary_box.visible, mode + ": rezumatul pornește închis")
		var income: String = scene.result_text.text
		scene.phase_deadline = Time.get_ticks_msec() + 5000.0
		scene._toggle_battle_summary()
		check(scene.summary_box.visible and scene.phase_deadline == 0.0 and scene.summary_time_left > 0.0,
			mode + ": deschiderea rezumatului pune cronometrul în pauză")
		eq(scene.result_text.text, income, mode + ": venitul rămâne vizibil la deschidere")
		var elimination: String = scene.summary_elimination.text
		scene._toggle_battle_summary()
		check(not scene.summary_box.visible and scene.phase_deadline > Time.get_ticks_msec(),
			mode + ": închiderea rezumatului reia cronometrul")
		results.append([mode, frames, JSON.stringify([journal, scene.state.result, scene.state.players, scene.battle_summary, elimination])])
		root.remove_child(scene)
		scene.free()
	for r in results:
		eq(r[2], results[0][2], "viteza %s nu schimbă jurnalul, rezultatul sau rezumatul" % r[0])
	check(results[0][1] > results[1][1] and results[1][1] > results[2][1], "2× și 4× redau în mai puține cadre: %s" % str(results.map(func(r): return r[1])))


# ───────────────────────── evoluție (pasul 06) ─────────────────────────

func test_evolution_surplus_items_go_to_bag_without_limit() -> void:
	# Ancora (unitatea de pe tablă) păstrează obiectul ei; al celeilalte copii merge în inventar, care nu are limită.
	var s := blank()
	put(s, "board", 3, "coralici", 0, "perla")
	put(s, "bench", 0, "coralici", 0, "boaba")
	s.bag = ["roua", "taciune", "perla", "boaba", "gheara", "roua", "taciune", "perla", "boaba", "gheara", "boaba", "gheara"]
	set_shop(s, ["coralici", null, null, null, null])
	var anchor_id: String = s.board[3].id
	var held: int = s.bag.size()
	check(Logic.buy(s, 0).ok, "cumpărare cu trei copii")
	eq(s.board[3].id, anchor_id, "ancora este unitatea de pe tablă")
	eq(s.board[3].rank, 1, "evoluție la rangul 1")
	eq(s.board[3].item, "perla", "ancora își păstrează obiectul principal")
	eq(s.bag.size(), held + 1, "obiectul excedentar revine în inventar: nimic nu se pierde, iar inventarul de peste 12 obiecte nu refuză")
	eq(s.bag[-1], "boaba", "obiectul excedentar este adăugat la sfârșitul inventarului")
	# Ancora fără obiect primește obiectul copiei, nu îl trimite în inventar.
	var s2 := blank()
	put(s2, "board", 5, "bursucel", 0)
	put(s2, "bench", 2, "bursucel", 0, "roua")
	set_shop(s2, ["bursucel", null, null, null, null])
	check(Logic.buy(s2, 0).ok, "fuziune")
	eq([s2.board[5].item, s2.bag], ["roua", []], "ancora fără obiect îl primește pe cel al copiei; inventarul rămâne gol")
	eq(count_units(s2), 1, "o singură unitate rămasă")
	balanced(s2, "fuziune cu obiecte")


func test_evolution_chain_order_and_anchor() -> void:
	# (a) Nicio unitate pe tablă la prima fuziune: ancora = copia din bancă cu slotul cel mai mic. La a doua fuziune
	# (rang 1) câștigă o unitate de pe tablă; dintre cele de pe tablă, hexagonul cel mai mic.
	var s := blank()
	put(s, "bench", 2, "coralici", 0)
	put(s, "bench", 5, "coralici", 0)
	put(s, "board", 10, "coralici", 1, "gheara")
	put(s, "board", 3, "coralici", 1, "boaba")
	set_shop(s, ["coralici", null, null, null, null])
	var low_id: String = s.board[3].id
	check(Logic.buy(s, 0).ok, "cumpărare cu lanț")
	eq(s.board[3] != null and s.board[3].id == low_id and s.board[3].rank == 2, true, "rangul 2 apare pe hexagonul cel mai mic de pe tablă")
	eq(s.board[10], null, "celălalt hexagon se golește")
	eq([s.board[3].item, s.bag], ["boaba", ["gheara"]], "obiectul ancorei rămâne, celălalt revine")
	eq(count_units(s), 1, "lanțul consumă toate copiile")
	balanced(s, "lanț (a)")
	# (b) Prima fuziune se face pe tablă: unitatea care tocmai a evoluat rămâne pe hexagonul ei și la a doua fuziune,
	# chiar dacă o altă unitate de rang 1 stă pe un hexagon mai mic.
	var s2 := blank()
	put(s2, "board", 10, "coralici", 0)
	put(s2, "bench", 1, "coralici", 0)
	put(s2, "board", 3, "coralici", 1)
	put(s2, "bench", 7, "coralici", 1)
	set_shop(s2, ["coralici", null, null, null, null])
	var first_id: String = s2.board[10].id
	check(Logic.buy(s2, 0).ok, "cumpărare cu lanț (b)")
	eq(s2.board[10] != null and s2.board[10].id == first_id and s2.board[10].rank == 2, true, "forma care tocmai a evoluat își păstrează hexagonul 10")
	eq(s2.board[3], null, "hexagonul 3 se golește")
	balanced(s2, "lanț (b)")


func test_evolution_full_bench_chain_and_max_rank() -> void:
	# Banca plină nu blochează o cumpărare care evoluează, nici un lanț; locurile eliberate se văd imediat.
	var s := blank()
	put(s, "bench", 0, "coralici", 1)
	put(s, "bench", 1, "coralici", 1)
	put(s, "bench", 2, "coralici", 0)
	put(s, "bench", 3, "coralici", 0)
	var fillers := ["spinoc", "spinoc", "bursucel", "bursucel", "zbarnel"]
	for i in 5:
		put(s, "bench", 4 + i, fillers[i])
	check(not s.bench.has(null), "banca e plină")
	set_shop(s, ["coralici", null, null, null, null])
	var pool_before: Dictionary = s.pool.duplicate()
	var r := Logic.buy(s, 0)
	check(r.ok, "cumpărare cu banca plină și lanț")
	eq(r.message, "A evoluat în Atolarh.", "mesajul numește forma finală")
	eq(s.bench[2].rank, 2, "Atolarh ocupă primul loc al grupului de rang 0 (bancă 2)")
	eq(s.bench.filter(func(u): return u == null).size(), 3, "trei locuri eliberate (bancă 0, 1, 3); a cincea copie, cumpărată, n-a ocupat niciunul")
	eq(s.pool, pool_before, "evoluția nu schimbă stocul: oferta trece în deținere, copiile se conservă")
	balanced(s, "lanț cu banca plină")
	# Cu banca plină și fără evoluție, cumpărarea rămâne refuzată.
	var s2 := blank()
	for i in 9:
		put(s2, "bench", i, ["spinoc", "spinoc", "bursucel", "bursucel", "zbarnel", "zbarnel", "starcel", "starcel", "strigafulg"][i])
	set_shop(s2, ["coralici", null, null, null, null])
	check(not Logic.buy(s2, 0).ok, "fără evoluție, banca plină refuză")
	# Strigăfulg are două forme: rangul 1 e maxim, copiile de rang 1 nu se mai contopesc.
	var s3 := blank()
	put(s3, "bench", 0, "strigafulg", 1)
	put(s3, "bench", 1, "strigafulg", 1)
	put(s3, "bench", 2, "strigafulg", 1)
	set_shop(s3, ["strigafulg", null, null, null, null])
	check(Logic.buy(s3, 0).ok, "strigafulg rang 0 se cumpără")
	eq(count_units(s3), 4, "nimic nu fuzionează peste rangul maxim")
	balanced(s3, "rang maxim")


func test_evolution_triggered_by_purchase_keeps_stock_and_position() -> void:
	var s := etalon_start(1)
	Logic.buy(s, 0)
	var before: Dictionary = Logic.stock_report(s).coralici
	Logic.buy(s, 1)
	var after: Dictionary = Logic.stock_report(s).coralici
	eq(after.owned, 3, "Recifon (rang 1) reprezintă 3 copii")
	eq([after.stock, after.offers, after.bots], [before.stock, 0, before.bots], "stocul și boții neschimbați la evoluție")
	eq(s.board[3].rank, 1, "forma nouă pe hexagonul 3")
	s.board[3].item = "boaba"
	Logic.sell(s, s.board[3].id)
	eq(Logic.stock_report(s).coralici.owned, 0, "nu mai deține nimic")
	check(s.bag.has("boaba"), "obiectul unității vândute revine în inventar")
	balanced(s, "după vânzare")


# ───────────────────────── tipuri (pasul 06) ─────────────────────────

func first_cast_damage(b: Dictionary, id: String):
	for i in b.events.size() - 1:
		var e: Dictionary = b.events[i]
		if e.type == "cast" and e.id == id and b.events[i + 1].type == "damage" and not b.events[i + 1].splash:
			return b.events[i + 1]
	return null


func test_type_table_water_on_fire() -> void:
	var m := Logic.matchup("val", ["jar"])
	eq([m.multiplier, m.verdict], [1.3, "super eficient"], "tabelul: Val → Jar")
	eq(Logic.matchup_text("val", ["jar"]), "Val → Jar ×1,3 (super eficient)", "explicația din interfață vine din același tabel")
	var b := check_fight(team("h", [["coralici", 3]]), team("a", [["jaralus", 3]]), "apă-foc")
	var hit = first_cast_damage(b, "h0")
	check(hit != null, "Coralici folosește abilitatea")
	eq(hit.affinity, 1.3, "simularea aplică același multiplicator")
	eq(hit.amount + hit.absorbed, Logic.jsround(105.0 * 1.3), "daune = putere × 1,3")
	eq(Logic.jsround(105.0 * 1.3), 137, "exemplu verificat manual: 136,5 se rotunjește în sus")
	var back = first_cast_damage(b, "a0")
	eq(back.affinity, 0.77, "Jar → Val ×0,77")
	eq(Logic.matchup_text("jar", ["val"]), "Jar → Val ×0,77 (puțin eficient)", "explicația invers")


func test_type_table_electric_on_ground_immunity() -> void:
	var m := Logic.matchup("fulger", ["lut"])
	eq([m.multiplier, m.verdict], [0.0, "imun"], "tabelul: Fulger → Lut")
	eq(Logic.matchup_text("fulger", ["lut"]), "Fulger → Lut ×0 (imun)", "explicația")
	var b := check_fight(team("h", [["zbarnel", 3]]), team("a", [["bursucel", 3]]), "electric-sol")
	var hit = first_cast_damage(b, "h0")
	check(hit != null, "Zbârnel folosește abilitatea")
	eq([hit.amount, hit.absorbed, hit.affinity], [0, 0, 0.0], "abilitatea Fulger nu face daune")
	var basic: Array = b.events.filter(func(e): return e.type == "damage" and e.id == "a0" and e.source == "h0" and e.affinity == 1.0 and e.amount > 0)
	check(basic.size() > 0, "atacurile de bază, fără tip, trec")


func test_type_table_two_type_defender() -> void:
	# Vulcorn = Jar/Vânt (formă cu tipuri proprii). Factorii se înmulțesc pe tip.
	var vulcorn := Logic.describe({"line": "jaralus", "rank": 2})
	eq(vulcorn.types, ["jar", "vant"], "Vulcorn are două tipuri")
	eq(Logic.matchup("fulger", vulcorn.types).multiplier, 1.3, "Fulger: Jar ×1 · Vânt ×1,3 = ×1,3")
	eq(Logic.matchup("lut", vulcorn.types).multiplier, 0.0, "Lut: Jar ×1,3 · Vânt ×0 = imun")
	eq(Logic.matchup("mugur", vulcorn.types).multiplier, 0.77 * 0.77, "Mugur: Jar ×0,77 · Vânt ×0,77 = ×0,59")
	eq(Logic.matchup_text("mugur", vulcorn.types), "Mugur → Jar/Vânt ×0,59 (puțin eficient) = ×0,77 · ×0,77", "textul arată și factorii")
	for case in [["strigafulg", 1, 1.3], ["musciel", 2, 0.77 * 0.77]]:
		var b := check_fight(team("h", [[case[0], 3, case[1]]]), team("a", [["jaralus", 3, 2]]), "două tipuri " + case[0])
		var hit = first_cast_damage(b, "h0")
		eq(hit.affinity, case[2], "simularea pe Vulcorn cu " + case[0])
		eq(hit.amount + hit.absorbed, Logic.jsround(float(Logic.describe({"line": case[0], "rank": case[1]}).power) * float(case[2])), "daune = putere × multiplicator")
	var g := check_fight(team("h", [["bursucel", 3, 1]]), team("a", [["jaralus", 3, 2]]), "sol pe Vulcorn")
	eq(first_cast_damage(g, "h0").amount, 0, "Lut pe Vulcorn: imun prin Vânt")
	eq(Logic.defense_profile(vulcorn.types).immune_to, ["lut"], "Vulcorn e imun la Lut")
	check(Logic.defense_profile(["jar"]).weak_to.has("val") and Logic.defense_profile(["jar"]).weak_to.has("lut"), "Jar e slab la Val și Lut")


func test_type_table_matches_simulation_for_every_pair() -> void:
	# Fiecare pereche atacator–apărător (toate familiile la rang 0 + Vulcorn): multiplicatorul din explicație = cel din simulare.
	var duo: Array = []
	for line in Logic.lines:
		duo.append([line, 0])
	duo.append(["jaralus", 2])
	var casts := 0
	for a in duo:
		for d in duo:
			var b := Logic.combat(team("h", [[a[0], 3, a[1]]]), team("a", [[d[0], 3, d[1]]]))
			for i in b.events.size() - 1:
				var e: Dictionary = b.events[i]
				var nxt: Dictionary = b.events[i + 1]
				if e.type != "cast" or nxt.type != "damage" or nxt.splash:
					continue
				var who: Array = a if e.id == "h0" else d
				var other: Array = d if e.id == "h0" else a
				var atk_type: String = Logic.describe({"line": who[0], "rank": who[1]}).types[0]
				var def_types: Array = Logic.describe({"line": other[0], "rank": other[1]}).types
				casts += 1
				var want: float = Logic.matchup(atk_type, def_types).multiplier
				check(nxt.affinity == want, "%s→%s: simulare %s, tabel %s" % [who[0], other[0], str(nxt.affinity), str(want)])
	check(casts > 100, "perechi verificate: %d" % casts)


# ───────────────────────── obiecte (pasul 06) ─────────────────────────

## PV-ul fiecărui actor după primele `upto` evenimente (daunele scad, vindecările cresc).
func hp_after(b: Dictionary, upto: int) -> Dictionary:
	var hp := {}
	for a in b.actors:
		hp[a.id] = a.hp
	for i in upto:
		var e: Dictionary = b.events[i]
		if e.type == "damage":
			hp[e.id] -= int(e.amount)
		elif e.type == "heal":
			hp[e.id] += int(e.amount)
	return hp


func test_item_oran_heals_once_at_threshold_and_resets_next_round() -> void:
	var s := blank()
	put(s, "board", 3, "coralici", 0, "boaba")
	var uses: Array = []
	for round_no in 2:
		check(Logic.begin_battle(s, team("a", [["spinoc", 3]])).ok, "runda %d: luptă" % round_no)
		var b: Dictionary = s.battle
		var uid: String = s.board[3].id
		var items: Array = b.events.filter(func(e): return e.type == "item")
		eq(items.size(), 1, "runda %d: Oran se declanșează o singură dată pe luptă" % round_no)
		var at: int = b.events.find(items[0])
		var dmg: Dictionary = b.events[at - 1]
		eq([dmg.type, dmg.id], ["damage", uid], "Oran urmează imediat loviturii care a trecut pragul")
		var before: int = hp_after(b, at - 1)[uid]
		var after: int = hp_after(b, at)[uid]
		check(before > 330 and after <= 330, "PV %d → %d traversează pragul de 50%% din 660" % [before, after])
		var heal: Dictionary = b.events[at + 1]
		eq([heal.type, heal.cause, heal.amount], ["heal", "item", Logic.jsround(660 * 0.22)], "vindecare de 22% din PV maximi")
		eq(Logic.jsround(660 * 0.22), 145, "exemplu: 22% din 660 = 145,2 → 145")
		eq(hp_after(b, at + 2)[uid], after + 145, "PV crește exact cu vindecarea")
		var dipped := false
		for i in range(at + 2, b.events.size()):
			if b.events[i].type == "damage" and b.events[i].id == uid:
				var hp_i: int = hp_after(b, i + 1)[uid]
				dipped = dipped or (hp_i <= 330 and hp_i > 0)
		check(dipped, "runda %d: unitatea coboară din nou sub prag fără a doua vindecare" % round_no)
		uses.append(at)
		Logic.finish_battle(s)
		eq(s.board[3].item, "boaba", "obiectul rămâne echipat după luptă")
		check(not s.board[3].has("itemUsed"), "starea „folosit” nu trăiește în unitate, ci în actorul luptei")
		if s.phase == "result":
			Logic.advance(s)
	eq(uses[1], uses[0], "runda următoare, aceleași formații: Oran se activează din nou, la același eveniment")
	var plain := Logic.combat(team("h", [["coralici", 3]]), team("a", [["spinoc", 3]]))
	eq(count_type(plain, "item"), 0, "fără obiect nu apare `item`")


func test_item_leftovers_periodic_heal() -> void:
	var b := check_fight(team("h", [["bursucel", 3, 0, "roua"]]), team("a", [["jaralus", 3]]), "roua")
	var heals: Array = []
	for i in b.events.size():
		var e: Dictionary = b.events[i]
		if e.type == "heal" and e.cause == "item":
			var missing: int = 740 - hp_after(b, i).h0
			eq([e.t % 24, e.amount], [0, mini(30, missing)], "vindecare la t=%d: 4%% din 740 = 30, limitat la PV lipsă" % e.t)
			heals.append(e.t)
	check(heals.size() >= 2, "cel puțin două vindecări periodice: %s" % str(heals))
	eq(Logic.jsround(740 * 0.04), 30, "4% din 740 PV = 29,6 → 30")
	eq(Logic.items.roua.effect.every, 24, "interval: 24 ticuri = 2,4 s")


func test_item_charcoal_boosts_only_fire_abilities() -> void:
	var plain := check_fight(team("h", [["jaralus", 3]]), team("a", [["musciel", 3]]), "foc simplu")
	var boosted := check_fight(team("h", [["jaralus", 3, 0, "taciune"]]), team("a", [["musciel", 3]]), "foc cu Tăciune")
	var p = first_cast_damage(plain, "h0")
	var q = first_cast_damage(boosted, "h0")
	eq(p.affinity, 1.3, "Jar → Mugur/Venin ×1,3")
	eq([p.amount, q.amount], [Logic.jsround(145.0 * 1.3), Logic.jsround(145.0 * 1.24 * 1.3)], "putere 145 × 1,3; cu Tăciune ×1,24")
	eq([p.amount, q.amount], [189, 234], "valorile exacte: 188,5 → 189 și 233,7 → 234")
	var bp: Array = plain.events.filter(func(e): return e.type == "damage" and e.source == "h0" and e.affinity == 1.0)
	var bq: Array = boosted.events.filter(func(e): return e.type == "damage" and e.source == "h0" and e.affinity == 1.0)
	eq(bq[0].amount, bp[0].amount, "atacul de bază neschimbat de Tăciune")
	var water = first_cast_damage(check_fight(team("h", [["coralici", 3, 0, "taciune"]]), team("a", [["jaralus", 3]]), "apă cu Tăciune"), "h0")
	eq(water.amount, Logic.jsround(105.0 * 1.3), "Tăciune nu influențează abilitatea de Val")
	var mystic = first_cast_damage(check_fight(team("h", [["coralici", 3, 0, "perla"]]), team("a", [["jaralus", 3]]), "apă cu Mystic"), "h0")
	eq(mystic.amount, Logic.jsround(105.0 * 1.24 * 1.3), "Perlă de Mare: +24% la abilitățile de Val")


func test_item_quick_claw_shortens_interval() -> void:
	var gaps := {}
	for item in [null, "gheara"]:
		var b := check_fight(team("h", [["jaralus", 3, 0, item]]), team("a", [["spinoc", 3]]), "interval " + str(item))
		var last := -1
		var diffs: Array = []
		for e in b.events:
			if e.get("id") == "h0" and e.type == "move":
				last = -1
			elif e.get("id") == "h0" and (e.type == "attack" or e.type == "cast"):
				if last >= 0:
					diffs.append(e.t - last)
				last = e.t
		check(diffs.size() >= 5, "destule acțiuni consecutive: %d" % diffs.size())
		gaps["gheara" if item != null else "none"] = diffs
	eq(gaps.none.filter(func(d): return d != 9).size(), 0, "fără obiect: interval constant de 9 ticuri (cadence)")
	eq(gaps.gheara.filter(func(d): return d != 7).size(), 0, "Gheară Iute: jsround(9 × 0,82) = 7 ticuri")
	eq(Logic.jsround(9 * 0.82), 7, "9 × 0,82 = 7,38 → 7")


func test_ability_shield_absorbs_damage() -> void:
	var b := check_fight(team("h", [["coralici", 3]]), team("a", [["spinoc", 3]]), "scut")
	var shield := 0
	var absorbed_total := 0
	var added := 0
	for e in b.events:
		if e.type == "shield" and e.id == "h0":
			eq(e.amount, Logic.jsround(660 * 0.18), "scut = 18% din 660 PV")
			shield += int(e.amount)
			added += int(e.amount)
		elif e.type == "damage" and e.id == "h0":
			eq(e.absorbed, mini(shield, int(e.amount) + int(e.absorbed)), "scutul absorbe întâi: absorbit %d" % e.absorbed)
			shield -= int(e.absorbed)
			absorbed_total += int(e.absorbed)
	check(added > 0 and absorbed_total > 0, "scutul se pune și absoarbe daune (%d adăugat, %d absorbit)" % [added, absorbed_total])
	var final_target: Dictionary = b.final.filter(func(a): return a.id == "h0")[0]
	eq(final_target.shield, shield, "scutul final = adăugat − absorbit")
	eq(Logic.jsround(660 * 0.18), 119, "exemplu: 118,8 → 119")


# ───────────────────────── interfață: inspector și evoluție (pasul 06) ─────────────────────────

## Scena principală cu setul clasic pentru etaloane, într-o limbă fixă și cu setări de test.
func new_scene(lang := "ro") -> Node:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.args = {"lang": lang, "set": "classic", "settings": "user://test-none.cfg"}
	root.add_child(scene)
	scene.set_process(false)
	return scene


func free_scene(scene: Node) -> void:
	root.remove_child(scene)
	scene.free()


func test_inspector_shows_form_types_role_stats_ability_item_and_matchup() -> void:
	var scene := new_scene()
	var text: String = "\n".join(scene.inspector_lines("coralici", 1, 1122, 1122, "boaba", ["jar"]))
	for want in ["Recifon", "★★☆", "forma 2/3", "Tip: Val", "Rol: Gardian", "+18% PV", "cost 1", "cadență 11",
			"Zid de Recif", Logic.abilities.shield.description, "Boabă de Leac", Logic.items.boaba.description,
			Logic.matchup_text("val", ["jar"]), "Slab la: Mugur ×1,3, Fulger ×1,3"]:
		check(text.contains(want), "inspectorul conține „%s”\n%s" % [want, text])
	# Statisticile pe rang vin din aceeași funcție `describe` ca simularea, cu rangul curent marcat.
	for r in 3:
		var d := Logic.describe({"line": "coralici", "rank": r})
		check(text.contains("%s %s %s: PV %d · atac %d · putere %d" % ["▶" if r == 1 else " ", "★".repeat(r + 1), d.name, d.hp, d.attack, d.power]), "rândul rangului %d" % r)
	check(text.contains("PV 1122/1122 · atac 71 · putere 173"), "rândul curent: Recifon")
	# Tipuri duble și formă cu tipuri proprii: Vulcorn este Jar/Vânt, slab la Val, Fulger, Rocă etc. din tabel.
	var zard: String = "\n".join(scene.inspector_lines("jaralus", 2, 1000, 1445, null, ["mugur", "venin"]))
	check(zard.contains("Tip: Jar/Vânt") and zard.contains("Imun la: Lut"), "Vulcorn: două tipuri, imun la Lut\n" + zard)
	check(zard.contains(Logic.matchup_text("jar", ["mugur", "venin"])), "duel contra apărătorului cu două tipuri")
	# Fără țintă (pregătire): profilul ofensiv din tabel.
	var idle: String = "\n".join(scene.inspector_lines("strigafulg", 0, 515, 515, null, []))
	check(idle.contains("Fulger atacă: ×1,3 contra Val/Vânt · ×0,77 contra Mugur/Fulger · ×0 contra Lut"), "profil ofensiv\n" + idle)
	free_scene(scene)


func test_inspector_target_in_combat_uses_same_multiplier_as_floating_damage() -> void:
	var scene := new_scene()
	scene.act_fight(team("a", [["jaralus", 3]]))
	scene._step_playback(5000.0)    # consumă întârzierea de început
	scene._step_playback(60000.0)   # tot jurnalul, fără animații
	var ids: Array = scene.fighters.keys()
	var mine = null
	for v in scene.fighters.values():
		if v.side == "home" and v.has("target"):
			mine = v
	check(mine != null, "o unitate a ta și-a ales o țintă")
	if mine != null:
		var target = scene.fighters[mine.target]
		var d := Logic.describe({"line": scene._fighter_name(mine).to_lower(), "rank": mine.rank})
		var lines: Array = scene.inspector_lines(mine.line, int(mine.rank), 1, int(mine.maxHp), mine.item, target.types)
		check("\n".join(lines).contains(Logic.matchup_text(d.types[0], target.types)), "inspectorul arată duelul de tipuri față de țintă")
	free_scene(scene)


func test_evolution_animation_sound_and_chain() -> void:
	# Evoluție simplă prin cumpărare: animație, sunet, forma se schimbă la mijlocul animației.
	var scene := new_scene()
	set_shop(scene.state, Logic.rules.start.shop)
	scene._refresh_ui()
	scene.act_buy(0)
	eq(scene.evolutions, 0, "prima cumpărare nu evoluează")
	scene.act_buy(1)
	eq(scene.evolutions, 1, "a doua cumpărare pornește o evoluție")
	check(scene.sfx.last_played.has("evolve") and scene.sfx.bank.evolve.get_length() > 0.0, "semnalul sonor de evoluție a fost redat")
	var v: Dictionary = scene.views[scene.state.board[3].id]
	var evo: Array = v.tweens.filter(func(t): return t.kind == "evolve")
	eq(evo.size(), 1, "un pas de animație")
	eq(v.key, "coralici", "până la jumătate se vede forma veche")
	scene._animate(v, evo[0].t0 + evo[0].dur * 0.3)
	eq(v.key, "coralici", "încă forma veche la 30%")
	scene._animate(v, evo[0].t0 + evo[0].dur * 0.6)
	eq(v.key, "recifon", "forma nouă după jumătate")
	scene._animate(v, evo[0].t0 + evo[0].dur * 1.1)
	eq(v.tweens.filter(func(t): return t.kind == "evolve").size(), 0, "animația se încheie")
	eq(v.swap_to, "", "starea de schimb s-a golit")
	free_scene(scene)
	# Lanț: forma intermediară apare între cei doi pași.
	var chain := new_scene()
	var s: Dictionary = chain.state
	s.board.fill(null)
	s.bench.fill(null)
	s.bag = []
	put(s, "bench", 0, "coralici", 1)
	put(s, "bench", 1, "coralici", 1)
	put(s, "bench", 2, "coralici", 0)
	put(s, "bench", 3, "coralici", 0)
	chain._sync_units(false)
	set_shop(s, ["coralici", null, null, null, null])
	chain.act_buy(0)
	eq(chain.evolutions, 1, "lanțul pornește o singură serie de animații")
	var cv: Dictionary = chain.views[s.bench[2].id]
	var steps: Array = cv.tweens.filter(func(t): return t.kind == "evolve")
	eq(steps.size(), 2, "doi pași: Recifon, apoi Atolarh")
	chain._animate(cv, steps[0].t0 + steps[0].dur * 0.6)
	eq(cv.key, "recifon", "întâi forma intermediară")
	chain._animate(cv, steps[1].t0 + steps[1].dur * 0.6)
	eq(cv.key, "atolarh", "apoi forma finală")
	eq(cv.swap_to, "", "starea de schimb s-a golit")
	free_scene(chain)


# ───────────────────────── partida întreagă (pasul 07) ─────────────────────────

const MATCH_SEEDS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 99, 2026]


## Partidă cap-coadă: jucătorul e condus de codul de decizie al unui stil; invariantul stocului după fiecare pas.
func play_match(seed_value: int, style: String) -> Dictionary:
	var s := Logic.create(seed_value)
	var guard := 0
	while s.phase == "planning" and guard < Logic.MAX_ROUNDS:
		guard += 1
		s["style"] = style
		Logic.bot_plan(s, s.round)
		s.erase("style")
		balanced(s, "s%d %s după pregătire" % [seed_value, Logic.contest_round(s.round).label])
		check(Logic.begin_battle(s).ok, "lupta pornește (s%d)" % seed_value)
		balanced(s, "s%d după pregătirea boților" % seed_value)
		Logic.finish_battle(s)
		balanced(s, "s%d după luptă" % seed_value)
		if s.phase == "complete":
			break
		if s.choice != null:
			check(not Logic.advance(s).ok, "avansarea așteaptă alegerea obiectului")
			Logic.choose_reward(s, guard % 3)
		check(Logic.advance(s).ok, "avansare (s%d)" % seed_value)
		balanced(s, "s%d după avansare" % seed_value)
	return s


## Stare de partidă controlată: jucătorul și boții fără unități și fără oferte (boții nu pot cumpăra nimic).
func empty_match(seed_value := 1) -> Dictionary:
	return blank(seed_value)


func places(s: Dictionary) -> Array:
	var out: Array = []
	for p in s.players:
		out.append(s.standings[p.id].place if s.standings.has(p.id) else 0)
	return out


func test_match_full_games_reach_complete_ranking() -> void:
	var styles := ["economie", "reroll", "nivel"]
	var by_style := {}
	for k in MATCH_SEEDS.size():
		var seed_value: int = MATCH_SEEDS[k]
		var s := play_match(seed_value, styles[k % 3])
		eq(s.phase, "complete", "s%d: partida se încheie" % seed_value)
		eq(s.standings.size(), 8, "s%d: clasament complet" % seed_value)
		var got := places(s)
		got.sort()
		eq(got, [1, 2, 3, 4, 5, 6, 7, 8], "s%d: locuri 1–8, fiecare o dată" % seed_value)
		var first: Array = s.players.filter(func(p): return s.standings[p.id].place == 1)
		eq(first.size(), 1, "s%d: un singur câștigător" % seed_value)
		eq(s.result.placement, s.standings[0].place, "s%d: locul jucătorului în rezultat" % seed_value)
		check(s.players[0].hp == 0 or s.standings[0].place == 1, "s%d: jucătorul cu PV > 0 e pe locul 1" % seed_value)
		for p in s.players:
			if s.standings[p.id].place == 1:
				check(p.hp > 0, "s%d: câștigătorul are PV" % seed_value)
		balanced(s, "s%d final" % seed_value)
		# Fiecare participant își dezvoltă o echipă: cel puțin nivelul 5 cu 5 unități pe tablă și o formă evoluată
		# (sau nivelul 7, la stilul care cumpără XP în locul perechilor).
		var peak := {}
		for h in s.history:
			for id in h.teams:
				var t: Dictionary = h.teams[id]
				var p: Array = peak.get(id, [0, 0, 0])
				peak[id] = [maxi(p[0], t.level), maxi(p[1], t.units), maxi(p[2], t.rank)]
				if h.round == 7:   # 3-1: stilurile se văd în aur și nivel
					var style: String = s.seats[id].style if id != 0 else "jucător"
					var acc: Array = by_style.get(style, [0, 0, 0])
					by_style[style] = [acc[0] + t.gold, acc[1] + t.level, acc[2] + 1]
		for id in range(8):
			var p: Array = peak.get(id, [0, 0, 0])
			check(p[0] >= 5 and p[1] >= 5 and (p[2] >= 1 or p[0] >= 7), "s%d: %s își dezvoltă echipa (nivel/tablă/rang maxim %s)" % [seed_value, s.players[id].name, str(p)])
		# Boții s-au comportat după aceleași reguli: plafonul tablei = nivelul.
		for h in s.history:
			for id in h.teams:
				check(h.teams[id].units <= h.teams[id].level, "s%d %s: tablă ≤ nivel" % [seed_value, h.label])
	var avg := func(style: String, i: int) -> float: return float(by_style[style][i]) / by_style[style][2]
	# De la pasul 11 stilul „nivel” păstrează `levelFloor` = 10 aur, deci diferența față de el e mai mică.
	check(avg.call("economie", 0) > avg.call("nivel", 0) + 5 and avg.call("economie", 0) > avg.call("reroll", 0) + 8,
		"economie ține mult aur la 3-1 (%s)" % str(by_style))
	check(avg.call("nivel", 1) > avg.call("economie", 1) and avg.call("nivel", 1) > avg.call("reroll", 1),
		"nivel rapid are cel mai mare nivel la 3-1 (%s)" % str(by_style))
	check(avg.call("reroll", 0) < 10, "reroll cheltuie aproape tot aurul (%s)" % str(by_style))


func test_match_bots_deterministic_from_seed_and_state() -> void:
	var a := play_match(7, "nivel")
	var b := play_match(7, "nivel")
	eq(JSON.stringify(a.history), JSON.stringify(b.history), "aceeași sămânță: aceeași partidă")
	var c := play_match(8, "nivel")
	check(JSON.stringify(a.history) != JSON.stringify(c.history), "altă sămânță: altă partidă")


func test_bots_play_by_player_rules() -> void:
	var s := Logic.create(3)
	for _r in 4:
		Logic.begin_battle(s)
		Logic.finish_battle(s)
		Logic.advance(s)
	for id in s.seats:
		var seat: Dictionary = s.seats[id]
		check(Logic.deployed(seat).size() <= seat.level, "%s: plafon = nivel" % s.players[id].name)
		check(seat.gold >= 0, "%s: aur nenegativ" % s.players[id].name)
		check(seat.bench.size() == Logic.rules.benchSize, "%s: bancă de 9" % s.players[id].name)
	eq(s.seats[1].style, "economie", "Iris: economie")
	eq(s.seats[2].style, "reroll", "Nox: reroll")
	eq(s.seats[3].style, "nivel", "Sora: nivel rapid")
	balanced(s, "după patru runde")


func test_no_automatic_item_gift_anymore() -> void:
	var s := Logic.create(1)
	var bag: Array = s.bag.duplicate()
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	eq(s.choice, null, "nicio alegere după o rundă PvP")
	Logic.advance(s)
	eq(s.bag, bag, "fără cadou automat după 2-1")


func test_neutral_round_and_item_choice() -> void:
	var s := Logic.create(4)
	for _r in 5:
		Logic.begin_battle(s)
		Logic.finish_battle(s)
		Logic.advance(s)
	eq(Logic.contest_round(s.round).label, "2-6", "a șasea rundă")
	check(Logic.is_neutral(s.round), "2-6 e neutră")
	eq(s.opponent.id, -1, "adversarul e runda neutră")
	var streak: int = s.streak
	var bot_bags := {}
	for id in s.seats:
		bot_bags[id] = s.seats[id].bag.size() + Logic.owned(s.seats[id]).filter(func(e): return e.unit.item != null).size()
	var hp_before: Array = s.players.map(func(p): return p.hp)
	Logic.begin_battle(s)
	var neutral_size: int = 2 + Logic.economy.neutral.unitsOverStage   # etapa 2 + unitsOverStage (pasul 11: 2)
	eq(s.battle.actors.filter(func(a): return a.side == "away").size(), neutral_size, "etapa 2: etapă + unitsOverStage unități neutre")
	for a in s.battle.actors:
		if a.side == "away":
			check(String(a.id).begins_with("n-") and a.item == null, "unități neutre, fără obiecte")
	Logic.finish_battle(s)
	eq(s.streak, streak, "runda neutră nu schimbă seria")
	var h: Dictionary = s.history[-1]
	check(h.neutral, "istoricul marchează runda neutră")
	eq(h.fights.size(), 8, "toți opt luptă cu adversarul neutru")
	for f in h.fights:
		eq(f.away, -1, "fiecare luptă e neutră")
		eq(s.players[f.home].hp, maxi(0, hp_before[f.home] - f.homeDamage), "înfrângerea neutră costă PV ca o înfrângere")
	check(s.choice != null and s.choice.options.size() == 3, "trei obiecte de ales")
	var unique := {}
	for o in s.choice.options:
		unique[o] = true
		check(Logic.items.has(o), "obiect existent în date")
	eq(unique.size(), 3, "trei obiecte distincte")
	var r := Logic.advance(s)
	check(not r.ok, "nu se avansează fără alegere")
	check(not Logic.choose_reward(s, 3).ok, "indice în afara celor trei refuzat")
	var picked: String = s.choice.options[1]
	check(Logic.choose_reward(s, 1).ok, "alegerea celui de-al doilea")
	var bag_size: int = s.bag.size()
	check(Logic.advance(s).ok, "avansare după alegere")
	eq(s.bag.size(), bag_size + 1, "un obiect în inventar")
	eq(s.bag[-1], picked, "obiectul ales")
	eq(s.choice, null, "alegerea consumată")
	for id in s.seats:
		if s.players[id].hp > 0:
			var now: int = s.seats[id].bag.size() + Logic.owned(s.seats[id]).filter(func(e): return e.unit.item != null).size()
			eq(now, bot_bags[id] + 1, "%s a primit și el un obiect" % s.players[id].name)
	check(not Logic.is_neutral(s.round), "3-1 e PvP")


func test_empty_board_battle_plays_as_loss() -> void:
	var s := Logic.create(2)
	s.board.fill(null)
	Logic.recount_stock(s)
	var r := Logic.begin_battle(s)
	check(r.ok, "lupta pornește fără unități pe tablă")
	eq(s.battle.winner, "away", "pierdere")
	eq(s.battle.homeAlive, 0, "fără supraviețuitori proprii")
	Logic.finish_battle(s)
	eq(s.phase, "result", "runda se încheie")
	check(s.players[0].hp < 100, "pierzi PV (%d)" % s.players[0].hp)
	eq(s.result.homeDamage, 2 + 2 * 2 + s.battle.awayAlive, "daune = 2 + 2×etapă + supraviețuitori adverși")
	check(Logic.advance(s).ok, "runda următoare")
	balanced(s, "după pierderea fără unități")


func test_elimination_simultaneous_tiebreak_and_three_left() -> void:
	var s := empty_match(1)
	put(s, "board", 3, "coralici")
	# Runda 1: perechi (Tu–Iris), (Nox–Sora), (Mira–Orion), (Vale–Ari); boții n-au nimic, deci remize cu 6 PV fiecare.
	var hp := [100, 50, 4, 6, 6, 10, 3, 3]
	for i in 8:
		s.players[i].hp = hp[i]
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	eq(s.players.map(func(p): return p.hp), [100, 43, 0, 0, 0, 4, 0, 0], "PV după rundă")
	# Departajare: PV brute (Sora și Mira 0, Nox −2, Vale și Ari −3), apoi ID.
	eq(places(s), [0, 0, 6, 4, 5, 0, 7, 8], "locuri pentru cinci eliminați simultan")
	eq(s.phase, "result", "jucătorul continuă")
	balanced(s, "după eliminarea simultană")
	for id in [2, 3, 4, 6, 7]:
		eq(Logic.owned(s.seats[id]).size() + offers_of(s.seats[id]), 0, "%s nu mai ține nimic" % s.players[id].name)
	# Trei rămași: Tu, Iris, Orion → Tu cu primul din rotație, celălalt cu fantoma acestuia.
	Logic.advance(s)
	var pairs := Logic.matchups(s)
	eq(pairs.size(), 2, "două lupte la trei jucători")
	eq(pairs[0].home.id, 0, "jucătorul luptă primul")
	check(pairs[1].ghost, "a doua luptă e cu o fantomă")
	eq(pairs[1].away.id, pairs[0].away.id, "fantoma e copia adversarului jucătorului")
	var ghost_id: int = pairs[0].away.id
	var lone_id: int = pairs[1].home.id
	var ghost_hp: int = s.players[ghost_id].hp
	var lone_hp: int = s.players[lone_id].hp
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	var h: Dictionary = s.history[-1]
	eq(h.fights.size(), 2, "două lupte în istoric")
	eq(h.fights[1].awayDamage, 0, "fantoma nu primește daune")
	eq(s.players[ghost_id].hp, ghost_hp - h.fights[0].awayDamage, "adversarul real pierde doar din lupta cu jucătorul")
	eq(s.players[lone_id].hp, lone_hp - h.fights[1].homeDamage, "botul singur pierde din lupta cu fantoma (remiză 0–0)")


func test_ghost_with_odd_bots_after_player_out() -> void:
	var s := Logic.create(1)
	s.players[0].hp = 0
	s.standings[0] = {"place": 8, "round": 1}
	Logic.eliminate(s, 0)
	var pairs := Logic.matchups(s)
	eq(pairs.size(), 4, "șapte boți: trei perechi + fantomă")
	eq(pairs.filter(func(p): return p.ghost).size(), 1, "o singură fantomă")
	check(pairs[3].ghost and pairs[3].away.id == pairs[0].home.id, "fantoma copiază primul din rotație")
	for p in pairs:
		check(p.home.id != 0 and p.away.id != 0, "jucătorul eliminat nu mai e împerecheat")


func test_two_finalists_and_final_draw() -> void:
	# Doi finaliști, remiză, ambii ajung la 0: câștigă cel cu PV brute mai mari (nu jucătorul din oficiu).
	var s := empty_match(1)
	for i in range(2, 8):
		s.players[i].hp = 0
		s.standings[i] = {"place": 10 - i, "round": 1}
	s.players[0].hp = 5   # remiză 0–0: fiecare pierde 6 PV → brute −1 (Tu) și 0 (Iris)
	s.players[1].hp = 6
	var pairs := Logic.matchups(s)
	eq(pairs.size(), 1, "doi finaliști: o singură luptă")
	check(not pairs[0].ghost, "fără fantomă")
	Logic.begin_battle(s)
	eq(s.battle.winner, null, "remiză (ambele table goale)")
	Logic.finish_battle(s)
	eq(s.players[0].hp, 0, "jucătorul ajunge la 0")
	eq(s.players[1].hp, 0, "Iris ajunge la 0")
	eq(s.standings[1].place, 1, "Iris (PV brute 0 > −1) e pe locul 1")
	eq(s.result.placement, 2, "jucătorul e pe locul 2, nu pe 1 cu 0 PV")
	eq(s.phase, "complete", "partida încheiată")
	# Remiză la final cu PV rămase: partida continuă.
	var t := empty_match(1)
	for i in range(2, 8):
		t.players[i].hp = 0
		t.standings[i] = {"place": 10 - i, "round": 1}
	Logic.begin_battle(t)
	Logic.finish_battle(t)
	eq(t.phase, "result", "remiză cu PV rămase: partida continuă")
	eq(t.standings.size(), 6, "nimeni nou în clasament")
	# Egalitate perfectă la final: decid supraviețuitorii, apoi ID-ul (documentat).
	var u := empty_match(1)
	for i in range(2, 8):
		u.players[i].hp = 0
		u.standings[i] = {"place": 10 - i, "round": 1}
	u.players[0].hp = 5
	u.players[1].hp = 5
	put(u, "board", 3, "coralici")
	u.seats[1].board[3] = {"id": "b1-x", "line": "coralici", "rank": 0, "item": null}
	Logic.recount_stock(u)
	Logic.begin_battle(u)
	Logic.finish_battle(u)
	eq(u.standings.size(), 8 if u.players[0].hp == 0 and u.players[1].hp == 0 else 7 + int(u.phase == "complete"), "clasament coerent")
	if u.players[0].hp == 0 and u.players[1].hp == 0:
		check(u.standings[0].place != u.standings[1].place, "locuri diferite la egalitate")


func test_player_elimination_simulates_to_full_ranking() -> void:
	var s := Logic.create(9)
	s.round = 13
	s.players[0].hp = 1
	s.board.fill(null)
	Logic.recount_stock(s)
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	eq(s.phase, "complete", "partida încheiată pentru jucător")
	eq(s.standings.size(), 8, "restul partidei s-a simulat până la clasamentul complet")
	var got := places(s)
	got.sort()
	eq(got, [1, 2, 3, 4, 5, 6, 7, 8], "locuri 1–8")
	check(s.history.size() > 1, "s-au jucat runde după eliminare (%d)" % s.history.size())
	eq(s.result.placement, s.standings[0].place, "locul jucătorului e cel din clasament")
	check(not Logic.advance(s).ok, "nicio rundă după final")
	balanced(s, "după simularea până la final")


func test_place_eliminated_tiebreak_rules() -> void:
	var s := Logic.create(1)
	var before := {0: 10, 1: 10, 2: 8, 3: 8, 4: 50, 5: 50, 6: 50, 7: 50}
	var taken := {0: 12, 1: 12, 2: 10, 3: 9}
	var left := {0: 1, 1: 2, 2: 0, 3: 0}
	for id in 4:
		s.players[id].hp = 0
	Logic.place_eliminated(s, before, taken, left)
	# PV brute: Tu −2, Iris −2, Nox −2, Sora −1. Sora cel mai bun; între −2 decid supraviețuitorii (Iris 2, Tu 1, Nox 0).
	eq(places(s), [7, 6, 8, 5, 0, 0, 0, 0], "locurile 5–8 după departajare")


func _labels_text(node: Node) -> String:
	var out := ""
	for c in node.find_children("*", "Label", true, false):
		out += c.text + "\n"
	return out


## L3: numele, stilul și locul jucătorilor sunt în sfaturile rândurilor.
func _tips_text(node: Node) -> String:
	var out := ""
	for c in node.find_children("*", "Control", true, false):
		if c.tooltip_text != "":
			out += c.tooltip_text + "\n"
	return out


func test_ui_player_list_end_screen_and_new_game() -> void:
	for lang in ["ro", "en"]:
		_check_player_list_end_screen(lang)


func _check_player_list_end_screen(lang: String) -> void:
	var scene := new_scene(lang)
	var s: Dictionary = scene.state
	for id in s.seats:
		s.seats[id].board.fill(null)
		s.seats[id].bench.fill(null)
	s.board.fill(null)
	s.bench.fill(null)
	for i in range(2, 8):
		s.players[i].hp = 0
		s.standings[i] = {"place": 10 - i, "round": 1}
	s.players[0].hp = 5
	s.players[1].hp = 6
	Logic.recount_stock(s)
	scene._refresh_ui()
	var list := _tips_text(scene.players_box)
	check(list.contains("#3 · " + tr("eliminat %s") % "2-1"), lang + ": lista arată eliminările cu locul: " + list)
	check(list.contains((tr("  %s · nv %d").split("%d")[0] % tr("economie")).strip_edges()), lang + ": lista arată stilul și nivelul boților: " + list)
	scene.act_fight()
	scene.act_skip()
	eq(scene.result_title.text, tr("Locul %d din %d") % [2, 8], lang + ": ecranul de final arată locul")
	check(scene.result_text.text.contains("1. Iris") and scene.result_text.text.contains("8. Nox"), "clasamentul final complet")
	eq(scene.btn_continue.text, tr("Partidă nouă  ·  Spațiu"), lang + ": buton de partidă nouă")
	list = _tips_text(scene.players_box)
	check(list.contains("#1 · " + tr("câștigător")), lang + ": lista arată câștigătorul")
	scene.act_continue()
	eq(scene.state.phase, "planning", "partida nouă începe în pregătire")
	eq(scene.state.round, 1, "de la prima rundă")
	eq(scene.state.standings.size(), 0, "clasament gol")
	check(not scene.result_panel.visible, "ecranul de final s-a închis")
	eq(Logic.owned(scene.state).size(), 3, "unitățile de start")
	root.remove_child(scene)
	scene.free()


func test_ui_neutral_reward_choice() -> void:
	for lang in ["ro", "en"]:
		_check_neutral_reward_choice(lang)


func _check_neutral_reward_choice(lang: String) -> void:
	var scene := new_scene(lang)
	for _r in 5:
		scene.act_fight()
		scene.act_skip()
		scene.act_continue()
	eq(Logic.contest_round(scene.state.round).label, "2-6", "runda neutră")
	check(scene.phase_label.tooltip_text.contains(tr("Rundă neutră")), lang + ": adversarul afișat: " + scene.phase_label.tooltip_text)
	scene.act_fight()
	scene.act_skip()
	eq(scene.reward_box.get_child_count(), 3, "trei obiecte de ales")
	check(scene.btn_continue.disabled, "continuarea așteaptă alegerea")
	var want: String = scene.state.choice.options[2]
	var bag: int = scene.state.bag.size()
	var gold: int = scene.state.gold
	var income: int = scene.state.result.income.total
	var xp: int = scene.state.xp
	var deadline: float = scene.phase_deadline
	scene._tick_phases(deadline)
	scene._tick_phases(deadline + 60000.0)
	eq(scene.state.phase, "result", "expirarea păstrează rezultatul deschis")
	eq(scene.state.choice.picked, -1, "expirarea nu alege obiectul")
	check(scene.btn_continue.disabled and scene.reward_box.visible, "alegerea rămâne vizibilă și obligatorie")
	check(scene.phase_label.tooltip_text.ends_with(tr("Alege un obiect")), lang + ": așteptarea e afișată")
	scene.act_continue()
	eq(scene.state.gold, gold, "venitul așteaptă alegerea")
	eq(scene.state.bag.size(), bag, "inventarul așteaptă alegerea")
	scene.act_pick_reward(2)
	check(not scene.btn_continue.disabled, "continuarea se deblochează")
	scene.act_continue()
	scene.act_continue()
	eq(scene.state.bag.size(), bag + 1, "obiectul ales intră în inventar")
	eq(scene.state.bag[-1], want, "obiectul ales")
	eq(scene.state.gold, gold + income, "venitul intră o singură dată")
	eq(scene.state.xp, xp + Logic.rules.xpPerRound, "XP intră o singură dată")
	root.remove_child(scene)
	scene.free()


func test_ui_standard_phase_timers() -> void:
	for lang in ["ro", "en"]:
		var scene := new_scene(lang)
		eq(scene.settings.match_mode, "standard", "mod implicit")
		eq(scene._phase_duration(), 30.0, "pregătirea Standard durează 30 s")
		check(scene.phase_label.tooltip_text.contains(tr("%d s rămase") % 30) and scene.time_label.text == "30 s", lang + ": afișează timpul de pregătire")
		var deadline: float = scene.phase_deadline
		scene._tick_phases(deadline - 1.0)
		eq(scene.state.phase, "planning", "pregătirea nu expiră anticipat")
		scene._tick_phases(deadline)
		eq(scene.state.phase, "combat", "lupta începe la expirare")
		scene.act_skip()
		eq(scene._phase_duration(), 5.0, "rezultatul Standard durează 5 s")
		check(scene.phase_label.tooltip_text.contains(tr("%d s rămase") % 5) and scene.time_label.text == "5 s", lang + ": afișează timpul de rezultat")
		var want_gold: int = scene.state.gold + scene.state.result.income.total
		var want_xp: int = scene.state.xp + Logic.rules.xpPerRound
		deadline = scene.phase_deadline
		scene._tick_phases(deadline - 1.0)
		eq(scene.state.phase, "result", "rezultatul nu expiră anticipat")
		scene._tick_phases(deadline)
		scene._tick_phases(deadline)
		eq(scene.state.round, 2, "rezultatul avansează la 2-2")
		eq(scene.state.gold, want_gold, "venitul rundei a fost acordat o singură dată")
		eq(scene.state.xp, want_xp, "XP al rundei a fost acordat o singură dată")
		deadline = scene.phase_deadline
		scene._tick_phases(deadline - 1.0)
		scene.act_fight()
		var battle: Dictionary = scene.state.battle
		scene._tick_phases(deadline)
		check(is_same(scene.state.battle, battle), "expirarea nu înlocuiește lupta pornită manual")
		scene.act_skip()
		scene.act_skip()
		eq(scene.match_log.size(), 2, "exact două lupte în două runde")
		free_scene(scene)


func test_ui_training_and_timer_overrides() -> void:
	var scene := new_scene("en")
	scene.args["settings"] = "user://test-match-mode.cfg"
	scene.mode_pick.select(1)
	scene.mode_pick.item_selected.emit(1)
	eq(scene.mode_pick.get_item_text(1), "Training", "opțiunea tradusă în engleză")
	eq(scene.phase_deadline, 0.0, "Antrenamentul oprește ceasul de pregătire")
	scene._tick_phases(Time.get_ticks_msec() + 60000.0)
	eq(scene.state.phase, "planning", "Antrenamentul așteaptă pornirea")
	scene.act_fight()
	scene.act_skip()
	eq(scene.phase_deadline, 0.0, "Antrenamentul nu cronometrează rezultatul")
	scene._tick_phases(Time.get_ticks_msec() + 60000.0)
	eq(scene.state.phase, "result", "Antrenamentul așteaptă continuarea")
	var restart: Node = load("res://scenes/main.tscn").instantiate()
	restart.args = {"lang": "ro", "settings": scene.args.settings}
	root.add_child(restart)
	restart.set_process(false)
	eq(restart.settings.match_mode, "training", "modul se reîncarcă la pornire")
	eq(restart.mode_pick.get_item_text(1), "Antrenament", "opțiunea tradusă în română")
	eq(restart.mode_pick.selected, 1, "selectorul arată modul salvat")
	eq(restart.phase_deadline, 0.0, "modul salvat se aplică de la prima pregătire")
	restart.args["timer"] = "12"
	restart.args["result-timer"] = "0"
	eq(restart._phase_duration(), 12.0, "--timer suprascrie Antrenamentul")
	restart.act_fight()
	restart.act_skip()
	eq(restart.phase_deadline, 0.0, "--result-timer=0 păstrează rezultatul manual")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scene.args.settings))
	free_scene(restart)
	free_scene(scene)


## Pasul 10: fiecare hexagon și loc din bancă se nimerește la clic și se vede; motivele de indisponibilitate;
## cu o unitate aleasă, hexagonul gol de sub cursor nu e „furat” de modelul altei unități; setările se salvează.
func test_ui_targeting_reasons_and_settings() -> void:
	for lang in ["ro", "en"]:
		_check_targeting_reasons_and_settings(lang)


func test_shop_preview_matches_board_bench_chain_and_blockers() -> void:
	var scene := new_scene("en")
	var s := blank()
	scene.state = s
	put(s, "board", 3, "coralici")
	put(s, "bench", 0, "coralici")
	put(s, "bench", 1, "coralici", 1)
	put(s, "bench", 2, "coralici", 1)
	for i in range(3, s.bench.size()):
		put(s, "bench", i, "musciel")
	set_shop(s, ["coralici", "jaralus", null, null, null])
	scene._refresh_ui()
	var snapshot := s.duplicate(true)
	scene._select_offer(0)
	eq(s, snapshot, "inspectorul doar citește starea")
	check(scene.offer_progress.text.contains("2/3") and scene.offer_progress.text.contains(tr("Atolarh")),
		"doar copiile ★ de pe tablă și bancă, iar previzualizarea ajunge la forma a treia")
	check(not scene.cards[0].btn.disabled and scene.offer_progress.text.contains("Bench is full"),
		"evoluția rămâne cumpărabilă cu banca plină")
	assert_no_romanian(visible_texts(scene), "inspectorul ofertei în engleză")
	scene._select_offer(1)
	check(scene.offer_panel.visible and scene.cards[1].btn.disabled and scene.offer_progress.text.contains("Bench is full"),
		"fără evoluție, oferta se inspectează și cumpărarea e blocată")
	s.gold = 0
	scene._refresh_ui()
	scene._select_offer(0)
	check(scene.cards[0].btn.disabled and scene.offer_progress.text.contains("Missing 1"),
		"aur insuficient la oferta cu evoluție")
	s.gold = 8
	scene._refresh_ui()
	scene.act_buy(0)
	eq(s.board[3].rank, 2, "rangul cumpărat coincide cu previzualizarea")
	check(not scene.offer_panel.visible, "oferta consumată dispare din inspector")
	free_scene(scene)


func test_shop_xp_preview_matches_engine_and_max_level() -> void:
	var scene := new_scene("en")
	var s: Dictionary = scene.state
	for level in range(Logic.rules.startingLevel, Logic.rules.maximumLevel):
		for xp in [0, 1, int(Logic.rules.levelXp[str(level)]) - 1]:
			s.level = level
			s.xp = xp
			s.gold = 100
			var preview := Logic.next_level_purchase(s)
			var copy := s.duplicate(true)
			while copy.level == level:
				Logic.buy_xp(copy)
			eq(preview.gold, s.gold - copy.gold, "costul coincide cu pachetele XP plătite până la prag")
			eq(preview.level, copy.level, "nivelul prognozat coincide")
	s.level = 3
	s.xp = 0
	s.gold = 4
	scene._refresh_ui()
	check(scene.xp_forecast.get_parsed_text().contains("Level 4 · 8 gold") and scene.xp_forecast.get_parsed_text().contains("Need 4 more gold")
		and scene.xp_forecast.get_parsed_text().contains("3 → 4") and not scene.btn_xp.disabled,
		"cost total, diferență, plafon, șanse și XP parțial încă accesibil")
	check(scene.xp_forecast.get_parsed_text().contains("Lv. 3 · 1: 75% · 2: 25% · 3: 0%")
		and scene.xp_forecast.get_parsed_text().contains("Lv. 4 · 1: 60% · 2: 30% · 3: 10%"),
		"șansele pe cost la nivelul curent și la următorul nivel")
	s.level = Logic.rules.maximumLevel
	scene._refresh_ui()
	eq(Logic.next_level_purchase(s), {}, "plafonul final nu are următorul prag")
	check(scene.btn_xp.disabled and scene.xp_forecast.get_parsed_text().contains("Max level")
		and scene.xp_forecast.get_parsed_text().contains("Lv. 9 · ") and scene.xp_forecast.get_parsed_text().count("Lv. ") == 1,
		"nivelul maxim păstrează doar informațiile curente")
	free_scene(scene)


func _check_targeting_reasons_and_settings(lang: String) -> void:
	var scene := new_scene(lang)
	scene.args["settings"] = "user://test-settings.cfg"
	var errs: Array = scene.targeting_errors()
	eq(errs.size(), 0, "țintire exactă pe toate locurile: " + str(errs.slice(0, 3)))
	var s: Dictionary = scene.state
	var v = scene.views.values()[0]
	scene.selected = v
	var empty := -1
	for slot in Logic.side_size:
		if s.board[slot] == null:
			empty = slot
			break
	var p: Vector2 = scene.camera.unproject_position(scene.tile_pos(Logic.home_tile(empty)))
	eq(scene._unit_at(p), null, "cu o unitate aleasă, hexagonul gol rămâne ținta")
	scene.selected = null
	s.gold = 0
	scene._refresh_ui()
	check(scene.buy_block_reason(0).begins_with(tr("Lipsesc %d ●").split(" %d")[0]), lang + ": motiv la cumpărare: " + scene.buy_block_reason(0))
	check(scene.xp_block_reason().contains(tr("XP: lipsesc %d ●").split(" %d")[0]), lang + ": motiv la XP: " + scene.xp_block_reason())
	check(scene.econ_reason.text != "" and scene.btn_xp.tooltip_text.contains(scene.xp_block_reason()), "motivul e în sfatul butonului (L3)")
	check(scene.cards[0].why.text != "", "motivul se vede pe carte")
	s.gold = 50
	for i in s.bench.size():
		if s.bench[i] == null:
			s.bench[i] = Logic.make_unit(s, "strigafulg")
	s.shop[0] = "jaralus" if not Logic.will_evolve(s, "jaralus") else "musciel"
	if not Logic.will_evolve(s, s.shop[0]):
		eq(scene.buy_block_reason(0), tr("Banca e plină"), "banca plină")
	scene.act_fight()
	eq(scene.buy_block_reason(1), tr("Doar în pregătire"), "în luptă magazinul e închis")
	eq(scene.fight_note(), tr("lupta e în curs"), "nota butonului de luptă")
	scene.settings.merge({"volume": 0.3, "window": 2, "effects": 0.25, "language": lang}, true)
	scene._save_settings()
	scene.settings = {"volume": 1.0, "window": 0, "effects": 1.0, "language": "xx"}
	scene._load_settings()
	eq(scene.settings.volume, 0.3, "volumul citit înapoi")
	eq(scene.settings.window, 2, "fereastra citită înapoi")
	eq(scene.fx_level, 0.25, "intensitatea efectelor aplicată")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test-settings.cfg"))
	root.remove_child(scene)
	scene.free()


# ───────────────────────── balans (pasul 11) ─────────────────────────

func test_start_shop_drawn_like_bots() -> void:
	eq(Logic.economy.match.startShop, "drawn", "jocul pornește cu magazinul tras din stoc")
	var differs := 0
	for seed_value in range(1, 31):
		var s := Logic.create(seed_value)
		eq(offers_of(s), 5, "s%d: cinci oferte la start" % seed_value)
		balanced(s, "s%d: start cu magazin tras" % seed_value)
		differs += int(s.shop != Logic.rules.start.shop)
		var again := Logic.create(seed_value)
		eq(again.shop, s.shop, "s%d: aceeași sămânță, același magazin de start" % seed_value)
	check(differs >= 25, "magazinul de start nu mai e cel fix al etalonului (%d/30 diferite)" % differs)
	Logic.economy.match.realBots = false
	var oracle := Logic.create(1)
	Logic.economy.match.realBots = true
	eq(oracle.shop, Logic.rules.start.shop, "modul de comparație cu oracolul păstrează magazinul fix")
	Logic.economy.match.startShop = "fixed"
	var fixed := Logic.create(1)
	Logic.economy.match.startShop = "drawn"
	eq(fixed.shop, Logic.rules.start.shop, "startShop = fixed păstrează magazinul etalonului")
	balanced(fixed, "magazin fix cu boți")


func test_turn_order_rotates_with_round() -> void:
	var s := Logic.create(1)
	var ids := [0, 1, 2, 3, 4, 5, 6, 7]
	var firsts := {}
	for r in range(1, 9):
		s.round = r
		var order := Logic.turn_order(s, ids)
		eq(order.size(), 8, "runda %d: toți participanții" % r)
		var sorted_order := order.duplicate()
		sorted_order.sort()
		eq(sorted_order, ids, "runda %d: fiecare o singură dată" % r)
		firsts[order[0]] = true
	eq(firsts.size(), 8, "în opt runde fiecare trage o dată primul")
	# Partida rămâne corectă: stocul echilibrat după avansări în ordinea rotită.
	var m := Logic.create(5)
	for _i in 4:
		play_round(m)
		balanced(m, "runda %d, ordine rotită" % m.round)


func test_neutral_team_size_and_rank_from_data() -> void:
	var cfg: Dictionary = Logic.economy.neutral
	for r in [6, 12, 18, 24]:
		var stage: int = Logic.contest_round(r).stage
		eq(Logic.neutral_team(r).size(), mini(9, stage + cfg.unitsOverStage), "runda %d: etapă + %d unități" % [r, cfg.unitsOverStage])
	var plain := Logic.neutral_team(18)
	cfg.rankBonus = 5
	var boosted := Logic.neutral_team(18)
	cfg.rankBonus = 0
	for i in plain.size():
		var forms: int = Logic.species[boosted[i].unit.line].forms.size()
		eq(boosted[i].unit.rank, forms - 1, "rangBonus mare: forma maximă a familiei, nu peste")
		check(boosted[i].unit.item == null, "neutrii nu au obiecte")


func test_bot_style_values_come_from_data() -> void:
	var s := blank(1)
	var seat: Dictionary = s.seats[2]   # reroll
	eq(seat.style, "reroll", "locul 2 joacă reroll")
	var st: Dictionary = Logic.economy.bots.reroll
	eq(Logic.bot_level_cap(seat, 7), 3 + st.levelCapOffset, "plafonul de nivel = etapă + levelCapOffset")
	seat.gold = 37
	eq(Logic.bot_reserve(seat, 7), mini(st.reserveMax, 30), "rezerva reroll = dobânda până la reserveMax")
	eq(Logic.bot_reroll_floor(seat, 7), Logic.bot_reserve(seat, 7) + st.rerollKeep, "pragul de reroll = rezervă + rerollKeep")
	var lv: Dictionary = s.seats[3]   # nivel
	eq(lv.style, "nivel", "locul 3 joacă nivel")
	lv.level = Logic.economy.bots.nivel.rerollFromLevel - 1
	eq(Logic.bot_reroll_floor(lv, 7), 999, "nivel nu dă reroll sub rerollFromLevel")
	lv.level += 1
	eq(Logic.bot_reroll_floor(lv, 7), Logic.economy.bots.nivel.rerollAbove, "nivel dă reroll de la rerollFromLevel")


func test_bot_locks_shop_with_unaffordable_pairs() -> void:
	var s := blank(1)
	var seat: Dictionary = s.seats[1]
	seat.board[3] = Logic.make_unit(seat, "strigafulg")
	seat.board[4] = Logic.make_unit(seat, "bursucel")
	Logic.recount_stock(s)
	Logic.release_offers(seat)
	for i in 2:
		seat.shop[i] = ["strigafulg", "bursucel"][i]
		s.pool[seat.shop[i]] -= 1
	seat.gold = 1   # nu-și permite nicio pereche
	Logic.bot_plan(seat, 3)
	check(seat.locked, "botul blochează magazinul cu %d perechi neplătite" % Logic.economy.bots.economie.lockPairs)
	eq(seat.get("locks", 0), 1, "blocarea e numărată")
	balanced(s, "după blocare")
	var offers: Array = seat.shop.duplicate()
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	if s.phase == "result":
		if s.choice != null:
			Logic.choose_reward(s, 0)
		Logic.advance(s)
		eq(seat.shop, offers, "ofertele blocate rămân la runda următoare")
		check(not seat.locked, "blocarea se consumă")
		balanced(s, "după avansare cu magazin blocat")


func test_bot_sells_loners_for_composition() -> void:
	var s := blank(1)
	var seat: Dictionary = s.seats[1]
	var st: Dictionary = Logic.economy.bots.economie
	var round_no: int = (st.sellFromStage - 2) * 6 + 1   # prima rundă a etapei sellFromStage
	seat.level = 5
	for i in 5:
		seat.board[Logic.FRONT_SLOTS[i]] = Logic.make_unit(seat, "spinoc")
	var loner := Logic.make_unit(seat, "musciel")
	seat.bench[0] = loner
	var pair_a := Logic.make_unit(seat, "coralici")
	var pair_b := Logic.make_unit(seat, "coralici")
	seat.bench[1] = pair_a
	seat.bench[2] = pair_b
	Logic.recount_stock(s)
	Logic.release_offers(seat)
	seat.gold = 0
	Logic.bot_plan(seat, round_no)
	check(Logic.get_unit(seat, loner.id) == null, "unitatea singură din bancă e vândută")
	check(Logic.get_unit(seat, pair_a.id) != null and Logic.get_unit(seat, pair_b.id) != null, "perechea rămâne")
	eq(seat.gold, Logic.sell_value(loner), "aurul vânzării rămâne botului")
	balanced(s, "după vânzare")
	# Înainte de sellFromStage, sau pentru o probă cumpărată chiar acum, botul nu vinde.
	var early := blank(1)
	var seat_e: Dictionary = early.seats[1]
	seat_e.bench[0] = Logic.make_unit(seat_e, "musciel")
	Logic.recount_stock(early)
	Logic.release_offers(seat_e)
	Logic.bot_plan(seat_e, 1)
	check(Logic.owned(seat_e).size() == 1, "în etapa 2 nu vinde")
	var fresh := blank(1)
	var seat_f: Dictionary = fresh.seats[1]
	seat_f.level = 5
	for i in 5:
		seat_f.board[Logic.FRONT_SLOTS[i]] = Logic.make_unit(seat_f, "spinoc")
	Logic.recount_stock(fresh)
	Logic.release_offers(seat_f)
	seat_f.shop[0] = "zbarnel"
	fresh.pool.zbarnel -= 1
	seat_f.gold = 60
	Logic.bot_plan(seat_f, round_no)
	var zbarnels := Logic.owned(seat_f).filter(func(e): return e.unit.line == "zbarnel")
	eq(zbarnels.size(), 1, "proba cumpărată în această pregătire nu e vândută")
	balanced(fresh, "după probă")



# ───────────────────────── modele de unități: catalog și clipuri (pasul 08a) ─────────────────────────

const Models := preload("res://scripts/model_catalog.gd")
const FIXTURES := "res://tests/fixtures"


func all_form_keys() -> Array:
	var keys: Array = []
	for line in Logic.species:
		for f in Logic.species[line].forms:
			if not f in keys:
				keys.append(f)
	return keys


## Catalog în care toate formele folosesc modelul de probă riggat, cu harta de animații dată.
func fixture_catalog(anims: Dictionary):
	var forms := {}
	for k in all_form_keys():
		forms[k] = {"model": "rigged.glb", "animations": anims}
	return Models.from_dict({"folder": FIXTURES, "forms": forms})


func errors_contain(errs: Array, parts: Array) -> bool:
	for e in errs:
		if parts.all(func(p): return str(e).contains(p)):
			return true
	return false


func test_models_data_file_is_valid_and_complete() -> void:
	var cat = Models.load_file()
	var keys := all_form_keys()
	eq(keys.size(), 19, "19 de forme în reguli")
	eq(cat.validate(keys), [], "models.json valid: fiecare formă are fișier existent")
	for k in keys:
		check(cat.forms.has(k), "forma %s are intrare" % k)
		var b: Dictionary = cat.build(k)
		var own: bool = cat.forms[k].model in ["coralici.glb", "jaralus.glb"]
		check(b.height > 0.8 and b.height < 2.4, "%s: înălțime plauzibilă (%f)" % [k, b.height])
		check((b.player == null) == own, "%s: clipuri reale doar la modelele Quaternius, cele Tripo sunt statice" % k)
		if not own:
			for ev in ["idle", "move", "attack", "cast", "hit", "death"]:
				check(b.clips.has(ev), "%s: clip pentru %s" % [k, ev])
			check(cat.forms[k].has("tint"), "%s: are nuanța elementului" % k)
		b.node.free()


func test_models_validation_reports_clear_errors() -> void:
	var keys := ["alpha", "beta"]
	var missing = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "nu_exista.glb"}, "beta": {"model": "rigged.glb"}}})
	check(errors_contain(missing.validate(keys), ["alpha", "nu_exista.glb", "lipsește"]), "fișier lipsă numit în mesaj")
	var no_entry = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb"}}})
	check(errors_contain(no_entry.validate(keys), ["beta", "nu are intrare"]), "formă fără intrare")
	var bad_clip = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "animations": {"attack": "lovitura"}}, "beta": {"model": "rigged.glb"}}})
	var errs: Array = bad_clip.validate(keys)
	check(errors_contain(errs, ["alpha", "lovitura", "attack", "idle"]), "clip inexistent, cu lista clipurilor din fișier: %s" % str(errs))
	var bad_event = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "animations": {"salt": "idle"}}, "beta": {"model": "rigged.glb"}}})
	check(errors_contain(bad_event.validate(keys), ["alpha", "eveniment", "salt"]), "eveniment necunoscut")
	var bad_fmt = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.png"}, "beta": {"model": "rigged.glb", "scale": -1, "offset": [1, 2]}}})
	var fe: Array = bad_fmt.validate(keys)
	check(errors_contain(fe, ["alpha", "format"]), "format neacceptat")
	check(errors_contain(fe, ["beta", "scale"]) and errors_contain(fe, ["beta", "offset"]), "scară și decalaj greșite")
	var fine = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb"}, "beta": {"model": "rigged.glb"}}})
	eq(fine.validate(keys), [], "date corecte: nicio eroare")
	var broken = Models.load_file("res://tests/fixtures/nu_exista.json")
	check(errors_contain(broken.validate(keys), ["nu_exista.json"]), "fișier de date lipsă")


## G5: câmpul `attachments` (accesorii pe familie): validarea, atașarea de os și de rădăcină, conversia din cadrul jocului.
func test_models_attachments_validation_reports_clear_errors() -> void:
	var piece := "res://models/acc/musciel.glb"
	var keys := ["alpha"]
	var good = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "attachments": [{"file": piece, "bone": "spine", "offset": [0, 1, 0], "rotation": [0, 90, 0], "scale": 1.5}]}}})
	eq(good.validate(keys), [], "atașament corect: nicio eroare")
	var root_piece = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "attachments": [{"file": piece}]}}})
	eq(root_piece.validate(keys), [], "fără os: atașat de rădăcină, valid")
	var not_list = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "attachments": {"file": piece}}}})
	check(errors_contain(not_list.validate(keys), ["alpha", "attachments", "listă"]), "attachments nu e listă")
	var bad = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "attachments": [
		{"file": "acc/nu_exista.glb"}, {"bone": "spine"}, {"file": piece, "bone": "coada"}, {"file": piece, "offset": [1, 2]},
		{"file": piece, "scale": 0}, {"file": piece, "bone": "spine", "node": "x"}, {"file": piece, "culoare": 1}, {"file": "acc/x.png"}, 5]}}})
	var errs: Array = bad.validate(keys)
	check(errors_contain(errs, ["atașamentul 1", "nu_exista.glb", "lipsește"]), "fișier lipsă: %s" % str(errs))
	check(errors_contain(errs, ["atașamentul 2", "'file' lipsește"]), "câmpul file lipsește")
	check(errors_contain(errs, ["atașamentul 3", "coada", "spine"]), "os inexistent, cu lista oaselor")
	check(errors_contain(errs, ["atașamentul 4", "offset"]), "offset greșit")
	check(errors_contain(errs, ["atașamentul 5", "scale"]), "scală nepozitivă")
	check(errors_contain(errs, ["atașamentul 6", "se exclud"]), "bone și node împreună")
	check(errors_contain(errs, ["atașamentul 7", "culoare", "necunoscut"]), "câmp necunoscut")
	check(errors_contain(errs, ["atașamentul 8", "format"]), "format neacceptat")
	check(errors_contain(errs, ["atașamentul 9", "obiect"]), "intrare care nu e obiect")
	var static_bone = Models.from_dict({"folder": "res://models/acc", "forms": {"alpha": {"model": "musciel.glb", "attachments": [{"file": piece, "bone": "Body"}]}}})
	check(errors_contain(static_bone.validate(keys), ["atașamentul 1", "nu are schelet"]), "os cerut de un model fără schelet")
	var bad_node = Models.from_dict({"folder": FIXTURES, "forms": {"alpha": {"model": "rigged.glb", "attachments": [{"file": piece, "node": "nu_exista"}]}}})
	check(errors_contain(bad_node.validate(keys), ["atașamentul 1", "nodul 'nu_exista'"]), "nod inexistent")


func test_models_attachments_follow_bone_and_convert_game_frame() -> void:
	var piece := "res://models/acc/musciel.glb"
	var cat = Models.from_dict({"folder": FIXTURES, "forms": {
		"bone": {"model": "rigged.glb", "scale": 2.0, "rotationY": 180, "attachments": [{"file": piece, "bone": "spine", "offset": [0, 1, 0.5], "scale": 1.5}]},
		"root": {"model": "rigged.glb", "scale": 1.0, "attachments": [{"file": piece, "offset": [0, 2, 0]}]}}})
	var b: Dictionary = cat.build("bone")
	var skel: Skeleton3D = b.node.find_children("*", "Skeleton3D", true, false)[0]
	var attach := skel.find_children("*", "BoneAttachment3D", false, false)
	eq(attach.size(), 1, "un BoneAttachment3D sub schelet")
	eq(attach[0].bone_name, "spine", "atașat de osul cerut")
	var acc: Node3D = attach[0].get_child(0)
	check(acc.has_meta("accessory"), "accesoriul e marcat")
	# Cadrul jocului: rotationY 180 și scara 2 din formă se anulează: decalajul de 1 în sus devine 0,5 în model, iar z se oglindește.
	check(is_equal_approx(acc.position.y, 0.5) and is_equal_approx(acc.position.z, -0.25), "decalaj convertit în cadrul modelului: %s" % str(acc.position))
	check(is_equal_approx(acc.basis.get_scale().x, 0.75), "scala 1,5 împărțită la scara formei 2: %f" % acc.basis.get_scale().x)
	b.node.free()
	var r: Dictionary = cat.build("root")
	var direct: Array = r.node.find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("accessory"))
	eq(direct.size(), 1, "accesoriu de rădăcină")
	check(direct[0].get_parent() is not BoneAttachment3D, "fără os: copil direct al modelului")
	r.node.free()


func test_models_every_form_has_an_accessory() -> void:
	var cat = Models.load_file()
	var bare := []
	for k in cat.forms:
		var list = cat.forms[k].get("attachments", [])
		if typeof(list) != TYPE_ARRAY or list.is_empty():
			bare.append(k)
	eq(bare, [], "toate formele au cel puțin un accesoriu (G5)")
	eq(cat.forms.size(), 43, "43 de forme în models.json (31 + 12 din T8)")
	var files := {}
	for k in cat.forms:
		for a in cat.forms[k].attachments:
			files[a.file] = true
	eq(files.size(), 43, "câte un fișier de accesoriu pe formă")


func test_models_rigged_fixture_loads_with_clips_and_autofit() -> void:
	var cat = fixture_catalog({"idle": "idle", "attack": "attack", "death": "death"})
	eq(cat.validate(all_form_keys()), [], "modelul de probă trece validarea")
	var b: Dictionary = cat.build("coralici")
	check(b.player is AnimationPlayer, "modelul are AnimationPlayer")
	eq(b.clips, {"idle": "idle", "attack": "attack", "death": "death"}, "clipurile mapate")
	for n in ["idle", "attack", "death"]:
		check(b.player.has_animation(n), "clipul %s din fișier" % n)
	eq(b.player.get_animation("idle").loop_mode, Animation.LOOP_LINEAR, "idle se repetă")
	eq(b.player.get_animation("attack").loop_mode, Animation.LOOP_NONE, "atacul rulează o dată")
	var skel: Array = b.node.find_children("*", "Skeleton3D", true, false)
	eq(skel.size(), 1, "un Skeleton3D")
	eq(skel[0].get_bone_count(), 2, "două oase")
	check(absf(b.height - 1.6) < 0.01, "încadrare automată: înălțimea țintă 1,6 (obținut %f)" % b.height)
	var wrap: Node3D = b.node.get_child(0)
	check(absf(wrap.scale.x - 0.8) < 0.01, "scara calculată din bounding box (2 → 1,6)")
	check(absf(wrap.position.y) < 0.001, "originea la tălpi")
	b.node.free()
	# Scară, decalaj, rotație și înălțimea barelor din date.
	var manual = Models.from_dict({"folder": FIXTURES, "forms": {"a": {"model": "rigged.glb", "scale": 0.5, "ground": false, "offset": [0, 0.5, 0], "rotationY": 90, "barHeight": 3.0}}})
	var m: Dictionary = manual.build("a")
	var mw: Node3D = m.node.get_child(0)
	check(absf(mw.scale.x - 0.5) < 0.001 and absf(mw.position.y - 0.5) < 0.001, "scara și decalajul explicite")
	check(absf(mw.rotation.y - PI / 2) < 0.001, "rotația din date")
	eq(m.height, 3.0, "barHeight din date")
	eq(m.clips, {}, "fără animații cerute: niciun clip")
	check(m.player == null, "fără animații cerute: nu se folosește playerul")
	m.node.free()
	# Un model se încadrează și după lățime.
	var wide = Models.from_dict({"folder": FIXTURES, "fit": {"height": 10.0, "width": 0.4}, "forms": {"a": {"model": "rigged.glb"}}})
	var w: Dictionary = wide.build("a")
	check(absf(w.node.get_child(0).scale.x - 0.5) < 0.01, "lățimea limitează scara (0,8 → 0,4)")
	w.node.free()


func test_models_tint_multiplies_albedo_and_keeps_shared_scene() -> void:
	var plain = Models.from_dict({"folder": FIXTURES, "forms": {"a": {"model": "rigged.glb"}}})
	var tinted = Models.from_dict({"folder": FIXTURES, "forms": {"a": {"model": "rigged.glb", "tint": "#80ff40"}}})
	var bad = Models.from_dict({"folder": FIXTURES, "forms": {"a": {"model": "rigged.glb", "tint": "verde"}}})
	check(errors_contain(bad.validate(["a"]), ["a", "tint"]), "tint invalid raportat")
	eq(tinted.validate(["a"]), [], "tint valid: nicio eroare")
	var t: Dictionary = tinted.build("a")
	var meshes: Array = t.node.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() > 0, "modelul de probă are plasă")
	for mi in meshes:
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.get_surface_override_material(i)
			check(m is BaseMaterial3D and m.albedo_color.is_equal_approx(Color.html("#80ff40") * (mi.mesh.surface_get_material(i).albedo_color if mi.mesh.surface_get_material(i) is BaseMaterial3D else Color.WHITE)), "albedo înmulțit cu nuanța")
	var p: Dictionary = plain.build("a")
	for mi in p.node.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			check(mi.get_surface_override_material(i) == null, "fără tint: nicio suprapunere de material")
	t.node.free()
	p.node.free()


## Parcurge lupta cadru cu cadru; `probe` primește scena după fiecare cadru. Întoarce numărul de cadre.
func run_fight(scene: Node, probe: Callable) -> int:
	scene.act_fight()
	var frames := 0
	while not scene.result_shown and frames < 20000:
		scene._step_playback(1000.0 / 60.0)
		for v in scene.fighters.values():
			if v.anim != null:
				v.anim.player.advance(1.0 / 60.0)   # motorul avansează clipurile în _process, oprit în teste
		probe.call(scene)
		frames += 1
	return frames


func test_models_clip_chosen_per_event_and_fallback_per_missing_clip() -> void:
	# Doar idle, attack și death au clip: cast cade pe attack, hit și move rămân prin transformări.
	var scene := new_scene()
	scene.models = fixture_catalog({"idle": "idle", "attack": "attack", "death": "death"})
	var seen := {"idle": 0, "attack": 0, "death": 0}
	var bad: Array = []
	run_fight(scene, func(s):
		for v in s.fighters.values():
			if v.anim == null:
				bad.append("fără clipuri")
				continue
			var cur: String = v.anim.player.assigned_animation
			seen[cur] = seen.get(cur, 0) + 1
			for tw in v.tweens:
				match tw.kind:
					"lunge":
						if not tw.clip or (cur != "attack" and cur != "death"):
							bad.append("atac/lansare: clip=%s curent=%s" % [str(tw.clip), cur])
					"flinch", "move":
						if tw.clip:
							bad.append("%s n-are clip, dar tween-ul are" % tw.kind)
					"death":
						if not tw.clip or cur != "death":
							bad.append("moarte: clip=%s curent=%s" % [str(tw.clip), cur])
	)
	eq(bad.slice(0, 5), [], "alegerea clipului pe eveniment")
	check(seen.attack > 0 and seen.idle > 0 and seen.death > 0, "toate cele trei clipuri au rulat: %s" % str(seen))
	free_scene(scene)
	# Cu clip pentru fiecare eveniment: hit, move și cast își folosesc clipurile lor.
	var full := new_scene()
	full.models = fixture_catalog({"idle": "idle", "move": "death", "attack": "attack", "cast": "death", "hit": "attack", "death": "death"})
	var got := {"hit": 0, "move": 0}
	run_fight(full, func(s):
		for v in s.fighters.values():
			if v.anim == null or v.dead:
				continue
			for tw in v.tweens:
				if tw.kind == "flinch" and tw.clip and v.anim.player.assigned_animation == "attack":
					got.hit += 1
				if tw.kind == "move" and tw.clip and v.anim.player.assigned_animation == "death":
					got.move += 1
	)
	check(got.hit > 0, "hit își folosește clipul")
	check(got.move > 0, "move își folosește clipul")
	free_scene(full)


## Poza corpului după `k` din durata unei animații, izolată pe o vedere nouă (celelalte animații ale luptei nu se amestecă).
func pose_at(scene: Node, v: Dictionary, tw: Dictionary, k: float) -> Dictionary:
	var probe: Dictionary = scene._spawn_view(v.key, v.side, Vector3.ZERO)
	probe.tweens = [tw.duplicate()]
	scene._animate(probe, tw.t0 + tw.dur * k)
	var pose := {"z": probe.body.position.z, "rx": probe.body.rotation.x}
	probe.root.free()
	return pose


func test_models_without_animations_keep_transform_animation() -> void:
	var scene := new_scene()
	scene.models = fixture_catalog({})   # models.json real are acum cu clipuri (08b): aici e nevoie de modele fără
	var probes := {"lunge": false, "flinch": false, "anim": false}
	run_fight(scene, func(s):
		for v in s.fighters.values():
			probes.anim = probes.anim or v.anim != null
			for tw in v.tweens:
				if tw.get("clip", false):
					probes.anim = true
				if tw.kind == "lunge" and not probes.lunge:
					probes.lunge = true
					var pose := pose_at(s, v, tw, 0.5)
					check(pose.z > 0.3 and pose.rx > 0.1, "fandarea prin transformări")
				elif tw.kind == "flinch" and not probes.flinch:
					probes.flinch = true
					check(pose_at(s, v, tw, 0.25).z < -0.05, "tresărirea prin transformări")
	)
	check(not probes.anim, "modelele fără animations nu au clipuri")
	check(probes.lunge and probes.flinch, "lupta a avut atac și lovitură")
	free_scene(scene)
	# Amestec: doar atacul are clip; tresărirea rămâne prin transformări.
	var mixed := new_scene()
	mixed.models = fixture_catalog({"attack": "attack"})
	var m := {"lunge": false, "flinch": false}
	run_fight(mixed, func(s):
		for v in s.fighters.values():
			for tw in v.tweens:
				if tw.kind == "lunge" and not m.lunge:
					m.lunge = true
					check(tw.clip, "atacul are clip")
					var pose := pose_at(s, v, tw, 0.5)
					check(absf(pose.z) < 0.001 and absf(pose.rx) < 0.001, "fără fandare prin transformări când clipul atacă")
				elif tw.kind == "flinch" and not m.flinch:
					m.flinch = true
					check(not tw.clip, "lovitura nu are clip")
					check(pose_at(s, v, tw, 0.25).z < -0.05, "tresărire prin transformări în amestec")
	)
	check(m.lunge and m.flinch, "amestec: atac cu clip și tresărire prin transformări")
	free_scene(mixed)


func test_models_clips_same_final_state_at_1x_4x_and_skip() -> void:
	var results: Array = []
	for mode in ["base", "1", "4", "skip"]:
		var scene := new_scene()
		if mode != "base":
			scene.models = fixture_catalog({"idle": "idle", "attack": "attack", "death": "death"})
		if mode == "4":
			scene.speed = 4.0
		scene.act_fight()
		if mode == "skip":
			scene.act_skip()
		else:
			var speed_ok := true
			var frames := 0
			while not scene.result_shown and frames < 20000:
				scene._step_playback(1000.0 / 60.0)
				for v in scene.fighters.values():
					if v.anim != null:
						v.anim.player.advance(1.0 / 60.0)
				if frames == 30 and mode != "base":
					for v in scene.fighters.values():
						scene._drive_clips(v, Time.get_ticks_msec())
						speed_ok = speed_ok and v.anim != null and v.anim.player.speed_scale == scene.speed
				frames += 1
			if mode != "base":
				check(speed_ok, mode + ": clipurile rulează cu viteza redării")
		check(scene.result_shown, mode + ": rezultatul apare")
		var shown := {}
		for id in scene.fighters:
			var v: Dictionary = scene.fighters[id]
			shown[id] = [v.hp, v.shield, v.tile, v.dead]
			if mode == "skip" and v.dead:
				eq(v.anim.player.assigned_animation, "death", "sărit: unitatea moartă rămâne în clipul de moarte")
		var want := {}
		for f in scene.state.battle.final:
			want[f.id] = [f.hp, f.shield, f.tile, f.hp <= 0]
		eq(JSON.stringify(shown), JSON.stringify(want), mode + ": starea finală a ecranului = a simulării")
		results.append([mode, JSON.stringify([scene.state.result, scene.state.players, scene.state.battle.final])])
		free_scene(scene)
	for r in results:
		eq(r[1], results[0][1], "modul %s: aceeași stare finală ca modelele fără clipuri" % r[0])


## Pasul 01c: fiecare formă are un nume afișat și o mișcare proprii; numele nu se repetă între forme; `describe` le citește din date.
func test_names_every_form_has_unique_name_and_move() -> void:
	var seen_names := {}
	var seen_moves := {}
	for line in Logic.species:
		var spec: Dictionary = Logic.species[line]
		eq(spec.names.size(), spec.forms.size(), "%s: câte un nume pe formă" % line)
		eq(spec.moves.size(), spec.forms.size(), "%s: câte o mișcare pe formă" % line)
		for r in spec.forms.size():
			var d := Logic.describe({"line": line, "rank": r})
			eq([d.name, d.move], [spec.names[r], spec.moves[r]], "%s forma %d: numele și mișcarea din date" % [line, r])
			eq(Logic.form_name(spec.forms[r]), spec.names[r], "form_name(%s)" % spec.forms[r])
			check(not seen_names.has(d.name), "numele „%s” nu se repetă" % d.name)
			check(not seen_moves.has(d.move), "mișcarea „%s” nu se repetă" % d.move)
			seen_names[d.name] = true
			seen_moves[d.move] = true
	eq(seen_names.size(), 19, "19 de nume de forme")
	for key in Logic.items:
		check(String(Logic.items[key].label) != "", "obiectul %s are nume" % key)


# ───────────────────────── limba interfeței (i18n) ─────────────────────────

const RO_CHARS := "ăâîșțşţĂÂÎȘȚ"
const RO_WORDS := ["aur", "tabla", "banca", "lupta", "nivel", "obiect", "obiecte", "unitate", "unitati", "setari", "fereastra", "adversar",
	"castigator", "eliminat", "vandut", "stoc", "sanse", "magazin", "pregatire", "runda", "etapa", "viteza", "inventar", "jucatori", "oferta",
	"ofertele", "echipa", "echipezi", "alege", "poti", "pierzi", "ai", "tinta", "rang", "forma", "slab", "gol", "doar", "din"]


## Primul cuvânt românesc din text (diacritice sau cuvinte care nu există în engleză), sau "".
func romanian_in(text: String) -> String:
	for ch in text:
		if RO_CHARS.contains(ch):
			return ch
	var re := RegEx.new()
	re.compile("(?i)\\b(" + "|".join(RO_WORDS) + ")\\b")
	var m := re.search(text)
	return m.get_string() if m != null else ""


func csv_table() -> Dictionary:
	var out := {}
	var f := FileAccess.open("res://locale/translations.csv", FileAccess.READ)
	f.get_csv_line()
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() >= 2 and row[0] != "":
			check(not out.has(row[0]), "cheie dublată în translations.csv: " + row[0])
			out[row[0]] = row[1]
	return out


func test_i18n_table_has_english_for_every_data_text() -> void:
	var t := csv_table()
	var same_ok := ["Final", "XP max", "Avatar", "animal"]
	for ro in t:
		var en: String = t[ro]
		check(en != "", "traducere goală: " + ro)
		check(en != ro or same_ok.has(ro), "traducerea e identică cu cheia: " + ro)
		eq(ro.count("{}"), en.count("{}"), "șablonul " + ro + " păstrează {}")
		eq(romanian_in(en), "", "text românesc în traducere: " + en)
	var need: Array = ["Tu", "Rundă neutră"]
	var names: Array = []   # numele proprii care trebuie să fie distincte în engleză
	for line in Logic.species:
		need.append_array(Logic.species[line].names)
		need.append_array(Logic.species[line].moves)
		names.append_array(Logic.species[line].names)
		names.append_array(Logic.species[line].moves)
	for k in Logic.types:
		need.append(Logic.types[k].label)
		names.append(Logic.types[k].label)
	for k in Logic.traits:
		need.append(Logic.traits[k].label)
		need.append(Logic.traits[k].description)
		need.append(Logic.traits[k].description.replace(" pentru " + Logic.traits[k].plural, " cu 2 familii diferite"))
	for k in Logic.abilities:
		need.append(Logic.abilities[k].description)
	for k in Logic.items:
		need.append(Logic.items[k].label)
		need.append(Logic.items[k].description)
		names.append(Logic.items[k].label)
	for style in Logic.economy.bots:
		if style != "reroll":   # „reroll” e la fel în ambele limbi
			need.append(style)
	for ro in need:
		check(t.has(ro), "lipsește traducerea pentru „%s”" % ro)
	var seen := {}
	for ro in names:
		check(t.has(ro) and not seen.has(t[ro]), "nume englezesc lipsă sau dublat pentru „%s”" % ro)
		seen[t.get(ro, ro)] = true
	eq(names.size(), 19 + 19 + 7 + 5, "nume englezești: forme, mișcări, elemente, obiecte")


## Fiecare cheie scrisă în cod (`tr("…")`, `_label_node("…")`, `_button("…")`) și fiecare fragment de mesaj din logică are traducere.
func test_i18n_keys_used_in_code_exist_in_table() -> void:
	var t := csv_table()
	var re := RegEx.new()
	re.compile("(?:\\btr\\(|_label_node\\(|_button\\()\"((?:[^\"\\\\]|\\\\.)*)\"")
	var letters := RegEx.create_from_string("[A-Za-zăâîșț]{3}")
	var found := 0
	for m in re.search_all(FileAccess.get_file_as_string("res://scripts/main.gd")):
		var key: String = m.get_string(1)
		if key in ["PFP v%s", "2-1"] or key.find("\\n") >= 0 or letters.search(key) == null:
			continue
		found += 1
		check(t.has(key), "cheie lipsă din translations.csv: „%s”" % key)
	check(found > 60, "au fost găsite cheile din cod (%d)" % found)
	var keys := t.keys()
	var quoted := RegEx.create_from_string("\"((?:[^\"\\\\]|\\\\.)*)\"")
	var letters2 := RegEx.create_from_string("[A-Za-zăâîșț]{2}")
	for line in FileAccess.get_file_as_string("res://scripts/game_logic.gd").split("\n"):
		if not line.contains("result("):
			continue
		for m in quoted.search_all(line):
			var frag: String = m.get_string(1).strip_edges()
			if letters2.search(frag) == null:
				continue
			check(keys.any(func(k): return k.contains(frag)), "fragment de mesaj fără traducere: „%s”" % frag)


func test_i18n_english_messages_from_logic_and_loc_patterns() -> void:
	var scene := new_scene("en")
	var s: Dictionary = scene.state
	var cases := [
		[Logic.buy(s, 9), "Pick an offer from the shop."],
		[Logic.reroll(s), "Shop refreshed."],
		[Logic.toggle_lock(s), "Offers are kept for the next round."],
		[Logic.toggle_lock(s), "Shop unlocked."],
		[Logic.sell(s, "nu-exista"), "Select a unit."],
		[Logic.equip(s, "nu-exista", 0), "Select an item and a creature."],
	]
	for c in cases:
		eq(Loc.msg(c[0].message), c[1], "mesaj tradus: " + c[0].message)
	eq(Loc.msg("Coralici vândut pentru 1 aur."), "Coralhog sold for 1 gold.", "numele din mesaj se traduce")
	eq(Loc.msg("Gheară Iute echipat pe Recifon."), "Nimble Talon equipped on Reefhog.", "obiect și creatură")
	eq(Loc.msg("A evoluat în Recifon."), "Evolved into Reefhog.", "evoluție")
	eq(Loc.msg("Runda 2-2. Pregătire."), "Round 2-2. Planning.", "runda")
	eq(Loc.msg("Lupta cu Iris a început."), "The fight against Iris has started.", "numele boților rămân")
	eq(Loc.msg("Ceva nou, netradus."), "Ceva nou, netradus.", "un mesaj necunoscut rămâne neschimbat")
	var sold := Logic.sell(s, Logic.owned(s)[0].unit.id)
	check(Loc.msg(sold.message).contains(" sold for "), "vânzarea se traduce: " + Loc.msg(sold.message))
	Loc.set_lang("ro")
	eq(Loc.msg("Coralici vândut pentru 1 aur."), "Coralici vândut pentru 1 aur.", "în română mesajul rămâne cel din logică")
	free_scene(scene)


## Text vizibil: etichete, butoane, sfaturi, liste și texte 3D, așa cum le afișează Godot (cu traducerea automată).
func visible_texts(scene: Node) -> Array:
	var out: Array = []
	for c in scene.find_children("*", "Control", true, false):
		if c is Label or c is Button:
			out.append(c.atr(c.text))
		if c.tooltip_text != "":
			out.append(c.atr(c.tooltip_text))
		if c is OptionButton:
			for i in c.item_count:
				out.append(c.atr(c.get_item_text(i)))
	for c in scene.find_children("*", "Label3D", true, false):
		out.append(c.text)
	return out


func assert_no_romanian(texts: Array, where: String) -> void:
	for text in texts:
		if str(text) == "Română":   # numele limbii în limba ei, în selectorul din setări
			continue
		var bad := romanian_in(str(text))
		check(bad == "", "%s: text românesc „%s” în „%s”" % [where, bad, str(text).replace("\n", " / ")])


func test_i18n_english_ui_has_no_romanian_text() -> void:
	var scene := new_scene("en")
	scene.settings_panel.visible = true
	assert_no_romanian(visible_texts(scene), "pregătire, setări deschise")
	scene.settings_panel.visible = false
	var s: Dictionary = scene.state
	s.gold = 0
	scene._refresh_ui()
	assert_no_romanian(visible_texts(scene), "pregătire, fără aur")
	assert_no_romanian([scene.buy_block_reason(0), scene.xp_block_reason(), scene.reroll_block_reason(), scene.fight_note()], "motive")
	s.gold = 50
	s.bag = ["boaba", "roua", "taciune", "perla", "gheara"]
	scene._refresh_ui()
	assert_no_romanian(visible_texts(scene), "pregătire, inventar plin")
	# Inspectorul: toate formele, toate rangurile, cu și fără obiect, în pregătire și contra fiecărui tip.
	for line in Logic.species:
		for r in Logic.species[line].forms.size():
			for item in [null, "gheara"]:
				assert_no_romanian(scene.inspector_lines(line, r, 100, 200, item, []), "inspector %s %d" % [line, r])
				for tt in Logic.types:
					assert_no_romanian(scene.inspector_lines(line, r, 100, 200, item, [tt, "venin"]), "inspector %s %d contra %s" % [line, r, tt])
	scene.hover = scene.views.values()[0]
	scene._update_tooltip()
	assert_no_romanian([scene.tooltip_label.text], "sfat pe unitate")
	# Lupta: etichete 3D, bannere, ecranul de rezultat, apoi runda neutră.
	scene.act_fight()
	var frames := 0
	while not scene.result_shown and frames < 20000:
		scene._step_playback(1000.0 / 60.0)
		frames += 1
		if frames % 20 == 0:
			assert_no_romanian(visible_texts(scene) + [scene.banner.text, scene.toast.text], "luptă, cadrul %d" % frames)
	assert_no_romanian(visible_texts(scene), "ecranul de rezultat")
	assert_no_romanian([scene.result_title.text, scene.result_text.text, scene.btn_continue.text], "rezultat")
	scene._toggle_battle_summary()
	assert_no_romanian(visible_texts(scene), "rezumatul extins în engleză")
	scene.act_continue()
	for _r in 4:
		scene.act_fight()
		scene.act_skip()
		scene.act_continue()
	scene.act_fight()
	scene.act_skip()
	assert_no_romanian(visible_texts(scene) + [scene.result_text.text], "runda neutră")
	free_scene(scene)
	# Ecranul de final.
	scene = new_scene("en")
	for id in scene.state.seats:
		scene.state.seats[id].board.fill(null)
	scene.state.board.fill(null)
	scene.state.bench.fill(null)
	for i in range(2, 8):
		scene.state.players[i].hp = 0
		scene.state.standings[i] = {"place": 10 - i, "round": 1}
	scene.state.players[0].hp = 5
	scene.act_fight()
	scene.act_skip()
	assert_no_romanian(visible_texts(scene) + [scene.result_text.text], "ecranul de final")
	free_scene(scene)


func test_i18n_english_names_are_shown() -> void:
	var scene := new_scene("en")
	eq(tr("Coralici"), "Coralhog", "numele în engleză")
	var text: String = "\n".join(scene.inspector_lines("coralici", 1, 1122, 1122, "boaba", ["jar"]))
	for want in ["Reefhog", "form 2/3", "Type: Tide", "Role: Guardian", "+18% HP with 2 different families", "Reef Wall", "Remedy Bean",
			"Tide → Ember ×1.3 (advantage)", "Weak to: Bud ×1.3, Bolt ×1.3"]:
		check(text.contains(want), "inspectorul englez conține „%s”\n%s" % [want, text])
	free_scene(scene)
	scene = new_scene("ro")
	eq(tr("Coralici"), "Coralici", "în română numele rămân")
	free_scene(scene)


func test_i18n_language_defaults_to_english_and_persists_after_restart() -> void:
	var path := "user://test-lang.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var load_scene := func() -> Node:
		var sc: Node = load("res://scenes/main.tscn").instantiate()
		sc.args = {"settings": path}
		root.add_child(sc)
		sc.set_process(false)
		return sc
	var scene: Node = load_scene.call()
	eq(Loc.lang, "en", "fără setări salvate, jocul pornește în engleză")
	eq(scene.level_label.text, "Level %d" % scene.state.level, "eticheta de nivel în engleză")
	eq(scene.lang_pick.selected, 0, "selectorul arată engleza")
	scene.lang_pick.item_selected.emit(1)   # alege Română
	eq(Loc.lang, "ro", "limba s-a schimbat pe loc")
	eq(scene.level_label.text, "Nivel %d" % scene.state.level, "interfața s-a retradus")
	check(scene.btn_lock.tooltip_text.begins_with("Blochează"), "butoanele s-au retradus")
	eq(scene.btn_settings.tooltip_text, "Setări · O", "textele fixe s-au retradus")
	free_scene(scene)
	scene = load_scene.call()
	eq(Loc.lang, "ro", "după restart limba rămâne româna")
	eq(scene.lang_pick.selected, 1, "selectorul arată româna")
	eq(scene.level_label.text, "Nivel %d" % scene.state.level, "interfața pornește în română")
	scene.lang_pick.item_selected.emit(0)
	eq(Loc.lang, "en", "înapoi la engleză")
	eq(scene.btn_settings.tooltip_text, "Settings · O", "textele fixe în engleză")
	free_scene(scene)
	scene = load_scene.call()
	eq(Loc.lang, "en", "după restart limba rămâne engleza")
	free_scene(scene)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# ───────────────────────── sesiunea (pasul F1) ─────────────────────────

const LocalSession := preload("res://scripts/session/local_session.gd")
const GameSession := preload("res://scripts/session/game_session.gd")


## Aplică aceeași acțiune prin LocalSession și prin apelul direct din Logic, apoi compară stările.
func _twin(session, direct: Dictionary, type: String, args := {}) -> bool:
	var got: Dictionary = session.intent(type, args)
	var want := {}
	match type:
		"buy": want = Logic.buy(direct, args.slot)
		"buy_xp": want = Logic.buy_xp(direct)
		"reroll": want = Logic.reroll(direct)
		"toggle_lock": want = Logic.toggle_lock(direct)
		"move": want = Logic.move(direct, args.id, args.zone, args.slot)
		"equip": want = Logic.equip(direct, args.id, args.index)
		"sell": want = Logic.sell(direct, args.id)
		"begin_battle": want = Logic.begin_battle(direct)
		"finish_battle":
			Logic.finish_battle(direct)
			want = Logic.result(true, "")
		"choose_reward": want = Logic.choose_reward(direct, args.index)
		"advance": want = Logic.advance(direct)
		"auto_plan":
			direct["style"] = args.style
			Logic.bot_plan(direct, direct.round)
			direct.erase("style")
			want = Logic.result(true, "")
	var same: bool = got == want and session.state_for(0) == direct
	check(same, "%s %s: rezultat sau stare diferită față de apelul direct (runda %d)" % [type, str(args), int(direct.round)])
	return same


## Un șir de intenții care atinge toate acțiunile: cumpărare, XP, reroll, blocare, mutare, echipare,
## vânzare, luptă, recompensă, avans și jocul automat. Starea trebuie să coincidă după fiecare intenție.
func test_session_matches_direct_logic() -> void:
	for seed_value in [1, 2, 3]:
		var session = LocalSession.new(seed_value)
		var direct := Logic.create(seed_value)
		var steps := 0
		while direct.phase != "complete" and steps < 400:
			var s: Dictionary = session.state_for(0)
			var r: int = int(s.round)
			if r % 4 == 0:
				_twin(session, direct, "auto_plan", {"style": "economie"})
			else:
				for slot in s.shop.size():
					if s.shop[slot] != null and s.gold >= 3:
						_twin(session, direct, "buy", {"slot": slot})
				if s.gold >= 6 and r % 3 == 0:
					_twin(session, direct, "buy_xp")
				if s.gold >= 4 and r % 2 == 0:
					_twin(session, direct, "reroll")
				if r == 5:
					_twin(session, direct, "toggle_lock")
				for e in Logic.owned(s).filter(func(x): return x.zone == "bench"):
					var free: int = s.board.find(null)
					if Logic.deployed(s).size() < s.level and free >= 0:
						_twin(session, direct, "move", {"id": e.unit.id, "zone": "board", "slot": free})
				if not s.bag.is_empty() and not Logic.deployed(s).is_empty():
					_twin(session, direct, "equip", {"id": Logic.deployed(s)[0].unit.id, "index": 0})
				var bench: Array = Logic.owned(s).filter(func(x): return x.zone == "bench")
				if r % 5 == 0 and not bench.is_empty():
					_twin(session, direct, "sell", {"id": bench[0].unit.id})
			if Logic.deployed(s).is_empty():
				break
			_twin(session, direct, "begin_battle")
			_twin(session, direct, "finish_battle")
			if s.phase == "complete":
				break
			if s.choice != null:
				_twin(session, direct, "choose_reward", {"index": 0})
			if not _twin(session, direct, "advance"):
				break
			steps += 1
		check(steps >= 10, "sămânța %d a jucat cel puțin 10 runde prin sesiune (%d)" % [seed_value, steps])


func test_session_rejects_unknown_or_incomplete_intents() -> void:
	var session = LocalSession.new(1)
	var before: Dictionary = session.state_for(0).duplicate(true)
	check(not session.intent("teleport").ok, "o intenție necunoscută e respinsă")
	check(not session.intent("buy").ok, "o intenție fără argumente e respinsă")
	eq(session.state_for(0), before, "intențiile respinse nu schimbă starea")
	eq(GameSession.missing_args("move", {"id": "1", "zone": "board", "slot": 3}), "", "argumentele complete trec")
	var logged := []
	session.battle_log.connect(func(round_no, battle): logged.append([round_no, battle.events.size()]))
	var s: Dictionary = session.state_for(0)
	session.intent("move", {"id": Logic.owned(s)[0].unit.id, "zone": "board", "slot": 3})
	session.intent("begin_battle")
	eq(logged.size(), 1, "pornirea luptei emite jurnalul o singură dată")


func test_session_phase_clock() -> void:
	var session = LocalSession.new(1)
	var ticks := []
	session.phase_timer.connect(func(phase, left): ticks.append([phase, left]))
	session.arm(3.0, 1000.0)
	eq(session.seconds_left(1000.0), 3, "3 s la armare")
	check(not session.poll(1500.0), "nu expiră înainte de termen")
	check(not session.poll(2600.0), "nici după 1,6 s")
	check(session.poll(4000.0), "expiră la termen")
	check(not session.poll(4100.0), "expirarea se raportează o singură dată")
	eq(ticks.back(), ["planning", 0], "ultimul semnal anunță 0 s")
	session.arm(0.0, 5000.0)
	eq(session.seconds_left(5000.0), -1, "0 s = fără limită")


# ───────────────────────── Online (pasul O2): adaptările din Logic, camera și serverul ─────────────────────────

const Room := preload("res://scripts/net/room.gd")
const RoundFightsScript := preload("res://scripts/session/round_fights.gd")
const NetServer := preload("res://scripts/net/server.gd")

## Digesturi ale partidelor fără oameni (sămânțele 1–3), calculate cu game_logic.gd de dinainte de O2.
const GOLDEN_DIGESTS := {1: "274f3f2fe2144db7c74899ce2375532d", 2: "719d3addaf300cfe0b1a1532f1c1f2c3", 3: "4d7c173a8d944be40cb45bd980c4d966"}


func _holder_of(s: Dictionary, id: int) -> Dictionary:
	return s if id == 0 else s.seats[id]


## Stare online: locurile din `humans` sunt oameni, conectați sau nu.
func online_state(seed_value: int, humans: Array, connected := true) -> Dictionary:
	var s := Logic.create(seed_value)
	s["online"] = true
	for id in humans:
		_holder_of(s, id)["human"] = true
		_holder_of(s, id)["connected"] = connected
	return s


func _item_count(holder: Dictionary) -> int:
	var n: int = holder.bag.size()
	for entry in Logic.owned(holder):
		n += 1 if entry.unit.item != null else 0
	return n


func neutral_round() -> int:
	for r in range(1, 30):
		if Logic.is_neutral(r):
			return r
	return -1


func game_digest(seed_value: int) -> String:
	var s := Logic.create(seed_value)
	var guard := 0
	while s.phase != "complete" and guard < 200:
		guard += 1
		if s.phase == "planning":
			s["style"] = "economie"
			Logic.bot_plan(s, s.round)
			s.erase("style")
			Logic.begin_battle(s)
			Logic.finish_battle(s)
		if s.choice != null:
			Logic.choose_reward(s, 0)
		if s.phase == "result":
			Logic.advance(s)
	return JSON.stringify([s.standings, s.history, s.round, s.gold, s.bag]).md5_text()


func _changed(a: Dictionary, b: Dictionary) -> bool:
	return a.gold != b.gold or a.board != b.board or a.bench != b.bench or a.shop != b.shop


## Adaptarea 1: `plan_bots` sare peste oamenii conectați; un om deconectat (și locul 0) e jucat de botul „economie”.
func test_online_plan_bots_skips_connected_humans_and_plays_disconnected() -> void:
	var s := online_state(4, [0, 2])
	s.seats[3]["human"] = true
	s.seats[3]["connected"] = false
	var before0: Dictionary = s.duplicate(true)
	var before2: Dictionary = s.seats[2].duplicate(true)
	var before3: Dictionary = s.seats[3].duplicate(true)
	var before4: Dictionary = s.seats[4].duplicate(true)
	Logic.plan_bots(s)
	check(not _changed(s.seats[2], before2), "omul conectat (loc 2): neatins")
	check(not _changed(s, before0), "locul 0 conectat: neatins")
	check(_changed(s.seats[3], before3), "omul deconectat (loc 3) e jucat de bot")
	eq(s.seats[3].style, before3.style, "stilul propriu al omului deconectat se restaurează")
	check(_changed(s.seats[4], before4), "botul obișnuit e jucat ca înainte")
	# locul 0 uman deconectat: îl joacă botul „economie”, fără să lase cheia `style` în stare
	var t := online_state(4, [0], false)
	var before_t: Dictionary = t.duplicate(true)
	Logic.plan_bots(t)
	check(_changed(t, before_t), "locul 0 deconectat e jucat de bot")
	check(not t.has("style"), "locul 0 nu păstrează un stil după plan_bots")
	balanced(t, "stocul după planul botului pe locul 0")
	# fără oameni: toți boții sunt jucați, ca până acum
	var plain := Logic.create(4)
	var fresh := Logic.create(4)
	Logic.plan_bots(plain)
	var played: Array = plain.seats.keys().filter(func(id): return _changed(plain.seats[id], fresh.seats[id]))
	check(played.size() >= 5, "fără oameni, boții își fac planul (%d din 7)" % played.size())


## Adaptarea 2: luptele cu un om se simulează cu jurnal, o singură dată, și se păstrează în `fightLogs`.
func test_online_fight_logs_kept_for_human_fights() -> void:
	var s := online_state(5, [0, 1])
	s.board.fill(null)   # locul 0 pierde, dar lupta tot se joacă
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	check(s.has("fightLogs"), "partida online păstrează fightLogs")
	check(s.fightLogs.has(0) and not s.fightLogs[0].battle.events.is_empty(), "locul 0 are jurnalul lui, cu evenimente")
	var humans_in_fights := 0
	for f in s.history.back().fights:
		var involves: bool = f.home in [0, 1] or (f.away in [0, 1] and not f.ghost)
		if involves:
			humans_in_fights += 1
			check(s.fightLogs.has(f.home), "jurnal pentru gazda luptei %d–%d" % [f.home, f.away])
			if not f.ghost and f.away >= 0:
				check(s.fightLogs.has(f.away), "jurnal pentru oaspetele luptei %d–%d" % [f.home, f.away])
				eq(s.fightLogs[f.home].battle, s.fightLogs[f.away].battle, "ambii participanți au aceeași luptă")
				eq(s.fightLogs[f.home].foe, f.away, "adversarul gazdei")
				eq(s.fightLogs[f.away].side, "away", "partea oaspetelui")
		else:
			check(not s.fightLogs.has(f.home), "luptă fără oameni, fără jurnal păstrat: %d–%d" % [f.home, f.away])
			check(not s.fightLogs.has(f.away) or f.away == -1, "idem pentru oaspete")
	check(humans_in_fights >= 1, "omul 1 a luptat")
	var round_before: int = s.round
	Logic.advance(s)
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	check(s.round == round_before + 1 and not s.fightLogs.is_empty(), "jurnalele se reiau la fiecare rundă")
	var plain := Logic.create(5)
	Logic.begin_battle(plain)
	Logic.finish_battle(plain)
	check(not plain.has("fightLogs"), "fără oameni nu apare fightLogs")


## O luptă dă același rezultat cu capture=true și capture=false; jurnalul e singura diferență (semințele 1–20).
func test_combat_result_does_not_depend_on_capture() -> void:
	for seed_value in range(1, 21):
		var s := Logic.create(seed_value)
		for r in [1, 4, 7]:
			s.round = r
			Logic.plan_bots(s)
			var home: Array = Logic.deployed(s)
			var away: Array = Logic.team_of(s, s.players[1])
			var a := Logic.combat(home, away, true)
			var b := Logic.combat(home, away, false)
			check(not a.events.is_empty() and b.events.is_empty(), "capture decide doar jurnalul (sămânța %d, runda %d)" % [seed_value, r])
			var same := true
			for key in ["winner", "reason", "ticks", "homeAlive", "awayAlive", "final", "actors"]:
				same = same and a[key] == b[key]
			check(same, "sămânța %d, runda %d: rezultatul diferă între capture=true și false" % [seed_value, r])


## Adaptarea 3: la runda neutră, omul primește o alegere în loc de obiectul botului; obiectul intră în bag la `advance_bots`.
func test_online_neutral_reward_is_a_choice_for_humans() -> void:
	var s := online_state(6, [0, 2])
	s.round = neutral_round()
	s.opponent = Logic.round_opponent(s)
	var bag2: Array = s.seats[2].bag.duplicate()
	var items3: int = _item_count(s.seats[3])
	var bag_zero: Array = s.bag.duplicate()
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	check(s.choice != null and s.choice.picked == -1, "locul 0: alegerea ca până acum")
	var choice = s.seats[2].get("choice")
	check(choice != null and choice.picked == -1 and choice.options.size() == 3, "omul 2 are trei opțiuni, nealese")
	eq(s.seats[2].bag, bag2, "omul nu primește obiect până alege")
	eq(_item_count(s.seats[3]), items3 + 1, "botul 3 primește obiectul ales de bot (în bag sau pe o unitate), ca până acum")
	check(not s.seats[3].has("choice"), "botul nu are alegere")
	eq(s.bag, bag_zero, "obiectul locului 0 intră în bag la advance")
	check(Logic.choose_reward(s.seats[2], 1).ok and s.seats[2].choice.picked == 1, "omul alege opțiunea 1")
	check(not Logic.choose_reward(s.seats[2], 7).ok, "opțiune în afara intervalului respinsă")
	check(not Logic.choose_reward(s.seats[3], 0).ok, "un bot nu are nimic de ales")
	var picked: String = s.seats[2].choice.options[1]
	Logic.advance_bots(s)
	eq(s.seats[2].bag, bag2 + [picked], "obiectul ales intră în bag")
	check(s.seats[2].choice == null, "alegerea se închide")
	# alegere lipsă la expirare: advance_bots alege cu bot_pick_reward
	var t := online_state(6, [0, 2])
	t.round = neutral_round()
	t.opponent = Logic.round_opponent(t)
	Logic.begin_battle(t)
	Logic.finish_battle(t)
	var n: int = t.seats[2].bag.size()
	Logic.advance_bots(t)
	eq(t.seats[2].bag.size(), n + 1, "alegerea nefăcută se rezolvă automat")
	check(t.seats[2].choice == null, "și se închide")


## Adaptarea 4: online, eliminarea locului 0 nu mai joacă restul partidei; serverul joacă rundele una câte una.
func test_online_seat_zero_elimination_does_not_simulate_to_end() -> void:
	for online in [false, true]:
		var s := Logic.create(8)
		s.online = online
		s.board.fill(null)
		s.bench.fill(null)
		s.players[0].hp = 1
		Logic.begin_battle(s)
		Logic.finish_battle(s)
		check(s.standings.has(0), "locul 0 e eliminat (online=%s)" % str(online))
		eq(s.phase, "complete", "faza locului 0 (online=%s)" % str(online))
		if online:
			check(not Logic.match_over(s), "online: partida continuă")
			eq(s.round, 1, "online: runda nu avansează singură")
			var hist: int = s.history.size()
			Logic.advance_bots(s)
			s.round += 1
			Logic.plan_bots(s)
			Logic.settle_round(s, null)
			eq(s.history.size(), hist + 1, "o rundă jucată fără locul 0")
			eq(s.round, 2, "runda 2")
		else:
			check(Logic.match_over(s), "local: restul partidei e simulat până la clasamentul complet")


## Adaptarea 5: adversarul fiecărui loc rezultă din `matchups`; pentru locul 0 e `state.opponent`.
func test_opponent_of_follows_matchups() -> void:
	var s := Logic.create(9)
	for r in [1, 2, 3, 5]:
		s.round = r
		s.opponent = Logic.round_opponent(s)
		eq(Logic.opponent_of(s, 0), s.opponent, "locul 0: state.opponent (runda %d)" % r)
		if Logic.is_neutral(r):
			for id in range(1, 8):
				eq(Logic.opponent_of(s, id), Logic.NEUTRAL, "runda neutră: toți luptă cu neutrul")
			continue
		for pair in Logic.matchups(s):
			eq(Logic.opponent_of(s, pair.home.id).id, pair.away.id, "adversarul gazdei %d" % pair.home.id)
			if not pair.ghost:
				eq(Logic.opponent_of(s, pair.away.id).id, pair.home.id, "adversarul oaspetelui %d" % pair.away.id)


## Fără locuri umane, partida e cea de dinainte de O2: aceleași rezultate și nicio cheie nouă.
func test_games_without_humans_are_unchanged_by_online_adaptations() -> void:
	for seed_value in GOLDEN_DIGESTS:
		eq(game_digest(seed_value), GOLDEN_DIGESTS[seed_value], "partida fără oameni, sămânța %d" % seed_value)
	var s := Logic.create(1)
	Logic.begin_battle(s)
	Logic.finish_battle(s)
	for key in ["fightLogs", "online", "human", "connected"]:
		check(not s.has(key), "starea locală nu primește cheia " + key)
	for id in s.seats:
		for key in ["human", "connected", "choice"]:
			check(not s.seats[id].has(key), "botul %d nu primește cheia %s" % [id, key])


# ───────────────────────── camera ─────────────────────────

const FAST_ROOM := {"planning_ms": 30000, "result_ms": 5000}


func new_room(humans := 2) -> Room:
	var room := Room.new("ABCDEF", FAST_ROOM)
	var n := [0]
	room.token_source = func(): n[0] += 1; return "token-%02d" % n[0]
	for i in humans:
		room.join("Jucător%d" % i, 0)
	room.take_outbox()
	return room


func _msgs(room: Room, type: String, to := -2) -> Array:
	return room.outbox.filter(func(m): return m.type == type and (to == -2 or m.to == to))


func test_room_lobby_join_ready_leave_and_host() -> void:
	var room := Room.new("K7M2QX", FAST_ROOM)
	var a := room.join("Ana", 0)
	var b := room.join("Bogdan", 10)
	check(a.ok and b.ok and a.seat == 0 and b.seat == 1, "locurile în ordinea intrării")
	check(a.token != b.token and a.token.length() == 32, "tokenuri distincte, 128 de biți în hex")
	var lobby: Dictionary = _msgs(room, "lobby", 0).back().data
	eq(lobby.seats.size(), 8, "8 locuri în lobby")
	eq(lobby.seats[1].nick, "Bogdan", "al doilea loc")
	eq(lobby.seats[2].kind, "empty", "locurile libere sunt goale")
	check(room.set_ready(1, true).ok, "set_ready")
	check(not room.start(1, 5, 0).ok, "doar gazda pornește partida")
	room.leave(0, 20)   # gazda pleacă din lobby: următorul devine gazdă
	eq(room.members[0].nick, "Bogdan", "următorul om devine gazdă")
	for i in 7:
		room.join("Om%d" % i, 30)
	check(not room.join("Prea mulți", 40).ok, "camera plină nu mai primește")
	check(Room.valid_nick("Ștefan_2") and Room.valid_nick("a b-c"), "porecle valide")
	check(not Room.valid_nick("") and not Room.valid_nick(" x") and not Room.valid_nick("x".repeat(17)) and not Room.valid_nick("a<b"), "porecle invalide")


func test_room_start_two_humans_six_bots_with_server_seed() -> void:
	var room := new_room(2)
	check(room.start(0, 12345, 1000).ok, "start")
	eq(room.phase, "planning", "faza după start")
	check(room.state.online and room.state.human, "starea e online, locul 0 uman")
	check(room.state.seats[1].human and not room.state.seats[2].get("human", false), "locul 1 uman, 2 bot")
	var humans := 0
	for id in room.state.players.size():
		if Logic.is_human(room.state, id):
			humans += 1
	eq(humans, 2, "doi oameni")
	eq(room.state.players.size() - humans, 6, "șase boți")
	eq(room.state.players[1].name, "Jucător1", "numele omului pe locul lui")
	eq(room.seed_value, 12345, "sămânța o alege serverul")
	check(not room.join("Târziu", 2000).ok, "după start nu se mai intră")
	eq(_msgs(room, "snapshot").size(), 2, "fiecare om primește instantaneul lui la start")


func test_room_intent_validation_rejects_without_changing_state() -> void:
	var room := new_room(2)
	room.start(0, 77, 0)
	room.take_outbox()
	var before: Dictionary = room.state.duplicate(true)
	var unit_id: String = Logic.owned(room.state.seats[1])[0].unit.id
	var other_id: String = Logic.owned(room.state)[0].unit.id
	var cases := [
		[1, 1, "buy", {}, "argument lipsă"],
		[1, 2, "buy", {"slot": 99}, "slot în afara magazinului"],
		[1, 3, "buy", {"slot": "0"}, "slot de alt tip"],
		[1, 4, "move", {"id": other_id, "zone": "board", "slot": 3}, "unitate a altui loc"],
		[1, 5, "move", {"id": unit_id, "zone": "cer", "slot": 3}, "zonă necunoscută"],
		[1, 6, "move", {"id": unit_id, "zone": "board", "slot": 999}, "slot în afara tablei"],
		[1, 7, "equip", {"id": unit_id, "index": 50}, "index în afara sacului"],
		[1, 8, "sell", {"id": "nu-exista"}, "unitate inexistentă"],
		[1, 9, "begin_battle", {}, "intenție doar locală"],
		[1, 10, "auto_plan", {"style": "nivel"}, "intenție doar locală"],
		[1, 11, "choose_reward", {"index": 0}, "alegere în pregătire"],
		[5, 12, "buy_xp", {}, "loc inexistent"],
		[0, "x", "buy_xp", {}, "seq nu e întreg"],
	]
	for c in cases:
		var r := room.intent(c[0], c[1], c[2], c[3], 100)
		check(not r.ok, "respinsă: " + c[4])
	eq(room.state, before, "intențiile respinse nu schimbă starea")
	var ok1 := room.intent(1, 20, "reroll", {}, 200)
	check(ok1.ok, "o intenție corectă trece: " + ok1.message)
	check(not room.intent(1, 20, "reroll", {}, 300).ok, "același seq e respins")
	check(not room.intent(1, 19, "reroll", {}, 300).ok, "seq mai mic e respins")
	check(room.intent(1, 21, "toggle_lock", {}, 300).ok, "seq crescător trece")
	check(not room.intent(0, 22, "buy_xp", {}, 30000).ok, "după expirare, respins")
	var acks := _msgs(room, "ack", 0)
	check(not acks.is_empty() and acks.back().data.ok == false, "respingerea primește ack negativ")
	var rejects := room.log.filter(func(e): return e.k == "reject").size()
	check(rejects >= 13, "respingerile intră în jurnal cu motivul (%d)" % rejects)


func test_room_phases_timers_and_early_start() -> void:
	var room := new_room(2)
	room.start(0, 31, 0)
	eq(room.remaining_ms(0), 30000, "30 s la pregătire")
	room.tick(29999)
	eq(room.phase, "planning", "încă pregătire înainte de termen")
	room.tick(30000)
	eq(room.phase, "combat", "expirarea pornește lupta")
	var battles := _msgs(room, "battle")
	eq(battles.size(), 2, "fiecare om primește jurnalul luptei lui")
	check(not battles[0].data.log.events.is_empty() and battles[0].data.elapsedMs == 0, "jurnal cu evenimente, de la început")
	check(not room.intent(0, 1, "buy_xp", {}, 30500).ok, "în luptă, intențiile de pregătire sunt respinse")
	check(room.deadline - 30000 >= 1500 + 1100, "durata luptei include marginile fixe (%d ms)" % (room.deadline - 30000))
	room.tick(room.deadline)
	eq(room.phase, "result", "după luptă, rezultatul")
	check(not _msgs(room, "result").is_empty() and _msgs(room, "result")[0].data.has("standings"), "mesajul result cu clasament")
	eq(room.deadline - room.phase_started, 5000, "5 s la rezultat")
	room.tick(room.deadline)
	eq(room.phase, "planning", "runda următoare")
	eq(room.state.round, 2, "runda 2")
	# pornire anticipată: ambii oameni sunt gata
	var t0: int = room.phase_started
	check(room.ready_fight(0, t0 + 100).ok, "ready_fight")
	eq(room.phase, "planning", "un om gata nu pornește lupta")
	check(room.ready_fight(1, t0 + 200).ok, "ready_fight al doilea")
	eq(room.phase, "combat", "toți gata: lupta începe imediat")
	check(room.log.any(func(e): return e.k == "end_planning" and e.reason == "early"), "pornirea anticipată în jurnal")


func test_room_disconnected_human_is_played_by_bot_and_can_return() -> void:
	var room := new_room(2)
	room.start(0, 41, 0)
	room.take_outbox()
	var before: Dictionary = room.state.seats[1].duplicate(true)
	room.disconnect_member(1, 1000)
	check(not room.members[1].connected and not room.state.seats[1].connected, "locul rămâne, marcat deconectat")
	room.tick(30000)   # lupta: botul „economie” joacă pregătirea
	check(_changed(room.state.seats[1], before), "omul deconectat a fost jucat de bot")
	check(_msgs(room, "battle", 1).is_empty(), "un client deconectat nu primește mesaje")
	room.reconnect(1, 31000)
	check(not _msgs(room, "snapshot", 1).is_empty(), "la revenire primește instantaneul")
	var battle := _msgs(room, "battle", 1)
	check(not battle.is_empty() and battle[0].data.elapsedMs == 1000, "și lupta în curs, cu elapsedMs")
	eq(room.seat_of_token(room.members[1].token), 1, "tokenul rămâne valabil")
	room.leave(1, 32000)
	eq(room.seat_of_token(room.members[1].token), -1, "după leave tokenul nu mai e valabil")


func test_room_view_is_filtered_and_swapped() -> void:
	var room := new_room(3)
	room.start(0, 99, 0)
	var v1: Dictionary = room.view_for(1)
	eq(v1.board, room.state.seats[1].board, "tabla proprie e pe locul 0 al vederii")
	eq(v1.seats[1].board, room.state.board, "gazda apare pe locul 1 în vederea locului 1")
	eq(v1.players[0].name, Logic.rules.player.name, "omul se vede pe sine ca „Tu”")
	eq(v1.players[1].name, "Jucător0", "gazda apare cu porecla ei pe locul 1")
	eq(v1.seats[1].style, "om", "oamenii apar cu „om” în loc de stil")
	eq(v1.seats[3].style, room.state.seats[3].style, "boții își arată stilul")
	eq(v1.gold, room.state.seats[1].gold, "aurul propriu e în vedere")
	eq(v1.shop, room.state.seats[1].shop, "magazinul propriu e în vedere")
	check(not v1.has("seed") and not v1.has("rng") and not v1.has("pool"), "fără sămânță, rng și stoc")
	eq(v1.history, [], "fără istoric")
	for id in v1.seats:
		for key in Room.PRIVATE_KEYS:
			check(not v1.seats[id].has(key), "locul %s nu arată %s" % [str(id), key])
	eq(v1.opponent.id, 1, "în runda 1, adversarul locului 1 e gazda, văzută ca locul 1")
	eq(v1.opponent.name, "Jucător0", "cu porecla ei")
	var v0: Dictionary = room.view_for(0)
	eq(v0.board, room.state.board, "gazda se vede neschimbată")
	eq(v0.opponent.id, 1, "adversarul gazdei în runda 1")


## Parcurge recursiv un mesaj și întoarce căile cu chei private (în afara celor permise).
func private_paths(value, path := "", allowed := []) -> Array:
	var out: Array = []
	if value is Dictionary:
		for k in value:
			var here: String = path + "/" + str(k)
			if Room.PRIVATE_KEYS.has(str(k)) and not allowed.has(here):
				out.append(here)
			out.append_array(private_paths(value[k], here, allowed))
	elif value is Array:
		for i in value.size():
			out.append_array(private_paths(value[i], path + "[%d]" % i, allowed))
	return out


func test_room_battle_log_is_oriented_for_each_human() -> void:
	var room := new_room(2)
	room.start(0, 5, 0)
	check(not Logic.is_neutral(1) and Logic.opponent_of(room.state, 0).id == 1, "în runda 1 oamenii luptă între ei")
	room.take_outbox()
	room.tick(room.deadline)
	var b0: Dictionary = _msgs(room, "battle", 0)[0].data
	var b1: Dictionary = _msgs(room, "battle", 1)[0].data
	for a in b0.log.actors:
		check(a.side == ("away" if a.id.begins_with("b1-") else "home"), "locul 0: unitățile lui sunt home (%s)" % a.id)
	for a in b1.log.actors:
		check(a.side == ("home" if a.id.begins_with("b1-") else "away"), "locul 1: unitățile lui sunt home, după orientare (%s)" % a.id)
	eq(b0.opponent.name, "Jucător1", "adversarul lui 0")
	eq(b1.opponent.name, "Jucător0", "adversarul lui 1")
	eq(b1.opponent.id, 1, "în vederea lui 1, gazda apare ca locul 1")
	var w0 = b0.log.winner
	var w1 = b1.log.winner
	check((w0 == null and w1 == null) or (w0 == "home" and w1 == "away") or (w0 == "away" and w1 == "home"), "câștigătorul se inversează")
	eq(b0.log.events.back().type, "end", "jurnalul se încheie cu `end`")
	eq(b1.log.events.back().winner, w1, "evenimentul `end` urmează orientarea")
	var tiles := {}
	for a in b0.log.actors:
		tiles[a.id] = a.tile
	for a in b1.log.actors:
		eq(a.tile, Logic.field_size - 1 - int(tiles[a.id]), "dalele se oglindesc (%s)" % a.id)


## O3: jurnalul oglindit pentru locul „away” trebuie să pună unitățile pe aceleași hexagoane ca pe tabla lui și pe cele
## ale rivalului la poziția rotită cu 180° față de vederea gazdei. Se compară pozițiile din lume (aceeași geometrie ca în main.gd).
func test_room_flipped_battle_log_places_units_on_the_right_hexes() -> void:
	var cols: int = Logic.rules.columns
	var rows: int = Logic.rules.sideRows * 2
	var radius := 1.1
	var near := func(a: Vector3, b: Vector3) -> bool: return a.distance_to(b) < 0.001
	for t in Logic.field_size:   # rotația de 180° a tablei e exactă: tile_pos(top − t) = −tile_pos(t)
		var p := BoardGeometry.tile_pos(t, cols, rows, radius)
		var q := BoardGeometry.tile_pos(Logic.field_size - 1 - t, cols, rows, radius)
		check(near.call(p, -q), "dala %d: oglindirea cade pe hexagonul opus" % t)
	for seed_value in [5, 6, 7]:
		var room := new_room(2)
		room.start(0, seed_value, 0)
		room.take_outbox()
		room.tick(room.deadline)
		var b0: Dictionary = _msgs(room, "battle", 0)[0].data
		var b1: Dictionary = _msgs(room, "battle", 1)[0].data
		var by0 := {}
		for a in b0.log.actors:
			by0[a.id] = a
		for a in b1.log.actors:
			var mine: Dictionary = by0[a.id]
			check(near.call(BoardGeometry.tile_pos(int(a.tile), cols, rows, radius), -BoardGeometry.tile_pos(int(mine.tile), cols, rows, radius)),
				"semința %d: %s are poziția rotită cu 180° față de vederea gazdei" % [seed_value, a.id])
			if a.side == "home":   # unitățile lui 1 stau exact unde le are pe tablă
				var on_board := false
				for i in room.state.seats[1].board.size():
					var u = room.state.seats[1].board[i]
					if u != null and str(u.id) == str(a.id):
						eq(int(a.tile), Logic.home_tile(i), "semința %d: %s pornește pe hexagonul lui de pe tablă" % [seed_value, a.id])
						on_board = true
				check(on_board, "semința %d: %s e pe tabla lui" % [seed_value, a.id])
		var moves := 0
		for ev in b1.log.events:
			if ev.type == "move":
				moves += 1
				var d := BoardGeometry.tile_pos(int(ev["from"]), cols, rows, radius).distance_to(BoardGeometry.tile_pos(int(ev["to"]), cols, rows, radius))
				check(absf(d - 1.7320508 * radius) < 0.001, "semința %d: o mutare în jurnalul oglindit e între hexagoane vecine" % seed_value)
		check(moves > 0, "semința %d: lupta are mutări de verificat" % seed_value)


func test_room_closes_after_empty_and_after_final() -> void:
	var room := new_room(1)
	room.disconnect_member(0, 1000)   # lobby: plecarea eliberează locul
	room.tick(1000)
	room.tick(300999)
	check(not room.closed, "nu se închide înainte de 5 minute")
	room.tick(301000)
	check(room.closed and room.close_reason == "gol", "se închide la 5 minute fără oameni")
	var g := new_room(2)
	g.start(0, 3, 0)
	g.disconnect_member(0, 100)
	g.disconnect_member(1, 100)
	g.tick(200)
	g.tick(300199)
	check(not g.closed, "partidă fără oameni conectați: încă deschisă")
	g.tick(300200)
	check(g.closed, "și ea se închide la 5 minute")


# ───────────────────────── server cu clienți simulați ─────────────────────────

class FakeNet:
	var server
	var clock := 0
	var inbox := {}     # peer -> mesaje primite și încă nepreluate
	var history := {}   # peer -> toate mesajele primite
	var closed: Array = []

	func _init(server_script, options := {}) -> void:
		server = server_script.new()
		server.quiet = true
		server.clock_fn = func(): return clock
		server.seed_fn = func(): return 424242
		server.room_options = options
		server.send_fn = func(peer, type, data, _fast):
			inbox[peer].append({"type": type, "data": data})
			history[peer].append({"type": type, "data": data})
		server.close_fn = func(peer): closed.append(peer)

	func connect_peer(peer: int) -> void:
		inbox[peer] = []
		history[peer] = []
		server.peer_connected(peer)

	func send(peer: int, type: String, data := {}) -> void:
		server.handle(peer, type, data, clock)

	func hello(peer: int, nick: String, extra := {}) -> void:
		var d := {"version": server.version, "protocol": 1, "dataHash": server.data_hash, "nick": nick}
		d.merge(extra, true)
		send(peer, "hello", d)

	func step(ms: int) -> void:
		clock += ms
		server.tick(clock)

	func take(peer: int, type: String) -> Array:
		var out: Array = []
		for m in inbox[peer]:
			if m.type == type:
				out.append(m.data)
		return out

	func last(peer: int, type: String):
		var all := take(peer, type)
		return all.back() if not all.is_empty() else null


func fake_net(options := {}) -> FakeNet:
	return FakeNet.new(NetServer, options)


func test_server_handshake_version_protocol_hash_and_nick() -> void:
	var net := fake_net()
	for peer in [1, 2, 3, 4]:
		net.connect_peer(peer)
	net.hello(1, "Ana")
	check(net.last(1, "welcome") != null and net.last(1, "welcome").reconnected == false, "hello valid → welcome")
	net.hello(2, "Bob", {"version": "9.9.9"})
	check(net.last(2, "reject") != null and net.last(2, "reject").reason.contains("versiune"), "versiune diferită → reject în română")
	check(net.last(2, "reject").reasonEn.contains("version"), "și în engleză")
	net.hello(3, "Cip", {"dataHash": "00"})
	check(net.last(3, "reject") != null, "hash diferit → reject")
	net.hello(4, "x".repeat(40))
	check(net.last(4, "reject") != null, "poreclă prea lungă → reject")
	net.hello(1, "Ana")
	eq(net.last(1, "error").code, "duplicate_hello", "al doilea hello")
	net.send(3, "create_room")
	check(net.last(3, "joined") == null, "după reject nu se creează nimic")
	net.step(500)
	check(net.closed.has(2) and net.closed.has(3) and net.closed.has(4), "conexiunile respinse se închid")
	net.server.free()


func test_server_create_room_wrong_and_correct_code() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.connect_peer(2)
	net.send(1, "create_room")
	check(net.last(1, "error") != null and net.last(1, "error").code == "no_hello", "fără hello nu se poate crea")
	net.hello(1, "Ana")
	net.hello(2, "Bob")
	net.send(1, "create_room")
	var joined = net.last(1, "joined")
	check(joined != null and joined.code.length() == 6 and joined.seat == 0 and joined.token.length() == 32, "camera creată, cod de 6 caractere")
	for ch in joined.code:
		check(Room.ALPHABET.contains(ch), "caracter din alfabetul fără litere ambigue: " + ch)
	net.send(1, "create_room")
	eq(net.last(1, "error").code, "in_room", "o singură cameră pe conexiune")
	net.send(2, "join_room", {"code": "ZZZZZZ"})
	eq(net.last(2, "error").code, "no_room", "cod greșit")
	check(net.last(2, "joined") == null, "cod greșit nu intră")
	net.send(2, "join_room", {"code": joined.code.to_lower()})
	var joined2 = net.last(2, "joined")
	check(joined2 != null and joined2.seat == 1 and joined2.code == joined.code, "cod corect (indiferent de litere mari/mici)")
	eq(net.last(1, "lobby").seats[1].nick, "Bob", "gazda vede intrarea")
	eq(net.server.room_count(), 1, "o cameră")
	# 5 coduri greșite pe minut: conexiunea e blocată 60 s
	net.connect_peer(3)
	net.hello(3, "Cip")
	for i in 5:
		net.step(1100)
		net.send(3, "join_room", {"code": "AAAAA%d" % i})
	net.step(1100)
	net.send(3, "join_room", {"code": joined.code})
	eq(net.last(3, "error").code, "blocked", "după 5 coduri greșite, conexiunea e blocată")
	check(net.last(3, "joined") == null, "și nu intră nici cu codul corect")
	net.step(61000)
	net.send(3, "join_room", {"code": joined.code})
	check(net.last(3, "joined") != null, "după 60 s poate intra")
	net.server.free()


func test_server_rate_limit_and_oversized_messages() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.hello(1, "Ana")
	net.send(1, "create_room")
	net.step(1100)
	for i in 20:
		net.send(1, "set_ready", {"ready": true})
	var lobbies: int = net.take(1, "lobby").size()
	check(lobbies >= 20, "primele 20 de mesaje dintr-o secundă trec (%d)" % lobbies)
	net.inbox[1] = []
	net.send(1, "set_ready", {"ready": false})   # al 21-lea în aceeași secundă
	eq(net.take(1, "lobby").size(), 0, "peste 20 de mesaje pe secundă, mesajul e ignorat")
	net.step(1100)
	net.send(1, "set_ready", {"ready": true})
	check(net.last(1, "lobby") != null, "după o secundă, mesajele trec din nou")
	check(net.closed.is_empty(), "o depășire nu închide conexiunea")
	for i in 3:
		net.step(1100)
		net.send(1, "set_ready", {"junk": "x".repeat(5000)})
	net.step(500)
	check(net.closed.has(1), "după 3 depășiri conexiunea se închide")
	net.server.free()


func test_server_strikes_expire_after_60s() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.hello(1, "Ana")
	for i in 2:   # două depășiri de mărime, la 1,1 s distanță
		net.step(1100)
		net.send(1, "set_ready", {"junk": "x".repeat(5000)})
	net.step(61000)   # ambele expiră
	net.send(1, "set_ready", {"junk": "x".repeat(5000)})   # a treia, dar prima „proaspătă”
	net.step(500)
	check(not net.closed.has(1), "depășirile mai vechi de 60 s nu se adună: conexiunea rămâne deschisă")
	net.step(1100)
	net.send(1, "set_ready", {"junk": "x".repeat(5000)})
	net.step(1100)
	net.send(1, "set_ready", {"junk": "x".repeat(5000)})
	net.step(500)
	check(net.closed.has(1), "trei depășiri în 60 s închid conexiunea")
	net.server.free()


## Un client simulat: joacă din instantaneul primit, cu intenții scriptate.
class ScriptedClient:
	var net
	var peer: int
	var seq := 0
	var accepted := 0
	var rejected := 0
	var acted_round := -1
	var final = null
	var latest = null   # ultimul instantaneu: {round, phase, view}

	func _init(n, p: int) -> void:
		net = n
		peer = p

	## Preia mesajele primite: ținem minte ultimul instantaneu, finalul și rezultatul intențiilor.
	func sync() -> void:
		for m in net.inbox[peer]:
			if m.type == "snapshot":
				latest = m.data
			elif m.type == "final":
				final = m.data
			elif m.type == "ack":
				if m.data.ok:
					accepted += 1
				else:
					rejected += 1
		net.inbox[peer] = []

	func send_intent(type: String, args := {}) -> void:
		seq += 1
		net.clock += 55   # sub limita de 20 de mesaje pe secundă
		net.send(peer, "intent", {"seq": seq, "type": type, "args": args})
		sync()

	## Un pas: cumpără ce poate, aduce unitățile pe tablă, apoi cere pornirea anticipată; la runda neutră alege obiectul.
	func act(logic) -> void:
		sync()
		if latest == null:
			return
		if latest.phase == "planning" and latest.round != acted_round and latest.view.players[0].hp > 0:
			acted_round = latest.round
			for slot in latest.view.shop.size():
				var v: Dictionary = latest.view
				if v.shop[slot] != null and v.gold >= logic.species[v.shop[slot]].cost and v.bench.has(null):
					send_intent("buy", {"slot": slot})
			for entry in logic.owned(latest.view):
				if entry.zone == "bench":
					var v2: Dictionary = latest.view
					var free: int = v2.board.find(null)
					if free >= 0 and logic.deployed(v2).size() < v2.level:
						send_intent("move", {"id": entry.unit.id, "zone": "board", "slot": free})
			net.clock += 55
			net.send(peer, "ready_fight")
			sync()
		elif latest.phase == "result" and latest.view.choice != null and latest.view.choice.picked < 0:
			send_intent("choose_reward", {"index": 0})


func test_server_full_game_with_scripted_clients_until_final_and_filtering() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.connect_peer(2)
	net.hello(1, "Ana")
	net.hello(2, "Bogdan")
	net.send(1, "create_room")
	var code: String = net.last(1, "joined").code
	net.send(2, "join_room", {"code": code})
	net.send(2, "set_ready", {"ready": true})
	net.step(1100)
	net.send(2, "start")
	eq(net.last(2, "error").code, "refused", "doar gazda poate porni")
	var room: Room = net.server.get_room(code)
	eq(room.phase, "lobby", "încă în lobby")
	net.send(1, "start")
	eq(room.phase, "planning", "startul pornește partida")
	eq(room.seed_value, 424242, "sămânța vine de la server")
	var humans := 0
	for id in room.state.players.size():
		humans += 1 if Logic.is_human(room.state, id) else 0
	eq(humans, 2, "2 oameni")
	eq(room.state.players.size() - humans, 6, "și 6 boți")
	for peer in [1, 2]:
		check(net.last(peer, "snapshot") != null, "snapshot la start pentru clientul %d" % peer)
	var clients := [ScriptedClient.new(net, 1), ScriptedClient.new(net, 2)]
	var guard := 0
	while clients[0].final == null and clients[1].final == null and guard < 8000:
		guard += 1
		net.step(500)
		for c in clients:
			c.act(Logic)
	check(guard < 8000, "partida se termină (%d pași)" % guard)
	for c in clients:
		check(c.final != null, "clientul %d primește final" % c.peer)
		check(c.accepted >= 5, "clientul %d a avut intenții acceptate (%d)" % [c.peer, c.accepted])
	# filtrarea: tot ce a primit fiecare client, de la lobby până la final
	var leaks: Array = []
	var seen := {}
	for peer in [1, 2]:
		for m in net.history[peer]:
			seen[m.type] = true
			if m.type == "snapshot":
				for p in private_paths(m.data, "", ["/view/shop", "/view/gold", "/view/xp", "/view/locked"]):
					leaks.append("%d snapshot %s" % [peer, p])
			elif m.type == "final":
				for p in private_paths(m.data, "", ["/seed"]):
					leaks.append("%d final %s" % [peer, p])
			elif m.type != "joined" and m.type != "lobby":
				for p in private_paths(m.data):
					leaks.append("%d %s %s" % [peer, m.type, p])
	eq(leaks, [], "niciun client nu primește magazinul, aurul sau sămânța altuia")
	for t in ["snapshot", "battle", "result", "final", "ack", "public"]:
		check(seen.has(t), "clienții au primit mesaje %s" % t)
	var fin: Dictionary = clients[0].final if clients[0].final != null else clients[1].final
	eq(fin.seed, 424242, "sămânța vine doar în final")
	eq(fin.standings.size(), 8, "clasamentul are 8 locuri")
	check(Logic.match_over(room.state), "partida e completă")
	check(room.log.any(func(e): return e.k == "round_end" and e.ms > 0), "durata rundelor e în jurnal")
	check(net.server.log_lines.any(func(l): return l.contains("partidă pornită") and l.contains("sămânța=424242")), "jurnalul serverului: pornirea")
	check(net.server.log_lines.any(func(l): return l.contains("rundă încheiată")), "jurnalul serverului: rundele")
	net.step(61000)
	eq(net.server.room_count(), 0, "camera se șterge la 60 s după final")
	net.server.free()


func test_server_disconnect_and_reconnect_with_token() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.connect_peer(2)
	net.hello(1, "Ana")
	net.hello(2, "Bogdan")
	net.send(1, "create_room")
	var code: String = net.last(1, "joined").code
	net.send(2, "join_room", {"code": code})
	var token: String = net.last(2, "joined").token
	net.step(1100)
	net.send(1, "start")
	net.server.on_disconnect(2, net.clock)
	var room: Room = net.server.get_room(code)
	check(not room.members[1].connected, "deconectarea marchează locul")
	net.connect_peer(5)
	net.hello(5, "Altcineva", {"token": "token-necunoscut"})
	check(net.last(5, "reject") != null, "un token necunoscut e respins")
	net.connect_peer(6)
	net.hello(6, "", {"token": token})
	eq(net.last(6, "welcome").reconnected, true, "hello cu token → welcome reconnected")
	eq(net.last(6, "joined").seat, 1, "același loc")
	check(net.last(6, "snapshot") != null, "și instantaneul stării curente")
	check(room.members[1].connected, "locul e din nou conectat")
	net.send(6, "intent", {"seq": 1, "type": "reroll", "args": {}})
	check(net.last(6, "ack") != null and net.last(6, "ack").ok, "poate juca mai departe")
	net.server.free()


## Mesajele camerei și ale serverului ajung la client ca chei: fiecare are traducere în CSV.
func test_room_and_server_messages_are_in_translation_table() -> void:
	var t := csv_table()
	var checked := 0
	var constants: Dictionary = Room.new().get_script().get_script_constant_map()
	for k in constants:
		if str(k).begins_with("E_"):
			checked += 1
			check(t.has(constants[k]), "cheie lipsă din translations.csv: „%s”" % constants[k])
	var error_re := RegEx.create_from_string("_error\\(peer, \"[a-z_]+\", \"((?:[^\"\\\\]|\\\\.)*)\"")
	var reject_re := RegEx.create_from_string("_reject\\(peer, \"((?:[^\"\\\\]|\\\\.)*)\"")
	var source := FileAccess.get_file_as_string("res://scripts/net/server.gd")
	for m in error_re.search_all(source):
		checked += 1
		check(t.has(m.get_string(1)), "cheie lipsă din translations.csv: „%s”" % m.get_string(1))
	for m in reject_re.search_all(source):
		var key: String = m.get_string(1).replace("%s", "{}").replace("%d", "{}")
		checked += 1
		check(t.has(key), "cheie lipsă din translations.csv: „%s”" % key)
	check(checked >= 25, "au fost verificate mesajele (%d)" % checked)
	check(source.contains("Room.E_NO_SEAT"), "serverul refolosește constantele camerei")


# ───────────────────────── sinergii pe praguri (pasul T1) ─────────────────────────
# Profilul v1 se încarcă peste setul extins; fiecare test îl reîncarcă și revine la profilul clasic la sfârșit.

func use_v1() -> void:
	Logic.reload_data(true, true)


func use_classic() -> void:
	Logic.reload_data()


## A5: în v1 partida pornește cu masa goală. Testele scrise pe trusa veche de start (`rules.start`: două unități pe
## tablă și una în bancă, la jucător și la boți) o pun înapoi, cu stocul recalculat.
func kit(s: Dictionary) -> Dictionary:
	for holder in [s] + s.seats.values():
		for entry in Logic.rules.start.board:
			holder.board[entry.slot] = Logic.make_unit(holder, entry.line)
		for entry in Logic.rules.start.bench:
			holder.bench[entry.slot] = Logic.make_unit(holder, entry.line)
	Logic.recount_stock(s)
	return s


## Runda `old` din calendarul uniform de dinainte de A5 (2-1 = runda 1, 3-1 = runda 7) → runda cu aceeași etichetă
## în profilul încărcat (v1, A5: 2-1 = runda 4, 3-1 = runda 10). Testele v1 scrise pe calendarul vechi o folosesc.
func old(r: int) -> int:
	return rn("%d-%d" % [2 + (r - 1) / 6, 1 + (r - 1) % 6])


## Numărul rundei cu eticheta `label` în profilul încărcat (A5: în v1, 2-1 e runda 4).
func rn(label: String) -> int:
	for r in range(1, Logic.MAX_ROUNDS):
		if Logic.contest_round(r).label == label:
			return r
	return -1


## Actorii unei echipe de linii distincte (sloturile 0..n-1, rangul 0), cu id-urile `h0`, `h1`…
func actors_of(lines: Array) -> Array:
	var specs: Array = []
	for i in lines.size():
		specs.append([lines[i], i])
	return Logic.make_actors(team("h", specs), "home")


func base_of(line: String) -> Dictionary:
	return Logic.describe({"line": line, "rank": 0})


func test_v1_role_tiers_apply_only_the_highest_reached() -> void:
	use_v1()
	# Gardian: 2 → ×1,18 PV, 4 → ×1,34 (nu 1,18 × 1,34)
	eq(actors_of(["coralici", "spinoc"])[0].stats.hp, Logic.jsround(base_of("coralici").hp * 1.18), "Gardian, treapta 2")
	eq(actors_of(["coralici", "bursucel", "spinoc", "cerbunar"])[2].stats.hp, Logic.jsround(base_of("spinoc").hp * 1.34), "Gardian, treapta 4: doar cea mai mare")
	eq(actors_of(["coralici", "bursucel", "spinoc"])[2].stats.hp, Logic.jsround(base_of("spinoc").hp * 1.18), "Gardian cu 3 familii: tot treapta 2")
	eq(actors_of(["coralici"])[0].stats.hp, base_of("coralici").hp, "Gardian cu o familie: fără bonus")
	# Atacator: 2 → ×1,16 atac, 3 → ×1,30
	eq(actors_of(["jaralus", "zbarnel"])[1].stats.attack, Logic.jsround(base_of("zbarnel").attack * 1.16), "Atacator, treapta 2")
	eq(actors_of(["jaralus", "zbarnel", "cuptoras"])[1].stats.attack, Logic.jsround(base_of("zbarnel").attack * 1.30), "Atacator, treapta 3")
	# Canalizator: 2 → ×1,21 putere, 4 → ×1,38, 6 → ×1,60
	eq(actors_of(["strigafulg", "morisca"])[1].stats.power, Logic.jsround(base_of("morisca").power * 1.21), "Canalizator, treapta 2")
	eq(actors_of(["musciel", "strigafulg", "starcel", "morisca"])[3].stats.power, Logic.jsround(base_of("morisca").power * 1.38), "Canalizator, treapta 4")
	var six := actors_of(["musciel", "strigafulg", "starcel", "morisca", "musetel", "leviaval"])
	eq(six[3].stats.power, Logic.jsround(base_of("morisca").power * 1.60), "Canalizator, treapta 6")
	eq(Logic.trait_counts(six.map(func(x): return {"line": x.line, "rank": x.rank}))["channeler"], 6, "șase linii de Canalizator")
	use_classic()


func test_v1_element_tiers() -> void:
	use_v1()
	eq(actors_of(["coralici", "starcel"])[0].stats.hp, Logic.jsround(base_of("coralici").hp * 1.10), "Val 2: PV ×1,10")
	eq(actors_of(["coralici", "starcel", "leviaval"])[0].stats.hp, Logic.jsround(base_of("coralici").hp * 1.20), "Val 3: PV ×1,20")
	eq(actors_of(["musciel", "spinoc"])[1].stats.attack, Logic.jsround(base_of("spinoc").attack * 1.12), "Venin 2: atac ×1,12")
	eq(actors_of(["jaralus", "cuptoras"])[1].stats.power, Logic.jsround(base_of("cuptoras").power * 1.15), "Jar 2: putere ×1,15")
	eq(actors_of(["strigafulg", "zbarnel"])[1].stats.cadence, Logic.jsround(base_of("zbarnel").cadence * 0.90), "Fulger 2: interval ×0,90")
	eq(actors_of(["musciel", "musetel"])[0].regen, {"every": 24, "portion": 0.03}, "Mugur 2: regenerare 3% la 2,4 s")
	eq(actors_of(["musciel", "musetel", "cerbunar"])[2].regen, {"every": 24, "portion": 0.05}, "Mugur 3: regenerare 5%")
	check(not actors_of(["musciel", "morisca"])[0].has("regen"), "un singur Mugur: fără regenerare")
	use_classic()


func test_v1_shield_start_and_mana_start() -> void:
	use_v1()
	for a in actors_of(["bursucel", "iacel"]):   # Lut 2 și Gardian 2
		eq(a.shield, Logic.jsround(a.maxHp * 0.12), "Lut 2: scut la start 12%% din PV maximi (%s)" % a.line)
		eq(a.mana, 0, "fără Vânt, mana pornește de la 0")
		eq(a.hp, a.maxHp, "scutul nu schimbă PV")
	for a in actors_of(["morisca", "cerbunar"]):
		eq(a.mana, 30, "Vânt 2: +30 mană la start (%s)" % a.line)
	eq(actors_of(["bursucel", "morisca"])[0].shield, 0, "o singură familie de Lut: fără scut")
	var fight := Logic.combat(team("h", [["bursucel", 0], ["iacel", 1]]), team("a", [["spinoc", 0]]))
	var start: Dictionary = fight.actors.filter(func(x): return x.id == "h0")[0]
	check(start.shield > 0, "scutul de start ajunge în instantaneul inițial")
	use_classic()


func test_v1_tiers_count_lines_not_copies() -> void:
	use_v1()
	var base_hp: int = base_of("coralici").hp
	var copies := Logic.make_actors(team("h", [["coralici", 0], ["coralici", 1], ["coralici", 2]]), "home")
	eq(copies[0].stats.hp, base_hp, "trei copii ale aceleiași linii: Gardian rămâne la 1")
	eq(Logic.trait_counts(copies.map(func(x): return {"line": x.line, "rank": 0}))["val"], 1, "trei copii: Val numără o linie")
	var mixed := Logic.make_actors(team("h", [["coralici", 0], ["coralici", 1], ["spinoc", 2]]), "home")
	eq(mixed[0].stats.hp, Logic.jsround(base_hp * 1.18), "două linii (cu o copie în plus): treapta 2")
	use_classic()


func test_v1_classic_profile_unchanged() -> void:
	use_classic()
	check(not Logic.v1_active, "profilul clasic nu activează v1")
	eq(Logic.traits.keys().size(), 3, "clasic: doar cele trei roluri")
	for key in Logic.traits:
		check(Logic.trait_tiers(key).is_empty(), "clasic: %s fără trepte" % key)
	var a := actors_of(["coralici", "spinoc"])
	eq(a[0].stats.hp, Logic.jsround(base_of("coralici").hp * 1.18), "clasic: Gardian ×1,18 la 2 familii")
	var big := actors_of(["coralici", "bursucel", "spinoc"])
	eq(big[0].stats.hp, Logic.jsround(base_of("coralici").hp * 1.18), "clasic: fără treaptă 4")
	for x in big:
		eq(x.shield, 0, "clasic: fără scut la start")
		eq(x.mana, 0, "clasic: fără mană la start")
		check(not x.has("regen"), "clasic: fără regenerare de sinergie")
	var s := blank()
	put(s, "board", 0, "coralici")
	eq(Logic.synergy_bonus(s, "spinoc"), 0, "clasic: boții nu primesc bonus de prag")
	Logic.reload_data(true, false)   # setul extins fără v1: aceleași roluri ca în clasic
	check(not Logic.v1_active, "setul extins nu activează v1")
	eq(actors_of(["coralici", "spinoc"])[0].stats.hp, a[0].stats.hp, "setul extins fără v1: aceleași roluri")
	use_classic()


func test_v1_synergy_shows_up_in_combat_regeneration() -> void:
	use_v1()
	var fight := Logic.combat(team("h", [["musciel", 0], ["musetel", 1]]), team("a", [["bursucel", 0], ["iacel", 1], ["spinoc", 2]]))
	var heals: Array = fight.events.filter(func(e): return e.type == "heal" and e.cause == "synergy")
	check(heals.size() > 0, "regenerarea Mugur apare în jurnal (%d vindecări)" % heals.size())
	eq(JSON.stringify(Logic.combat(team("h", [["musciel", 0], ["musetel", 1]]), team("a", [["bursucel", 0], ["iacel", 1], ["spinoc", 2]])).events),
		JSON.stringify(fight.events), "lupta v1 e deterministă")
	use_classic()


func test_v1_bots_prefer_units_that_complete_a_threshold() -> void:
	use_v1()
	var s := blank()
	put(s, "board", 0, "morisca")        # Canalizator 1
	put(s, "board", 1, "coralici")       # Gardian 1, Val 1
	eq(Logic.synergy_bonus(s, "strigafulg"), Logic.jsround(2 * 10 * 0.15), "o a doua linie de Canalizator completează pragul 2")
	check(Logic.synergy_bonus(s, "starcel") > 0, "Val 2 și Canalizator 2 printr-o singură unitate")
	eq(Logic.synergy_bonus(s, "jaralus"), 0, "prima linie de Atacator/Jar nu completează nimic")
	# bot_position păstrează pe tablă cele două Canalizatoare, nu o unitate mai scumpă fără sinergie
	var seat := blank()
	seat.level = 2
	put(seat, "bench", 0, "morisca")
	put(seat, "bench", 1, "strigafulg")
	put(seat, "bench", 2, "zbarnel")
	Logic.bot_position(seat)
	var on_board: Array = Logic.deployed(seat).map(func(e): return e.unit.line)
	check(on_board.has("morisca") and on_board.has("strigafulg"), "tabla de 2 unități păstrează cele două Canalizatoare (%s)" % str(on_board))
	use_classic()


func test_v1_texts_have_translations() -> void:
	use_v1()
	var t := csv_table()
	for key in Logic.traits:
		check(t.has(Logic.traits[key].label), "etichetă fără traducere: " + Logic.traits[key].label)
		for tier in Logic.trait_tiers(key):
			check(t.has(tier.description), "treaptă fără traducere: " + tier.description)
	for key in ["Sinergii", "Sinergiile lui %s", "mai lipsesc %d", "treaptă maximă", "%d familii: %s", "Familii care dau sinergia"]:
		check(t.has(key), "text de interfață fără traducere: " + key)
	use_classic()


## Online: camera joacă cu profilul v1, iar luptele din cameră au aceleași trepte ca `make_actors` local.
## Camera v1 începe cu Pacte (2-1): le închide prin expirare (alegerea automată: prima opțiune).
func skip_pact(room: RefCounted) -> void:
	var guard := 0   # A5: camera v1 începe cu Târgul de deschidere (apoi, la 2-1, Pactele)
	while (room.phase == "pact" or room.phase == "market") and guard < 20:
		guard += 1
		room.tick(room.deadline)


func test_v1_room_battle_has_the_same_tiers_as_local() -> void:
	use_v1()
	var room := new_room(2)
	room.start(0, 5, 0)
	skip_pact(room)
	var lines := ["musciel", "strigafulg", "starcel", "morisca", "bursucel", "iacel"]
	room.state.level = 6
	room.state.board.fill(null)
	room.state.bench.fill(null)
	for i in lines.size():
		put(room.state, "board", i, lines[i])
	var local := Logic.make_actors(Logic.deployed(room.state), "home")
	room.take_outbox()
	room.tick(room.deadline)
	var log: Dictionary = _msgs(room, "battle", 0)[0].data.log
	var seen := 0
	for a in log.actors:
		for l in local:
			if l.id == a.id:
				seen += 1
				eq(a.maxHp, l.maxHp, "online: PV maximi cu treptele v1 (%s)" % a.id)
				eq(a.shield, l.shield, "online: scut la start (%s)" % a.id)
				eq(a.mana, l.mana, "online: mană la start (%s)" % a.id)
	eq(seen, lines.size(), "toate unitățile apar în jurnalul camerei")
	check(local.any(func(x): return x.shield > 0), "exemplul include un scut de start (Lut)")
	use_classic()


# ───────────────────────── obiecte din componente (pasul T2) ─────────────────────────
# Rețetele din fișa T2, scrise aici independent de date: testul pică dacă datele se abat de la fișă.

const T2_RECIPES := {
	"ac+ac": "colt", "scoica+scoica": "carapace", "picatura+picatura": "izvor", "cremene+cremene": "cremenevie", "pana+pana": "gheara",
	"ac+scoica": "scoarta", "ac+picatura": "dinte", "ac+cremene": "taciune", "ac+pana": "lama", "scoica+picatura": "roua",
	"scoica+cremene": "boaba", "scoica+pana": "mantie", "picatura+cremene": "perla", "picatura+pana": "floare", "cremene+pana": "ghinda",
}


## Unitate v1 cu obiectele date (lista `items`), id explicit.
func v1_unit(line: String, held: Array, id: String) -> Dictionary:
	return {"id": id, "line": line, "rank": 0, "item": null, "items": held.duplicate()}


## Starea goală cu unitățile pe tablă (sloturile 3, 2, 4, …) și inventarul dat.
func v1_state(units: Array, bag := []) -> Dictionary:
	var s := blank(1)
	for i in units.size():
		s.board[Logic.FRONT_SLOTS[i]] = units[i]
	s.bag = bag.duplicate()
	return s


func actor_of(line: String, held: Array, side := "home") -> Dictionary:
	return Logic.make_actors([{"unit": v1_unit(line, held, "a" if side == "home" else "b"), "slot": 0}], side)[0]


func test_v1_every_recipe_combines_in_both_orders() -> void:
	use_v1()
	eq(T2_RECIPES.size(), 15, "15 rețete")
	eq(T2_RECIPES.values().size(), 15, "15 obiecte complete")
	eq(Logic.recipe_table.size(), 25, "25 de perechi ordonate: 5 identice + 10 × 2")
	eq(Logic.components.keys(), ["ac", "scoica", "picatura", "cremene", "pana"], "cele 5 componente")
	for key in T2_RECIPES:
		var parts: PackedStringArray = key.split("+")
		check(Logic.items.has(T2_RECIPES[key]), "obiectul %s există" % T2_RECIPES[key])
		for order in [[parts[0], parts[1]], [parts[1], parts[0]]]:
			var s := v1_state([v1_unit("coralici", [order[0]], "t0")], [order[1]])
			var r := Logic.equip(s, "t0", 0)
			check(r.ok, "%s + %s" % order)
			eq(s.board[3].items, [T2_RECIPES[key]], "%s + %s dă %s" % [order[0], order[1], T2_RECIPES[key]])
			eq(s.bag, [], "componenta din inventar a fost consumată")
			check(r.message.contains("s-au combinat în " + Logic.items[T2_RECIPES[key]].label), "mesajul numește obiectul nou")
	for old in ["boaba", "roua", "taciune", "perla", "gheara"]:
		check(T2_RECIPES.values().has(old), "obiectul existent %s e printre rețete" % old)
	use_classic()


func test_v1_recipe_items_have_their_effects_in_combat() -> void:
	use_v1()
	var base := base_of("jaralus")
	eq(actor_of("jaralus", ["colt"]).stats.attack, Logic.jsround(base.attack * 1.30), "Colț Dublu: atac ×1,30")
	eq(actor_of("jaralus", ["carapace"]).stats.hp, Logic.jsround(base.hp * 1.40), "Carapace de Râu: PV ×1,40")
	eq(actor_of("jaralus", ["cremenevie"]).stats.power, Logic.jsround(base.power * 1.40), "Cremene Vie: putere ×1,40")
	eq(actor_of("jaralus", ["izvor"]).mana, 45, "Izvor Adânc: +45 mană la start")
	var mantle := actor_of("jaralus", ["mantie"])
	eq(mantle.shield, Logic.jsround(mantle.maxHp * 0.20), "Mantie de Ceață: scut 20% din PV")
	var blade := actor_of("jaralus", ["lama"])
	eq(blade.stats.attack, Logic.jsround(base.attack * 1.15), "Lamă de Vânt: atac ×1,15")
	eq(blade.fx.map(func(f): return [f.kind, f.get("factor")]), [["cadence", 0.92]], "Lamă de Vânt: interval ×0,92")
	var bloom := actor_of("jaralus", ["floare"])
	eq(bloom.mana, 30, "Floare de Zori: +30 mană")
	eq(bloom.fx.map(func(f): return [f.kind, f.get("factor")]), [["cadence", 0.94]], "Floare de Zori: interval ×0,94")
	eq(actor_of("jaralus", ["scoarta"]).fx[0].portion, 0.25, "Scoarță Spinoasă: 25%")
	eq(actor_of("jaralus", ["dinte"]).fx[0].portion, 0.18, "Dinte Setos: 18%")
	var acorn: Dictionary = actor_of("jaralus", ["ghinda"]).fx[0]
	eq([acorn.kind, acorn.type, acorn.factor], ["typeBoost", "mugur", 1.24], "Ghindă Vie: Mugur ×1,24")
	for old in [["boaba", "healBelow"], ["roua", "regen"], ["taciune", "typeBoost"], ["perla", "typeBoost"], ["gheara", "cadence"]]:
		eq(actor_of("jaralus", [old[0]]).fx[0].kind, old[1], "obiectul existent %s își păstrează efectul" % old[0])
	# Mai multe obiecte: multiplicatorii se compun (o rotunjire pe stat), după treapta sinergiei.
	var guards := [{"unit": v1_unit("coralici", ["scoica", "carapace"], "g0"), "slot": 0}, {"unit": v1_unit("spinoc", [], "g1"), "slot": 1}]
	var geared := Logic.make_actors(guards, "home")
	var tiered := Logic.jsround(base_of("coralici").hp * 1.18)
	eq(geared[0].stats.hp, Logic.jsround(tiered * (1.10 * 1.40)), "scoică + carapace: ×1,10 ×1,40 peste treapta Gardian")
	eq(geared[1].stats.hp, Logic.jsround(base_of("spinoc").hp * 1.18), "partenerul fără obiecte: doar treapta")
	use_classic()


func test_v1_component_alone_gives_its_bonus() -> void:
	use_v1()
	var base := base_of("jaralus")
	eq(actor_of("jaralus", ["ac"]).stats.attack, Logic.jsround(base.attack * 1.08), "Ac de Pin: atac ×1,08")
	eq(actor_of("jaralus", ["scoica"]).stats.hp, Logic.jsround(base.hp * 1.10), "Scoică: PV ×1,10")
	eq(actor_of("jaralus", ["picatura"]).mana, 15, "Picătură de Rouă: +15 mană la start")
	eq(actor_of("jaralus", ["cremene"]).stats.power, Logic.jsround(base.power * 1.10), "Așchie de Cremene: putere ×1,10")
	eq(actor_of("jaralus", ["pana"]).fx.map(func(f): return [f.kind, f.factor]), [["cadence", 0.94]], "Pană Ușoară: interval ×0,94")
	# Pe unitate stă componenta singură; o a doua, aceeași sau alta, o combină.
	var s := v1_state([v1_unit("jaralus", [], "t0")], ["ac", "pana"])
	check(Logic.equip(s, "t0", 0).ok, "componenta intră singură")
	eq(s.board[3].items, ["ac"], "unitatea ține componenta")
	check(Logic.equip(s, "t0", 0).ok, "a doua o combină")
	eq(s.board[3].items, ["lama"], "ac + pană = Lamă de Vânt")
	use_classic()


func test_v1_unit_holds_at_most_three_items() -> void:
	use_v1()
	var s := v1_state([v1_unit("coralici", ["colt", "carapace", "izvor"], "t0")], ["ac", "lama"])
	var r := Logic.equip(s, "t0", 0)
	check(not r.ok and r.message == "Unitatea are deja 3 obiecte.", "componenta nu încape pe unitatea cu 3 obiecte complete")
	check(not Logic.equip(s, "t0", 1).ok, "nici un obiect complet")
	eq(s.board[3].items, ["colt", "carapace", "izvor"], "unitatea rămâne neschimbată")
	eq(s.bag, ["ac", "lama"], "inventarul rămâne neschimbat")
	# O componentă singură printre două obiecte: a doua componentă o combină și la plafon.
	var t := v1_state([v1_unit("coralici", ["ac", "colt", "carapace"], "t0")], ["scoica"])
	check(Logic.equip(t, "t0", 0).ok, "combinarea nu mărește numărul de obiecte")
	eq(t.board[3].items, ["scoarta", "colt", "carapace"], "ac + scoică pe loc, încă 3 obiecte")
	# Evoluția: obiectele copiilor trec pe ancoră până la plafon, restul în inventar.
	var e := v1_state([v1_unit("musciel", ["colt", "carapace"], "e0")])
	e.bench[0] = v1_unit("musciel", ["izvor", "ghinda"], "e1")
	e.gold = 10
	Logic.recount_stock(e)
	set_shop(e, ["musciel"])
	check(Logic.buy(e, 0).ok, "cumpărare cu evoluție")
	var anchor: Dictionary = Logic.owned(e)[0].unit
	eq(anchor.rank, 1, "a evoluat")
	check(anchor.items.size() <= 3, "ancora are cel mult 3 obiecte")
	eq(anchor.items.size() + e.bag.size(), 4, "obiectele nu se pierd: 3 pe ancoră + 1 în inventar")
	use_classic()


func test_v1_selling_a_unit_returns_its_items() -> void:
	use_v1()
	var s := v1_state([v1_unit("coralici", ["ac", "lama", "boaba"], "t0"), v1_unit("jaralus", [], "t1")], ["pana"])
	check(Logic.sell(s, "t0").ok, "vânzare")
	eq(s.bag, ["pana", "ac", "lama", "boaba"], "componenta rămâne componentă, obiectele complete rămân întregi")
	var index: int = s.bag.find("lama")
	check(Logic.equip(s, "t1", index).ok, "un obiect complet poate fi pus pe altă unitate")
	eq(s.board[2].items, ["lama"], "Lama a trecut pe altă unitate, întreagă")
	check(Logic.equip(s, "t1", s.bag.find("ac")).ok, "ac peste lamă: intră ca a doua")
	eq(s.board[2].items, ["lama", "ac"], "o componentă singură lângă un obiect complet")
	check(Logic.equip(s, "t1", s.bag.find("pana")).ok, "pana se combină cu acul")
	eq(s.board[2].items, ["lama", "lama"], "ac + pană = încă o Lamă de Vânt")
	use_classic()


## Actorii a (jaralus, „home”) și b (coralici, „away”) cu obiectele date, plus un jurnal gol.
func strike_pair(a_items: Array, b_items: Array) -> Array:
	var a := actor_of("jaralus", a_items, "home")
	var b := actor_of("coralici", b_items, "away")
	return [a, b, {"t": 1, "events": []}]


func damage_events(log: Dictionary) -> int:
	return log.events.filter(func(e): return e.type == "damage").size()


func test_v1_thorns_only_on_basic_attacks_and_never_loops() -> void:
	use_v1()
	var p := strike_pair(["scoarta"], ["scoarta"])   # ambele poartă Scoarță Spinoasă
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	var amount: int = a.stats.attack
	Logic.strike(a, b, [b], 1, p[2], [a, b])
	eq(b.maxHp - b.hp, amount, "ținta primește atacul întreg")
	eq(a.maxHp - a.hp, Logic.jsround(amount * 0.25), "atacatorul primește 25% înapoi")
	eq(damage_events(p[2]), 2, "două daune în total: atacul și întoarcerea; a doua Scoarță nu răspunde")
	# Doar atacurile simple: o abilitate (mană plină) nu declanșează nimic.
	var q := strike_pair([], ["scoarta"])
	q[0].mana = 100
	Logic.strike(q[0], q[1], [q[1]], 1, q[2], [q[0], q[1]])
	eq(q[0].hp, q[0].maxHp, "abilitatea nu primește Scoarță înapoi")
	eq(damage_events(q[2]), 1, "abilitatea dă o singură daună")
	# Scutul nu ascunde daunele: se întoarce din tot ce a lovit ținta.
	var r := strike_pair([], ["scoarta"])
	r[1].shield = 5
	var hit: int = r[0].stats.attack
	Logic.strike(r[0], r[1], [r[1]], 1, r[2], [r[0], r[1]])
	eq(r[0].maxHp - r[0].hp, Logic.jsround(hit * 0.25), "întoarcerea numără și scutul absorbit")
	# O țintă care moare din lovitură nu mai întoarce nimic.
	var d := strike_pair([], ["scoarta"])
	d[1].hp = 1
	Logic.strike(d[0], d[1], [d[1]], 1, d[2], [d[0], d[1]])
	eq(d[0].hp, d[0].maxHp, "ținta moartă nu întoarce daune")
	use_classic()


func test_v1_lifesteal_heals_from_hp_actually_lost() -> void:
	use_v1()
	var p := strike_pair(["dinte"], [])
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	a.hp = a.maxHp - 300
	var amount: int = a.stats.attack
	Logic.strike(a, b, [b], 1, p[2], [a, b])
	eq(a.hp, a.maxHp - 300 + Logic.jsround(amount * 0.18), "vindecă 18% din daunele date")
	var s := strike_pair(["dinte"], [])   # scut care absoarbe tot: nimic scăzut din PV, deci nimic vindecat
	s[0].hp = s[0].maxHp - 300
	s[1].shield = 100000
	Logic.strike(s[0], s[1], [s[1]], 1, s[2], [s[0], s[1]])
	eq(s[0].hp, s[0].maxHp - 300, "daunele absorbite de scut nu vindecă")
	var t := strike_pair(["dinte"], [])   # scut parțial: doar partea scăzută din PV
	t[0].hp = t[0].maxHp - 300
	t[1].shield = 7
	Logic.strike(t[0], t[1], [t[1]], 1, t[2], [t[0], t[1]])
	eq(t[0].hp, t[0].maxHp - 300 + Logic.jsround((amount - 7) * 0.18), "vindecă din (daună − scut absorbit)")
	var o := strike_pair(["dinte"], [])   # ținta cu mai puține PV decât lovitura: contează doar ce mai avea
	o[0].hp = o[0].maxHp - 300
	o[1].hp = 10
	Logic.strike(o[0], o[1], [o[1]], 1, o[2], [o[0], o[1]])
	eq(o[0].hp, o[0].maxHp - 300 + Logic.jsround(10 * 0.18), "fără depășire: 10 PV scăzute, nu lovitura întreagă")
	var c := strike_pair(["dinte"], [])   # abilitatea nu vindecă (doar atacul simplu)
	c[0].hp = c[0].maxHp - 300
	c[0].mana = 100
	Logic.strike(c[0], c[1], [c[1]], 1, c[2], [c[0], c[1]])
	check(c[2].events.filter(func(e): return e.type == "heal" and e.id == "a").is_empty(), "abilitatea nu declanșează Dinte Setos")
	use_classic()


func test_v1_reward_and_start_inventory_use_components() -> void:
	use_v1()
	var s := Logic.create(5)
	eq(s.bag, [], "A5: fără componente de start (prima vine de la Târgul de deschidere)")
	for id in s.seats:
		eq(s.seats[id].bag, [], "nici boții")
	var options := Logic.reward_options(s)
	eq(options.size(), 3, "3 opțiuni")
	check(options.all(func(k): return Logic.components.has(k)), "recompensa neutră oferă componente")
	var seen := {}
	for k in options:
		seen[k] = true
	eq(seen.size(), 3, "componente distincte")
	check(Logic.choose_reward({"choice": {"options": options, "picked": -1}}, 1).ok, "alegerea merge cu o componentă")
	use_classic()


func test_v1_bot_equip_combines_by_role_and_example_changes_carrier() -> void:
	use_v1()
	# Exemplul: aceleași două unități, aceleași componente purtate; ce componentă vine din inventar schimbă purtătorul.
	# Gardianul (Coralici) ține o Scoică, Canalizatorul (Strigăfulg) o Așchie de Cremene.
	var carriers := {}
	for incoming in Logic.components.keys():
		var s := v1_state([v1_unit("coralici", ["scoica"], "g"), v1_unit("strigafulg", ["cremene"], "c")], [incoming])
		Logic.bot_equip(s)
		eq(s.bag, [], "botul a folosit componenta %s" % incoming)
		var on_guard: bool = Logic.unit_items(s.board[3])[0] != "scoica"
		var on_channeler: bool = Logic.unit_items(s.board[2])[0] != "cremene"
		check(on_guard != on_channeler, "exact un purtător a combinat (%s)" % incoming)
		carriers[incoming] = "gardian" if on_guard else "canalizator"
	eq(carriers, {"ac": "gardian", "scoica": "gardian", "picatura": "canalizator", "cremene": "canalizator", "pana": "canalizator"}, "purtătorul planificat după componenta aleasă")
	var t := v1_state([v1_unit("jaralus", [], "s0"), v1_unit("coralici", [], "g0")], ["ac", "scoica"])
	Logic.bot_equip(t)
	eq(t.bag, [], "ambele componente plasate")
	eq(Logic.unit_items(t.board[3]), ["ac"], "Acul merge la Atacator (primul din lista rolului)")
	eq(Logic.unit_items(t.board[2]), ["scoica"], "Scoica merge la Gardian")
	var full := v1_state([v1_unit("coralici", ["colt", "carapace", "izvor"], "f0")], ["ac"])
	Logic.bot_equip(full)
	eq(full.bag, ["ac"], "unitatea plină nu primește")
	use_classic()


func test_v1_bots_play_full_matches_with_items_within_the_cap() -> void:
	use_v1()
	var combined := 0
	for seed_value in [1, 2, 3]:
		var s := Logic.create(seed_value)
		var guard := 0
		while guard < 40 and play_round(s):
			guard += 1
		for id in s.seats:
			for entry in Logic.owned(s.seats[id]):
				check(Logic.unit_items(entry.unit).size() <= 3, "plafon de 3 obiecte (bot %d, semința %d)" % [id, seed_value])
				for key in Logic.unit_items(entry.unit):
					if not Logic.is_component(key):
						combined += 1
	check(combined > 0, "boții au combinat cel puțin un obiect complet în 3 partide (%d)" % combined)
	use_classic()


func test_v1_online_equip_matches_local_and_items_are_public() -> void:
	use_v1()
	var room := new_room(2)
	room.start(0, 77, 0)
	var local := Logic.create(77)
	eq(room.state.bag, local.bag, "aceeași sămânță: același inventar de start")
	skip_pact(room)
	Logic.market_run(local)   # A5: același Târg de deschidere (alegeri automate pentru om, după stil pentru boți)
	eq(room.state.bag, local.bag, "după Târg: același inventar")
	var pair: Array = []   # două componente cu rețetă, puse la fel în ambele inventare
	for a in Logic.components:
		for b in Logic.components:
			if pair.is_empty() and Logic.recipe_for(a, b) != "":
				pair = [a, b]
	room.state.bag = pair.duplicate()
	local.bag = pair.duplicate()
	var entry: Dictionary = Logic.owned(local)[0]
	Logic.move(local, entry.unit.id, "board", 3)
	check(room.intent(0, 1, "move", {"id": entry.unit.id, "zone": "board", "slot": 3}, 100).ok, "unitatea Târgului pe tablă, online")
	var unit_id: String = Logic.deployed(local)[0].unit.id
	var seq := 2
	for _i in 2:
		var r := room.intent(0, seq, "equip", {"id": unit_id, "index": 0}, 100)
		seq += 1
		check(r.ok, "equip online cu o componentă: " + r.message)
		check(Logic.equip(local, unit_id, 0).ok, "equip local")
	var view := room.view_for(0)
	eq(view.bag, local.bag, "inventarul online = local")
	eq(view.board, local.board, "tabla online = local (unitățile cu `items`)")
	eq(Logic.deployed(local)[0].unit.items.size(), 1, "două componente s-au combinat într-un obiect")
	var public: Dictionary = room._public_seat(0, 1)
	eq(public.board, local.board, "ceilalți văd `items` pe unitățile locului 0")
	room.state.board[3] = v1_unit("coralici", ["colt", "carapace", "izvor"], "plin")
	room.state.bag.append("ac")
	check(not room.intent(0, seq, "equip", {"id": "plin", "index": room.state.bag.size() - 1}, 100).ok, "plafonul de 3 se aplică și online")
	use_classic()


func test_v1_item_texts_have_translations_and_distinct_english_names() -> void:
	use_v1()
	var t := csv_table()
	var names := {}
	for def in Logic.components.values() + Logic.items.values():
		check(t.has(def.label), "etichetă fără traducere: " + def.label)
		check(t.has(def.description), "descriere fără traducere: " + def.description)
		if t.has(def.label):
			check(not names.has(t[def.label]), "nume englezesc repetat: " + t[def.label])
			names[t[def.label]] = true
	for key in ["Componente", "Obiecte complete", "Rețete", "Rețete (R)", "R sau Esc închide", "Combinare: %s + %s → %s", "Se echipează: %s (%d/%d obiecte)", "Unitatea are deja 3 obiecte."]:
		check(t.has(key), "text de interfață fără traducere: " + key)
	Loc.set_lang("en")
	eq(Loc.msg("Ac de Pin și Scoică s-au combinat în Scoarță Spinoasă pe Mușchiel."), "Pine Needle and River Shell combined into Thorned Bark on Mossnail.", "mesajul de combinare în engleză")
	Loc.set_lang("ro")
	use_classic()


func test_classic_profile_keeps_one_item_per_unit() -> void:
	use_classic()
	var s := Logic.create(1)
	eq(s.bag, ["boaba", "taciune"], "inventarul clasic de start")
	check(not Logic.make_unit(s, "musciel").has("items"), "make_unit clasic fără `items`")
	eq(Logic.components, {}, "fără componente în clasic")
	for key in Logic.reward_options(s):
		check(["boaba", "roua", "taciune", "perla", "gheara"].has(key), "recompensele clasice sunt cele 5 obiecte")
	var u := put(s, "bench", 0, "musciel")
	check(Logic.equip(s, u.id, 0).ok, "primul obiect")
	eq(u.item, "boaba", "un singur obiect")
	check(Logic.equip(s, u.id, 0).ok, "al doilea îl schimbă")
	eq([u.item, s.bag], ["taciune", ["boaba"]], "obiectul vechi revine în inventar (clasic)")


# ───────────────────────── Târgul (pasul T3) ─────────────────────────

## Starea unei partide v1 în runda `round_no`, cu PV-urile date (lista pe loc; restul rămân 100).
func market_state(seed_value: int, round_no := 7, hps := []) -> Dictionary:
	use_v1()
	var s := Logic.create(seed_value)
	s.round = old(round_no)   # A5: `round_no` e pe calendarul vechi (7 = 3-1)
	s.opponent = Logic.round_opponent(s)
	for i in hps.size():
		s.players[i].hp = hps[i]
	return s


func test_market_is_only_in_v1_at_the_start_of_stages_3_to_6() -> void:
	use_classic()
	var c := Logic.create(1)
	for r in [1, 7, 13, 19, 25]:
		c.round = r
		check(not Logic.market_due(c), "clasic: fără Târg în runda %d" % r)
	var s := market_state(1)
	for r in [1, rn("3-1"), rn("4-1"), rn("5-1"), rn("6-1")]:   # A5: și Târgul de deschidere, la 1-1
		s.round = r
		check(Logic.market_due(s), "v1: Târg la începutul etapei din runda %d" % r)
	for r in [2, 3, rn("2-1"), rn("2-4"), rn("2-6"), rn("3-2"), rn("3-6"), rn("4-2"), rn("5-6"), rn("6-2"), rn("7-1")]:
		s.round = r
		check(not Logic.market_due(s), "v1: fără Târg în runda %d" % r)
	use_classic()


func test_market_offer_size_costs_and_common_stock() -> void:
	var expected := {7: [1, 2], 13: [2, 3], 19: [3, 4], 25: [4, 5]}
	for r in expected:
		var s := market_state(4, r)
		Logic.market_open(s)
		var m: Dictionary = s.market
		eq(s.phase, "market", "faza în runda %d" % r)
		eq(m.offers.size(), s.players.size() + 1, "participanți în viață + 1 unități (runda %d)" % r)
		for o in m.offers:
			check(expected[r].has(int(Logic.species[o.line].cost)), "costul %s în runda %d" % [o.line, r])
			check(Logic.components.has(o.component), "componenta %s e cunoscută" % o.component)
		balanced(s, "oferta de pe masă rezervată din stocul comun (runda %d)" % r)
		eq(m.window, -1, "începe cu previzualizarea")
	var dead := market_state(4, 7, [100, 100, 0, 100, 100, 0, 100, 100])
	Logic.market_open(dead)
	eq(dead.market.offers.size(), 7, "oferta urmărește numărul celor în viață (6 + 1)")
	eq(dead.market.order.size(), 6, "doar cei în viață aleg")
	use_classic()


func test_market_order_is_ascending_hp_with_id_tiebreak_and_windows_of_two() -> void:
	var s := market_state(2, 7, [70, 40, 90, 40, 100, 55, 100, 100])
	Logic.market_open(s)
	eq(s.market.order, [1, 3, 5, 0, 2, 4, 6, 7], "PV crescător, egalitățile după ID")
	eq(Logic.market_window_count(s), 4, "4 ferestre pentru 8 participanți")
	eq(Logic.market_window_ids(s, 0), [1, 3], "fereastra 1")
	eq(Logic.market_window_ids(s, 3), [6, 7], "fereastra 4")
	eq(Logic.market_window_ids(s, -1), [], "previzualizarea nu are participanți")
	use_classic()


func test_market_picks_follow_windows_and_expire_with_automatic_choice() -> void:
	var s := market_state(3, 7, [10, 100, 100, 100, 100, 100, 100, 100])   # jucătorul (0) alege primul
	Logic.market_open(s)
	var offers: Array = s.market.offers
	check(not Logic.market_pick(s, 0, 0).ok, "în previzualizare nu se alege")
	check(not Logic.market_step(s), "sfârșitul previzualizării nu încheie Târgul")
	eq(s.market.window, 0, "fereastra 1")
	var other := Logic.market_pick(s, 5, 0)   # locul 5 nu e în fereastra 1
	check(not other.ok and other.message == "Nu e fereastra ta.", "doar participanții ferestrei aleg")
	check(not Logic.market_pick(s, 0, 99).ok, "indice în afara mesei")
	check(Logic.market_pick(s, 0, 4).ok, "alegerea în fereastra ta")
	eq(s.market.picks[0], 4, "alegerea înregistrată")
	eq(offers[4].by, 0, "unitatea e a jucătorului")
	check(not Logic.market_pick(s, 0, 5).ok, "o singură alegere pe fereastră")
	# Fereastra 1 expiră: botul 1 (în fereastră) alege singur.
	Logic.market_step(s)
	check(s.market.picks.has(1), "botul din fereastră a ales la expirare")
	check(not Logic.market_pick(s, 2, 4).ok, "unitatea 4 a fost deja aleasă")
	Logic.market_step(s)
	eq(s.market.window, 2, "fereastra 3")
	check(s.market.picks.has(2) and s.market.picks.has(3), "fereastra 2 s-a închis cu alegeri automate")
	# Omul care nu alege primește unitatea liberă cu cel mai mic index.
	var s2 := market_state(3, 7, [10, 100, 100, 100, 100, 100, 100, 100])
	Logic.market_open(s2)
	Logic.market_step(s2)
	Logic.market_step(s2)
	eq(s2.market.picks[0], 0, "jucătorul care nu alege primește unitatea cu cel mai mic index")
	use_classic()


func test_market_ends_returning_unpicked_units_and_keeps_stock_balanced() -> void:
	var s := market_state(6, 7, [30, 100, 100, 100, 100, 100, 100, 100])
	Logic.market_open(s)
	var guard := 0
	var done := false
	while not done and guard < 20:
		guard += 1
		done = Logic.market_step(s)
		balanced(s, "după pasul %d" % guard)
	check(done, "Târgul se încheie")
	eq(s.phase, "planning", "faza revine la pregătire")
	eq(s.get("market"), null, "masa e ștearsă")
	eq(guard, 5, "previzualizarea + 4 ferestre")
	balanced(s, "la final")
	use_classic()


func test_market_full_bench_sells_the_unit_and_keeps_the_component() -> void:
	var s := market_state(5, 7, [10, 100, 100, 100, 100, 100, 100, 100])
	Logic.market_open(s)
	Logic.market_step(s)
	var offer: Dictionary = s.market.offers[3]
	var line: String = offer.line
	s.bench.fill(null)
	for i in s.bench.size():
		s.bench[i] = Logic.make_unit(s, "iacel" if line != "iacel" else "coralici")   # fără copii ale ofertei: nicio evoluție
	s.bag = []
	Logic.recount_stock(s)
	var gold_before: int = s.gold
	var stock_before: int = s.pool[line]
	check(not Logic.will_evolve(s, line), "nicio evoluție posibilă")
	var r := Logic.market_pick(s, 0, 3)
	check(r.ok, "alegerea reușește")
	check(offer.sold, "banca plină: unitatea se vinde")
	eq(s.gold, gold_before + int(Logic.species[line].cost), "aurul vânzării")
	eq(s.pool[line], stock_before + 1, "unitatea vândută revine în stoc")
	eq(s.bench.count(null), 0, "banca rămâne plină")
	eq(s.bag, [offer.component], "componenta rămâne în inventar")
	balanced(s, "după vânzarea automată")
	use_classic()


func test_market_full_bench_still_evolves_when_two_copies_are_held() -> void:
	var s := market_state(5, 7, [10, 100, 100, 100, 100, 100, 100, 100])
	Logic.market_open(s)
	Logic.market_step(s)
	var line: String = s.market.offers[2].line
	s.bench.fill(null)
	for i in s.bench.size():
		s.bench[i] = Logic.make_unit(s, "iacel" if line != "iacel" else "coralici")
	s.bench[0] = Logic.make_unit(s, line)
	s.bench[1] = Logic.make_unit(s, line)
	Logic.recount_stock(s)
	check(Logic.will_evolve(s, line), "două copii: a treia evoluează")
	var r := Logic.market_pick(s, 0, 2)
	check(r.ok and not s.market.offers[2].sold, "banca plină, dar unitatea evoluează în loc să se vândă")
	var best := 0
	for e in Logic.owned(s):
		if e.unit.line == line:
			best = maxi(best, e.unit.rank)
	eq(best, 1, "evoluția a avut loc")
	use_classic()


func test_market_is_deterministic_from_the_seed() -> void:
	var digests: Array = []
	for seed_value in [11, 11, 12]:
		var s := market_state(seed_value, 13)
		Logic.market_open(s)
		var offers := JSON.stringify(s.market.offers)
		var guard := 0
		while not Logic.market_step(s) and guard < 20:
			guard += 1
		digests.append([offers, JSON.stringify(s, "", true).sha256_text()])
	eq(digests[0], digests[1], "aceeași sămânță: aceeași masă și aceeași stare după Târg")
	check(digests[0][0] != digests[2][0], "altă sămânță: altă masă")
	use_classic()


func test_market_bots_pick_evolution_then_synergy_then_component() -> void:
	use_v1()
	var s := Logic.create(2)
	var seat: Dictionary = s.seats[3]
	seat.board.fill(null)
	seat.bench.fill(null)
	seat.bag = []
	seat.style = "economie"
	seat.bench[0] = Logic.make_unit(seat, "musciel")
	seat.bench[1] = Logic.make_unit(seat, "musciel")
	seat.board[0] = Logic.make_unit(seat, "coralici")
	var offers := [
		{"line": "spinoc", "component": "ac", "by": -1, "sold": false},
		{"line": "starcel", "component": "picatura", "by": -1, "sold": false},
		{"line": "musciel", "component": "pana", "by": -1, "sold": false},
	]
	eq(Logic.bot_market_pick(seat, offers, [0, 1, 2]), 2, "întâi unitatea care completează o evoluție")
	var by_synergy := Logic.bot_market_pick(seat, offers, [0, 1])
	check(by_synergy == 0 or by_synergy == 1, "apoi o unitate care completează un prag de sinergie (%d)" % by_synergy)
	check(Logic.synergy_bonus(seat, offers[by_synergy].line) > 0, "alegerea are bonus de prag")
	var plain: Dictionary = Logic.create(2).seats[4]
	plain.board.fill(null)
	plain.bench.fill(null)
	plain.bag = []
	plain.style = "economie"
	var comp_offers := [
		{"line": "musciel", "component": "ac", "by": -1, "sold": false},
		{"line": "musciel", "component": "picatura", "by": -1, "sold": false},
		{"line": "musciel", "component": "pana", "by": -1, "sold": false},
	]
	var wanted: String = Logic._bot_pick_component(plain, ["ac", "picatura", "pana"])
	eq(comp_offers[Logic.bot_market_pick(plain, comp_offers, [0, 1, 2])].component, wanted, "componenta preferată")
	use_classic()


func test_market_intent_in_sessions_and_missing_args() -> void:
	use_v1()
	check(GameSession.INTENTS.has("market_pick") and GameSession.INTENTS.market_pick == ["index"], "intenția market_pick în protocol")
	var ls := LocalSession.new(3)
	ls.state.round = old(7)
	ls.state.players[0].hp = 5
	check(not ls.intent("market_pick", {}).ok, "market_pick fără index e respinsă")
	check(not ls.intent("market_pick", {"index": 0}).ok, "fără Târg deschis, market_pick e respinsă")
	Logic.market_open(ls.state)
	ls.market_step()
	var before: int = ls.state.bench.count(null)
	var r: Dictionary = ls.intent("market_pick", {"index": 1})
	check(r.ok, "alegerea prin LocalSession: " + str(r.message))
	eq(ls.state.bench.count(null), before - 1, "unitatea intră în bancă")
	var guard := 0
	while ls.state.phase == "market" and guard < 10:
		guard += 1
		ls.market_step()
	eq(ls.state.phase, "planning", "LocalSession încheie Târgul")
	use_classic()


func test_market_local_advance_opens_it_and_classic_advance_does_not() -> void:
	use_v1()
	var s := LocalSession.new(7)
	s.state.round = old(6)
	s.state.phase = "result"
	s.state.result = {"income": Logic.income(s.state, false), "winner": "home", "homeDamage": 0, "awayDamage": 0, "placement": null, "item": null}
	check(s.intent("advance").ok, "advance")
	eq(s.state.round, old(7), "runda 3-1")
	eq(s.state.phase, "market", "advance deschide Târgul în v1")
	use_classic()
	var c := LocalSession.new(7)
	c.state.round = 6
	c.state.phase = "result"
	c.state.result = {"income": Logic.income(c.state, false), "winner": "home", "homeDamage": 0, "awayDamage": 0, "placement": null, "item": null}
	c.intent("advance")
	eq(c.state.phase, "planning", "clasic: advance duce direct la pregătire")
	check(not c.state.has("market") and not c.state.has("marketRound"), "clasic: nicio cheie nouă în stare")


func test_market_simulate_to_end_runs_it_without_the_player_and_stays_balanced() -> void:
	use_v1()
	var s := Logic.create(9)
	s.players[0].hp = 1
	s.round = rn("2-2")   # A5: în etapa 1 nu se pierd PV
	s.opponent = Logic.round_opponent(s)
	s.board.fill(null)
	s.bench.fill(null)
	Logic.recount_stock(s)
	Logic.begin_battle(s)
	Logic.finish_battle(s)   # jucătorul e eliminat: restul partidei se simulează, cu Târguri între boți
	check(Logic.match_over(s), "partida s-a terminat")
	check(int(s.get("marketRound", 0)) > 0, "Târgul a avut loc între boți (runda %s)" % str(s.get("marketRound", 0)))
	eq(s.get("market"), null, "niciun Târg rămas deschis")
	use_classic()


const MARKET_ROOM := {"planning_ms": 1000, "result_ms": 200, "neutral_result_ms": 300, "market_preview_ms": 400, "market_window_ms": 400, "combat_ms": 300}


## O cameră cu `humans` oameni, condusă cu ceas simulat până la primul Târg.
func market_room(seed_value: int, humans := 1) -> Dictionary:
	use_v1()
	var room := Room.new("MARKET", MARKET_ROOM)
	var n := [0]
	room.token_source = func(): n[0] += 1; return "tok-%d" % n[0]
	for i in humans:
		room.join("Om%d" % i, 0)
	room.start(0, seed_value, 0)
	var now := 0
	var guard := 0
	while room.phase != "market" and room.phase != "final" and guard < 400:
		guard += 1
		if room.phase == "planning":
			for k in humans:
				room.ready_fight(k, now)
		if room.deadline > now:
			now = room.deadline
		room.tick(now)
	return {"room": room, "now": now}


func test_room_market_phase_windows_validation_and_live_picks() -> void:
	var ctx := market_room(1, 2)
	var room: Room = ctx.room
	var now: int = ctx.now
	eq(room.phase, "market", "camera a ajuns la Târg")
	eq(room.state.round, 1, "A5: Târgul de deschidere, înainte de 1-1")
	room.take_outbox()
	check(not room.intent(0, 100, "buy", {"slot": 0}, now).ok, "buy e respins în Târg")
	var early := room.intent(0, 101, "market_pick", {"index": 0}, now)
	check(not early.ok and early.message == "Alegerile încep după previzualizare.", "înainte de prima fereastră nu se alege (%s)" % early.message)
	room.tick(room.deadline)   # sfârșitul previzualizării
	eq(room.state.market.window, 0, "fereastra 1 deschisă")
	now = room.phase_started
	var first: int = room.state.market.order[0]
	room.take_outbox()
	if first < 2:
		var r := room.intent(first, 200, "market_pick", {"index": 3}, now)
		check(r.ok, "alegerea în fereastra proprie: " + r.message)
		var sent := room.take_outbox()
		check(sent.any(func(m): return m.type == "ack" and m.to == first and m.data.ok), "autorul primește ack")
		check(sent.any(func(m): return m.type == "snapshot" and m.to == first and m.data.view.market.picks.has(0)), "autorul primește snapshot cu alegerea (locul 0 = el)")
		var other := 1 - first
		var live := sent.filter(func(m): return m.type == "market" and m.to == other)
		check(not live.is_empty(), "celălalt om vede alegerea în timp real")
		if not live.is_empty():
			check(int(live[0].data.market.offers[3].by) >= 0, "alegerea apare pe masă")
			check(not live[0].data.has("pool") and not live[0].data.market.has("seed"), "mesajul nu dă date private")
	check(not room.intent(1, 300, "market_pick", {"index": 999}, now).ok, "indice invalid respins")
	check(not room.intent(0, 301, "market_pick", {"index": "x"}, now).ok, "tip invalid respins")
	var guard := 0
	while room.phase == "market" and guard < 20:
		guard += 1
		room.tick(room.deadline)
	eq(room.phase, "planning", "după ultima fereastră începe pregătirea")
	eq(room.state.get("market"), null, "masa e ștearsă")
	balanced(room.state, "stocul după Târgul din cameră")
	var steps := room.journal().filter(func(e): return e.k == "market_step")
	eq(steps.size(), 5, "jurnalul are previzualizarea și cele 4 ferestre")
	use_classic()


func test_room_market_replay_and_local_session_agree() -> void:
	var ctx := market_room(2, 1)
	var room: Room = ctx.room
	eq(room.phase, "market", "camera a ajuns la Târg (sămânța 2)")
	room.tick(room.deadline)
	var pick := room.intent(0, 500, "market_pick", {"index": 2}, room.phase_started)
	check(pick.ok or room.state.market.picks.has(0) or not Logic.market_window_ids(room.state, 0).has(0), "alegerea omului (dacă e în fereastra 1)")
	var guard := 0
	while room.phase == "market" and guard < 20:
		guard += 1
		room.tick(room.deadline)
	var journal: Array = JSON.parse_string(JSON.stringify(room.journal()))
	var replay: RefCounted = Room.replay(journal, MARKET_ROOM)
	eq(replay.state_digest(), room.state_digest(), "rejucarea jurnalului cu Târg dă aceeași stare")
	eq(replay.phase, room.phase, "aceeași fază")
	var local := LocalSession.new(2)
	local.state.players[0].name = "Om0"
	local.open_start_if_due()   # A5: Târgul de deschidere, ca în cameră
	var pending := false
	for e in Room._ints(journal):
		if pending and e.k != "auto_reward" and e.k != "round_end":
			pending = false
			local.intent("advance")
		match e.k:
			"intent":
				local.intent(String(e.type), e.args)
			"end_planning":
				local.intent("begin_battle")
				local.intent("finish_battle")
			"round_end":
				pending = true
			"auto_reward":
				local.intent("choose_reward", {"index": int(e.index)})
			"market_step":
				local.market_step()
			"pact_step":
				local.pact_step()
	if pending:
		local.intent("advance")
	var a: Dictionary = room.state.duplicate(true)
	var b: Dictionary = local.state.duplicate(true)
	for key in ["online", "human", "connected", "fightLogs"]:
		a.erase(key)
		b.erase(key)
	for id in a.seats:
		for key in ["human", "connected"]:
			a.seats[id].erase(key)
	eq(JSON.stringify(a, "", true).sha256_text(), JSON.stringify(b, "", true).sha256_text(), "LocalSession cu aceleași intenții = camera (starea după Târg)")
	use_classic()


# ───────────────────────── Pactele (pasul T4) ─────────────────────────

const PACT_ROOM := {"planning_ms": 1000, "result_ms": 200, "neutral_result_ms": 300, "market_preview_ms": 400, "market_window_ms": 400, "combat_ms": 300, "pact_ms": 500}
const PACT_ROUND_1 := 4    # 2-1 (A5: după cele 3 runde ale etapei 1)
const PACT_ROUND_2 := 11   # 3-2
const PACT_ROUND_3 := 17   # 4-2


## Starea v1 a rundei `round_no`, cu Pactele deschise; jucătorul alege pactul `key` (îl pune pe prima poziție a ofertei).
func take_pact(seed_value: int, key: String, round_no := PACT_ROUND_2, close := true) -> Dictionary:
	var s := Logic.create(seed_value)
	s.round = round_no
	Logic.pact_open(s)
	s.pact.offers[0].options[0] = key
	check(Logic.pact_pick(s, 0, 0).ok, "alege " + key)
	if close:
		Logic.pact_step(s)
	return s


func line_of_role(role: String) -> String:
	for line in Logic.lines:
		if Logic.species[line].role == role:
			return line
	return ""


## Statisticile și scutul/mana de start ale unui singur actor, cu pactele deținătorului (sau fără, dacă `holder` e gol).
func lone_actor(holder: Dictionary, line: String) -> Dictionary:
	var unit := Logic.make_unit(holder if not holder.is_empty() else {"nextId": 1}, line)
	var entries: Array = [{"unit": unit, "slot": 0}]
	if not holder.is_empty():
		entries = Logic.with_pacts(holder, entries)
	return Logic.make_actors(entries, "home")[0]


func test_pact_data_has_the_fifteen_pacts_and_classic_is_untouched() -> void:
	use_v1()
	eq(Logic.pact_cfg.list.size(), 15, "15 pacte în date")
	eq(Logic.pact_cfg.rounds, ["2-1", "3-2", "4-2"], "rundele Pactelor")
	eq([Logic.contest_round(PACT_ROUND_1).label, Logic.contest_round(PACT_ROUND_2).label, Logic.contest_round(PACT_ROUND_3).label], ["2-1", "3-2", "4-2"], "rundele 4, 11 și 17")
	for key in Logic.pact_cfg.list:
		var def: Dictionary = Logic.pact_cfg.list[key]
		check(def.has("kind") and def.has("label") and def.has("description") and def.has("glyph"), "câmpurile pactului " + key)
		check(Logic.pact_cfg.types.has(def.type), "tip cunoscut: " + key)
		for label in def.offered:
			check(Logic.pact_cfg.rounds.has(label), "rundă ofertată validă: " + key)
	var v1 := Logic.create(3)
	check(not Logic.pact_due(v1), "A5: partida începe cu Târgul de deschidere, nu cu Pacte")
	v1.round = PACT_ROUND_1
	check(Logic.pact_due(v1), "2-1: Pactele sunt datorate la începutul etapei 2")
	use_classic()
	check(Logic.pact_cfg.is_empty(), "clasic: fără pacte")
	var c := Logic.create(3)
	check(not Logic.pact_due(c), "clasic: nu se deschid Pacte")
	eq(c.keys().has("pact") or c.keys().has("pacts"), false, "clasic: starea nu are chei de pact")
	eq(Logic.income(c, true).keys(), ["base", "interest", "streak", "win", "total"], "clasic: venitul are aceleași câmpuri")
	eq(Logic.with_pacts(c, Logic.deployed(c)), Logic.deployed(c), "clasic: echipa nu poartă pacte")


func test_pact_offers_are_distinct_by_round_and_deterministic() -> void:
	use_v1()
	for seed_value in range(1, 31):
		for round_no in [PACT_ROUND_1, PACT_ROUND_2, PACT_ROUND_3]:
			var a := Logic.create(seed_value)
			a.round = round_no
			Logic.pact_open(a)
			var b := Logic.create(seed_value)
			b.round = round_no
			Logic.pact_open(b)
			eq(JSON.stringify(a.pact, "", true), JSON.stringify(b.pact, "", true), "aceeași sămânță: aceleași oferte")
			var label: String = Logic.contest_round(round_no).label
			for id in a.pact.offers:
				var options: Array = a.pact.offers[id].options
				eq(options.size(), 3, "3 opțiuni")
				var seen := {}
				for key in options:
					check(not seen.has(key), "fără repetări în aceeași ofertă (%s)" % key)
					seen[key] = true
					check(Logic.pact_cfg.list[key].offered.has(label), "%s e ofertat la %s" % [key, label])
			# oferta unui loc nu depinde de ce fac ceilalți: reroll-ul locului 0 nu atinge oferta locului 1
			var before: Array = a.pact.offers[1].options.duplicate()
			Logic.pact_reroll(a, 0, 0)
			eq(a.pact.offers[1].options, before, "reroll-ul unui loc nu schimbă oferta altuia")
	# participanții diferiți pot primi aceleași pacte (nu e o rezervare comună)
	var s := Logic.create(2)
	s.round = PACT_ROUND_1
	Logic.pact_open(s)
	var distinct := {}
	for id in s.pact.offers:
		distinct[str(s.pact.offers[id].options)] = true
	check(distinct.size() > 1, "locurile au oferte diferite")
	use_classic()


func test_pact_reroll_replaces_all_three_once_and_only_before_picking() -> void:
	use_v1()
	Logic.pact_cfg.rerollMode = "all"   # modul clasic al reroll-ului (T4); v1 folosește „each” din T7
	for round_no in [PACT_ROUND_1, PACT_ROUND_2, PACT_ROUND_3]:
		var s := Logic.create(9)
		s.round = round_no
		Logic.pact_open(s)
		var first: Array = s.pact.offers[0].options.duplicate()
		var r := Logic.pact_reroll(s, 0)
		check(r.ok, "reroll acceptat la " + str(round_no))
		var second: Array = s.pact.offers[0].options
		eq(second.size(), 3, "tot 3 opțiuni după reroll")
		for key in second:
			check(not first.has(key), "reroll-ul înlocuiește toate cele 3 (%s)" % key)
		check(bool(s.pact.offers[0].rerolled), "reroll marcat")
		var again := Logic.pact_reroll(s, 0)
		check(not again.ok, "un singur reroll")
		eq(again.message, "Ai folosit deja reroll-ul pactelor.", "mesajul celui de-al doilea reroll")
		check(Logic.pact_pick(s, 0, 1).ok, "se poate alege după reroll")
		check(not Logic.pact_reroll(s, 0).ok, "nu mai poți schimba după alegere")
	var s2 := Logic.create(9)
	check(not Logic.pact_reroll(s2, 0).ok and not Logic.pact_pick(s2, 0, 0).ok, "în afara fazei nu se poate nici alege, nici schimba")
	Logic.pact_cfg.rerollMode = "each"
	use_classic()


## Pasul T7: un reroll pe fiecare opțiune; schimbă doar opțiunea aleasă, fără repetări în ofertă.
func test_pact_reroll_each_option_once() -> void:
	use_v1()
	check(Logic.pact_reroll_each(), "v1 are reroll pe opțiune")
	for round_no in [PACT_ROUND_1, PACT_ROUND_2, PACT_ROUND_3]:
		var s := Logic.create(9)
		s.round = round_no
		Logic.pact_open(s)
		var o: Dictionary = s.pact.offers[0]
		eq(o.rerolls, [false, false, false], "trei reroll-uri nefolosite")
		check(not Logic.pact_reroll(s, 0).ok, "fără index nu se schimbă nimic")
		check(not Logic.pact_reroll(s, 0, 3).ok, "index în afara ofertei")
		var first: Array = o.options.duplicate()
		check(Logic.pact_reroll(s, 0, 1).ok, "reroll pe opțiunea 2")
		eq(o.options[0], first[0], "opțiunea 1 rămâne")
		eq(o.options[2], first[2], "opțiunea 3 rămâne")
		check(not first.has(o.options[1]), "opțiunea 2 e alt pact (%s)" % o.options[1])
		eq(o.rerolls, [false, true, false], "doar opțiunea 2 e marcată")
		check(not bool(o.rerolled), "mai sunt reroll-uri")
		eq(Logic.pact_reroll(s, 0, 1).message, "Ai schimbat deja acest pact.", "o dată pe opțiune")
		check(Logic.pact_reroll(s, 0, 0).ok and Logic.pact_reroll(s, 0, 2).ok, "celelalte două")
		check(bool(o.rerolled), "toate folosite")
		var seen := {}
		for key in o.options:
			check(not seen.has(key), "fără repetări după reroll (%s)" % key)
			seen[key] = true
		check(Logic.pact_pick(s, 0, 1).ok, "se poate alege după reroll")
	# determinism: aceeași sămânță și același index, același pact nou
	var a := Logic.create(5)
	var b := Logic.create(5)
	for t in [a, b]:
		t.round = PACT_ROUND_1
		Logic.pact_open(t)
		Logic.pact_reroll(t, 0, 2)
	eq(a.pact.offers[0].options, b.pact.offers[0].options, "reroll determinist")
	use_classic()


func test_pact_pick_rules_and_no_repeat_of_owned_pacts() -> void:
	use_v1()
	var s := Logic.create(4)
	s.round = PACT_ROUND_1
	Logic.pact_open(s)
	check(not Logic.pact_pick(s, 0, 3).ok and not Logic.pact_pick(s, 0, -1).ok, "index în afara ofertei")
	check(not Logic.pact_pick(s, 99, 0).ok, "un loc fără ofertă")
	var chosen: String = s.pact.offers[0].options[1]
	check(Logic.pact_pick(s, 0, 1).ok, "alegerea")
	check(not Logic.pact_pick(s, 0, 0).ok, "o singură alegere")
	eq(s.pacts.size(), 1, "pactul ales stă în stare")
	eq(s.pacts[0].id, chosen, "pactul ales")
	Logic.pact_step(s)
	eq(s.phase, "planning", "după închidere faza revine")
	check(s.get("pact") == null, "oferta s-a șters")
	# la 3-2 pactul deținut nu mai apare în oferta aceluiași jucător (se verifică pe multe semințe)
	var repeats := 0
	for seed_value in range(1, 41):
		var t := take_pact(seed_value, "izvor_de_aur", PACT_ROUND_1)
		t.round = PACT_ROUND_2
		Logic.pact_open(t)
		if t.pact.offers[0].options.has("izvor_de_aur"):
			repeats += 1
	eq(repeats, 0, "un pact deținut nu se mai ofertează aceluiași jucător")
	use_classic()


func test_pact_auto_pick_human_takes_first_and_bots_follow_their_style_without_reroll() -> void:
	use_v1()
	var s := Logic.create(6)
	s.round = PACT_ROUND_1
	Logic.pact_open(s)
	var offers: Dictionary = s.pact.offers.duplicate(true)
	var counts := {}
	for id in s.seats:
		counts[id] = Logic.bot_pact_counts(s, id)   # tabla botului dinaintea alegerii (T6)
	Logic.pact_step(s)
	eq(s.pacts[0].id, offers[0].options[0], "omul care n-a ales primește prima opțiune")
	for id in s.seats:
		var seat: Dictionary = s.seats[id]
		eq(seat.pacts.size(), 1, "botul %d a ales un pact" % id)
		var want: int = Logic.bot_pact_pick(offers[id].options, seat.style, counts[id])
		eq(seat.pacts[0].id, offers[id].options[want], "botul %d (%s) alege după stil" % [id, seat.style])
		check(not bool(offers[id].rerolled), "botul nu folosește reroll-ul")
	# preferințele stilurilor, pe oferte făcute
	eq(Logic.bot_pact_pick(["pamant_bun", "izvor_de_aur", "ochi_ager"], "economie"), 1, "economie: Izvor de Aur")
	eq(Logic.bot_pact_pick(["pamant_bun", "cufar_cu_unelte", "ploaie_dupa_seceta"], "economie"), 2, "economie: un pact de economie înaintea celor de luptă")
	eq(Logic.bot_pact_pick(["izvor_de_aur", "ochi_ager", "pamant_bun"], "reroll"), 1, "reroll: Ochi Ager")
	eq(Logic.bot_pact_pick(["izvor_de_aur", "pamant_bun", "inima_de_element"], "reroll"), 1, "reroll: apoi luptă")
	eq(Logic.bot_pact_pick(["izvor_de_aur", "lectie_grabita", "pamant_bun"], "nivel"), 1, "nivel: Lecție Grăbită")
	eq(Logic.bot_pact_pick(["lectie_grabita", "scara_de_lemn", "pamant_bun"], "nivel"), 1, "nivel: Scară de Lemn întâi")
	eq(Logic.bot_pact_pick(["pamant_bun", "spade_ascutite", "inima_de_element"], "economie"), 0, "fără preferință: prima")
	use_classic()


func test_pact_bots_take_heart_of_element_only_when_it_can_complete_a_threshold() -> void:
	use_v1()
	var options := ["izvor_de_aur", "pamant_bun", "inima_de_element"]
	var empty := {"mugur": 0, "val": 0, "venin": 0, "jar": 0, "fulger": 0, "lut": 0, "vant": 0}
	eq(Logic.element_boost_chance(empty), 0.0, "niciun element la un pas de prag")
	eq(Logic.bot_pact_pick(options, "economie", empty), 0, "fără prag aproape, stilul își păstrează pactul")
	var near := {"mugur": 1, "val": 1, "venin": 1, "jar": 1, "fulger": 0, "lut": 0, "vant": 0}
	check(Logic.element_boost_chance(near) >= float(Logic.pact_cfg.botElementMin), "patru din șapte elemente ar atinge pragul")
	for style in Logic.STYLES:
		eq(Logic.bot_pact_pick(options, style, near), 2, "%s: Inimă de Element cu patru elemente la un pas de prag" % style)
	eq(Logic.bot_pact_pick(options, "economie"), 0, "fără tablă (apelul vechi) regula nu se aplică")
	# un element deja la prag maxim nu mai e „la un pas” (Venin are doar treapta 2)
	var done := {"mugur": 3, "val": 3, "venin": 2, "jar": 2, "fulger": 2, "lut": 2, "vant": 2}
	eq(Logic.element_boost_chance(done), 0.0, "elementele deja la prag nu mai contează")
	use_classic()


func test_pact_economy_effects() -> void:
	use_v1()
	var base := Logic.create(3)
	var s := take_pact(3, "comoara_mica", PACT_ROUND_1)
	eq(s.gold, base.gold + 10, "Comoară Mică: +10 aur")
	s = take_pact(3, "lectie_grabita", PACT_ROUND_1)
	var ref := Logic.create(3)
	Logic.grant_xp(ref, 8)
	eq([s.level, s.xp], [ref.level, ref.xp], "Lecție Grăbită: +8 XP")
	s = take_pact(3, "cufar_cu_unelte", PACT_ROUND_1)
	eq(s.bag.size(), base.bag.size() + 2, "Cufăr cu Unelte: 2 componente")
	for key in s.bag:
		check(Logic.is_component(key), "doar componente: " + key)
	s = take_pact(3, "izvor_de_aur", PACT_ROUND_1)
	var inc := Logic.income(s, true)
	eq(inc.total, Logic.income(base, true).total + 1, "Izvor de Aur: +1 aur pe rundă (T6)")
	eq(inc.pact, 1, "câmpul `pact` al venitului")
	s = take_pact(3, "ploaie_dupa_seceta", PACT_ROUND_1)
	eq(Logic.income(s, false, true).pact, 1, "Ploaie după Secetă: +1 după înfrângere")
	eq(Logic.income(s, true, false).pact, 0, "nimic după victorie")
	eq(Logic.income(s, false, false).pact, 0, "nimic după remiză")
	s = take_pact(3, "camara_plina", PACT_ROUND_1)
	s.gold = 100
	base.gold = 100
	eq(Logic.income(s, true).interest, mini(Logic.rules.maxInterest + 2, 100 / Logic.rules.interestStep), "Cămară Plină: dobânda maximă +2")
	eq(Logic.income(base, true).interest, Logic.rules.maxInterest, "fără pact: plafonul obișnuit")
	s = take_pact(3, "scara_de_lemn", PACT_ROUND_1)
	s.gold = 50
	var ref2 := Logic.create(3)
	Logic.grant_xp(ref2, Logic.rules.xpPurchase + 1)
	var before_gold: int = s.gold
	check(Logic.buy_xp(s).ok, "cumpărarea de XP")
	eq(s.gold, before_gold - Logic.rules.xpCost, "costul rămâne același")
	eq([s.level, s.xp], [ref2.level, ref2.xp], "Scară de Lemn: fiecare XP cumpărat dă +1")
	use_classic()


func test_pact_free_reroll_each_round() -> void:
	use_v1()
	var s := take_pact(5, "ochi_ager", PACT_ROUND_1)
	s.gold = 20
	check(s.get("freeReroll", false), "Ochi Ager: primul reroll e gratuit")
	check(Logic.reroll(s).ok, "primul reroll")
	eq(s.gold, 20, "gratuit")
	check(Logic.reroll(s).ok, "al doilea reroll")
	eq(s.gold, 20 - Logic.rules.rerollCost, "al doilea se plătește")
	Logic.pact_refresh(s)
	check(Logic.reroll(s).ok and s.gold == 20 - Logic.rules.rerollCost, "runda următoare: din nou gratuit")
	var plain := Logic.create(5)
	plain.gold = 20
	Logic.reroll(plain)
	eq(plain.gold, 20 - Logic.rules.rerollCost, "fără pact se plătește")
	# un loc fără bani poate face rerollul gratuit
	var poor := take_pact(5, "ochi_ager", PACT_ROUND_1)
	poor.gold = 0
	check(Logic.reroll(poor).ok, "gratuit și fără aur")
	check(not Logic.reroll(poor).ok, "apoi cere aur")
	use_classic()


func test_pact_combat_effects_stat_multipliers_and_player_hp() -> void:
	use_v1()
	var guard := line_of_role("guard")
	var striker := line_of_role("striker")
	var channeler := line_of_role("channeler")
	var plain := {}
	var s := take_pact(7, "pamant_bun")
	for line in [guard, striker, channeler]:
		var base := lone_actor(plain, line)
		var boosted := lone_actor(s, line)
		eq(boosted.stats.hp, Logic.jsround(base.stats.hp * 1.08), "Pământ Bun: PV ×1,08 (%s)" % line)
		eq(boosted.stats.attack, base.stats.attack, "atacul rămâne (%s)" % line)
	s = take_pact(7, "spade_ascutite")
	eq(lone_actor(s, striker).stats.attack, Logic.jsround(lone_actor(plain, striker).stats.attack * 1.12), "Spade Ascuțite: atac ×1,12 pentru Atacatori")
	eq(lone_actor(s, guard).stats.attack, lone_actor(plain, guard).stats.attack, "Gardienii nu primesc")
	s = take_pact(7, "scut_de_rachita")
	eq(lone_actor(s, guard).stats.hp, Logic.jsround(lone_actor(plain, guard).stats.hp * 1.15), "Scut de Răchită: PV ×1,15 pentru Gardieni")
	eq(lone_actor(s, striker).stats.hp, lone_actor(plain, striker).stats.hp, "Atacatorii nu primesc")
	s = take_pact(7, "cerneala_veche")
	eq(lone_actor(s, channeler).stats.power, Logic.jsround(lone_actor(plain, channeler).stats.power * 1.15), "Cerneală Veche: putere ×1,15 pentru Canalizatori")
	eq(lone_actor(s, guard).stats.power, lone_actor(plain, guard).stats.power, "Gardienii nu primesc putere")
	var hp_before: int = Logic.create(7).players[0].hp
	s = take_pact(7, "radacini_adanci")
	eq(s.players[0].hp, hp_before + 20, "Rădăcini Adânci: +20 PV pentru jucător")
	# pactul se compune cu obiectele într-o singură rotunjire și se vede în lupta reală
	var geared := Logic.create(7)
	geared.pacts = [{"id": "pamant_bun"}]
	var unit := Logic.make_unit(geared, guard)
	unit.items = ["scoica"]
	var entries: Array = Logic.with_pacts(geared, [{"unit": unit, "slot": 0}])
	var with_item_and_pact: int = Logic.make_actors(entries, "home")[0].stats.hp
	var item_only: int = Logic.make_actors([{"unit": unit, "slot": 0}], "home")[0].stats.hp
	eq(with_item_and_pact, Logic.jsround(Logic.describe(unit).hp * 1.10 * 1.08), "pactul și obiectul se compun (o rotunjire)")
	check(with_item_and_pact > item_only, "pactul adaugă peste obiect")
	use_classic()


func test_pact_battle_uses_the_holders_pacts_for_player_and_rivals() -> void:
	use_v1()
	var s := kit(Logic.create(11))
	s.pacts = [{"id": "pamant_bun"}]
	s.seats[1]["pacts"] = [{"id": "pamant_bun"}]
	var mine: Array = Logic.team_of(s, s.players[0])
	var rival: Array = Logic.team_of(s, s.players[1])
	check(mine.size() > 0 and mine[0].has("pacts"), "echipa jucătorului poartă pactele")
	check(rival.size() > 0 and rival[0].has("pacts"), "echipa unui rival poartă pactele lui")
	var plain := kit(Logic.create(11))
	var bare: Array = Logic.team_of(plain, plain.players[0])
	check(not bare[0].has("pacts"), "fără pacte echipa e neschimbată")
	var hp_boosted: int = Logic.make_actors(mine, "home")[0].maxHp
	var hp_plain: int = Logic.make_actors(bare, "home")[0].maxHp
	check(hp_boosted > hp_plain, "lupta jucătorului vede pactul")
	use_classic()


func test_pact_heart_of_element_adds_one_to_the_drawn_element() -> void:
	use_v1()
	var s := take_pact(8, "inima_de_element")
	var entry: Dictionary = s.pacts[0]
	check(entry.has("element") and Logic.traits[entry.element].kind == "element", "elementul tras la ofertare: " + str(entry.get("element")))
	var bonus := Logic.pact_trait_bonus(s.pacts)
	eq(bonus, {entry.element: 1}, "bonusul de numărare")
	var line := ""
	for l in Logic.lines:
		if Logic.species[l].types.has(entry.element):
			line = l
			break
	var unit := Logic.make_unit(s, line)
	eq(Logic.trait_counts([unit], bonus)[entry.element], Logic.trait_counts([unit])[entry.element] + 1, "+1 la numărare")
	var with_pact := lone_actor(s, line)
	var without := lone_actor({}, line)
	check(JSON.stringify([with_pact.stats, with_pact.shield, with_pact.mana]) != JSON.stringify([without.stats, without.shield, without.mana]), "o singură unitate atinge pragul de 2 cu pactul")
	# același seed, același element (determinism)
	eq(take_pact(8, "inima_de_element").pacts[0].element, entry.element, "elementul e determinist")
	use_classic()


func test_pact_new_friend_gives_a_star_unit_of_the_highest_unlocked_cost() -> void:
	use_v1()
	var s := Logic.create(12)
	s.level = 7
	s.round = PACT_ROUND_3
	Logic.pact_open(s)
	s.pact.offers[0].options[0] = "prieten_nou"
	var owned_before := Logic.owned(s).size()
	var pool_before: int = 0
	for l in Logic.lines:
		pool_before += s.pool[l]
	check(Logic.pact_pick(s, 0, 0).ok, "alege Prieten Nou")
	var added := Logic.owned(s).filter(func(e): return e.unit.rank == 1)
	eq(Logic.owned(s).size(), owned_before + 1, "o unitate nouă")
	eq(added.size(), 1, "de rang ★")
	var weights: Array = Logic.rules.shopOdds["7"]
	var top := 0
	for c in weights.size():
		if weights[c] > 0:
			top = c + 1
	eq(Logic.species[added[0].unit.line].cost, top, "de costul maxim deblocat la nivelul 7")
	var pool_after: int = 0
	for l in Logic.lines:
		pool_after += s.pool[l]
	eq(pool_after, pool_before - 3, "stocul comun scade cu cele 3 copii")
	balanced(s, "stocul după Prieten Nou")
	use_classic()


## Pasul T7: banca plină și tabla la plafon înaintea pactului; unitatea nu trece peste plafon și `bot_position` nu cade.
func test_pact_new_friend_respects_the_board_cap_with_a_full_bench() -> void:
	use_v1()
	var s := blank(12)
	s.round = PACT_ROUND_3
	var seat: Dictionary = s.seats[1]
	seat.level = 5
	var cheap: Array = Logic.lines.filter(func(l): return Logic.species[l].cost <= 2)
	var n := 0
	for slot in seat.bench.size():
		seat.bench[slot] = Logic.make_unit(seat, cheap[n % cheap.size()])
		n += 1
	for slot in seat.level:
		seat.board[slot] = Logic.make_unit(seat, cheap[n % cheap.size()])
		n += 1
	Logic.recount_stock(s)
	var owned_before := Logic.owned(seat).size()
	var gold_before: int = seat.gold
	Logic.pact_open(s)
	s.pact.offers[1].options[0] = "prieten_nou"
	check(Logic.pact_pick(s, 1, 0).ok, "botul alege Prieten Nou")
	check(Logic.deployed(seat).size() <= seat.level, "tabla rămâne la plafon: %d" % Logic.deployed(seat).size())
	eq(Logic.owned(seat).size(), owned_before, "fără loc, unitatea se vinde")
	check(seat.gold > gold_before, "aurul vânzării")
	balanced(s, "stocul după Prieten Nou fără loc")
	Logic.bot_position(seat)
	eq(Logic.owned(seat).size(), owned_before, "bot_position nu pierde unități")
	check(Logic.deployed(seat).size() <= seat.level, "după poziționare tabla are cel mult nivelul")
	balanced(s, "stocul după poziționare")
	use_classic()


## Pasul T7: fără 3 copii la costul maxim, pactul coboară la un cost mai mic, apoi la rangul 0.
func test_pact_new_friend_falls_back_to_a_lower_cost_then_rank_zero() -> void:
	use_v1()
	var s := blank(12)
	s.level = 7
	s.round = PACT_ROUND_3
	var weights: Array = Logic.rules.shopOdds["7"]
	var top := 0
	for c in weights.size():
		if weights[c] > 0:
			top = c + 1
	for l in Logic.lines:
		if Logic.species[l].cost == top:
			s.pool[l] = 2
	Logic.pact_open(s)
	s.pact.offers[0].options[0] = "prieten_nou"
	check(Logic.pact_pick(s, 0, 0).ok, "alege Prieten Nou")
	var got := Logic.owned(s)
	eq(got.size(), 1, "o unitate")
	eq(got[0].unit.rank, 1, "tot de rang ★")
	eq(Logic.species[got[0].unit.line].cost, top - 1, "de costul imediat mai mic")
	var t := blank(13)
	t.level = 7
	t.round = PACT_ROUND_3
	for l in Logic.lines:
		t.pool[l] = mini(t.pool[l], 2)
	Logic.pact_open(t)
	t.pact.offers[0].options[0] = "prieten_nou"
	check(Logic.pact_pick(t, 0, 0).ok, "alege Prieten Nou fără 3 copii nicăieri")
	var one := Logic.owned(t)
	eq(one.size(), 1, "tot o unitate")
	eq(one[0].unit.rank, 0, "de rang 0")
	eq(Logic.species[one[0].unit.line].cost, top, "de costul maxim")
	use_classic()


func test_pact_runs_after_the_market_when_both_land_in_the_same_round() -> void:
	use_v1()
	var original: Array = Logic.pact_cfg.rounds.duplicate()
	Logic.pact_cfg.rounds.append("3-1")   # 3-1 are Târg; o facem și rundă cu Pacte
	for key in Logic.pact_cfg.list:
		Logic.pact_cfg.list[key].offered.append("3-1")
	var session := LocalSession.new(14)
	var s: Dictionary = session.state
	s.round = rn("3-1")
	check(Logic.market_due(s) and Logic.pact_due(s), "ambele sunt datorate la 3-1")
	Logic.market_open(s)
	check(not Logic.pact_due(s), "cât timp Târgul e deschis, Pactele așteaptă")
	var guard := 0
	while s.get("market") != null and guard < 20:
		guard += 1
		session.market_step()
	eq(s.phase, "pact", "după Târg urmează Pactele")
	check(s.get("pact") != null, "oferta e deschisă")
	session.pact_step()
	eq(s.phase, "planning", "apoi pregătirea")
	check(not Logic.pact_due(s), "Pactele nu se redeschid în aceeași rundă")
	Logic.pact_cfg.rounds = original
	use_classic()   # datele v1 se reîncarcă la următorul `use_v1`


func test_pact_local_session_intents_and_training_wait() -> void:
	use_v1()
	var session := LocalSession.new(15)
	session.state.round = PACT_ROUND_1   # A5: partida începe cu Târgul de deschidere; Pactele sunt la 2-1
	check(session.open_pact_if_due(), "2-1 începe cu Pacte")
	eq(session.state.phase, "pact", "faza")
	check(LocalSession.INTENTS.has("pact_pick") and LocalSession.INTENTS.has("pact_reroll"), "intențiile există")
	check(not session.intent("pact_pick", {}).ok, "pact_pick cere `index`")
	check(not session.intent("buy", {"slot": 0}).ok, "în Pacte nu se cumpără")
	check(not session.intent("pact_reroll").ok, "T7: reroll-ul cere opțiunea")
	check(session.intent("pact_reroll", {"index": 0}).ok, "reroll pe opțiunea 1")
	check(not session.intent("pact_reroll", {"index": 0}).ok, "doar o dată pe opțiune")
	var chosen: String = session.state.pact.offers[0].options[2]
	check(session.intent("pact_pick", {"index": 2}).ok, "alegere")
	eq(session.state.pact.offers[0].picked, 2, "alegerea rămâne până la închidere (Antrenamentul așteaptă)")
	eq(session.state.phase, "pact", "faza nu se schimbă singură: o închide interfața")
	session.pact_step()
	eq(session.state.phase, "planning", "închidere")
	eq(session.state.pacts[0].id, chosen, "pactul ales")
	for id in session.state.seats:
		eq(session.state.seats[id].pacts.size(), 1, "boții au ales la închidere")
	use_classic()


func test_pact_full_games_are_deterministic_and_bots_collect_pacts() -> void:
	use_v1()
	var finals: Array = []
	for _run in 2:
		var session := LocalSession.new(21)
		session.open_start_if_due()   # A5: Târgul de deschidere
		var guard := 0
		while session.state.phase != "complete" and session.state.round < old(16) and guard < 80:
			guard += 1
			var st: Dictionary = session.state
			if st.phase == "pact":
				session.intent("pact_pick", {"index": 0})
				session.pact_step()
			elif st.phase == "market":
				while session.state.get("market") != null:
					if session.state.market.window >= 0 and Logic.market_window_ids(session.state, session.state.market.window).has(0):
						session.intent("market_pick", {"index": Logic.market_free(session.state)[0]})
					session.market_step()
			elif st.phase == "planning":
				session.intent("auto_plan", {"style": "economie"})
				session.intent("begin_battle")
				session.intent("finish_battle")
			elif st.phase == "result":
				if st.choice != null and st.choice.picked < 0:
					session.intent("choose_reward", {"index": 0})
				session.intent("advance")
		finals.append(JSON.stringify(session.state, "", true).sha256_text())
		var held := 0
		for id in session.state.seats:
			held += session.state.seats[id].get("pacts", []).size()
		check(held >= 7, "boții au adunat pacte (%d)" % held)
		check(session.state.get("pacts", []).size() >= 1, "jucătorul are pacte")
	eq(finals[0], finals[1], "aceeași sămânță și aceleași alegeri: aceeași stare")
	use_classic()


## O cameră cu `humans` oameni, pornită în faza Pacte.
func pact_room(seed_value: int, humans := 2) -> Room:
	use_v1()
	var room := Room.new("PACTS", PACT_ROOM)
	var n := [0]
	room.token_source = func(): n[0] += 1; return "tok-%d" % n[0]
	for i in humans:
		room.join("Om%d" % i, 0)
	room.take_outbox()
	room.start(0, seed_value, 0)
	var guard := 0   # A5: camera v1 începe cu Târgul de deschidere și etapa 1; Pactele vin la 2-1
	while room.phase != "pact" and room.phase != "final" and guard < 200:
		guard += 1
		if room.phase == "planning":
			for k in humans:
				room.ready_fight(k, room.phase_started)
		if room.phase != "pact":
			room.tick(room.deadline)
	room.take_outbox()
	return room


func test_room_pact_phase_validation_private_offers_and_early_close() -> void:
	var room := pact_room(3, 2)
	eq(room.phase, "pact", "camera ajunge la Pactele de la 2-1")
	eq(int(room.state.round), PACT_ROUND_1, "runda 2-1")
	var t0: int = room.phase_started
	eq(room.deadline - t0, 500, "ceasul serverului: pact_ms")
	var seq := 1
	eq(room.intent(0, seq, "buy", {"slot": 0}, t0 + 10).message, Room.E_PHASE, "buy în Pacte"); seq += 1
	eq(room.intent(0, seq, "pact_pick", {"index": 5}, t0 + 10).message, Room.E_ARGS, "index în afara ofertei"); seq += 1
	eq(room.intent(0, seq, "pact_pick", {"index": "0"}, t0 + 10).message, Room.E_ARGS, "index nu e întreg"); seq += 1
	eq(room.intent(0, seq, "pact_pick", {}, t0 + 10).message, Room.E_ARGS, "fără index"); seq += 1
	# oferta fiecăruia e privată
	var view0: Dictionary = room.view_for(0)
	var view1: Dictionary = room.view_for(1)
	eq(view0.pact.options, room.state.pact.offers[0].options, "locul 0 își vede oferta")
	eq(view1.pact.options, room.state.pact.offers[1].options, "locul 1 își vede oferta")
	check(not view0.pact.has("offers") and view0.pact.keys().size() == 5, "vederea conține doar oferta proprie")
	var first_options: Array = room.state.pact.offers[0].options.duplicate()
	eq(room.intent(0, seq, "pact_reroll", {}, t0 + 19).message, Room.E_ARGS, "T7: reroll fără index"); seq += 1
	eq(room.intent(0, seq, "pact_reroll", {"index": 7}, t0 + 19).message, Room.E_ARGS, "reroll cu index greșit"); seq += 1
	var r := room.intent(0, seq, "pact_reroll", {"index": 0}, t0 + 20)
	seq += 1
	check(r.ok, "reroll online")
	check(not room.intent(0, seq, "pact_reroll", {"index": 0}, t0 + 21).ok, "al doilea reroll pe aceeași opțiune refuzat")
	seq += 1
	eq(room.view_for(0).pact.rerolls, [true, false, false], "vederea arată reroll-ul folosit pe opțiune")
	check(room.state.pact.offers[0].options != first_options, "oferta s-a schimbat")
	room.take_outbox()
	var chosen: String = room.state.pact.offers[0].options[1]
	check(room.intent(0, seq, "pact_pick", {"index": 1}, t0 + 30).ok, "alegerea locului 0")
	seq += 1
	eq(room.phase, "pact", "încă așteaptă al doilea om")
	eq(room._public_seat(0, 1).pacts[0].id, chosen, "pactul ales e public")
	eq(room.view_for(1).seats[1].pacts[0].id, chosen, "ceilalți îl văd în vederea lor (locul 0 apare ca 1, cu 0 și k schimbate)")
	check(not room.intent(0, seq, "pact_pick", {"index": 0}, t0 + 31).ok, "o singură alegere")
	seq += 1
	check(room.intent(1, 1, "pact_pick", {"index": 0}, t0 + 40).ok, "alegerea locului 1")
	eq(room.phase, "planning", "au ales toți oamenii: Pactele se închid mai devreme")
	var steps := room.journal().filter(func(e): return e.k == "pact_step")
	eq(steps.size(), 1, "jurnalul are închiderea")
	eq(steps[0].reason, "early", "închidere anticipată")
	for id in room.state.seats:
		if id >= 2:
			eq(room.state.seats[id].get("pacts", []).size(), 1, "boții au ales la închidere (loc %d)" % id)
	check(not room.intent(0, seq, "pact_pick", {"index": 0}, t0 + 50).ok, "în pregătire nu mai merge")
	eq(room.view_for(0).pact, null, "vederea nu mai are oferta")
	use_classic()


func test_room_pact_timeout_picks_the_first_option_and_replay_matches() -> void:
	var room := pact_room(4, 1)
	var first: String = room.state.pact.offers[0].options[0]
	room.tick(room.deadline)
	eq(room.phase, "planning", "expirarea închide Pactele")
	eq(room.state.pacts[0].id, first, "la expirare se alege prima opțiune")
	# o partidă până dincolo de 3-2, cu alegeri și reroll-uri din intenții
	var now: int = room.deadline
	var seq := 10
	var guard := 0
	while room.state.round < old(9) and room.phase != "final" and guard < 300:
		guard += 1
		if room.phase == "planning":
			room.ready_fight(0, now)
		elif room.phase == "pact" and room.state.round == PACT_ROUND_2:
			room.intent(0, seq, "pact_reroll", {"index": 2}, now)
			seq += 1
			room.intent(0, seq, "pact_pick", {"index": 2}, now)
			seq += 1
		if room.deadline > now:
			now = room.deadline
		room.tick(now)
	eq(room.journal().filter(func(e): return e.k == "pact_open").size(), 0, "pact_open nu e în jurnalul de reluare")
	check(room.log.filter(func(e): return e.k == "pact_open").size() >= 2, "jurnalul are cel puțin două deschideri de Pacte")
	var journal: Array = JSON.parse_string(JSON.stringify(room.journal()))
	var replay: RefCounted = Room.replay(journal, PACT_ROOM)
	eq(replay.state_digest(), room.state_digest(), "rejucarea jurnalului cu Pacte dă aceeași stare")
	eq(replay.phase, room.phase, "aceeași fază")
	check(room.state.pacts.size() >= 2, "omul a trecut prin două alegeri")
	use_classic()


# ───────────────────────── T7: stocul și formatul v1 ─────────────────────────

## Valorile T7 intră doar în v1: seriile 2/5/6 (lista înlocuiește lista clasică, nu se amestecă), daunele, stocul, Târgul la 2-4.
func test_t7_v1_rules_replace_streaks_damage_pool_and_markets_at_1_1_and_3_1() -> void:
	use_v1()
	eq(Logic.rules.streakBonuses, [{"min": 2, "bonus": 1}, {"min": 5, "bonus": 1}, {"min": 6, "bonus": 1}], "seriile v1 înlocuiesc lista")
	eq([Logic.streak_gold(1), Logic.streak_gold(2), Logic.streak_gold(4), Logic.streak_gold(5), Logic.streak_gold(-6), Logic.streak_gold(9)], [0, 1, 1, 2, 3, 3], "aurul din serie v1")
	eq(Logic.rules.roundDamage, {"base": -1, "perStage": 2, "perSurvivor": 1}, "daunele v1")
	var home := {"hp": 100}
	var away := {"hp": 100}
	var dmg := Logic.apply_round_damage(rn("2-1"), {"winner": "away", "awayAlive": 2, "homeAlive": 0}, home, away, false)
	eq(dmg.homeDamage, 5, "etapa 2: −1 + 2×2 + 2 unități")
	eq(Logic.rules.poolSize, {"1": 32, "2": 27, "3": 22, "4": 18, "5": 12}, "stocul v1 (T8: 32/27/22 cu 5 familii pe cost)")
	var s := Logic.create(3)
	for round_no in range(1, 12):   # A5: Târgul de deschidere la 1-1, apoi 3-1 (etapa 2 nu mai are Târg)
		s.round = round_no
		eq(Logic.market_due(s), Logic.contest_round(round_no).label in ["1-1", "3-1"], "Târg la %s" % Logic.contest_round(round_no).label)
	s.round = 1
	Logic.market_open(s)
	for offer in s.market.offers:
		eq(int(Logic.species[offer.line].cost), 1, "costul 1 la Târgul de deschidere")
	while not Logic.market_step(s):
		pass
	balanced(s, "stocul după Târgul de deschidere")
	use_classic()
	eq(Logic.rules.streakBonuses.map(func(b): return int(b.min)), [2, 4, 5], "clasicul păstrează seriile")
	eq(int(Logic.rules.roundDamage.base), 2, "clasicul păstrează daunele")
	eq(int(Logic.rules.poolSize["1"]), 24, "clasicul păstrează stocul")


## Pasul T8: profilul v1 are cel puțin 5 familii la fiecare dintre costurile 1–3 (5/5/5/2/2), cu numele și formele
## noi complete; clasicul rămâne la 3/3/2, iar setul extins la 3/4/3/2/2.
func test_t8_v1_has_five_families_per_cost_1_to_3() -> void:
	use_v1()
	var per_cost := {}
	for line in Logic.lines:
		var c := int(Logic.species[line].cost)
		per_cost[c] = int(per_cost.get(c, 0)) + 1
	eq(per_cost, {1: 5, 2: 5, 3: 5, 4: 2, 5: 2}, "v1: familii pe cost")
	var roles := {}
	for line in Logic.lines:
		roles[Logic.species[line].role] = int(roles.get(Logic.species[line].role, 0)) + 1
	eq(roles, {"guard": 6, "striker": 6, "channeler": 7}, "v1: linii pe rol")
	for line in ["coifel", "dropita", "saltarel", "lorel", "spumel"]:
		var sp: Dictionary = Logic.species[line]
		eq(sp.forms.size(), 3 if int(sp.cost) == 1 else 2, "%s: forme după cost" % line)
		eq([sp.names.size(), sp.moves.size()], [sp.forms.size(), sp.forms.size()], "%s: nume și mișcări pe formă" % line)
		check(Logic.abilities.has(sp.effect), "%s: abilitatea %s există" % [line, sp.effect])
		check(Logic.traits.has(sp.role) and Logic.traits.has(sp.types[0]), "%s: rolul și elementul au sinergii" % line)
	eq(Logic.abilities.adapost, {"kind": "shieldAround", "radius": 1, "portion": 0.08,
		"description": "Completează scutul până la 8% din PV maximi pentru sine și aliații la 1 hexagon."}, "abilitatea adăpost")
	# Dropiță completează scutul la 8% pentru sine și pentru vecinul de lângă ea, nu și pentru cel de la 2 hexagoane.
	var acts := Logic.make_actors(team("h", [["dropita", 0], ["coralici", 1], ["jaralus", 3]]), "home")
	var drop: Dictionary = acts[0]
	drop.mana = Logic.rules.mana.castAt
	var foe: Dictionary = Logic.make_actors(team("a", [["bursucel", 0]]), "away")[0]
	Logic.strike(drop, foe, [foe], 0, {"t": 0, "events": []}, acts + [foe])
	eq([acts[0].shield, acts[1].shield, acts[2].shield], [int(Logic.jsround(acts[0].maxHp * 0.08)), int(Logic.jsround(acts[1].maxHp * 0.08)), 0], "adăpost: el și vecinul")
	Logic.reload_data(true, false)
	var expanded := {}
	for line in Logic.lines:
		expanded[int(Logic.species[line].cost)] = int(expanded.get(int(Logic.species[line].cost), 0)) + 1
	eq(expanded, {1: 3, 2: 4, 3: 3, 4: 2, 5: 2}, "setul extins rămâne 3/4/3/2/2")
	use_classic()
	eq(Logic.lines.size(), 8, "clasicul rămâne cu 8 familii")
	check(not Logic.abilities.has("adapost"), "clasicul nu are adăpost")


## Pasul T7: pe semințele 1–6 (v1, jucătorul condus de un stil), stocul rămâne echilibrat, tablele nu trec de nivel,
## magazinele nu au locuri goale în etapele 2–4, iar la 4-1 băncile boților nu mai blochează costul 1.
func test_t7_stock_stays_open_on_seeds_1_to_6() -> void:
	use_v1()
	var bench_c1 := 0.0
	var samples := 0
	var empty := 0
	var slots := 0
	var mid_stock := 0
	for seed_value in range(1, 7):
		var s := Logic.create(seed_value)
		s["online"] = true
		if Logic.market_due(s):
			Logic.market_run(s)   # A7: Târgul de deschidere de la 1-1
		var guard := 0
		while not Logic.match_over(s) and guard < Logic.MAX_ROUNDS:
			guard += 1
			if s.phase == "planning":
				var c := Logic.contest_round(s.round)
				balanced(s, "semința %d, %s" % [seed_value, c.label])
				for id in s.seats:
					if s.players[id].hp > 0:
						var seat: Dictionary = s.seats[id]
						check(Logic.deployed(seat).size() <= seat.level, "tabla botului %d la %s" % [id, c.label])
						if c.stage >= 2 and c.stage <= 4:
							empty += seat.shop.count(null)
							slots += seat.shop.size()
						if c.label == "4-1":
							for e in Logic.owned(seat):
								if e.zone == "bench" and Logic.species[e.unit.line].cost == 1:
									bench_c1 += Logic.copies(e.unit)
				if c.stage >= 2 and c.stage <= 4:
					empty += s.shop.count(null)
					slots += s.shop.size()
				if c.label == "4-1":
					samples += 1
					for line in Logic.lines:
						if [2, 3].has(int(Logic.species[line].cost)):
							mid_stock += s.pool[line]
				s["style"] = Logic.STYLES[seed_value % 3]
				Logic.bot_plan(s, s.round)
				s.erase("style")
				Logic.begin_battle(s)
				Logic.finish_battle(s)
				if s.phase != "result":
					continue
				if s.choice != null:
					Logic.choose_reward(s, 0)
				Logic.advance(s)
			else:
				Logic.advance_bots(s)
				s.round += 1
			if Logic.market_due(s):
				Logic.market_run(s)
			if Logic.pact_due(s):
				Logic.pact_run(s)
			if s.phase != "planning":
				Logic.plan_bots(s)
				Logic.settle_round(s, null)
	check(samples >= 5, "jucătorul ajunge la 4-1 (%d semințe)" % samples)
	var per_match := bench_c1 / maxi(1, samples)
	check(per_match <= 30.0, "copii de cost 1 în băncile boților la 4-1: %.1f (înainte de T7: 49)" % per_match)
	check(mid_stock / maxi(1, samples) >= 20, "costurile 2–3 au stoc la 4-1: %d" % (mid_stock / maxi(1, samples)))
	# A7: locurile goale erau în magazinele blocate de boții care intrau în etapa 2 fără aur (A6: 2,1%); cu 4 aur la 1-3
	# și aur în loc de unitate la 1-2, plus Târgul de deschidere jucat aici, sunt ~0,3%. Pragul revine la 1%.
	check(empty * 100 <= slots, "locuri goale în etapele 2–4: %d din %d" % [empty, slots])
	print("  T7 stoc: cost 1 în băncile boților la 4-1 = %.1f, stoc cost 2–3 = %d, locuri goale %d/%d" % [per_match, mid_stock / maxi(1, samples), empty, slots])
	use_classic()


# ───────────────────────── T5: avatarul și seriile la vedere ─────────────────────────

const AvatarView := preload("res://scripts/avatar_view.gd")
const StreakIcon := preload("res://scripts/streak_icon.gd")
const MainScript := preload("res://scripts/main.gd")


func test_t5_avatar_choice_is_saved_in_settings_and_clamped() -> void:
	var path := "user://t5_settings_test.cfg"
	for kind in AvatarView.KINDS.size():
		var cf := ConfigFile.new()
		cf.set_value("audio", "volume", 0.5)
		AvatarView.save_kind(cf, kind)
		eq(cf.save(path), OK, "settings.cfg se scrie (%d)" % kind)
		var back := ConfigFile.new()
		eq(back.load(path), OK, "settings.cfg se citește")
		eq(AvatarView.load_kind(back), kind, "însoțitorul %d se păstrează" % kind)
		eq(String(back.get_value("general", "avatar")), String(AvatarView.KINDS[kind].id), "în fișier stă id-ul text")
		eq(float(back.get_value("audio", "volume")), 0.5, "restul setărilor rămân")
	var cf := ConfigFile.new()
	eq(AvatarView.load_kind(cf, 2), 2, "fără valoare salvată se folosește cea implicită")
	# C2: valorile vechi (numerele de la T5: lămpaș, ghindă, felinar, piatră) și cele străine merg pe însoțitorul implicit
	for old in [0, 1, 3, 99, -4]:
		cf.set_value("general", "avatar", old)
		eq(AvatarView.load_kind(cf), 0, "valoarea veche %d se mută pe însoțitorul implicit" % old)
	cf.set_value("general", "avatar", "lampa")
	eq(AvatarView.load_kind(cf), 0, "un id necunoscut devine implicit")
	cf.set_value("general", "avatar", "vestitor")
	eq(AvatarView.load_kind(cf), 5, "un id valid se găsește")
	eq(AvatarView.KINDS.size(), 6, "șase însoțitori")
	eq(Room.AVATARS, AvatarView.KINDS.size(), "serverul validează tot 6 indici")
	var cat = AvatarView.catalog()
	for kind in AvatarView.KINDS:
		check(cat.companions.has(kind.id), "catalogul are însoțitorul %s" % kind.id)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_c3_walk_area_goes_around_blocks_and_stays_inside() -> void:
	var Walk := preload("res://scripts/walk_area.gd")
	var area = Walk.new(Rect2(-9.2, -7.6, 18.4, 17.0), [Rect2(-1.0, -1.0, 2.0, 2.0)])
	check(area.contains(Vector2(8.0, 0.0)), "în zonă se merge")
	check(not area.contains(Vector2(0.0, 0.0)), "în obstacol nu")
	check(not area.contains(Vector2(12.0, 0.0)), "în afara zonei nu")
	check(area.contains(area.nearest(Vector2(0.5, 0.0))), "un punct din obstacol iese lângă el")
	check(area.contains(area.nearest(Vector2(30.0, 30.0))), "un punct îndepărtat se taie în zonă")
	eq(area.path(Vector2(-8.0, 8.5), Vector2(-8.0, 4.0)), [Vector2(-8.0, 4.0)], "pe un drum liber: linie dreaptă")
	var around: Array = area.path(Vector2(-4.0, 0.0), Vector2(4.0, 0.0))
	check(around.size() >= 3, "drumul ocolește obstacolul prin colțuri (%d puncte)" % around.size())
	eq(around.back(), Vector2(4.0, 0.0), "drumul se termină la țintă")
	var cur := Vector2(-4.0, 0.0)
	for q in around:
		check(not area.blocked(cur, q) and area.contains(q), "segmentul %s → %s nu taie obstacolul" % [cur, q])
		cur = q
	var straight := Vector2(-4.0, 0.0).distance_to(Vector2(4.0, 0.0))
	check(Walk.length(Vector2(-4.0, 0.0), around) > straight, "ocolirea e mai lungă decât linia dreaptă")
	check(area.blocked(Vector2(-4.0, 0.0), Vector2(4.0, 0.0)), "linia dreaptă prin obstacol e blocată")


func test_a3_walk_area_covers_the_platform_the_board_and_never_the_void() -> void:
	var Walk := preload("res://scripts/walk_area.gd")
	var area = Walk.standard()
	for p in [Vector2(0, 0), Vector2(0, 6.5), Vector2(-5.0, -4.0), Vector2(8.3, 0), Vector2(0, 9.5), Vector2(0, -7.5), Vector2(-9.4, 0)]:
		check(area.contains(p), "%s e de mers" % p)
	for p in [Vector2(9.4, 9.7), Vector2(-9.4, -7.6), Vector2(12.0, 0), Vector2(0, 11.0), Vector2(0, -8.5), Vector2(7.74, 6.8), Vector2(-7.74, -6.8)]:
		check(not area.contains(p), "%s (gol, decor sau piatră de colț) nu e de mers" % p)
		check(area.contains(area.nearest(p)), "%s se aduce în zonă (%s)" % [p, area.nearest(p)])
	# nimic din zonă nu iese de pe platformă, iar orice drum din eșantion rămâne în ea
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bad := 0
	for i in 300:
		var a: Vector2 = area.nearest(Vector2(rng.randf_range(-12, 12), rng.randf_range(-10, 12)))
		var b: Vector2 = area.nearest(Vector2(rng.randf_range(-12, 12), rng.randf_range(-10, 12)))
		var cur := a
		for q in area.path(a, b):
			for k in 41:
				var at: Vector2 = cur.lerp(q, k / 40.0)
				var d: Vector2 = ((at - Walk.PLATFORM_CENTER) / Walk.PLATFORM_HALF).abs()
				if not area.contains(at) or pow(d.x, 3.0) + pow(d.y, 3.0) > 1.0:
					bad += 1
			cur = q
		if cur != b:
			bad += 1
	eq(bad, 0, "300 de drumuri rămân pe platformă și ajung la țintă")
	eq(area.path(Vector2(-8.0, 0.0), Vector2(8.0, 0.0)), [Vector2(8.0, 0.0)], "peste tablă se trece drept")
	var round_stone: Array = area.path(Vector2(-9.0, 6.8), Vector2(-6.0, 6.8))
	check(round_stone.size() >= 2, "o piatră de colț se ocolește (%s)" % str(round_stone))


func test_a3_market_ring_walk_stays_between_the_units_and_the_edge() -> void:
	var Walk := preload("res://scripts/walk_area.gd")
	eq(Walk.ring_path(Vector2(-6.0, 0.0), Vector2(-5.0, 3.0), 4.6, 5.9), [Vector2(-5.0, 3.0)], "pe aceeași parte: drept")
	for to in [Vector2(5.9, 0.0), Vector2(0.0, -7.0), Vector2(4.0, 4.0)]:
		var cur := Vector2(-5.9, 0.0)
		for q in Walk.ring_path(cur, to, 4.6, 5.9):
			check(Geometry2D.get_closest_point_to_segment(Vector2.ZERO, cur, q).length() >= 4.55, "segmentul %s → %s ocolește mijlocul" % [cur, q])
			cur = q
		eq(cur, to, "drumul se termină la țintă")
	check(is_equal_approx(Walk.ring_clamp(Vector2(1.0, 0.0), 4.6, 7.4).length(), 4.6), "din mijloc se iese pe inel")
	check(is_equal_approx(Walk.ring_clamp(Vector2(0.0, 12.0), 4.6, 7.4).length(), 7.4), "din afară se intră pe inel")


func test_a3_walk_height_follows_the_dais_and_bench() -> void:
	var Walk := preload("res://scripts/walk_area.gd")
	eq(Walk.GROUND, Arena.GROUND_Y, "pavajul e cel al arenei")
	for tile in [0, 6, 27, 49, 55]:
		var c: Vector3 = BoardGeometry.tile_pos(tile, 7, 8, 1.1)
		eq(Walk.height(Vector2(c.x, c.z)), 0.0, "pe dala %d înălțimea e 0" % tile)
	eq(Walk.height(Vector2(0.0, -9.0 + 1.7)), Walk.STEP_Y, "treapta din spate")
	eq(Walk.height(Vector2(-7.6, 0.0)), Walk.FRAME_Y, "rama tablei")
	eq(Walk.height(Vector2(-9.0, 0.0)), Walk.GROUND, "inelul de pavaj")
	eq(Walk.height(Vector2(0.0, 8.5)), Walk.WOOD_Y, "lemnul pervazului băncii")
	eq(Walk.height(Vector2(0.0, 8.95)), Walk.LEDGE_Y, "piatra pervazului")


func test_a3_companion_walks_on_the_ground_and_keeps_home_on_the_ring() -> void:
	var view: Node3D = AvatarView.new()
	view.setup(0)
	var Walk := preload("res://scripts/walk_area.gd")
	view.ground = func(p: Vector3) -> float: return Walk.height(Vector2(p.x, p.z))
	view.place(Vector3(-9.0, 0, 0))
	check(is_equal_approx(view.position.y, Walk.GROUND), "pus pe pavaj, coboară la el (%f)" % view.position.y)
	eq(view.home, view.position, "locul de odihnă e pe teren")
	view.walk_to(Vector3(0, 0, 0), [Vector3(0, 0, 0)])
	for i in 200:
		view._process(0.05)
	eq(view.position, Vector3(0, 0, 0), "pe tablă urcă la înălțimea dalelor")
	var home: Vector3 = view.home
	view.walk_path(Vector3(2.0, 0, 0))
	eq(view.home, home, "walk_path nu mută locul de odihnă")
	view.free()


func test_c4_emote_is_validated_rate_limited_cosmetic_and_mapped_per_viewer() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.connect_peer(2)
	net.hello(1, "Ana")
	net.hello(2, "Bogdan")
	net.send(1, "create_room")
	var code: String = net.last(1, "joined").code
	net.send(2, "join_room", {"code": code})
	net.send(2, "set_ready", {"ready": true})
	net.step(1100)
	var room: Room = net.server.get_room(code)
	net.send(1, "emote", {"id": "greet"})
	check(net.take(2, "emote").is_empty(), "în lobby emoțiile se ignoră")
	net.send(1, "start")
	var digest: String = room.state_digest()
	var log_size: int = room.log.size()
	net.step(1100)
	net.send(1, "emote", {"id": "greet"})
	var got: Array = net.take(2, "emote")
	eq(got.size(), 1, "celălalt om primește emoția")
	eq(got[0].id, "greet", "cu id-ul trimis")
	eq(got[0].seat, 1, "gazda (loc 0) apare pe locul 1 în vederea lui Bogdan (loc 1)")
	check(net.take(1, "emote").is_empty(), "expeditorul nu primește înapoi emoția")
	net.inbox[2].clear()
	net.send(1, "emote", {"id": "dance"})
	eq(net.take(2, "emote").size(), 0, "a doua în aceeași secundă se ignoră")
	net.step(1100)
	net.inbox[1].clear()
	net.inbox[2].clear()
	for bad in ["", "Greet", "dance ", "x".repeat(50), 7, null, [1], {"a": 1}]:
		net.send(1, "emote", {"id": bad})
	net.send(1, "emote", {})
	net.step(1100)
	eq(net.take(2, "emote").size(), 0, "id-uri necunoscute sau de alt tip se ignoră")
	check(net.take(1, "error").is_empty(), "fără erori pentru cosmetice")
	net.inbox[1].clear()
	net.send(2, "emote", {"id": "anger"})
	var back: Array = net.take(1, "emote")
	eq(back.size(), 1, "și invers")
	eq(back[0].seat, 1, "Bogdan (loc 1) apare pe locul 1 în vederea gazdei")
	eq(room.state_digest(), digest, "emoțiile nu schimbă starea jocului")
	eq(room.log.size(), log_size, "nici jurnalul")
	# flood: 100 de emoții într-o secundă → cel mult una ajunge; conexiunea nu e închisă înainte de limita de mesaje
	net.step(1100)
	net.inbox[2].clear()
	for i in 15:
		net.send(1, "emote", {"id": "dance"})
	eq(net.take(2, "emote").size(), 1, "un flood de emoții: doar una trece")
	net.server.free()


func test_c4_avatar_emotes_play_catalog_clips_and_return_to_idle() -> void:
	for i in AvatarView.KINDS.size():
		var view: Node3D = AvatarView.new()
		view.setup(i)
		var id: String = AvatarView.KINDS[i].id
		var c: Dictionary = AvatarView.catalog().companions[id]
		for e in ["greet", "dance", "anger", "jump"]:
			check(view.emote(e), "%s: %s pornește din odihnă" % [id, e])
			eq(view.mode, "emote", "%s: modul emote" % id)
			eq(view._player.current_animation, String(c.clips[e].clip), "%s: %s joacă clipul din catalog" % [id, e])
			check(not view.emote("greet"), "%s: nu se suprapun emoțiile" % id)
			view.mode = "idle"
			view.current = ""
		check(not view.emote("necunoscut"), "%s: id necunoscut se ignoră" % id)
		view.free()


func test_c6_companion_move_is_validated_in_zone_rate_limited_and_cosmetic() -> void:
	var net := fake_net()
	net.connect_peer(1)
	net.connect_peer(2)
	net.hello(1, "Ana")
	net.hello(2, "Bogdan")
	net.send(1, "create_room")
	var code: String = net.last(1, "joined").code
	net.send(2, "join_room", {"code": code})
	net.send(2, "set_ready", {"ready": true})
	net.step(1100)
	var room: Room = net.server.get_room(code)
	net.send(1, "companion_move", {"x": 8.0, "z": 4.0})
	check(net.take(2, "companion_move").is_empty(), "în lobby se ignoră")
	net.send(1, "start")
	var digest: String = room.state_digest()
	var log_size: int = room.log.size()
	net.step(1100)
	net.inbox[1].clear()
	net.inbox[2].clear()
	net.send(1, "companion_move", {"x": 8.0, "z": 4.0})
	var got: Array = net.take(2, "companion_move")
	eq(got.size(), 1, "celălalt om primește destinația")
	eq([got[0].x, got[0].z, got[0].seat], [8.0, 4.0, 1], "coordonatele și locul din vederea lui (gazda = 1)")
	check(net.take(1, "companion_move").is_empty(), "expeditorul nu o primește înapoi")
	net.inbox[2].clear()
	net.send(1, "companion_move", {"x": -8.0, "z": 4.0})
	eq(net.take(2, "companion_move").size(), 0, "a doua în aceeași clipă (sub 200 ms) se ignoră")
	net.step(250)
	net.send(1, "companion_move", {"x": -8.0, "z": 4.0})
	eq(net.take(2, "companion_move").size(), 1, "după 200 ms trece din nou (5 pe secundă)")
	net.inbox[2].clear()
	for bad in [{"x": 7.74, "z": 6.8}, {"x": 30.0, "z": 0.0}, {"x": 8.0, "z": 40.0}, {"x": -50.0, "z": -50.0}, {"x": "8", "z": 4.0}, {"x": 8.0},
			{"x": null, "z": 4.0}, {"x": INF, "z": 4.0}, {"x": NAN, "z": 4.0}, {"x": [8.0], "z": 4.0}, {}, {"x": 9.4, "z": 9.7}]:
		net.step(250)
		net.send(1, "companion_move", bad)
	eq(net.take(2, "companion_move").size(), 0, "golul, decorul, pietrele de colț, valorile străine, NaN și INF se ignoră")
	net.step(250)
	net.send(1, "companion_move", {"x": 0.0, "z": 0.0})
	eq(net.take(2, "companion_move").size(), 1, "pe tablă se poate (A3)")
	check(net.take(1, "error").is_empty(), "fără erori pentru cosmetice")
	eq(room.state_digest(), digest, "starea jocului neschimbată")
	eq(room.log.size(), log_size, "jurnalul neschimbat")
	net.inbox[2].clear()
	net.step(250)
	for i in 30:
		net.send(1, "companion_move", {"x": 8.0, "z": 3.0 + i * 0.01})
	eq(net.take(2, "companion_move").size(), 1, "un val de 30 de mesaje într-o clipă: trece unul")
	net.server.free()


## A4: local, lupta văzută la vizita în luptă e chiar cea decontată (același învingător, pentru fiecare rival în viață), iar
## vizitele nu schimbă nimic: partida cu vizite are aceeași stare ca partida fără ele.
func test_a4_local_watched_fights_are_the_settled_ones() -> void:
	var watched := LocalSession.new(7)
	var plain := LocalSession.new(7)
	var compared := 0
	for r in 14:
		if watched.state.phase != "planning":
			break
		for session in [watched, plain]:
			session.intent("auto_plan", {"style": "economie"})
			session.intent("begin_battle")
		eq(watched.watch_entry(0).battle, null, "locul tău nu se vizitează")
		var seen := {}
		for id in range(1, watched.state.players.size()):
			var entry: Dictionary = watched.watch_entry(id)
			if watched.state.players[id].hp <= 0:
				eq(entry.battle, null, "eliminatul %d nu are luptă de văzut" % id)
				continue
			check(entry.battle != null and not entry.battle.events.is_empty(), "runda %d: rivalul %d are lupta lui" % [watched.state.round, id])
			seen[id] = entry
		if seen.has(int(watched.state.opponent.id)):
			var mine: Dictionary = seen[int(watched.state.opponent.id)]
			eq(mine.battle, watched.state.battle, "adversarul tău: lupta văzută e chiar a ta, cu el sus")
			eq(mine.foe, 0, "adversarul adversarului tău ești tu")
		var round_no: int = watched.state.round
		for session in [watched, plain]:
			session.intent("finish_battle")
		var fights: Array = watched.state.history.back().fights
		for id in seen:
			var won: bool = seen[id].battle.winner == "away"
			var drew: bool = seen[id].battle.winner == null
			for f in fights:
				if int(f.home) == id or (int(f.away) == id and not f.ghost):
					var side := "home" if int(f.home) == id else "away"
					eq([won, drew], [f.winner == side, f.winner == null], "runda %d: lupta văzută a lui %d are rezultatul decontat" % [round_no, id])
					compared += 1
		eq(JSON.stringify(watched.state), JSON.stringify(plain.state), "runda %d: vizitele nu schimbă starea" % round_no)
		for session in [watched, plain]:
			if session.state.phase == "result":
				if session.state.choice != null:
					session.intent("choose_reward", {"index": 0})
				session.intent("advance")
	check(compared >= 30, "s-au comparat %d lupte" % compared)


## A4: `spectate {seat}`: cosmetic, doar în luptă, cel mult 2 pe secundă, cu jurnalul orientat (rivalul pe partea „away”),
## `elapsedMs` și `remainingMs`; locul propriu, valorile străine și cererile prea dese se ignoră, eliminatul primește `log: null`.
func test_a4_spectate_is_validated_rate_limited_and_cosmetic() -> void:
	var room := new_room(2)
	room.start(0, 51, 0)
	room.tick(30000)   # runda 1: pregătire → luptă
	room.tick(room.deadline)
	room.tick(room.deadline)
	eq(room.phase, "planning", "runda 2, pregătire")
	room.take_outbox()
	check(not room.spectate(0, {"seat": 1}, room.phase_started + 100), "în pregătire se ignoră")
	var out := 5
	room.state.players[out].hp = 0   # eliminat chiar acum: nu luptă în runda asta
	var t0: int = room.phase_started + 200
	room.ready_fight(0, t0)
	room.ready_fight(1, t0)
	eq(room.phase, "combat", "luptă")
	var digest := room.state_digest()
	var log_size := room.log.size()
	room.take_outbox()
	var t := t0 + 700
	check(room.spectate(0, {"seat": 1}, t), "gazda vede lupta celuilalt om")
	var got: Array = _msgs(room, "spectate", 0)
	eq(got.size(), 1, "răspunsul merge doar la cel care cere")
	eq(_msgs(room, "spectate", 1).size(), 0, "celălalt om nu primește nimic")
	var reply: Dictionary = got[0].data
	var theirs: Dictionary = room._battle_message(1, 0).log
	eq(reply.log.actors.map(func(a): return a.id), RoundFightsScript.flip(theirs).actors.map(func(a): return a.id), "aceiași luptători ca lupta lui")
	eq(reply.log.winner, RoundFightsScript.other_side(theirs.winner), "orientată cu el pe partea away")
	eq([reply.seat, reply.round, reply.elapsedMs, reply.remainingMs], [1, room.state.round, t - room.phase_started, room.deadline - t], "locul, runda și ceasul fazei")
	room.take_outbox()
	check(not room.spectate(0, {"seat": 3}, t + 100), "a doua cerere sub 500 ms se ignoră")
	t += 500
	check(room.spectate(0, {"seat": 3}, t), "după 500 ms trece din nou (2 pe secundă)")
	reply = _msgs(room, "spectate", 0)[0].data
	check(reply.log != null and not reply.log.events.is_empty(), "lupta a doi boți are jurnal (calculat înaintea decontării)")
	var bot_won: bool = reply.log.winner == "away"
	for f in room.state.history.back().fights:
		if int(f.home) == 3 or (int(f.away) == 3 and not f.ghost):
			eq(bot_won, f.winner == ("home" if int(f.home) == 3 else "away"), "lupta botului 3 are rezultatul decontat")
			eq(reply.foe, _map_for(int(f.away) if int(f.home) == 3 else int(f.home), 0), "adversarul lui, din vederea gazdei")
	room.take_outbox()
	t += 500
	check(room.spectate(1, {"seat": 1}, t), "al doilea om: locul 1 din vederea lui e gazda")
	reply = _msgs(room, "spectate", 1)[0].data
	eq(reply.log.actors.map(func(a): return a.id), RoundFightsScript.flip(room._battle_message(0, 0).log).actors.map(func(a): return a.id), "e lupta gazdei")
	room.take_outbox()
	for bad in [{"seat": 0}, {"seat": "1"}, {"seat": 1.5}, {"seat": -1}, {"seat": 8}, {"seat": 99}, {"seat": NAN}, {"seat": INF}, {"seat": null}, {"seat": [1]}, {}]:
		t += 600
		check(not room.spectate(0, bad, t), "se ignoră: %s" % str(bad))
	eq(_msgs(room, "spectate").size(), 0, "fără răspuns la valori străine sau la locul propriu")
	t += 600
	check(room.spectate(0, {"seat": out}, t), "eliminatul e un loc valid")
	reply = _msgs(room, "spectate", 0)[0].data
	eq([reply.seat, reply.log], [out, null], "eliminatul nu are luptă: `log: null`")
	room.take_outbox()
	t += 600
	var accepted := 0
	for i in 30:
		accepted += 1 if room.spectate(0, {"seat": 2}, t) else 0
	eq([accepted, _msgs(room, "spectate").size()], [1, 1], "un val de 30 într-o clipă: trece una")
	check(not room.spectate(7, {"seat": 1}, t + 600), "un loc fără om (bot) nu cere")
	eq(room.state_digest(), digest, "starea jocului neschimbată")
	eq(room.log.size(), log_size, "jurnalul camerei neschimbat")
	room.tick(room.deadline)
	check(not room.spectate(0, {"seat": 1}, room.deadline + 600), "după luptă se ignoră")


static func _map_for(id: int, k: int) -> int:
	return Room._map(id, k)


func test_c6_standard_walk_area_matches_the_game_geometry() -> void:
	var area = preload("res://scripts/walk_area.gd").standard()
	var rivals = preload("res://scripts/rival_companions.gd")
	check(area.contains(Vector2(-8.98, 8.48)) and area.contains(rivals.HOME), "locurile de odihnă (al meu și al rivalilor) sunt în zonă")
	check(area.contains(Vector2(0.0, 8.5)) and area.contains(Vector2(8.3, 0.0)), "puntea și marginea laterală")
	check(area.contains(Vector2(0.0, 0.0)) and area.contains(Vector2(0.0, 6.5)), "și tabla (A3)")
	eq(rivals.mirror(Vector2(3.0, 5.0)), Vector3(-3.0, 0.0, -5.0), "oglindirea pe partea de sus")
	check(is_equal_approx(rivals.mirror(Vector2(0.0, 9.0)).z, rivals.TOP_LIMIT), "oglindirea nu iese din fâșia liberă")
	var xs := {}
	var zs := {}
	var on_board := 0
	for u in [0.0, 0.25, 0.5, 0.75, 1.0]:
		for v in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var s: Vector2 = rivals.bot_spot(u, v)
			check(area.contains(s), "locul unui bot e în zonă (%s)" % s)
			xs[signi(roundi(s.x))] = true
			zs[signi(roundi(s.y))] = true
			on_board += 1 if absf(s.x) < 7.0 and absf(s.y) < 6.0 else 0
	check(xs.size() == 3 and zs.has(-1) and zs.has(1) and on_board > 0, "boții ajung în toate părțile platformei, și pe tablă (%d pe tablă)" % on_board)


func test_c2_companion_view_plays_catalog_clips() -> void:
	for i in AvatarView.KINDS.size():
		var view: Node3D = AvatarView.new()
		view.setup(i)
		var id: String = AvatarView.KINDS[i].id
		var c: Dictionary = AvatarView.catalog().companions[id]
		check(view._player != null, "%s: are AnimationPlayer" % id)
		eq(view._player.current_animation, String(c.clips.idle.clip), "%s: pornește în Idle" % id)
		for anim in ["walk", "run", "victory", "defeat", "hit", "greet"]:
			view.play(anim)
			eq(view.current, anim, "%s: animația logică %s" % [id, anim])
			eq(view._player.current_animation, String(c.clips[anim].clip), "%s: %s joacă clipul din catalog" % [id, anim])
			if c.kind == "rider" and c.clips[anim].has("arms"):
				var key: String = view._rider_clip(c.clips[anim])
				check(view._rider.has_animation(key), "%s: %s are animația brațelor %s" % [id, anim, key])
				eq(view._rider.current_animation, key, "%s: călărețul face %s" % [id, key])
		view.free()


func test_t5_streak_gold_shown_matches_the_income_the_logic_pays() -> void:
	use_classic()
	for streak in range(-8, 9):
		var holder := {"streak": streak, "gold": 0}
		var paid: int = Logic.income(holder, false).streak
		eq(Logic.streak_gold(streak), paid, "aurul din serie %d = venitul din Logic" % streak)
		eq(MainScript.streak_text(streak), "%d · +%d" % [absi(streak), paid], "textul seriei %d" % streak)
	eq(Logic.streak_gold(1), 0, "o victorie singură nu dă nimic")
	eq(Logic.streak_gold(2), 1, "2 la rând: +1")
	eq(Logic.streak_gold(-4), 2, "4 înfrângeri la rând: +2 (și înfrângerile dau aur)")
	eq(Logic.streak_gold(7), Logic.streak_gold(-7), "victoriile și înfrângerile dau la fel")
	check(not StreakIcon.shown(0) and not StreakIcon.shown(1) and not StreakIcon.shown(-1), "sub 2 nu apare simbolul")
	check(StreakIcon.shown(2) and StreakIcon.shown(-2) and StreakIcon.shown(9), "de la 2 apare simbolul")


func test_t5_avatar_travels_in_lobby_public_seat_and_replay() -> void:
	use_classic()
	var cfg := {"planning_ms": 1000, "result_ms": 200, "neutral_result_ms": 300, "market_preview_ms": 400, "market_window_ms": 400, "combat_ms": 300, "pact_ms": 500}
	var room := Room.new("AVA", cfg)
	var n := [0]
	room.token_source = func(): n[0] += 1; return "tok-%d" % n[0]
	room.join("Ana", 0, 2)
	room.join("Bob", 0, 9)   # valoare prea mare: se taie la ultimul însoțitor
	eq(Room.clean_avatar("x"), 0, "o valoare străină devine 0")
	eq(Room.clean_avatar(-3), 0, "negativ devine 0")
	eq(Room.clean_avatar(1.0), 1, "un număr real se rotunjește la întreg")
	eq(Room.clean_avatar(6), Room.AVATARS - 1, "un indice peste 5 se taie (serverul îl validează)")
	var seats: Array = room.lobby_info().seats
	eq(seats[0].avatar, 2, "lobby: avatarul gazdei")
	eq(seats[1].avatar, Room.AVATARS - 1, "lobby: avatarul tăiat la maxim")
	eq(seats[2].avatar, 0, "lobby: locul gol")
	room.take_outbox()
	room.start(0, 5, 0)
	eq(room._public_seat(0, 1).avatar, 2, "datele publice ale locului 0")
	eq(room._public_seat(1, 0).avatar, Room.AVATARS - 1, "datele publice ale locului 1")
	eq(room._public_seat(4, 0).avatar, 4 % Room.AVATARS, "botul primește un avatar fix după loc")
	eq(room.view_for(1).seats[1].avatar, 2, "vederea locului 1 vede gazda pe locul 1 cu avatarul ei")
	eq(room.view_for(0).seats[1].avatar, Room.AVATARS - 1, "vederea gazdei vede locul 1")
	room.take_outbox()
	room._public_dirty = {0: true}
	room._flush_public(10000)
	var found := false
	for m in room.take_outbox():
		if m.type == "public" and int(m.to) == 1:
			found = true
			eq(int(m.data.avatar), 2, "mesajul `public` poartă avatarul")
	check(found, "mesajul `public` a plecat")
	var journal: Array = JSON.parse_string(JSON.stringify(room.journal()))
	var replay: RefCounted = Room.replay(journal, cfg)
	eq(replay.avatar_of(0), 2, "rejucarea păstrează avatarul gazdei")
	eq(replay.avatar_of(1), Room.AVATARS - 1, "rejucarea păstrează avatarul locului 1")
	eq(replay.state_digest(), room.state_digest(), "avatarul nu schimbă starea jocului")


const SfxScript := preload("res://scripts/sfx.gd")
const MusicScript := preload("res://scripts/music.gd")


func test_g7_every_sound_file_loads_and_has_a_sane_length() -> void:
	for name in SfxScript.FILES:
		var stream := load("res://audio/%s.ogg" % SfxScript.FILES[name]) as AudioStream
		check(stream != null, "fișierul pentru „%s” se încarcă cu load()" % name)
		if stream != null:
			var len := stream.get_length()
			check(len >= 0.02 and len <= 3.0, "„%s” durează %.2f s (0,02–3 s)" % [name, len])
	for t in Logic.types:
		check(SfxScript.FILES.has("hit_" + String(t)), "tipul %s are lovitură proprie" % t)
	for name in MusicScript.TRACKS:
		var stream := load(MusicScript.TRACKS[name]) as AudioStream
		check(stream != null, "piesa %s se încarcă" % name)
		if stream != null:
			check(stream.get_length() >= 20.0 and stream.get_length() <= 600.0, "piesa %s durează %.0f s (20–600 s)" % [name, stream.get_length()])


func test_g7_music_and_effects_volumes_are_separate_buses_and_saved() -> void:
	SfxScript.set_bus_linear(SfxScript.SFX_BUS, 0.5)
	SfxScript.set_bus_linear(MusicScript.BUS, 0.0)
	var sfx_bus := AudioServer.get_bus_index(SfxScript.SFX_BUS)
	var music_bus := AudioServer.get_bus_index(MusicScript.BUS)
	check(sfx_bus >= 0 and music_bus >= 0 and sfx_bus != music_bus, "efectele și muzica au magistrale separate")
	check(absf(db_to_linear(AudioServer.get_bus_volume_db(sfx_bus)) - 0.5) < 0.01, "volumul efectelor se aplică")
	check(AudioServer.is_bus_mute(music_bus), "volum 0 la muzică o oprește")
	var path := "user://g7_settings_test.cfg"
	var cf := ConfigFile.new()
	cf.set_value("audio", "sfx_volume", 0.35)
	cf.set_value("audio", "music_volume", 0.15)
	eq(cf.save(path), OK, "se scrie")
	var back := ConfigFile.new()
	eq(back.load(path), OK, "se citește")
	eq(float(back.get_value("audio", "sfx_volume")), 0.35, "volumul efectelor se păstrează")
	eq(float(back.get_value("audio", "music_volume")), 0.15, "volumul muzicii se păstrează")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SfxScript.set_bus_linear(SfxScript.SFX_BUS, 1.0)
	SfxScript.set_bus_linear(MusicScript.BUS, 1.0)


# ───────────────────────── Magazinul în luptă (pasul T9) ─────────────────────────

## Stare v1 goală, în luptă: Coralici pe tablă (slotul 0), 50 de aur, magazinul dat. Lupta e calculată la `begin_battle`.
func t9_combat(shop: Array, bench_lines := []) -> Dictionary:
	var s := blank(5)
	put(s, "board", 0, "coralici")
	for i in bench_lines.size():
		put(s, "bench", i, bench_lines[i])
	s.gold = 50
	set_shop(s, shop)
	s.round = rn("2-1")   # A5: o rundă PvP cu venit (în v1, etapa 1 e cu monștri și fără venit)
	s.opponent = Logic.round_opponent(s)
	var r := Logic.begin_battle(s)
	check(r.ok and s.phase == "combat", "lupta a pornit: " + r.message)
	return s


func t9_board_ids(s: Dictionary) -> Array:
	return s.board.map(func(u): return null if u == null else [u.id, u.rank, Logic.unit_items(u)])


func test_t9_v1_shop_reroll_xp_lock_and_bench_sell_in_combat() -> void:
	use_v1()
	check(Logic.live_shop(), "v1: magazinul e deschis în luptă")
	var s := t9_combat(["musciel", "jaralus", null, null, null])
	var board_before := t9_board_ids(s)
	var battle_before := JSON.stringify(s.battle)
	var r := Logic.buy(s, 0)
	check(r.ok, "cumpărarea în luptă: " + r.message)
	eq(s.bench[0].line, "musciel", "unitatea cumpărată intră în bancă")
	eq(s.gold, 49, "se cheltuie aurul curent")
	var level := int(s.level)
	var gold := int(s.gold)
	check(Logic.buy_xp(s).ok, "XP în luptă")
	eq(s.gold, gold - int(Logic.rules.xpCost), "XP-ul costă aur în luptă")
	var level_after := int(s.level)
	check(Logic.reroll(s).ok, "reroll în luptă")
	eq(s.shop.filter(func(l): return l != null).size(), int(Logic.rules.shopSize), "reroll-ul umple magazinul")
	check(Logic.toggle_lock(s).ok and s.locked, "lacătul în luptă")
	check(Logic.move(s, s.bench[0].id, "bench", 4).ok and s.bench[4] != null and s.bench[0] == null, "mutare în interiorul băncii")
	var bench_unit: Dictionary = s.bench[4]
	var on_board: Dictionary = s.board[0]
	eq(Logic.move(s, bench_unit.id, "board", 1).message, "Tabla nu se schimbă în timpul luptei.", "plasarea pe tablă e refuzată")
	eq(Logic.move(s, on_board.id, "bench", 2).message, "Tabla nu se schimbă în timpul luptei.", "scoaterea de pe tablă e refuzată")
	eq(Logic.move(s, on_board.id, "board", 3).message, "Tabla nu se schimbă în timpul luptei.", "mutarea pe tablă e refuzată")
	eq(Logic.sell(s, on_board.id).message, "Unitățile de pe tablă se vând după luptă.", "vânzarea de pe tablă e refuzată")
	s.bag = [Logic.components.keys()[0], Logic.components.keys()[1]]
	eq(Logic.equip(s, on_board.id, 0).message, "Unitățile de pe tablă se echipează după luptă.", "echiparea pe tablă e refuzată")
	check(Logic.equip(s, bench_unit.id, 0).ok, "echiparea unei unități din bancă")
	gold = int(s.gold)
	check(Logic.sell(s, bench_unit.id).ok and s.bench[4] == null, "vânzarea din bancă în luptă")
	eq(s.gold, gold + 1, "vânzarea dă aurul unității")
	eq(s.bag.size(), 2, "obiectul vândut se întoarce în inventar")
	eq(t9_board_ids(s), board_before, "tabla rămâne cea din luptă")
	eq(JSON.stringify(s.battle), battle_before, "lupta calculată nu se schimbă")
	for i in s.bench.size():
		s.bench[i] = {"id": "f%d" % i, "line": "spinoc", "rank": 0, "item": null, "items": []}
	Logic.recount_stock(s)
	set_shop(s, ["musciel", null, null, null, null])
	eq(Logic.buy(s, 0).message, "Banca este plină.", "banca plină: cumpărarea e refuzată")
	for i in s.bench.size():
		s.bench[i] = null
	Logic.recount_stock(s)
	Logic.finish_battle(s)
	eq(s.phase, "result", "lupta s-a încheiat")
	eq(int(s.level), level_after, "nivelul cumpărat în luptă rămâne")
	check(level_after >= level, "XP-ul a urcat sau a păstrat nivelul")
	eq(Logic.deployed(s).size(), 1, "tabla luptei rămâne neschimbată; plafonul nou contează în pregătirea următoare")
	eq(Logic.buy(s, 0).message, "Magazinul este deschis în pregătire.", "în rezultat magazinul e închis")
	balanced(s, "stocul după cumpărăturile din luptă")
	use_classic()


func test_t9_bench_only_evolution_is_immediate_and_board_evolution_waits_for_the_end() -> void:
	use_v1()
	# Două copii în bancă: a treia, cumpărată în luptă, evoluează imediat (chiar și cu banca plină).
	var s := t9_combat(["musciel", null, null, null, null], ["musciel", "musciel"])
	for i in range(2, s.bench.size()):
		put(s, "bench", i, "spinoc")
	var r := Logic.buy(s, 0)
	check(r.ok, "banca plină, dar a treia copie se combină în bancă: " + r.message)
	var stars: Array = s.bench.filter(func(u): return u != null and u.line == "musciel")
	eq(stars.map(func(u): return int(u.rank)), [1], "evoluția doar din bancă are loc imediat")
	balanced(s, "stocul după evoluția din bancă")
	# O copie pe tablă și una în bancă: a treia așteaptă sfârșitul luptei; cu banca plină ar fi refuzată.
	var full := t9_combat(["coralici", null, null, null, null], ["coralici"])
	for i in range(1, full.bench.size()):
		put(full, "bench", i, "spinoc")
	eq(Logic.buy(full, 0).message, "Banca este plină.", "banca plină și evoluție cu tabla: refuzată")
	var t := t9_combat(["coralici", null, null, null, null], ["coralici"])
	var board_id: String = t.board[0].id
	var gold_start := int(t.gold)
	r = Logic.buy(t, 0)
	eq(r.message, "Coralici a intrat în bancă. Evoluează după luptă.", "evoluția cu tabla e amânată")
	eq(int(t.board[0].rank), 0, "unitatea de pe tablă rămâne ★ în luptă")
	eq(t.bench.filter(func(u): return u != null and u.line == "coralici").size(), 2, "cele două copii stau în bancă")
	balanced(t, "stocul cu evoluția amânată")
	Logic.finish_battle(t)
	eq(t.board[0].id, board_id, "ancora e unitatea de pe tablă")
	eq(int(t.board[0].rank), 1, "la sfârșitul luptei evoluția se face automat")
	eq(t.bench.filter(func(u): return u != null and u.line == "coralici").size(), 0, "copiile din bancă s-au consumat")
	eq(t.result.get("evolved", []).size(), 1, "rezultatul anunță evoluția amânată")
	var team: Dictionary = t.history.back().teams[0]
	eq([int(team.rank), int(team.gold)], [0, gold_start], "istoricul rundei ține echipa și aurul de la începutul luptei")
	eq(int(t.result.income.interest), mini(int(Logic.rules.maxInterest), int(t.gold) / int(Logic.rules.interestStep)), "dobânda pe aurul de după cumpărături")
	balanced(t, "stocul după evoluția amânată")
	use_classic()


func test_t9_classic_keeps_the_shop_in_planning_only() -> void:
	use_classic()
	check(not Logic.live_shop(), "clasic: fără magazin în luptă")
	var s := blank(5)
	put(s, "board", 0, "coralici")
	var b := put(s, "bench", 0, "musciel")
	s.gold = 50
	set_shop(s, ["musciel", null, null, null, null])
	Logic.begin_battle(s)
	check(not s.has("battleTeam"), "clasic: begin_battle nu ține echipa")
	eq(Logic.buy(s, 0).message, "Magazinul este deschis în pregătire.", "clasic: cumpărarea e refuzată în luptă")
	eq(Logic.reroll(s).message, "Așteaptă faza de pregătire.", "clasic: reroll refuzat")
	eq(Logic.buy_xp(s).message, "Așteaptă faza de pregătire.", "clasic: XP refuzat")
	eq(Logic.toggle_lock(s).message, "Așteaptă faza de pregătire.", "clasic: lacăt refuzat")
	eq(Logic.sell(s, b.id).message, "Poți vinde în pregătire.", "clasic: vânzarea din bancă refuzată")
	eq(Logic.move(s, b.id, "bench", 3).message, "Pozițiile se schimbă în pregătire.", "clasic: mutarea în bancă refuzată")
	eq(s.gold, 50, "clasic: aurul neatins")
	Logic.finish_battle(s)
	check(not s.result.has("evolved"), "clasic: fără evoluții amânate")


## Camera online (v1): intențiile de magazin sunt acceptate și în luptă, tabla e refuzată, `battleLock` dispare la
## sfârșitul redării; rejucarea jurnalului și LocalSession (cu `finish_battle` la `end_combat`) dau aceeași stare.
func test_t9_room_accepts_shop_intents_in_combat_and_replay_and_local_agree() -> void:
	use_v1()
	var room := Room.new("LIVE", PACT_ROOM)
	var n := [0]
	room.token_source = func(): n[0] += 1; return "tok-%d" % n[0]
	room.join("Om0", 0)
	room.start(0, 3, 0)
	var now := 0
	var seq := 0
	var combats := 0
	var accepted := 0
	var refused_board := 0
	var guard := 0
	while room.phase != "final" and guard < 2000:
		guard += 1
		if room.phase == "planning" and combats >= 7:
			break   # se oprește la începutul unei pregătiri, ca LocalSession să fie în același punct (A5: după 2-4; etapa 1 nu are aur)
		if room.phase == "planning":
			for k in 3:
				seq += 1
				room.intent(0, seq, "buy", {"slot": k}, now)
			var bench_units: Array = Logic.owned(room.state).filter(func(e): return e.zone == "bench")
			if not bench_units.is_empty() and Logic.deployed(room.state).size() < int(room.state.level):
				seq += 1
				room.intent(0, seq, "move", {"id": bench_units[0].unit.id, "zone": "board", "slot": room.state.board.find(null)}, now)
			room.ready_fight(0, now)
			if room.phase == "combat":
				continue   # pornire anticipată: lupta începe acum, iar intențiile din ea vin la pasul următor
		elif room.phase == "combat" and room.state.has("battleLock"):
			combats += 1
			var board_before := JSON.stringify(room.state.board)
			for k in 2:
				seq += 1
				var r := room.intent(0, seq, "buy", {"slot": k}, now + 1)
				check(r.message != Room.E_PHASE, "buy în luptă trece de validarea camerei (%s)" % r.message)
				if r.ok:
					accepted += 1
			seq += 1
			if room.intent(0, seq, "reroll", {}, now + 2).ok:
				accepted += 1
			var bench: Array = Logic.owned(room.state).filter(func(e): return e.zone == "bench")
			if not bench.is_empty():
				seq += 1
				var mv := room.intent(0, seq, "move", {"id": bench[0].unit.id, "zone": "board", "slot": 0}, now + 3)
				if not mv.ok and mv.message == "Tabla nu se schimbă în timpul luptei.":
					refused_board += 1
			seq += 1
			eq(room.intent(0, seq, "choose_reward", {"index": 0}, now + 3).message, Room.E_PHASE, "choose_reward rămâne refuzat în luptă")
			eq(JSON.stringify(room.state.board), board_before, "tabla nu se schimbă în luptă (cameră)")
		if room.deadline > now:
			now = room.deadline
		room.tick(now)
		if room.phase == "result":
			check(not room.state.has("battleLock"), "battleLock dispare la sfârșitul luptei")
	check(combats >= 3, "au fost cel puțin 3 lupte cu magazinul deschis (%d)" % combats)
	check(accepted > 0, "intenții de magazin acceptate în luptă (%d)" % accepted)
	check(refused_board > 0, "plasarea pe tablă refuzată în luptă (%d)" % refused_board)
	var journal: Array = JSON.parse_string(JSON.stringify(room.journal()))
	check(journal.any(func(e): return e.k == "intent" and e.phase == "combat"), "jurnalul are intenții din luptă")
	var replay: RefCounted = Room.replay(journal, PACT_ROOM)
	eq(replay.state_digest(), room.state_digest(), "rejucarea cu intenții din luptă dă aceeași stare")
	var local := LocalSession.new(3)
	local.state.players[0].name = "Om0"
	local.open_start_if_due()   # A5: Târgul de deschidere, ca în cameră
	var pending := false
	var failed := ""
	for e in Room._ints(journal):
		if pending and e.k != "auto_reward" and e.k != "round_end":
			pending = false
			local.intent("advance")
		match e.k:
			"intent":
				var r: Dictionary = local.intent(String(e.type), e.args)
				if not r.ok and failed == "":
					failed = "%s în %s: %s" % [e.type, e.phase, r.message]
			"end_planning":
				local.intent("begin_battle")
			"end_combat":
				local.intent("finish_battle")
			"round_end":
				pending = true
			"auto_reward":
				local.intent("choose_reward", {"index": int(e.index)})
			"market_step":
				local.market_step()
			"pact_step":
				local.pact_step()
	if pending:
		local.intent("advance")
	eq(failed, "", "LocalSession acceptă aceleași intenții")
	var a: Dictionary = room.state.duplicate(true)
	var b: Dictionary = local.state.duplicate(true)
	for key in ["online", "human", "connected", "fightLogs", "battleLock"]:
		a.erase(key)
		b.erase(key)
	for id in a.seats:
		for key in ["human", "connected"]:
			a.seats[id].erase(key)
	eq(JSON.stringify(a, "", true).sha256_text(), JSON.stringify(b, "", true).sha256_text(), "LocalSession = camera, cu cumpărături în luptă")
	use_classic()


# ───────────────────────── L1: culoarea costului, o singură sursă ─────────────────────────

func _luminance(c: Color) -> float:
	var f := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * f.call(c.r) + 0.7152 * f.call(c.g) + 0.0722 * f.call(c.b)


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func test_cost_color_single_source() -> void:
	var cc = load("res://scripts/cost_colors.gd")
	var hex := {1: "A3ADBD", 2: "4FD27A", 3: "4A7DFF", 4: "B57BFF", 5: "FFC83D"}
	var theme: Theme = load("res://ui/theme.tres")
	var scene := new_scene()
	for cost in [1, 2, 3, 4, 5]:
		var want: Color = cc.color(cost)
		eq(want.to_html(false).to_upper(), hex[cost], "culoarea costului %d = valoarea din fișă" % cost)
		check(scene.TIER[cost] == want and scene.CostColors.color(cost) == want, "main.gd ia costul %d din cost_colors.gd" % cost)
		# tema generată: rama cardului și a panoului de raritate (pixelul din colț al texturii 9-slice) = aceeași culoare
		for variation in ["CardButton%d" % cost, "PanelRarity%d" % cost]:
			var stylebox: StyleBoxTexture = theme.get_stylebox("normal" if variation.begins_with("Card") else "panel", variation)
			var px: Color = stylebox.texture.get_image().get_pixel(16, 0)
			check(absf(px.r - want.r) < 0.01 and absf(px.g - want.g) < 0.01 and absf(px.b - want.b) < 0.01, "%s are rama costului %d" % [variation, cost])
		var dis: StyleBoxTexture = theme.get_stylebox("disabled", "CardButton%d" % cost)
		var dpx: Color = dis.texture.get_image().get_pixel(16, 0)
		check(absf(dpx.r - want.r) < 0.01 and absf(dpx.g - want.g) < 0.01, "cardul de necumpărat păstrează rama plină (cost %d)" % cost)
		# contrast ≥ 3:1 pe panou, card, card la hover și fundalul barei
		for bg in [Color(0.065, 0.085, 0.115), cc.CARD_FILL, cc.CARD_FILL_HOVER, Color("05080D")]:
			check(_contrast(want, bg) >= 3.0, "contrast ≥ 3:1 pentru costul %d pe %s" % [cost, bg.to_html(false)])
	# cardurile din magazin: tema, bijuteria cu cifra și tooltipul iau culoarea din aceeași sursă
	var cards: Array = scene.cards
	check(cards.size() == 5 and cards[0].has("gem") and not cards[0].has("stripe"), "cardul are bijuteria costului și nu mai are dunga elementului")
	free_scene(scene)
	check(FileAccess.get_file_as_string("res://scripts/market_view.gd").contains("main.CostColors.color("), "Târgul ia culoarea din cost_colors.gd")
	check(not FileAccess.get_file_as_string("res://scripts/main.gd").contains("c.stripe"), "dunga după element a dispărut din carduri")


# ───────────────────────── L2: obiectele într-un singur loc ─────────────────────────

func _l2_drag(scene: Node, index: int, to: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.global_position = Vector2(40, 560)
	scene._on_item_input(press, index)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	scene._input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = to
	scene._input(release)


func test_l2_item_tray_drag_combines_and_refuses_the_board_in_combat() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.args = {"lang": "ro", "set": "v1", "settings": "user://test-none.cfg"}
	root.add_child(scene)
	scene.set_process(false)
	use_v1()
	check(Logic.v1_active and Logic.live_shop(), "profilul v1 e activ")
	var s: Dictionary = scene.state
	s.board.fill(null)
	s.bench.fill(null)
	var guard := Logic.make_unit(s, "coralici")
	guard.items = ["scoica"]
	s.board[3] = guard
	var waiting := Logic.make_unit(s, "musciel")
	s.bench[0] = waiting
	s.bag = ["ac", "pana", "cremene"]
	Logic.recount_stock(s)
	scene._sync_units(false)
	scene._refresh_ui()
	# Grila: o icoană fără text pe obiect, plus locuri goale până la 4; panoul vechi cu titlul „Inventar” nu mai există.
	var buttons: Array = scene.items_box.get_children().filter(func(c): return c is Button)
	eq(buttons.size(), 3, "o icoană pe obiect")
	eq(scene.items_box.get_child_count(), 4, "locurile goale completează primul rând")
	check(buttons.all(func(b): return b.text == "" and b.icon != null and b.tooltip_text != ""), "icoane fără text, cu sfat")
	check(not FileAccess.get_file_as_string("res://scripts/main.gd").contains('_label_node("Inventar"'), "titlul vechi „Inventar” a dispărut")
	# Tragerea: previzualizarea pe bară înainte de eliberare, apoi combinarea prin intenția `equip`.
	var guard_view: Dictionary = scene.views[guard.id]
	var to: Vector2 = scene.camera.unproject_position(scene.tile_pos(Logic.home_tile(3)))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.global_position = Vector2(40, 560)
	scene._on_item_input(press, 0)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	scene._input(motion)
	check(scene.item_drag and is_same(scene.hover, guard_view), "tragerea a pornit, ținta e Coralici")
	eq(scene._bar_item_preview(guard_view).get("combined", ""), "scoarta", "bara arată Scoarța Spinoasă înainte de eliberare")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = to
	scene._input(release)
	eq(s.board[3].items, ["scoarta"], "Ac + Scoică = Scoarță Spinoasă")
	eq(s.bag, ["pana", "cremene"], "componenta a ieșit din grilă")
	check(not scene.item_drag and scene.item_pick == -1, "tragerea s-a încheiat")
	# Clic-clic rămâne: alegerea din grilă și clicul pe unitate.
	scene._pick_item(1)
	eq(scene.item_pick, 1, "clicul alege obiectul")
	scene._cancel()
	# În luptă (T9): tabla refuză obiectul, banca îl primește.
	scene.act_fight()
	check(scene._live_combat(), "lupta a pornit cu magazinul deschis")
	_l2_drag(scene, 0, to)
	eq(s.bag, ["pana", "cremene"], "obiectul tras pe tablă în luptă e refuzat")
	eq(s.board[3].items, ["scoarta"], "unitatea de pe tablă nu se schimbă")
	_l2_drag(scene, 0, scene.camera.unproject_position(scene.slot_pos("bench", 0)))
	eq(Logic.unit_items(s.bench[0]), ["pana"], "obiectul tras pe bancă în luptă e echipat")
	eq(s.bag, ["cremene"], "grila a rămas cu o componentă")
	root.remove_child(scene)
	scene.free()
	use_classic()


## L3: harta fișei. Zona liberă (G) e mai mare decât în G9 și nu o acoperă niciun panou permanent; ajutorul (F1/„?”) are
## tastele scoase de pe ecran; notificările stau în zona B, două rânduri; clicul pe card cumpără, clicul dreapta inspectează;
## jucătorii au numele în sfat; sinergiile strâng în „+n” ce nu e activ sau la o familie de prag.
func test_l3_layout_zones_help_notices_and_card_clicks() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.args = {"lang": "ro", "set": "v1", "settings": "user://test-none.cfg"}
	root.add_child(scene)
	scene.set_process(false)
	use_v1()
	var vp: Vector2 = scene.get_viewport().get_visible_rect().size
	var safe: Rect2 = scene.safe_rect()
	eq(safe, Rect2(Vector2(184, 56), vp - Vector2(368, 184)), "zona liberă din fișă")
	check(safe.size.x > vp.x - 446 and safe.size.y > vp.y - 226, "zona liberă e mai mare decât în G9")
	# Panourile permanente stau în afara zonei libere (offseturi logice, ancorate ca în fișă).
	check(scene.top_bar.offset_bottom <= safe.position.y, "A deasupra tablei")
	check(vp.x + scene.players_panel.offset_left >= safe.end.x, "E în dreapta tablei")
	check(vp.y + scene.shop_panel.offset_top >= safe.end.y, "F sub tablă")
	check(scene.inventory_panel.offset_right <= safe.position.x and scene.recipes_tab.offset_right <= safe.position.x, "D și fila la stânga băncii")
	check(scene.synergy_panel.root.offset_right <= safe.position.x, "C la stânga tablei")
	check(scene.get("shop_help") == null and scene.get("info_label") == null, "linia de taste și eticheta de ocupare au dispărut")
	# Ajutorul.
	check(not scene.help_panel.visible, "ajutorul e închis la pornire")
	var f1 := InputEventKey.new()
	f1.keycode = KEY_F1
	f1.pressed = true
	scene._unhandled_input(f1)
	check(scene.help_panel.visible, "F1 deschide ajutorul")
	eq(scene.help_panel.find_child("HelpKeys", true, false).get_child_count(), scene.HELP_KEYS.size() * 2, "tastele, câte o pereche pe rând")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	scene._unhandled_input(esc)
	check(not scene.help_panel.visible, "Esc închide ajutorul")
	var q := InputEventKey.new()
	q.unicode = 63
	q.pressed = true
	scene._unhandled_input(q)
	check(scene.help_panel.visible, "„?” deschide ajutorul")
	scene._toggle_help()
	# Notificările (zona B).
	scene.notify("unu")
	scene.notify("doi", scene.BAD)
	eq([scene.toast_prev.text, scene.toast.text], ["unu", "doi"], "mesajul nou împinge rândul vechi în sus")
	scene.notify("doi", scene.BAD)
	eq(scene.toast_prev.text, "unu", "același mesaj nu se dublează")
	check(scene.toast.offset_top >= 56 and scene.toast.offset_bottom <= 104, "notificările stau în zona B")
	# Magazinul: clicul dreapta inspectează, clicul cumpără.
	var s: Dictionary = scene.state
	s.gold = 20
	scene._refresh_ui()
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	scene.cards[0].btn.gui_input.emit(right)
	eq(scene.offer_slot, 0, "clicul dreapta deschide detaliile ofertei")
	var line: String = s.shop[0]
	var gold: int = s.gold
	scene.cards[0].btn.pressed.emit()
	check(s.shop[0] == null and s.gold < gold and Logic.owned(s).any(func(e): return e.unit.line == line), "clicul pe card cumpără")
	check(scene.cards[1].price.text != "" and scene.cards[1].get("stock") == null, "prețul pe card, stocul în detalii")
	# Jucătorii: un rând de 34 pe jucător, numele în sfat.
	var rows: Array = scene.players_box.get_children()
	eq(rows.size(), s.players.size(), "un rând pe jucător, fără titlu")
	check(rows.all(func(r): return r.custom_minimum_size.y == 34 and r.tooltip_text != ""), "rânduri de 34 cu sfat")
	check(rows.any(func(r): return r.tooltip_text.contains(tr(s.players[1].name))), "numele e în sfat")
	# Sinergiile: active și la o familie de prag pe rânduri; restul în „+n”.
	s.board.fill(null)
	s.board[0] = Logic.make_unit(s, "coralici")
	s.board[1] = Logic.make_unit(s, "jaralus")
	scene._refresh_ui()
	var panel = scene.synergy_panel
	for key in panel.rows:
		check(panel.active_index(key, panel._counts[key]) >= 0 or panel.missing_for_next(key, panel._counts[key]) == 1, "rândul %s e activ sau la o familie" % key)
	for key in panel.extra:
		check(not panel.rows.has(key), "%s e doar în „+n”" % key)
	check(panel.extra.is_empty() == (panel.more_row == null), "rândul „+n” există doar cu sinergii strânse")
	root.remove_child(scene)
	scene.free()
	use_classic()


func test_l4_combat_text_setting_sums_small_hits_and_limits_ability_names() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.args = {"lang": "ro", "set": "v1", "settings": "user://test-l4.cfg"}
	root.add_child(scene)
	scene.set_process(false)
	use_v1()
	eq(scene.settings.combat_text, "reduced", "implicit „redus”")
	eq(scene.ctext_pick.get_item_count(), 3, "trei variante în Setări")
	scene.ctext_pick.item_selected.emit(2)
	eq(scene.settings.combat_text, "off", "alegerea se aplică")
	var cf := ConfigFile.new()
	eq(cf.load(scene._settings_path()), OK, "setările s-au salvat")
	eq(cf.get_value("display", "combat_text", ""), "off", "salvat în settings.cfg")
	scene.ctext_pick.item_selected.emit(1)
	DirAccess.remove_absolute(scene._settings_path())
	# Cifrele mici se adună pe țintă și apar abia peste 8 % din PV-ul maxim.
	scene.floats.clear()
	var v := {"maxHp": 100, "side": "home", "height": 1.0}
	scene._float_summed(v, "dmg_acc", 3, Color.WHITE, 14)
	scene._float_summed(v, "dmg_acc", 4, Color.WHITE, 14)
	eq(scene.floats.size(), 0, "7 din 100 PV: nicio cifră")
	scene._float_summed(v, "dmg_acc", 2, Color.WHITE, 14)
	eq(scene.floats.size(), 1, "9 din 100 PV: o singură cifră, suma")
	eq(scene.floats[0].text, "9", "suma adunată")
	# Numele abilităților: doar ale jucătorului, cel mult 2 deodată.
	scene.floats.clear()
	var enemy := {"maxHp": 100, "side": "away", "height": 1.0}
	scene._float_ability(enemy, "Val", Color.WHITE)
	eq(scene.floats.size(), 0, "nimic pentru adversar")
	for i in 3:
		scene._float_ability(v, "Val", Color.WHITE)
	eq(scene.floats.size(), 2, "cel mult 2 nume deodată")
	scene.floats.clear()
	root.remove_child(scene)
	scene.free()
	use_classic()


func test_l5_genre_elements_timeline_interest_sell_drag_sheet_chart_warning_synergy_evolution() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.args = {"lang": "ro", "set": "v1", "settings": "user://test-l5.cfg"}
	root.add_child(scene)
	scene.set_process(false)
	use_v1()
	var s: Dictionary = scene.state
	# §4.1 Cronologia (A5): etapa 1 are 3 casete cu monștri (Târgul de deschidere în sfatul lui 1-1); etapa 2 are 6, cu
	# Pactul la 2-1 și monștrii la 2-6 (Târgul de la 2-4 a dispărut); rezultatul celor trecute.
	s.round = 1
	var tl: Array = scene.timeline_rounds()
	eq(tl.map(func(r): return r.kind), ["pve", "pve", "pve"], "etapa 1: trei runde cu monștri")
	check(tl[0].tip.begins_with("1-1") and tl[0].tip.contains(tr("Târgul")), "1-1: Târgul de deschidere în sfat")
	s.round = rn("2-1")
	tl = scene.timeline_rounds()
	eq(tl.size(), Logic.stage_length(2), "o casetă pe rundă")
	eq(tl.map(func(r): return r.kind), ["pact", "fight", "fight", "fight", "fight", "pve"], "tipurile rundelor din etapa 2")
	check(tl[0].current and tl.filter(func(r): return r.current).size() == 1, "o singură rundă curentă")
	s.history.append({"round": rn("2-1"), "fights": [{"home": 0, "away": 3, "winner": "home"}]})
	s.history.append({"round": rn("2-2"), "fights": [{"home": 5, "away": 0, "winner": "home"}]})
	s.round = rn("2-3")
	tl = scene.timeline_rounds()
	eq([tl[0].outcome, tl[1].outcome, tl[2].outcome], ["win", "loss", ""], "trecutul colorat după rezultat")
	check(tl[0].tip.begins_with("2-1") and tl[5].tip.contains(tr("Rundă cu monștri")), "sfatul casetei: runda și tipul")
	# §4.2 Bara de timp: trei culori.
	var bar = scene.Widgets.PhaseBar
	eq([bar.color_for(12), bar.color_for(7), bar.color_for(3)], [scene.Widgets.TIME_GOOD, scene.Widgets.TIME_GOLD, scene.Widgets.TIME_BAD], "verde > 10 s, galben 5–10 s, roșu < 5 s")
	# §4.3 Dobânda: aceleași monede ca venitul.
	for g in [0, 9, 34, 80]:
		s.gold = g
		eq(scene.interest_view().lit, Logic.income(s, false).interest, "monedele = dobânda din venit (%d aur)" % g)
	s.gold = 34
	check(scene.interest_view().tip.contains("+4") and scene.interest_view().tip.contains("40"), "sfatul arată pragul următor")
	# §4.4 Vânzarea prin tragere pe magazin.
	s.round = 3
	s.bench[0] = Logic.make_unit(s, "coralici")
	scene._sync_units(false)
	scene._refresh_ui()
	var v: Dictionary = scene.views[s.bench[0].id]
	var value: int = Logic.sell_value(s.bench[0])
	scene.selected = v
	scene.dragging = true
	scene.card_row.size = Vector2(800, 96)
	scene._refresh_sell_zone()
	check(scene.sell_zone.visible and scene.sell_label.text.contains("+%d" % value), "zona „Vinde · +N●” cât tragi")
	scene.mouse = scene.card_row.get_global_rect().get_center()
	var gold: int = s.gold
	scene._on_release()
	check(s.bench[0] == null and s.gold == gold + value, "eliberarea pe magazin vinde cu prețul afișat")
	scene._refresh_sell_zone()
	check(not scene.sell_zone.visible, "zona dispare după vânzare")
	# §4.5 Cotele colorate în sfatul nivelului.
	scene.xp_hover = true
	scene._refresh_shop_previews()
	check(scene.xp_forecast.text.contains("[color=#%s]" % scene.CostColors.color(1).to_html(false)) and scene.xp_forecast.get_parsed_text().contains("1: "),
		"cotele pe cost, fiecare în culoarea lui")
	# §4.6 Fișa H: după 500 ms, în dreapta jos; clicul dreapta o fixează.
	s.board[0] = Logic.make_unit(s, "jaralus")
	scene._sync_units(false)
	scene._refresh_ui()
	scene.hover = scene.views[s.board[0].id]
	scene._update_tooltip()
	check(not scene.tooltip.visible and scene.unit_sheet.name_label.text == tr(Logic.describe({"line": "jaralus", "rank": 0}).name), "fișa așteaptă 500 ms, conținutul e gata")
	scene.sheet_t0 -= 600.0
	scene._update_tooltip()
	check(scene.tooltip.visible and scene.tooltip.anchor_left == 1.0 and scene.tooltip.offset_bottom == -128.0, "fișa în zona H")
	check(scene.unit_sheet.foot.text.contains("+%d" % Logic.sell_value(s.board[0])), "fișa arată prețul de vânzare")
	scene.sheet_pin = scene.hover
	scene.hover = null
	scene._update_tooltip()
	check(scene.tooltip.visible, "fișa fixată rămâne fără hover")
	scene._cancel()
	scene._update_tooltip()
	check(not scene.tooltip.visible, "Esc o închide")
	# §4.7 Graficul de daune: o bară pe unitate, proporțională.
	scene.battle_summary = {"units": {"home": [{"id": "a", "name": "A", "side": "home", "tile": 40, "damage": 300}, {"id": "b", "name": "B", "side": "home", "tile": 41, "damage": 75}],
		"away": [{"id": "c", "name": "C", "side": "away", "tile": 3, "damage": 150}]}, "first_death": {}}
	scene.summary_box.visible = true
	scene._refresh_battle_summary()
	var home_rows: Array = scene.summary_teams.home.get_children()
	var bars: Array = home_rows.map(func(r): return r.get_child(1).fraction)
	eq(bars, [1.0, 0.25], "bara proporțională cu dauna, sortat descrescător")
	eq(scene.summary_teams.away.get_child(0).get_child(1).fraction, 0.5, "aceeași scară pentru ambele echipe")
	scene.summary_box.visible = false
	# §4.8 Avertismentul de loc liber.
	s.bench[1] = Logic.make_unit(s, "coralici")
	s.level = mini(Logic.rules.maximumLevel, Logic.deployed(s).size() + 2)
	scene._sync_units(false)
	eq(scene.free_slot_warning(), s.level - Logic.deployed(s).size(), "locuri libere cu unități în bancă")
	check(scene.free_slot_warning() > 0, "avertismentul e activ")
	check(scene.fight_note() == "", "nota de pe LUPTĂ nu mai numără locurile")
	scene._warn_free_slots()
	check(scene.toast.text.contains(str(scene.free_slot_warning())), "avertismentul în B")
	# §4.9 Previzualizarea sinergiilor: o linie nouă crește sinergiile ei.
	var panel = scene.synergy_panel
	var units: Array = Logic.deployed(s).map(func(e): return e.unit)
	var preview := ""
	for line in Logic.lines:
		if not units.any(func(u): return u.line == line):
			preview = line
			break
	panel.refresh(units, "", {}, preview)
	var role: String = Logic.species[preview].role
	check(panel.growing.has(role) and panel.rows.has(role), "rolul cardului apare cu „+1”")
	panel.refresh(units, "", {}, s.board[0].line)
	check(panel.growing.is_empty(), "o linie deja pe tablă nu schimbă numărătoarea")
	# §4.10 Evoluția: cardul care dă o stea pulsează; copiile tale pulsează la hover pe card.
	s.gold = 50
	s.bench[2] = Logic.make_unit(s, "coralici")
	s.shop[0] = "coralici"
	scene._sync_units(false)
	scene._refresh_ui()
	check(scene.evolving_cards().has(0) or not scene.shop_panel.is_visible_in_tree(), "cardul cu evoluție e în lista celor care pulsează")
	scene.card_hover = 0
	eq(scene.card_copies().size(), Logic.owned(s).filter(func(e): return e.unit.line == "coralici").size(), "copiile tale ale cardului de sub cursor")
	scene.card_hover = -1
	root.remove_child(scene)
	scene.free()
	use_classic()


func test_l6_hints_show_once_are_saved_can_be_disabled_and_reset_and_help_has_the_glossary() -> void:
	var cfg := "user://test-l6.cfg"
	if FileAccess.file_exists(cfg):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg))
	var Hints := preload("res://scripts/hints.gd")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.args = {"lang": "ro", "set": "v1", "settings": cfg}
	root.add_child(scene)
	scene.set_process(false)
	use_v1()
	scene.state.board.fill(null)
	scene.state.bench.fill(null)
	scene.state.gold = 5
	scene._refresh_ui()
	# Fără --hints=1, în fereastră headless (ca scenariile și testele), indiciile nu apar; cu --autoplay nici forțate.
	check(not scene._hints_active(), "indiciile nu rulează în modurile automate")
	scene.args["hints"] = "1"
	check(scene._hints_active(), "--hints=1 le pornește pentru probă")
	scene.args["autoplay"] = "1"
	check(not scene._hints_active(), "niciodată în --autoplay")
	scene.args.erase("autoplay")
	# Prima pregătire: cumpărarea, o singură dată, salvată în settings.cfg.
	eq(Hints.due(scene, {}), "buy", "prima pregătire cere indiciul de cumpărare")
	scene._tick_hints(float(Time.get_ticks_msec()) + 5000.0)
	eq(scene.hint_id, "buy", "indiciul de cumpărare apare")
	check(scene.hint_panel.visible and scene.hint_text.text == Hints.def_of("buy").text, "panoul arată textul indiciului")
	var saved := ConfigFile.new()
	saved.load(cfg)
	check(Hints.load_seen(saved).has("buy"), "starea „văzut” e în settings.cfg")
	scene._dismiss_hint()
	check(not scene.hint_panel.visible and scene.hint_id == "", "„Am înțeles” închide indiciul")
	scene.hint_gap_until = 0.0
	scene._tick_hints(float(Time.get_ticks_msec()) + 6000.0)
	check(scene.hint_id != "buy", "același indiciu nu mai apare")
	scene._dismiss_hint()
	# Fiecare indiciu are condiția lui: sinergii, obiecte, dobândă, serie.
	var s: Dictionary = scene.state
	var all := {}
	for d in Hints.DEFS:
		all[d.id] = true
	s.bag = []
	s.streak = 0
	s.gold = 3
	s.board.fill(null)
	s.bench.fill(null)
	scene._refresh_ui()
	check(not Hints.holds(scene, "items") and not Hints.holds(scene, "interest") and not Hints.holds(scene, "streak"), "fără obiecte, aur sau serie, fără indicii pentru ele")
	s.bag = ["ac"]
	s.gold = 34
	s.streak = 3
	scene._refresh_ui()
	check(Hints.holds(scene, "items") and Hints.holds(scene, "interest") and Hints.holds(scene, "streak"), "cu obiecte, 34 aur și serie de 3, indiciile lor sunt de ajuns")
	# Dezactivate din Setări: nimic nu apare; resetate: apar din nou.
	scene.settings.hints = false
	scene.hints_seen = {}
	scene.hint_gap_until = 0.0
	scene._tick_hints(float(Time.get_ticks_msec()) + 7000.0)
	eq(scene.hint_id, "", "cu indiciile oprite nu apare nimic")
	scene.hints_seen = all.duplicate()
	scene._reset_hints()
	check(scene.hints_seen.is_empty() and scene.settings.hints and scene.hint_check.button_pressed, "resetarea le pornește și le golește")
	saved = ConfigFile.new()
	saved.load(cfg)
	check(Hints.load_seen(saved).is_empty() and bool(saved.get_value("hints", "enabled", false)), "resetarea e și în settings.cfg")
	# Ajutorul are glosarul, iar textele noi au traducere engleză.
	var glossary: GridContainer = scene.help_box.get_node("HelpGlossary")
	eq(glossary.get_child_count(), 2 * Hints.GLOSSARY.size(), "glosarul are toți termenii")
	var terms := Hints.GLOSSARY.map(func(p): return p[0])
	for want in ["Sinergie", "Prag", "Rețetă", "Târg", "Pact", "Serie", "Dobândă", "Cost și culoare"]:
		check(terms.has(want), "glosarul explică „%s”" % want)
	var t := csv_table()
	var keys: Array = []
	for d in Hints.DEFS:
		keys.append_array([d.title, d.text])
	for p in Hints.GLOSSARY:
		keys.append_array([p[0] if p[0] != "Pact" else "Pactul", p[1]])   # „Pact” e la fel în engleză
	keys.append_array(["Glosar", "Indicii pentru începători", "Resetează indiciile", "Am înțeles", "Indiciile vor apărea din nou."])
	for k in keys:
		check(t.has(k) and t[k] != "", "lipsește traducerea pentru „%s”" % k)
	free_scene(scene)
	var en := new_scene("en")
	en.args["hints"] = "1"
	en.help_panel.visible = true
	en._show_hint("synergy")
	en.hint_panel.visible = true
	en.settings_panel.visible = true
	assert_no_romanian(visible_texts(en), "indicii, glosar și setări în engleză")
	free_scene(en)
	use_classic()



# ───────────────────────── însoțitorii: catalog și modele (pasul C1) ─────────────────────────

const Companions := preload("res://scripts/companion_catalog.gd")
const COMPANION_IDS := ["strajera", "fluierar", "spuza", "lanuta", "hoinara", "vestitor"]


## Înălțimea corpului (fără accesorii și fără călăreț), în unități de lume, din vârfurile plaselor modelului în poza de bază.
func companion_body_top(b: Dictionary) -> float:
	var wrap: Node3D = b.node.get_child(0)
	var model: Node3D = wrap.get_child(0)
	var s: float = wrap.basis.get_scale().y
	var top := -1.0e9
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var skip := false
		var p: Node = mi
		while p != model and p != null:
			if p.has_meta("accessory") or p.has_meta("rider"):
				skip = true
			p = p.get_parent()
		if skip or mi.mesh == null or not mi.visible:
			continue
		var x := Transform3D.IDENTITY
		p = mi
		while p != model and p is Node3D:
			x = p.transform * x
			p = p.get_parent()
		for v in mi.mesh.get_faces():
			top = maxf(top, (x * v).y * s)
	return top


func test_companions_data_file_is_valid_and_complete() -> void:
	var cat = Companions.load_file()
	eq(cat.validate(COMPANION_IDS), [], "companions.json valid: 6 însoțitori, 11 animații fiecare, clipuri și oase existente")
	eq(cat.ids().size(), 6, "exact 6 însoțitori")
	var kinds := {"human": 0, "animal": 0, "rider": 0}
	for id in COMPANION_IDS:
		kinds[str(cat.companions[id].kind)] += 1
	eq(kinds, {"human": 2, "animal": 2, "rider": 2}, "2 îmblânzitori, 2 animale, 2 călăreți")
	for id in COMPANION_IDS:
		var e: Dictionary = cat.companions[id]
		var b: Dictionary = cat.build(id)
		check(b.player != null, "%s: are AnimationPlayer" % id)
		check((b.rider_player != null) == (e.kind == "rider"), "%s: omul de pe cal doar la călăreți" % id)
		for a in Companions.ANIMATIONS:
			var c: Dictionary = e.clips[a]
			if c.has("clip"):
				check(b.player.has_animation(str(c.clip)), "%s: clipul %s există" % [id, c.clip])
		var n_acc := 0
		for p in b.node.find_children("*", "Node3D", true, false):
			if p.has_meta("accessory"):
				n_acc += 1
		var want_acc: int = e.attachments.size() + (e.rider.attachments.size() if e.kind == "rider" else 0)
		eq(n_acc, want_acc, "%s: toate accesoriile sunt atașate" % id)
		if e.kind != "rider":
			var top := companion_body_top(b)
			check(absf(top - float(e.height)) <= float(e.height) * Companions.HEIGHT_TOLERANCE, "%s: corpul are %.2f, fișa spune %.2f (±12%%)" % [id, top, e.height])
		b.node.free()


func test_companions_validation_reports_clear_errors() -> void:
	var good: Dictionary = Companions.load_file().companions.fluierar.duplicate(true)
	var cases := [
		["scale", 0, ["scale", "pozitiv"]],
		["height", "înalt", ["height"]],
		["kind", "dragon", ["kind"]],
		["model", "lipsa.glb", ["lipsa.glb"]],
		["palette", {"NuExista": "#ffffff"}, ["NuExista", "paletă"]],
		["palette", {"Skin": "roșu"}, ["culoarea", "hexazecimală"]],
		["hide", ["NuExista"], ["NuExista", "hide"]],
		["attachments", [{"file": "acc/whistle.glb", "bone": "OsInexistent"}], ["OsInexistent", "nu există"]],
		["attachments", [{"file": "acc/lipsa.glb", "bone": "Head"}], ["lipsa.glb"]],
		["attachments", [{"file": "acc/whistle.glb", "bone": "Head", "culoare": 1}], ["culoare", "necunoscut"]],
		["pose", "NuExista", ["pose"]],
		["rider", {}, ["rider"]],
	]
	for c in cases:
		var d := good.duplicate(true)
		d[c[0]] = c[1]
		var errs: Array = Companions.from_dict({"companions": {"x": d}}).validate()
		check(errors_contain(errs, c[2]), "eroare clară pentru %s=%s: %s" % [c[0], str(c[1]), str(errs)])
	for gone in ["idle", "run"]:   # lipsa unei animații logice
		var d := good.duplicate(true)
		d.clips.erase(gone)
		check(errors_contain(Companions.from_dict({"companions": {"x": d}}).validate(), [gone, "nu are intrare"]), "animația %s lipsă e raportată" % gone)
	var d := good.duplicate(true)
	d.clips.walk.clip = "Fantoma"
	check(errors_contain(Companions.from_dict({"companions": {"x": d}}).validate(), ["Fantoma", "nu există în model"]), "clipul inexistent e raportat cu lista celor disponibile")
	d = good.duplicate(true)
	d.clips.dance.procedural = "zbor"
	check(errors_contain(Companions.from_dict({"companions": {"x": d}}).validate(), ["procedural"]), "procedural necunoscut e raportat")
	var rider: Dictionary = Companions.load_file().companions.hoinara.duplicate(true)
	rider.rider.pose = "Lipsa"
	check(errors_contain(Companions.from_dict({"companions": {"x": rider}}).validate(), ["Lipsa", "poza"]), "poza de călare lipsă e raportată")
	rider = Companions.load_file().companions.hoinara.duplicate(true)
	rider.rider.bone = "OsDeCal"
	check(errors_contain(Companions.from_dict({"companions": {"x": rider}}).validate(), ["OsDeCal"]), "osul calului inexistent e raportat")
	rider = Companions.load_file().companions.hoinara.duplicate(true)
	rider.clips.run.erase("rider")
	check(errors_contain(Companions.from_dict({"companions": {"x": rider}}).validate(), ["rider"]), "animația fără clip pentru om la un călăreț e raportată")
	check(not Companions.from_dict({"companions": 3}).parse_errors.is_empty(), "'companions' care nu e obiect e raportat")
	check(not Companions.load_file("res://data/nu_exista.json").parse_errors.is_empty(), "fișierul lipsă e raportat")


func test_companions_ride_pose_and_palette() -> void:
	var cat = Companions.load_file()
	var b: Dictionary = cat.build("hoinara")
	check(Array(b.rider_player.get_animation_list()).has("CharacterArmature|Ride"), "poza Ride e în modelul călărețului")
	var ride: Animation = b.rider_player.get_animation("CharacterArmature|Ride")
	var sk: Skeleton3D = b.rider_skeleton
	check(ride.get_track_count() >= sk.get_bone_count() * 3, "Ride cheiază toate oasele (%d piste, importul nu scoate pistele neschimbate), ca să nu rămână poza altui clip" % ride.get_track_count())
	b.rider_player.play("CharacterArmature|Ride")
	b.rider_player.advance(0.0)
	var rider_root: Node = sk
	while not rider_root.has_meta("rider"):
		rider_root = rider_root.get_parent()
	var to_root := Companions.skeleton_to_root(rider_root, sk).basis   # scheletul e rotit și scalat față de model
	var v: Vector3 = (to_root * (sk.get_bone_global_pose(sk.find_bone("LowerLeg.L")).origin - sk.get_bone_global_pose(sk.find_bone("UpperLeg.L")).origin)).normalized()
	check(v.z > 0.5 and v.y > -0.7, "coapsa stă înainte, cu genunchiul în față (z=%.2f, y=%.2f)" % [v.z, v.y])
	check(b.arm_bones.has("UpperArm.L") and b.arm_bones.has("Chest"), "filtrul pentru brațe conține brațele și trunchiul")
	b.node.free()
	# paleta: copie pe instanță, scena partajată rămâne neatinsă
	var shared: PackedScene = load("res://models/insotitori/fox.glb")
	var plain: Node = shared.instantiate()
	var before := Color.WHITE
	for mi in plain.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name == "Main":
				before = mi.mesh.surface_get_material(i).albedo_color
	plain.free()
	var fox: Dictionary = cat.build("spuza")
	var painted := false
	for mi in fox.node.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("accessory"):
			continue
		for i in mi.mesh.get_surface_count():
			var o: Material = mi.get_surface_override_material(i)
			if mi.mesh.surface_get_material(i).resource_name == "Main" and o is BaseMaterial3D:
				painted = o.albedo_color.is_equal_approx(Color.html("#3a3330"))
	check(painted, "paleta vulpii colorează materialul Main")
	var again: Node = shared.instantiate()
	for mi in again.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name == "Main":
				check(mi.mesh.surface_get_material(i).albedo_color.is_equal_approx(before), "scena partajată a vulpii e neatinsă")
	again.free()
	var glowing := 0
	for mi in fox.node.find_children("glow*", "MeshInstance3D", true, false):
		var m: Material = mi.get_surface_override_material(0)
		if m is BaseMaterial3D and m.emission_enabled:
			glowing += 1
	check(glowing >= 2, "cărbunele și vârful cozii strălucesc (%d piese)" % glowing)
	fox.node.free()


# ───────────────────────── Pasul A5: monștrii și etapa 1 (profilul v1) ─────────────────────────

## Joacă o partidă locală v1 cap-coadă, cu jucătorul condus de stilul „economie” (Târg, Pacte, luptă, avansare).
func a5_play(seed_value: int, max_rounds := 60) -> LocalSession:
	var session := LocalSession.new(seed_value)
	session.open_start_if_due()
	var guard := 0
	while session.state.phase != "complete" and session.state.round <= max_rounds and guard < 400:
		guard += 1
		var st: Dictionary = session.state
		match st.phase:
			"market":
				while session.state.get("market") != null:
					var m: Dictionary = session.state.market
					if m.window >= 0 and Logic.market_window_ids(session.state, m.window).has(0) and not m.picks.has(0):
						session.intent("market_pick", {"index": Logic.market_free(session.state)[0]})
					session.market_step()
			"pact":
				session.intent("pact_pick", {"index": 0})
				session.pact_step()
			"planning":
				session.intent("auto_plan", {"style": "economie"})
				session.intent("begin_battle")
				session.intent("finish_battle")
			"result":
				if st.choice != null and st.choice.picked < 0:
					session.intent("choose_reward", {"index": 0})
				session.intent("advance")
	return session


func test_a5_classic_calendar_is_unchanged() -> void:
	use_classic()
	eq([Logic.contest_round(1).label, Logic.contest_round(6).label, Logic.contest_round(7).label, Logic.contest_round(31).label], ["2-1", "2-6", "3-1", "7-1"], "etichetele clasice")
	eq(range(1, 20).filter(func(r): return Logic.is_pve(r)), [6, 12, 18], "rundele neutre clasice")
	eq([Logic.stage_length(2), Logic.stage_length(5), Logic.stage_start(2), Logic.stage_start(3)], [6, 6, 1, 7], "etape de 6")
	eq([Logic.start_level(), Logic.start_gold(), Logic.planning_cap(1)], [3, 8, -1], "start clasic")
	check(not Logic.monster_rounds() and Logic.monsters.is_empty(), "clasic: fără monștri")
	check(not Logic.quiet_round(1), "clasic: venit din prima rundă")
	var s := Logic.create(1)
	eq([Logic.deployed(s).size(), Logic.owned(s).size(), s.gold, s.level], [2, 3, 8, 3], "clasic: trusa de start")
	s.round = 6
	eq(Logic.round_opponent(s).name, "Rundă neutră", "clasic: runda 6 e neutră")
	var team := Logic.neutral_team(6)
	check(team.size() == 4 and team.all(func(e): return Logic.species.has(e.unit.line)), "clasic: echipa neutră din familii (etapa + 2)")


func test_a5_v1_calendar_has_stage_one_then_stages_of_six() -> void:
	use_v1()
	var labels: Array = []
	for r in range(1, 17):
		labels.append(Logic.contest_round(r).label)
	eq(labels, ["1-1", "1-2", "1-3", "2-1", "2-2", "2-3", "2-4", "2-5", "2-6", "3-1", "3-2", "3-3", "3-4", "3-5", "3-6", "4-1"], "etichetele v1")
	eq(range(1, 34).filter(func(r): return Logic.is_pve(r)), [1, 2, 3, 9, 15, 21, 27, 33], "rundele cu monștri")
	eq([Logic.stage_length(1), Logic.stage_length(2), Logic.stage_length(9), Logic.stage_start(2), Logic.stage_start(3), Logic.stage_start(4)], [3, 6, 6, 4, 10, 16], "lungimile etapelor")
	eq([Logic.planning_cap(1), Logic.planning_cap(3), Logic.planning_cap(4)], [20, 20, -1], "20 s de pregătire în etapa 1")
	check(Logic.quiet_round(3) and not Logic.quiet_round(4), "etapa 1 fără venit")
	var s := Logic.create(1)
	eq([s.level, s.gold, s.bag, Logic.owned(s).size()], [1, 2, [], 0], "v1: nivel 1, 2 aur, fără componente și unități")
	for id in s.seats:
		eq([s.seats[id].level, s.seats[id].gold, s.seats[id].bag.size(), Logic.owned(s.seats[id]).size()], [1, 2, 0, 0], "botul %d pornește la fel" % id)
	check(Logic.market_due(s), "Târgul de deschidere înainte de 1-1")
	eq(Logic.round_opponent(s).name, "Monștri", "adversarul rundei cu monștri")
	s.round = rn("2-1")
	check(Logic.pact_due(s), "Pactele rămân la 2-1")
	check(not Logic.market_due(s), "etapa 2 nu are Târg")


## La 1-1 fiecare loc are unitatea Târgului de deschidere și 2 aur pentru magazin; boții o pun pe tablă. Omul trebuie
## să o mute singur din bancă (nu există așezare automată): altfel joacă 1-1 cu tabla goală (fără PV pierdute).
func test_a5_opening_market_gives_every_seat_a_unit_and_bots_field_it() -> void:
	use_v1()
	for seed_value in range(1, 21):
		var s := Logic.create(seed_value)
		Logic.market_open(s)
		for o in s.market.offers:
			eq(int(Logic.species[o.line].cost), 1, "costul 1 (sămânța %d)" % seed_value)
		while not Logic.market_step(s):
			pass
		eq([Logic.owned(s).size(), s.bag.size(), s.gold], [1, 1, 2], "jucătorul: unitatea, componenta și 2 aur (sămânța %d)" % seed_value)
		for id in s.seats:
			eq(Logic.owned(s.seats[id]).size(), 1, "botul %d are unitatea Târgului" % id)
		Logic.plan_bots(s)
		for id in s.seats:
			check(Logic.deployed(s.seats[id]).size() >= 1, "botul %d are o unitate pe tablă la 1-1 (sămânța %d)" % [id, seed_value])
		balanced(s, "stocul după Târgul de deschidere")


func test_a5_level_income_and_xp_follow_the_calendar() -> void:
	use_v1()
	var session := a5_play(3, 4)
	var h: Array = session.state.history
	eq(h.slice(0, 3).map(func(e): return [e.label, e.neutral]), [["1-1", true], ["1-2", true], ["1-3", true]], "istoricul etapei 1")
	eq(h.slice(0, 3).map(func(e): return e.fights.filter(func(f): return int(f.home) == 0)[0].homeDamage), [0, 0, 0], "etapa 1: niciun PV pierdut")
	eq(h.slice(0, 3).map(func(e): return e.teams[0].level), [1, 2, 2], "nivelul 1 la 1-1, 2 la 1-2 și 1-3")
	check(int(h[3].teams[0].level) >= 3, "nivelul 3 la 2-1")
	var fresh := Logic.create(5)
	fresh.phase = "result"
	fresh.result = {"income": Logic.round_income(fresh, 1, true), "winner": "home", "homeDamage": 0, "awayDamage": 0, "placement": null, "item": null}
	eq(fresh.result.income.total, 0, "etapa 1 nu dă venit")
	Logic.advance(fresh)
	eq([fresh.gold, fresh.xp, fresh.level], [2, 0, 2], "1-1 → 1-2: fără aur și XP, nivelul 2")


func test_a5_monster_rounds_have_no_choice_and_give_components() -> void:
	use_v1()
	var s := Logic.create(4)
	s.round = rn("1-3")
	s.opponent = Logic.round_opponent(s)
	Logic.begin_battle(s)   # masa goală: pierde, dar globul de rouă cade oricum (A6)
	var dew: Array = s.loot.filter(func(o): return o.orb == "dew")
	eq(dew.size(), 1, "1-3: o componentă")
	check(Logic.components.has(dew[0].item), "componentă cunoscută")
	Logic.finish_battle(s)
	eq(s.choice, null, "fără alegerea 1 din 3")
	eq(Logic.choose_reward(s, 0).message, "Nu ai de ales niciun obiect.", "choose_reward refuzat")
	var item: String = dew[0].item
	Logic.advance(s)
	check(s.bag.has(item) and not s.has("loot"), "componenta intră în inventar la Continuă")
	for id in s.seats:
		check(not s.seats[id].has("loot") and s.seats[id].get("choice") == null, "botul %d: prada dată, fără alegere" % id)
	for label in ["1-1", "1-2"]:
		var t := Logic.create(4)
		t.round = rn(label)
		eq(Logic.pve_loot(t, t.round).filter(func(o): return o.orb == "dew"), [], "%s: fără componente" % label)
	var extra := 0
	for seed_value in range(1, 201):
		var u := Logic.create(seed_value)
		extra += Logic.pve_loot(u, rn("4-6")).filter(func(o): return o.orb == "dew").size() - 1
	check(extra > 40 and extra < 100, "4-6: a doua componentă în ~35%% din cazuri (%d din 200)" % extra)


## A6: tabelul din ARENA.md („Prada”): aurul de lut, componentele de rouă și chihlimbarul, pe rundă; aceeași sămânță
## dă aceeași pradă; unitatea se rezervă din stoc.
func test_a6_loot_draw_follows_the_sheet_and_is_deterministic() -> void:
	use_v1()
	# A7: la 1-2, chihlimbarul dă 2 aur (nu o unitate), iar 1-3 are 2 + 2 aur de lut.
	var want := {"1-1": [2, 0, "unit"], "1-2": [3, 0, "gold"], "1-3": [4, 1, ""], "2-6": [3, 1, ""], "4-6": [4, 1, ""], "6-6": [6, 1, ""], "7-6": [6, 1, ""]}
	for label in want:
		var s := Logic.create(3)
		var loot := Logic.pve_loot(s, rn(label))
		s["loot"] = loot
		var clay := 0
		for o in loot.filter(func(o): return o.orb == "clay"):
			clay += int(o.gold)
		eq(clay, want[label][0], "%s: aurul de lut" % label)
		var dew := loot.filter(func(o): return o.orb == "dew").size()
		check(dew == want[label][1] or (label in ["4-6", "6-6", "7-6"] and dew == 2), "%s: %d componente" % [label, dew])
		var amber := loot.filter(func(o): return o.orb == "amber")
		eq(amber.size(), 1 if want[label][2] != "" else 0, "%s: chihlimbar" % label)
		if not amber.is_empty() and want[label][2] == "gold":
			eq([amber[0].kind, int(amber[0].gold)], ["gold", 2], "%s: chihlimbarul dă 2 aur" % label)
		elif not amber.is_empty():
			eq(amber[0].kind, "unit", "%s: chihlimbarul dă o unitate" % label)
			var cost := int(Logic.species[amber[0].line].cost)
			check(cost == 1 if label == "1-1" else cost <= 2, "%s: unitatea de cost %d" % [label, cost])
			check(Logic.stock_balanced(s), "%s: unitatea din glob e rezervată din stoc" % label)
	var units := 0
	var gold_only := 0
	for seed_value in range(1, 101):
		var s := Logic.create(seed_value)
		for o in Logic.pve_loot(s, rn("3-6")):
			if o.orb == "amber":
				if o.kind == "unit":
					units += 1
					check([2, 3].has(int(Logic.species[o.line].cost)), "3-6: unitate de cost 2–3")
				else:
					gold_only += 1
					eq(int(o.gold), 4, "3-6: altfel 4 aur")
	eq(units + gold_only, 100, "3-6: mereu un glob de chihlimbar")
	check(units > 30 and units < 70, "3-6: unitatea în ~50%% din cazuri (%d din 100)" % units)
	# determinism: două partide cu aceeași sămânță trag aceeași pradă, pentru toate locurile
	var a := Logic.create(11)
	var b := Logic.create(11)
	for st in [a, b]:
		st.round = rn("1-2")
		st.opponent = Logic.round_opponent(st)
		Logic.begin_battle(st)
		Logic.finish_battle(st)
	eq(JSON.stringify(a.loot), JSON.stringify(b.loot), "aceeași sămânță, aceleași globuri (locul 0)")
	for id in a.seats:
		eq(JSON.stringify(a.seats[id].get("loot")), JSON.stringify(b.seats[id].get("loot")), "aceleași globuri (locul %d)" % id)
	check(Logic.stock_balanced(a), "stocul rămâne echilibrat cu globurile pe tablă")
	var c := Logic.create(12)
	c.round = rn("1-2")
	c.opponent = Logic.round_opponent(c)
	Logic.begin_battle(c)
	check(JSON.stringify(c.get("loot")) != JSON.stringify(a.get("loot")) or c.rng != a.rng, "altă sămânță, alt generator")


## A6: globurile cad unde au murit monștrii; la înfrângere cad doar cele de rouă și ale monștrilor uciși.
func test_a6_orbs_fall_where_monsters_died() -> void:
	use_v1()
	var s := Logic.create(2)
	var line: String = Logic.lines[0]
	s.pool[line] -= 1
	s["loot"] = [{"orb": "clay", "kind": "gold", "gold": 1}, {"orb": "amber", "kind": "unit", "line": line},
		{"orb": "dew", "kind": "component", "item": Logic.components.keys()[0]}, {"orb": "clay", "kind": "gold", "gold": 2}]
	var stock_before := int(s.pool[line])
	var outcome := {"winner": "away", "final": [
		{"side": "home", "hp": 0, "tile": 30}, {"side": "away", "hp": 0, "tile": 5}, {"side": "away", "hp": 120, "tile": 9}]}
	Logic.place_loot(s, outcome)
	eq(s.loot.map(func(o): return [o.orb, o.tile]), [["clay", 5], ["dew", 5]], "înfrângere: lutul monstrului ucis și roua")
	eq(int(s.pool[line]), stock_before + 1, "chihlimbarul monstrului rămas în viață: unitatea revine în stoc")
	s["loot"] = [{"orb": "clay", "kind": "gold", "gold": 1}, {"orb": "dew", "kind": "component", "item": "x"}, {"orb": "clay", "kind": "gold", "gold": 1}]
	Logic.place_loot(s, {"winner": "home", "final": [{"side": "away", "hp": 0, "tile": 3}, {"side": "away", "hp": 0, "tile": 8}]})
	eq(s.loot.map(func(o): return o.tile), [3, 8, 3], "victorie: toate globurile, pe purtători, pe rând")
	check(s.loot.all(func(o): return o.taken == false), "globurile pornesc necules")
	# o rundă reală: victoria la 1-1 lasă toate globurile pe hexagoanele monștrilor
	var t := kit(Logic.create(6))
	t.round = rn("1-1")
	t.opponent = Logic.round_opponent(t)
	Logic.begin_battle(t)
	var deaths := {}
	for a in t.battle.final:
		if a.side == "away" and int(a.hp) <= 0:
			deaths[int(a.tile)] = true
	if t.battle.winner == "home":
		eq(t.loot.size(), 3, "1-1 câștigată: 2 globuri de lut și unul de chihlimbar")
	check(t.loot.all(func(o): return deaths.has(int(o.tile))), "fiecare glob stă unde a murit un monstru")


## A6: `collect_orb`: aurul (fără dobândă în runda asta), componenta, unitatea; index invalid și glob deja cules.
func test_a6_collect_orb_gives_contents_once() -> void:
	use_v1()
	var s := Logic.create(7)
	eq(Logic.collect_orb(s, 0).message, "Nu ai globuri de cules.", "fără pradă")
	var line: String = Logic.lines[2]
	s.pool[line] -= 1
	var comp: String = Logic.components.keys()[1]
	s["loot"] = [{"orb": "clay", "kind": "gold", "gold": 3, "tile": 4, "taken": false},
		{"orb": "dew", "kind": "component", "item": comp, "tile": 4, "taken": false},
		{"orb": "amber", "kind": "unit", "line": line, "tile": 6, "taken": false}]
	s.gold = 8
	check(Logic.collect_orb(s, 0).ok, "lutul se culege")
	eq(s.gold, 11, "+3 aur")
	eq(Logic.income(s, false).interest, 0, "aurul din globuri nu intră la dobânda rundei (8 aur → 0)")
	eq(Logic.collect_orb(s, 0).message, "Globul a fost deja cules.", "a doua oară: refuzat")
	eq(Logic.collect_orb(s, 7).message, "Alege un glob de pe tablă.", "index în afara listei")
	eq(Logic.collect_orb(s, -1).message, "Alege un glob de pe tablă.", "index negativ")
	check(Logic.collect_orb(s, 1).ok and s.bag.has(comp), "roua dă componenta")
	var r := Logic.collect_orb(s, 2)
	check(r.ok and Logic.owned(s).any(func(e): return e.unit.line == line), "chihlimbarul pune unitatea în bancă")
	check(Logic.stock_balanced(s), "stocul rămâne echilibrat")
	eq(Logic.loot_left(s), [], "nimic de cules")


## A6: la sfârșitul fazei (`advance`, `advance_bots`) globurile rămase se culeg singure; sesiunea locală acceptă
## `collect_orb` doar după luptă.
func test_a6_leftover_orbs_are_collected_at_the_end_of_the_phase() -> void:
	use_v1()
	var session := LocalSession.new(9)
	var s: Dictionary = session.state
	s.round = rn("1-1")
	s.opponent = Logic.round_opponent(s)
	s.phase = "planning"
	kit(s)
	eq(session.intent("collect_orb", {"index": 0}).message, "Globurile se culeg după luptă.", "în pregătire: refuzat")
	eq(session.intent("collect_orb", {}).ok, false, "fără index: refuzat")
	session.intent("begin_battle")
	eq(session.intent("collect_orb", {"index": 0}).message, "Globurile se culeg după luptă.", "în luptă: refuzat")
	session.intent("finish_battle")
	var gold_before: int = s.gold
	var clay := 0
	for o in s.loot:
		clay += int(o.gold) if o.kind == "gold" else 0
	var first_ok: bool = s.loot.is_empty() or session.intent("collect_orb", {"index": 0}).ok
	check(first_ok, "după luptă: primul glob se culege")
	var bots_gold := {}
	var bots_loot := {}
	for id in s.seats:
		bots_gold[id] = s.seats[id].gold
		var g := 0
		for o in s.seats[id].get("loot", []):
			g += int(o.gold) if o.kind == "gold" else 0
		bots_loot[id] = g
	session.intent("advance")
	check(not s.has("loot") and not s.has("lootGold"), "advance: prada culeasă, fără `lootGold` rămas")
	eq(s.gold - gold_before, clay + int(s.result.income.total if s.result != null else 0), "aurul de lut intră tot (etapa 1: fără venit)")
	for id in s.seats:
		check(not s.seats[id].has("loot"), "botul %d: globurile culese la advance_bots" % id)
		check(s.seats[id].gold >= bots_gold[id] + bots_loot[id] or s.seats[id].gold == bots_gold[id] + bots_loot[id], "botul %d: aurul din globuri" % id)
	check(Logic.stock_balanced(s), "stocul echilibrat după cules")


## A6: banca plină: unitatea care poate evolua intră și evoluează; altfel se vinde la costul ei și revine în stoc.
func test_a6_full_bench_evolves_or_sells_the_orb_unit() -> void:
	use_v1()
	var s := Logic.create(5)
	var line: String = Logic.lines[0]
	var other: String = Logic.lines[1]
	for i in s.bench.size():
		s.bench[i] = Logic.make_unit(s, other)
	Logic.recount_stock(s)
	s.pool[line] -= 1
	s["loot"] = [{"orb": "amber", "kind": "unit", "line": line, "tile": 2, "taken": false}]
	var gold_before: int = s.gold
	var stock_before := int(s.pool[line])
	var r := Logic.collect_orb(s, 0)
	check(r.ok and bool(s.loot[0].get("sold", false)), "banca plină: globul arată „vândut”")
	eq(s.gold - gold_before, int(Logic.species[line].cost), "aurul = costul unității")
	eq(int(s.pool[line]), stock_before + 1, "unitatea revine în stoc")
	check(Logic.stock_balanced(s), "stocul echilibrat")
	# cu două copii deținute, a treia evoluează chiar cu banca plină
	var t := Logic.create(5)
	t.board[0] = Logic.make_unit(t, line)
	t.board[1] = Logic.make_unit(t, line)
	for i in t.bench.size():
		t.bench[i] = Logic.make_unit(t, other)
	Logic.recount_stock(t)
	t.pool[line] -= 1
	t["loot"] = [{"orb": "amber", "kind": "unit", "line": line, "tile": 2, "taken": false}]
	var r2 := Logic.collect_orb(t, 0)
	check(r2.ok and not bool(t.loot[0].get("sold", false)), "poate evolua: nu se vinde")
	check(Logic.owned(t).any(func(e): return e.unit.line == line and int(e.unit.rank) == 1), "unitatea a evoluat")
	check(Logic.stock_balanced(t), "stocul echilibrat după evoluție")
	# eliminarea întoarce în stoc unitățile din globurile necules
	var u := Logic.create(5)
	u.pool[line] -= 1
	u["loot"] = [{"orb": "amber", "kind": "unit", "line": line, "tile": 2, "taken": false}]
	var before_elim := int(u.pool[line])
	Logic.eliminate(u, 0)
	check(int(u.pool[line]) >= before_elim + 1 and not u.has("loot"), "eliminat: unitatea din glob revine în stoc")


func test_a5_monster_teams_follow_the_sheet() -> void:
	use_v1()
	var after := ["ciupercar", "buret", "buret", "tentacel", "tentacel", "bondarel"]
	var want := {"1-1": ["jeleus", "jeleus"], "1-2": ["jeleus", "jeleus", "ghimpuc"], "1-3": ["ghimpuc", "ghimpuc", "buret", "buret"],
		"2-6": ["tentacel", "tentacel", "bondarel", "bondarel"], "3-6": ["jeleus", "jeleus", "ghimpuc", "bondarel", "bondarel"],
		"4-6": ["ciupercar", "buret", "buret", "tentacel"], "5-6": ["ciupercar", "buret", "buret", "tentacel", "tentacel"],
		"6-6": after, "7-6": after}
	for label in want:
		var team := Logic.neutral_team(rn(label))
		eq(team.map(func(e): return e.unit.line), want[label], "echipa de la " + label)
		var slots := {}
		for e in team:
			eq(int(e.unit.stage), Logic.contest_round(rn(label)).stage, "etapa monstrului")
			eq(Logic.FRONT_SLOTS.has(e.slot), int(Logic.monsters[e.unit.line].reach) <= 1, "%s: corp la corp în față, distanță în spate" % e.unit.line)
			slots[e.slot] = true
		eq(slots.size(), team.size(), "locuri distincte la " + label)
	for r in range(1, 40):
		if Logic.is_pve(r):
			eq(Logic.neutral_team(r).any(func(e): return e.unit.line == "ciupercar"), Logic.contest_round(r).stage >= 4, "monstrul mare doar din etapa 4 (runda %d)" % r)
	eq(Logic.neutral_team(rn("1-1")), Logic.neutral_team(rn("1-1")), "echipele sunt fixe")


func test_a5_monsters_json_matches_the_sheet_and_never_enters_the_shop() -> void:
	use_v1()
	var factors: Array = Logic.monster_cfg.stageFactors
	eq(factors, [0.45, 1, 1.45, 2, 2.6, 3.2, 3.8], "factorii pe etapă")
	var names := {"jeleus": "Jeleuș", "ghimpuc": "Ghimpuc", "buret": "Bureț", "tentacel": "Tentăcel", "bondarel": "Bondărel", "ciupercar": "Bătrânul Ciupercar"}
	eq(Logic.monsters.keys(), names.keys(), "cei 6 monștri din fișă")
	for key in Logic.monsters:
		var m: Dictionary = Logic.monsters[key]
		eq(m.name, names[key], "numele " + key)
		check(Logic.abilities.has(m.effect) and Logic.traits.has(m.role), "%s: abilitatea și rolul există" % key)
		check(m.types.all(func(t): return Logic.types.has(t)), "%s: elemente cunoscute" % key)
		# A7: din etapa 4, PV și atacul au în plus `statBoost` (puterea abilității urmează doar `stageFactors`).
		var boost: Dictionary = Logic.monster_cfg.get("statBoost", {})
		var b4 := float(boost.get("4", 1.0))
		var base: Array = [float(m.stats["4"][0]) / (2.0 * b4), float(m.stats["4"][1]) / (2.0 * b4)] if key == "ciupercar" else [float(m.stats["2"][0]), float(m.stats["2"][1])]
		for st in m.stats:
			var f := float(factors[int(st) - 1]) * float(boost.get(st, 1.0))
			check(absf(float(m.stats[st][0]) - base[0] * f) <= 10.0, "%s etapa %s: PV ≈ baza × factor" % [key, st])   # A7: rotunjit de două ori la 10
			check(absi(int(m.stats[st][1]) - Logic.jsround(base[1] * f)) <= 1, "%s etapa %s: atac = baza × factor" % [key, st])
		check(not Logic.species.has(key) and not Logic.lines.has(key), "%s nu e familie" % key)
	eq(Logic.monster_stats("jeleus", 1).hp, 270, "Jeleuș la etapa 1")
	var big := Logic.monster_stats("ciupercar", 4)
	eq([big.hp, big.attack, big.power, big.survivors], [5780, 238, 260, 3], "Ciupercarul la etapa 4 (A7: ×1,7): 260 putere, contează ca 3")
	eq(Logic.monster_cfg.statBoost, {"4": 1.7, "5": 1.31, "6": 1.15, "7": 1.15}, "A7: întărirea din etapele 4–7")
	eq(Logic.monster_stats("bondarel", 9).hp, 2010, "după etapa 7 rămân valorile ei")
	var s := Logic.create(7)
	for key in Logic.monsters:
		check(not s.pool.has(key), "%s nu e în stoc" % key)
	for _i in 30:
		s.locked = false
		Logic.refill_shop(s)
		check(s.shop.all(func(l): return l == null or not Logic.monsters.has(l)), "magazinul nu are monștri")
	Logic.market_open(s)
	check(s.market.offers.all(func(o): return not Logic.monsters.has(o.line)), "Târgul nu are monștri")
	var views := {}
	for key in Logic.monsters:
		views[key] = Logic.monsters[key].view
	eq(Models.from_dict({"forms": views}).validate(Logic.monsters.keys()), [], "modelele și clipurile monștrilor sunt valide")


func test_a5_monster_combat_thorns_and_big_survivor_weight() -> void:
	use_v1()
	var actors := Logic.make_actors(Logic.monster_team(rn("1-2")), "away")
	var thorn: Dictionary = actors.filter(func(a): return a.line == "ghimpuc")[0]
	check(thorn.fx.any(func(fx): return fx.kind == "thorns" and is_equal_approx(float(fx.portion), 0.2)), "Ghimpuc: pasivul Ghimpi")
	var counts := Logic.trait_counts(Logic.monster_team(rn("3-6")).map(func(e): return e.unit))
	eq(counts.values().reduce(func(a, b): return a + b, 0), 0, "monștrii nu dau sinergii")
	var outcome := {"winner": "away", "homeAlive": 0, "awayAlive": 2, "final": [
		{"side": "away", "line": "ciupercar", "hp": 10}, {"side": "away", "line": "buret", "hp": 5}, {"side": "away", "line": "buret", "hp": 0}]}
	eq(Logic.monster_survivors(outcome), 4, "Ciupercarul contează ca 3")
	eq(Logic.pve_damage(rn("4-6"), outcome, {"hp": 100}).homeDamage, -1 + 2 * 4 + 4, "PV pierdute la 4-6")
	eq(Logic.pve_damage(rn("1-3"), outcome, {"hp": 100}).homeDamage, 0, "etapa 1: fără PV pierdute")


func test_a5_v1_matches_are_deterministic_and_balanced() -> void:
	use_v1()
	var digests := {}
	for seed_value in [1, 2]:
		var a := a5_play(seed_value)
		var b := a5_play(seed_value)
		eq(JSON.stringify(a.state, "", true).sha256_text(), JSON.stringify(b.state, "", true).sha256_text(), "aceeași sămânță, aceeași partidă (%d)" % seed_value)
		eq(a.state.phase, "complete", "partida %d se termină" % seed_value)
		balanced(a.state, "stocul la final (%d)" % seed_value)
		digests[JSON.stringify(a.state.history, "", true).sha256_text()] = true
	eq(digests.size(), 2, "semințe diferite, partide diferite")


func test_a5_room_starts_with_the_opening_market_and_monster_rounds_have_no_choice() -> void:
	use_v1()
	var room := new_room(2)
	room.start(0, 9, 0)
	eq(room.phase, "market", "camera v1 începe cu Târgul de deschidere")
	skip_pact(room)
	eq([room.phase, int(room.state.round)], ["planning", 1], "apoi 1-1")
	eq(room.deadline - room.phase_started, mini(int(room.cfg.planning_ms), 20000), "pregătirea din etapa 1: cel mult 20 s")
	var now: int = room.deadline
	var guard := 0
	while int(room.state.round) <= rn("1-3") and room.phase != "final" and guard < 40:
		guard += 1
		if room.phase == "result":
			check(room.state.get("choice") == null and room.state.seats[1].get("choice") == null, "fără alegere după runda cu monștri")
		if room.deadline > now:
			now = room.deadline
		room.tick(now)
	eq(int(room.state.round), rn("2-1"), "după etapa 1 urmează 2-1")
	check(room.journal().all(func(e): return e.k != "auto_reward"), "nicio recompensă automată")
	var journal: Array = JSON.parse_string(JSON.stringify(room.journal()))
	eq(Room.replay(journal, FAST_ROOM).state_digest(), room.state_digest(), "rejucarea etapei 1 dă aceeași stare")
	use_classic()
