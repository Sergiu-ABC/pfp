extends Node3D
## Runda etalon 2-1 → 2-2: arena 3D, banca, magazinul, XP, inventarul și lista de jucători.
## Interfața doar citește starea și apelează regulile portate din game_logic.gd; nu calculează reguli.
## Argumente după `--`: --seed=<n>, --scenario (joacă fluxul din DESIGN.md prin mouse simulat),
## --shots=<folder absolut>, --tag=<sufix pentru capturi și raport>.
## --set=v1|expanded|classic alege profilul de reguli (v1 se încarcă peste setul extins). Jocul normal, --scenario=online,
## --scenario=traits și --scenario=items folosesc v1 implicit, --scenario=expanded-set setul extins; celelalte scenarii și --autoplay, setul clasic.
## Partida (pasul 07): --timer=<s> pregătire cronometrată (0 = manual), --result-timer=<s> continuare automată;
## configurația de test: --autoplay[=stil] --fast [--report=<fișier.json>] joacă singură o partidă cap-coadă și iese.

const Logic := preload("res://scripts/game_logic.gd")
const Sfx := preload("res://scripts/sfx.gd")
const Music := preload("res://scripts/music.gd")
const Models := preload("res://scripts/model_catalog.gd")
const Loc := preload("res://scripts/loc.gd")
const LocalSession := preload("res://scripts/session/local_session.gd")
const BoardGeometry := preload("res://scripts/board_geometry.gd")
const OnlineUI := preload("res://scripts/net/online_ui.gd")
const SynergyPanel := preload("res://scripts/synergy_panel.gd")
const PortraitCache := preload("res://scripts/portrait_cache.gd")
const RecipePanel := preload("res://scripts/recipe_panel.gd")
const MarketView := preload("res://scripts/market_view.gd")
const PactView := preload("res://scripts/pact_view.gd")
const AvatarView := preload("res://scripts/avatar_view.gd")
const WalkArea := preload("res://scripts/walk_area.gd")
const RivalCompanions := preload("res://scripts/rival_companions.gd")
const LootOrbs := preload("res://scripts/loot_orbs.gd")
const StreakIcon := preload("res://scripts/streak_icon.gd")
const Widgets := preload("res://scripts/genre_widgets.gd")
const UnitSheet := preload("res://scripts/unit_sheet.gd")   # L5 §4.6: fișa unității (zona H)
const SHEET_DELAY := 500.0     # ms de hover până apare fișa (L5 §4.6); clicul dreapta o fixează   # L5: cronologia, bara de timp, dobânda, graficul de daune

const R := 1.1
const W := 1.7320508 * R
const BENCH_STEP := 1.62
const HOME := Color(0.30, 0.64, 1.0)
const AWAY := Color(1.0, 0.36, 0.30)
const GOLD := Color(1.0, 0.81, 0.36)
const GOOD := Color(0.46, 0.9, 0.56)
const BAD := Color(1.0, 0.42, 0.36)
const MUTED := Color(0.62, 0.68, 0.76)
const TEXT := Color(0.93, 0.95, 0.98)
const PANEL_BG := Color(0.065, 0.085, 0.115, 0.93)
const PANEL_LINE := Color(0.2, 0.26, 0.34)
const CostColors := preload("res://scripts/cost_colors.gd")   # L1: sursa unică a culorii costului (1 gri … 5 galben)
const CostGem := preload("res://scripts/cost_gem.gd")
const Hints := preload("res://scripts/hints.gd")   # L6: indiciile primei partide și glosarul
const TIER := CostColors.COLORS
const RARITY := {4: "Epică", 5: "Legendară"}
const TILE_HOME := Color(0.5, 0.56, 0.64)    # A1: piatră rece și mai deschisă decât pavajul (G9: 0.38, 0.46, 0.56)
const TILE_AWAY := Color(0.58, 0.52, 0.51)    # A1: piatră caldă, mai puțin saturată (G9: 0.5, 0.42, 0.42); shaderul adaugă nuanța adversarului
const PAD := Color8(0x2a, 0x31, 0x3d)
const SCENARIO_DEVICE := 77
const SHOP_PREVIEW_Y := -126.0   # L3: marginea de sus a HUD-ului de jos (−120), cu 6 de aer
const ITEM_CELL := 34.0        # L2, zona D: icoanele obiectelor, la pasul 40 (34 + 6)
const ITEM_LINE := Color(0.27, 0.341, 0.435)   # #45576F, chenarul componentelor
const UNIT_SCALE := 1.45       # modelele mărite față de hexagon (G9: 1,3 → 1,45), ca să fie lizibile la 1366×768
const CAM_PITCH := 55.0        # grade sub orizontală; camera se apropie cât încap tabla și banca
const CAM_FOV := 45.0          # G9: perspectivă vizibilă (rândul din față ~1,35× cel din spate, înainte ~1,27×); înainte 30, la 47°
const CAM_ZOOM := 2.5          # G9: cu câte grade se strânge FOV-ul în luptă (apropierea de la început)
# A2: zoomul și panoramarea (docs/ARENA.md, „Camera”). Factorul înmulțește distanța de la _fit_camera.
const CAM_NEAR := 0.55         # apropierea maximă
const CAM_FAR := 1.3           # depărtarea maximă; unghiul coboară liniar de la 55° la 48° între 1,0 și 1,3
const CAM_FAR_PITCH := 48.0
const CAM_STEP := 0.9          # un pas de rotiță
const CAM_MARKET := Vector2(0.7, 1.1)   # zoomul permis în Târg
const CAM_PAN := Rect2(-9, -7, 18, 16)  # ținta camerei rămâne pe platformă (x ±9, z -7…9)
const TILE_TOP := 0.86         # G9: raza feței de sus a dalei, în R; teșitura coboară până la TILE_SIDE
const TILE_SIDE := 0.95
const TILE_BEVEL := 0.07
const TILE_DEPTH := 0.42       # dala intră în patul de ardezie al podiumului (arena.gd, build_dais)
const SETTINGS_PATH := "user://settings.cfg"
const MATCH_MODES := [["standard", "Partidă standard"], ["training", "Antrenament"]]
const WINDOW_MODES := [["Fereastră 1280×720", Vector2i(1280, 720)], ["Fereastră 1366×768", Vector2i(1366, 768)],
	["Fereastră 1600×900", Vector2i(1600, 900)], ["Fereastră 1920×1080", Vector2i(1920, 1080)], ["Ecran complet", Vector2i.ZERO]]

var session                    # GameSession (pasul F1): orice acțiune de joc trece prin session.intent()
var state: Dictionary:         # starea locului tău, citită din session.state_for(); doar pentru redare
	set(value):
		state = value
		if session != null:
			session.load_state(value)   # scenariile și testele pot porni dintr-o stare pregătită
var models                    # catalogul modelelor de unități (pasul 08a), citit din data/models.json
var model_errors: Array = []
var args := {}
var cols := 7
var rows := 8
var camera: Camera3D
var sfx: Node
var music: Node
var last_tick := -1
var sfx_slider: HSlider
var music_slider: HSlider
var tiles: Array = []          # {mat, base}
var pads: Array = []           # {mat, base}
var views := {}                # id unitate -> vedere (pregătire)
var fighters := {}             # id actor -> vedere (luptă)
var ui_sig := {}               # semnăturile listelor reconstruite de _refresh_ui
var pending_spawns: Array = []  # adversari a căror vedere se creează în cadrele următoare (act_fight)
var leaving: Array = []        # vederi care ies din scenă (contopire la evoluție, vânzare)
var vfx: Vfx                    # efectele cu particule (pasul G4), pornite doar din jurnalul de luptă
var fx_mute := false            # true cât se aplică jurnalul fără redare (sărit, reconectare)
var last_atk := {}              # ultimul atac din jurnal: deosebește thorns de o lovitură obișnuită
var prev_ev_type := ""          # evenimentul dinainte: deosebește lifesteal de o vindecare de obiect
var floats: Array = []         # texte plutitoare
var links: Array = []          # arce atacator → țintă, desenate peste scenă
var mouse := Vector2.ZERO
var hover = null               # vedere sub cursor
var hover_slot = null          # {"zone": "board"|"bench"|"enemy", "slot": n}
var selected = null
var press = null               # {"view", "pos"}
var dragging := false
var item_pick := -1
var item_press = null          # L2: {"index", "pos"} cât e apăsată o icoană din grila de obiecte
var item_drag := false         # L2: obiectul e tras spre o unitate
var playback = null            # {"delay", "ms", "next", "after"}: ceasul luptei, în ms simulate
var first_hit := {}             # primul atac al echipei tale în lupta curentă (scenariul „race”)
var speed := 1.0               # 1×, 2×, 4×: scalează doar ceasul redării, nu simularea
var result_shown := false
var evolutions := 0            # câte animații de evoluție au pornit (teste)
var banner_until := 0.0

# Interfață
var ui: Control
var overlay: Control
var stage_label: Label
var phase_label: Label         # L3: faza într-un cuvânt; restul (adversarul, starea) în sfat
var time_label: Label          # L3: secundele fazei, lângă fază
var top_bar: PanelContainer    # L3, zona A
var timeline                   # L5 §4.1: cronologia etapei (Widgets.Timeline)
var phase_bar                  # L5 §4.2: bara de timp a fazei (Widgets.PhaseBar)
var phase_total := 0.0         # ms: cât a durat faza de la armare (numitorul barei de timp)
var phase_mark := 0.0          # termenul pentru care s-a calculat `phase_total`
var phase_paused := false      # rezumatul luptei a oprit ceasul: la reluare, bara continuă de unde era
var interest_coins             # L5 §4.3: monedele de dobândă de lângă aur (Widgets.InterestCoins)
var unit_sheet: RefCounted     # L5 §4.6: fișa unităților de pe tablă, din bancă și de la Târg (`tooltip` e panoul ei)
var offer_sheet: RefCounted    # L5 §4.6: aceeași fișă pentru cardurile din magazin (`offer_panel` e panoul ei)
var sheet_key := ""            # ce arată fișa acum (unitate, ofertă de Târg); schimbarea repornește întârzierea
var sheet_t0 := 0.0
var sheet_sig := ""            # conținutul ultimei umpleri: fișa se reconstruiește doar când se schimbă
var sheet_pin = null           # vederea fixată cu clic dreapta; Esc sau un clic în altă parte o eliberează
var card_hover := -1           # cardul de sub cursor (L5 §4.6, §4.9, §4.10)
var card_hover_t0 := 0.0
var card_peek := -1            # cardul a cărui fișă apare după 500 ms de hover (fără clic dreapta)
var card_row: HBoxContainer    # F2: cele cinci carduri
var card_fx: Control           # L5 §4.10: rama care pulsează pe cardul ce îți dă o stea, peste HUD
var free_warned := -1          # L5 §4.8: runda în care a apărut avertismentul din ultimele 5 s
var sell_zone: PanelContainer  # L5 §4.4: peste F2 cât tragi o unitate de-a ta; eliberarea o vinde
var sell_label: Label
var players_panel: PanelContainer   # L3, zona E
var btn_help: Button           # L3: „?” deschide ajutorul (F1)
var help_panel: PanelContainer # L3: tastele; L6 adaugă glosarul în help_box
var help_box: VBoxContainer
var hints_seen := {}              # L6: indiciile deja arătate (în settings.cfg, secțiunea [hints])
var hint_id := ""                 # indiciul de pe ecran acum, sau ""
var hint_t0 := 0.0
var hint_gap_until := 0.0         # pauza dintre două indicii: unul pe moment
var hint_panel: PanelContainer
var hint_arrow: Label
var hint_title: Label
var hint_text: Label
var hint_ring: Panel
var hint_check: CheckBox          # Setări: indicii pentru începători
var players_box: VBoxContainer
var items_box: GridContainer   # L2: grila de obiecte (zona D)
var recipes_tab: Button        # L2: fila „Rețete · R” deasupra grilei
var item_ghost: TextureRect    # L2: icoana obiectului tras, sub cursor
var tooltip_items: Container   # L2: cele 3 locuri de obiecte din fișa unității
var portraits: Node            # portretele cardurilor, randate la pornire (G6)
var inventory_scroll: ScrollContainer
var gold_label: Label
var level_label: Label
var xp_bar: ProgressBar
var xp_label: Label
var odds_label: Label
var btn_xp: Button
var btn_reroll: Button
var btn_lock: Button
var btn_fight: Button
var btn_speed: Button
var btn_skip: Button
var cards: Array = []
var offer_slot := -1
var offer_panel: PanelContainer
var offer_title: Label
var offer_progress: Label
var offer_stats: Label
var xp_preview: PanelContainer
var xp_forecast: RichTextLabel   # L5 §4.5: sfatul nivelului; cotele, fiecare cost în culoarea lui
var toast: Label
var gold_pop: Label
var gold_pop_t0 := -10000.0
var toast_until := 0.0
var toast_prev: Label          # L3, zona B: rândul vechi, împins în sus de unul nou
var toast_prev_until := 0.0
var xp_hover := false          # L3: caseta cu cotele de XP apare doar la hover pe nivel sau pe XP
var fight_ctl: VBoxContainer   # L3: Viteză și Sari, în locul butonului LUPTĂ cât ține lupta
var banner: Label
var result_panel: PanelContainer
var result_title: Label
var result_text: Label
var btn_summary: Button
var summary_box: VBoxContainer
var summary_elimination: Label
var summary_scroll: ScrollContainer
var summary_teams := {}
var battle_summary := {}
var summary_time_left := 0.0
var btn_continue: Button
var reward_box: HBoxContainer
var phase_deadline: float:     # ms: când expiră faza curentă (0 = fără limită); ceasul e în sesiune
	get:
		return session.deadline if session != null else 0.0
	set(value):
		if session != null:
			session.deadline = value
var phase_seconds_left := -1   # ultima valoare afișată
var auto_style := ""           # --autoplay: jucătorul e condus de codul de decizie al unui stil
var fast := false              # --fast: faze accelerate (pregătire și rezultat 0,15 s, lupta sărită)
var auto_next := 0.0
var match_t0 := 0
var match_log: Array = []
var tooltip: PanelContainer
var tooltip_label: Label
var board_label: Label         # locurile de pe tablă, mare, lângă aur
var econ_reason: Label         # de ce XP/reroll sunt indisponibile
var fight_reason: Label
var btn_settings: Button
var settings_panel: PanelContainer
var vol_slider: HSlider
var fx_slider: HSlider
var window_pick: OptionButton
var lang_pick: OptionButton
var mode_pick: OptionButton
var settings := {"volume": 0.8, "window": 0, "effects": 1.0, "language": Loc.DEFAULT, "match_mode": "standard", "sfx_volume": 1.0, "music_volume": 0.6,
	"server": "127.0.0.1:24680", "nick": "", "avatar": 0, "quality": -1, "camera_motion": true, "camera_follow": false, "combat_text": "reduced", "hints": true}
var quality_pick: OptionButton    # presetarea de calitate (pasul G1)
var camera_check: CheckBox        # mișcarea camerei în luptă (pasul G9)
var follow_check: CheckBox        # A2: camera urmărește însoțitorul la zoom
var ctext_pick: OptionButton      # „Text de luptă”: complet / redus / oprit (pasul L4)
const COMBAT_TEXT := ["full", "reduced", "off"]
const EFFECTIVE_HIT := Color(1.0, 0.624, 0.263)   # #FF9F43: lovitură eficientă în modul „redus” (fișa L0 §2.4)
const REDUCED_FLOOR := 0.08   # modul „redus”: o cifră apare doar la 8 % din PV-ul maxim al țintei (cifrele mici se adună)
var quality_restart: Button
var outline_mats := {}             # materiale de contur partajate: "hov", "sel"
var quality_level := 0             # nivelul redat acum (0 Low, 1 Medium, 2 High); fără Forward+ rămâne 0
var glow_base := 0.55
var sun_light: DirectionalLight3D
var rim_light: DirectionalLight3D
var arena: Arena   # decorul 3D (G2; arena plutitoare de la A1)
var avatar: Node3D              # avatarul jucătorului (pasul T5), lângă bancă
var emote_ready_t := 0.0         # C4: cât timp stau emoțiile oprite (secunde de la pornirea jocului)
var rivals: RefCounted            # C6: însoțitorii rivalilor (vizitat sau adversar)
var loot_orbs: RefCounted         # A6: globurile de pradă de pe tablă
var rival_emotes: Dictionary = {}   # loc (din vederea mea) → {id, t}: emoțiile primite online; le desenează C6
var _syn_score := -1            # câte trepte de sinergie sunt atinse (o creștere = reacție a însoțitorului)
var avatar_hold := -1           # PV-ul arătat pe avatar cât durează lupta (-1 = urmărește starea)
var avatar_pick: Button          # în Setări: numele însoțitorului ales, deschide ecranul de alegere
var companion_panel: PanelContainer
var companion_picker: VBoxContainer
var streak_row: HBoxContainer   # seria lângă aur: simbol, lungime și aurul din runda următoare
var streak_icon: Control
var streak_label: Label
var online_ui                  # panoul „Joacă online”, lobby-ul și indicatorul de conexiune (pasul O3)
var server_edit: LineEdit
var btn_online: Button
var fx_level := 1.0            # intensitatea efectelor: 0 (oprite) … 1 (complete)
var env: Environment
# Pasul G9: camera în perspectivă, apropierea în luptă, tremurul și efectul de diorama.
var cam_attr: CameraAttributesPractical   # adâncimea de câmp pe fundal (Medium/High)
var vignette: TextureRect                 # vigneta (Medium/High), sub toată interfața
var blob_mat: StandardMaterial3D          # umbra-pată de sub unități (toate nivelurile; mai discretă cu SSAO)
var cam_dist := 30.0                      # distanța calculată de _fit_camera
var cam_zoom := 0.0                       # 0 = pregătire, 1 = apropierea din luptă
var cam_shake := Vector2.ZERO             # decalajul de tremur aplicat acum peste h_offset/v_offset
var shake_t0 := -10000.0
var shake_amp := 0.0
var cam_base := Vector2.ZERO              # A2: h_offset/v_offset de la _fit_camera (centrarea în zona liberă), la factorul 1
var cam_f := 1.0                          # A2: factorul de zoom aplicat acum (1 = cadrul implicit)
var cam_f_goal := 1.0
var cam_t := Vector3.ZERO                 # A2: ținta camerei pe planul y = 0 (panoramarea)
var cam_t_goal := Vector3.ZERO
var cam_tau := 0.05                       # constanta interpolării: rotița (~0,15 s) sau resetarea (~0,3 s)
var cam_pan = null                        # poziția cursorului cât e tras clicul mijloc
var cam_follow_hold := false              # o panoramare manuală suspendă urmărirea
var cam_saved = null                      # zoomul de pe tablă, păstrat cât durează Târgul
var perf_process_us := 0          # durata ultimului _process, pentru proba de performanță (pasul 11)
var kb_slot = null             # cursorul de tastatură pe tablă/bancă: {"zone", "slot"}
var visited_id := 0
## A4: vizita în luptă. `watch`: {seat, foe, battle (null până sosește), done, ends_at, asked_at}; `home_fight`: lupta ta, care
## continuă în fundal ({pb, first_hit, done, winner}): `done` e semnul că s-a încheiat în timpul vizitei.
var watch = null
var home_fight = null
var scout_fight: Label
var rival_views := {}
var player_buttons := {}
var inventory_panel: PanelContainer
var shop_panel: PanelContainer
var scout_panel: PanelContainer
var scout_title: Label
var scout_traits: Label
var scout_pacts: HBoxContainer
var synergy_panel: RefCounted   # panoul de sinergii cu praguri (profilul v1)
var recipe_panel: RefCounted   # grila rețetelor (profilul v1, tasta R)
var market_view: RefCounted    # Târgul (pasul T3): cercul din mijlocul tablei, panoul cu ordinea alegerilor
var pact_view: RefCounted      # Pactele (pasul T4): ecranul cu cele 3 cărți și pictogramele pactelor alese
var scout_team: Array = []
var scout_units: GridContainer
var btn_home: Button


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	Loc.set_lang(String(args.get("lang", Loc.DEFAULT)))   # limba salvată se citește în _load_settings
	var expanded_scenario: bool = args.get("scenario", "") == "expanded-set"
	var v1_scenario: bool = args.get("scenario", "") in ["online", "traits", "items", "market", "pacts", "vfx", "liveshop", "l5", "l6"]
	var classic_default: bool = (args.has("scenario") and not expanded_scenario and not v1_scenario) or args.has("autoplay")
	var profile: String = args.get("set", "classic" if classic_default else ("expanded" if expanded_scenario else "v1"))
	Logic.load_data("res://data/rules.json", "res://data/economy.json", true, profile == "expanded", profile == "v1")
	_load_models()
	if (args.has("scenario") and not expanded_scenario) or args.has("start-shop"):
		Logic.economy.match["startShop"] = args.get("start-shop", "fixed")
	_set_session(LocalSession.new(int(args.get("seed", "1"))))   # online se alege din meniu (`attach_online`)
	state = session.state_for(session.seat_id())
	if args.has("autoplay"):
		auto_style = "economie" if args.autoplay == "1" else String(args.autoplay)
	fast = args.has("fast")
	match_t0 = Time.get_ticks_msec()
	cols = Logic.rules.columns
	rows = Logic.rules.sideRows * 2
	sfx = Sfx.new()
	add_child(sfx)
	music = Music.new()
	add_child(music)
	_setup_input()
	_build_world()
	_build_ui()
	market_view = MarketView.new()
	market_view.build(self)
	rivals = RivalCompanions.new()
	rivals.main = self
	loot_orbs = LootOrbs.new(self)
	pact_view = PactView.new()
	pact_view.build(self)
	for n in [top_bar, players_panel, tooltip, help_panel, settings_panel]:   # L3: A și E rămân deasupra umbrei Pactului
		ui.move_child(n, -1)
	_load_settings()
	if Logic.v1_active and not args.has("scenario"):
		session.open_start_if_due()   # A5: Târgul de deschidere înainte de 1-1 (T4: altfel Pactele de la 2-1)
	_sync_units(false)
	_arm_phase()
	_refresh_ui()
	_show_banner(tr("Etapa %s · Pregătire") % _label(), 1800)
	_sync_market()
	_sync_pact()
	if not model_errors.is_empty():
		_show_banner(tr("models.json: %d erori. %s") % [model_errors.size(), model_errors[0]], 9000, BAD)
	if args.get("scenario", "") == "race":
		_run_race_scenario()
	elif args.get("scenario", "") == "economy":
		_run_economy_scenario()
	elif args.get("scenario", "") == "evolution":
		_run_evolution_scenario()
	elif args.get("scenario", "") == "ux":
		_run_ux_scenario()
	elif args.get("scenario", "") == "perf":
		_run_perf_scenario()
	elif args.get("scenario", "") == "models":
		_run_models_scenario()
	elif args.get("scenario", "") == "i18n":
		_run_i18n_scenario()
	elif args.get("scenario", "") == "scout":
		preload("res://scenarios/scout_scenario.gd").run(self)
	elif args.get("scenario", "") == "l5":
		preload("res://scenarios/l5_scenario.gd").run(self)
	elif args.get("scenario", "") == "l6":
		preload("res://scenarios/l6_scenario.gd").run(self)
	elif args.get("scenario", "") == "battle-summary":
		preload("res://scenarios/battle_summary_scenario.gd").run(self)
	elif args.get("scenario", "") == "shop-preview":
		preload("res://scenarios/shop_preview_scenario.gd").run(self)
	elif args.get("scenario", "") == "online":
		preload("res://scenarios/online_scenario.gd").run(self)
	elif args.get("scenario", "") == "vfx":
		preload("res://scenarios/vfx_scenario.gd").run(self)
	elif args.get("scenario", "") == "traits":
		preload("res://scenarios/traits_scenario.gd").run(self)
	elif args.get("scenario", "") == "items":
		preload("res://scenarios/items_scenario.gd").run(self)
	elif args.get("scenario", "") == "market":
		preload("res://scenarios/market_scenario.gd").run(self)
	elif args.get("scenario", "") == "pacts":
		preload("res://scenarios/pacts_scenario.gd").run(self)
	elif args.get("scenario", "") == "liveshop":
		preload("res://scenarios/liveshop_scenario.gd").run(self)   # pasul T9
	elif args.get("scenario", "") == "avatar":
		preload("res://scenarios/avatar_scenario.gd").run(self)
	elif args.get("scenario", "") == "arena":
		preload("res://scenarios/arena_scenario.gd").run(self)   # pașii A0–A1
	elif args.get("scenario", "") == "pve":
		preload("res://scenarios/pve_scenario.gd").run(self)   # pasul A5
	elif args.get("scenario", "") == "camera_zoom":
		preload("res://scenarios/camera_zoom_scenario.gd").run(self)   # pasul A2
	elif args.get("scenario", "") == "companion_rivals":
		preload("res://scenarios/companion_rivals_scenario.gd").run(self)   # pasul C6
	elif args.get("scenario", "") == "companion_market":
		preload("res://scenarios/companion_market_scenario.gd").run(self)   # pasul C5
	elif args.get("scenario", "") == "companion_emote":
		preload("res://scenarios/companion_emote_scenario.gd").run(self)   # pasul C4
	elif args.get("scenario", "") == "companion_walk":
		preload("res://scenarios/companion_walk_scenario.gd").run(self)   # pasul C3
	elif args.get("scenario", "") == "companion_pick":
		preload("res://scenarios/companion_pick_scenario.gd").run(self)   # pasul C2
	elif args.get("scenario", "") == "companion":
		preload("res://scenarios/companion_scenario.gd").run(self)   # pasul C1
	elif expanded_scenario:
		preload("res://scenarios/expanded_set_scenario.gd").run(self)
	elif args.has("scenario"):
		_run_scenario()


func _label() -> String:
	return Logic.contest_round(state.round).label


# ───────────────────────── Lumea 3D ─────────────────────────

func tile_pos(tile: int) -> Vector3:
	return BoardGeometry.tile_pos(tile, cols, rows, R)


func bench_pos(slot: int) -> Vector3:
	return Vector3((slot - (Logic.rules.benchSize - 1) / 2.0) * BENCH_STEP, 0, 1.5 * R * (rows - 1) / 2.0 + 2.2)   # G9: 2,55 → 2,2


## Locul de odihnă al avatarului: lângă capătul stâng al băncii.
func avatar_home() -> Vector3:
	return bench_pos(0) + Vector3(-2.5, 0, 0.5)   # C2: mai la stânga și mai în față, ca însoțitorul (până la 2 unități lung) să nu se ascundă după unitatea din primul loc


## Zona pe care poate merge însoțitorul (C3, A3): toată platforma, cu tabla, fără decorul de pe margini și cu pietrele de
## colț ocolite. Înălțimea urmează podiumul (`ground_at_feet`).
func walk_area():
	return WalkArea.standard()   # aceeași zonă ca pe server (`Room.companion_move`)


func avatar_area() -> Rect2:
	return walk_area().outer


## Înălțimea terenului de sub un însoțitor (A3).
func ground_at_feet(p: Vector3) -> float:
	return WalkArea.height(Vector2(p.x, p.z))


func slot_pos(zone: String, slot: int) -> Vector3:
	return tile_pos(Logic.home_tile(slot)) if zone == "board" else bench_pos(slot)


func _mat(color: Color, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_world() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color8(0x0b, 0x0f, 0x15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.6, 0.78)
	env.ambient_light_energy = 0.5
	# Filmic a deschis culorile în probă; ACES cu expunere sub 1 păstrează saturația modelelor.
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.92
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_hdr_threshold = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.93, 0.84)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45.0
	add_child(sun)
	sun_light = sun
	sun.look_at_from_position(Vector3(-7, 16, 10), Vector3.ZERO)
	var rim := DirectionalLight3D.new()   # contralumină rece, fără umbre: desparte siluetele de tablă
	rim.light_energy = 0.45
	rim.light_color = Color(0.6, 0.74, 1.0)
	add_child(rim)
	rim.look_at_from_position(Vector3(5, 7, -14), Vector3.ZERO)
	rim_light = rim
	camera = Camera3D.new()
	camera.fov = CAM_FOV
	cam_attr = CameraAttributesPractical.new()
	cam_attr.dof_blur_far_enabled = false   # pornită de _apply_look la Medium/High
	camera.attributes = cam_attr
	add_child(camera)
	_fit_camera()
	get_viewport().size_changed.connect(_fit_camera)

	arena = (load("res://arena/arena.tscn") as PackedScene).instantiate()   # arena plutitoare (A1): platforma, insulele, norii, cerul
	if args.has("arena"):
		arena.forced = clampi(int(args.arena), 0, 1)   # --arena=0|1: zi / amurg (probe)
	add_child(arena)
	arena.setup(env, sun_light, rim_light, bench_pos(4), BENCH_STEP * Logic.rules.benchSize + 0.5, quality_level)
	vfx = Vfx.new()   # bazin de GPUParticles3D, încălzit aici ca prima luptă să nu compileze nimic
	vfx.setup(quality_level)
	add_child(vfx)
	vfx.intensity = fx_level
	vfx.prewarm(Vector3(0, -0.6, 0))
	# Pasul G9: fără soclul închis. Tabla stă pe un podium de pământ care face parte din insulă, iar hexagoanele
	# sunt dale de piatră cu grosime și margine teșită, cu iarbă și pământ între ele.
	arena.build_dais(Vector2(W * cols * 0.5 + 0.75, 1.5 * R * rows * 0.5 + 0.7))
	var mid := BoxMesh.new()      # linia de mijloc dintre jumătăți
	mid.size = Vector3(W * cols + 1.2, 0.02, 0.06)
	var mid_mat := _mat(Color(0.95, 0.92, 0.82, 0.5), true)
	_mesh(mid, mid_mat, Vector3(0, 0.005, 0))

	var hex := _tile_mesh(R * TILE_TOP, R * TILE_SIDE, TILE_BEVEL, TILE_DEPTH)
	for tile in cols * rows:
		var base := TILE_HOME if tile >= Logic.side_size else TILE_AWAY
		if (tile / cols + tile % cols) % 2 == 0:
			base = base.lightened(0.07)
		var m := Toon.hex_material(base, R * TILE_TOP, tile < Logic.side_size, quality_level == 0)
		Toon.param(m, "side_dark", 1.0)
		var mi := _mesh(hex, m, tile_pos(tile))
		tiles.append({"mat": m, "base": base, "mesh": mi})
	var pad := CylinderMesh.new()
	pad.top_radius = 0.72
	pad.bottom_radius = 0.76
	pad.height = 0.12
	pad.radial_segments = 32
	for slot in Logic.rules.benchSize:
		var m := Toon.hex_material(PAD, 0.74, false, quality_level == 0, true)
		_mesh(pad, m, bench_pos(slot) + Vector3(0, -0.06, 0))
		pads.append({"mat": m, "base": PAD})
	avatar = AvatarView.new()
	add_child(avatar)
	avatar.setup(int(settings.avatar))
	avatar.ground = ground_at_feet
	avatar.place(avatar_home())
	avatar.can_step = _can_step
	avatar.shot.connect(func(from: Vector3, to: Vector3): _projectile(from, to, AWAY); sfx.play("hit", -8.0))


## Dală hexagonală (pasul G9): fața de sus la y = 0 (raza `r_top`, un vârf pe +Z, ca hexagonul din G3),
## o teșitură până la `r_side`, apoi pereții până la `-depth`. Fețe plate (normale pe triunghi).
func _tile_mesh(r_top: float, r_side: float, bevel: float, depth: float) -> ArrayMesh:
	var ring := func(r: float, y: float) -> Array:
		var out := []
		for i in 6:
			var a := PI / 2.0 + TAU * i / 6.0
			out.append(Vector3(cos(a) * r, y, sin(a) * r))
		return out
	var top: Array = ring.call(r_top, 0.0)
	var mid: Array = ring.call(r_side, -bevel)
	var low: Array = ring.call(r_side, -depth)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in 6:
		var j := (i + 1) % 6
		for v in [Vector3.ZERO, top[i], top[j]]:
			st.add_vertex(v)
		for band in [[top, mid], [mid, low]]:
			var a: Array = band[0]
			var b: Array = band[1]
			for v in [a[i], b[j], a[j], a[i], b[i], b[j]]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## Zona de ecran liberă de panouri (coordonate de interfață), în care trebuie să încapă tabla și banca.
func safe_rect() -> Rect2:
	var vp := get_viewport().get_visible_rect().size
	if market_view != null and market_view.active:
		return market_view.safe_rect(vp)   # Târgul: cercul încape sub panoul cu ordinea, fără magazinul de jos
	return Rect2(Vector2(184, 56), vp - Vector2(184 + 184, 56 + 128))   # L3: între C/D și E, sub A, deasupra lui F (fișa, zona G)


## Punctele care trebuie să se vadă: colțurile tablei, capetele băncii și capul unei unități pe rândul din spate.
func _frame_points() -> Array:
	if market_view != null and market_view.active:
		return market_view.frame_points()
	var pts: Array = []
	for tile in [0, cols - 1, cols * (rows - 1), cols * rows - 1]:
		var c := tile_pos(tile)
		for dx in [-W * 0.55, W * 0.55]:
			pts.append(c + Vector3(dx, 0, -R if tile < cols else R))
	for tile in [0, cols - 1]:
		pts.append(tile_pos(tile) + Vector3(0, 1.3 * UNIT_SCALE, 0))   # G9: 1,9 → 1,3 (barele din spate pot atinge panoul de sus)
	for slot in [0, Logic.rules.benchSize - 1]:
		pts.append(bench_pos(slot) + Vector3(-0.8 if slot == 0 else 0.8, 0, 0.9))
	pts.append(avatar_home() + Vector3(-0.8, 0, 0.9))   # avatarul stă lângă capătul stâng al băncii
	return pts


## Camera se apropie cât încap toate punctele în zona liberă, apoi se centrează pe ea (la orice rezoluție sau raport).
func _fit_camera() -> void:
	if camera == null:
		return
	var safe := safe_rect()
	camera.fov = CAM_FOV   # apropierea din luptă se reia din _update_camera
	cam_shake = Vector2.ZERO
	var dir := Vector3(0, sin(deg_to_rad(CAM_PITCH)), cos(deg_to_rad(CAM_PITCH)))
	var pts := _frame_points()
	var dist := 70.0
	while dist > 12.0:
		var d2 := dist - 0.25
		camera.h_offset = 0
		camera.v_offset = 0
		camera.look_at_from_position(dir * d2, Vector3.ZERO)
		var box := _project_box(pts)
		if box.size.x > safe.size.x or box.size.y > safe.size.y:
			break
		dist = d2
	camera.look_at_from_position(dir * dist, Vector3.ZERO)
	for i in 3:
		var box := _project_box(pts)
		var ppu := get_viewport().get_visible_rect().size.y / (2.0 * dist * tan(deg_to_rad(camera.fov) / 2.0))
		camera.h_offset += (box.get_center().x - safe.get_center().x) / ppu
		camera.v_offset += (safe.get_center().y - box.get_center().y) / ppu
	cam_dist = dist
	cam_base = Vector2(camera.h_offset, camera.v_offset)
	_apply_view()


## A2: camera pe ținta `cam_t`, la `cam_f` × distanța implicită (o omotetie a cadrului implicit, deci zoomul spre cursor
## e exact pentru factori ≤ 1). Peste 1, unghiul coboară spre 48°. Tremurul (`cam_shake`) se adaugă peste centrare.
func _apply_view() -> void:
	var pitch := CAM_PITCH
	if cam_f > 1.0:
		pitch = lerpf(CAM_PITCH, CAM_FAR_PITCH, clampf((cam_f - 1.0) / (CAM_FAR - 1.0), 0.0, 1.0))
	var dir := Vector3(0, sin(deg_to_rad(pitch)), cos(deg_to_rad(pitch)))
	camera.look_at_from_position(cam_t + dir * cam_dist * cam_f, cam_t)
	camera.h_offset = cam_base.x * cam_f + cam_shake.x
	camera.v_offset = cam_base.y * cam_f + cam_shake.y
	_update_dof()


## Zoomul e la cadrul implicit (și nu e în mers spre altul): doar aici se aplică apropierea G9 și tremurul.
func cam_at_default() -> bool:
	return cam_f_goal == 1.0 and absf(cam_f - 1.0) < 0.005


func _cam_limits() -> Vector2:
	return CAM_MARKET if market_view != null and market_view.active else Vector2(CAM_NEAR, CAM_FAR)


## Ținta rămâne în dreptunghiul platformei, strâns liniar spre centru până la factorul 1 (unde panoramarea e blocată).
func _clamp_pan(t: Vector3, f: float) -> Vector3:
	var s := clampf((1.0 - f) / (1.0 - _cam_limits().x), 0.0, 1.0)
	return Vector3(clampf(t.x, CAM_PAN.position.x * s, CAM_PAN.end.x * s), 0.0, clampf(t.z, CAM_PAN.position.y * s, CAM_PAN.end.y * s))


## Un pas de rotiță spre punctul de sub cursor (planul y = 0). Trecerea prin 1,0 se oprește pe cadrul implicit.
func cam_zoom_step(screen: Vector2, zoom_in: bool) -> void:
	if camera == null or not market_view._cam.is_empty():
		return
	var lim := _cam_limits()
	var f1 := clampf(cam_f_goal * (CAM_STEP if zoom_in else 1.0 / CAM_STEP), lim.x, lim.y)
	if (cam_f_goal - 1.0) * (f1 - 1.0) < 0.0 or absf(f1 - 1.0) < 0.02:
		f1 = 1.0
	if is_equal_approx(f1, cam_f_goal):
		return
	var g = _ground_at(screen)
	if g != null and cam_f <= 1.0:
		var g0: Vector3 = (g - cam_t) / cam_f   # punctul de sub cursor în cadrul implicit
		cam_t_goal = cam_t_goal + (cam_f_goal - f1) * g0
	cam_f_goal = f1
	cam_t_goal = _clamp_pan(cam_t_goal, f1)
	cam_tau = 0.05


## Resetarea (Home, dublu clic mijloc): înapoi la cadrul implicit în ~0,3 s; urmărirea se reia.
func cam_reset(instant := false) -> void:
	cam_f_goal = 1.0
	cam_t_goal = Vector3.ZERO
	cam_tau = 0.1
	cam_follow_hold = false
	cam_pan = null
	if instant:
		cam_set(1.0, Vector3.ZERO)


func cam_set(f: float, t: Vector3) -> void:
	cam_f = f
	cam_f_goal = f
	cam_t = _clamp_pan(t, f)
	cam_t_goal = cam_t
	if camera != null:
		_apply_view()


## Târgul pornește de la cadrul lui, cu zoomul resetat; la ieșire revine zoomul ales pe tablă.
func cam_push() -> void:
	cam_saved = {"f": cam_f_goal, "t": cam_t_goal}
	cam_pan = null
	cam_set(1.0, Vector3.ZERO)


func cam_pop() -> void:
	var s = cam_saved
	cam_saved = null
	cam_pan = null
	if s == null:
		cam_set(1.0, Vector3.ZERO)
	else:
		cam_f = s.f
		cam_f_goal = s.f
		cam_t = s.t
		cam_t_goal = s.t


