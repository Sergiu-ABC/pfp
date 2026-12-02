# PFP: Online Auto-Battler

A 3D auto-battler for Windows built in Godot 4: eight players draft creatures from a shared market, place them on a hex board, and watch them fight automatically each round. Playable against bots locally or online through a dedicated server.

![Fight view](docs/screenshots/fight.jpg)

| Opening market | Pacts |
|---|---|
| ![Market](docs/screenshots/market.jpg) | ![Pacts](docs/screenshots/pacts.jpg) |

> This repository is a source showcase. Some placeholder 3D models are not included, so the project may not open cleanly in the Godot editor as-is.

## Highlights

- **Game rules** (`game/scripts/game_logic.gd`): shop, economy, XP and levels, 14 original creature families with synergies, items, pacts and bot opponents. The rules run headless, separate from the interface.
- **Online multiplayer** (`game/scripts/net/`, `server/`): a dedicated UDP server that hosts several rooms in one process, checks game version and data files on connect, and supports reconnecting with a token. It is exported as a Linux build with a systemd unit.
- **Rule port with an oracle**: the rules were first prototyped in JavaScript, then ported to GDScript and checked against the prototype's recorded outputs (`game/etalons/`).
- **Balance by simulation** (`game/tests/balance.gd`, `sim_match.gd`): headless matches over 120 seeds and 9v9 fights to tune costs and odds.
- **End-to-end tests** (`game/scenarios/`): scripted mouse and keyboard input plays full rounds, takes screenshots at several resolutions and compares gold, level, board and health with expected values.
- **Localization**: English by default, Romanian optional (`game/locale/translations.csv`); a test fails when a key is missing or Romanian text leaks into English.

## Run

Requires [Godot 4.7](https://godotengine.org/) and Node.js. Set `GODOT` to the path of the Godot console executable.

```
npm run test:game     # rule and interface tests
npm run test:net      # client/server tests
godot --path game     # start the game
godot --headless --path game -- --server --port=24680   # start a server
```

See [server/README.md](server/README.md) for deploying the server on a Linux VPS.

## Layout

- `game/scripts/`: rules, interface, networking and AI.
- `game/data/`: creature families, items and the expanded set, as JSON.
- `game/tests/`, `game/scenarios/`: tests, simulations and scripted scenarios.
- `server/`: server packaging and deployment notes.
- `tools/`: build and test runners.

3D models in `game/models/` come from [Quaternius](https://quaternius.com/) (CC0, see the `License.txt` files) except the original Coralici and Jărăluș models.
