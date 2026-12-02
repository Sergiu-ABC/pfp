# PFP: pornire, comenzi, cerințe și limite

Versiunea e în `game/project.godot` (`config/version`) și apare în panoul Setări.

## Pornire (jucător)
- Extrage arhiva `PFP-<versiune>.zip` și pornește `PFP.exe`. Păstrează `PFP.pck` lângă el. A fost verificată extragerea într-un folder cu spații în cale.
- Setările se salvează în `%APPDATA%\Godot\app_userdata\PFP\settings.cfg`; jocul nu scrie nimic lângă executabil. Ștergerea fișierului readuce setările implicite.

## Comenzi
- Mouse: cumperi din magazin, tragi sau selectezi unități pe tablă și bancă. Tastatură: D reroll, F XP, Tab focus pe magazin, săgeți cursor pe tablă/bancă, Enter selectează/plasează, Esc anulează, Spațiu pornește lupta, O deschide Setările.
- Setări: volum, mărimea ferestrei (1280×720 … ecran complet), limba (English/Română), calitatea grafică (Low/Medium/High, cu „Repornește” când se schimbă rendererul), avatarul, modul de joc, intensitatea efectelor, adresa serverului și „Joacă online”.

## Cerințe jucător
- Windows 10/11 pe 64 de biți, GPU cu Vulkan, fără instalare (≈110 MB `PFP.exe` + 20 MB `PFP.pck`). Online: conexiune UDP către serverul din `online.json` (implicit `127.0.0.1:24680`, de editat lângă executabil, sau adresa din Setări).
- Presetări de calitate (G1, G8): Low = rendererul Mobile, Medium = Forward+, High = Forward+ cu efecte complete. Implicit: Medium pe GPU dedicat, Low pe GPU integrat. Măsurat (DESIGN.md, „Proba 1.0”): RTX 4050 ține 60 FPS la toate trei, la 1920×1080 și 1366×768; Intel UHD ține 60 FPS doar la Low (și la Medium în 1366×768); High nu ține pe Intel UHD.

## Cerințe dezvoltare
- Godot `4.7.2.stable.official.ed1daf0bf`, Node.js, `tar.exe` din Windows și șablonul `%APPDATA%\Godot\export_templates\4.7.2.stable\windows_release_x86_64.exe`. Șablonul se află în [pachetul standard Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/), la **Export templates → Standard**.
- `npm test`, `npm run test:game`, `npm run verify:port`, `npm run build:win` (scrie `build/PFP-<versiune>/` și `.zip`; eșuează cu mesaj dacă lipsesc șabloanele).

## Acceptare Windows · PFP 0.1.0

- Arhiva locală este `build/TFT-07/PFP-0.1.0.zip`. Exportul a folosit snapshotul `8285a7a` și remedierile de împachetare din pasul 7. Sursa șablonului standard a fost verificată prin SHA-256.
- **Din executabilul extras:** Windows 11 Pro N, NVIDIA GeForce RTX 4050 Laptop GPU, Vulkan Mobile, fereastră de 1366×768 pe ecran de 1920×1080. Probele au rulat într-un mediu cu acces la rețea restricționat.
- **Partidă automată la 1×:** sămânța 1, stil economie, 5 min 11,782 s, 19 runde jucate și 22 totale, locul 5/8. Jurnalul confirmă trei runde neutre câștigate (2-6, 3-6 și 4-6) și clasamentul complet. Codul a ales recompensele și a avansat fazele.
- **Probe automate în fereastra executabilului:** inspectare adversari, cumpărare, plasare, reroll, XP, blocare, vânzare, venit, previzualizare magazin și rezumatul luptei. La o nouă lansare, executabilul a încărcat româna din profilul de test salvat prin selectorul Godot, fără argument de limbă. Dovezile locale sunt în `build/TFT-07/probe/`.
- **Restart din executabil:** scenariul `--scenario=i18n` a afișat clasamentul, apoi a trimis un clic simulat pe butonul „Partidă nouă”. Jocul a revenit în pregătire la 2-1, cu sămânța 2. Un parcurs complet cu un jucător uman rămâne de verificat.
- **Probleme găsite și corectate:** prima arhivă excludea trei scenarii preîncărcate și bloca scena la pornire. Scenariile disponibile prin CLI au fost mutate în `game/scenarios/`. Arhivarea PowerShell eșua cu profilul izolat. Scriptul folosește acum `tar.exe` și a produs ZIP-ul prin comanda standard.