## Panoramarea: punctul de pe planul y = 0 apucat cu clicul mijloc rămâne sub cursor.
func _cam_drag(screen: Vector2) -> void:
	var a = _ground_at(cam_pan)
	var b = _ground_at(screen)
	cam_pan = screen
	if a == null or b == null:
		return
	cam_follow_hold = true
	cam_t_goal = _clamp_pan(cam_t_goal + (a - b), cam_f_goal)
	cam_t = _clamp_pan(cam_t + (a - b), cam_f)
	_apply_view()


## Cursorul e deasupra unui panou (magazin, rezumat, inventar, lista de jucători): acolo rotița și clicul mijloc nu mișcă camera.
func _over_panel(_screen: Vector2) -> bool:
	return get_viewport().gui_get_hovered_control() != null


## Adâncimea de câmp (G9, Medium/High): clară până după rândul din spate al tablei, apoi fundalul se estompează
## (efectul de diorama). La Low rămâne oprită.
func _update_dof() -> void:
	if cam_attr == null:
		return
	cam_attr.dof_blur_far_enabled = quality_level >= 1
	var far_edge := Vector3(cam_t.x, 0, -1.5 * R * rows * 0.5 - 1.0)
	var far := camera.global_position.distance_to(far_edge) + 2.5
	if absf(cam_attr.dof_blur_far_distance - far) > 0.01:
		cam_attr.dof_blur_far_distance = far
	cam_attr.dof_blur_far_transition = 6.0
	cam_attr.dof_blur_amount = 0.1 if quality_level == 1 else 0.12


func _project_box(pts: Array) -> Rect2:
	var box := Rect2(camera.unproject_position(pts[0]), Vector2.ZERO)
	for p in pts:
		box = box.expand(camera.unproject_position(p))
	return box


## Scenele modelelor rămân încărcate după prima folosire, în catalog (pasul 11: prima luptă cu forme noi nu mai încarcă fișiere).
var mesh_cache := {}


## Citește data/models.json și verifică toate formele din reguli; erorile se tipăresc și se arată pe ecran.
func _load_models() -> void:
	models = Models.load_file()
	var keys: Array = []
	for line in Logic.species:
		for f in Logic.species[line].forms:
			if not f in keys:
				keys.append(f)
	for key in Logic.monsters:   # A5: modelele monștrilor stau în monsters.json (`view`), în același format
		models.forms[key] = Logic.monsters[key].view
		keys.append(key)
	model_errors = models.validate(keys)
	for e in model_errors:
		push_error("models.json: " + e)
	portraits = PortraitCache.new()
	add_child(portraits)
	var lines := []
	for line in Logic.species:
		lines.append({"line": line, "key": Logic.species[line].forms[0]})
	for key in Logic.monsters:
		lines.append({"line": key, "key": key})
	portraits.finished.connect(_refresh_ui)
	portraits.render_all(models, lines, HOME)


## Plasele procedurale (inel, bulă, scântei, proiectil, rază) se generează o singură dată și se refolosesc;
## mărimea vine din nod, culoarea din material (pasul 11).
func _shared_mesh(name: String) -> Mesh:
	if mesh_cache.has(name):
		return mesh_cache[name]
	var m: PrimitiveMesh
	match name:
		"ring":
			m = TorusMesh.new()
			m.inner_radius = 0.66
			m.outer_radius = 0.82
			m.rings = 48
		"bubble":
			m = SphereMesh.new()
			m.radius = 1.0
			m.height = 2.0
		"spark":
			m = SphereMesh.new()
			m.radius = 0.5
			m.height = 1.0
			m.radial_segments = 12
			m.rings = 6
		"projectile":
			m = SphereMesh.new()
			m.radius = 0.2
			m.height = 0.4
		"blob":
			m = PlaneMesh.new()
			m.size = Vector2(1.5, 1.5)
		"beam":
			m = CylinderMesh.new()
			m.top_radius = 0.9
			m.bottom_radius = 0.9
			m.height = 6.0
			m.cap_top = false
			m.cap_bottom = false
	mesh_cache[name] = m
	return m


func _attach_model(v: Dictionary, key: String) -> void:
	for c in v.holder.get_children():
		c.queue_free()
	var built: Dictionary = models.build(key)
	var model: Node3D = built.node
	model.scale = Vector3.ONE * UNIT_SCALE
	v.holder.add_child(model)
	v.toon = Toon.apply_unit(model, HOME if v.side == "home" else AWAY, quality_level == 0)
	v.outline = ""
	v.meshes = model.find_children("*", "MeshInstance3D", true, false)
	v.flash_on = false   # suprapunerea se atașează doar cât e vizibilă (altfel dublează apelurile de desen)
	v.key = key
	v.height = built.height * UNIT_SCALE
	# Clipurile modelului, dacă are: player, clips {eveniment: clip}, one = clipul unic în curs, base = clipul de fundal.
	v.anim = {"player": built.player, "clips": built.clips, "one": "", "base": ""} if built.player != null else null
	_drive_clips(v, Time.get_ticks_msec())


func _spawn_view(key: String, side: String, pos: Vector3) -> Dictionary:
	var root := Node3D.new()
	var body := Node3D.new()
	var holder := Node3D.new()
	root.add_child(body)
	body.add_child(holder)
	var flash := StandardMaterial3D.new()   # suprapunere colorată pentru lovituri și evoluție
	flash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash.albedo_color = Color(1, 1, 1, 0)
	var ring_mat := _mat(HOME if side == "home" else AWAY, true)
	var ring := _mesh(_shared_mesh("ring"), ring_mat, Vector3(0, 0.03, 0), root)
	ring.scale = Vector3(1, 0.12, 1)
	var blob := _mesh(_shared_mesh("blob"), _blob_material(), Vector3(0, 0.012, 0), root)   # umbra de contact (G9)
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bubble_mesh := _shared_mesh("bubble")
	var bubble_mat := _mat(Color(0.55, 0.8, 1.0, 0.0), true)
	bubble_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bubble := _mesh(bubble_mesh, bubble_mat, Vector3.ZERO, body)
	bubble.visible = false
	add_child(root)
	root.position = pos
	root.rotation.y = PI if side == "home" else 0.0   # modelele privesc spre +Z
	var v := {"root": root, "body": body, "holder": holder, "ring": ring, "ring_mat": ring_mat, "flash": flash, "blob": blob,
		"bubble": bubble, "bubble_mat": bubble_mat, "side": side, "tweens": [], "dead": false, "home_pos": pos,
		"hp": 1, "maxHp": 1, "shield": 0, "mana": 0, "rank": 0, "item": null, "items": [], "zone": "", "slot": -1,
		"key": "", "height": 1.5, "flash_color": Color.WHITE, "swap_to": "", "anim": null}
	_attach_model(v, key)
	bubble.position.y = v.height * 0.5
	bubble.scale = Vector3.ONE * maxf(0.9, v.height * 0.62)
	blob.scale = Vector3.ONE * clampf(v.height * 0.55, 1.0, 1.5)
	return v


## Materialul comun al umbrelor-pată: un disc negru cu margine moale. La Low ține locul SSAO-ului (mai închis);
## la Medium/High doar întărește contactul cu dala.
func _blob_material() -> StandardMaterial3D:
	if blob_mat == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		g.colors = PackedColorArray([Color(0, 0, 0, 1), Color(0, 0, 0, 0.7), Color(0, 0, 0, 0)])
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		tex.width = 64
		tex.height = 64
		blob_mat = StandardMaterial3D.new()
		blob_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		blob_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		blob_mat.albedo_texture = tex
		blob_mat.albedo_color = Color(0, 0, 0, 0.5)
		blob_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return blob_mat


## Conturul unității (next_pass pe fiecare suprafață): "" = fără, "hov" = hover, "sel" = selecție.
func _set_outline(v: Dictionary, want: String) -> void:
	if v.get("outline", "") == want:
		return
	v.outline = want
	if not outline_mats.has(want) and want != "":
		outline_mats[want] = Toon.outline_material(GOLD if want == "sel" else Color(0.85, 0.93, 1.0), quality_level == 0, 3.0 if want == "sel" else 2.0)
	var mat = outline_mats.get(want)
	for m in v.get("toon", []):
		m.next_pass = mat


func add_tween(v: Dictionary, tw: Dictionary, delay := 0.0) -> void:
	tw.t0 = Time.get_ticks_msec() + delay
	if playback != null and tw.has("dur"):
		tw.dur = tw.dur / speed
	v.tweens.append(tw)


func _ease(k: float) -> float:
	return 2 * k * k if k < 0.5 else 1 - pow(-2 * k + 2, 2) / 2


func _animate(v: Dictionary, now: float) -> void:
	var body: Node3D = v.body
	body.position = Vector3.ZERO
	body.rotation = Vector3.ZERO
	body.visible = true
	var grow := 1.0
	var flash := 0.0
	var keep := []
	var ring_override = null
	var ring_scale := 1.0
	for tw in v.tweens:
		var k := clampf((now - tw.t0) / tw.dur, 0.0, 1.0)
		match tw.kind:
			"move":
				v.root.position = tw.from.lerp(tw.to, _ease(k))
				if not tw.get("clip", false):
					body.position.y += tw.get("hop", 0.6) * sin(PI * k)
			"drop":
				if now < tw.t0:
					body.visible = false
				body.position.y += 5.0 * pow(1.0 - k, 2)
				if k >= 1.0 and not tw.get("landed", false):
					tw.landed = true
			"lunge":
				if not tw.get("clip", false):   # cu clip de atac, mișcarea vine din model
					body.position.z += 0.6 * sin(PI * k)
					body.rotation.x += 0.28 * sin(PI * k)
			"flinch":
				if not tw.get("clip", false):
					body.position.z -= 0.2 * sin(PI * k)
					body.rotation.z += 0.2 * sin(3 * PI * k) * (1 - k)
				flash = maxf(flash, (1 - k) * 0.7)
			"death":
				if not tw.get("clip", false):
					body.rotation.x = -PI / 2 * _ease(minf(1.0, k * 1.6))
					body.position.y -= 0.6 * maxf(0.0, k - 0.6) / 0.4
				v.ring_mat.albedo_color.a = 1 - k
				v.blob.transparency = k
			"pulse":
				ring_scale = maxf(ring_scale, 1 + 0.55 * sin(PI * k))
				if k < 1:
					ring_override = tw.color
			"evolve":
				# Strălucire albă, micșorare, schimbarea modelului la jumătate (pe loc, cu explozie de scântei și
				# eticheta noii forme), apoi creștere cu depășire. Într-un lanț, pașii rulează unul după altul.
				if now < tw.t0:
					keep.append(tw)
					continue
				flash = maxf(flash, sin(PI * minf(1.0, k * 1.4)))
				if k < 0.45:
					grow = 1.0 + 0.25 * sin(PI * k / 0.45) - 0.6 * maxf(0.0, (k - 0.3) / 0.15)
				else:
					if not tw.get("swapped", false):
						tw.swapped = true
						_attach_model(v, tw.swap)
						_play_clip(v, "evolve")
						if tw.swap == v.swap_to:
							v.swap_to = ""
						_burst(v.root.position + Vector3(0, v.height * 0.5, 0), Color(1.0, 0.92, 0.55))
						_float_on(v, "%s %s" % ["★".repeat(tw.stars), tr(Logic.form_name(tw.swap))], GOLD, 22, 1500.0, v.height * 0.95)
					var g := (k - 0.45) / 0.55
					grow = 0.4 + 0.6 * g + 0.3 * sin(PI * g)
				body.position.y += 0.35 * sin(PI * k)
				body.rotation.y += TAU * _ease(k)
			"merge":
				v.root.position = tw.from.lerp(tw.to, _ease(k))
				body.position.y += 1.2 * sin(PI * k)
				grow = 1.0 - k
				flash = maxf(flash, k)
			"fade":
				grow = 1.0 - _ease(k)
		if k < 1 or tw.kind == "death":
			keep.append(tw)
		elif tw.get("free", false):
			v.gone = true
	v.tweens = keep
	v.holder.scale = Vector3.ONE * maxf(0.001, grow)
	v.blob.position.y = 0.012 - v.root.position.y   # pata rămâne pe dală și când unitatea e ridicată la tragere
	var flash_alpha := flash * 0.85 * lerpf(0.35, 1.0, fx_level)
	v.flash.albedo_color = Color(v.flash_color, flash_alpha)
	if (flash_alpha > 0.0) != v.get("flash_on", false):
		v.flash_on = flash_alpha > 0.0
		for mi in v.get("meshes", []):
			if is_instance_valid(mi):
				mi.material_overlay = v.flash if v.flash_on else null
	# Inelul: echipă, hover, selecție, țintă pentru obiect; pulsurile de luptă au prioritate.
	var base: Color = HOME if v.side == "home" else AWAY
	if is_same(v, selected):
		base = GOLD
		ring_scale = maxf(ring_scale, 1.08 + 0.04 * sin(now / 140.0))
	elif is_same(v, hover) and not v.dead:
		base = base.lightened(0.45)
		ring_scale = maxf(ring_scale, 1.12)
	elif item_pick >= 0 and v.side == "home" and fighters.is_empty():
		base = base.lerp(GOLD, 0.5 + 0.5 * sin(now / 160.0))
	if ring_override != null:
		base = ring_override
	if not v.dead:
		v.ring_mat.albedo_color = base
	_set_outline(v, "" if v.dead else ("sel" if is_same(v, selected) else ("hov" if is_same(v, hover) else "")))
	v.ring.scale = Vector3(ring_scale, 0.12, ring_scale)
	var shield_k := clampf(float(v.shield) / maxf(1.0, float(v.maxHp)) * 3.0, 0.0, 1.0)
	v.bubble.visible = v.shield > 0 and not v.dead
	v.bubble_mat.albedo_color.a = 0.12 + 0.18 * shield_k + 0.05 * sin(now / 120.0)
	_drive_clips(v, now)


# ───────────────────────── clipuri din model (pasul 08a) ─────────────────────────
# Un eveniment din jurnal cu clip în `animations` pornește clipul și renunță la mișcarea prin transformări de mai sus
# (flagul `clip` al animației de transformare); fără clip, rămâne mișcarea de acum. Amestecul e permis.

## Viteza clipurilor: aceeași cu a ceasului luptei (1×/2×/4×); în pregătire, 1×.
func _clip_speed() -> float:
	return speed if playback != null else 1.0


## Clipul pentru un eveniment: `cast` cade pe `attack` dacă modelul n-are clip de lansare. "" = fără clip.
func clip_for(v: Dictionary, event: String) -> String:
	if v.anim == null:
		return ""
	var clips: Dictionary = v.anim.clips
	if clips.has(event):
		return clips[event]
	return clips.get("attack", "") if event == "cast" else ""


## Pornește clipul unic al unui eveniment (atac, lansare, lovitură, moarte, evoluție). Întoarce true dacă există clip.
func _play_clip(v: Dictionary, event: String) -> bool:
	var name := clip_for(v, event)
	if name.is_empty():
		return false
	var a: Dictionary = v.anim
	if a.one != "" and a.one == a.clips.get("death", ""):   # un model mort nu se mai mișcă
		return true
	a.one = name
	a.base = ""
	var player: AnimationPlayer = a.player
	player.play(name, 0.08, _clip_speed())
	return true


## Clipul de fundal (idle sau move) când nu rulează un clip unic; sincronizează viteza clipurilor cu cea a redării.
func _drive_clips(v: Dictionary, now: float) -> void:
	var a = v.anim
	if a == null:
		return
	var player: AnimationPlayer = a.player
	if is_instance_valid(player) == false:
		return
	player.speed_scale = _clip_speed()
	if a.one != "":
		if player.is_playing() or a.one == a.clips.get("death", ""):
			return
		a.one = ""
	var want := "idle"
	for tw in v.tweens:
		if tw.kind == "move" and now >= tw.t0 and now < tw.t0 + tw.dur:
			want = "move"
	var name: String = a.clips.get(want, a.clips.get("idle", ""))
	if name.is_empty():
		if a.base != "":
			player.stop()
			a.base = ""
	elif a.base != name:
		a.base = name
		player.play(name, 0.12, _clip_speed())


## Lupta sărită sau terminată: clipurile se așază în starea finală (mort = ultimul cadru din moarte).
func _settle_clips(v: Dictionary) -> void:
	var a = v.anim
	if a == null:
		return
	var player: AnimationPlayer = a.player
	a.one = ""
	a.base = ""
	var death := clip_for(v, "death")
	if v.dead and death != "":
		player.play(death, 0.0, 1.0)
		player.seek(player.get_animation(death).length, true)
		a.one = death
	else:
		_drive_clips(v, Time.get_ticks_msec())


func _face(v: Dictionary, target: Vector3) -> void:
	var d: Vector3 = target - v.root.position
	v.root.rotation.y = atan2(d.x, d.z)


## Scânteie la un punct: culoarea (elementul atacatorului) dă tonul, `size` alege varianta mare sau mică.
func _spark(pos: Vector3, color: Color, size := 0.45, _dur := 220.0) -> void:
	if fx_mute:
		return
	vfx.play("hit_big" if size >= 0.6 else "spark", pos, color)


func _projectile(from: Vector3, to: Vector3, color: Color) -> void:
	if not fx_mute:
		vfx.bolt(from, to, color)


func _beam(pos: Vector3, color: Color) -> void:
	if not fx_mute:
		vfx.play("pillar", pos, color)


func _update_effects(_now: float) -> void:
	pass


## Mișcarea camerei în luptă (G9): o apropiere ușoară (FOV mai strâns) cât durează lupta și un tremur scurt la
## loviturile mari. Ambele se opresc din Setări („Mișcarea camerei”) și nu rulează în Târg.
func _update_camera(delta: float, now: float) -> void:
	if camera == null or market_view == null or not market_view._cam.is_empty():
		return
	var moved := false
	if _following():
		var at := Vector3(avatar.position.x, 0.0, avatar.position.z)
		cam_t_goal = _clamp_pan(cam_t_goal.lerp(at, 1.0 - exp(-delta / 0.4)), cam_f_goal)
	if not is_equal_approx(cam_f, cam_f_goal) or not cam_t.is_equal_approx(cam_t_goal):
		var k := 1.0 - exp(-delta / cam_tau)
		cam_f = lerpf(cam_f, cam_f_goal, k)
		cam_t = cam_t.lerp(cam_t_goal, k)
		if absf(cam_f - cam_f_goal) < 0.002 and cam_t.distance_to(cam_t_goal) < 0.005:
			cam_f = cam_f_goal
			cam_t = cam_t_goal
		moved = true
	if market_view.active:
		if moved:
			_apply_view()
		return
	# G9: apropierea din luptă și tremurul, doar la zoomul implicit
	var motion: bool = settings.get("camera_motion", true) and cam_at_default()
	var want := 1.0 if (motion and not fighters.is_empty() and visited_id == 0) else 0.0
	cam_zoom = move_toward(cam_zoom, want, delta / 0.8)
	camera.fov = CAM_FOV - CAM_ZOOM * _ease(cam_zoom)
	var ks := (now - shake_t0) / 220.0
	var shake := Vector2.ZERO
	if motion and ks < 1.0:
		var a := shake_amp * (1.0 - ks) * (1.0 - ks)
		shake = Vector2(sin(now * 0.09) * a, cos(now * 0.113) * a * 0.7)
	if moved:
		cam_shake = shake
		_apply_view()
	else:   # fără zoom în mers, tremurul se adaugă peste poza de acum (scenariile își pot așeza camera singure)
		camera.h_offset += shake.x - cam_shake.x
		camera.v_offset += shake.y - cam_shake.y
		cam_shake = shake


## A2: camera merge după însoțitor doar apropiată (factor < 1), cu opțiunea pornită și fără panoramare manuală.
func _following() -> bool:
	return settings.get("camera_follow", false) and cam_f_goal < 1.0 and not cam_follow_hold and cam_pan == null \
		and avatar != null and not market_view.active


## Tremur la o lovitură mare: `power` 0…1 (fracțiunea din PV-ul țintei), limitat la câțiva centimetri de lume.
func _shake(power: float) -> void:
	if fx_mute or not settings.get("camera_motion", true) or not cam_at_default():
		return
	var now := float(Time.get_ticks_msec())
	var left := maxf(0.0, 1.0 - (now - shake_t0) / 220.0)
	shake_amp = maxf(shake_amp * left, 0.05 + 0.07 * clampf(power, 0.0, 1.0))
	shake_t0 = now


func _ctext() -> String:
	return String(settings.get("combat_text", "reduced"))


func _float(text: String, pos: Vector3, color: Color, size := 18, dur := 900.0, screen = null) -> void:
	floats.append({"text": text, "pos": pos, "color": color, "size": size, "t0": Time.get_ticks_msec(), "dur": dur,
		"screen": screen, "view": null, "lift": 0.0, "shift": 0.0})


## Daună obișnuită (G9): dacă aceeași unitate a primit o cifră albă în ultimele 350 ms, cifra crește în loc
## să apară una nouă, ca centrul luptei să nu se umple de numere.
func _float_damage(v: Dictionary, amount: int, color: Color, size: int) -> void:
	var now := Time.get_ticks_msec()
	for f in floats:
		if is_same(f.view, v) and f.has("dmg") and now - int(f.t0) < 350:
			f.dmg += amount
			f.text = str(f.dmg)
			f.size = mini(18, maxi(int(f.size), size) + 1)
			f.t0 = now - 120
			return
	_float_on(v, str(amount), color, size)
	floats[-1]["dmg"] = amount


## L4: cifra mică se adună pe țintă (în `acc_key`) și apare abia când suma trece pragul „redus” (8 % din PV-ul maxim).
## O unitate neatinsă 1,5 s își pierde suma adunată.
func _float_summed(v: Dictionary, acc_key: String, amount: int, color: Color, size: int, prefix := "") -> void:
	var now := Time.get_ticks_msec()
	var acc := int(v.get(acc_key, 0))
	if now - int(v.get(acc_key + "_t", 0)) > 1500:
		acc = 0
	acc += amount
	v[acc_key + "_t"] = now
	if float(acc) >= REDUCED_FLOOR * float(v.maxHp):
		v[acc_key] = 0
		_float_on(v, prefix + str(acc), color, size)
	else:
		v[acc_key] = acc


## L4: numele abilităților și obiectelor, doar la unitățile jucătorului, scurte, cel mult 2 deodată.
func _float_ability(v: Dictionary, text: String, color: Color) -> void:
	if v.side != "home":
		return
	var live := 0
	for f in floats:
		if f.get("ability", false):
			live += 1
	if live >= 2:
		return
	_float_on(v, text, color, 12, 700.0, v.height * 0.6)
	floats[-1]["ability"] = true


## Text legat de o unitate: urmărește pieptul ei; evitarea suprapunerilor se face la desenare.
func _float_on(v: Dictionary, text: String, color: Color, size := 16, dur := 650.0, lift := 0.0) -> void:
	floats.append({"text": text, "pos": Vector3.ZERO, "color": color, "size": size, "t0": Time.get_ticks_msec(), "dur": dur,
		"screen": null, "view": v, "lift": lift, "shift": 0.0})


# ───────────────────────── Pregătire: sincronizare cu starea ─────────────────────────

func _sync_units(anim := true, merge_into = null) -> void:
	var seen := {}
	for e in Logic.owned(state):
		var u: Dictionary = e.unit
		seen[u.id] = true
		var d := Logic.describe(u)
		var v = views.get(u.id)
		if v == null:
			v = _spawn_view(d.key, "home", slot_pos(e.zone, e.slot))
			views[u.id] = v
			if anim:
				add_tween(v, {"kind": "drop", "dur": 360.0})
		elif v.key != d.key and v.swap_to != d.key:
			_evolve(v, d.key)
		v.unit = u
		v.zone = e.zone
		v.slot = e.slot
		v.item = u.item
		v.items = Logic.unit_items(u)
		v.rank = u.rank
		v.hp = d.hp
		v.maxHp = d.hp
		v.shield = 0
		var target := slot_pos(e.zone, e.slot)
		if v.home_pos != target or v.root.position.distance_to(target) > 0.01:
			if anim:
				add_tween(v, {"kind": "move", "dur": 240.0, "from": v.root.position, "to": target, "hop": 0.35})
			else:
				v.root.position = target
			v.home_pos = target
	for id in views.keys():
		if not seen.has(id):
			var v: Dictionary = views[id]
			views.erase(id)
			if merge_into != null:
				add_tween(v, {"kind": "merge", "dur": 420.0, "from": v.root.position, "to": merge_into.root.position, "free": true})
			else:
				add_tween(v, {"kind": "fade", "dur": 260.0, "free": true})
			leaving.append(v)
			if is_same(v, selected):
				selected = null


## Evoluție: o animație pe pas (Coralici → Recifon; un lanț are doi pași, cu forma intermediară vizibilă).
func _evolve(v: Dictionary, key: String) -> void:
	var forms: Array = Logic.species[v.unit.line].forms
	var from_index: int = forms.find(v.key)
	var to_index: int = forms.find(key)
	var names: Array = ["%s %s" % [tr(Logic.form_name(v.key)), "★".repeat(from_index + 1)]]
	v.swap_to = key
	v.flash_color = Color(1, 1, 1)
	for step in range(from_index + 1, to_index + 1):
		add_tween(v, {"kind": "evolve", "dur": 1100.0, "swap": forms[step], "stars": step + 1}, 380.0 + 1100.0 * (step - from_index - 1))
		names.append("%s %s" % [tr(Logic.form_name(forms[step])), "★".repeat(step + 1)])
	_beam(v.home_pos, Color(1.0, 0.9, 0.55))
	add_tween(v, {"kind": "pulse", "dur": 900.0, "color": GOLD})
	sfx.play("evolve")
	if visited_id == 0 and v.get("side", "home") == "home":
		_react("jump")   # C4: unitatea mea a evoluat
	evolutions += 1
	_show_banner(tr("Evoluție: %s") % " → ".join(names), 2600)


## Cerc de scântei în jurul unui punct (momentul schimbării formei la evoluție).
func _burst(pos: Vector3, color: Color, _count := 12) -> void:
	if not fx_mute:
		vfx.play("evo_ring", pos - Vector3(0, 0.4, 0), color)
		vfx.play("hit_big", pos, Color(1, 1, 1))


# ───────────────────────── Acțiuni (doar apeluri în logica portată) ─────────────────────────

func act_buy(slot: int) -> void:
	if visited_id != 0 or not _shopping() or state.shop[slot] == null:
		return
	var line: String = state.shop[slot]
	var before := {}
	for e in Logic.owned(state):
		before[e.unit.id] = e.unit.rank
	var r: Dictionary = session.intent("buy", {"slot": slot})
	_report(r)
	if not r.ok:
		return
	sfx.play("buy")
	var anchor = null
	for e in Logic.owned(state):
		if before.has(e.unit.id) and e.unit.rank > before[e.unit.id]:
			anchor = views.get(e.unit.id)
	if anchor != null and not before.is_empty():
		# Unitatea nou cumpărată apare pe bancă doar ca să zboare în ancoră.
		var temp := _spawn_view(Logic.describe({"line": line, "rank": 0}).key, "home", bench_pos(_free_bench_hint()))
		add_tween(temp, {"kind": "merge", "dur": 420.0, "from": temp.root.position, "to": anchor.root.position, "free": true}, 60.0)
		leaving.append(temp)
	_sync_units(true, anchor)
	_refresh_ui()


func _free_bench_hint() -> int:
	var slot: int = state.bench.find(null)
	return slot if slot >= 0 else Logic.rules.benchSize - 1


func act_xp() -> void:
	if visited_id != 0:
		return
	var lvl: int = state.level
	var r: Dictionary = session.intent("buy_xp")
	_report(r)
	if r.ok:
		sfx.play("buy" if state.level == lvl else "level")
		if state.level > lvl:
			_show_banner(tr("Nivel %d · încă o unitate pe tablă") % state.level, 1800)
	_refresh_ui()


func act_reroll() -> void:
	if visited_id != 0:
		return
	var r: Dictionary = session.intent("reroll")
	_report(r, false)
	if r.ok:
		offer_slot = -1
		sfx.play("reroll")
	_refresh_ui()


func act_lock() -> void:
	if visited_id != 0:
		return
	_report(session.intent("toggle_lock"))
	sfx.play("ui")
	_refresh_ui()


func act_move(v: Dictionary, zone: String, slot: int) -> bool:
	var r: Dictionary = session.intent("move", {"id": v.unit.id, "zone": zone, "slot": slot})
	if not r.ok:
		_report(r)
		return false
	sfx.play("place")
	_sync_units(true)
	_refresh_ui()
	return true


func act_equip(v: Dictionary, index: int) -> void:
	var picked: String = state.bag[index] if index >= 0 and index < state.bag.size() else ""
	var preview: Dictionary = Logic.equip_preview(v.unit, picked) if Logic.v1_active and picked != "" else {}
	var r: Dictionary = session.intent("equip", {"id": v.unit.id, "index": index})
	_report(r)
	item_pick = -1
	if r.ok:
		sfx.play("item")
		# v1: obiectul rezultat din combinare (sau componenta pusă); clasic: obiectul unității
		var shown: String = (preview.combined if preview.combined != "" else picked) if Logic.v1_active else v.unit.item
		var item: Dictionary = Logic.item_def(shown)
		add_tween(v, {"kind": "pulse", "dur": 500.0, "color": Color.html(item.color)})
		_float(tr(item.label), v.root.position + Vector3(0, v.height + 0.9, 0), Color.html(item.color), 16, 1200.0)
	_sync_units(true)
	_refresh_ui()


func act_sell(v: Dictionary) -> void:
	var r: Dictionary = session.intent("sell", {"id": v.unit.id})
	_report(r)
	if r.ok:
		sfx.play("sell")
		selected = null
	_sync_units(true)
	_refresh_ui()


func act_fight(away = null) -> void:
	_warn_free_slots()
	var r: Dictionary = session.intent("begin_battle", {} if away == null else {"away": away})
	if not r.ok:
		_report(r)
		return
	_start_battle_view()


## Pornește redarea luptei din `state.battle`. Local o cere `act_fight`; online o pornește serverul (`pushed("battle")`).
func _start_battle_view() -> void:
	_leave_scout()
	selected = null
	item_pick = -1
	dragging = false
	press = null
	var i := 0
	pending_spawns.clear()
	var t0 := float(Time.get_ticks_msec())
	# Vederile de luptă se creează în cadrele următoare, câte trei pe cadru, nu toate în cadrul de pornire
	# (pasul 11: vârful de cadru la începutul luptei). Ale tale înlocuiesc vederea de pe tablă când apar;
	# adversarii cad oricum pe rând, la 120 ms unul de altul. Toate există înaintea primului eveniment.
	for a in state.battle.actors:
		if a.side == "away":
			pending_spawns.append({"actor": a, "order": i, "t0": t0})
			i += 1
		else:
			pending_spawns.push_front({"actor": a, "order": -1, "t0": t0})
	for v in views.values():
		if v.zone == "board" and not fighters.has(v.unit.id) and not pending_spawns.any(func(p): return p.actor.id == v.unit.id):
			v.root.visible = false
	avatar_hold = int(avatar.hp_target)
	first_hit = {}
	playback = {"delay": 1100.0 + 120.0 * i, "ms": 0.0, "next": 0, "after": -1.0}
	result_shown = false
	_arm_phase()
	sfx.play("start")
	_show_banner(tr("Luptă cu %s") % tr(state.opponent.name), 1200)
	_refresh_ui()


func _spawn_fighter(a: Dictionary, order := -1, t0 := 0.0) -> void:
	var v := _spawn_view(Logic.form_key(String(a.line), int(a.rank)), a.side, tile_pos(int(a.tile)))
	v.merge({"id": a.id, "hp": a.hp, "maxHp": a.maxHp, "shield": a.shield, "mana": a.mana, "rank": a.rank,
		"item": a.item, "items": a.get("items", [] if a.item == null else [a.item]), "line": a.line, "tile": int(a.tile), "types": Logic.describe({"line": a.line, "rank": a.rank}).types}, true)
	if order >= 0:
		add_tween(v, {"kind": "drop", "dur": 420.0}, maxf(0.0, 120.0 * order - (Time.get_ticks_msec() - t0)))
	elif views.has(a.id):
		views[a.id].root.visible = false
	fighters[a.id] = v
	if not fx_mute and (int(a.shield) > 0 or int(a.mana) > 0):   # shieldStart / manaStart: se văd din starea de început
		var at: Vector3 = v.root.position
		if int(a.shield) > 0:
			vfx.play("shield", at + Vector3(0, v.height * 0.5, 0), Color(0.6, 0.85, 1.0), 0.9)
		if int(a.mana) > 0:
			vfx.play("mana", at, Color(0.7, 0.5, 1.0))


## Creează vederile adversarilor amânate de act_fight: `limit` pe apel, sau toate (înaintea primului eveniment,
## la sărirea luptei).
func _flush_spawns(limit := -1) -> void:
	var n := 0
	while not pending_spawns.is_empty() and (limit < 0 or n < limit):
		var p: Dictionary = pending_spawns.pop_front()
		_spawn_fighter(p.actor, p.order, p.t0)
		n += 1


func act_continue() -> void:
	if state.phase == "complete":
		act_new_game()
		return
	var gold_before: int = state.gold
	var level_before: int = state.level
	var r: Dictionary = session.intent("advance")
	if not r.ok:
		_report(r)
		return
	_enter_next_round(gold_before, level_before)
	_report(r)


## Trecerea la runda următoare în interfață. Local o cere `act_continue`; online o dictează serverul (`pushed("round")`).
func _enter_next_round(gold_before: int, level_before: int) -> void:
	loot_orbs.open_all()   # A6: globurile rămase se deschid; regulile le-au cules în `advance`
	loot_orbs.clear()
	result_panel.visible = false
	avatar_hold = -1
	avatar.return_home()
	for v in fighters.values():
		v.root.queue_free()
	fighters.clear()
	pending_spawns.clear()
	links.clear()
	vfx.clear()
	floats = floats.filter(func(f): return f.view == null)
	playback = null
	for v in views.values():
		v.root.visible = true
	_sync_units(false)
	sfx.play("coin")
	gold_pop.text = "+%d" % (state.gold - gold_before)
	_gold_orbs(state.gold - gold_before)
	gold_pop_t0 = Time.get_ticks_msec()
	_arm_phase()
	_refresh_ui()
	_sync_market()
	if state.phase == "market":
		return   # bannerul Târgului îl pune `_sync_market`
	_sync_pact()
	if state.phase == "pact":
		return   # bannerul Pactelor îl pune `_sync_pact`
	if state.level > level_before:
		_show_banner(tr("Etapa %s · Nivel %d") % [_label(), state.level], 2000)
	else:
		_show_banner(_planning_banner() % _label(), 1800)


## Șterge vederile unităților și starea redării, înaintea unei partide noi sau a schimbării sesiunii.
func _clear_world() -> void:
	market_view.reset()
	rivals.reset()
	loot_orbs.clear()
	rival_emotes.clear()
	pact_view.reset()
	_leave_scout()
	avatar_hold = -1
	avatar.set_hp(int(state.players[0].hp), true)
	avatar.place(avatar.home)
	for v in views.values() + fighters.values() + leaving:
		v.root.queue_free()
	views.clear()
	fighters.clear()
	pending_spawns.clear()
	leaving.clear()
	links.clear()
	floats.clear()
	playback = null
	selected = null


## Partidă nouă: altă sămânță, aceleași reguli; vederile vechi dispar imediat.
func act_new_game() -> void:
	if session.is_online():
		detach_online(tr("Partida online s-a încheiat."))   # după o partidă online se revine la jocul local
		return
	_clear_world()
	session.intent("new_game", {"seed": int(state.seed) + 1})
	state = session.state_for(session.seat_id())
	result_panel.visible = false
	match_t0 = Time.get_ticks_msec()
	match_log.clear()
	if Logic.v1_active:
		session.open_start_if_due()
	_sync_units(false)
	_arm_phase()
	_refresh_ui()
	_show_banner(tr("Partidă nouă · Etapa %s") % _label(), 1800)
	_sync_market()
	_sync_pact()


func act_pick_reward(index: int) -> void:
	var r: Dictionary = session.intent("choose_reward", {"index": index})
	_report(r)
	if r.ok:
		_fill_rewards()
		btn_continue.disabled = false
		_refresh_phase_label(Time.get_ticks_msec())


func _fill_rewards() -> void:
	for c in reward_box.get_children():
		reward_box.remove_child(c)
		c.queue_free()
	reward_box.visible = state.choice != null
	if state.choice == null:
		return
	for i in state.choice.options.size():
		var it: Dictionary = Logic.item_def(state.choice.options[i])
		var b := _button("%s%d. %s %s\n%s" % ["✓ " if state.choice.picked == i else "", i + 1, it.glyph, tr(it.label), tr(it.description)], act_pick_reward.bind(i), 12)
		b.custom_minimum_size = Vector2(160, 70)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if state.choice.picked == i:
			b.add_theme_color_override("font_color", GOLD)
		reward_box.add_child(b)


func _phase_duration() -> float:
	if (args.has("scenario") and args.scenario != "scout") or auto_style != "" or state.phase not in ["planning", "result"]:
		return 0.0
	if fast:
		return 0.15
	var planning: bool = state.phase == "planning"
	var cfg: Dictionary = Logic.economy.get("match", {})
	var standard_seconds: float = cfg.get("planningSeconds" if planning else "resultSeconds", 0)
	var default_seconds := standard_seconds if settings.match_mode == "standard" else 0.0
	var cap := Logic.planning_cap(int(state.round)) if planning else -1   # A5: 20 s în etapa 1 (v1)
	if cap >= 0 and default_seconds > 0.0:
		default_seconds = minf(default_seconds, float(cap))
	return float(args.get("timer" if planning else "result-timer", str(default_seconds)))


## Pornește ceasul fazei (pregătire sau rezultat), dacă e cronometrată.
func _arm_phase() -> void:
	summary_time_left = 0.0
	var secs := _phase_duration()
	var now := Time.get_ticks_msec()
	session.arm(secs, now)
	auto_next = now + (150.0 if fast else 600.0)


## Bannerul pregătirii (șablon cu %s pentru etapă): runda neutră (clasic) sau runda cu monștri (v1, A5).
func _planning_banner() -> String:
	if not Logic.is_neutral(state.round):
		return tr("Etapa %s · Pregătire")
	return tr("Etapa %s · Pregătire · monștri") if Logic.monster_rounds() else tr("Etapa %s · Pregătire · rundă neutră")


func _reward_pending() -> bool:
	return state.choice != null and state.choice.picked < 0


