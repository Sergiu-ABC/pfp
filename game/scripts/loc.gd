extends RefCounted
## Limba interfeței. Cheile sunt textele românești din cod și din `data/rules.json`; `locale/translations.csv`
## are coloana `ro` (cheia) și coloana `en`. Logica jocului nu se atinge: traducerea se face doar la afișare.
##  - un text literal pus pe un nod (`label.text = "Setări"`) se traduce singur, prin traducerile Godot;
##  - un text asamblat se traduce în cod: `tr("Nivel %d") % n`, `tr(nume)`;
##  - mesajele întoarse de logică (concatenate, cu nume înăuntru) trec prin `Loc.msg()`.
## Un rând cu `{}` în cheie e un șablon pentru mesajele din logică: fiecare `{}` prinde un nume sau un număr.

const CSV_PATH := "res://locale/translations.csv"
const DEFAULT := "en"
const LANGS := [["en", "English"], ["ro", "Română"]]

static var lang := DEFAULT
static var table := {}            # cheie românească -> text englezesc
static var patterns: Array = []   # {re: RegEx, en: String}, din rândurile cu `{}`
static var _translation: Translation


## Citește tabelul și îl înregistrează la TranslationServer (o singură dată).
static func load_table() -> void:
	if _translation != null:
		return
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	if f == null:
		push_error("lipsește " + CSV_PATH)
		_translation = Translation.new()
		return
	_translation = Translation.new()
	_translation.locale = "en"
	f.get_csv_line()   # antetul: ro,en
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() < 2 or row[0] == "":
			continue
		table[row[0]] = row[1]
		if row[0].contains("{}"):
			var re := RegEx.new()
			re.compile("^" + _escape(row[0]).replace("\\{\\}", "(.+?)") + "$")
			patterns.append({"re": re, "en": row[1]})
		else:
			_translation.add_message(row[0], row[1])
	TranslationServer.add_translation(_translation)


static func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += "\\" + ch if "\\^$.|?*+()[]{}".contains(ch) else ch
	return out


## Alege limba (`en` sau `ro`); orice altă valoare cade pe cea implicită.
static func set_lang(code: String) -> void:
	load_table()
	lang = code if LANGS.any(func(l): return l[0] == code) else DEFAULT
	TranslationServer.set_locale(lang)


## Textul unui mesaj întors de logică: potrivire exactă, apoi șabloanele cu `{}`.
static func msg(s: String) -> String:
	if lang == "ro" or s == "":
		return s
	if table.has(s):
		return table[s]
	for p in patterns:
		var m: RegExMatch = p.re.search(s)
		if m == null:
			continue
		var out: String = p.en
		for i in range(1, m.get_group_count() + 1):
			var at := out.find("{}")
			if at < 0:
				break
			out = out.substr(0, at) + TranslationServer.translate(m.get_string(i)) + out.substr(at + 2)
		return out
	return s


## Numere cu virgulă zecimală („×1,3”) în engleză cu punct.
static func num(s: String) -> String:
	return s if lang == "ro" else s.replace(",", ".")