## Modele incluse

- Catalogul activ din [data/models.json](data/models.json) acoperă 43 de forme, inclusiv 12 forme din setul extins și 12 din pasul T8 (profilul v1). Coralici și Jărăluș folosesc GLB-uri Tripo statice, cu texturi. Celelalte 29 folosesc provizoriu modele Quaternius CC0, cu textură, schelet și clipuri de animație. Licența este în [models/quaternius/License.txt](models/quaternius/License.txt).
- Inventarul a fost verificat în manifest și în fișierele GLB/glTF. [Proba Godot pentru modele](../docs/evidence/2026-11-22/08b/) a afișat cele trei ranguri și a înregistrat clipuri Quaternius în luptă. Aspectul animațiilor pe durata unei partide întregi rămâne de verificat.
- Accesorii (pasul G5): fiecare dintre cele 31 de forme are un accesoriu propriu, un GLB static generat de [tools/generate_accessories.py](../tools/generate_accessories.py) în [models/acc/](models/acc/) (31 de fișiere, cod original, fără descărcări, fără licență externă): 
  - Mușchiel: umbrelă de frunză și cochilie spiralată; Ferigel: cochilie cu ferigi și ciuperci violete; Codrumel: pădurice de ferigi și ciuperci luminoase.
  - Jărăluș: antene cu scântei; Jarcorn: corn curbat; Vulcorn: corn dublu și aripi de flacără.
  - Coralici: ramuri de coral; Recifon: ramuri de coral și plăci de scoică; Atolarh: recif cu turnuri și pești.
  - Strigăfulg: ochi-felinar și smocuri de electricitate; Tunestrig: inel de fulgere și nori pe tâmple.
  - Bursucel: dungă pe frunte și gheare de piatră; Bursolit: umeri de stâncă și scuturi de granit.
  - Zbârnel: cioc-ac de cupru; Fulgerzbor: aripi-lamă de fulger, cioc și coadă în zigzag.
  - Stârcel: picioare lungi (forma e ridicată) și picătură; Marestârc: picioare lungi, panglici de apă și nor de ploaie.
  - Spinoc: coamă de țepi cu vârf violet; Toxispin: coamă lungă cu picături de venin și solzi pe burtă.
  - Cerbunar: coarne de răchită împletită; Carpazoar: boltă de răchită peste spate.
  - Leviaval: inel de apă; Thalazur: spirală de apă cu plancton.
  - Morișcă: coadă cu morișcă de patru pene; Vârtejor: două morișci, pânze la urechi și panglică de aer.
  - Mușețel: coroniță de mușețel și petic de iarbă; Tămăduar: grădină de leac cu arac și buchete.
  - Iăcel: căciuliță de lut și coarne late; Muntiac: terase de lut cu căsuțe, stegulețe și console de coarne.
  - Cuptoraș: dom de lut cu gura luminoasă; Furnalis: furnal cu două guri și coș cu scântei.
  - Pasul T8 (doar în profilul v1, 12 forme, deci 43 de fișiere): Coifel: coif de lut; Glodar: coif până la ceafă și țigle pe crupă; Năvălut: creastă de berbec, carapace de cărămizi și bulgări. Dropiță: pene albe pe piept; Zburlan: rozetă albă pe jumătate și adiere; Vijelar: rozetă întreagă și inel de vânt. Săltărel: urechi mari cu margine de jar; Arșițar: urechi-cărbune și scântei. Lorel: mască în jurul ochilor; Amurglor: mască, ceață violetă, semilună și picături. Spumel: aripioare-aripi și dâră de spumă; Săgeval: bot-lance, patru aripioare și vârtej de stropi. Corpurile sunt aceleași 17 modele Quaternius, refolosite cu alt `tint` (tabelul din [familii.md](../docs/creaturi/familii.md), „Modele temporare”).
  - Accesoriile sunt statice (morișca, inelul și flăcările nu se rotesc) și au culori fixe, fără `tint`; nu strălucesc (gura cuptorului e doar portocalie, nu emisivă). Cele de pe os urmează animația osului; cele de pe rădăcină (Coralici, Jărăluș, Stârcel) stau pe model. Cele cu `bone` sunt așezate pe poza de repaus, deci în unele clipuri (Death, atac) pot intersecta corpul. Modelele Tripo (Cerbunar, Leviaval) nu au fost generate, deci rămân pe Quaternius cu accesoriu.