## Fazele cronometrate și configurația de test (--autoplay): ce se întâmplă când expiră faza.
func _tick_phases(now: float) -> void:
	if args.has("scenario") and args.scenario not in ["scout", "online"]:
		return
	if state.phase == "market" or market_view.active:
		_tick_market(now)
		return
	if state.phase == "pact" or pact_view.active:
		_tick_pact(now)
		return
	if auto_style != "":
		if now < auto_next:
			return
		auto_next = now + (150.0 if fast else 600.0)
		if state.phase == "planning" and playback == null:
			session.intent("auto_plan", {"style": auto_style})
			_sync_units(false)
			act_fight()
			if fast:
				act_skip()
		elif state.phase == "result" and result_panel.visible:
			if _reward_pending():
				act_pick_reward(0)
			act_continue()
		elif state.phase == "complete" and result_panel.visible:
			_write_report()
			get_tree().quit(0)
		return
	if session.deadline <= 0.0:
		return
	if session.poll(now):
		if state.phase == "planning":
			act_fight()
		elif state.phase == "result" and result_panel.visible and not _reward_pending():
			act_continue()
		else:
			_refresh_phase_label(now)
	elif _seconds_left(now) != phase_seconds_left:
		_refresh_phase_label(now)


# ───────────────────────── Târgul (pasul T3) ─────────────────────────

## Potrivește interfața cu faza din stare (intră în Târg sau iese din el) și, local, pornește ceasul ferestrei.
func _sync_market(instant := false) -> void:
	var change: String = market_view.sync(instant)
	if change == "entered":
		_show_banner(tr("Etapa %s · Târgul") % _label(), 1800, GOLD)
		if not session.is_online():
			_market_arm()
	elif change == "left":
		_arm_phase()
		_show_banner(_planning_banner() % _label(), 1500)
	if change != "":
		_refresh_ui()


## Local: ceasul previzualizării sau al ferestrei curente. În Antrenament, fereastra ta nu expiră: așteaptă alegerea ta.
func _market_arm() -> void:
	var m = state.get("market")
	if m == null:
		return
	var ms := float(Logic.market_cfg.get("previewMs", 4000) if int(m.window) < 0 else Logic.market_cfg.get("windowMs", 4000))
	if fast:
		ms = 150.0
	var waiting: bool = settings.match_mode == "training" and not fast and int(m.window) >= 0 \
		and Logic.market_window_ids(state, int(m.window)).has(0) and not m.picks.has(0)
	session.arm(0.0 if waiting else ms / 1000.0, Time.get_ticks_msec())
	_refresh_phase_label(Time.get_ticks_msec())


func _tick_market(now: float) -> void:
	_sync_market()
	if state.phase != "market":
		return
	if session.is_online():
		session.poll(now)
		if _seconds_left(now) != phase_seconds_left:
			_refresh_phase_label(now)
		return
	if auto_style != "":
		_market_auto(now)
		return
	if session.deadline <= 0.0:
		return   # Antrenament: așteaptă alegerea ta
	if session.poll(now):
		_market_advance()
	elif _seconds_left(now) != phase_seconds_left:
		_refresh_phase_label(now)


## Expiră previzualizarea sau fereastra (local): alegerile automate, apoi fereastra următoare sau pregătirea.
func _market_advance() -> void:
	var done: bool = session.market_step()
	if done:
		_sync_market()
		_sync_pact()   # runda poate avea și Pacte, după Târg
	else:
		_market_arm()
		_refresh_ui()


## `--autoplay` cu profilul v1: jucătorul alege ca un bot, fără așteptare.
func _market_auto(now: float) -> void:
	if now < auto_next:
		return
	auto_next = now + (150.0 if fast else 600.0)
	var m: Dictionary = state.market
	if int(m.window) >= 0 and Logic.market_window_ids(state, int(m.window)).has(0) and not m.picks.has(0):
		session.intent("market_pick", {"index": Logic.bot_market_pick(state, m.offers, Logic.market_free(state))})
	_market_advance()


func act_market_pick(index: int) -> void:
	if state.phase != "market":
		return
	var r: Dictionary = session.intent("market_pick", {"index": index})
	_report(r)
	if r.ok:
		sfx.play("buy")
		_refresh_ui()
		if not session.is_online() and settings.match_mode == "training":
			_market_advance()   # în Antrenament fereastra se închide îndată ce ai ales


# ───────────────────────── Pactele (pasul T4) ─────────────────────────

## Potrivește interfața cu faza din stare (intră în Pacte sau iese din ele) și, local, pornește ceasul.
func _sync_pact(instant := false) -> void:
	var change: String = pact_view.sync(instant)
	if change == "entered":
		_show_banner(tr("Etapa %s · Pacte") % _label(), 1800, GOLD)
		if not session.is_online():
			_pact_arm()
		_refresh_phase_label(Time.get_ticks_msec())
	elif change == "left":
		_sync_units(false)   # „Prieten Nou” adaugă o unitate
		_arm_phase()
		_show_banner(tr("Etapa %s · Pregătire") % _label(), 1500)
	if change != "":
		_refresh_ui()


## Local: 20 s în modul standard, 0,15 s cu --fast, fără limită în Antrenament (așteaptă alegerea ta).
func _pact_arm() -> void:
	var secs: float = float(Logic.pact_cfg.get("ms", 20000)) / 1000.0
	if fast:
		secs = 0.15
	elif settings.match_mode == "training":
		secs = 0.0
	session.arm(secs, Time.get_ticks_msec())


func _tick_pact(now: float) -> void:
	_sync_pact()
	if state.phase != "pact":
		return
	if session.is_online():
		session.poll(now)
		if _seconds_left(now) != phase_seconds_left:
			_refresh_phase_label(now)
		return
	if auto_style != "":   # --autoplay: jucătorul alege ca un bot al stilului lui
		if now >= auto_next:
			auto_next = now + (150.0 if fast else 600.0)
			var o: Dictionary = pact_view.offer()
			if int(o.picked) < 0:
				session.intent("pact_pick", {"index": Logic.bot_pact_pick(o.options, auto_style)})
			_pact_close()
		return
	if session.deadline <= 0.0:
		return   # Antrenament: așteaptă alegerea ta
	if session.poll(now):
		_pact_close()
	elif _seconds_left(now) != phase_seconds_left:
		_refresh_phase_label(now)


## Local: alegerea ta (sau expirarea ceasului) închide Pactele; boții aleg după stil, apoi începe pregătirea.
func _pact_close() -> void:
	session.pact_step()
	_sync_pact()


func act_pact_pick(index: int) -> void:
	if state.phase != "pact":
		return
	var r: Dictionary = session.intent("pact_pick", {"index": index})
	_report(r, false)
	if not r.ok:
		return
	sfx.play("buy")
	if session.is_online():
		pact_view.refresh()   # vederea proprie se reînnoiește la `snapshot`
		return
	var picked: Dictionary = state.pacts.back()
	_pact_close()
	_show_banner(tr("Pact ales: %s") % PactView.pact_name(picked, tr), 2200, GOLD)


## `index` = opțiunea de schimbat (reroll pe opțiune, T7); −1 = toată oferta (profilul fără `rerollMode: "each"`).
func act_pact_reroll(index := -1) -> void:
	if state.phase != "pact":
		return
	var r: Dictionary = session.intent("pact_reroll", {"index": index} if index >= 0 else {})
	_report(r, false)
	if r.ok:
		sfx.play("reroll")
		pact_view.refresh()


func _write_report() -> void:
	var standings: Array = []
	for p in Logic.ranking(state):
		standings.append({"place": state.standings[p.id].place, "name": p.name,
			"style": state.seats[p.id].style if state.seats.has(p.id) else "jucător", "out": Logic.contest_round(state.standings[p.id].round).label})
	var report := {"seed": state.seed, "style": auto_style, "wallMs": Time.get_ticks_msec() - match_t0,
		"playerRounds": match_log.size(), "totalRounds": state.history.size(), "placement": state.result.placement,
		"standings": standings, "rounds": match_log}
	print("MATCH_REPORT " + JSON.stringify({"seed": report.seed, "wallMs": report.wallMs, "playerRounds": report.playerRounds,
		"totalRounds": report.totalRounds, "placement": report.placement}))
	if args.has("report"):
		var f := FileAccess.open(String(args.report), FileAccess.WRITE)
		f.store_string(JSON.stringify(report, " "))


func _report(r: Dictionary, show_ok := true) -> void:
	if r.message == "":
		return
	if not r.ok:
		sfx.play("error")
	if show_ok or not r.ok:
		notify(Loc.msg(r.message), TEXT if r.ok else BAD)


## L3, zona B: o notificare scurtă sub bara de sus. Stă 2,5 s și dispare în 0,3 s; una nouă împinge rândul vechi în sus;
## același text repetat cât încă se vede doar își prelungește timpul.
func notify(text: String, color := TEXT) -> void:
	var now := Time.get_ticks_msec()
	if text == toast.text and now < toast_until:
		toast_until = now + 2500.0
		return
	if now < toast_until and toast.text != "":
		toast_prev.text = toast.text
		toast_prev.add_theme_color_override("font_color", toast.get_theme_color("font_color"))
		toast_prev_until = toast_until
	toast.text = text
	toast.add_theme_color_override("font_color", color)
	toast_until = now + 2500.0


# ───────────────────────── Sesiune online (pasul O3) ─────────────────────────

## Din acest moment partida e cea a serverului: vederile locale dispar, iar starea vine din `net.state_for()`.
func attach_online(net) -> void:
	_clear_world()
	_set_session(net)
	state = session.state_for(session.seat_id())
	result_panel.visible = false
	match_t0 = Time.get_ticks_msec()
	match_log.clear()
	_sync_units(false)
	_arm_phase()
	_refresh_ui()
	_show_banner(tr("Partidă online · Etapa %s · Pregătire") % _label(), 1800)


## Înapoi la jocul local (plecare, final sau conexiune pierdută), cu un mesaj în loc de „Pregătire”.
func detach_online(message: String) -> void:
	if session != null and session.is_online():
		var old = session
		_set_session(LocalSession.new(int(args.get("seed", "1"))))
		if old.status != "closed":
			old.leave()
	_clear_world()
	state = session.state_for(session.seat_id())
	result_panel.visible = false
	match_t0 = Time.get_ticks_msec()
	match_log.clear()
	_sync_units(false)
	_arm_phase()
	_refresh_ui()
	_show_banner(message if message != "" else tr("Etapa %s · Pregătire") % _label(), 4000, BAD if message != "" else TEXT)
	online_ui.refresh_indicator()


func _set_session(new_session) -> void:
	if session != null and session.pushed.is_connected(_on_session_pushed):
		session.pushed.disconnect(_on_session_pushed)
	if session != null and session.watch_log.is_connected(_on_watch_log):
		session.watch_log.disconnect(_on_watch_log)
	session = new_session
	session.pushed.connect(_on_session_pushed)
	session.watch_log.connect(_on_watch_log)


## Ce dictează serverul: starea nouă, începutul luptei, runda următoare, confirmările.
func _on_session_pushed(kind: String, data: Dictionary) -> void:
	match kind:
		"emote":
			rival_emotes[int(data.seat)] = {"id": String(data.id), "t": Time.get_ticks_msec()}
			rivals.on_emote(int(data.seat), String(data.id))
		"companion_move":
			rivals.set_goal(int(data.seat), Vector2(float(data.x), float(data.z)))
		"battle":
			_start_battle_view()
			var elapsed := int(data.get("elapsed_ms", 0))
			if elapsed > 0:
				_seek_playback(float(elapsed))
		"round":
			_enter_next_round(int(data.get("gold_before", 0)), int(data.get("level_before", 1)))
		"ready":
			_show_banner(tr("Gata. Se așteaptă ceilalți jucători."), 1500, GOOD)
		"ack":
			if not data.ok:
				_report({"ok": false, "message": data.message})
			else:
				match String(data.type):
					"buy", "buy_xp":
						sfx.play("buy")
					"sell":
						sfx.play("sell")
					"reroll":
						sfx.play("reroll")
					"market_pick":
						sfx.play("buy")
		"snapshot", "public", "market":
			if data.get("reveal", false):
				return   # rezultatul îl arată `_finish_battle`
			if state.get("loot") is Array:
				loot_orbs.sync(state.loot)   # A6: globurile culese pe server
			if data.get("live", false):
				_sync_units(true)   # T9: banca și magazinul după o intenție din luptă; luptătorii nu se ating
				_refresh_ui()
				return
			_sync_market()   # Târgul: intră sau iese după faza din stare
			if state.phase == "market":
				_refresh_ui()
				_refresh_phase_label(Time.get_ticks_msec())
				return
			_sync_pact()     # Pactele: la fel
			if state.phase == "pact":
				_refresh_ui()
				_refresh_phase_label(Time.get_ticks_msec())
				return
			if playback != null:
				return   # în timpul redării vederea rămâne cea a luptei
			if state.phase == "planning":
				_sync_units(true)
			elif state.phase in ["result", "complete"] and not result_panel.visible:
				_show_result_after_resync()
			elif result_panel.visible:
				_refresh_result()
			_refresh_ui()
			_refresh_phase_label(Time.get_ticks_msec())


## După o reconectare în faza de rezultat nu mai există redare: arată direct panoul.
func _show_result_after_resync() -> void:
	if state.get("battle") != null:
		battle_summary = preload("res://scripts/battle_summary.gd").build(state.battle)
	result_shown = true
	loot_orbs.drop(state.get("loot", []) if state.get("loot") is Array else [], state.get("battle"))   # A6
	_refresh_result()
	result_panel.visible = true


## Sare redarea la `ms` milisecunde de la începutul luptei (reconectare în timpul luptei).
func _seek_playback(ms: float) -> void:
	if playback == null:
		return
	playback.delay = 0.0
	fx_mute = true
	_flush_spawns()
	fx_mute = false
	var evs: Array = _shown_battle().events
	while playback.next < evs.size() and (evs[playback.next].t - 1) * Logic.rules.battleTickMs <= ms:
		_apply_state(evs[playback.next])
		playback.next += 1
	playback.ms = ms
	for v in fighters.values():
		v.tweens = []
		v.root.position = tile_pos(v.tile)
		v.root.visible = not v.dead


# ───────────────────────── Luptă: redare din jurnal ─────────────────────────

func _chest(v: Dictionary) -> Vector3:
	return v.root.position + Vector3(0, v.height * 0.55, 0)


## Starea vederii (PV, scut, mană, hexagon, moarte) dedusă doar din jurnal; comună redării și săritului.
func _apply_state(ev: Dictionary) -> void:
	var v = fighters.get(ev.get("id", ""))
	match ev.type:
		"move":
			v.tile = int(ev.to)
			v.waiting = false
		"wait":
			v.waiting = true
		"attack", "cast":
			v.mana = ev.mana
		"damage":
			v.hp -= int(ev.amount)
			v.shield = maxi(0, v.shield - int(ev.get("absorbed", 0)))
			v.mana = ev.get("mana", v.mana)
		"heal":
			v.hp += int(ev.amount)
		"shield":
			v.shield += int(ev.amount)
		"death":
			v.dead = true


func _apply(ev: Dictionary) -> void:
	var v = fighters.get(ev.get("id", ""))
	var was_waiting: bool = v != null and v.get("waiting", false)
	var prev := prev_ev_type
	prev_ev_type = ev.type
	_apply_state(ev)
	match ev.type:
		"move":
			var from := tile_pos(int(ev.from))
			var to := tile_pos(int(ev.to))
			add_tween(v, {"kind": "move", "dur": 280.0, "from": from, "to": to, "hop": 0.5,
					"clip": clip_for(v, "move") != ""})
			v.root.rotation.y = atan2(to.x - from.x, to.z - from.z)
		"wait":
			if not was_waiting and _ctext() == "full":
				_float_on(v, "blocat", MUTED, 12, 700.0, 0.3)
		"attack", "cast":
			var target: Dictionary = fighters[ev.target]
			v.target = ev.target
			last_atk = {"id": ev.id, "target": ev.target}
			if first_hit.is_empty() and v.side == "home" and watch == null:
				first_hit = {"id": ev.id, "t": ev.t}
			_face(v, target.root.position)
			add_tween(v, {"kind": "lunge", "dur": 420.0 if ev.type == "cast" else 260.0, "clip": _play_clip(v, ev.type)})
			var link_color: Color = HOME if v.side == "home" else AWAY
			if ev.type == "cast":
				link_color = Color.html(Logic.types[v.types[0]].color)
			links.append({"a": v, "b": target, "t0": Time.get_ticks_msec(), "dur": 560.0 if ev.type == "cast" else 450.0,
				"color": link_color, "width": 4.0 if ev.type == "cast" else 3.0})
			if ev.type == "cast":
				var tcolor := Color.html(Logic.types[v.types[0]].color)
				add_tween(v, {"kind": "pulse", "dur": 450.0, "color": tcolor})
				_cast_fx(v, target, tcolor)
				match _ctext():
					"full":
						_float_on(v, tr(ev.move), tcolor, 12, 800.0, v.height * 0.6)   # G9: doar numele mișcării, mai mic
					"reduced":
						_float_ability(v, tr(ev.move), tcolor)
				sfx.play("cast")
		"damage":
			var total: int = int(ev.amount) + int(ev.get("absorbed", 0))
			var aff := float(ev.get("affinity", 1.0))
			var src = fighters.get(ev.source)
			var color := TEXT
			var size := 14 if not ev.get("splash", false) else 12   # G9: cifre mai mici (înainte 16/13)
			v.flash_color = Color(1, 0.2, 0.15)
			if aff > 1.0:
				color = Color(1.0, 0.86, 0.22)   # galben: tip eficient (jurnalul nu are lovituri critice)
				size += 4
				sfx.play("super")
			elif aff < 1.0:
				color = MUTED
				size -= 2
				sfx.play("weak")
			else:
				sfx.play("hit", -3.0, randf_range(0.9, 1.1))
			if src != null and src.types.size():
				sfx.play("hit_" + String(src.types[0]), -4.0, randf_range(0.95, 1.05))   # materialul lovitrii după tipul atacatorului
			if int(ev.get("absorbed", 0)) > 0:
				color = Color(0.45, 0.78, 1.0)   # albastru: scutul a luat lovitura (în parte sau în întregime)
			add_tween(v, {"kind": "flinch", "dur": 240.0, "clip": _play_clip(v, "hit")})
			var thorns: bool = not ev.get("splash", false) and last_atk.get("id", "") == ev.id and last_atk.get("target", "") == ev.get("source", "")
			if thorns and not fx_mute:
				vfx.play("thorns", _chest(v), Color(0.95, 0.5, 0.25))
			elif src != null and src.types.size():
				_spark(_chest(v), Color.html(Logic.types[src.types[0]].color), 0.7 if aff != 1.0 else 0.45)
			else:
				_spark(_chest(v), Color(1, 0.95, 0.8), 0.45)
			# Efectul de tip stă în cifră: culoare, mărime și multiplicatorul (×1,3 / ×0,5), sau „imun”.
			var text := str(total)
			if aff == 0.0:
				text = tr("imun")
			elif aff != 1.0:
				text += " " + Loc.num(Logic.format_multiplier(aff))
			match _ctext():
				"full":
					if aff == 1.0 and int(ev.get("absorbed", 0)) == 0:
						_float_damage(v, total, color, size)   # G9: loviturile obișnuite apropiate se adună într-o cifră
					else:
						_float_on(v, text, color, size)
				"reduced":
					if aff > 1.0:   # tipul eficient se evidențiază și apare mereu
						_float_on(v, str(total) + "!", EFFECTIVE_HIT, size + 2)
					elif aff == 0.0:
						_float_on(v, text, MUTED, size)
					else:
						_float_summed(v, "dmg_acc", total, color, size)
			if total >= 0.3 * float(v.maxHp) or (aff > 1.0 and total >= 0.18 * float(v.maxHp)):
				_shake(float(total) / maxf(1.0, float(v.maxHp)))
		"heal":
			add_tween(v, {"kind": "pulse", "dur": 450.0, "color": GOOD})
			match _ctext():
				"full":
					_float_on(v, "+" + str(ev.amount), GOOD, 13, 700.0, 0.3)
				"reduced":
					_float_summed(v, "heal_acc", int(ev.amount), GOOD, 13, "+")
			sfx.play("heal")
			_heal_fx(v, ev, prev)
		"shield":
			add_tween(v, {"kind": "pulse", "dur": 450.0, "color": Color(0.6, 0.85, 1.0)})
			if _ctext() == "full":
				_float_on(v, tr("+%d scut") % int(ev.amount), Color(0.6, 0.85, 1.0), 12, 750.0, 0.3)
			if not fx_mute:
				vfx.play("shield", _chest(v), Color(0.6, 0.85, 1.0), 0.9)
			sfx.play("shield")
		"item":
			var item: Dictionary = Logic.items[ev.item]
			add_tween(v, {"kind": "pulse", "dur": 600.0, "color": Color.html(item.color)})
			match _ctext():
				"full":
					_float_on(v, tr(item.label) + "!", Color.html(item.color), 14, 1000.0, v.height * 0.6)
				"reduced":
					_float_ability(v, tr(item.label) + "!", Color.html(item.color))
			sfx.play("item")
		"death":
			add_tween(v, {"kind": "death", "dur": 700.0, "clip": _play_clip(v, "death")})
			_spark(v.root.position + Vector3(0, 0.3, 0), Color(0.5, 0.5, 0.55), 1.2)
			sfx.play("death")
		"end":
			var winner = ev.winner
			if watch != null:   # A4: lupta altcuiva: cine a câștigat, fără sunetul victoriei tale
				_show_banner(_watch_verdict(winner), 1600, AWAY.lightened(0.35) if winner == "away" else MUTED)
				_end_fx(winner)
				return
			_show_banner(_verdict(winner), 1600,
				GOOD if winner == "home" else (BAD if winner == "away" else MUTED))
			sfx.play("win" if winner == "home" else "lose")
			_end_fx(winner)


## Efectul unei abilități la lansare, după id-ul ei (grove_guard, tidal_splash) sau, în lipsă, după tipul ei.
func _cast_fx(v: Dictionary, target: Dictionary, color: Color) -> void:
	if fx_mute:
		return
	var id: String = Logic.describe({"line": v.line, "rank": v.rank}).effect
	var from := _chest(v)
	var to := _chest(target)
	match id:
		"grove_guard":
			vfx.play("grove", v.root.position + Vector3(0, 0.1, 0), Color(0.45, 0.9, 0.4))
			return
		"adapost":   # T8: rozeta Dropiței, același cerc de scut pe vecini, în culoarea Vântului
			vfx.play("grove", v.root.position + Vector3(0, 0.1, 0), Color(0.75, 0.85, 1.0))
			return
		"tidal_splash":
			vfx.bolt(from, to, color, "bolt", "tidal")
			return
	match String(Logic.abilities[id].kind):
		"shield":
			return   # cupola vine din evenimentul „shield”
		"splash":
			vfx.bolt(from, to, color, "bolt", "splash")
		_:
			vfx.bolt(from, to, color, "bolt", "hit_big")


## Vindecarea: drain și lifesteal trag particule de la țintă spre cel vindecat; restul urcă pe loc.
func _heal_fx(v: Dictionary, ev: Dictionary, prev: String) -> void:
	if fx_mute:
		return
	var cause: String = ev.get("cause", "")
	var src = fighters.get(v.get("target", ""))
	var drained: bool = cause == "drain" or (cause == "item" and prev != "item")   # item = healBelow, precedat de „item”
	if drained and src != null:
		vfx.bolt(_chest(src), _chest(v), Color(1.0, 0.3, 0.4) if cause == "item" else Color(0.85, 0.35, 0.9), "drain", "heal")
	else:
		vfx.play("heal", v.root.position + Vector3(0, v.height * 0.3, 0), GOOD)


## Orbi de aur la venit: urcă din dreptul băncii.
func _gold_orbs(amount: int) -> void:
	for i in clampi(amount / 3, 1, 3):
		vfx.play("gold_orb", bench_pos(4) + Vector3(0, 0.6, 0), GOLD)


## Final de luptă: confeti pentru victorie, scântei stinse pentru înfrângere, ambele pe tablă.
func _end_fx(winner) -> void:
	if fx_mute:
		return
	var at := Vector3(0, 3.0, 0)
	if winner == "home":
		vfx.play("end_win", at, GOLD)
		vfx.play("end_win", at, HOME)
	elif winner == "away":
		vfx.play("end_lose", at, Color(0.55, 0.3, 0.3))
	else:
		vfx.play("end_lose", at, Color(0.6, 0.62, 0.7))


## Avansează ceasul redării cu `real_ms` milisecunde reale (× viteza) și aplică evenimentele ajunse la scadență.
func _step_playback(real_ms: float) -> void:
	if playback == null or result_shown:
		return
	if playback.delay > 0:
		playback.delay -= real_ms
		return
	_flush_spawns()
	playback.ms += real_ms * speed
	var evs: Array = _shown_battle().events
	while playback.next < evs.size() and (evs[playback.next].t - 1) * Logic.rules.battleTickMs <= playback.ms:
		_apply(evs[playback.next])
		playback.next += 1
	if playback.next >= evs.size():
		if playback.after < 0:
			playback.after = playback.ms
		elif playback.ms - playback.after > 1500.0 * speed:
			if watch != null:
				if not watch.done:
					_drop_rival_orbs()   # A6: rivalul își culege globurile, din cod
				watch.done = true   # A4: lupta vizitată s-a încheiat; a ta se decontează la întoarcere
			else:
				_finish_battle()


func act_speed() -> void:
	speed = {1.0: 2.0, 2.0: 4.0, 4.0: 1.0}[speed]
	vfx.set_speed(speed)
	_refresh_ui()


## Sare lupta: aplică restul jurnalului fără animații, așază vederile pe hexagoanele finale și arată rezultatul.
func act_skip() -> void:
	if playback == null or result_shown or watch != null:
		return
	fx_mute = true
	_flush_spawns()
	fx_mute = false
	vfx.clear()
	var evs: Array = state.battle.events
	while playback.next < evs.size():
		_apply_state(evs[playback.next])
		playback.next += 1
	links.clear()
	for v in fighters.values():
		v.tweens = []
		v.root.position = tile_pos(v.tile)
		v.root.visible = not v.dead
		_settle_clips(v)
	var winner = state.battle.winner
	_show_banner(_verdict(winner), 1200,
	GOOD if winner == "home" else (BAD if winner == "away" else MUTED))
	_end_fx(winner)
	_finish_battle()


func _finish_battle() -> void:
	result_shown = true
	session.intent("finish_battle")
	loot_orbs.drop(state.get("loot", []) if state.get("loot") is Array else [], state.battle)   # A6: globurile cad unde au murit monștrii
	battle_summary = preload("res://scripts/battle_summary.gd").build(state.battle)
	summary_box.hide()
	summary_scroll.scroll_vertical = 0
	var res: Dictionary = state.result
	if not res.get("evolved", []).is_empty():
		_sync_units(true)   # T9: evoluțiile amânate din luptă au loc acum
	match_log.append({"round": _label(), "neutral": Logic.is_neutral(state.round), "opponent": state.opponent.name,
		"winner": res.winner, "ticks": state.battle.ticks, "hpLost": res.homeDamage, "gold": state.gold, "level": state.level,
		"units": Logic.deployed(state).size(), "owned": Logic.owned(state).size(), "choice": state.choice != null})
	_react_avatar(res)
	rivals.on_result(str(res.winner))   # A7: la remiză `winner` e null, iar String(null) oprea jocul
	_refresh_result()
	result_panel.visible = true
	_arm_phase()
	_refresh_ui()


## Victorie: avatarul sare. Înfrângere: unitățile rămase ale adversarului trimit proiectile spre el, bara scade, apoi pleacă.
func _react_avatar(res: Dictionary) -> void:
	var before := avatar_hold if avatar_hold >= 0 else int(avatar.hp_target)
	avatar_hold = -1
	var after := int(state.players[0].hp)
	var damage := maxi(0, before - after)
	if res.winner == "home":
		avatar.set_hp(after)
		avatar.cheer()
		return
	if damage <= 0:
		avatar.set_hp(after)
		return
	var sources: Array = []
	for v in fighters.values():
		if v.side == "away" and not v.dead:
			sources.append(v.root.position + Vector3(0, 1.0, 0))
	avatar.take_defeat(sources, damage, after, res.winner == "away")


func _refresh_result() -> void:
	var res: Dictionary = state.result
	var won: bool = res.winner == "home"
	result_title.text = _verdict(res.winner)
	result_title.add_theme_color_override("font_color", GOOD if won else (BAD if res.winner == "away" else MUTED))
	var inc: Dictionary = res.income
	var lines := []
	var monsters: bool = Logic.is_neutral(state.round) and Logic.monster_rounds()
	var quiet := Logic.quiet_round(int(state.round))
	if won and monsters:
		lines.append(tr("Ai învins monștrii."))
	elif won and Logic.is_neutral(state.round):
		lines.append(tr("Ai învins adversarul neutru."))
	elif won:
		lines.append(tr("%s pierde %d PV.") % [tr(state.opponent.name), res.awayDamage])
	elif monsters and quiet:
		lines.append(tr("Etapa 1: monștrii nu iau PV."))
	else:
		lines.append(tr("Pierzi %d PV.") % res.homeDamage)
	if quiet:
		lines.append(tr("Etapa 1: fără venit de rundă."))
	elif inc.get("pact", 0) != 0:   # T4: aurul din pacte, în total
		lines.append(tr("Venit: %d bază + %d dobândă + %d serie + %d victorie + %d pacte = %d aur") % [inc.base, inc.interest, inc.streak, inc.win, inc.pact, inc.total])
	else:
		lines.append(tr("Venit: %d bază + %d dobândă + %d serie + %d victorie = %d aur") % [inc.base, inc.interest, inc.streak, inc.win, inc.total])
	var loot: Array = state.get("loot", []) if state.get("loot") is Array else []
	var orbs_left := loot.filter(func(o): return not bool(o.get("taken", false)))
	if not orbs_left.is_empty():   # A6: globurile de pe tablă
		lines.append(tr("Pradă: %d globuri pe tablă. Clic dreapta pe un glob: însoțitorul îl culege. Restul se culeg la Continuă.") % orbs_left.size())
	elif not loot.is_empty():
		lines.append(tr("Pradă: ai cules toate globurile."))
	if state.choice != null:
		lines.append(tr("Rundă neutră: alege un obiect (1–3)."))
	var next_level = Logic.rules.calendar.get("levels", {}).get(Logic.contest_round(state.round + 1).label)
	if next_level != null and int(next_level) > int(state.level):
		lines.append(tr("Nivel %d la începutul rundei următoare") % int(next_level))
	elif not quiet:
		lines.append(tr("+%d XP la începutul rundei următoare") % Logic.rules.xpPerRound)
	var next: String = Logic.contest_round(state.round + 1).label
	btn_continue.text = tr("Continuă la %s  ·  Spațiu") % next
	btn_continue.disabled = _reward_pending()
	if state.phase == "complete":
		var place: int = res.placement
		result_title.text = tr("Locul %d din %d") % [place, state.players.size()]
		result_title.add_theme_color_override("font_color", GOLD if place == 1 else (GOOD if place <= 4 else BAD))
		lines = [tr("Ai câștigat partida!") if place == 1 else tr("Ai fost eliminat în %s.") % Logic.contest_round(state.standings[0].round).label, tr("Clasament final:")]
		for p in Logic.ranking(state):
			var st: Dictionary = state.standings[p.id]
			var who: String = "" if p.id == 0 else (" · " + tr(state.seats[p.id].style) if state.seats.has(p.id) else "")
			lines.append("%d. %s%s — %s" % [st.place, tr(p.name), who, tr("câștigător") if st.place == 1 else tr("eliminat în %s") % Logic.contest_round(st.round).label])
		btn_continue.text = tr("Partidă nouă  ·  Spațiu")
		btn_continue.disabled = false
	result_text.text = "\n".join(lines)
	_fill_rewards()
	_refresh_battle_summary()
	result_panel.size.y = 0


func _toggle_battle_summary() -> void:
	summary_box.visible = not summary_box.visible
	var now := Time.get_ticks_msec()
	if summary_box.visible and phase_deadline > 0.0:
		summary_time_left = maxf(1.0, phase_deadline - now)
		phase_deadline = 0.0
	elif not summary_box.visible and summary_time_left > 0.0:
		phase_deadline = now + summary_time_left
		summary_time_left = 0.0
	_refresh_battle_summary()
	result_panel.size.y = 0
	_refresh_phase_label(now)


func _summary_actor(actor: Dictionary) -> String:
	var hex := "R%d C%d" % [int(actor.tile) / cols + 1, int(actor.tile) % cols + 1]
	return "%s (%s)" % [tr(actor.name), hex]


func _summary_team_symbol(side: String) -> String:
	return "▲" if side == "home" else "■"


func _refresh_battle_summary() -> void:
	btn_summary.text = tr("Ascunde rezumatul  ▴" if summary_box.visible else "Rezumatul luptei  ▾")
	if not summary_box.visible:
		return
	var first: Dictionary = battle_summary.first_death
	if first.is_empty():
		summary_elimination.text = tr("Nicio unitate eliminată.")
	else:
		var victim := "%s %s" % [_summary_team_symbol(first.victim.side), _summary_actor(first.victim)]
		if first.source.is_empty():
			summary_elimination.text = tr("Prima eliminare · %s") % victim
		else:
			var source := "%s %s" % [_summary_team_symbol(first.source.side), _summary_actor(first.source)]
			summary_elimination.text = tr("Prima eliminare · %s → %s") % [source, victim]

	var scroll := summary_scroll.scroll_vertical
	var rows_shown := clampi(maxi(battle_summary.units.home.size(), battle_summary.units.away.size()), 1, 5)
	summary_scroll.custom_minimum_size.y = rows_shown * 28
	# L5 §4.7: graficul de daune. Portretul de 24 cu rama costului, bara proporțională cu cea mai mare daună din luptă
	# (în culoarea echipei) și cifra; numele și hexagonul sunt în sfatul rândului.
	var lines_by_id := {}
	if state.get("battle") != null:
		for actor in state.battle.get("actors", []):
			lines_by_id[actor.id] = actor.get("line", "")
	var top := 1
	for side in battle_summary.units:
		for actor in battle_summary.units[side]:
			top = maxi(top, int(actor.damage))
	for side in summary_teams:
		var team_box: VBoxContainer = summary_teams[side]
		for child in team_box.get_children():
			team_box.remove_child(child)
			child.queue_free()
		var sorted: Array = battle_summary.units[side].duplicate()
		sorted.sort_custom(func(a, b): return int(a.damage) > int(b.damage))
		for actor in sorted:
			var row := HBoxContainer.new()
			row.name = "Dmg_%s" % str(actor.id)
			row.add_theme_constant_override("separation", 5)
			row.custom_minimum_size.y = 26
			row.mouse_filter = Control.MOUSE_FILTER_STOP
			row.tooltip_text = "%s %s · %d" % [_summary_team_symbol(side), _summary_actor(actor), int(actor.damage)]
			var pic = Widgets.Portrait.new()
			var line: String = lines_by_id.get(actor.id, "")
			if line != "" and Logic.species.has(line):
				pic.tex = portraits.get_portrait(line) if portraits != null else null
				pic.ring = CostColors.color(int(Logic.species[line].cost))
			row.add_child(pic)
			var bar = Widgets.DamageBar.new()
			bar.fraction = float(actor.damage) / float(top)
			bar.color = HOME if side == "home" else AWAY
			row.add_child(bar)
			var num := _label_node(str(actor.damage), 13, GOLD)
			num.custom_minimum_size.x = 38
			num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(num)
			team_box.add_child(row)
		if battle_summary.units[side].is_empty():
			team_box.add_child(_label_node("—", 14, MUTED))
	summary_scroll.set_deferred("scroll_vertical", scroll)


# ───────────────────────── Intrare: hover, selecție, plasare ─────────────────────────

func _pickable() -> Array:
	if not fighters.is_empty():
		return fighters.values()
	if visited_id != 0:
		return rival_views.values()
	return views.values()


## Unitatea sub cursor. Întâi contează hexagonul de sub cursor: dacă e ocupat, ocupantul lui e ales chiar dacă
## modelul altei unități (mai înalte, din față) acoperă punctul; altfel, cea mai apropiată unitate atinsă de rază.
func _unit_at(screen: Vector2, exclude = null):
	if visited_id != 0:
		var slot = _slot_at(screen)
		if slot != null and slot.zone == "enemy" and rival_views.has(slot.slot):
			return rival_views[slot.slot]
		return _ray_unit(screen, exclude)
	if fighters.is_empty() or _live_combat():   # T9: în luptă, banca rămâne la îndemână (luptătorii țin tabla)
		var s = _slot_at(screen)
		if s != null and s.zone != "enemy" and (fighters.is_empty() or s.zone == "bench"):
			var occ = _occupant(s.zone, s.slot)
			if occ != null and not is_same(occ, exclude) and occ.root.visible:
				return occ
			if selected != null:
				return null   # cu o unitate aleasă, hexagonul gol de sub cursor e ținta, nu modelul care îl acoperă
	return _ray_unit(screen, exclude)


## Cea mai apropiată unitate atinsă de raza de sub cursor (doar după model, fără hexagon).
func _ray_unit(screen: Vector2, exclude = null):
	var o := camera.project_ray_origin(screen)
	var d := camera.project_ray_normal(screen)
	var best = null
	var best_t := INF
	for v in _pickable():
		if is_same(v, exclude) or v.dead or not v.root.visible:
			continue
		var c: Vector3 = v.root.position + Vector3(0, v.height * 0.5, 0)
		var t := (c - o).dot(d)
		var radius := maxf(0.7, v.height * 0.42)
		if t > 0 and (o + d * t).distance_to(c) < radius and t < best_t:
			best = v
			best_t = t
	return best


func _ground_at(screen: Vector2):
	var o := camera.project_ray_origin(screen)
	var d := camera.project_ray_normal(screen)
	if absf(d.y) < 1e-5:
		return null
	return o + d * (-o.y / d.y)


func _slot_at(screen: Vector2):
	var p = _ground_at(screen)
	if p == null:
		return null
	for tile in cols * rows:
		var c := tile_pos(tile)
		if Vector2(p.x - c.x, p.z - c.z).length() < W * 0.5:
			if tile >= Logic.side_size:
				return {"zone": "board", "slot": tile - Logic.side_size}
			return {"zone": "enemy", "slot": tile}
	for slot in Logic.rules.benchSize:
		var c := bench_pos(slot)
		if Vector2(p.x - c.x, p.z - c.z).length() < BENCH_STEP * 0.5:
			return {"zone": "bench", "slot": slot}
	return null


func _occupant(zone: String, slot: int):
	for v in views.values():
		if v.zone == zone and v.slot == slot:
			return v
	return null


func _planning() -> bool:
	return state.phase == "planning"


func _editing_board() -> bool:
	return _planning() and visited_id == 0


## Pasul T9 (v1): lupta ta e în curs și magazinul e deschis; doar banca se poate schimba.
func _live_combat() -> bool:
	return Logic.live_shop() and state.phase == "combat" and visited_id == 0 and not result_shown


## Magazinul, XP-ul, reroll-ul și lacătul sunt active: în pregătire sau, cu T9, în luptă.
func _shopping() -> bool:
	return _planning() or _live_combat()


