# Jocul PFP (Godot 4.7, renderer Mobile)

- `scripts/game_logic.gd`: portarea 1:1 a `dist/arena/game.js` (fără interfață, fără `frames`/`replay`, care aparțin redării).
- `data/rules.json`: sursa jocului, cu familiile originale din `docs/creaturi/familii.md` (identificatori, nume, mișcări, culori). Valorile de balans trebuie să coincidă cu oracolul `dist/arena/rules.js`: `node tools/export-rules.cjs` le compară după traducerea identificatorilor din `tools/oracle-ids.cjs`.
- `data/economy.json`: scris de mână, doar Godot: `overrides` pentru valori din `rules.json` și `match` (boți reali, cronometre; vezi DESIGN.md, „Partida”).
- `tests/sim_match.gd`: partide întregi fără scenă, pentru simulări repetate (`--seeds=1,2,3 --style=nivel --trace`). Configurația de test cu scenă: `godot --path game -- --autoplay --fast --seed=7 --report=<fișier>`.
- `etalons/*.json`: scenarii generate din oracolul JS (`node tools/export-etalons.cjs`, cu identificatorii traduși prin `tools/oracle-ids.cjs`): sămânță + acțiuni, cu starea după fiecare acțiune și jurnalul fiecărei lupte. Acțiunile `set` și `give` sunt unelte de test aplicate identic în ambele limbaje.
- `scenes/main.tscn` + `scripts/main.gd`: runda etalon 2-1 → 2-2 (arena, banca, magazinul, XP, inventarul, jucătorii, redarea luptei din jurnal). Interfața doar citește starea și apelează `game_logic.gd`.
- `scripts/sfx.gd`: sunetele, generate la pornire din forme de undă simple (fără fișiere audio).
- `models/*.glb`: copii neschimbate din `../models`, necesare importului Godot.
- `tests/run_tests.gd`: testele de reguli (economie, magazin, bancă, stoc comun), `npm run test:game`. Scenariul de ecran al pasului 04: `godot --path game -- --scenario=economy --shots=<dir>`.
- `tests/run_etalons.gd`: reia scenariile în Godot și compară stare cu stare și eveniment cu eveniment.

Verificare completă (export + comparație): `npm run verify:port` (variabila `GODOT` poate indica alt executabil).

## Probă de ritm 2-1 → 2-2

Din rădăcina proiectului, lansează Godot 4.7.2 cu `godot --path game -- --seed=1`. În Setări (`O`), alege **Partidă standard** pentru 30 s de pregătire și 5 s de rezultat sau **Antrenament** pentru control manual. Schimbarea se aplică imediat și se păstrează la relansare. `--timer=<s>` și `--result-timer=<s>` suprascriu duratele pentru lansarea curentă.

În 2-1, cumpără o ofertă și mută unitatea din bancă pe tablă dacă ai loc. Lasă ceasul să expire sau apasă `Spațiu` pentru a începe lupta anticipat. După rezultat, așteaptă 5 s sau apasă `Spațiu` pentru a primi venitul și a intra în 2-2. În Antrenament, apasă `Spațiu` la ambele treceri. La rezultatul neutru din 2-6, alege un obiect cu `1`–`3` sau cu mouse-ul. Dacă au trecut cele 5 s, continuă după alegere cu `Spațiu`.

Proba automată în fereastră la 1366×768, cu sămânța 1 și lupta la 1×, a confirmat prima cumpărare la 5,6 s de la pornirea procesului (0,27 s de la primul cadru al probei). Pregătirea a expirat la 28,83 s de la acel cadru, lupta a durat 8,77 s, iar rezultatul a avansat la 2-2 după 5,01 s și a acordat venitul o singură dată. Încă trebuie măsurat cu un jucător timpul până la prima decizie și identificate rundele în care a așteptat sau s-a grăbit.

Note de portare: JSON.parse_string întoarce toate numerele ca float (`normalize` readuce întregii); `Math.round` → `jsround` (jumătățile se rotunjesc în sus); generatorul pe 32 de biți folosește mascarea `& 0xFFFFFFFF`; `Array.sort` din JS e stabil, deci sortarea ținților e un insertion sort; `levelXp[9]` e undefined în JS (nu există prag peste nivelul maxim).