- Importul modelelor riggate Tripo sau Meshy, al fișierelor FBX și al variantelor glTF cu buffer sau texturi externe rămâne de verificat.

## Însoțitorii (pasul C1)

- Șase însoțitori cosmetici ([fișa](../docs/creaturi/insotitori.md), catalogul [data/companions.json](data/companions.json), încărcat de [scripts/companion_catalog.gd](scripts/companion_catalog.gd)). Nu schimbă nicio regulă și nu sunt încă în joc: avatarul de azi rămâne până la C2. Capturile: [docs/evidence/2026-11-25/C1/](../docs/evidence/2026-11-25/C1/), din `--scenario=companion`.
- **Surse (CC0, Quaternius, 25.11.2026).** Google Drive (pagina pachetelor de pe quaternius.com) a răspuns „Quota exceeded” pentru toate cele 11 fișiere aprobate, deci modelele s-au descărcat de pe poly.pizza, sursă aprobată de utilizator pentru acest pas. Pe fiecare pagină: autor Quaternius, licența „CC0 1.0”, GLB cu clipurile din fișă. `License.txt`-ul pachetelor nu a putut fi citit (era pe Drive); licența s-a verificat pe paginile poly.pizza și e notată în [models/insotitori/License.txt](models/insotitori/License.txt).

  | Fișier (game/models/insotitori/) | Pagina | Mărime |
  | --- | --- | --- |
  | `fox.glb` | <https://poly.pizza/m/Bc97C66HKi> | 960.228 B |
  | `alpaca.glb` | <https://poly.pizza/m/bCVFD48i2l> | 1.053.804 B |
  | `horse.glb` | <https://poly.pizza/m/qvTrSG9pZF> | 1.108.124 B |
  | `horse_white.glb` | <https://poly.pizza/m/bEdE4rmZy9> | 1.109.444 B |
  | `woman_medieval.glb` („Hooded Adventurer” pe poly.pizza; plasele se numesc `Medieval_*`) | <https://poly.pizza/m/y9KWOVG21R> | 1.598.564 B |
  | `man_farmer.glb` | <https://poly.pizza/m/7pn3R6hPvE> | 1.370.524 B |
  | `woman_adventurer_ride.glb` (original în `models/insotitori/`) | <https://poly.pizza/m/ZwF0K7WBmu> | 1.585.676 B original |
  | `man_adventurer_ride.glb` (original în `models/insotitori/`) | <https://poly.pizza/m/5EGWBMpuXq> | 1.944.116 B original |

  Alegerea paginilor s-a făcut după titlul, data și numele plaselor din GLB (pe poly.pizza titlurile nu coincid cu cele din pachete: „Animated Woman” de pe poly.pizza e `Formal`/`Casual`, nu `Medieval`).