## _input vede mișcarea și eliberarea și peste panouri, ca un drag să nu rămână agățat.
func _input(e: InputEvent) -> void:
	# În proba automată, mouse-ul și tastatura reale sunt ignorate: doar evenimentele injectate contează.
	if args.has("scenario") and (e is InputEventMouse or e is InputEventKey) and e.device != SCENARIO_DEVICE:
		get_viewport().set_input_as_handled()
		return
	if cam_pan != null and e is InputEventMouseMotion:
		_cam_drag(e.position)   # A2: panoramarea merge și peste panouri, cât e ținut clicul mijloc
	elif cam_pan != null and e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_MIDDLE and not e.pressed:
		cam_pan = null
	if e is InputEventMouseMotion:
		mouse = e.position
		hover = null
		hover_slot = null
		kb_slot = null
		if press != null and not dragging and mouse.distance_to(press.pos) > 8.0 and (_editing_board() or _live_combat()):
			dragging = true
			selected = press.view
			sfx.play("pick")
		if dragging:
			hover_slot = _slot_at(mouse)
		# L2: o icoană din grila de obiecte, trasă peste 8 px, devine tragere; ținta e unitatea de sub cursor.
		if item_press != null and not item_drag and mouse.distance_to(item_press.pos) > 8.0 and _shopping() and item_press.index < state.bag.size():
			item_drag = true
			item_pick = item_press.index
			selected = null
			item_ghost.texture = _item_icon(state.bag[item_pick])
			if is_instance_valid(item_press.button):
				item_press.button.tooltip_text = ""   # sfatul icoanei nu mai acoperă tabla cât tragi
			sfx.play("pick")
		if item_drag:
			hover = _unit_at(mouse)
			hover_slot = _slot_at(mouse)
			item_ghost.visible = item_ghost.texture != null
			item_ghost.position = mouse - item_ghost.size * 0.5
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and item_press != null:
		mouse = e.position
		if item_drag:
			_drop_item()
			get_viewport().set_input_as_handled()
		else:
			item_press = null   # clic fără mișcare: butonul își face treaba (alege obiectul)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and (press != null or dragging):
		mouse = e.position
		_on_release()
		get_viewport().set_input_as_handled()


const EMOTE_SOUNDS := {"greet": ["pick", 1.25], "dance": ["level", 1.15], "anger": ["error", 0.8]}   # [sunet, înălțime]


## Emoții pe taste (C4): salut, dans, supărare. Merg în pregătire, la Târg și la rezultat, nu în luptă sau la Pact, cu un timp de
## așteptare. Online se trimit și celorlalți (cosmetic, serverul le limitează la una pe secundă).
func _emote(id: String) -> bool:
	var now_s := Time.get_ticks_msec() / 1000.0
	if avatar == null or now_s < emote_ready_t or avatar.is_away() or settings_panel.visible or pact_view.active or visited_id != 0:
		return false
	if state.phase == "combat" and not result_shown:
		return false
	if not avatar.emote(id):
		return false
	sfx.play(EMOTE_SOUNDS[id][0], -8.0, EMOTE_SOUNDS[id][1])   # C4: din banca de sunete existentă (G7)
	emote_ready_t = now_s + 1.5
	if session != null and session.has_method("send_emote"):
		session.send_emote(id)
	return true


## Câte trepte de sinergie sunt atinse acum; când numărul crește, însoțitorul salută (profilul v1).
func _track_synergy() -> void:
	if not Logic.v1_active:
		return
	var score := 0
	var counts: Dictionary = synergy_panel._counts
	for key in counts:
		for tier in Logic.trait_tiers(key):
			if int(counts[key]) >= int(tier.count):
				score += 1
	if _syn_score >= 0 and score > _syn_score and state.phase == "planning":
		_react("greet")
	_syn_score = score


## Reacție automată a însoțitorului (evoluție, sinergie): fără așteptare, doar din odihnă.
func _react(id: String) -> void:
	if avatar != null and not avatar.is_away() and state.phase != "combat":
		avatar.emote(id)


## Clic dreapta pe un hexagon gol sau pe platformă mută însoțitorul acolo, în orice fază (A3); la Târg, pe inelul din jurul
## unităților. Nu face nimic când e selectată o unitate sau un obiect, ori când clicul e pe o unitate.
func _move_avatar_to(screen: Vector2) -> bool:
	if avatar == null or selected != null or dragging or item_pick >= 0 or settings_panel.visible or (companion_panel != null and companion_panel.visible):
		return false
	if market_view.active:
		return market_view.stroll(screen)
	if not avatar.visible:
		return false   # A4: în vizita la o luptă fără tine, jos stă însoțitorul adversarului rivalului
	var p = _walk_point(screen)
	if p == null:
		return false
	var area = walk_area()
	if not area.outer.has_point(Vector2(p.x, p.z)):
		return false   # gol sau decor
	if _inspect_at(screen) != null:
		return false
	return walk_avatar_to(area.nearest(Vector2(p.x, p.z)))


## Mersul însoțitorului spre un punct al zonei (clicul dreapta pe teren, A3, sau pe un glob de pradă, A6).
func walk_avatar_to(spot2: Vector2) -> bool:
	if avatar == null or not avatar.visible:
		return false
	var area = walk_area()
	spot2 = area.nearest(spot2)
	var spot := Vector3(spot2.x, WalkArea.height(spot2), spot2.y)
	var held := cam_follow_hold
	cam_follow_hold = false   # A2: un mers nou reia urmărirea
	if not _following() and not _in_frame(spot):
		cam_follow_hold = held
		return false
	if avatar.is_away():
		avatar.home = spot
	else:
		var from := Vector2(avatar.position.x, avatar.position.z)
		var via: Array = []
		for q in area.path(from if area.contains(from) else area.nearest(from), spot2):
			via.append(Vector3(q.x, 0, q.y))
		avatar.walk_to(spot, via)
		if session != null and session.has_method("send_companion_move"):
			session.send_companion_move(spot.x, spot.z)   # C6: cosmetic, cel mult 5 pe secundă
	return true


## Punctul de pe teren de sub cursor: planul y = 0, apoi corectat la înălțimea suprafeței de acolo.
func _walk_point(screen: Vector2):
	var p = _ground_at(screen)
	if p == null:
		return null
	var o := camera.project_ray_origin(screen)
	var d := camera.project_ray_normal(screen)
	for _i in 2:
		var y := WalkArea.height(Vector2(p.x, p.z))
		p = o + d * ((y - o.y) / d.y)
	return p


## Unitatea pe care o inspectează un clic dreapta: cea de sub cursor, dar doar dacă clicul e pe hexagonul ei sau pe model.
## Altfel (un hexagon gol de lângă ea) clicul înseamnă mers.
func _inspect_at(screen: Vector2):
	var v = _unit_at(screen)
	if v == null:
		return null
	var p = _ground_at(screen)
	if p != null and Vector2(p.x - v.root.position.x, p.z - v.root.position.z).length() < W * 0.5:
		return v
	var o := camera.project_ray_origin(screen)
	var d := camera.project_ray_normal(screen)
	var near := Geometry3D.get_closest_points_between_segments(o, o + d * 200.0, v.root.position, v.root.position + Vector3(0, v.height, 0))
	return v if near[0].distance_to(near[1]) < maxf(0.6, v.height * 0.33) else null


## Poziția (în lume) e în cadrul camerei de acum (cu zoomul și panoramarea ei), lăsând loc panourilor.
func _in_frame(world: Vector3) -> bool:
	if camera == null:
		return true
	var vp := get_viewport().get_visible_rect().size
	var s := camera.unproject_position(world + Vector3(0, 0.9, 0))
	return Rect2(Vector2(24, 60), vp - Vector2(48, 150)).has_point(s) and not camera.is_position_behind(world)


## Pasul următor al plimbării: în zonă și fără să iasă din cadru. Oprirea la margine nu se aplică atunci când camera îl
## urmărește, când ținta e în cadru sau când el e deja în afara cadrului (camera apropiată sau mutată în altă parte).
func _can_step(p: Vector3) -> bool:
	if not walk_area().contains(Vector2(p.x, p.z)):
		return false
	return _following() or _in_frame(avatar.goal()) or _in_frame(p) or not _in_frame(avatar.position)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		hover = _unit_at(mouse, selected if dragging else null)
		hover_slot = _slot_at(mouse)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		mouse = e.position
		if e.pressed:
			get_viewport().gui_release_focus()
			_on_press()
	elif e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and e.pressed:
		if not _over_panel(e.position):   # A2: deasupra panourilor rotița nu face zoom
			cam_zoom_step(e.position, e.button_index == MOUSE_BUTTON_WHEEL_UP)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_MIDDLE and e.pressed:
		if e.double_click:
			cam_reset()
		elif not _over_panel(e.position):
			cam_pan = e.position
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
		mouse = e.position
		if not dragging and item_pick < 0 and loot_orbs.right_click(mouse):
			return   # A6: clicul dreapta pe un glob de pradă trimite însoțitorul acolo
		var under = _inspect_at(mouse) if not dragging and item_pick < 0 and not market_view.active and not pact_view.active else null
		if under != null:   # L5 §4.6: clicul dreapta pe o unitate fixează fișa ei
			sheet_pin = null if is_same(sheet_pin, under) else under
			return
		if not _move_avatar_to(e.position):
			_cancel()
	elif e is InputEventKey and e.pressed:
		if _focus_key(e):
			return
		if e.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			_move_cursor(e.keycode)
			return
		if e.echo:
			return
		if e.unicode == 63:   # „?” deschide ajutorul, ca F1
			_toggle_help()
			return
		if market_view.active and market_view.key(e.keycode):
			return
		if pact_view.active and pact_view.key(e.keycode):
			return
		match e.keycode:
			KEY_Q:
				_visit_step(-1)   # A4: rivalul anterior din clasament (în pregătire și în luptă)
			KEY_W:
				_visit_step(1)    # A4: rivalul următor
			KEY_Z:
				_emote("greet")
			KEY_X:
				_emote("dance")
			KEY_C:
				_emote("anger")
			KEY_ENTER, KEY_KP_ENTER:
				_activate_cursor()
			KEY_TAB:
				_focus_first()
			KEY_O:
				_toggle_settings()
			KEY_F1:
				_toggle_help()
			KEY_L:
				act_lock()
			KEY_R:
				_toggle_recipes()
			KEY_D:
				act_reroll()
			KEY_F:
				act_xp()
			KEY_E:
				if selected != null and (_editing_board() or _live_combat()):
					act_sell(selected)
				elif hover != null and (_editing_board() or _live_combat() and hover.get("zone") == "bench"):
					act_sell(hover)
			KEY_1, KEY_2, KEY_3:
				if result_panel.visible and state.choice != null:
					act_pick_reward(e.keycode - KEY_1)
			KEY_SPACE:
				if result_panel.visible and not btn_continue.disabled:
					act_continue()
				elif _planning():
					act_fight()
			KEY_ESCAPE:
				if companion_panel != null and companion_panel.visible:
					_close_companion_picker()
					return
				if help_panel.visible:
					_toggle_help()
					return
				if recipe_panel.is_open():
					recipe_panel.close()
					return
				if settings_panel.visible:
					_toggle_settings()
				elif visited_id != 0:
					_visit_player(0)
					return
				get_viewport().gui_release_focus()
				kb_slot = null
				_cancel()
			KEY_V:
				act_speed()
			KEY_S:
				act_skip()
			KEY_HOME:
				cam_reset()   # A2: cadrul implicit


## Space rămâne tasta de luptă: o scoatem din ui_accept, ca un buton cu focus să nu fie apăsat din greșeală.
func _setup_input() -> void:
	for ev in InputMap.action_get_events("ui_accept"):
		if ev is InputEventKey and (ev.keycode == KEY_SPACE or ev.physical_keycode == KEY_SPACE):
			InputMap.action_erase_event("ui_accept", ev)


## Taste pentru controlul cu focus, când interfața nu le-a consumat deja: Enter apasă, săgețile mută focusul sau
## schimbă un glisor, Tab trece mai departe. Tastele de joc (D, F, E, Spațiu, O, Esc) rămân active oricând.
func _focus_key(e: InputEventKey) -> bool:
	var f := get_viewport().gui_get_focus_owner()
	if f == null or not f.is_visible_in_tree():
		return false
	match e.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			if e.echo:
				return true
			if f is OptionButton:
				f.show_popup()
			elif f is BaseButton and not f.disabled:
				sfx.play("ui")
				f.pressed.emit()
			return true
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
			if f == summary_scroll and e.keycode in [KEY_UP, KEY_DOWN]:
				summary_scroll.scroll_vertical += 22 if e.keycode == KEY_DOWN else -22
				return true
			if f is Range and e.keycode in [KEY_LEFT, KEY_RIGHT]:
				f.value += f.step * (1 if e.keycode == KEY_RIGHT else -1)
				return true
			var side: Side = {KEY_LEFT: SIDE_LEFT, KEY_RIGHT: SIDE_RIGHT, KEY_UP: SIDE_TOP, KEY_DOWN: SIDE_BOTTOM}[e.keycode]
			var n := f.find_valid_focus_neighbor(side)
			if n != null:
				n.grab_focus()
			return true
		KEY_TAB:
			if e.echo:
				return true
			var n := f.find_prev_valid_focus() if e.shift_pressed else f.find_next_valid_focus()
			if n != null:
				n.grab_focus()
			return true
	return false


## Tab fără focus duce focusul pe primul control activ (magazin, apoi butoanele); Esc îl eliberează.
func _focus_first() -> void:
	if result_panel.visible:
		btn_summary.grab_focus()
		return
	if visited_id != 0:
		btn_home.grab_focus()
		return
	for c in cards:
		if not c.btn.disabled:
			c.btn.grab_focus()
			return
	for c in cards:
		if not c.select.disabled:
			c.select.grab_focus()
			return
	btn_fight.grab_focus()


## Săgețile mută un cursor pe jumătatea ta și pe bancă; Enter selectează, plasează sau echipează.
func _move_cursor(key: Key) -> void:
	if not _editing_board():
		return
	var side: int = Logic.side_size
	var bench: int = Logic.rules.benchSize
	if kb_slot == null:
		kb_slot = {"zone": selected.zone, "slot": selected.slot} if selected != null else {"zone": "board", "slot": side - cols + cols / 2}
	else:
		var z: String = kb_slot.zone
		var n: int = kb_slot.slot
		if z == "board":
			var col := n % cols
			match key:
				KEY_LEFT:
					n = maxi(n - 1, n - col)
				KEY_RIGHT:
					n = mini(n + 1, n - col + cols - 1)
				KEY_UP:
					n = maxi(col, n - cols)
				KEY_DOWN:
					if n + cols < side:
						n += cols
					else:
						z = "bench"
						n = roundi(col * (bench - 1) / float(cols - 1))
		else:
			match key:
				KEY_LEFT:
					n = maxi(0, n - 1)
				KEY_RIGHT:
					n = mini(bench - 1, n + 1)
				KEY_UP:
					z = "board"
					n = side - cols + roundi(n * (cols - 1) / float(bench - 1))
		kb_slot = {"zone": z, "slot": n}
	hover_slot = kb_slot
	hover = _occupant(kb_slot.zone, kb_slot.slot)
	mouse = camera.unproject_position(slot_pos(kb_slot.zone, kb_slot.slot))
	if dragging:
		_cancel()


func _activate_cursor() -> void:
	if kb_slot == null or not _editing_board():
		return
	var occ = _occupant(kb_slot.zone, kb_slot.slot)
	if item_pick >= 0:
		if occ != null:
			act_equip(occ, item_pick)
		else:
			_report({"ok": false, "message": "Alege un hexagon cu o unitate pentru obiect."})
		return
	if selected != null:
		if is_same(occ, selected):
			selected = null
		else:
			_place(selected, kb_slot)
		hover = _occupant(kb_slot.zone, kb_slot.slot)
		return
	if occ != null:
		selected = occ
		sfx.play("pick")


func _cancel() -> void:
	if dragging and selected != null:
		add_tween(selected, {"kind": "move", "dur": 200.0, "from": selected.root.position, "to": selected.home_pos, "hop": 0.2})
	selected = null
	dragging = false
	press = null
	item_pick = -1
	item_press = null
	item_drag = false
	if item_ghost != null:
		item_ghost.visible = false
	offer_slot = -1
	sheet_pin = null
	if card_hover >= 0:
		card_hover_t0 = 1e15   # Esc închide și fișa de hover a cardului, până când cursorul iese și revine
	_refresh_ui()


func _on_press() -> void:
	sheet_pin = null   # un clic în altă parte eliberează fișa fixată
	if market_view.active:
		market_view.click(mouse)   # Târgul: un clic pe unitate în fereastra ta o alege
		return
	if not _editing_board() and not _live_combat():
		return
	hover = _unit_at(mouse)
	hover_slot = _slot_at(mouse)
	if _live_combat():   # T9: în luptă se ating doar unitățile din bancă; tabla e a luptei
		if hover != null and hover.get("zone") != "bench":
			hover = null
		if hover_slot != null and hover_slot.zone != "bench" and (selected != null or item_pick >= 0):
			_report({"ok": false, "message": "Tabla nu se schimbă în timpul luptei."})
			return
	if item_pick >= 0:
		if hover != null:
			act_equip(hover, item_pick)
		else:
			item_pick = -1
			_refresh_ui()
		return
	# Cu o unitate aleasă, clicul țintește hexagonul evidențiat sub cursor, nu modelul care îl acoperă.
	if selected != null and hover_slot != null and not is_same(_occupant(hover_slot.zone, hover_slot.slot), selected):
		_place(selected, hover_slot)
		return
	if hover != null:
		press = {"view": hover, "pos": mouse}
		return
	selected = null


func _on_release() -> void:
	if not _editing_board() and not _live_combat():
		press = null
		dragging = false
		return
	if dragging and selected != null:
		var v: Dictionary = selected
		if over_sell_zone():   # L5 §4.4: unitatea lăsată pe magazin se vinde (aceeași intenție „sell” ca tasta E)
			dragging = false
			press = null
			selected = null
			sell_zone.visible = false
			act_sell(v)
			return
		var target = _slot_at(mouse)
		dragging = false
		press = null
		selected = null
		if target == null or not _place(v, target):
			add_tween(v, {"kind": "move", "dur": 200.0, "from": v.root.position, "to": v.home_pos, "hop": 0.2})
		return
	if press != null:
		var v: Dictionary = press.view
		press = null
		if is_same(selected, v):
			selected = null
		else:
			selected = v
			sfx.play("pick")


func _place(v: Dictionary, target: Dictionary) -> bool:
	if _live_combat() and target.zone != "bench":
		_report({"ok": false, "message": "Tabla nu se schimbă în timpul luptei."})
		return false
	if target.zone == "enemy":
		_report({"ok": false, "message": "Poți așeza unități doar pe jumătatea ta."})
		return false
	if target.zone == v.zone and target.slot == v.slot:
		selected = null
		add_tween(v, {"kind": "move", "dur": 160.0, "from": v.root.position, "to": v.home_pos, "hop": 0.1})
		return true
	var ok := act_move(v, target.zone, target.slot)
	selected = null
	if ok:
		_pulse_slot(target.zone, target.slot)
	return ok


# ───────────────────────── Cadru ─────────────────────────

func _process(_delta: float) -> void:
	var t_us := Time.get_ticks_usec()
	_process_frame(_delta)
	perf_process_us = Time.get_ticks_usec() - t_us


func _process_frame(_delta: float) -> void:
	var now := float(Time.get_ticks_msec())
	_update_audio(now)
	if dragging and selected != null:
		var p = _ground_at(mouse)
		if p != null:
			selected.tweens = selected.tweens.filter(func(t): return t.kind != "move")
			selected.root.position = selected.root.position.lerp(Vector3(p.x, 0.55, p.z), 0.45)
	_flush_spawns(3)
	_step_playback(_delta * 1000.0)
	_step_watch(_delta * 1000.0)
	_tick_phases(Time.get_ticks_msec())
	market_view.process(now)
	rivals.process(now)
	loot_orbs.process(now)
	pact_view.process(now)
	online_ui.refresh_indicator()
	for v in views.values():
		_animate(v, now)
	for v in rival_views.values():
		_animate(v, now)
	for v in fighters.values():
		_animate(v, now)
	var still := []
	for v in leaving:
		_animate(v, now)
		if v.get("gone", false):
			v.root.queue_free()
		else:
			still.append(v)
	leaving = still
	_update_effects(now)
	_update_camera(_delta, now)
	_update_highlights(now)
	floats = floats.filter(func(f): return now - f.t0 < f.dur)
	toast.modulate.a = clampf((toast_until - now) / 300.0, 0.0, 1.0)
	toast_prev.modulate.a = clampf((toast_prev_until - now) / 300.0, 0.0, 1.0)
	var gk := clampf((now - gold_pop_t0) / 1600.0, 0.0, 1.0)
	gold_pop.modulate.a = 1.0 - gk * gk
	gold_pop.offset_top = -124 - 30 * gk
	gold_pop.offset_bottom = gold_pop.offset_top + 30
	banner.modulate.a = 0.0 if result_panel.visible else clampf((banner_until - now) / 400.0, 0.0, 1.0)   # L3: nu dublează panoul de rezultat
	var warn := free_slot_warning()   # L5 §4.8: „Tablă 2/3” pulsează GOLD; în ultimele 5 s, și în B
	board_label.add_theme_color_override("font_color", TEXT.lerp(GOLD, 0.5 + 0.5 * sin(now / 190.0)) if warn > 0 else TEXT)
	if warn > 0 and state.phase == "planning" and free_warned != int(state.round):
		var left := _seconds_left(now)
		if left >= 0 and left <= 5:
			free_warned = int(state.round)
			_warn_free_slots()
	if card_fx != null:
		card_fx.queue_redraw()
	var peek := card_hover if card_hover >= 0 and not dragging and now - card_hover_t0 >= SHEET_DELAY else -1
	if peek != card_peek:
		card_peek = peek
		_refresh_shop_previews()
	_update_tooltip()
	_tick_hints(now)
	_refresh_phase_bar(now)
	_refresh_sell_zone()
	overlay.queue_redraw()


func _tint(m: Material, base: Color, color: Color, energy: float, mix: float) -> void:
	Toon.param(m, "base", base)
	Toon.param(m, "glow_col", color)
	Toon.param(m, "glow", energy)
	Toon.param(m, "glow_mix", mix)


## Puls la plasare: inelul din shaderul hexagonului (în Low nu se desenează, `hex.gdshader`).
func _pulse_slot(zone: String, slot: int) -> void:
	var m: Material = null
	if zone == "board":
		m = tiles[Logic.side_size + slot].mat
	elif zone == "bench" and slot >= 0 and slot < pads.size():
		m = pads[slot].mat
	if m != null:
		Toon.param(m, "pulse_t0", Time.get_ticks_msec() / 1000.0)


func _update_highlights(now: float) -> void:
	var bench_only := _live_combat()   # T9: în luptă se evidențiază doar banca, tabla rămâne blocată
	var placing: bool = selected != null and (_editing_board() or bench_only)
	var hs = hover_slot if (placing or (hover == null and _editing_board() and fighters.is_empty())) else null
	if bench_only and hs != null and hs.zone != "bench":
		hs = null
	for tile in tiles.size():
		var t: Dictionary = tiles[tile]
		var m: Material = t.mat
		var mine := tile >= Logic.side_size and not bench_only
		var slot := tile - Logic.side_size
		_tint(m, t.base, Color.BLACK, 0.0, 0.0)
		Toon.param(m, "valid", 1.0 if (placing and mine) else 0.0)
		if placing and mine:
			_tint(m, t.base, Color(0.3, 0.75, 0.55), 0.04, 0.07)   # ținte valide, discret
		if placing and mine and selected.zone == "board" and selected.slot == slot:
			_tint(m, t.base, GOLD, 0.35, 0.45)
		if hs != null and ((hs.zone == "board" and mine and hs.slot == slot) or (hs.zone == "enemy" and hs.slot == tile)):
			if hs.zone == "enemy":
				_tint(m, t.base, BAD, 0.35 if placing else 0.08, 0.35 if placing else 0.1)
			else:
				var occupied = _occupant("board", slot)
				var c := (Color(1.0, 0.72, 0.3) if occupied != null and not is_same(occupied, selected) else Color(0.4, 1.0, 0.62)) if placing else Color(0.8, 0.88, 1.0)
				_tint(m, t.base, c, (0.55 + 0.15 * sin(now / 120.0)) if placing else 0.1, 0.5 if placing else 0.15)
	for slot in pads.size():
		var p: Dictionary = pads[slot]
		var m: Material = p.mat
		_tint(m, p.base, Color.BLACK, 0.0, 0.0)
		Toon.param(m, "valid", 1.0 if placing else 0.0)
		if placing:
			_tint(m, p.base, Color(0.3, 0.75, 0.55), 0.04, 0.07)
			if selected.zone == "bench" and selected.slot == slot:
				_tint(m, p.base, GOLD, 0.35, 0.45)
		if hs != null and hs.zone == "bench" and hs.slot == slot:
			var occupied = _occupant("bench", slot)
			var c := (Color(1.0, 0.72, 0.3) if occupied != null and not is_same(occupied, selected) else Color(0.4, 1.0, 0.62)) if placing else Color(0.8, 0.88, 1.0)
			_tint(m, p.base, c, 0.6 if placing else 0.1, 0.5 if placing else 0.15)


# ───────────────────────── Bare și texte peste scenă ─────────────────────────

## Împinge un dreptunghi în sus până nu mai atinge niciunul dintre cele deja așezate.
func _free_rect(r: Rect2, placed: Array) -> Rect2:
	for guard in 24:
		var moved := false
		for q in placed:
			if r.intersects(q):
				r.position.y = q.position.y - r.size.y - 1.0
				moved = true
		if not moved:
			break
	return r


func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var now := float(Time.get_ticks_msec())
	var combat := not fighters.is_empty()
	var list := _pickable()

	# 0. Cursorul de tastatură: contur auriu pe hexagon sau pe locul din bancă.
	if kb_slot != null and _planning():
		var c := slot_pos(kb_slot.zone, kb_slot.slot)
		var ring := PackedVector2Array()
		for i in 7:
			var a := TAU * i / 6.0 + (PI / 6.0 if kb_slot.zone == "board" else 0.0)
			var rr := R * 0.95 if kb_slot.zone == "board" else 0.8
			ring.append(camera.unproject_position(c + Vector3(cos(a) * rr, 0.05, sin(a) * rr)))
		overlay.draw_polyline(ring, Color(0, 0, 0, 0.8), 6.0, true)
		overlay.draw_polyline(ring, Color(1.0, 0.9, 0.45, 0.6 + 0.4 * sin(now / 150.0)), 3.0, true)

	# 0b. L5 §4.10: copiile cardului de sub cursor pulsează pe hexagonul lor (și în Low: e desen 2D, nu shader).
	for v in card_copies():
		var c: Vector3 = v.root.position
		var board: bool = v.get("zone", "bench") == "board"
		var ring := PackedVector2Array()
		for i in 7:
			var a := TAU * i / 6.0 + (PI / 6.0 if board else 0.0)
			var rr := R * 0.95 if board else 0.8
			ring.append(camera.unproject_position(Vector3(c.x, 0.05, c.z) + Vector3(cos(a) * rr, 0, sin(a) * rr)))
		var pk := 0.5 + 0.5 * sin(now / 1200.0 * TAU)
		overlay.draw_polyline(ring, Color(0, 0, 0, 0.7), 6.0, true)
		overlay.draw_polyline(ring, Color(GOLD, 0.45 + 0.55 * pk), 3.0, true)

	# 1. Arce atacator → țintă (sub bare): cresc spre țintă, apoi un cerc marchează ținta.
	links = links.filter(func(l): return now - l.t0 < l.dur)
	for l in links:
		var k: float = (now - l.t0) / l.dur
		var a := camera.unproject_position(l.a.root.position + Vector3(0, l.a.height * 0.8, 0))
		var b := camera.unproject_position(l.b.root.position + Vector3(0, l.b.height * 0.8, 0))
		# Arcul se curbează perpendicular pe direcție (spre sus sau lateral), ca să nu se confunde
		# cu modelele chiar și când atacatorul și ținta stau unul deasupra celuilalt pe ecran.
		var dir0 := (b - a).normalized()
		var perp := Vector2(dir0.y, -dir0.x)
		if perp.y > 0.0:
			perp = -perp
		var mid := (a + b) / 2.0 + perp * maxf(26.0, a.distance_to(b) * 0.45)
		var reach := minf(1.0, k * 4.0)
		var pts := PackedVector2Array()
		for i in 13:
			var t := reach * i / 12.0
			pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
		var alpha := 1.0 - maxf(0.0, k - 0.5) * 2.0
		var col := Color(Color(l.color).lightened(0.25), alpha)
		overlay.draw_polyline(pts, Color(0, 0, 0, 0.8 * alpha), l.width + 4.0, true)
		overlay.draw_polyline(pts, col, l.width + 1.0, true)
		overlay.draw_polyline(pts, Color(1, 1, 1, 0.85 * alpha), 1.2, true)
		var tip := pts[12]
		var dir := (tip - pts[10]).normalized()
		var side := Vector2(-dir.y, dir.x)
		var arrow := PackedVector2Array([tip + dir * 4, tip - dir * 9 + side * 6, tip - dir * 9 - side * 6])
		overlay.draw_colored_polygon(arrow, Color(0, 0, 0, 0.75 * alpha))
		overlay.draw_colored_polygon(PackedVector2Array([tip + dir * 2, tip - dir * 7 + side * 4, tip - dir * 7 - side * 4]), col)
		if true:   # ținta: elipsă la picioare, de la primul cadru al loviturii
			var feet := camera.unproject_position(l.b.root.position)
			overlay.draw_set_transform(feet, 0.0, Vector2(1.0, 0.5))
			overlay.draw_arc(Vector2.ZERO, 24.0 + 6.0 * k, 0, TAU, 32, Color(0, 0, 0, 0.7 * alpha), 6.0, true)
			overlay.draw_arc(Vector2.ZERO, 24.0 + 6.0 * k, 0, TAU, 32, col, 3.5, true)
			overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 2. Bare: compacte, de mărime fixă pe ecran (G9; înainte scalate după distanță); cele apropiate de cameră se
	#    așază primele, iar cele din spate urcă puțin dacă s-ar suprapune, cu o linie spre capul unității.
	var items := []
	for v in list:
		if not v.root.visible or v.dead:
			continue
		var dropping := false
		for tw in v.tweens:
			if tw.kind == "drop" and now < tw.t0 + tw.dur:
				dropping = true
		if dropping:
			continue
		var head: Vector3 = v.root.position + Vector3(0, v.height * v.holder.scale.y + 0.25 + v.body.position.y, 0)
		if camera.is_position_behind(head):
			continue
		items.append({"v": v, "p": camera.unproject_position(head), "s": 1.0})
	if items.size() >= 14:   # L4: lupta cea mai aglomerată: barele se micșorează ca să nu se suprapună
		for it in items:
			it.s = 0.85
	items.sort_custom(func(x, y): return x.p.y > y.p.y)
	var placed: Array = []
	for it in items:
		var v: Dictionary = it.v
		var s: float = it.s
		var p: Vector2 = it.p
		var w := 46.0 * s
		var h := 6.0 * s
		var shown: Array = v.items
		var preview := _bar_item_preview(v)   # L2: cu un obiect ales sau tras peste unitate, rândul arată rezultatul
		if not preview.is_empty():
			shown = preview.items
		var group := Rect2(p.x - w / 2 - 12 * s, p.y - h - 9 * s, w + 24 * s, h + 9 * s + (5 * s if combat else 0.0) + (14 * s if not shown.is_empty() or not preview.is_empty() else 0.0))
		var g := _free_rect(group, placed)
		g.position.y = maxf(g.position.y, group.position.y - 3.0 * group.size.y)   # cel mult trei trepte: bara rămâne lângă cap
		placed.append(g)
		var dy := g.position.y - group.position.y
		var frame := Rect2(p.x - w / 2, p.y - h + dy, w, h)
		if dy < -3.0:
			overlay.draw_line(Vector2(p.x, frame.end.y + (4 * s if combat else 0.0)), p + Vector2(0, 4), Color(0, 0, 0, 0.55), 1.5)
		var team: Color = HOME if v.side == "home" else AWAY
		var cost_n := _view_cost(v)   # L1: rama barei = costul; umplerea = echipa
		overlay.draw_rect(frame.grow(2.5), CostColors.color(cost_n))
		overlay.draw_rect(frame.grow(1.0), Color(0.02, 0.03, 0.05, 0.95))
		var total := maxf(float(v.maxHp), float(v.hp + v.shield))
		var hp_w := w * clampf(float(v.hp) / total, 0, 1)
		overlay.draw_rect(Rect2(frame.position, Vector2(hp_w, h)), team)
		overlay.draw_rect(Rect2(frame.position, Vector2(hp_w, 1.5 * s)), team.lightened(0.35))
		if v.shield > 0:
			overlay.draw_rect(Rect2(frame.position + Vector2(hp_w, 0), Vector2(w * float(v.shield) / total, h)), Color(0.92, 0.96, 1.0))
		var x := 300.0   # liniuțe la fiecare 300 PV: comparabilitate între unități
		while x < float(v.maxHp):
			var tx := frame.position.x + w * x / total
			overlay.draw_line(Vector2(tx, frame.position.y), Vector2(tx, frame.end.y), Color(0, 0, 0, 0.55), 1.0)
			x += 300.0
		if combat:
			var mana_k := clampf(float(v.mana) / float(Logic.rules.mana.max), 0, 1)
			var mr := Rect2(frame.position + Vector2(0, h + 1.5), Vector2(w, 3.5 * s))
			overlay.draw_rect(mr, Color(0.02, 0.03, 0.05, 0.88))
			overlay.draw_rect(Rect2(mr.position, Vector2(w * mana_k, mr.size.y)), Color(0.55, 0.72, 1.0))
		_team_mark(Vector2(frame.end.x + 7 * s, frame.get_center().y), v.side, s)
		if Input.is_key_pressed(KEY_ALT):   # cifra costului, doar cât ții Alt (tabla rămâne curată)
			CostColors.draw_gem(overlay, Vector2(frame.position.x - 9 * s, frame.get_center().y), 6.0 * s, cost_n, font)
		for i in int(v.rank) + 1:   # rangul: stele deasupra barei (G9; înainte romburi)
			var c := Vector2(p.x - 5.5 * s * int(v.rank) + 11.0 * s * i, frame.position.y - 5.5 * s)
			_star(c, 4.6 * s, GOLD if v.rank > 0 else MUTED)
		# L2 (fișa §2.4): obiectele, 1–3 icoane de 10×10 la pasul 12, centrate, la 2 sub ramă (sub mană în luptă).
		var row_y := frame.end.y + 2.5 + (5 * s if combat else 0.0) + 2.0 * s
		for item_index in shown.size():
			var key: String = shown[item_index]
			var r := Rect2(p.x - (12.0 * shown.size() - 2.0) * s / 2.0 + item_index * 12.0 * s, row_y, 10 * s, 10 * s)
			var lit: bool = not preview.is_empty() and (item_index >= v.items.size() or key != v.items[item_index])
			overlay.draw_rect(r.grow(1.5), GOLD if lit else Color(0.02, 0.03, 0.05, 0.95))
			var tex := _item_icon(key)
			if tex != null:
				overlay.draw_texture_rect(tex, r, false)
			else:
				overlay.draw_rect(r, Color.html(Logic.item_def(key).color))
		if not preview.is_empty() and not preview.ok:   # unitatea plină: un X roșu peste rând
			var c := Vector2(p.x, row_y + 5 * s)
			overlay.draw_line(c + Vector2(-6, -6), c + Vector2(6, 6), BAD, 2.5)
			overlay.draw_line(c + Vector2(6, -6), c + Vector2(-6, 6), BAD, 2.5)

	# 3. Texte plutitoare, deasupra a tot: ocolesc barele și textele deja așezate (decalaj „lipicios”).
	if visited_id != 0:
		return
	for f in floats:
		var k: float = (now - f.t0) / f.dur
		var p: Vector2
		if f.view != null:
			var anchor: Vector3 = _chest(f.view) + Vector3(0, f.lift, 0)
			if camera.is_position_behind(anchor):
				continue
			p = camera.unproject_position(anchor)
		elif f.screen != null:
			p = f.screen
		else:
			if camera.is_position_behind(f.pos):
				continue
			p = camera.unproject_position(f.pos)
		p.y -= 28.0 * k
		var size: int = f.size
		var sw := font.get_string_size(f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var r := Rect2(p.x - sw / 2 - 2, p.y - size * 0.85, sw + 4, size * 0.95)
		# Locul se alege o singură dată (centru, dreapta, stânga, apoi un rând mai sus) și se păstrează,
		# ca textul să nu sară și să nu plece departe de țintă.
		var dx := r.size.x * 0.5 + 24.0
		var dh := r.size.y + 2.0
		var spots := [Vector2.ZERO, Vector2(dx, 0), Vector2(-dx, 0), Vector2(0, -dh), Vector2(dx, -dh), Vector2(-dx, -dh), Vector2(0, -2 * dh)]
		if f.get("spot") == null:
			f.spot = spots.size() - 1
			for i in spots.size():
				var hit := false
				for q in placed:
					if Rect2(r.position + spots[i], r.size).intersects(q):
						hit = true
						break
				if not hit:
					f.spot = i
					break
		var r2 := Rect2(r.position + spots[f.spot], r.size)
		placed.append(r2)
		var base := Vector2(r2.position.x + 2, r2.end.y - size * 0.12)
		var col := Color(f.color, clampf((1.0 - k) * 3.0, 0, 1))
		overlay.draw_string_outline(font, base, f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0, 0, 0, col.a * 0.9))
		overlay.draw_string(font, base, f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## Costul unității unei vederi: în luptă familia stă în `line`, în pregătire în `unit.line`.
func _view_cost(v: Dictionary) -> int:
	var line: String = v.line if v.has("line") else v.unit.line
	return Logic.line_cost(line)


## Stea cu cinci colțuri, cu contur închis (rangul de deasupra barei).
func _star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var outer := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + PI * i / 5.0
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
		outer.append(c + Vector2(cos(a), sin(a)) * (rr + 1.4))
	overlay.draw_colored_polygon(outer, Color(0.02, 0.03, 0.05, 0.9))
	overlay.draw_colored_polygon(pts, col)


## Marcajul de echipă, pe lângă culoare: triunghi (echipa ta) sau pătrat (adversar).
func _team_mark(c: Vector2, side: String, s := 1.0) -> void:
	var d := 5.0 * s
	var pts := PackedVector2Array([c + Vector2(0, -d), c + Vector2(d, d * 0.8), c + Vector2(-d, d * 0.8)]) if side == "home" 		else PackedVector2Array([c + Vector2(-d * 0.8, -d * 0.8), c + Vector2(d * 0.8, -d * 0.8), c + Vector2(d * 0.8, d * 0.8), c + Vector2(-d * 0.8, d * 0.8)])
	var big := PackedVector2Array()
	for q in pts:
		big.append(c + (q - c) * 1.45)
	overlay.draw_colored_polygon(big, Color(0.02, 0.03, 0.05, 0.9))
	overlay.draw_colored_polygon(pts, HOME if side == "home" else AWAY)


## Ținta curentă a unei unități în luptă: ultima lovită, dacă încă e vie; altfel cel mai apropiat inamic viu.
func _current_target(v: Dictionary):
	var best = null
	var last = fighters.get(v.get("target", ""))
	if last != null and not last.dead and last.hp > 0:
		return last
	for other in fighters.values():
		if other.side != v.side and not other.dead and other.hp > 0:
			if best == null or Logic.distance(int(v.tile), int(other.tile)) < Logic.distance(int(v.tile), int(best.tile)):
				best = other
	return best


func _fighter_name(f: Dictionary) -> String:
	return tr(Logic.describe({"line": f.line, "rank": f.rank}).name)


## „Val → Jar ×1,3 (avantaj)”: aceeași formă ca `Logic.matchup_text`, cu numele și verdictul traduse.
func _matchup_text(attack_type: String, defense_types: Array) -> String:
	var m := Logic.matchup(attack_type, defense_types)
	var names: Array = []
	for t in defense_types:
		names.append(tr(Logic.types[t].label))
	var text: String = "%s → %s %s (%s)" % [tr(Logic.types[attack_type].label), "/".join(names), Loc.num(Logic.format_multiplier(m.multiplier)), tr(m.verdict)]
	if defense_types.size() > 1:
		var factors: Array = []
		for p in m.parts:
			factors.append(Loc.num(Logic.format_multiplier(p.factor)))
		text += " = " + " · ".join(factors)
	return text


func _verdict(winner) -> String:
	return tr("Victorie" if winner == "home" else ("Înfrângere" if winner == "away" else "Remiză"))


func _type_names(list: Array) -> String:
	var names: Array = []
	for t in list:
		names.append(tr(Logic.types[t].label))
	return "/".join(names)


## Conținutul inspectorului: forma, tipurile, rolul, statisticile pe rang, abilitatea, obiectul și duelul de tipuri.
## Totul vine din date (specii, roluri, abilități, obiecte) și din tabelul de eficiență al simulării.
## `target_types`: tipurile țintei curente (în luptă); gol în pregătire.
func inspector_lines(line_key: String, rank: int, hp: int, max_hp: int, item, target_types: Array) -> Array:   # `item`: cheie, listă de chei sau null
	var spec: Dictionary = Logic.species[line_key]
	var d := Logic.describe({"line": line_key, "rank": rank})
	var trait_def: Dictionary = Logic.traits[d.role]
	var bonus: String = trait_def.description.replace(" pentru " + trait_def.plural, " cu 2 familii diferite")   # cheia românească; tr() o traduce la afișare
	var lines := [tr("%s  %s  (forma %d/%d)") % [tr(d.name), "★".repeat(rank + 1) + "☆".repeat(spec.forms.size() - rank - 1), rank + 1, spec.forms.size()],
		tr("Tip: %s · Rol: %s (%s) · cost %d") % [_type_names(d.types), tr(trait_def.label), tr(bonus), d.cost],
		tr("PV %d/%d · atac %d · putere %d · rază %d · cadență %d") % [hp, max_hp, d.attack, d.power, d.reach, d.cadence],
		tr("Pe rang:")]
	if RARITY.has(int(d.cost)):
		lines[0] += " · " + tr(RARITY[int(d.cost)])
	for r in spec.forms.size():
		var dr := Logic.describe({"line": line_key, "rank": r})
		lines.append(tr("  %s %s %s: PV %d · atac %d · putere %d%s") % ["▶" if r == rank else " ", "★".repeat(r + 1), tr(dr.name), dr.hp, dr.attack, dr.power,
			(" · " + _type_names(dr.types)) if dr.types != d.types else ""])
	var ability: Dictionary = Logic.abilities[d.effect]
	lines.append(tr("Abilitate: %s (%s) — %s") % [tr(d.move), tr(Logic.types[d.types[0]].label), tr(ability.description)])
	var held: Array = item if item is Array else ([] if item == null else [item])
	for key in held:
		var def: Dictionary = Logic.item_def(key)
		lines.append(tr("Obiect: %s — %s") % [tr(def.label), tr(def.description)])
	var attack_type: String = d.types[0]
	if not target_types.is_empty():
		lines.append(tr("Față de țintă: %s") % _matchup_text(attack_type, target_types))
	else:
		var off := Logic.offense_profile(attack_type)
		var parts: Array = []
		for key in ["strong", "weak", "immune"]:
			if not off[key].is_empty():
				parts.append(tr("%s contra %s") % [Loc.num(Logic.format_multiplier(Logic.type_multiplier(attack_type, [off[key][0]]))), _type_names(off[key])])
		lines.append(tr("%s atacă: %s") % [tr(Logic.types[attack_type].label), " · ".join(parts)])
	var defense := Logic.defense_profile(d.types)
	var weak: Array = []
	for t in defense.weak_to:
		weak.append("%s %s" % [tr(Logic.types[t].label), Loc.num(Logic.format_multiplier(Logic.type_multiplier(t, d.types)))])
	if not weak.is_empty():
		lines.append(tr("Slab la: %s") % ", ".join(weak))
	if not defense.immune_to.is_empty():
		lines.append(tr("Imun la: %s") % _type_names(defense.immune_to))
	return lines


## L5 §4.6: rândurile de sub abilitate (ținta, duelul de tipuri, slăbiciunile) din `inspector_lines`, fără antet,
## statistici, tabelul rangurilor și abilitate, pe care fișa le arată în părțile ei.
func _sheet_lines(line_key: String, rank: int, hp: int, max_hp: int, target_types: Array) -> Array:
	var all := inspector_lines(line_key, rank, hp, max_hp, null, target_types)
	return all.slice(5 + Logic.species[line_key].forms.size())


func _pin_valid() -> bool:
	if sheet_pin == null:
		return false
	var v: Dictionary = sheet_pin
	return not v.get("dead", false) and is_instance_valid(v.get("root")) and v.root.is_inside_tree() and v.root.visible \
		and (views.values().has(v) or fighters.values().has(v) or rival_views.values().has(v))


## Ce arată fișa acum: unitatea de sub cursor, cea fixată sau oferta de Târg de sub cursor; {} dacă nimic.
func _sheet_data() -> Dictionary:
	var v = hover if not dragging else null
	if v != null and not fighters.is_empty() and not v.has("id"):
		v = null
	var pinned := false
	if (v == null or v.dead) and _pin_valid():
		v = sheet_pin
		pinned = true
	if v == null or v.dead:
		if market_view.active and market_view.hover_index >= 0 and state.get("market") != null:
			var o: Dictionary = state.market.offers[market_view.hover_index]
			var spec: Dictionary = Logic.species[o.line]
			return {"key": "m%d" % market_view.hover_index, "line": o.line, "rank": 0, "side": "", "items": [o.component],
				"lines": [], "foot": tr("preț %d ●") % int(spec.cost), "counts": synergy_panel._counts}
		return {}
	var line_key := ""
	var target = null
	if not v.has("id"):   # vedere de pregătire: fără luptă, sau banca în luptă (A3: și o fișă fixată atunci)
		line_key = v.unit.line
	else:
		for actor in state.battle.actors:
			if actor.id == v.id:
				line_key = actor.line
		target = _current_target(v)
	if line_key == "":
		return {}
	if Logic.is_monster(line_key):   # A5: fișa monstrului: nume, PV, atac, abilitate, „Monstru · nu se cumpără”, fără sinergii
		var mlines: Array = [tr("Țintă curentă: %s") % _fighter_name(target)] if target != null else []
		return {"key": "u%s" % str(v.id), "line": line_key, "rank": 0, "stage": Logic.contest_round(state.round).stage,
			"hp": int(v.hp), "max_hp": int(v.maxHp), "side": v.side, "items": [], "lines": mlines,
			"foot": tr("Monstru · nu se cumpără"), "counts": {}, "instant": pinned}
	var lines := _sheet_lines(line_key, int(v.rank), int(v.hp), int(v.maxHp), target.types if target != null else [])
	var instant := pinned
	if Logic.v1_active and item_pick >= 0 and item_pick < state.bag.size() and v.has("unit") and fighters.is_empty() and v.side == "home":
		lines.push_front(_equip_preview_text(v.unit, state.bag[item_pick]))
		instant = true   # previzualizarea obiectului tras sau ales apare imediat (L2)
	if target != null:
		lines.push_front(tr("Țintă curentă: %s") % _fighter_name(target))
	var foot := ""
	if v.has("unit") and v.side == "home" and ((fighters.is_empty() and _editing_board()) or (_live_combat() and v.get("zone") == "bench")):
		foot = tr("Vinde · +%d ● (E sau trage pe magazin)") % Logic.sell_value(v.unit)
	if state.has("pool") and state.pool.has(line_key):
		foot += ("  ·  " if foot != "" else "") + tr("stoc %d/%d") % [state.pool[line_key], Logic.line_total(line_key)]
	var key := "u%s" % str(v.id if v.has("id") else v.unit.id)
	return {"key": key, "line": line_key, "rank": int(v.rank), "hp": int(v.hp), "max_hp": int(v.maxHp), "side": v.side,
		"items": v.items if v.has("items") else Logic.unit_items({"item": v.get("item")}), "lines": lines, "foot": foot,
		"counts": synergy_panel._counts, "instant": instant}


## L5 §4.6: fișa din zona H apare după 500 ms de hover (imediat când e fixată sau când previzualizează un obiect)
## și se reconstruiește doar când i se schimbă conținutul. Cât e vizibilă, ascunde detaliile ofertei din aceeași zonă.
func _update_tooltip() -> void:
	var now := float(Time.get_ticks_msec())
	var data := _sheet_data()
	var key: String = data.get("key", "")
	if key != sheet_key:
		sheet_key = key
		sheet_t0 = now
	var show: bool = not data.is_empty() and (data.get("instant", false) or now - sheet_t0 >= SHEET_DELAY)
	if not data.is_empty():
		var sig := JSON.stringify([data.line, data.rank, data.get("hp", 0), data.get("max_hp", 0), data.side, data.items, data.lines,
			data.foot, data.counts, TranslationServer.get_locale()])
		if sig != sheet_sig:   # conținutul e gata și înainte de întârziere; doar panoul așteaptă
			sheet_sig = sig
			unit_sheet.fill(data)
			_fill_tooltip_items(data.items)
	if show:
		unit_sheet.place()
	tooltip.visible = show
	var offer_shown := _offer_shown_slot() >= 0
	if offer_panel.visible != (offer_shown and not show):
		offer_panel.visible = offer_shown and not show


# ───────────────────────── Interfață 2D ─────────────────────────

func _sb(bg: Color, border: Color, width := 1, radius := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


var _icon_cache := {}


## Icon SVG din game/ui/icons (generat de tools/generate_ui_icons.py); null dacă lipsește.
func _icon(name: String) -> Texture2D:
	if not _icon_cache.has(name):
		var path := "res://ui/icons/%s.svg" % name
		_icon_cache[name] = load(path) if ResourceLoader.exists(path) else null
	return _icon_cache[name]


## Un buton doar cu icon (L3: Setări, lacătul): iconul umple butonul, cu 5 de margine, indiferent de marginile temei.
func _button_glyph(b: Button, icon_name: String) -> void:
	var g: TextureRect = b.get_node_or_null("Glyph")
	if g == null:
		g = TextureRect.new()
		g.name = "Glyph"
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		g.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		b.add_child(g)
		_place_ctrl(g, Vector4(0, 0, 1, 1), Vector4(5, 5, -5, -5))
	g.texture = _icon(icon_name)


func _icon_rect(name: String, size: int) -> TextureRect:
	var t := TextureRect.new()
	t.texture = _icon(name)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.custom_minimum_size = Vector2(size, size)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	return t


func _label_node(text: String, size := 15, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _place_ctrl(c: Control, anchors: Vector4, offsets: Vector4) -> void:
	c.anchor_left = anchors.x
	c.anchor_top = anchors.y
	c.anchor_right = anchors.z
	c.anchor_bottom = anchors.w
	c.offset_left = offsets.x
	c.offset_top = offsets.y
	c.offset_right = offsets.z
	c.offset_bottom = offsets.w


func _panel(anchors: Vector4, offsets: Vector4) -> PanelContainer:
	var p := PanelContainer.new()
	_place_ctrl(p, anchors, offsets)
	ui.add_child(p)
	return p


func _button(text: String, cb: Callable, size := 14) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(func(): sfx.play("ui"); cb.call())
	return b


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.theme = load("res://ui/theme.tres")   # construită de tools/build_theme.gd (G6): font, panouri 9-slice, butoane, tooltipuri
	layer.add_child(ui)
	# Vigneta (G9, Medium/High): marginile ecranului ușor întunecate, sub bare și panouri.
	var vg := Gradient.new()
	vg.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	vg.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0.02, 0.03, 0.06, 0.42)])
	var vtex := GradientTexture2D.new()
	vtex.gradient = vg
	vtex.fill = GradientTexture2D.FILL_RADIAL
	vtex.fill_from = Vector2(0.5, 0.5)
	vtex.fill_to = Vector2(1.0, 1.0)
	vtex.width = 256
	vtex.height = 256
	vignette = TextureRect.new()
	vignette.texture = vtex
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.visible = false
	ui.add_child(vignette)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	ui.add_child(overlay)

	# Sus (L3, zona A): etapa, faza într-un cuvânt, secundele, ajutorul și Setările. Adversarul și starea sunt în sfatul fazei.
	top_bar = _panel(Vector4(0.5, 0, 0.5, 0), Vector4(-220, 6, 220, 50))
	top_bar.name = "TopBar"
	top_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var top_col := VBoxContainer.new()
	top_col.add_theme_constant_override("separation", 2)
	top_bar.add_child(top_col)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_col.add_child(top_row)
	stage_label = _label_node("2-1", 22, GOLD)
	stage_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(stage_label)
	timeline = Widgets.Timeline.new()   # L5 §4.1: rundele etapei, cu iconul tipului
	timeline.name = "StageTimeline"
	top_row.add_child(timeline)
	phase_label = _label_node("", 15)
	phase_label.name = "PhaseLabel"
	phase_label.custom_minimum_size.x = 100
	phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	phase_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	phase_label.mouse_filter = Control.MOUSE_FILTER_STOP
	top_row.add_child(phase_label)
	time_label = _label_node("", 15, MUTED)
	time_label.custom_minimum_size.x = 36
	time_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(time_label)
	btn_help = _button("?", _toggle_help, 15)
	btn_help.name = "HelpButton"
	btn_help.custom_minimum_size = Vector2(28, 28)
	btn_help.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(btn_help)
	btn_settings = _button("", _toggle_settings, 12)
	btn_settings.name = "SettingsButton"
	_button_glyph(btn_settings, "ui_gear")
	btn_settings.custom_minimum_size = Vector2(28, 28)
	btn_settings.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(btn_settings)
	phase_bar = Widgets.PhaseBar.new()   # L5 §4.2: pe marginea de jos a panoului, pe toată lățimea
	phase_bar.name = "PhaseBar"
	top_col.add_child(phase_bar)

	# Dreapta (L3, zona E): un rând de 34 pe jucător (disc, bara PV, seria, PV); numele, stilul și nivelul sunt în sfat.
	players_panel = _panel(Vector4(1, 0, 1, 0), Vector4(-176, 6, -8, 40))
	players_panel.name = "PlayersPanel"
	players_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	players_box = VBoxContainer.new()
	players_box.add_theme_constant_override("separation", 2)
	players_panel.add_child(players_box)

	# Stânga jos, lângă bancă (L2, zona D): grila obiectelor neechipate, cu fila „Rețete · R” deasupra.
	inventory_panel = _panel(Vector4(0, 1, 0, 1), Vector4(8, -256, 176, -128))
	inventory_panel.name = "ItemTray"
	var tray_sb := _sb(Color(0.065, 0.085, 0.115, 0.92), Color(0.2, 0.26, 0.34), 1, 6)
	tray_sb.set_content_margin_all(7)
	inventory_panel.add_theme_stylebox_override("panel", tray_sb)
	inventory_scroll = ScrollContainer.new()   # peste 12 obiecte (3 rânduri) grila derulează cu rotița
	inventory_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inventory_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	inventory_panel.add_child(inventory_scroll)
	items_box = GridContainer.new()
	items_box.columns = 4
	items_box.add_theme_constant_override("h_separation", 6)
	items_box.add_theme_constant_override("v_separation", 6)
	inventory_scroll.add_child(items_box)
	items_box.minimum_size_changed.connect(_layout_left, CONNECT_DEFERRED)
	recipes_tab = _button(tr("Rețete · R"), _toggle_recipes, 12)
	recipes_tab.name = "RecipesButton"
	recipes_tab.custom_minimum_size = Vector2(90, 22)
	recipes_tab.tooltip_text = tr("Rețete")
	_place_ctrl(recipes_tab, Vector4(0, 1, 0, 1), Vector4(86, -282, 176, -260))
	ui.add_child(recipes_tab)

	# Jos (L3, zona F): economie (F1), magazinul (F2) și lupta (F3). Tastele sunt în sfaturi și în ajutor (F1).
	shop_panel = _panel(Vector4(0, 1, 1, 1), Vector4(8, -120, -8, -8))
	shop_panel.name = "ShopPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	shop_panel.add_child(row)
	var econ := VBoxContainer.new()
	econ.custom_minimum_size = Vector2(228, 0)
	econ.add_theme_constant_override("separation", 3)
	row.add_child(econ)
	var econ_top := HBoxContainer.new()   # rândul 1: aurul, seria, locurile de pe tablă
	econ_top.add_theme_constant_override("separation", 10)
	econ.add_child(econ_top)
	gold_label = _label_node("", 24, GOLD)
	econ_top.add_child(gold_label)
	interest_coins = Widgets.InterestCoins.new()   # L5 §4.3: dobânda la vedere, lângă aur
	interest_coins.name = "InterestCoins"
	econ_top.add_child(interest_coins)
	streak_row = HBoxContainer.new()
	streak_row.add_theme_constant_override("separation", 3)
	streak_row.mouse_filter = Control.MOUSE_FILTER_STOP
	streak_icon = StreakIcon.new(20.0)
	streak_row.add_child(streak_icon)
	streak_label = _label_node("", 15, GOLD)
	streak_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	streak_row.add_child(streak_label)
	streak_row.visible = false
	econ_top.add_child(streak_row)
	board_label = _label_node("", 15)
	board_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	board_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	econ_top.add_child(board_label)
	var xp_row := HBoxContainer.new()   # rândul 2: nivelul și bara XP; hover deschide caseta cu cotele
	xp_row.add_theme_constant_override("separation", 6)
	econ.add_child(xp_row)
	level_label = _label_node("", 15)
	level_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp_row.add_child(level_label)
	xp_bar = ProgressBar.new()
	xp_bar.show_percentage = false
	xp_bar.custom_minimum_size = Vector2(110, 8)
	xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	xp_row.add_child(xp_bar)
	xp_label = _label_node("", 12, MUTED)
	xp_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp_row.add_child(xp_label)
	var btns := HBoxContainer.new()   # rândul 3: XP, reroll, lacăt (icon + preț)
	btns.add_theme_constant_override("separation", 6)
	econ.add_child(btns)
	btn_xp = _button("", act_xp, 13)
	btn_xp.icon = _icon("ui_xp")
	btn_reroll = _button("", act_reroll, 13)
	btn_reroll.icon = _icon("ui_reroll")
	btn_lock = _button("", act_lock, 13)
	_button_glyph(btn_lock, "ui_unlock")
	for b in [btn_xp, btn_reroll, btn_lock]:
		b.expand_icon = true
		b.custom_minimum_size = Vector2(72 if b != btn_lock else 30, 30)
		b.add_theme_constant_override("icon_max_width", 18)
		btns.add_child(b)
	for c in [level_label, xp_bar, btn_xp]:
		c.mouse_entered.connect(func(): xp_hover = true; _refresh_shop_previews())
		c.mouse_exited.connect(func(): xp_hover = false; _refresh_shop_previews())
	econ_reason = _label_node("", 11, BAD)   # L3: nu se mai arată; motivele sunt în sfaturile butoanelor și în B la încercare
	econ_reason.visible = false
	econ.add_child(econ_reason)
	odds_label = _label_node("", 11, MUTED)   # L3: cotele sunt în sfatul nivelului și în caseta XP (hover)
	odds_label.visible = false
	econ.add_child(odds_label)
	card_row = HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 8)
	card_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(card_row)
	for i in Logic.rules.shopSize:
		cards.append(_make_card(i, card_row))
	_build_shop_previews()
	sell_zone = PanelContainer.new()   # L5 §4.4: zona „Vinde · +N●”, peste magazin, doar cât tragi o unitate
	sell_zone.name = "SellZone"
	sell_zone.mouse_filter = Control.MOUSE_FILTER_STOP   # acoperă cardurile: fără sfatul și fișa lor cât tragi
	sell_label = _label_node("", 20, TEXT)
	sell_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sell_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sell_label.add_theme_constant_override("outline_size", 6)
	sell_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	sell_zone.add_child(sell_label)
	sell_zone.visible = false
	btn_fight = _button(tr("LUPTĂ") + "\n" + tr("Spațiu"), act_fight, 18)
	btn_fight.custom_minimum_size = Vector2(148, 0)
	btn_fight.add_theme_stylebox_override("normal", _sb(Color(0.42, 0.17, 0.14), Color(0.9, 0.42, 0.32), 2))
	btn_fight.add_theme_stylebox_override("hover", _sb(Color(0.55, 0.22, 0.17), Color(1.0, 0.6, 0.45), 2))
	row.add_child(btn_fight)
	fight_ctl = VBoxContainer.new()   # F3 în luptă: Viteză și Sari, în locul butonului LUPTĂ
	fight_ctl.name = "FightControls"
	fight_ctl.custom_minimum_size = Vector2(148, 0)
	fight_ctl.add_theme_constant_override("separation", 6)
	fight_ctl.visible = false
	row.add_child(fight_ctl)
	btn_speed = _button("", act_speed, 14)
	btn_skip = _button("Sari lupta · S", act_skip, 14)
	for b in [btn_speed, btn_skip]:
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		fight_ctl.add_child(b)
	for i in cards.size():
		var buy: Button = cards[i].btn
		var next_buy: Button = cards[i + 1].btn if i + 1 < cards.size() else btn_fight
		buy.focus_next = buy.get_path_to(next_buy)
	_build_scout_panel()
	synergy_panel = SynergyPanel.new()
	synergy_panel.build(ui, 6.0)
	ui.resized.connect(_layout_left)
	recipe_panel = RecipePanel.new()
	recipe_panel.build(ui)
	fight_reason = _label_node("", 11, Color(1.0, 0.85, 0.7))
	fight_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place_ctrl(fight_reason, Vector4(0, 1, 1, 1), Vector4(4, -22, -4, -4))
	btn_fight.add_child(fight_reason)
	ui.add_child(sell_zone)

	gold_pop = _label_node("", 22, GOLD)   # venitul urcă din dreptul aurului, deasupra HUD-ului
	gold_pop.add_theme_constant_override("outline_size", 6)
	gold_pop.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_place_ctrl(gold_pop, Vector4(0, 1, 0, 1), Vector4(20, -124, 140, -94))
	ui.add_child(gold_pop)
	# L3, zona B: cel mult două rânduri de notificări sub bara de sus; un mesaj nou împinge rândul vechi în sus.
	toast_prev = _label_node("", 15)
	toast = _label_node("", 15)
	for t in [toast_prev, toast]:
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.add_theme_constant_override("outline_size", 6)
		t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		t.modulate.a = 0.0
		ui.add_child(t)
	toast_prev.name = "NoticeOld"
	toast.name = "Notice"
	_place_ctrl(toast_prev, Vector4(0.5, 0, 0.5, 0), Vector4(-260, 56, 260, 78))
	_place_ctrl(toast, Vector4(0.5, 0, 0.5, 0), Vector4(-260, 80, 260, 104))
	banner = _label_node("", 34, TEXT)   # doar la schimbarea fazei, sub notificări
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_constant_override("outline_size", 10)
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_place_ctrl(banner, Vector4(0.5, 0, 0.5, 0), Vector4(-420, 110, 420, 156))
	ui.add_child(banner)

	result_panel = _panel(Vector4(0.5, 0, 0.5, 0), Vector4(-220, 110, 220, 110))   # L5: 440 lățime, centru-sus (fișa L0)
	result_panel.add_theme_stylebox_override("panel", _sb(Color(0.06, 0.08, 0.11, 0.96), GOLD, 2, 10))
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 10)
	result_panel.add_child(rbox)
	result_title = _label_node("", 28)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rbox.add_child(result_title)
	result_text = _label_node("", 15)
	result_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_text.custom_minimum_size.x = 408
	rbox.add_child(result_text)
	reward_box = HBoxContainer.new()
	reward_box.add_theme_constant_override("separation", 8)
	reward_box.alignment = BoxContainer.ALIGNMENT_CENTER
	rbox.add_child(reward_box)
	btn_summary = _button("", _toggle_battle_summary)
	rbox.add_child(btn_summary)
	summary_box = VBoxContainer.new()
	summary_box.add_theme_constant_override("separation", 4)
	rbox.add_child(summary_box)
	summary_elimination = _label_node("", 14)
	summary_box.add_child(summary_elimination)
	summary_box.add_child(_label_node("Daune efective · PV pierdute de ținte", 13, MUTED))
	var headings := HBoxContainer.new()
	headings.add_theme_constant_override("separation", 20)
	summary_box.add_child(headings)
	summary_scroll = ScrollContainer.new()
	summary_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	summary_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	summary_scroll.focus_mode = Control.FOCUS_ALL
	summary_box.add_child(summary_scroll)
	var teams := HBoxContainer.new()
	teams.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	teams.add_theme_constant_override("separation", 20)
	summary_scroll.add_child(teams)
	for side in ["home", "away"]:
		var title := _label_node("▲ Echipa ta" if side == "home" else "■ Adversari", 13,
			HOME.lightened(0.4) if side == "home" else AWAY.lightened(0.4))
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		headings.add_child(title)
		var team_box := VBoxContainer.new()
		team_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		team_box.add_theme_constant_override("separation", 2)
		teams.add_child(team_box)
		summary_teams[side] = team_box
	summary_box.hide()
	btn_continue = _button("", act_continue, 16)
	rbox.add_child(btn_continue)
	result_panel.visible = false

	unit_sheet = UnitSheet.new().build(self, "UnitSheet")   # L5 §4.6: fișa din zona H; înlocuiește sfatul text de lângă cursor
	tooltip = unit_sheet.panel
	tooltip_label = unit_sheet.body
	tooltip_items = unit_sheet.items
	ui.add_child(tooltip)
	item_ghost = TextureRect.new()   # L2: obiectul tras urmează cursorul, peste tablă și panouri
	item_ghost.name = "ItemGhost"
	item_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item_ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item_ghost.size = Vector2(ITEM_CELL, ITEM_CELL)
	item_ghost.modulate = Color(1, 1, 1, 0.85)
	item_ghost.visible = false
	ui.add_child(item_ghost)
	card_fx = Control.new()   # L5 §4.10: peste HUD; rama pulsantă a cardului care îți dă o stea
	card_fx.name = "CardPulse"
	card_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	card_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_fx.draw.connect(_draw_card_pulse)
	ui.add_child(card_fx)
	_build_settings()
	_build_help()
	_build_hints()
	online_ui = OnlineUI.new()
	online_ui.setup(self)


## L3: clicul pe card cumpără (și Enter, cu focus); clicul dreapta deschide detaliile ofertei. Cardul de necumpărat
## e dezactivat, dar clicul dreapta îl inspectează în continuare. Prețul stă jos, la dreapta; stocul e în detalii.
func _make_card(i: int, parent: Control) -> Dictionary:
	var card := VBoxContainer.new()
	card.custom_minimum_size.x = 164
	card.add_theme_constant_override("separation", 2)
	parent.add_child(card)
	var b := _button("", act_buy.bind(i))
	b.name = "Card%d" % i
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			_select_offer(i)
			b.accept_event())
	b.mouse_entered.connect(_on_card_hover.bind(i, true))   # L5: fișa (§4.6), sinergiile (§4.9), evoluția (§4.10)
	b.mouse_exited.connect(_on_card_hover.bind(i, false))
	card.add_child(b)
	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 4)
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var outer := VBoxContainer.new()
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_theme_constant_override("separation", 1)
	_place_ctrl(outer, Vector4(0, 0, 1, 1), Vector4(8, 9, -6, -4))
	b.add_child(outer)
	outer.add_child(hb)
	var portrait := TextureRect.new()   # portretul familiei, randat din model la pornire (G6)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.custom_minimum_size = Vector2(46, 46)
	portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hb.add_child(portrait)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", -1)
	hb.add_child(box)
	var title := _label_node("", 15)
	title.clip_text = true
	box.add_child(title)
	var sub_row := HBoxContainer.new()
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_theme_constant_override("separation", 3)
	box.add_child(sub_row)
	var elem_icons := HBoxContainer.new()
	elem_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(elem_icons)
	var sub := _label_node("", 12, MUTED)
	sub.clip_text = true
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_row.add_child(sub)
	var mid := HBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_theme_constant_override("separation", 3)
	box.add_child(mid)
	var role_icon := TextureRect.new()
	role_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	role_icon.custom_minimum_size = Vector2(15, 15)
	role_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	role_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mid.add_child(role_icon)
	var role := _label_node("", 12, MUTED)
	role.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(role)
	role.clip_text = true
	var bottom := HBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_theme_constant_override("separation", 4)
	outer.add_child(bottom)
	var gem := CostGem.new()   # costul și ca cifră (regula comună 5)
	gem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(gem)
	var rarity := _label_node("", 11)
	rarity.hide()
	bottom.add_child(rarity)
	var badge := _label_node("★", 12, GOLD)   # cumpărarea completează o evoluție
	bottom.add_child(badge)
	var why := _label_node("", 11, BAD)   # motivul pentru care oferta nu se poate cumpăra
	bottom.add_child(why)
	var price := _label_node("", 13, GOLD)
	price.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom.add_child(price)
	return {"select": b, "btn": b, "gem": gem, "name": title, "sub": sub, "role": role, "price": price,
		"portrait": portrait, "role_icon": role_icon, "elem_icons": elem_icons,
		"rarity": rarity, "badge": badge, "why": why}


func _build_shop_previews() -> void:
	xp_preview = _panel(Vector4(0, 1, 0, 1), Vector4(10, SHOP_PREVIEW_Y, 306, SHOP_PREVIEW_Y))
	xp_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	xp_forecast = RichTextLabel.new()
	xp_forecast.name = "LevelOdds"
	xp_forecast.bbcode_enabled = true
	xp_forecast.fit_content = true
	xp_forecast.autowrap_mode = TextServer.AUTOWRAP_OFF
	xp_forecast.scroll_active = false
	xp_forecast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	xp_forecast.add_theme_font_size_override("normal_font_size", 13)
	xp_forecast.add_theme_color_override("default_color", TEXT)
	xp_preview.add_child(xp_forecast)
	xp_preview.minimum_size_changed.connect(_fit_shop_preview.bind(xp_preview), CONNECT_DEFERRED)

	offer_sheet = UnitSheet.new().build(self, "OfferSheet", true)   # L5 §4.6: detaliile ofertei, în aceeași zonă H
	offer_panel = offer_sheet.panel
	offer_title = offer_sheet.name_label
	offer_progress = offer_sheet.progress
	offer_stats = offer_sheet.ability_desc
	offer_sheet.close_btn.pressed.connect(_close_offer)
	offer_sheet.close_btn.tooltip_text = "Esc"
	ui.add_child(offer_panel)


## Zona D (L3): grila obiectelor stă lipită deasupra HUD-ului (jos la −128) și crește în sus cu rândurile (1–3, apoi
## derulează); fila „Rețete · R” e deasupra ei. Sinergiile (zona C) stau separat, în stânga sus, cu plafonul lor.
func _layout_left() -> void:
	if ui == null or items_box == null:
		return
	var rows := clampi(ceili(items_box.get_child_count() / 4.0), 1, 3)
	var grid_h := rows * (ITEM_CELL + 6.0) - 6.0
	inventory_scroll.custom_minimum_size = Vector2(4 * (ITEM_CELL + 6.0) - 6.0, grid_h)
	inventory_panel.offset_bottom = -128.0
	inventory_panel.offset_top = -128.0 - grid_h - 14.0
	inventory_panel.size.y = 0.0
	var tab_h := maxf(22.0, recipes_tab.get_combined_minimum_size().y)
	recipes_tab.offset_bottom = inventory_panel.offset_top - 4.0
	recipes_tab.offset_top = recipes_tab.offset_bottom - tab_h


func _fit_shop_preview(panel: PanelContainer) -> void:
	var height := panel.get_combined_minimum_size().y
	panel.size.y = height
	panel.position.y = ui.size.y + SHOP_PREVIEW_Y - height


func _select_offer(slot: int) -> void:
	if not _offer_allowed() or state.shop[slot] == null:
		return
	offer_slot = -1 if offer_slot == slot else slot
	_refresh_ui()


func _close_offer() -> void:
	offer_slot = -1
	_refresh_ui()


func _bb_escape(t: String) -> String:
	return t.replace("[", "[lb]")


## L5 §4.5: aceleași cote ca `_shop_odds_text`, fiecare cost scris în culoarea lui (L1); cifra rămâne semnul principal.
func _shop_odds_bb(weights: Array) -> String:
	var parts := PackedStringArray()
	for i in weights.size():
		parts.append("[color=#%s]%d: %d%%[/color]" % [CostColors.color(i + 1).to_html(false), i + 1, weights[i]])
	return " · ".join(parts)


func _shop_odds_text(weights: Array) -> String:
	var parts := PackedStringArray()
	for i in weights.size():
		parts.append("%d: %d%%" % [i + 1, weights[i]])
	return " · ".join(parts)


func _refresh_shop_previews() -> void:
	var own_planning := _editing_board()
	xp_preview.visible = own_planning and xp_hover   # L3: doar la hover pe nivel, bara XP sau butonul XP
	if not _offer_allowed():
		offer_slot = -1
	if own_planning:
		var next := Logic.next_level_purchase(state)
		var level: int = state.level
		var current_odds: Array = Logic.rules.shopOdds[str(level)]
		var xp_lines := []
		if next.is_empty():
			xp_lines.append(tr("Nivel maxim · %d locuri pe tablă") % level)
		else:
			xp_lines.append(tr("Nivelul %d · %d aur") % [next.level, next.gold])
			xp_lines.append(tr("Locuri pe tablă %d → %d") % [level, next.level])
			if state.gold < next.gold:
				xp_lines.append(tr("Mai trebuie %d aur pentru nivel.") % (next.gold - state.gold))
		for i in xp_lines.size():
			xp_lines[i] = _bb_escape(xp_lines[i])
		xp_lines.append("[color=#%s]%s[/color]" % [MUTED.to_html(false), _bb_escape(tr("Șanse la oferte noi · după cost"))])
		xp_lines.append(_bb_escape(tr("Nv. %d · %s") % [level, "@@"]).replace("@@", _shop_odds_bb(current_odds)))
		if not next.is_empty():
			xp_lines.append(_bb_escape(tr("Nv. %d · %s") % [next.level, "@@"]).replace("@@", _shop_odds_bb(Logic.rules.shopOdds[str(next.level)])))
		xp_forecast.text = "\n".join(xp_lines)

	if offer_slot >= 0 and state.shop[offer_slot] == null:
		offer_slot = -1
	var slot := _offer_shown_slot()
	offer_panel.visible = slot >= 0 and not tooltip.visible
	if slot < 0:
		return
	var line: String = state.shop[slot]
	var preview := Logic.offer_evolution(state, line)
	var copies: int = Logic.rules.copiesToEvolve
	var copy_text := tr("Copii ★ deținute · %d/%d") % [preview.owned, copies]
	var outcome: String
	if preview.rank > 0:
		var evolved := Logic.describe({"line": line, "rank": preview.rank})
		outcome = tr("Achiziția completează evoluția în %s %s.") % [tr(evolved.name), "★".repeat(preview.rank + 1)]
	else:
		outcome = tr("După achiziție · %d/%d copii ★") % [preview.owned + 1, copies]
	var details := [copy_text, outcome]
	var why := buy_block_reason(slot)
	if why != "":
		details.append(why)
	elif state.bench.find(null) < 0:
		details.append(tr("Banca e plină · evoluția permite cumpărarea."))
	var d := Logic.describe({"line": line, "rank": 0})
	var foot := tr("preț %d ●") % int(d.cost)
	if state.has("pool"):   # L3: stocul a trecut de pe card aici (online stocul comun nu pleacă la client)
		foot += "  ·  " + tr("stoc %d/%d") % [state.pool[line], Logic.line_total(line)]
	offer_sheet.fill({"line": line, "rank": 0, "side": "", "progress": details, "lines": _sheet_lines(line, 0, d.hp, d.hp, []),
		"foot": foot, "counts": synergy_panel._counts})
	offer_sheet.items.visible = false
	if RARITY.has(int(d.cost)):
		offer_title.text += " · " + tr(RARITY[int(d.cost)])
	offer_sheet.close_btn.visible = offer_slot >= 0
	offer_sheet.place()


## Cardul arătat în fișa ofertei: cel fixat cu clic dreapta, altfel cel ținut 500 ms sub cursor.
func _offer_shown_slot() -> int:
	if offer_slot >= 0:
		return offer_slot
	if card_peek >= 0 and card_peek < state.shop.size() and state.shop[card_peek] != null and _offer_allowed():
		return card_peek
	return -1


func _offer_allowed() -> bool:
	return visited_id == 0 and (_editing_board() or _live_combat())


# ───────────────────────── Inspectarea tablelor ─────────────────────────

func _build_scout_panel() -> void:
	scout_panel = _panel(Vector4(0, 1, 1, 1), Vector4(10, -152, -10, -8))
	scout_panel.add_theme_stylebox_override("panel", _sb(PANEL_BG, AWAY.darkened(0.2), 2))
	scout_panel.hide()
	var content := VBoxContainer.new()
	scout_panel.add_child(content)
	var heading := HBoxContainer.new()
	content.add_child(heading)
	scout_title = _label_node("", 19, AWAY.lightened(0.35))
	scout_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(scout_title)
	scout_fight = _label_node("", 15, MUTED)   # A4: semnul luptei tale, cât vizitezi o luptă
	scout_fight.name = "ScoutFight"
	scout_fight.visible = false
	heading.add_child(scout_fight)
	btn_home = _button("Înapoi la tabla ta · Esc", _visit_player.bind(0))
	heading.add_child(btn_home)
	scout_traits = _label_node("", 14, GOLD)
	scout_traits.mouse_filter = Control.MOUSE_FILTER_STOP
	content.add_child(scout_traits)
	scout_pacts = HBoxContainer.new()   # pactele rivalului (T4), ca pictograme
	scout_pacts.add_theme_constant_override("separation", 4)
	scout_pacts.visible = false
	content.add_child(scout_pacts)
	scout_units = GridContainer.new()
	scout_units.columns = 3
	scout_units.add_theme_constant_override("h_separation", 16)
	content.add_child(scout_units)