- **Pipeline:** [tools/generate_companions.py](../tools/generate_companions.py) scrie accesoriile (`models/insotitori/acc/` și `game/models/insotitori/acc/`, 15 GLB-uri, ~220 KB) și adaugă clipul `CharacterArmature|Ride` celor doi Adventurer (poza de călare: o singură poză, toate oasele cheiate; coapse înainte și în lături, gambe în jos și înapoi, mâinile în față), cu [tools/glb_rig.py](../tools/glb_rig.py). Piesele „glow …” strălucesc (încărcate de catalog), cele „spin …” sunt de rotit în C2.
- **Catalog:** accesoriile se așază față de poza osului într-un clip de referință (`pose`; la călăreț, Ride), în unități de lume pe axele modelului; paleta schimbă materialele după nume (copie pe instanță). Călărețul stă pe un `BoneAttachment3D` pe osul `Torso2` al calului, cu șoldul în punctul șezutului. Ambii jucători (cal și om) sunt separați: `player` și `rider_player`; filtrul brațelor (`arm_bones`) e gata pentru stratul de brațe din C2.
- **Limite:** nu există mantie lungă pentru Străjeră (e modelul Medieval cu altă paletă); pălăria Fluierarului stă peste capul Farmerului (fără scos pălăria lui); frâul nu e modelat; scara vulpii e după înălțime (0,9 față de 1,0 din fișă, lungime ~2,0 față de 1,5: proporțiile modelului nu se potrivesc cu ambele); gamba călărețului e rigidă (poză fixă, fără balans). Dansul compus (Kick_Left/Kick_Right + rotire) și brațele peste Ride nu sunt încă jucate: sunt în catalog, se joacă în C2/C4. Performanța celor 8 însoțitori la Târg nu e măsurată (C5).

## Arena (pașii G2, A1)