func _can_visit(player: Dictionary) -> bool:
	return (_planning() or _watching_allowed()) and player.hp > 0 and (player.id == 0 or state.seats.has(player.id))


## A4: în luptă, cât se redă lupta ta (în față sau, în timpul unei vizite, în fundal), se pot vizita și luptele celorlalți.
func _watching_allowed() -> bool:
	return state.phase == "combat" and state.battle != null and (playback != null or home_fight != null) and not result_shown 		and not market_view.active and not pact_view.active


func _visit_player(id: int) -> void:
	if id < 0 or id >= state.players.size() or id == visited_id or not _can_visit(state.players[id]):
		return
	if state.phase == "combat":
		_watch_player(id)
		return
	var previous := visited_id
	_cancel()
	_leave_scout()
	if id != 0:
		visited_id = id
		for v in views.values() + leaving:
			v.root.hide()
		var team := Logic.team_of(state, state.players[id])
		var actors := Logic.make_actors(team, "away")
		for i in team.size():
			var unit: Dictionary = team[i].unit
			var actor: Dictionary = actors[i]
			var tile: int = actor.tile
			var v := _spawn_view(Logic.describe(unit).key, "away", tile_pos(tile))
			v.merge({"unit": unit, "rank": unit.rank, "item": unit.item, "items": Logic.unit_items(unit), "hp": actor.hp, "maxHp": actor.maxHp}, true)
			rival_views[tile] = v
		scout_team = team
		_refresh_scout_info(team)
	_mark_visited_player()
	_refresh_ui()
	if id == 0 and player_buttons.has(previous):
		player_buttons[previous].grab_focus()


func _leave_scout() -> void:
	if watch != null:
		_drop_watch()
	if visited_id == 0:
		return
	visited_id = 0
	for v in rival_views.values():
		v.root.hide()
		v.root.queue_free()
	rival_views.clear()
	for v in views.values() + leaving:
		v.root.show()
	kb_slot = null
	hover = null
	hover_slot = null
	tooltip.hide()


# ───────────────────────── Vizita în luptă (A4) ─────────────────────────

## Lupta redată acum: a rivalului vizitat, după ce i-a sosit jurnalul, sau a ta.
func _shown_battle() -> Dictionary:
	return watch.battle if watch != null and watch.battle != null else state.battle


## Vizita în luptă: lupta ta trece în fundal (ceasul ei merge mai departe), iar pe tablă se redă lupta rivalului, din
## momentul la care a ajuns. Camera rămâne cum e (docs/ARENA.md, „Vizita”).
func _watch_player(id: int) -> void:
	if id == 0:
		_end_watch()
		return
	_cancel()
	if home_fight == null:
		home_fight = {"pb": playback, "first_hit": first_hit, "done": false, "winner": null}
		for v in views.values() + leaving:
			v.root.hide()
	playback = null
	_clear_fighters()
	kb_slot = null
	hover = null
	hover_slot = null
	sheet_pin = null
	tooltip.hide()
	visited_id = id
	watch = {"seat": id, "foe": -1, "battle": null, "done": false, "ends_at": 0.0, "asked_at": float(Time.get_ticks_msec())}
	scout_team = Logic.team_of(state, state.players[id])
	_refresh_scout_info(scout_team)
	_mark_visited_player()
	_refresh_ui()
	session.request_watch(id)   # local: răspunsul vine pe loc; online: `spectate`, de la server


## Răspunsul sesiunii: jurnalul luptei vizitate (cu rivalul pe partea „away”) și ceasul fazei.
func _on_watch_log(seat: int, data: Dictionary) -> void:
	if watch == null or int(watch.seat) != seat or watch.battle != null:
		return
	if data.get("battle") == null:
		_end_watch()
		_show_banner(tr("Lupta lui %s nu se poate vedea.") % tr(state.players[seat].name), 1600, BAD)
		return
	watch.battle = data.battle
	watch.foe = int(data.get("foe", -1))
	if int(data.get("remaining_ms", -1)) >= 0:
		watch.ends_at = float(Time.get_ticks_msec()) + float(data.remaining_ms)   # online: sfârșitul fazei pe server
	var t := float(data.elapsed_ms) if int(data.get("elapsed_ms", -1)) >= 0 else _home_phase_ms()
	_spawn_battle(watch.battle, t)
	if avatar != null:
		avatar.visible = watch.foe == 0   # jos e adversarul rivalului: tu, alt rival (cu însoțitorul lui) sau runda neutră
	_refresh_scout_info(scout_team)
	_refresh_ui()


## Momentul fazei de luptă după ceasul luptei tale: intrarea (1100 ms + 120 ms pe adversar), apoi timpul redării.
func _home_phase_ms() -> float:
	if home_fight == null or home_fight.pb == null:
		return 0.0
	var pb: Dictionary = home_fight.pb
	var intro := _intro_ms(state.battle)
	return intro - float(pb.delay) if float(pb.delay) > 0.0 else intro + float(pb.ms)


static func _intro_ms(battle: Dictionary) -> float:
	var away := 0
	for a in battle.actors:
		if a.side == "away":
			away += 1
	return 1100.0 + 120.0 * away


## Creează luptătorii lui `battle` și duce redarea la momentul `t` al fazei, fără efecte (ca la reconectare).
func _spawn_battle(battle: Dictionary, t: float) -> void:
	fx_mute = true
	for a in battle.actors:
		_spawn_fighter(a)
	fx_mute = false
	var intro := _intro_ms(battle)
	playback = {"delay": maxf(0.0, intro - t), "ms": maxf(0.0, t - intro), "next": 0, "after": -1.0}
	var evs: Array = battle.events
	while playback.next < evs.size() and (evs[playback.next].t - 1) * Logic.rules.battleTickMs <= playback.ms:
		_apply_state(evs[playback.next])
		playback.next += 1
	_place_fighters()


func _place_fighters() -> void:
	for v in fighters.values():
		v.tweens = []
		v.root.position = tile_pos(v.tile)
		v.root.visible = not v.dead
		_settle_clips(v)


func _clear_fighters() -> void:
	for v in fighters.values():
		v.root.queue_free()
	fighters.clear()
	pending_spawns.clear()
	links.clear()
	vfx.clear()
	floats = floats.filter(func(f): return f.view == null)


## Fiecare cadru, în timpul vizitei: ceasul luptei tale (fără redare) și întoarcerea automată. Te întorci când s-au încheiat
## ambele lupte, când expiră faza de luptă pe server (online) sau când jurnalul cerut nu sosește în 3 s.
func _step_watch(real_ms: float) -> void:
	if home_fight == null:
		return
	var pb = home_fight.pb
	if pb != null and not home_fight.done:
		if pb.delay > 0:
			pb.delay -= real_ms
		else:
			pb.ms += real_ms * speed
			var evs: Array = state.battle.events
			while pb.next < evs.size() and (evs[pb.next].t - 1) * Logic.rules.battleTickMs <= pb.ms:
				pb.next += 1
			if pb.next >= evs.size():
				if pb.after < 0:
					pb.after = pb.ms
				elif pb.ms - pb.after > 1500.0 * speed:
					home_fight.done = true
					home_fight.winner = state.battle.winner
					var w = home_fight.winner
					_show_banner(tr("Lupta ta: %s") % _verdict(w), 1800, GOOD if w == "home" else (BAD if w == "away" else MUTED))
					sfx.play("win" if w == "home" else "lose")
					_refresh_scout_fight()
	if watch == null:
		return
	var now := float(Time.get_ticks_msec())
	if watch.battle == null and now - float(watch.asked_at) > 3000.0:
		var name := tr(state.players[int(watch.seat)].name)
		_end_watch()
		_show_banner(tr("Lupta lui %s nu se poate vedea.") % name, 1600, BAD)
	elif (home_fight.done and watch.done and (loot_orbs.live(true).is_empty() or now >= float(watch.get("orbs_until", 0.0)))) 			or (float(watch.ends_at) > 0.0 and now >= float(watch.ends_at)):
		_end_watch()   # A6: după ce rivalul își culege globurile (cel mult 7 s)


## A6: un glob cules: mesajul, banca, aurul și inventarul.
func after_orb(r: Dictionary) -> void:
	_report(r)
	_sync_units(true)
	_refresh_ui()
	if state.phase == "result":
		_refresh_result()


## A6: la sfârșitul luptei vizitate a unui rival cu monștrii, globurile lui cad pe hexagoanele din vizită (monștrii sunt
## jos, „home”), iar însoțitorul lui le culege. Local, prada lui e trasă dar încă neașezată: `loot_spots`; online
## vine așezată, pe tabla lui, deci se oglindește.
func _drop_rival_orbs() -> void:
	if not Logic.monster_rounds() or watch == null or watch.battle == null or int(watch.foe) != -1:
		return
	var seat: Dictionary = state.seats.get(int(watch.seat), {})
	var loot: Array = seat.get("loot", []) if seat.get("loot") is Array else []
	if loot.is_empty():
		return
	var tiles: Array = []
	if loot.all(func(o): return o.has("tile")):
		for o in loot:
			tiles.append(Logic.field_size - 1 - int(o.tile))
	else:
		tiles = Logic.loot_spots(loot, watch.battle, "home")
	loot_orbs.drop_rival(int(watch.seat), loot, tiles, watch.battle)
	watch["orbs_until"] = float(Time.get_ticks_msec()) + 7000.0


## Întoarcerea acasă din vizita în luptă: lupta ta reapare la momentul la care a ajuns; dacă s-a încheiat, urmează rezultatul.
func _end_watch() -> void:
	var previous := visited_id
	loot_orbs.clear_rival()
	_clear_fighters()
	watch = null
	visited_id = 0
	kb_slot = null
	hover = null
	hover_slot = null
	sheet_pin = null
	tooltip.hide()
	if avatar != null:
		avatar.visible = true
	for v in views.values() + leaving:
		v.root.show()
	var hf = home_fight
	home_fight = null
	if hf != null and hf.pb != null and state.phase == "combat" and state.battle != null and not result_shown:
		first_hit = hf.first_hit
		fx_mute = true
		for a in state.battle.actors:
			_spawn_fighter(a)
		fx_mute = false
		for v in views.values():
			if v.zone == "board" and not fighters.has(v.unit.id):
				v.root.visible = false
		var pb: Dictionary = hf.pb
		var reached: int = pb.next
		pb.next = 0
		var evs: Array = state.battle.events
		while pb.next < reached:
			_apply_state(evs[pb.next])
			pb.next += 1
		playback = pb
		_place_fighters()
		if hf.done:
			_finish_battle()
	_mark_visited_player()
	_refresh_ui()
	if player_buttons.has(previous):
		player_buttons[previous].grab_focus()


## La `_start_battle_view` sau la o partidă nouă: vizita se închide fără să refacă lupta (o reface apelantul).
func _drop_watch() -> void:
	_clear_fighters()
	watch = null
	home_fight = null
	if avatar != null:
		avatar.visible = true


func _watch_verdict(winner) -> String:
	if int(watch.foe) == 0:
		return _verdict(winner)   # lupta adversarului tău e chiar a ta, cu tine jos
	if winner == null:
		return tr("Remiză")
	var seat: int = int(watch.seat) if winner == "away" else int(watch.foe)
	if seat < 0:
		return tr("Câștigă monștrii") if Logic.monster_rounds() else tr("Câștigă echipa neutră")
	return tr("%s câștigă") % tr(state.players[seat].name)


## Semnul luptei tale, în panoul vizitei: în desfășurare sau cum s-a terminat.
func _refresh_scout_fight() -> void:
	if scout_fight == null:
		return
	scout_fight.visible = home_fight != null
	if home_fight == null:
		return
	if not home_fight.done:
		scout_fight.text = tr("Lupta ta: în desfășurare")
		scout_fight.add_theme_color_override("font_color", MUTED)
		return
	var w = home_fight.winner
	scout_fight.text = tr("Lupta ta: %s") % _verdict(w)
	scout_fight.add_theme_color_override("font_color", GOOD if w == "home" else (BAD if w == "away" else MUTED))


## Q / W: jucătorul anterior sau următor din clasament care se poate vizita (tu ești „acasă”).
func _visit_step(step: int) -> void:
	var order: Array = []
	for p in Logic.ranking(state):
		if _can_visit(p):
			order.append(int(p.id))
	if order.size() < 2:
		return
	var at := order.find(visited_id)
	_visit_player(order[posmod((at if at >= 0 else 0) + step, order.size())])


func _mark_visited_player() -> void:
	for id in player_buttons:
		var b: Button = player_buttons[id]
		if id == visited_id and visited_id != 0:
			b.add_theme_stylebox_override("normal", _sb(Color(0.30, 0.17, 0.20), AWAY))
		else:
			b.remove_theme_stylebox_override("normal")


func _refresh_scout_info(team: Array) -> void:
	var name := tr(state.players[visited_id].name)
	scout_title.text = tr("Tabla lui %s · %d/%d unități") % [name, team.size(), state.seats[visited_id].level]
	if watch != null:   # A4: vizita în luptă
		if watch.battle == null:
			scout_title.text = tr("Lupta lui %s · se încarcă…") % name
		elif int(watch.foe) < 0:
			scout_title.text = (tr("Lupta lui %s cu monștrii") if Logic.monster_rounds() else tr("Lupta lui %s cu echipa neutră")) % name
		else:
			scout_title.text = tr("Lupta lui %s cu %s") % [name, tr("tine") if int(watch.foe) == 0 else tr(state.players[int(watch.foe)].name)]
	_refresh_scout_fight()
	scout_traits.visible = not Logic.v1_active   # în v1 sinergiile rivalului apar în panoul cu praguri
	for c in scout_pacts.get_children():
		scout_pacts.remove_child(c)
		c.queue_free()
	var rival_pacts := _pacts_of(visited_id)
	scout_pacts.visible = not rival_pacts.is_empty()
	if scout_pacts.visible:
		scout_pacts.add_child(_label_node(tr("Pacte:"), 14, GOLD))
		for pact in rival_pacts:
			scout_pacts.add_child(pact_view.chip(pact, 24))
	var groups := Logic.trait_counts(team.map(func(e): return e.unit))
	var traits: Array[String] = []
	var bonuses: Array[String] = []
	for role in groups:
		var count: int = groups[role]
		if count > 0 and Logic.trait_tiers(role).is_empty():
			var def: Dictionary = Logic.traits[role]
			traits.append("%s %d/2%s" % [tr(def.label), count, " ✓" if count >= 2 else ""])
			if count >= 2:
				bonuses.append(tr(def.description))
	scout_traits.text = tr("Sinergii: %s") % (" · ".join(traits) if not traits.is_empty() else tr("Niciuna"))
	scout_traits.tooltip_text = "\n".join(bonuses)
	for c in scout_units.get_children():
		scout_units.remove_child(c)
		c.queue_free()
	if team.is_empty():
		scout_units.add_child(_label_node("Tabla este goală.", 14, MUTED))
	for i in range(team.size() - 1, -1, -1):
		var entry: Dictionary = team[i]
		var unit: Dictionary = entry.unit
		var tile := Logic.away_tile(entry.slot)
		var cell := tr("Rând %d · col. %d") % [tile / cols + 1, tile % cols + 1]
		var text := "%s  ·  %s %s" % [cell, tr(Logic.describe(unit).name), "★".repeat(unit.rank + 1)]
		for key in Logic.unit_items(unit):
			text += "  ·  " + tr(Logic.item_def(key).label)
		var label := _label_node(text, 14)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scout_units.add_child(label)


## Pactele alese de un participant (jucătorul: `state.pacts`; un rival: `state.seats[id].pacts`).
func _streak_of(id: int) -> int:
	if id == 0:
		return int(state.streak)
	return int(state.seats[id].streak) if state.seats.has(id) else 0


func _pacts_of(id: int) -> Array:
	var holder: Dictionary = state if id == 0 else state.seats.get(id, {})
	return holder.get("pacts", [])


func _all_pacts() -> Array:
	var out: Array = [state.get("pacts", [])]
	for id in state.seats:
		out.append(state.seats[id].get("pacts", []))
	return out


## Seria lângă aur: simbolul (flacără/fulg), lungimea și aurul din runda următoare (`streakBonuses`).
func _refresh_streak() -> void:
	var length := int(state.streak)
	streak_row.visible = StreakIcon.shown(length)
	if not streak_row.visible:
		return
	var bonus := Logic.streak_gold(length)
	streak_icon.streak = length
	streak_label.text = streak_text(length)
	streak_label.add_theme_color_override("font_color", StreakIcon.WIN_COLOR if length > 0 else StreakIcon.LOSS_COLOR)
	streak_row.tooltip_text = (tr("Serie de %d victorii: +%d aur în runda următoare") if length > 0 else tr("Serie de %d înfrângeri: +%d aur în runda următoare")) % [absi(length), bonus]


## Textul de lângă simbol: lungimea seriei și aurul pe care îl dă în runda următoare, de exemplu „3 · +1”.
static func streak_text(length: int) -> String:
	return "%d · +%d" % [absi(length), Logic.streak_gold(length)]


## L3, zona E: un rând de 34 pe jucător, în ordinea clasamentului: discul în culoarea lui (inițiala; al tău „Tu” cu inel
## auriu, ⚔ pe colț la adversarul curent), bara PV, seria și PV-ul. Numele, stilul, nivelul, locul și pactele sunt în sfat.
## Eliminații au rândul estompat. Clicul vizitează tabla, ca înainte.
func _rebuild_players() -> void:
	for c in players_box.get_children():
		players_box.remove_child(c)
		c.queue_free()
	player_buttons.clear()
	var rank_no := 0
	for p in Logic.ranking(state):
		rank_no += 1
		var placed: Dictionary = state.standings.get(p.id, {})
		var is_opp: bool = p.id == state.opponent.id and placed.is_empty()
		var out: bool = not placed.is_empty() and placed.place > 1
		var tag := ""
		if state.seats.has(p.id):
			tag = tr("  %s · nv %d") % [tr(state.seats[p.id].style), state.seats[p.id].level]
		if not placed.is_empty():
			tag = "  #%d · %s" % [placed.place, tr("câștigător") if placed.place == 1 else tr("eliminat %s") % Logic.contest_round(placed.round).label]
		var tips: Array = ["%d. %s%s%s" % [rank_no, "⚔ " if is_opp else "", tr(p.name), tag]]
		var held := _pacts_of(p.id)
		for pact in held:
			tips.append("  • " + PactView.pact_name(pact, tr))
		var line := HBoxContainer.new()
		line.name = "Player%d" % p.id
		line.add_theme_constant_override("separation", 6)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var color := Color.html(p.color)
		var disc := Panel.new()
		disc.name = "Disc"
		disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		disc.custom_minimum_size = Vector2(26, 26)
		disc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		disc.add_theme_stylebox_override("panel", _sb(color, GOLD if p.id == 0 else color.darkened(0.35), 2 if p.id == 0 else 1, 13))
		var initial := _label_node(tr("Tu") if p.id == 0 else tr(p.name).left(1), 12 if p.id == 0 else 13, Color8(0x0D, 0x12, 0x1A))
		initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		initial.set_anchors_preset(Control.PRESET_FULL_RECT)
		disc.add_child(initial)
		if is_opp:
			var sword := _label_node("⚔", 12, AWAY.lightened(0.3))
			sword.add_theme_constant_override("outline_size", 4)
			sword.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			sword.position = Vector2(17, -5)
			disc.add_child(sword)
		elif placed.is_empty() and p.hp > 0 and Logic.is_neutral(state.round) and Logic.monster_rounds():
			var cap := Widgets.GlyphIcon.new("pve", Color8(0xC9, 0xE0, 0x9A), 12.0)   # A5: runda cu monștri, pe colț
			cap.name = "Monsters"
			cap.position = Vector2(17, -4)
			disc.add_child(cap)
			tips[0] += " · " + tr("Rundă cu monștri")
		line.add_child(disc)
		var bar := ProgressBar.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.show_percentage = false
		bar.max_value = 100
		bar.value = p.hp
		bar.custom_minimum_size = Vector2(0, 4)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("fill", _sb(color, color, 0, 2))
		line.add_child(bar)
		var run := _streak_of(p.id)
		if StreakIcon.shown(run):
			var badge: Control = StreakIcon.new(14.0)
			badge.streak = run
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(badge)
		var hp := _label_node(str(p.hp), 16, TEXT if p.hp > 0 else BAD)
		hp.custom_minimum_size.x = 28
		hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(hp)
		var holder: Control
		if _can_visit(p):
			var button := _button("", _visit_player.bind(p.id), 13)
			tips.append(tr("Vezi tabla lui %s") % tr(p.name) if p.id != 0 else tr("Tabla ta"))
			player_buttons[p.id] = button
			holder = button
		else:
			holder = PanelContainer.new()
			holder.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
			holder.mouse_filter = Control.MOUSE_FILTER_STOP
		holder.name = "Row%d" % p.id
		holder.custom_minimum_size = Vector2(0, 34)
		holder.tooltip_text = "
".join(tips)
		if out:
			holder.modulate.a = 0.45
		players_box.add_child(holder)
		holder.add_child(line)
		_place_ctrl(line, Vector4(0, 0, 1, 1), Vector4(4, 4, -4, -4))
	_mark_visited_player()


## L2, zona D: singurul loc al obiectelor neechipate. Icoane de 34 la pasul 40, 4 pe rând, fără text; sfatul arată
## numele, efectul și rețetele. Componentele au chenarul #45576F, obiectele complete chenarul GOLD de 2. Cu inventarul gol
## rămân 4 locuri estompate, ca zona să fie mereu acolo. Clic (sau Tab + Enter) alege, tragerea pe unitate echipează.
func _rebuild_items(planning: bool) -> void:
	for c in items_box.get_children():
		items_box.remove_child(c)
		c.queue_free()
	var order: Array = range(state.bag.size())
	if Logic.v1_active:   # componentele întâi, apoi obiectele complete; indicii din inventar rămân cei reali
		order = order.filter(func(i): return Logic.is_component(state.bag[i])) + order.filter(func(i): return not Logic.is_component(state.bag[i]))
	for i in order:
		var key: String = state.bag[i]
		var item: Dictionary = Logic.item_def(key)
		var idx: int = i
		var b := _button("", func(): _pick_item(idx), 14)
		b.name = "Item_%d" % i
		b.custom_minimum_size = Vector2(ITEM_CELL, ITEM_CELL)
		b.icon = _item_icon(key)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if b.icon == null:
			b.text = item.glyph
			b.add_theme_color_override("font_color", Color.html(item.color))
		var complete := not Logic.is_component(key)
		var line: Color = GOLD if complete else ITEM_LINE
		var bg := Color(0.25, 0.21, 0.1) if i == item_pick else Color(0.07, 0.09, 0.12)
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			var sb := _sb(bg.lightened(0.12) if st == "hover" else bg, GOLD if (i == item_pick or st == "focus") else line, 2 if (complete or i == item_pick or st == "focus") else 1, 5)
			sb.set_content_margin_all(3)
			if st == "focus":
				sb.draw_center = false
			b.add_theme_stylebox_override(st, sb)
		b.tooltip_text = _item_tip(key, planning)
		b.disabled = not planning
		b.gui_input.connect(_on_item_input.bind(idx))
		items_box.add_child(b)
	for _i in maxi(0, 4 - state.bag.size()):   # locurile goale: zona rămâne vizibilă și cu inventarul gol
		var empty := Panel.new()
		empty.custom_minimum_size = Vector2(ITEM_CELL, ITEM_CELL)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		empty.add_theme_stylebox_override("panel", _sb(Color(0.07, 0.09, 0.12, 0.45), Color(ITEM_LINE, 0.45), 1, 5))
		items_box.add_child(empty)

## Fișa unității (L2): cele 3 locuri de obiecte (1 în profilul clasic), cu icoană și nume, mereu în ultimul rând.
func _fill_tooltip_items(held: Array) -> void:
	for c in tooltip_items.get_children():
		tooltip_items.remove_child(c)
		c.queue_free()
	for i in (Logic.MAX_ITEMS if Logic.v1_active else 1):
		var slot := HBoxContainer.new()
		slot.add_theme_constant_override("separation", 4)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tooltip_items.add_child(slot)
		if i < held.size():
			var def: Dictionary = Logic.item_def(held[i])
			var tex := _item_icon(held[i])
			if tex != null:
				var ic := _icon_rect("", 18)
				ic.texture = tex
				ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				slot.add_child(ic)
			slot.add_child(_label_node(tr(def.label), 12, Color.html(def.color)))
		else:
			var empty := Panel.new()
			empty.custom_minimum_size = Vector2(18, 18)
			empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
			empty.add_theme_stylebox_override("panel", _sb(Color(0.07, 0.09, 0.12, 0.6), Color(ITEM_LINE, 0.7), 1, 4))
			slot.add_child(empty)


## Previzualizarea pe bară (L2): ce ar purta unitatea de sub cursor cu obiectul ales sau tras; {} dacă nu e cazul.
func _bar_item_preview(v: Dictionary) -> Dictionary:
	if not Logic.v1_active or item_pick < 0 or item_pick >= state.bag.size() or not is_same(v, hover) or not v.has("unit"):
		return {}
	if v.get("side", "home") != "home" or (_live_combat() and v.get("zone") != "bench") or (not fighters.is_empty() and not _live_combat()):
		return {}
	return Logic.equip_preview(v.unit, state.bag[item_pick])


## Icoana unui obiect sau a unei componente (game/ui/icons); null dacă lipsește.
func _item_icon(key: String) -> Texture2D:
	return _icon(("comp_" if Logic.is_component(key) else "obj_") + key)


## Sfatul unei icoane din grila de obiecte: numele, efectul și rețetele în care intră (sau din care vine).
func _item_tip(key: String, planning: bool) -> String:
	var def: Dictionary = Logic.item_def(key)
	var lines: Array = [tr(def.label), tr(def.description)]
	if Logic.v1_active and Logic.is_component(key):
		var into: Array = []
		for other in Logic.components:
			var made := Logic.recipe_for(key, other)
			if made != "":
				into.append("  • " + tr("%s (cu %s)") % [tr(Logic.items[made].label), tr(Logic.components[other].label)])
		if not into.is_empty():
			lines.append(tr("Intră în: %s") % "")
			lines.append_array(into)
	elif Logic.v1_active:
		for pair in Logic.recipe_table:
			if Logic.recipe_table[pair] == key:
				var parts: PackedStringArray = String(pair).split("+")
				lines.append(tr("Rețetă: %s + %s") % [tr(Logic.components[parts[0]].label), tr(Logic.components[parts[1]].label)])
				break
	lines.append(tr("Trage pe o unitate sau clic, apoi clic pe ea.") if planning else tr("Echipezi în pregătire"))
	return "
".join(lines)


## Apăsarea pe o icoană începe o posibilă tragere; clicul fără mișcare rămâne alegerea (`_pick_item`).
func _on_item_input(e: InputEvent, index: int) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed and _shopping():
		item_press = {"index": index, "pos": e.global_position, "button": items_box.get_node_or_null("Item_%d" % index)}


## Eliberarea unui obiect tras: pe o unitate a ta îl echipează (intenția `equip`, ca la clic-clic); în luptă (T9)
## doar pe unitățile din bancă; altundeva tragerea se anulează.
func _drop_item() -> void:
	var index := item_pick
	item_drag = false
	item_press = null
	item_ghost.visible = false
	var slot = _slot_at(mouse)
	var target = _unit_at(mouse)
	if _live_combat() and ((slot != null and slot.zone != "bench") or (target != null and target.get("zone") != "bench")):
		item_pick = -1
		_report({"ok": false, "message": "Tabla nu se schimbă în timpul luptei."})
		_refresh_ui()
		return
	if target == null or target.get("side", "home") != "home" or not target.has("unit") or index < 0:
		item_pick = -1
		_refresh_ui()
		return
	act_equip(target, index)


## Muzica urmează faza (luptă → piesa de luptă, restul → pregătire) și cronometrul bate în ultimele 5 s ale unei faze de alegere.
func _update_audio(now: float) -> void:
	if session == null or state.is_empty() or music == null:
		return
	music.play("battle" if state.phase == "combat" else "prep")
	if state.phase in ["planning", "market", "pact"]:
		var left := _seconds_left(now)
		if left != last_tick and left >= 1 and left <= 5 and summary_time_left <= 0.0:
			sfx.play("tick", -6.0, 1.0 + 0.04 * (5 - left))
		last_tick = left
	else:
		last_tick = -1


func _seconds_left(now: float) -> int:
	return session.seconds_left(now)


## L3, zona A: faza într-un cuvânt și secundele; textul complet (adversarul, starea cronometrului) e în sfatul fazei.
func _refresh_phase_label(now: float) -> void:
	phase_seconds_left = _seconds_left(now)
	time_label.text = "%d s" % phase_seconds_left if phase_seconds_left >= 0 else ""
	if state.phase == "market":
		phase_label.text = tr("Târgul")
		phase_label.tooltip_text = market_view.phase_text(now)
		phase_label.add_theme_color_override("font_color", GOLD)
		return
	if state.phase == "pact":
		phase_label.text = tr("Pacte")
		phase_label.tooltip_text = tr("Pacte · alege unul") + (" · " + tr("%d s rămase") % phase_seconds_left if phase_seconds_left >= 0 else "")
		phase_label.add_theme_color_override("font_color", GOLD)
		return
	var phase_text := {"planning": "Pregătire", "combat": "Luptă", "result": "Rezultat", "complete": "Final"}
	phase_label.text = tr(phase_text.get(state.phase, state.phase))
	phase_label.add_theme_color_override("font_color", {"planning": GOOD, "combat": BAD, "result": GOLD}.get(state.phase, TEXT))
	var full := tr("%s · adversar %s") % [phase_label.text, tr(state.opponent.name)]
	if phase_seconds_left >= 0:
		full += " · " + tr("%d s rămase") % phase_seconds_left
	elif summary_time_left > 0.0:
		full += " · " + tr("Cronometru în pauză")
	elif state.phase in ["planning", "result"] and auto_style == "" and not (session.is_online() and state.phase == "result"):
		full += " · " + tr("Alege un obiect" if _reward_pending() else "Control manual")
	phase_label.tooltip_text = full


## L5 §4.1: tipul fiecărei runde din etapa curentă și rezultatul celor trecute (din `state.history`).
## Târgul și Pactul au prioritate față de luptă; ultima rundă a etapei e neutră.
func timeline_rounds() -> Array:
	var cur: Dictionary = Logic.contest_round(state.round)
	var per: int = Logic.stage_length(cur.stage)   # A5: etapele v1 au lungimi diferite (etapa 1: 3 runde)
	var first: int = Logic.stage_start(cur.stage)
	var outcomes := {}
	for h in state.get("history", []):
		var res := ""
		for f in h.get("fights", []):
			if int(f.home) == 0 or int(f.away) == 0:
				var mine := "home" if int(f.home) == 0 else "away"
				res = "draw" if f.winner == null or f.winner == "draw" else ("win" if f.winner == mine else "loss")
		outcomes[int(h.round)] = res if res != "" else "draw"
	var pact_rounds: Array = Logic.pact_cfg.get("rounds", []) if Logic.v1_active else []
	var market_costs: Dictionary = Logic.market_cfg.get("costs", {})
	var out: Array = []
	for i in per:
		var rn := first + i
		var c := Logic.contest_round(rn)
		var kind := ("pve" if Logic.monster_rounds() else "neutral") if Logic.is_neutral(rn) else "fight"
		var with_market: bool = market_costs.has(str(c.stage)) and c.step == Logic.market_step_of(c.stage)
		if with_market and kind != "pve":
			kind = "market"   # A5: la 1-1 rămâne pălăria monștrilor, iar Târgul de deschidere e în sfat
		if pact_rounds.has(c.label):
			kind = "pact"
		var names := {"fight": "Luptă", "neutral": "Rundă neutră", "pve": "Rundă cu monștri", "market": "Târgul", "pact": "Pacte"}
		var outcome: String = outcomes.get(rn, "") if rn < state.round or (rn == state.round and state.phase in ["result", "complete"]) else ""
		var tip: String = "%s · %s" % [c.label, tr(names[kind])]
		if with_market and kind == "pve":
			tip = "%s · %s · %s" % [c.label, tr("Târgul"), tr(names[kind])]
		if outcome != "":
			tip += " · " + tr({"win": "Victorie", "loss": "Înfrângere", "draw": "Remiză"}[outcome])
		out.append({"kind": kind, "outcome": outcome, "current": rn == state.round, "tip": tip})
	return out


## L5 §4.4: cât tragi o unitate de-a ta (în luptă: doar din bancă, T9), magazinul devine zona de vânzare.
func _refresh_sell_zone() -> void:
	var v = selected if dragging else null
	var can: bool = v != null and v.has("unit") and shop_panel.visible and card_row.is_visible_in_tree() 		and (_editing_board() or (_live_combat() and v.get("zone") == "bench"))
	sell_zone.visible = can
	if not can:
		return
	var r := card_row.get_global_rect()
	sell_zone.position = r.position
	sell_zone.size = r.size
	var inside := r.has_point(mouse)
	sell_label.text = tr("Vinde · +%d ●") % Logic.sell_value(v.unit)
	sell_zone.add_theme_stylebox_override("panel", _sb(Color(BAD.r, BAD.g, BAD.b, 0.45 if inside else 0.25), BAD if inside else BAD.darkened(0.3), 2, 6))


func over_sell_zone() -> bool:
	return sell_zone.visible and card_row.get_global_rect().has_point(mouse)


## L5 §4.2: bara de timp, la fiecare cadru; numitorul e durata fazei de la armarea ceasului.
func _refresh_phase_bar(now: float) -> void:
	if phase_bar == null or session == null:
		return
	var dl: float = phase_deadline
	if summary_time_left > 0.0:
		phase_paused = true
		return
	if dl <= 0.0:
		phase_bar.set_time(0.0, -1)
		return
	if dl != phase_mark:
		if not phase_paused or phase_total <= 0.0:
			phase_total = maxf(1.0, dl - now)
		phase_paused = false
		phase_mark = dl
	phase_bar.set_time((dl - now) / phase_total, _seconds_left(now))


## L5 §4.3: monedele aprinse = min(maxInterest + pacte, aur / pas), ca în `Logic.income`; sfatul arată pragul următor.
func interest_view() -> Dictionary:
	var step: int = Logic.rules.interestStep
	var cap: int = Logic.rules.maxInterest + Logic.pact_sum(state, "interestMax")
	var lit := mini(cap, int(state.gold) / step)
	var tip := tr("Dobândă +%d ● pe rundă") % lit
	if lit < cap:
		tip += "
" + tr("+%d la %d ●") % [lit + 1, (lit + 1) * step]
	else:
		tip += "
" + tr("Dobânda e la maxim.")
	return {"lit": lit, "cap": cap, "tip": tip}


## L5 §4.10: cardurile care completează o evoluție (aceeași condiție ca insigna ★ din banda de jos).
func evolving_cards() -> Array:
	var out: Array = []
	for i in cards.size():
		if cards[i].badge.visible and shop_panel.is_visible_in_tree():
			out.append(i)
	return out


## Rama pulsează între culoarea costului și GOLD, cu perioada de 1,2 s.
func _draw_card_pulse() -> void:
	var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1200.0 * TAU)
	for i in evolving_cards():
		var b: Button = cards[i].btn
		var r := Rect2(b.get_global_position() - card_fx.get_global_position(), b.size).grow(1.0)
		var tier: Color = TIER[int(Logic.species[state.shop[i]].cost)]
		card_fx.draw_rect(r, tier.lerp(GOLD, k), false, 3.0)


## L5 §4.10: copiile tale ale cardului de sub cursor (pe tablă și în bancă), pentru inelul pulsant de pe hexagon.
func card_copies() -> Array:
	var line := _card_preview_line()
	if line == "" or not fighters.is_empty() and not _live_combat():
		return []
	var out: Array = []
	for e in Logic.owned(state):
		if e.unit.line == line and views.has(e.unit.id):
			out.append(views[e.unit.id])
	return out


## L5 §4.9: linia cardului de sub cursor, pentru previzualizarea sinergiilor din C ("" fără card).
func _card_preview_line() -> String:
	if card_hover < 0 or card_hover >= state.shop.size() or state.shop[card_hover] == null or visited_id != 0 or market_view.active:
		return ""
	return state.shop[card_hover]


func _on_card_hover(i: int, entered: bool) -> void:
	if entered:
		card_hover = i
		card_hover_t0 = Time.get_ticks_msec()
	elif card_hover == i:
		card_hover = -1
	if visited_id == 0 and synergy_panel != null and not state.is_empty():
		synergy_panel.refresh(Logic.deployed(state).map(func(e): return e.unit), "", Logic.pact_trait_bonus(_pacts_of(0)), _card_preview_line())
		_track_synergy()


## L5 §4.8: locuri libere pe tablă cât ai unități în bancă (0 dacă nu e cazul); doar în pregătirea ta.
func free_slot_warning() -> int:
	if not _editing_board() or state.is_empty():
		return 0
	var free_slots: int = state.level - Logic.deployed(state).size()
	if free_slots <= 0 or state.bench.all(func(u): return u == null):
		return 0
	return free_slots


func _warn_free_slots() -> void:
	var n := free_slot_warning()
	if n > 0 and auto_style == "":
		notify(tr("Ai %d loc liber pe tablă" if n == 1 else "Ai %d locuri libere pe tablă") % n, GOLD)