- Scena [arena/arena.tscn](arena/arena.tscn) (script `arena.gd`) e încărcată de `main.gd` în `_build_world`. De la A1 e arena plutitoare din [docs/ARENA.md](../docs/ARENA.md): platforma de piatră cu inelul de mers, podiumul tablei, pervazul băncii, insulele în straturi, cascadele, marea de nori, cristalele, felinarele și păsările. Insula G2 și modelele Kenney Nature Kit s-au scos (calea „a” din fișă); capturile vechi rămân în `docs/evidence`. Două variante: zi în etapele 1–3, amurg de la 4 (`--arena=0|1` o fixează). Camera, tabla și banca nu se mută. Scenariul `--scenario=arena` fotografiază trei cadre pe zi și pe amurg.
- Low: silueta întreagă, ceața de adâncime și textura care curge pe cascade; fără particule, ceață volumetrică, lumini punctiforme, păsări, umbre de decor, hărți de normale, legănare și mișcarea norilor-puf. De la Medium se adaugă toate acestea (`arena/shaders/sway.gdshader`, `arena/shaders/waterfall.gdshader`). Decorul static e unit pe material, iar modelele pe MultiMesh.
- Surse (toate CC0, fără obligația de atribuire; licențele sunt lângă fișiere; lista aprobată la A0, descărcate pe 26.11.2026, fiecare pachet într-un folder gol, în afara proiectului):
  - Quaternius, Ultimate Monsters Bundle (pasul A5, monștrii din [docs/creaturi/monstri.md](../docs/creaturi/monstri.md)): Pink Slime ([poly.pizza/m/AyP8sQmDLh](https://poly.pizza/m/AyP8sQmDLh), 62.652 B) și Squidle ([poly.pizza/m/54QyRcsogk](https://poly.pizza/m/54QyRcsogk), 308.816 B), GLB descărcate pe 26.11.2026 în `models/monstri/`. Pe ambele pagini: autor Quaternius, „Licence: CC0 1.0”; licența e în [models/monstri/License.txt](models/monstri/License.txt). Celelalte patru modele de monștri (Green Spiky Blob, Mushnub, Armabee, Mushroom King) erau deja în `models/quaternius/` (pasul 08b).
  - Quaternius, [Stylized Nature MegaKit](https://quaternius.itch.io/stylized-nature-megakit), varianta Standard gratuită (arhiva de pe itch.io, 104.088.529 B, 68 de modele): 15 modele glTF în `arena/nature/` (copaci, tufe, roci, iarbă, flori, ferigă) și 11 texturi, micșorate (scoarța la 512 px, normalele scoarței la 256 px, frunzele și rocile la 1024 px). Licența: [License.txt](arena/nature/License.txt) din arhivă.
  - Quaternius, [Ultimate Modular Ruins Pack](https://quaternius.com/packs/ultimatemodularruins.html), din folderul Google Drive legat pe pagină: 4 FBX în `arena/ruins/` (balustrada, arcul, zidul prăbușit, statuia vulpii). Drive a răspuns „Quota exceeded” pentru 77 din cele 92 de FBX și pentru `License.txt`, deci s-au folosit doar piesele obținute; coloanele și stâlpii rămân procedurale. Licența de pe pagină e în [License.txt](arena/ruins/License.txt).
  - Poly Haven, texturi 1k JPG: [Rock Face 03](https://polyhaven.com/a/rock_face_03) (peretele de stâncă), [Stone Brick Wall 001](https://polyhaven.com/a/stone_brick_wall_001) (rama, pervazul, stâlpii), [Embedded Rock Floor](https://polyhaven.com/a/embedded_rock_floor) (pavajul), în `arena/textures/`: culoarea desaturată și normalizată, normalele la 512 px, fără rugozitate. [LICENSE.txt](arena/textures/LICENSE.txt).
  - Poly Haven, HDRI 1k: [kloofendal_48d_partly_cloudy_puresky](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky) (zi) și [venice_sunset](https://polyhaven.com/a/venice_sunset) (amurg), în `arena/sky/`, cu [LICENSE.txt](arena/sky/LICENSE.txt).
- Rezervele #4 (KayKit Forest) și #5 (Kenney Castle Kit) nu s-au descărcat: #2 se potrivește, iar din #3 a ajuns destul pentru ruină și balustradă. Pachetul de monștri (#1) e pentru A5.
- Cerul se vede la zoomul depărtat și în reflexii; ambientul rămâne o culoare, ca unitățile să-și păstreze culorile.

## Sunet și muzică (pasul G7)

- Toate sursele sunt CC0, fără obligația de atribuire; licențele sunt lângă fișiere în `game/audio/`.
  - Kenney, [Interface Sounds](https://kenney.nl/assets/interface-sounds): 10 efecte (clic, cumpărare, plasare, selecție, nivel, evoluție, eroare, start, victorie, înfrângere); [licență](audio/LICENSE-kenney-interface-sounds.txt).
  - Kenney, [Impact Sounds](https://kenney.nl/assets/impact-sounds) (1.0): 11 fișiere din 130 (loviturile pe tip de abilitate, `super`, `weak`, eliminare); [licență](audio/LICENSE-kenney-impact-sounds.txt).
  - Kenney, [RPG Audio](https://kenney.nl/assets/rpg-audio) (1.0): `handleCoins2` (vânzare), `bookFlip2` (reroll), `metalClick` (cronometru); [licență](audio/LICENSE-kenney-rpg-audio.txt).
  - OpenGameArt, muzică: [relax_background1](https://opengameart.org/content/relaxbackground1) (joaquinton, pregătire) și [Fast fight / battle music (looped)](https://opengameart.org/content/fast-fight-battle-music-looped) (Ville Nousiainen, buclată de XCVG, luptă), în `audio/music/`, cu [LICENSE-music.txt](audio/LICENSE-music.txt). Piesa de luptă rămâne WAV (4,4 MB, 25 s), ca bucla să nu se strice la recodare.
- `sfx.gd` (`FILES`) leagă evenimentele de fișiere; sintezele rămân rezervă dacă un fișier lipsește (cuvintele `cast`, `heal`, `shield`, `item`, `coin` sunt încă sintetizate). `music.gd` alege piesa după fază (luptă → luptă, restul → pregătire) cu estompare de 1,2 s.
- Volumele (general, efecte, muzică) sunt în Setări și în `settings.cfg`, secțiunea `audio` (`volume`, `sfx_volume`, `music_volume`); efectele și muzica au magistrale proprii („SFX”, „Music”).

## Limite cunoscute

- Rămân de probat cu un jucător: ritmul Standard la 1×, comenzile cu mouse și tastatură, scalarea Windows și sunetele. Un PC curat, Windows 10 și pornirea executabilului pe Intel UHD rămân de verificat.
- Nu sunt verificate: cadrul cu vsync la 144/239 Hz, o partidă de etapă 5–6 redată pe ecran, evoluțiile și inspectorul doar în capturi.
- Balans: rundele neutre din etapa 5 aproape nu se pierd; jucătorul condus de cod iese cu ≈0,4 locuri mai bine decât boții; la pornirea și finalul luptei rămâne un cadru de 18–26 ms.
- Jocul se joacă singur contra a șapte boți sau online, 2–8 oameni într-o cameră privată (restul locurilor devin boți).

## Font și iconuri (G6)
- Font: Nunito (variabil), SIL Open Font License 1.1, de la <https://github.com/google/fonts/tree/main/ofl/nunito>; fișierul e în `game/fonts/Nunito-Variable.ttf`, licența în `game/fonts/OFL-Nunito.txt`. Are ș și ț cu virgulă.
- Tema se regenerează cu `tools/build_theme.gd` (`game/ui/theme.tres`), iconurile cu `tools/generate_ui_icons.py` (`game/ui/icons/*.svg`, originale).

## Online (pașii O1–O5)
- Serverul dedicat: `npm run build:server` scrie `build/PFP-server-<versiune>/` (binar Linux + `PFP-server.pck`) și `.tar.gz` cu `.sha256`; pașii de instalare sunt în [../server/README.md](../server/README.md). Același server pornește și din `PFP.exe --headless -- --server --port=<n>`.
- Camerele sunt private (cod de 6 caractere); serverul e autoritar, iar clientul doar trimite intenții.
- **Binarul Linux n-a rulat niciodată** (nu e WSL pe PC-ul de test). S-a probat doar `.pck`-ul sub Godot Windows. Unitul systemd, firewall-ul (UDP 24680) și VPS-ul rămân de făcut de utilizator.

## Acceptare Windows · PFP 1.0.0 (pasul R1)

- Arhive: `build/PFP-1.0.0.zip` (56.749.185 B, SHA-256 `641bc026efff254d3316664024715955ba9015e7ba97f3103db8b350fbd75d31c`) și `build/PFP-server-1.0.0.tar.gz` (31.700.946 B, SHA-256 `99a0ad066e78103b296df0339aecff65ca3d5198cd4a3db3eb94d8ae6424f346`). Arhivele nu sunt în Git.
- **Din executabilul extras într-un folder cu spații** (RTX 4050, Windows 11, Vulkan):
  - Partidă offline la 1×, `--autoplay --set=v1 --seed=1`: 371 s, 22 de runde proprii din 25, locul 3; a trecut prin etapa 3 și prin Târg și Pacte.
  - Presetarea: schimbată din Setări în High, „Repornește” a relansat jocul; jurnalul a arătat `Forward+` (înainte `Forward Mobile`), iar `quality=2` și `override.cfg` au rămas la relansare.
  - Limba: Română aleasă în Setări; după închidere și relansare, interfața a pornit în română.
  - Online: serverul din `PFP.exe --headless`, clientul 1 în fereastra `PFP.exe` (creare cameră, cod, Gata, Pornește, cumpărare, luptă, rezultat, runda următoare), clientul 2 cu intenții scriptate. Jurnalul serverului: rundă încheiată după 24 s.
- **Problemă găsită și corectată:** sunetele Kenney (G7) nu intrau în export, fiindcă `AudioStreamOggVorbis.load_from_file` cere fișierul .ogg brut; `sfx.gd` folosește acum `load()`. Fișierele `.import` ale sunetelor lipseau din Git și au fost adăugate.
- **Neverificat:** mouse real și un om la 1× (clicurile au fost simulate prin controlul ecranului, pe lângă tastatură); clientul 2 online rulează sub Godot (`online_client.gd`), nu din `PFP.exe` (`--script` nu merge în export); al doilea PC, latență reală; Linux; un PC curat, Windows 10, Intel UHD din executabil; sunetele ascultate de un om; muzica (G7).

## Build 1.1.0

- Arhive: `build/PFP-1.1.0.zip` (59.536.925 B, SHA-256 `ba68fe02855e060c7bf05daa33f9c42b40797fc411dada3c513b3f6f6c9cd70d`) și `build/PFP-server-1.1.0.tar.gz` (34.382.382 B, SHA-256 `69ad749a18735410518ee99c69f59ff6d0df0452c241471e4fcc22a28b5ef132`). Arhivele nu sunt în Git.
- Conține, față de 1.0.0: formatul față de TFT (T7), 5 familii noi în v1 (T8), muzica, efectele și volumele separate (G7), textele 3D pe Nunito și portretele (G6), aspectul de dioramă (G9).
- Clientul și serverul trebuie să fie de aceeași versiune: T7 a schimbat intenția online `pact_reroll` (acum cu `index`). Un client 1.1.0 nu se poate juca pe un server 1.0.0.
- Probat din executabilul extras într-un folder cu spații: `--autoplay --fast --set=v1 --seed=1`, locul 1 după 29 de runde, fără erori. Restul probelor R1 (online, 1×, presetare, limbă) nu s-au repetat pe 1.1.0.
- `build:win` trebuie rulat din PowerShell: în Git Bash, `tar` citește `D:` ca nume de gazdă.

## Build 1.2.0

- Arhive: `build/PFP-1.2.0.zip` (59.546.947 B, SHA-256 `84afdf9580fad7cc71ce04593ad72037f1b303aecf48e4a7aa7efe06a6dc8e91`) și `build/PFP-server-1.2.0.tar.gz` (34.381.540 B, SHA-256 `0407ff9bf049b5cdd7008fd9d4189e9e8a1a7b1b26eae8edc33de4c74f0f99bb`). Arhivele nu sunt în Git.
- Conține, față de 1.1.0: magazinul în timpul luptei (T9, profilul v1).
- Clientul și serverul trebuie să fie amândouă 1.2.0: camera online acceptă acum intenții în faza `combat`.
- Probat din executabilul extras într-un folder cu spații: `--autoplay --fast --set=v1 --seed=1`, locul 1 după 29 de runde, fără erori. Magazinul în luptă n-a fost încercat cu mouse-ul în executabil.

## Build 1.3.0

- Arhive: `build/PFP-1.3.0.zip` (59.624.649 B, SHA-256 `64d0596f345b61ccf6c87388f04ee9935d13eefcc769ab5f824055479318e5de`) și `build/PFP-server-1.3.0.tar.gz` (34.456.454 B, SHA-256 `1b9676c288257e3beb995cca3bedd3b5b98bac25793cdcd6cdfe157513387d14`). Arhivele nu sunt în Git.
- Conține, față de 1.2.0, planul de lizibilitate L0–L6 ([PLAN-LIZIBILITATE.md](../docs/PLAN-LIZIBILITATE.md)): culoarea costului, obiectele lângă bancă, ecranul pe zone, textul de luptă reglabil, cronologia, dobânda, fișa unității, graficul de daune, indiciile și glosarul.
- Clientul și serverul trebuie să fie amândouă 1.3.0.
- Probat: cele 4 comenzi de test înainte de build; din executabilul extras într-un folder cu spații, `--autoplay --fast --set=v1 --seed=1`, locul 1 după 29 de runde, fără erori. Interfața nouă și indiciile n-au fost încercate cu mouse-ul în executabil.

## Build 1.4.0

- Arhive: `build/PFP-1.4.0.zip` (64.188.816 B, SHA-256 `b8e406d5cb2d78a3b9eb5259c3922942afbec1f85e6ad2a0178b13eb10f7553d`) și `build/PFP-server-1.4.0.tar.gz` (34.523.769 B, SHA-256 `31675cb2ebe092c6bcdc9be7792e54e50f972aebbabe3174cfce43288bc74758`). Arhivele nu sunt în Git.
- Conține, față de 1.3.0, planul însoțitorului C0–C6 ([PLAN-INSOTITOR.md](../docs/PLAN-INSOTITOR.md)): 6 însoțitori animați și alegerea lor, plimbarea în jurul tablei, emoțiile Z/X/C și reacțiile, Târgul cu însoțitorul, însoțitorii rivalilor.
- Clientul și serverul trebuie să fie amândouă 1.4.0 (mesajele online noi `emote` și `companion_move`).
- Probat: cele 4 comenzi de test înainte de ridicarea versiunii; din executabilul extras într-un folder cu spații, `--autoplay --fast --set=v1 --seed=1`, locul 1 după 29 de runde, fără erori. Însoțitorul nu a fost încercat cu mouse-ul sau tastele în executabil.

## Build 1.5.0

- Arhive: `build/PFP-1.5.0.zip` (70.057.935 B, SHA-256 `d4b4667a3b7eeb8cd2e7461cfe821b83f0d77762453b447eef5224d1cd3f9302`) și `build/PFP-server-1.5.0.tar.gz` (40.198.859 B, SHA-256 `4d53a74ca137e800fd814d3dd8117f021ea503014939c0408bc3e75ba7b3087e`). Arhivele nu sunt în Git.
- Conține, față de 1.4.0, planul „Arena vie” A0–A7 ([PLAN-ARENA.md](../docs/PLAN-ARENA.md)): arena plutitoare, zoomul și panoramarea camerei, plimbarea pe toată platforma, scoutingul în timpul luptei și, în profilul v1, monștrii cu etapa 1, globurile de pradă și balansul lor.
- Clientul și serverul trebuie să fie amândouă 1.5.0 (mesajele online noi `spectate` și `collect_orb`, Târgul de la început, `monsters.json` în dataHash).
- Probat: cele 4 comenzi de test înainte de ridicarea versiunii. `test:net` a dat 179 din 180 la prima rulare (în camera R2 ambii oameni scriptați au ieșit după runda 20, așa că proba pentru rivalul eliminat n-a avut ce cere) și 180 din 180 la a doua, fără schimbări.
- Din executabilul extras într-un folder cu spații: `--autoplay --fast --set=v1 --seed=1`, locul 4, 29 de runde proprii din 30, cu rundele cu monștri 1-1…1-3, fără erori.
- Online din executabil: serverul (`PFP.exe --headless -- --server`) și clientul 1 (`PFP.exe`, `--scenario=online`) din arhivă, clientul 2 scriptat sub Godot (`online_client.gd`). A doua rulare: 55 de verificări, 0 căderi. Prima: 53 trecute, 1 căzută, pentru că procesul clientului 2 s-a închis după runda 2-1, fără mesaj de eroare; cauza nu e cunoscută. Serverul și clientul 2 pe care scenariul le pornește singur nu merg din export, deci au fost pornite din afară.
- Neverificat: un om care joacă 1.5.0 la 1×, cu mouse real, și judecă arena, zoomul, plimbarea, scoutingul, monștrii și globurile; clientul 2 din executabil; al doilea PC; binarul Linux.
- Problemă cunoscută (din C2, nereparată): ecranul de alegere a însoțitorului scrie în jurnal „Node not inside tree” pentru fiecare cartonaș (`companion_picker.gd`, `_stage`: `look_at` înainte de intrarea în arbore), deci camera previzualizării rămâne neîndreptată spre țintă.