func _refresh_ui() -> void:
	var planning := _planning()
	stage_label.text = _label()
	timeline.rounds = timeline_rounds()
	if arena != null:
		arena.set_stage(Logic.contest_round(state.round).stage)
	_refresh_phase_label(Time.get_ticks_msec())
	var bench_used := 0
	for u in state.bench:
		if u != null:
			bench_used += 1
	var free_slots: int = state.level - Logic.deployed(state).size()
	board_label.text = tr("Tablă %d/%d") % [Logic.deployed(state).size(), state.level]
	board_label.add_theme_color_override("font_color", TEXT)   # L5 §4.8: pulsul GOLD îl dă _process_frame (free_slot_warning)
	board_label.mouse_filter = Control.MOUSE_FILTER_STOP
	board_label.tooltip_text = tr("Pe tablă %d/%d  ·  Bancă %d/%d") % [Logic.deployed(state).size(), state.level, bench_used, Logic.rules.benchSize]

	# Lista și inventarul se reconstruiesc doar când li se schimbă conținutul (pasul 11: ≈9 ms la fiecare apel).
	var players_sig := JSON.stringify([planning, _watching_allowed(), state.opponent.id, state.players.map(func(p): return p.hp), state.standings,
		state.seats.keys().map(func(id): return [state.seats[id].level, state.seats[id].streak]), state.streak, _all_pacts(), TranslationServer.get_locale()])
	if players_sig != ui_sig.get("players", ""):
		ui_sig["players"] = players_sig
		_rebuild_players()
	var scouting := visited_id != 0
	var in_market: bool = market_view.active
	shop_panel.visible = not scouting and not in_market
	inventory_panel.visible = not scouting
	recipes_tab.visible = Logic.v1_active and not scouting
	scout_panel.visible = scouting
	if scouting:
		synergy_panel.refresh(scout_team.map(func(e): return e.unit), tr("Sinergiile lui %s") % tr(state.players[visited_id].name), Logic.pact_trait_bonus(_pacts_of(visited_id)))
	else:
		synergy_panel.refresh(Logic.deployed(state).map(func(e): return e.unit), "", Logic.pact_trait_bonus(_pacts_of(0)), _card_preview_line())
	_layout_left.call_deferred()
	var items_sig := JSON.stringify([state.bag, item_pick, _shopping()])
	if items_sig != ui_sig.get("items", ""):
		ui_sig["items"] = items_sig
		_rebuild_items(_shopping())

	gold_label.text = "● %d" % state.gold
	var coins := interest_view()
	interest_coins.set_coins(coins.lit, coins.cap)
	interest_coins.tooltip_text = coins.tip
	_refresh_streak()
	if avatar != null and avatar_hold < 0:
		avatar.set_hp(int(state.players[0].hp))
	level_label.text = tr("Nivel %d") % state.level
	var need = Logic.rules.levelXp.get(str(state.level))
	xp_bar.max_value = need if need != null else 1
	xp_bar.value = state.xp if need != null else 1
	xp_label.text = "%d/%d" % [state.xp, need] if need != null else "XP max"
	btn_xp.text = "%d●" % Logic.rules.xpCost
	btn_reroll.text = "%d●" % Logic.rules.rerollCost
	btn_lock.text = ""
	_button_glyph(btn_lock, "ui_lock" if state.locked else "ui_unlock")
	var xp_why := xp_block_reason()
	var reroll_why := reroll_block_reason()
	btn_xp.disabled = xp_why != ""
	btn_reroll.disabled = reroll_why != ""
	btn_xp.tooltip_text = "XP +%d · F
" % Logic.rules.xpPurchase + (xp_why if xp_why != "" else tr("Cumperi %d XP cu %d aur.") % [Logic.rules.xpPurchase, Logic.rules.xpCost])
	btn_reroll.tooltip_text = "Reroll · D
" + (reroll_why if reroll_why != "" else tr("Magazin nou pentru %d aur.") % Logic.rules.rerollCost)
	var reasons: Array = []
	for w in [xp_why, reroll_why]:
		if w != "" and not reasons.has(w):
			reasons.append(w)
	var shopping := _shopping()
	if _live_combat():
		reasons.push_front(tr("În luptă: cumpărăturile merg în bancă"))   # T9
	econ_reason.text = " · ".join(reasons) if shopping else (tr("Magazin, XP și reroll: doar în pregătire") if not Logic.live_shop() else "")
	btn_lock.disabled = not shopping
	btn_lock.tooltip_text = tr("Deblochează" if state.locked else "Blochează") + " · L
" + (tr("Magazinul rămâne același în runda următoare.") if not state.locked else tr("Magazinul se reînnoiește în runda următoare."))
	btn_settings.tooltip_text = tr("Setări · O")
	btn_help.tooltip_text = tr("Ajutor · F1")
	recipes_tab.tooltip_text = tr("Rețete") + " · R"
	btn_fight.disabled = not planning
	btn_fight.text = tr("LUPTĂ") + "\n" + tr("Spațiu")
	fight_reason.text = fight_note()
	btn_speed.text = tr("Viteză %d× · V") % int(speed)
	var fighting: bool = state.phase == "combat" and not result_shown
	btn_speed.disabled = false
	btn_skip.disabled = not fighting
	fight_ctl.visible = state.phase == "combat"   # F3: Viteză și Sari iau locul butonului LUPTĂ cât ține lupta
	btn_fight.visible = not fight_ctl.visible
	var odds: Array = Logic.rules.shopOdds[str(state.level)]
	odds_label.text = tr("Șanse: %s") % _shop_odds_text(odds)
	level_label.tooltip_text = ""   # L5 §4.5: sfatul nivelului e caseta cu cotele colorate (xp_preview), la hover
	xp_bar.tooltip_text = ""
	level_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_refresh_shop_previews()
	for i in cards.size():
		var c: Dictionary = cards[i]
		var line = state.shop[i]
		var b: Button = c.select
		var why := buy_block_reason(i)
		c.why.text = why if line != null and shopping else ""
		c.why.visible = not c.why.text.is_empty()
		b.disabled = line == null or why != "" or not shopping   # L3: clicul pe card cumpără; clicul dreapta inspectează și cardul dezactivat
		if line == null:
			b.tooltip_text = ""
			c.price.text = ""
			c.gem.visible = false
			c.name.text = ""
			c.sub.text = tr("vândut")
			c.role.text = ""
			c.rarity.hide()
			c.badge.visible = false
			b.theme_type_variation = "CardButton1"
			b.add_theme_stylebox_override("disabled", _sb(Color(0.07, 0.09, 0.12), Color(0.13, 0.16, 0.2)))
			c.portrait.texture = null
			c.role_icon.texture = null
			for ic in c.elem_icons.get_children():
				ic.queue_free()
			continue
		var spec: Dictionary = Logic.species[line]
		var types := []
		for t in spec.types:
			types.append(tr(Logic.types[t].label))
		var cost := int(spec.cost)
		var tier: Color = TIER[cost]
		c.gem.visible = true
		c.gem.cost = cost
		c.name.text = tr(spec.names[0])
		c.sub.text = " / ".join(types)
		c.role.text = tr(Logic.traits[spec.role].label)
		c.portrait.texture = portraits.get_portrait(line) if portraits != null else null
		c.role_icon.texture = _icon("rol_" + String(spec.role))
		for ic in c.elem_icons.get_children():
			c.elem_icons.remove_child(ic)
			ic.queue_free()
		for t in spec.types:
			c.elem_icons.add_child(_icon_rect("el_" + String(t), 15))
		c.price.text = "%d ●" % spec.cost
		c.price.visible = not c.why.visible
		c.rarity.visible = RARITY.has(cost)
		if c.rarity.visible:
			c.rarity.text = tr(RARITY[cost])
			c.rarity.add_theme_color_override("font_color", tier)
		c.badge.visible = Logic.will_evolve(state, line) and why == ""
		var affordable: bool = state.gold >= spec.cost
		b.tooltip_text = (why + "
" if why != "" else "") + tr("Clic: cumpără · clic dreapta: detalii") + "
" + c.sub.text + " · " + c.role.text 			+ ("
" + tr("În luptă: cumpărăturile merg în bancă") if _live_combat() else "")
		c.name.add_theme_color_override("font_color", TEXT if affordable else Color(0.5, 0.54, 0.6))
		b.theme_type_variation = "CardButton%d" % clampi(cost, 1, 5)
		if i == offer_slot:
			var border := tier.lightened(0.4) if RARITY.has(cost) else GOLD
			b.add_theme_stylebox_override("normal", _sb(Color(0.12, 0.15, 0.2), border, 3))
		else:
			b.remove_theme_stylebox_override("normal")
		b.remove_theme_stylebox_override("hover")
		b.remove_theme_stylebox_override("disabled")


# ───────────────────────── Indicii pentru începători (pasul L6) ─────────────────────────

## Indiciile merg doar la jocul local al unui om, în fereastră: nu în scenarii, teste sau --autoplay, nici online.
## `--hints=1` le forțează pentru scenariul l6 și pentru test.
func _hints_active() -> bool:
	if not bool(settings.get("hints", true)) or session == null or session.is_online():
		return false
	if args.get("hints", "") == "1":
		return not args.has("autoplay")
	return _interactive()


func _build_hints() -> void:
	hint_ring = Panel.new()
	hint_ring.name = "HintRing"
	hint_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring_sb := _sb(Color(0, 0, 0, 0), GOLD, 3, 8)
	hint_ring.add_theme_stylebox_override("panel", ring_sb)
	hint_ring.visible = false
	ui.add_child(hint_ring)
	hint_panel = _panel(Vector4(0.5, 0, 0.5, 0), Vector4(-240, 110, 240, 110))
	hint_panel.name = "HintPanel"
	hint_panel.add_theme_stylebox_override("panel", _sb(Color(0.07, 0.09, 0.12, 0.96), GOLD, 2, 10))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	hint_panel.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	col.add_child(head)
	hint_arrow = _label_node("", 15, GOLD)
	head.add_child(hint_arrow)
	hint_title = _label_node("", 15, GOLD)
	hint_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hint_title)
	var ok := _button("Am înțeles", _dismiss_hint, 12)
	ok.name = "HintOk"
	head.add_child(ok)
	hint_text = _label_node("", 14, TEXT)
	hint_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_text.custom_minimum_size.x = 456
	col.add_child(hint_text)
	hint_panel.visible = false


func _hint_target(name: String) -> Control:
	match name:
		"synergy_root":
			return synergy_panel.root
		"card_row", "board_label", "inventory_panel", "interest_coins", "streak_row":
			return get(name)
	return null


func _show_hint(id: String) -> void:
	var d: Dictionary = Hints.def_of(id)
	hint_id = id
	hint_t0 = Time.get_ticks_msec()
	hints_seen[id] = true
	_save_settings()
	hint_arrow.text = d.arrow
	hint_title.text = d.title
	hint_text.text = d.text
	if d.at == "bottom":
		_place_ctrl(hint_panel, Vector4(0.5, 1, 0.5, 1), Vector4(-240, -150, 240, -24))
		hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	else:
		_place_ctrl(hint_panel, Vector4(0.5, 0, 0.5, 0), Vector4(-240, 110, 240, 110))
		hint_panel.grow_vertical = Control.GROW_DIRECTION_END
	hint_panel.size.y = 0
	hint_panel.visible = true
	sfx.play("ui")


func _dismiss_hint() -> void:
	hint_id = ""
	hint_panel.visible = false
	hint_ring.visible = false
	hint_gap_until = Time.get_ticks_msec() + 4000.0


## Lasă indiciile să apară din nou, de la început.
func _reset_hints() -> void:
	hints_seen.clear()
	settings.hints = true
	hint_check.set_pressed_no_signal(true)
	if hint_id != "":
		_dismiss_hint()
	_save_settings()
	notify(tr("Indiciile vor apărea din nou."), GOLD)


## Un indiciu pe moment: apare când condiția lui e adevărată și nu e deschis nimic peste joc; dispare la „Am înțeles”,
## după 14 s sau când momentul a trecut. Rama aurie pulsează în jurul zonei la care se referă.
func _tick_hints(now: float) -> void:
	if hint_panel == null:
		return
	var blocked: bool = settings_panel.visible or help_panel.visible or result_panel.visible or recipe_panel.is_open() or visited_id != 0 or not _hints_active()
	if hint_id != "":
		var d: Dictionary = Hints.def_of(hint_id)
		if blocked or now - hint_t0 > 14000.0 or not Hints.holds(self, hint_id):
			_dismiss_hint()
			return
		var target := _hint_target(d.ring)
		hint_ring.visible = target != null and target.is_visible_in_tree()
		if hint_ring.visible:
			hint_ring.global_position = target.global_position - Vector2(4, 4)
			hint_ring.size = target.size + Vector2(8, 8)
			hint_ring.modulate.a = 0.8 + 0.2 * sin(now / 220.0)
		return
	if blocked or now < hint_gap_until or now < banner_until or state.is_empty():
		return
	var id: String = Hints.due(self, hints_seen)
	if id != "":
		_show_hint(id)


# ───────────────────────── Setări (salvate în user://settings.cfg) ─────────────────────────

## Un rând de setări: etichetă și glisor 0–100 (pas 5).
func _volume_row(box: VBoxContainer, label: String) -> HSlider:
	var row := HBoxContainer.new()
	var l := _label_node(label, 13, MUTED)
	l.custom_minimum_size = Vector2(130, 0)
	row.add_child(l)
	var sl := HSlider.new()
	sl.min_value = 0
	sl.max_value = 100
	sl.step = 5
	sl.custom_minimum_size = Vector2(250, 22)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sl)
	box.add_child(row)
	return sl


func _build_settings() -> void:
	settings_panel = _panel(Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-210, -350, 210, 350))
	settings_panel.add_theme_stylebox_override("panel", _sb(Color(0.06, 0.08, 0.11, 0.97), Color(0.55, 0.66, 0.8), 2, 10))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	settings_panel.add_child(box)
	box.add_child(_label_node("Setări", 22, GOLD))
	vol_slider = _volume_row(box, "Volum")
	vol_slider.value_changed.connect(func(x): settings.volume = x / 100.0; _apply_settings(false); _save_settings(); sfx.play("ui"))
	sfx_slider = _volume_row(box, "Efecte sonore")
	sfx_slider.value_changed.connect(func(x): settings.sfx_volume = x / 100.0; _apply_settings(false); _save_settings(); sfx.play("buy"))
	music_slider = _volume_row(box, "Muzică")
	music_slider.value_changed.connect(func(x): settings.music_volume = x / 100.0; _apply_settings(false); _save_settings())
	box.add_child(_label_node("Fereastră", 13, MUTED))
	window_pick = OptionButton.new()
	for m in WINDOW_MODES:
		window_pick.add_item(tr(m[0]))
	window_pick.item_selected.connect(func(i): settings.window = i; _apply_settings(true); _save_settings())
	box.add_child(window_pick)
	box.add_child(_label_node("Limbă", 13, MUTED))
	lang_pick = OptionButton.new()
	for l in Loc.LANGS:
		lang_pick.add_item(l[1])   # numele limbilor rămân în limba lor
	lang_pick.item_selected.connect(func(i): _set_language(Loc.LANGS[i][0], true))
	box.add_child(lang_pick)
	box.add_child(_label_node("Calitate grafică", 13, MUTED))
	var quality_row := HBoxContainer.new()
	quality_pick = OptionButton.new()
	quality_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for n in Quality.NAMES:
		quality_pick.add_item(tr(n))
	quality_pick.item_selected.connect(_set_quality)
	quality_row.add_child(quality_pick)
	quality_restart = _button("Repornește", _restart_game, 14)
	quality_restart.tooltip_text = tr("Rendererul se schimbă doar la pornire. Repornește jocul pentru a aplica presetarea.")
	quality_restart.visible = false
	quality_row.add_child(quality_restart)
	box.add_child(quality_row)
	box.add_child(_label_node("Însoțitor", 13, MUTED))
	avatar_pick = _button(tr(AvatarView.kind_name(0)), _open_companion_picker, 14)
	box.add_child(avatar_pick)
	box.add_child(_label_node("Mod de joc", 13, MUTED))
	mode_pick = OptionButton.new()
	for m in MATCH_MODES:
		mode_pick.add_item(tr(m[1]))
	mode_pick.item_selected.connect(_set_match_mode)
	box.add_child(mode_pick)
	box.add_child(_label_node("Intensitatea efectelor (scântei, raze, străluciri)", 13, MUTED))
	fx_slider = HSlider.new()
	fx_slider.min_value = 0
	fx_slider.max_value = 100
	fx_slider.step = 25
	fx_slider.tick_count = 5
	fx_slider.ticks_on_borders = true
	fx_slider.value_changed.connect(func(x): settings.effects = x / 100.0; _apply_settings(false); _save_settings())
	box.add_child(fx_slider)
	camera_check = CheckBox.new()   # G9: apropierea camerei în luptă și tremurul la loviturile mari
	camera_check.text = "Mișcarea camerei (apropiere și tremur în luptă)"
	camera_check.button_pressed = true
	camera_check.toggled.connect(func(on: bool): settings.camera_motion = on; _save_settings())
	box.add_child(camera_check)
	follow_check = CheckBox.new()   # A2: urmărirea însoțitorului, doar când camera e apropiată
	follow_check.text = "Camera urmărește însoțitorul (la zoom)"
	follow_check.toggled.connect(func(on: bool): settings.camera_follow = on; _save_settings())
	box.add_child(follow_check)
	box.add_child(_label_node("Text de luptă (cifre de daună și numele abilităților)", 13, MUTED))
	ctext_pick = OptionButton.new()
	for t in ["Complet", "Redus", "Oprit"]:
		ctext_pick.add_item(tr(t))
	ctext_pick.item_selected.connect(func(i: int): settings.combat_text = COMBAT_TEXT[i]; _save_settings())
	box.add_child(ctext_pick)
	var hint_row := HBoxContainer.new()   # L6: indiciile primei partide
	hint_check = CheckBox.new()
	hint_check.text = "Indicii pentru începători"
	hint_check.button_pressed = true
	hint_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_check.toggled.connect(func(on: bool): settings.hints = on; _save_settings())
	hint_row.add_child(hint_check)
	var hint_reset := _button("Resetează indiciile", _reset_hints, 13)
	hint_reset.name = "HintReset"
	hint_row.add_child(hint_reset)
	box.add_child(hint_row)
	box.add_child(_label_node("Server online (adresă:port)", 13, MUTED))
	server_edit = LineEdit.new()
	server_edit.max_length = 80
	server_edit.placeholder_text = default_server()
	server_edit.text_changed.connect(func(t: String): settings.server = t.strip_edges() if t.strip_edges() != "" else default_server(); _save_settings())
	box.add_child(server_edit)
	btn_online = _button("Joacă online", _open_online, 14)
	box.add_child(btn_online)
	box.add_child(_button("Închide · O / Esc", _toggle_settings, 14))
	box.add_child(_label_node("PFP v%s" % str(ProjectSettings.get_setting("application/config/version", "?")), 11, MUTED))
	for sl in [vol_slider, sfx_slider, music_slider, fx_slider]:   # glisorul nu desenează focusul: șina devine aurie cât are focus
		var track := _sb(Color(1.0, 0.9, 0.45), Color(1.0, 0.9, 0.45), 0, 3)
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		sl.focus_entered.connect(func(): sl.add_theme_stylebox_override("slider", track))
		sl.focus_exited.connect(func(): sl.remove_theme_stylebox_override("slider"))
	settings_panel.visible = false


## Schimbă limba: textele fixe se retraduc singure (Godot), cele asamblate se reconstruiesc din starea jocului.
func _set_language(code: String, save: bool) -> void:
	Loc.set_lang(code)
	settings.language = Loc.lang
	for i in WINDOW_MODES.size():
		window_pick.set_item_text(i, tr(WINDOW_MODES[i][0]))
	for i in MATCH_MODES.size():
		mode_pick.set_item_text(i, tr(MATCH_MODES[i][1]))
	avatar_pick.text = tr(AvatarView.kind_name(settings.avatar))
	if companion_picker != null:
		companion_picker.refresh(settings.avatar)
	for i in Quality.NAMES.size():
		quality_pick.set_item_text(i, tr(Quality.NAMES[i]))
	quality_restart.tooltip_text = tr("Rendererul se schimbă doar la pornire. Repornește jocul pentru a aplica presetarea.")
	ui_sig.clear()
	if state != null and not state.is_empty():
		if result_panel.visible:
			_refresh_result()
		_refresh_ui()
		if visited_id != 0:
			_refresh_scout_info(Logic.team_of(state, state.players[visited_id]))
	if save:
		_save_settings()


## Alegerea presetării: se aplică imediat ce se poate; rendererul nou cere repornire (override.cfg e scris acum).
func _set_quality(index: int) -> void:
	settings.quality = index
	_apply_quality()
	_save_settings()


func _interactive() -> bool:
	return not args.has("scenario") and not args.has("autoplay") and DisplayServer.get_name() != "headless"


func _apply_quality() -> void:
	var preset := clampi(int(settings.quality), 0, 2)
	var res := Quality.apply(preset, env, sun_light, get_viewport())
	quality_level = res.level
	if arena != null:
		arena.set_level(quality_level)
	_apply_look()
	glow_base = res.base_glow
	_apply_settings(false)
	var pending := Quality.renderer_for(preset) != Quality.running_renderer()
	if _interactive() and not args.has("quality"):
		if not Quality.override_matches(preset):
			Quality.write_override(preset)
	quality_pick.select(preset)
	quality_restart.visible = pending and not args.has("quality")


## Pasul G9, pe nivel: shaderul dalelor (ieftin la Low), umbrele dalelor, umbra-pată (mai închisă la Low, unde nu e
## SSAO), adâncimea de câmp și vigneta (doar Medium/High).
func _apply_look() -> void:
	var cheap := quality_level == 0
	for t in tiles + pads:
		if t.mat is ShaderMaterial:
			t.mat.shader = Toon.shader(Toon.HEX, cheap)
		if t.has("mesh"):
			t.mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if cheap else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_blob_material().albedo_color = Color(0, 0, 0, 0.55 if cheap else 0.32)
	if vignette != null:
		vignette.visible = not cheap
	_update_dof()


func _restart_game() -> void:
	_save_settings()
	OS.set_restart_on_exit(true, OS.get_cmdline_args())
	get_tree().quit()


func _set_avatar(index: int) -> void:
	settings.avatar = AvatarView.kind_index(index)
	avatar.setup(settings.avatar)
	avatar.set_hp(int(state.players[0].hp), true)
	avatar.place(avatar.home)
	avatar.cheer()
	avatar_pick.text = tr(AvatarView.kind_name(settings.avatar))
	if companion_picker != null:
		companion_picker.refresh(settings.avatar)
	_save_settings()


## Ecranul de alegere: șase cartonașe cu previzualizare 3D animată (companion_picker.gd). Se construiește la prima deschidere.
func _open_companion_picker() -> void:
	if companion_panel == null:
		companion_panel = _panel(Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-430, -270, 430, 270))
		companion_panel.name = "CompanionPanel"
		companion_panel.add_theme_stylebox_override("panel", _sb(Color(0.06, 0.08, 0.11, 0.98), Color(0.55, 0.66, 0.8), 2, 10))
		companion_picker = preload("res://scripts/companion_picker.gd").new()
		companion_panel.add_child(companion_picker)
		companion_picker.build()
		companion_picker.chosen.connect(func(i: int): sfx.play("ui"); _set_avatar(i))
		companion_picker.closed.connect(_close_companion_picker)
	companion_picker.refresh(settings.avatar)
	companion_panel.visible = true
	if settings_panel.visible:
		settings_panel.visible = false


func _close_companion_picker() -> void:
	if companion_panel != null:
		companion_panel.visible = false
	settings_panel.visible = true


func _set_match_mode(index: int) -> void:
	settings.match_mode = MATCH_MODES[index][0]
	_arm_phase()
	_refresh_phase_label(Time.get_ticks_msec())
	_save_settings()


## Ajutorul (L3, F1 sau „?”): tastele, scoase de pe ecran; L6 adaugă glosarul în `help_box`.
const HELP_KEYS := [
	["Trage / clic-clic", "mută o unitate sau echipează un obiect"],
	["Clic pe o ofertă", "cumpără"],
	["Clic dreapta pe o ofertă", "detaliile ofertei"],
	["Clic dreapta pe un loc liber", "mută însoțitorul, pe tablă sau pe platformă"],
	["Clic dreapta pe un glob", "însoțitorul merge și culege prada"],
	["Rotița · clic mijloc tras", "zoom spre cursor · panoramare"],
	["Home · dublu clic mijloc", "cadrul implicit al camerei"],
	["Z · X · C", "însoțitorul: salut · dans · supărare"],
	["Săgeți + Enter", "cursorul pe tablă și bancă"],
	["Tab", "trece prin butoane"],
	["Q · W", "tabla rivalului anterior · următor; în luptă, lupta lui"],
	["D", "magazin nou (reroll)"],
	["F", "cumpără XP"],
	["L", "blochează magazinul"],
	["E", "vinde unitatea aleasă sau de sub cursor"],
	["Spațiu", "luptă / continuă"],
	["V · S", "viteza luptei · sari lupta"],
	["1 · 2 · 3", "alege recompensa"],
	["R", "rețetele"],
	["Alt", "costul unităților de pe tablă"],
	["O", "Setări"],
	["F1 · ?", "acest ecran"],
	["Esc", "anulează / închide"],
	["▲ / ■", "unitățile tale / ale adversarului"],
]


func _build_help() -> void:
	help_panel = _panel(Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-360, -260, 360, 260))
	help_panel.name = "HelpPanel"
	help_panel.add_theme_stylebox_override("panel", _sb(Color(0.06, 0.08, 0.11, 0.97), Color(0.55, 0.66, 0.8), 2, 10))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	help_panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := _label_node("Ajutor · F1", 22, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("Închide · Esc", _toggle_help, 12))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	help_box = VBoxContainer.new()
	help_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_box.add_theme_constant_override("separation", 6)
	scroll.add_child(help_box)
	help_box.add_child(_label_node("Taste", 15, MUTED))
	var grid := GridContainer.new()
	grid.name = "HelpKeys"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	help_box.add_child(grid)
	for pair in HELP_KEYS:
		var k := _label_node(pair[0], 14, GOLD)
		k.custom_minimum_size.x = 220
		grid.add_child(k)
		grid.add_child(_label_node(pair[1], 14, TEXT))
	help_box.add_child(_label_node("Glosar", 15, MUTED))   # L6
	var glossary := GridContainer.new()
	glossary.name = "HelpGlossary"
	glossary.columns = 2
	glossary.add_theme_constant_override("h_separation", 18)
	glossary.add_theme_constant_override("v_separation", 6)
	help_box.add_child(glossary)
	for pair in Hints.GLOSSARY:
		var term := _label_node(pair[0], 14, GOLD)
		term.custom_minimum_size.x = 130
		term.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		glossary.add_child(term)
		var def := _label_node(pair[1], 14, TEXT)
		def.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		def.custom_minimum_size.x = 440
		def.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		glossary.add_child(def)
	help_panel.visible = false


func _toggle_help() -> void:
	help_panel.visible = not help_panel.visible
	if help_panel.visible and settings_panel.visible:
		_toggle_settings()


func _toggle_settings() -> void:
	settings_panel.visible = not settings_panel.visible
	if settings_panel.visible:
		vol_slider.grab_focus()
	else:
		get_viewport().gui_release_focus()


func _open_online() -> void:
	if settings_panel.visible:
		_toggle_settings()
	online_ui.open_menu()


## Adresa implicită a serverului. Se citește `online.json` de lângă executabil (editabil fără rebuild, în jocul exportat),
## apoi `res://data/online.json` (din proiect sau din pachet). Alegerea din Setări are întâietate.
func default_server() -> String:
	for path in [OS.get_executable_path().get_base_dir().path_join("online.json"), "res://data/online.json"]:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var parsed = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary and String(parsed.get("server", "")).strip_edges() != "":
			return String(parsed.server).strip_edges()
	return "127.0.0.1:24680"


func _settings_path() -> String:
	return String(args.get("settings", SETTINGS_PATH))


func _load_settings() -> void:
	var first_quality := false
	var cf := ConfigFile.new()
	if cf.load(_settings_path()) == OK:
		settings.volume = clampf(float(cf.get_value("audio", "volume", settings.volume)), 0.0, 1.0)
		settings["sfx_volume"] = clampf(float(cf.get_value("audio", "sfx_volume", settings.get("sfx_volume", 1.0))), 0.0, 1.0)
		settings["music_volume"] = clampf(float(cf.get_value("audio", "music_volume", settings.get("music_volume", 0.6))), 0.0, 1.0)
		settings.window = clampi(int(cf.get_value("display", "window", settings.window)), 0, WINDOW_MODES.size() - 1)
		settings.effects = clampf(float(cf.get_value("display", "effects", settings.effects)), 0.0, 1.0)
		settings.camera_motion = bool(cf.get_value("display", "camera_motion", true))
		settings.camera_follow = bool(cf.get_value("display", "camera_follow", false))
		settings.combat_text = String(cf.get_value("display", "combat_text", "reduced"))
		if not COMBAT_TEXT.has(settings.combat_text):
			settings.combat_text = "reduced"
		settings.language = String(cf.get_value("general", "language", Loc.DEFAULT))
		settings.hints = bool(cf.get_value("hints", "enabled", true))
		hints_seen = Hints.load_seen(cf)
		settings.quality = clampi(int(cf.get_value("display", "quality", -1)), -1, 2)
	if args.has("combat-text") and COMBAT_TEXT.has(String(args["combat-text"])):   # --combat-text=full|reduced|off (probe): nu se salvează
		settings.combat_text = String(args["combat-text"])
	if args.has("quality"):   # --quality=0|1|2 (probe): nu se salvează
		settings.quality = clampi(int(args.quality), 0, 2)
	elif not _interactive():   # scenariile și testele rămân pe Low, ca capturile și etaloanele
		settings.quality = 0
	elif int(settings.quality) < 0:   # prima pornire: GPU dedicat → Medium (Forward+), altfel Low
		settings.quality = Quality.auto_preset()
		first_quality = true
	settings.server = String(cf.get_value("online", "server", default_server()))   # alegerea utilizatorului bate online.json
	settings.nick = String(cf.get_value("online", "nick", settings.get("nick", "")))
	settings.avatar = AvatarView.load_kind(cf, int(settings.get("avatar", 0)))
	avatar_pick.text = tr(AvatarView.kind_name(settings.avatar))
	if avatar.kind != settings.avatar:
		avatar.setup(settings.avatar)
	server_edit.text = settings.server
	var code := String(cf.get_value("general", "match_mode", "standard"))
	var index := MATCH_MODES.find_custom(func(m): return m[0] == code)
	index = maxi(0, index)
	settings.match_mode = MATCH_MODES[index][0]
	mode_pick.select(index)
	if not args.has("lang"):   # --lang=ro|en are întâietate (probe și teste)
		_set_language(settings.language, false)
	lang_pick.select(Loc.LANGS.find_custom(func(l): return l[0] == Loc.lang))
	vol_slider.set_value_no_signal(settings.volume * 100.0)
	sfx_slider.set_value_no_signal(float(settings.get("sfx_volume", 1.0)) * 100.0)
	music_slider.set_value_no_signal(float(settings.get("music_volume", 0.6)) * 100.0)
	fx_slider.set_value_no_signal(settings.effects * 100.0)
	camera_check.set_pressed_no_signal(settings.camera_motion)
	follow_check.set_pressed_no_signal(settings.camera_follow)
	hint_check.set_pressed_no_signal(settings.hints)
	ctext_pick.select(maxi(0, COMBAT_TEXT.find(settings.combat_text)))
	window_pick.select(settings.window)
	_apply_quality()
	if first_quality:
		_save_settings()
	# Proba automată și testele își aleg singure fereastra (--resolution); setarea se aplică doar la joc normal.
	_apply_settings(not args.has("scenario") and DisplayServer.get_name() != "headless")


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "volume", settings.volume)
	cf.set_value("audio", "sfx_volume", settings.get("sfx_volume", 1.0))
	cf.set_value("audio", "music_volume", settings.get("music_volume", 0.6))
	cf.set_value("display", "window", settings.window)
	cf.set_value("display", "effects", settings.effects)
	cf.set_value("display", "camera_motion", settings.camera_motion)
	cf.set_value("display", "camera_follow", settings.camera_follow)
	cf.set_value("display", "combat_text", settings.combat_text)
	if _interactive() and not args.has("quality"):
		cf.set_value("display", "quality", settings.quality)
	cf.set_value("general", "language", settings.language)
	cf.set_value("hints", "enabled", settings.hints)
	for id in hints_seen:
		cf.set_value("hints", id, true)
	cf.set_value("general", "match_mode", settings.match_mode)
	AvatarView.save_kind(cf, settings.avatar)
	if String(settings.get("server", "")) != default_server():   # doar o alegere proprie se păstrează; implicitul rămâne în online.json
		cf.set_value("online", "server", settings.server)
	cf.set_value("online", "nick", settings.get("nick", ""))
	cf.save(_settings_path())


func _apply_settings(window: bool) -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(bus, settings.volume <= 0.001)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(settings.volume, 0.001)))
	Sfx.set_bus_linear(Sfx.SFX_BUS, float(settings.get("sfx_volume", 1.0)))
	Sfx.set_bus_linear(Music.BUS, float(settings.get("music_volume", 0.6)))
	fx_level = settings.effects
	if vfx != null:
		vfx.intensity = fx_level
	if env != null:
		env.glow_intensity = glow_base * lerpf(0.3, 1.0, fx_level)
	if window:
		var size: Vector2i = WINDOW_MODES[settings.window][1]
		if size == Vector2i.ZERO:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			size = Vector2i(mini(size.x, screen.size.x), mini(size.y, screen.size.y))
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(screen.position + (screen.size - size) / 2)


# ───────────────────────── Motive de indisponibilitate (doar citesc starea) ─────────────────────────

func buy_block_reason(i: int) -> String:
	var line = state.shop[i]
	if line == null:
		return tr("Vândut")
	if not _shopping():
		return tr("Doar în pregătire") if not Logic.live_shop() else tr("Închis până la pregătire")
	var cost: int = Logic.species[line].cost
	if state.gold < cost:
		return tr("Lipsesc %d ●") % (cost - state.gold)
	var evolves: bool = Logic.will_evolve(state, line) if _planning() else Logic.evolution_matches(state, {"id": "", "line": line, "rank": 0}).filter(func(e): return e.zone == "bench").size() >= Logic.rules.copiesToEvolve - 1
	if state.bench.find(null) < 0 and not evolves:
		return tr("Banca e plină")
	return ""


func xp_block_reason() -> String:
	if not _shopping():
		return tr("XP doar în pregătire") if not Logic.live_shop() else tr("XP: închis până la pregătire")
	if state.level == Logic.rules.maximumLevel:
		return tr("Nivel maxim")
	if state.gold < Logic.rules.xpCost:
		return tr("XP: lipsesc %d ●") % (Logic.rules.xpCost - state.gold)
	return ""


func reroll_block_reason() -> String:
	if not _shopping():
		return tr("Reroll doar în pregătire") if not Logic.live_shop() else tr("Reroll: închis până la pregătire")
	if state.gold < Logic.rules.rerollCost:
		return tr("Reroll: lipsesc %d ●") % (Logic.rules.rerollCost - state.gold)
	return ""


## Nota de pe butonul de luptă: de ce nu se poate apăsa sau ce merită făcut înainte.
func fight_note() -> String:
	if state.phase == "combat":
		return tr("lupta e în curs")
	if state.phase != "planning":
		return tr("după rezultat")
	var free_slots: int = state.level - Logic.deployed(state).size()
	if Logic.deployed(state).is_empty():
		return tr("tabla e goală!")
	return ""   # L5 §4.8: locul liber nu mai e scris pe buton; „Tablă n/m” pulsează în F1 și apare în B


func _pick_item(i: int) -> void:
	if not _shopping():
		return
	item_pick = -1 if item_pick == i else i
	selected = null
	recipe_panel.set_picked(state.bag[item_pick] if item_pick >= 0 and Logic.is_component(state.bag[item_pick]) else "")
	_refresh_ui()


func _toggle_recipes() -> void:
	if not Logic.v1_active:
		return
	var owned := {}
	for key in state.bag:
		if Logic.is_component(key):
			owned[key] = owned.get(key, 0) + 1
	recipe_panel.toggle(state.bag[item_pick] if item_pick >= 0 and item_pick < state.bag.size() and Logic.is_component(state.bag[item_pick]) else "", owned)


## Previzualizarea la trecerea cu o componentă aleasă peste o unitate: ce rezultă (sau de ce nu se poate).
func _equip_preview_text(unit: Dictionary, key: String) -> String:
	var preview: Dictionary = Logic.equip_preview(unit, key)
	if not preview.ok:
		return tr("Unitatea are deja 3 obiecte.")
	if preview.combined != "":
		var made: Dictionary = Logic.items[preview.combined]
		return tr("Combinare: %s + %s → %s") % [tr(Logic.item_def(preview.from).label), tr(Logic.item_def(key).label), tr(made.label)] + "\n" + tr(made.description)
	return tr("Se echipează: %s (%d/%d obiecte)") % [tr(Logic.item_def(key).label), preview.items.size(), Logic.MAX_ITEMS]


func _show_banner(text: String, ms: float, color := TEXT) -> void:
	banner.text = text
	var size := 34   # textele lungi (lanțul unei evoluții duble, numele în engleză) se micșorează ca să încapă în lățimea panoului
	var font := banner.get_theme_font("font")
	while size > 18 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > 800.0:
		size -= 2
	banner.add_theme_font_size_override("font_size", size)
	banner.add_theme_color_override("font_color", color)
	banner_until = Time.get_ticks_msec() + ms


# ───────────────────────── Scenariu automat (mouse simulat) și capturi ─────────────────────────

func _to_window(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p


func _send_motion(p: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = _to_window(p)
	m.global_position = m.position
	m.device = SCENARIO_DEVICE
	Input.parse_input_event(m)
	await get_tree().process_frame
	await get_tree().process_frame


func _send_button(p: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var b := InputEventMouseButton.new()
	b.position = _to_window(p)
	b.global_position = b.position
	b.device = SCENARIO_DEVICE
	b.button_index = button
	b.pressed = pressed
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(b)
	await get_tree().process_frame
	await get_tree().process_frame


func _click(p: Vector2) -> void:
	await _send_motion(p)
	await _send_button(p, true)
	await _send_button(p, false)
	await _wait(0.25)


## Clic dreapta (L3: deschide detaliile unei oferte din magazin).
func _right_click(p: Vector2) -> void:
	await _send_motion(p)
	await _send_button(p, true, MOUSE_BUTTON_RIGHT)
	await _send_button(p, false, MOUSE_BUTTON_RIGHT)
	await _wait(0.25)


## Tragere cu mouse-ul (L2: obiectele din grilă pe unități): apăsare, mișcare în pași, eliberare.
func _drag(from: Vector2, to: Vector2, release := true) -> void:
	await _send_motion(from)
	await _send_button(from, true)
	for i in range(1, 7):
		await _send_motion(from.lerp(to, i / 6.0))
	await _wait(0.2)
	if release:
		await _send_button(to, false)
		await _wait(0.25)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = pressed
		k.device = SCENARIO_DEVICE
		Input.parse_input_event(k)
		await get_tree().process_frame
	await _wait(0.25)


func _screen_of(v: Dictionary) -> Vector2:
	return camera.unproject_position(v.root.position + Vector3(0, v.height * 0.5, 0))


## Așteaptă (cel mult 1,5 s) momentul în care un arc atacator → țintă e întins, ca să apară în captură.
func _wait_for_link() -> void:
	for i in 90:
		var now := float(Time.get_ticks_msec())
		for l in links:
			if now - l.t0 > l.dur * 0.3 and now - l.t0 < l.dur * 0.5:
				return
		await get_tree().process_frame


func _center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(name: String) -> void:
	if not args.has("shots"):
		return
	await RenderingServer.frame_post_draw
	var path: String = args.shots.path_join("%s-%s-%s.jpg" % [args.get("prefix", "pfp-03b"), args.get("tag", "x"), name])
	get_viewport().get_texture().get_image().save_jpg(path, 0.88)
	print("SHOT ", path)


func _view_named(name: String):
	for v in views.values():
		if Logic.describe(v.unit).name == name:
			return v
	return null


## Fluxul din DESIGN.md („Scenariu reproductibil”), jucat prin evenimente de mouse și taste injectate
## în aceeași coadă de intrare ca dispozitivele reale; la final compară cu engine-scenario.json.
func _run_scenario() -> void:
	var log := []
	await _wait(2.2)
	await _send_motion(_screen_of(_view_named("Coralici")))
	await _wait(0.6)
	await _shot("01-pregatire-hover")
	await _key(KEY_F)
	log.append("F: aur %d, XP %d/%d" % [state.gold, state.xp, Logic.rules.levelXp[str(state.level)]])
	await _click(_center(cards[0].btn))
	await _click(_center(cards[1].btn))
	await _wait(0.75)
	await _shot("02-evolutie")
	await _wait(1.2)
	log.append("cumpărări: aur %d, tablă %s" % [state.gold, _view_named("Recifon") != null])
	await _click(_center(items_box.get_child(0)))
	await _wait(0.2)
	await _shot("03-obiect-ales")
	await _click(_screen_of(_view_named("Recifon")))
	log.append("echipare: %s" % str(state.board[3].item if state.board[3] != null else null))
	var bulba = _view_named("Mușchiel")
	var target := camera.unproject_position(tile_pos(Logic.home_tile(4)))
	await _send_motion(_screen_of(bulba))
	await _send_button(_screen_of(bulba), true)
	for i in range(1, 13):
		await _send_motion(_screen_of(bulba).lerp(target, i / 12.0))
	await _wait(0.3)
	await _shot("04-plasare-drag")
	await _send_button(target, false)
	await _wait(0.5)
	log.append("plasare: slot 4 = %s" % (Logic.describe(state.board[4]).name if state.board[4] != null else "gol"))
	await _key(KEY_D)
	await _click(_screen_of(_view_named("Jărăluș")))
	await _send_motion(camera.unproject_position(tile_pos(Logic.home_tile(19))))
	await _wait(0.3)
	await _shot("05-selectie-clic")
	await _key(KEY_ESCAPE)
	await _send_motion(_screen_of(_view_named("Recifon")))
	await _wait(0.3)
	await _shot("06-pregatire-final")
	await _click(_center(btn_fight))
	await _wait(3.0)
	await _wait_for_link()
	await _shot("07-lupta")
	await _wait(1.4)
	await _wait_for_link()
	await _shot("08-lupta")
	while not result_shown:
		await _wait(0.2)
	await _wait(0.4)
	await _shot("09-rezultat")
	await _click(_center(btn_continue))
	await _wait(1.0)
	await _shot("10-runda-2-2")
	_compare(log)
	get_tree().quit()


## Pasul 04: cumpărare (clic), plasare (tragere), reroll (D), XP (F), blocare (clic), vânzare (clic + E),
## cu invariantul stocului verificat după fiecare pas. Rulare: --scenario=economy --shots=<dir> --tag=<nume>.
func _run_economy_scenario() -> void:
	var log := []
	var res := {"ok": true}
	var step := func(name: String, cond: bool, detail: String) -> void:
		res.ok = res.ok and cond
		var line := "%s %s: %s | stoc %s" % ["OK" if cond else "DIF", name, detail, "echilibrat" if Logic.stock_balanced(state) else "NEECHILIBRAT"]
		log.append(line)
		print("ECON ", line)
		res.ok = res.ok and Logic.stock_balanced(state)
	await _wait(2.2)
	await _shot("e01-pregatire-stoc")
	var offers_before: Array = state.shop.duplicate()
	var bulb_stock: int = state.pool.musciel
	await _click(_center(cards[2].btn))   # Mușchiel, 1 aur
	step.call("cumpărare cu mouse-ul", state.gold == 7 and state.shop[2] == null and Logic.owned(state).size() == 4,
		"aur %d, oferte %d, unități %d" % [state.gold, state.shop.count(null) * -1 + 5, Logic.owned(state).size()])
	step.call("cumpărarea nu atinge stocul", state.pool.musciel == bulb_stock, "Mușchiel stoc %d → %d" % [bulb_stock, state.pool.musciel])
	await _shot("e02-dupa-cumparare")
	var bulba = _view_named("Mușchiel")
	var target := camera.unproject_position(tile_pos(Logic.home_tile(4)))
	await _send_motion(_screen_of(bulba))
	await _send_button(_screen_of(bulba), true)
	for i in range(1, 13):
		await _send_motion(_screen_of(bulba).lerp(target, i / 12.0))
	await _send_button(target, false)
	await _wait(0.4)
	step.call("plasare prin tragere", state.board[4] != null and state.bench[0] == null, "tablă[4] = %s" % (Logic.describe(state.board[4]).name if state.board[4] != null else "gol"))
	var gold_before: int = state.gold
	await _key(KEY_D)
	step.call("reroll cu D", state.gold == gold_before - Logic.rules.rerollCost and Logic.owned(state).size() == 4 and state.shop.count(null) == 0,
		"aur %d → %d, 5 oferte noi: %s" % [gold_before, state.gold, str(state.shop)])
	await _shot("e03-dupa-reroll")
	var xp_before: int = state.xp
	await _key(KEY_F)
	step.call("XP cu F", state.xp == xp_before + Logic.rules.xpPurchase or state.level > 3, "aur %d, XP %d/%d, nivel %d" % [state.gold, state.xp, Logic.rules.levelXp[str(state.level)], state.level])
	await _click(_center(btn_lock))
	var locked_offers: Array = state.shop.duplicate()
	step.call("blocare cu mouse-ul", state.locked, "magazin blocat, butonul scrie „%s”" % btn_lock.text)
	await _shot("e04-blocat")
	await _click(_screen_of(_view_named("Mușchiel")))
	var sell_gold: int = state.gold
	var stock_line: int = state.pool.musciel
	await _key(KEY_E)
	step.call("vânzare cu E", state.gold == sell_gold + 1 and state.pool.musciel == stock_line + 1 and Logic.owned(state).size() == 3,
		"aur %d → %d, stoc Mușchiel %d → %d" % [sell_gold, state.gold, stock_line, state.pool.musciel])
	await _shot("e05-dupa-vanzare")
	await _click(_center(btn_fight))
	await _wait(1.0)
	step.call("blocarea păstrată în luptă", state.shop == locked_offers, "ofertele neatinse")
	while not result_shown:
		await _wait(0.2)
	await _click(_center(btn_continue))
	await _wait(1.0)
	step.call("magazin blocat la trecerea rundei", state.shop == locked_offers and not state.locked, "aceleași oferte în %s, blocarea consumată" % _label())
	await _shot("e06-runda-urmatoare")
	var ok: bool = res.ok
	print("ECON ", "OK" if ok else "DIF", " (", offers_before.size(), " oferte la start)")
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("economy-scenario-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "steps": log}, "  "))
	get_tree().quit(0 if ok else 1)


## Țintirea: centrul și șase puncte din interiorul fiecărui hexagon și loc din bancă trebuie să dea exact acel loc,
## iar toate locurile trebuie să se vadă în zona liberă de panouri. Întoarce lista nepotrivirilor (goală = corect).
func targeting_errors() -> Array:
	var errs: Array = []
	var safe := safe_rect().grow(4.0)
	var spots: Array = []
	for slot in Logic.side_size:
		spots.append({"zone": "board", "slot": slot})
	for slot in Logic.rules.benchSize:
		spots.append({"zone": "bench", "slot": slot})
	for sp in spots:
		var c := slot_pos(sp.zone, sp.slot)
		var reach := R * 0.62 if sp.zone == "board" else 0.55
		for i in 7:
			var a := TAU * i / 6.0
			var p := c + (Vector3(cos(a), 0, sin(a)) * reach if i < 6 else Vector3.ZERO)
			var scr := camera.unproject_position(p)
			var got = _slot_at(scr)
			if got == null or got.zone != sp.zone or got.slot != sp.slot:
				errs.append("%s %d (punct %d) → %s" % [sp.zone, sp.slot, i, str(got)])
			if i == 6 and not safe.has_point(scr):
				errs.append("%s %d în afara zonei libere: %s" % [sp.zone, sp.slot, str(scr)])
	return errs


## Pasul 10: drumul unui jucător nou fără ghid — cumpărare (mouse și tastatură), evoluție, echipare (tastatură),
## plasare (tragere, clic-clic pe un hexagon acoperit de alt model, săgeți + Enter), setări salvate, luptă și rezultat.
## Rulare: --scenario=ux --shots=<dir> --tag=<rezoluție> --prefix=pfp-10 --settings=<fișier temporar>.
func _run_ux_scenario() -> void:
	var log := []
	var res := {"ok": true}
	var step := func(name: String, cond: bool, detail: String) -> void:
		res.ok = res.ok and cond
		var line := "%s %s: %s" % ["OK" if cond else "DIF", name, detail]
		log.append(line)
		print("UX ", line)
	sfx.history.clear()
	var vp := get_viewport().get_visible_rect().size
	print("UX fereastră %s, interfață %s" % [str(DisplayServer.window_get_size()), str(vp)])
	await _wait(2.0)
	var errs := targeting_errors()
	step.call("țintirea hexagoanelor", errs.is_empty(), "%d locuri × 7 puncte, %d nepotriviri %s" % [Logic.side_size + Logic.rules.benchSize, errs.size(), str(errs.slice(0, 3))])
	step.call("se văd aurul, nivelul și locurile", gold_label.text.contains(str(state.gold)) and level_label.text.contains(str(state.level)) and board_label.text.begins_with(tr("Tablă %d/%d").split(" ")[0]),
		"%s · %s · %s" % [gold_label.text, level_label.text, board_label.text])
	await _send_motion(_screen_of(_view_named("Coralici")))
	await _wait(0.4)
	await _shot("01-start-inspector")

	# Cumpărare cu mouse-ul, apoi cu tastatura (Tab, Enter): a treia copie Coralici evoluează.
	var gold0: int = state.gold
	await _click(_center(cards[0].btn))
	step.call("cumpărare cu mouse-ul", state.shop[0] == null and state.gold < gold0, "aur %d → %d" % [gold0, state.gold])
	await _send_motion(Vector2(vp.x * 0.5, 40))
	await _key(KEY_TAB)
	var focused := get_viewport().gui_get_focus_owner()
	step.call("Tab aduce focusul în magazin", is_same(focused, cards[1].btn), "focus pe %s" % (focused.name if focused else "nimic"))
	await _shot("02-focus-tastatura")
	var evo0 := evolutions
	await _key(KEY_ENTER)
	await _wait(0.5)
	await _shot("03-evolutie")
	await _wait(1.8)
	step.call("cumpărare cu Enter și evoluție", evolutions == evo0 + 1 and _view_named("Recifon") != null, "evoluții %d → %d" % [evo0, evolutions])
	await _key(KEY_ESCAPE)
	step.call("Esc eliberează focusul", get_viewport().gui_get_focus_owner() == null, "")

	# Echipare din tastatură: obiectul cu clic, apoi săgeți până la Recifon și Enter.
	var wart = _view_named("Recifon")
	await _click(_center(items_box.get_child(0)))
	get_viewport().gui_release_focus()
	await _key(KEY_UP)
	while kb_slot != null and (kb_slot.zone != wart.zone or kb_slot.slot != wart.slot):
		var before: Dictionary = kb_slot.duplicate()
		var k: Key = KEY_UP if kb_slot.slot / cols > wart.slot / cols else (KEY_DOWN if kb_slot.slot / cols < wart.slot / cols else (KEY_LEFT if kb_slot.slot > wart.slot else KEY_RIGHT))
		await _key(k)
		if kb_slot == before:
			break
	await _shot("04-obiect-cursor")
	await _key(KEY_ENTER)
	step.call("echipare cu săgeți și Enter", wart.unit.item != null, "Recifon are %s" % str(wart.unit.item))

	# Tragere: Mușchiel din bancă pe tablă.
	var bulba = _view_named("Mușchiel")
	var free_slot := -1
	for slot in [4, 2, 5, 10]:
		if state.board[slot] == null:
			free_slot = slot
			break
	var target := camera.unproject_position(tile_pos(Logic.home_tile(free_slot)))
	await _send_motion(_screen_of(bulba))
	await _send_button(_screen_of(bulba), true)
	for i in range(1, 13):
		await _send_motion(_screen_of(bulba).lerp(target, i / 12.0))
	await _wait(0.2)
	await _shot("05-tragere")
	await _send_button(target, false)
	await _wait(0.5)
	step.call("plasare prin tragere", state.board[free_slot] != null and bulba.zone == "board", "Mușchiel pe locul %d" % free_slot)

	# Clic-clic pe un hexagon gol acoperit de modelul altei unități (cazul din 03b).
	var cover_slot := -1
	var cover_point := Vector2.ZERO
	for slot in Logic.side_size:
		if state.board[slot] != null or cover_slot >= 0:
			continue
		for k in 13:
			var off := Vector3.ZERO if k == 0 else Vector3(cos(TAU * k / 12.0), 0, sin(TAU * k / 12.0)) * R * (0.4 if k % 2 else 0.7)
			var scr := camera.unproject_position(tile_pos(Logic.home_tile(slot)) + off)
			var hit = _ray_unit(scr, bulba)
			if hit != null and _slot_at(scr) != null and _slot_at(scr).slot == slot:
				cover_slot = slot
				cover_point = scr
				print("UX hexagonul %d e acoperit de %s" % [slot, Logic.describe(hit.unit).name])
				break
	await _click(_screen_of(bulba))
	step.call("selectare cu clic", is_same(selected, bulba), "Mușchiel ales")
	await _send_motion(cover_point)
	await _wait(0.3)
	await _shot("06-clic-pe-hexagon-acoperit")
	await _click(cover_point)
	step.call("clic pe hexagonul acoperit", cover_slot >= 0 and bulba.zone == "board" and bulba.slot == cover_slot,
		"țintă %d, Mușchiel pe %d" % [cover_slot, bulba.slot])

	# Mutare doar din tastatură.
	var char_v = _view_named("Jărăluș")
	var from_slot: int = char_v.slot
	kb_slot = null
	await _key(KEY_UP)
	while kb_slot != null and kb_slot.slot != from_slot:
		var before2: Dictionary = kb_slot.duplicate()
		var k2: Key = KEY_UP if kb_slot.slot / cols > from_slot / cols else (KEY_DOWN if kb_slot.slot / cols < from_slot / cols else (KEY_LEFT if kb_slot.slot > from_slot else KEY_RIGHT))
		await _key(k2)
		if kb_slot == before2:
			break
	await _key(KEY_ENTER)
	var kb_sel := is_same(selected, char_v)
	await _key(KEY_DOWN)
	var dest: int = kb_slot.slot
	await _key(KEY_ENTER)
	step.call("mutare cu săgeți și Enter", kb_sel and char_v.slot == dest and dest != from_slot, "de pe %d pe %d" % [from_slot, char_v.slot])

	# Motive de indisponibilitate, după ce aurul s-a cheltuit.
	while state.gold >= Logic.rules.rerollCost and session.intent("reroll").ok:
		pass
	_refresh_ui()
	var why_cards := 0
	for c in cards:
		if c.btn.disabled and c.why.text != "":
			why_cards += 1
	step.call("motivele se văd lângă butoane", econ_reason.visible and econ_reason.text != "" and why_cards > 0,
		"„%s”, %d cărți cu motiv" % [econ_reason.text, why_cards])
	await _send_motion(Vector2(vp.x * 0.5, 40))
	await _shot("07-motive")

	# Setări: volum și efecte din tastatură, salvate și citite înapoi.
	await _key(KEY_O)
	var slider_focus := is_same(get_viewport().gui_get_focus_owner(), vol_slider)
	await _key(KEY_LEFT)
	await _key(KEY_LEFT)
	step.call("volumul din tastatură", slider_focus and is_equal_approx(settings.volume, 0.7), "focus pe glisor %s, volum %.2f" % [slider_focus, settings.volume])
	fx_slider.value = 50
	await _wait(0.2)
	await _shot("08-setari")
	var saved := ConfigFile.new()
	saved.load(_settings_path())
	var vol_saved := float(saved.get_value("audio", "volume", -1))
	var fx_saved := float(saved.get_value("display", "effects", -1))
	settings = {"volume": 1.0, "window": 0, "effects": 1.0}
	_load_settings()
	step.call("setări salvate și reîncărcate", is_equal_approx(vol_saved, settings.volume) and is_equal_approx(settings.effects, 0.5) and fx_level == 0.5,
		"volum %.2f, efecte %.2f" % [vol_saved, fx_saved])
	await _key(KEY_ESCAPE)
	settings.volume = 0.8
	_apply_settings(false)

	# Lupta și rezultatul.
	await _key(KEY_SPACE)
	step.call("Spațiu pornește lupta", state.phase == "combat", "faza %s" % state.phase)
	await _wait(2.4)
	await _wait_for_link()
	await _shot("09-lupta")
	while not result_shown:
		await _wait(0.2)
	await _wait(0.5)
	await _shot("10-rezultat")
	var heard: Array = sfx.history.duplicate()
	var need := ["buy", "evolve", "cast", "win" if state.result.winner == "home" else "lose"]
	var missing: Array = need.filter(func(n): return not heard.has(n))
	step.call("sunete distincte", missing.is_empty(), "lipsesc %s; auzite %s" % [str(missing), str(_unique(heard))])
	await _key(KEY_SPACE)
	await _wait(0.8)
	step.call("Spațiu continuă", state.phase == "planning", "runda %s" % _label())
	var ok: bool = res.ok
	print("UX ", "OK" if ok else "DIF")
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("ux-scenario-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "window": str(DisplayServer.window_get_size()), "ui": str(vp), "steps": log}, "  "))
	get_tree().quit(0 if ok else 1)


func _unique(list: Array) -> Array:
	var out: Array = []
	for x in list:
		if not out.has(x):
			out.append(x)
	return out


func _compare(log: Array) -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../docs/evidence/2026-11-24/scenario-etalon.json")))
	var last: Dictionary = ref.trace[ref.trace.size() - 1]
	var got := {"round": _label(), "gold": state.gold, "level": state.level, "xp": state.xp, "phase": state.phase}
	var checks := []
	for k in ["round", "gold", "level", "xp", "phase"]:
		var want = last[k]
		if typeof(want) == TYPE_FLOAT:
			want = int(want)
		checks.append({"field": k, "want": want, "got": got[k], "ok": want == got[k]})
	var board := []
	for e in Logic.deployed(state):
		board.append({"slot": e.slot, "name": Logic.describe(e.unit).name, "item": e.unit.item})
	var want_board := []
	for e in last.board:
		want_board.append({"slot": int(e.slot), "name": e.name, "item": e.item})
	checks.append({"field": "board", "want": want_board, "got": board, "ok": JSON.stringify(want_board) == JSON.stringify(board)})
	var standings := []
	var ranked: Array = state.players.duplicate()
	ranked.sort_custom(func(a, b): return a.hp > b.hp or (a.hp == b.hp and a.id < b.id))
	for p in ranked:
		standings.append({"name": p.name, "hp": p.hp})
	var want_st := []
	for p in ref.standings:
		want_st.append({"name": p.name, "hp": int(p.hp)})
	checks.append({"field": "standings", "want": want_st, "got": standings, "ok": JSON.stringify(want_st) == JSON.stringify(standings)})
	var all_ok := true
	for c in checks:
		all_ok = all_ok and c.ok
		print("CHECK %s %s: așteptat %s, obținut %s" % ["OK" if c.ok else "DIF", c.field, JSON.stringify(c.want), JSON.stringify(c.got)])
	for l in log:
		print("STEP ", l)
	var vp := get_viewport().get_visible_rect().size
	var report := {"seed": state.seed, "tag": args.get("tag", "x"), "window": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"canvas": [vp.x, vp.y], "gpu": RenderingServer.get_video_adapter_name(), "steps": log, "checks": checks, "ok": all_ok,
		"reference": "docs/evidence/2026-11-24/scenario-etalon.json (derivat din docs/evidence/2026-11-16/engine-scenario.json)"}
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("round-scenario-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "  "))
	print("SCENARIO ", "OK" if all_ok else "DIF")


## Pasul 05: mutarea unei unități schimbă cine ajunge primul la țintă. Aceeași țintă (Spinoc), două lupte:
## întâi Coralici e mai aproape; apoi Bursucel e tras cu mouse-ul mai în față și lovește el primul.
## Rulare: --scenario=race --shots=<dir> --tag=<nume> --prefix=pfp-05.
func _run_race_scenario() -> void:
	state.board.fill(null)
	state.bench.fill(null)
	state.board[17] = Logic.make_unit(state, "coralici")
	state.board[24] = Logic.make_unit(state, "bursucel")
	Logic.recount_stock(state)
	var away := [{"unit": {"id": "tinta", "line": "spinoc", "rank": 0, "item": null}, "slot": 3}]
	_sync_units(false)
	_refresh_ui()
	var runs := []
	for run in 2:
		if run == 1:
			var dig = _view_named("Bursucel")
			var target := camera.unproject_position(tile_pos(Logic.home_tile(10)))
			await _send_motion(_screen_of(dig))
			await _send_button(_screen_of(dig), true)
			for i in range(1, 13):
				await _send_motion(_screen_of(dig).lerp(target, i / 12.0))
			await _send_button(target, false)
			await _wait(0.5)
		await _wait(1.0)
		var layout := {}
		for e in Logic.deployed(state):
			layout[Logic.describe(e.unit).name] = {"slot": e.slot, "tile": Logic.home_tile(e.slot),
				"distance": Logic.distance(Logic.home_tile(e.slot), Logic.away_tile(3))}
		_show_banner("Până la țintă: " + _layout_text(layout), 4000)
		await _wait(0.4)
		await _shot("%d-pregatire" % (run + 1))
		act_fight(away)
		while first_hit.is_empty():
			await get_tree().process_frame
		var who: String = state.battle.actors.filter(func(a): return a.id == first_hit.id)[0].name
		_show_banner("Primul la țintă: %s (tick %d)" % [who, first_hit.t], 3000, GOLD)
		await _wait_for_link()
		await _shot("%d-primul-la-tinta" % (run + 1))
		runs.append({"layout": layout, "first": who, "tick": first_hit.t, "winner": state.battle.winner})
		print("RACE ", JSON.stringify(runs[-1]))
		act_skip()
		await _wait(0.3)
		act_continue()
		await _wait(0.5)
	var ok: bool = runs[0].first == "Coralici" and runs[1].first == "Bursucel"
	print("RACE ", "OK" if ok else "DIF")
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("race-scenario-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "target": {"name": "Spinoc", "tile": Logic.away_tile(3)}, "runs": runs}, "  "))
	get_tree().quit(0 if ok else 1)


## Pasul 06: evoluție (înainte, în timpul animației, după) și inspectorul în pregătire și în luptă.
## Rulare: --scenario=evolution --shots=<dir> --tag=<nume> --prefix=pfp-06.
func _run_evolution_scenario() -> void:
	var report := {"steps": []}
	await _wait(2.2)
	await _click(_center(cards[0].btn))
	await _wait(0.5)
	await _click(_center(items_box.get_child(0)))
	await _click(_screen_of(views[state.board[3].id]))
	await _send_motion(Vector2(30, 500))
	await _wait(1.0)
	var before := "tablă %s, bancă %s, obiect pe Coralici: %s" % [Logic.describe(state.board[3]).name,
		str(Logic.owned(state).filter(func(e): return e.zone == "bench").map(func(e): return Logic.describe(e.unit).name)), str(state.board[3].item)]
	report.steps.append({"pas": "înainte", "stare": before})
	await _shot("1-inainte")
	await _click(_center(cards[1].btn))
	await _wait(0.3)
	await _shot("2-evolutie-lumina")
	await _wait(0.45)
	await _shot("3-evolutie-schimb")
	await _wait(0.45)
	await _shot("4-evolutie-crestere")
	await _wait(2.2)
	await _send_motion(Vector2(30, 500))
	await _wait(0.3)
	var unit: Dictionary = state.board[3]
	var after := "hexagon 3: %s, rang %d, obiect %s, bancă goală: %s" % [Logic.describe(unit).name, unit.rank, str(unit.item), str(state.bench.count(null) == state.bench.size())]
	report.steps.append({"pas": "după", "stare": after, "evolutions": evolutions, "banner": banner.text})
	await _shot("5-dupa")
	await _send_motion(_screen_of(views[unit.id]))
	await _wait(0.5)
	report.steps.append({"pas": "inspector pregătire", "text": tooltip_label.text})
	await _shot("6-inspector-pregatire")
	await _send_motion(Vector2(30, 500))
	act_fight()
	_flush_spawns()   # vederile de luptă se creează altfel în cadrele următoare
	var mine = fighters[unit.id]
	for i in 600:
		await get_tree().process_frame
		if mine.has("target") and mine.get("hp", 1) > 0:
			break
	await _wait(0.2)
	await _send_motion(_screen_of(mine))
	await _wait(0.4)
	report.steps.append({"pas": "inspector luptă", "text": tooltip_label.text})
	await _shot("7-inspector-lupta")
	var ok: bool = unit.rank == 1 and unit.item == "boaba" and evolutions == 1 and tooltip_label.text.contains(tr("Față de țintă: %s").split(":")[0])
	report.ok = ok
	print("EVOLUTION ", "OK" if ok else "DIF")
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("evolution-scenario-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "  "))
	get_tree().quit(0 if ok else 1)


## i18n: texte lungi în limba curentă: magazin fără aur, inspectorul formei finale cu obiect, setări, rezultat, ecranul de final.
## Rulare: --scenario=i18n --lang=en|ro --shots=<dir> --tag=<nume> --prefix=i18n.
func _run_i18n_scenario() -> void:
	await _wait(1.2)
	state.shop = ["strigafulg", "bursucel", "zbarnel", "starcel", "musciel"]
	state.gold = 0
	state.bag = ["boaba", "roua", "taciune"]
	var unit: Dictionary = state.board[3]
	unit.line = "musciel"
	unit.rank = 2
	unit.item = "perla"
	_sync_units(false)
	_refresh_ui()
	await _wait(0.4)
	await _send_motion(Vector2(30, 500))
	await _shot("1-magazin-fara-aur")
	await _send_motion(_screen_of(views[unit.id]))
	await _wait(0.4)
	await _shot("2-inspector-forma-finala")
	await _send_motion(Vector2(30, 500))
	await _key(KEY_O)
	await _wait(0.3)
	await _shot("3-setari")
	await _key(KEY_O)
	state.gold = 8
	_refresh_ui()
	act_fight()
	await _wait(1.6)
	await _shot("4-lupta")
	act_skip()
	await _wait(0.8)
	await _shot("5-rezultat")
	act_continue()
	for id in state.seats:
		state.seats[id].board.fill(null)
	state.board.fill(null)
	state.bench.fill(null)
	for i in range(2, 8):
		state.players[i].hp = 0
		state.standings[i] = {"place": 10 - i, "round": 1}
	state.players[0].hp = 5
	_sync_units(false)
	act_fight()
	act_skip()
	await _wait(0.8)
	await _shot("6-final")
	var previous_seed: int = state.seed
	var final_was_visible: bool = state.phase == "complete" and result_panel.visible
	await _click(_center(btn_continue))
	var restarted: bool = final_was_visible and state.seed == previous_seed + 1 \
		and state.phase == "planning" and _label() == "2-1" and not result_panel.visible
	print("I18N RESTART ", JSON.stringify({"ok": restarted, "seed": state.seed, "stage": _label(), "phase": state.phase}))
	if restarted:
		await _shot("7-partida-noua")
	get_tree().quit(0 if restarted else 1)



## Pasul 08b: toate formele pe tablă (rangul 0, 1, 2), apoi o luptă între formele cele mai evoluate; la final scrie ce
## clipuri au rulat pe fiecare formă. Rulare: --scenario=models --shots=<dir> --tag=<nume> --prefix=pfp-08b.
func _run_models_scenario() -> void:
	var report := {"clips": {}}
	state.level = Logic.rules.maximumLevel
	await _wait(1.5)
	for rank in 3:
		state.board.fill(null)
		state.bench.fill(null)
		var n := 0
		for line in Logic.lines:
			if rank < Logic.species[line].forms.size():
				var u := Logic.make_unit(state, line)
				u.rank = rank
				if n < state.board.size():
					state.board[n] = u
				else:   # G5: cele 14 familii încap doar cu banca; o captură cu toate
					state.bench[n - state.board.size()] = u
				n += 1
		Logic.recount_stock(state)
		_sync_units(false)
		_refresh_ui()
		await _wait(1.6)
		await _send_motion(Vector2(30, 500))
		await _shot("pregatire-rang%d" % rank)
	if str(args.get("fight", "1")) == "0":   # G5: doar tabla cu toate familiile, fără luptă; câte 7 familii pe rândul din față, ca să nu se acopere
		for g in range(ceili(Logic.lines.size() / 7.0)):   # T8: 19 familii în v1, deci trei capturi
			state.board.fill(null)
			state.bench.fill(null)
			for i in 7:
				var idx: int = g * 7 + i
				if idx < Logic.lines.size():
					var u := Logic.make_unit(state, Logic.lines[idx])
					u.rank = 1
					state.board[i] = u
				if i < state.shop.size():   # T8: magazinul arată cartonașele (portret, nume, element, rol) ale aceluiași grup
					state.shop[i] = Logic.lines[idx] if idx < Logic.lines.size() else null
			Logic.recount_stock(state)
			_sync_units(false)
			_refresh_ui()
			await _wait(1.6)
			await _send_motion(Vector2(30, 500))
			await _shot("familii-%d" % (g + 1))
		get_tree().quit(0)
		return
	state.board.fill(null)
	var away: Array = []
	var n := 0
	for line in Logic.lines:
		var top: int = Logic.species[line].forms.size() - 1
		var u := Logic.make_unit(state, line)
		u.rank = top
		state.board[n] = u
		var o := Logic.make_unit(state, Logic.lines[(Logic.lines.find(line) + 3) % Logic.lines.size()])
		o.rank = 0
		away.append({"unit": o, "slot": n})
		n += 1
	Logic.recount_stock(state)
	_sync_units(false)
	_refresh_ui()
	await _wait(1.2)
	act_fight(away)
	_flush_spawns()
	var shots := 0
	var t0 := Time.get_ticks_msec()
	while state.phase == "combat" and Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
		for v in fighters.values():
			if v.anim != null and is_instance_valid(v.anim.player) and v.anim.player.current_animation != "":
				var key := "toate"
				if not report.clips.has(key):
					report.clips[key] = {}
				report.clips[key][v.anim.player.current_animation] = true
		var el := Time.get_ticks_msec() - t0
		if shots < 5 and el > 1500 + shots * 2500:
			shots += 1
			await _shot("lupta-%d" % shots)
	for k in report.clips:
		report.clips[k] = report.clips[k].keys()
	print("MODELS ", JSON.stringify(report))
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("models-scenario-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	get_tree().quit(0)


func _layout_text(layout: Dictionary) -> String:
	var parts := []
	for name in layout:
		parts.append("%s %d hex" % [name, layout[name].distance])
	return ", ".join(parts)


## Pasul 11: timpul de cadru în pregătire (9 unități pe tablă, bancă plină, cursorul trece peste hexagoane) și în
## cea mai bogată luptă 9v9 din setul de balans (--fight=<json al lui balance.gd>, cheia fights9v9.heaviest), la 1×.
## Fără vsync și fără plafon de FPS, ca să se vadă costul real. Rulare:
##   Godot --path game --fullscreen --rendering-method mobile [--gpu-index 1] -- --scenario=perf --tag=<nume> --shots=<dir>
func _run_perf_scenario() -> void:
	var fight_path: String = args.get("fight", ProjectSettings.globalize_path("res://").path_join("evidence/balans-1.0/classic.json"))
	var heavy: Dictionary = Logic.normalize(JSON.parse_string(FileAccess.get_file_as_string(fight_path))).fights9v9.heaviest
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if args.has("vsync") else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	state.level = Logic.rules.maximumLevel
	state.board.fill(null)
	state.bench.fill(null)
	for e in heavy.home:
		state.board[e.slot] = e.unit.duplicate()
	for i in state.bench.size():
		state.bench[i] = Logic.make_unit(state, Logic.lines[i % Logic.lines.size()])
	Logic.recount_stock(state)
	_sync_units(false)
	_refresh_ui()
	await _wait(2.0)
	var out := {"adapter": RenderingServer.get_video_adapter_name(), "vendor": RenderingServer.get_video_adapter_vendor(),
		"api": RenderingServer.get_video_adapter_api_version(), "method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(), "window": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"screen": [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y],
		"msaa3d": get_viewport().msaa_3d, "quality": settings.quality, "qualityLevel": quality_level, "vsync": args.has("vsync"),
		"fight": {"ticks": heavy.ticks, "events": heavy.events, "actors": heavy.home.size() + heavy.away.size()}}
	# Pregătire: 8 s, cursorul se plimbă peste hexagoanele proprii (evidențieri, tooltip).
	var samples := []
	var t_end := Time.get_ticks_msec() + 8000
	var k := 0
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() < t_end:
		if k % 6 == 0:
			var m := InputEventMouseMotion.new()
			m.position = _to_window(camera.unproject_position(tile_pos(Logic.home_tile((k / 6) % Logic.side_size))))
			m.global_position = m.position
			m.device = SCENARIO_DEVICE
			Input.parse_input_event(m)
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append(_perf_sample(vp, (now - last) / 1000.0))
		last = now
		k += 1
	await _shot("pregatire")
	out["planning"] = _perf_stats(samples)
	# Lupta cea mai grea, de la primul cadru după pornire până la rezultat.
	var away: Array = []
	for e in heavy.away:
		away.append({"unit": e.unit.duplicate(), "slot": e.slot})
	if args.has("pve") and Logic.monster_rounds():   # A5 (--pve, cu --set=v1): cea mai grea rundă cu monștri, 6-6
		for r in range(1, Logic.MAX_ROUNDS):
			if Logic.contest_round(r).label == "6-6":
				state.round = r
				break
		state.opponent = Logic.round_opponent(state)
		away = Logic.neutral_team(state.round)
		out["pve"] = {"round": Logic.contest_round(state.round).label, "monsters": away.size()}
	samples = []
	if args.has("speed"):   # --speed=1|2|4 (L4): lupta se redă la viteza aleasă
		speed = float(args.speed)
		vfx.set_speed(speed)
	var t_fight := Time.get_ticks_usec()
	act_fight(away)
	out["actFightMs"] = snappedf((Time.get_ticks_usec() - t_fight) / 1000.0, 0.01)
	last = t_fight
	var shot_at := Time.get_ticks_msec() + int(float(args.get("shot-at", 6000)) / speed)
	var shot_done := false
	var visit_at := Time.get_ticks_msec() + 400 if args.has("visit") else -1
	while state.phase == "combat" and samples.size() < 20000:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append(_perf_sample(vp, (now - last) / 1000.0))
		last = now
		if visit_at > 0 and Time.get_ticks_msec() > visit_at:
			# A4 (--visit): vizita la adversar arată aceeași luptă grea, de la el, cu însoțitorul lui; a ta merge în fundal
			visit_at = -1
			var target := int(state.opponent.id) if int(state.opponent.id) > 0 else 1
			_visit_player(target)
			out["visit"] = {"seat": target, "watching": watch != null and watch.battle != null, "fighters": fighters.size()}
		if not shot_done and Time.get_ticks_msec() > shot_at:
			shot_done = true
			await _shot("lupta")
			last = Time.get_ticks_usec()
	out["combat"] = _perf_stats(samples)
	# Rezultatul: luptele boților se simulează la finalul redării; 90 de cadre după, cu ecranul de rezultat.
	var after := []
	for i in 90:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		after.append(_perf_sample(vp, (now - last) / 1000.0))
		last = now
	out["result"] = _perf_stats(after)
	if args.has("pve") and Logic.monster_rounds():   # A6: globurile de pe tablă, cu însoțitorul pornit spre primul
		var shown: Array = loot_orbs.live(false)
		out["orbs"] = {"count": shown.size(), "winner": state.battle.winner if state.battle != null else null}
		if not shown.is_empty():
			walk_avatar_to(Vector2(shown[0].rest.x, shown[0].rest.z))
		var with_orbs := []
		for i in 240:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			with_orbs.append(_perf_sample(vp, (now - last) / 1000.0))
			last = now
			if i == 30:
				result_panel.visible = false
				await _shot("globuri")
				last = Time.get_ticks_usec()
		out["orbsFrames"] = _perf_stats(with_orbs)
		out["orbs"]["opened"] = loot_orbs.opened
	out["combatFirstFrames"] = samples.slice(0, 12).map(func(s): return snappedf(s.frame, 0.01))
	print("PERF ", JSON.stringify(out))
	if args.has("shots"):
		var f := FileAccess.open(args.shots.path_join("perf-%s.json" % args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	get_tree().quit(0)


func _perf_sample(vp: RID, frame_ms: float) -> Dictionary:
	return {"frame": frame_ms, "cpu": RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
		"gpu": RenderingServer.viewport_get_measured_render_time_gpu(vp), "process": perf_process_us / 1000.0,
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}


## Medie, percentile, maxim și scăderi: cadre peste 16,7 ms (sub 60 FPS) și peste 33,3 ms (sub 30 FPS).
func _perf_stats(samples: Array) -> Dictionary:
	var frames: Array = samples.map(func(s): return s.frame)
	var sorted_frames := frames.duplicate()
	sorted_frames.sort()
	var n := sorted_frames.size()
	var pick := func(q: float) -> float: return snappedf(sorted_frames[mini(n - 1, int(q * n))], 0.01)
	var sum := func(key: String) -> float:
		var tot := 0.0
		for s in samples:
			tot += s[key]
		return snappedf(tot / maxi(1, n), 0.01)
	var total := 0.0
	var over16 := 0
	var over33 := 0
	var worst_at := 0
	for i in n:
		total += frames[i]
		over16 += int(frames[i] > 16.67)
		over33 += int(frames[i] > 33.33)
		if frames[i] > frames[worst_at]:
			worst_at = i
	var slow := []
	for i in n:
		if frames[i] > 16.67 and slow.size() < 12:
			slow.append([i, snappedf(frames[i], 0.1)])
	var draws_max := 0.0
	for s in samples:
		draws_max = maxf(draws_max, s.draws)
	return {"frames": n, "seconds": snappedf(total / 1000.0, 0.01), "meanMs": snappedf(total / maxi(1, n), 0.01),
		"fps": snappedf(1000.0 * n / maxf(1.0, total), 0.1), "p50": pick.call(0.5), "p95": pick.call(0.95), "p99": pick.call(0.99),
		"maxMs": snappedf(sorted_frames[-1], 0.01), "worstFrameIndex": worst_at, "slowFrames": slow, "over16ms": over16, "over33ms": over33,
		"cpuRenderMs": sum.call("cpu"), "gpuMs": sum.call("gpu"), "processMs": sum.call("process"), "drawCallsMax": draws_max}
