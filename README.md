# Scribe of Eras

Scribe of Eras is a single-player historical career RPG and administrative simulation. This repository is bootstrapped for Godot **4.7.2-stable Standard (GDScript)**.

## Engine policy

- The production engine pin is **Godot 4.7.2-stable Standard**.
- Do not use a beta, release candidate, or .NET build for the production project.
- Godot 4.8 is currently at RC1. Re-evaluate the engine pin only after 4.8 stable is released and the project, addons, import pipeline, and CI have been tested against it. Upgrade through a deliberate reviewed change.

## Architectural rules

The project has three architectural layers:

1. **Presentation** — desk, archive, map, and interface. Presentation reads state and dispatches typed commands; it never mutates simulation state directly.
2. **Simulation** — career and historical-world rules. Player actions enter through the command/resolution boundary; the resolver validates and applies consequences.
3. **Persistence** — versioned campaign snapshots and the multi-era ledger. Persistence serializes state; it does not own or decide game rules.

Simulation advances through discrete events and scheduled periods. There are no per-frame simulation ticks. Deterministic seeded randomness is required for reproducible simulation and tests.

Static authored definitions (eras, careers, institutions, works/documents, challenges, and historical epics) are native typed Godot Resources tracked in Git and loaded through **Godot Resource Groups**. Dynamic campaign state and the multi-era historical ledger are persisted with **godot-sqlite**; GDScript owns domain rules and indexed in-memory state, while SQLite is the durable storage layer. Persistence must not decide game rules.

## Addon-first architecture

Use established Godot addons and engine features for their intended subsystem. Do not recreate a subsystem already selected for the project. The planned stack, responsibilities, and integration rules are recorded in [docs/STACK.md](docs/STACK.md).

Authored content belongs in `content/`; schemas belong in `src/data/`; simulation rules belong in `src/sim/`; presentation belongs in `src/ui/`. Keep content out of hard-coded gameplay logic. Do not add placeholder scripts, dummy scenes, empty stubs, or invented content.

## Repository layout

- `src/core/` — deterministic simulation primitives, command/result contracts, and the CampaignDB persistence boundary.
- `src/data/` — typed Resource schemas and validation (authored schemas are a later step).
- `src/sim/career/` — career state and career rules.
- `src/sim/world/` — historical actors, institutions, resource flows, challenges, and epics.
- `src/sim/resolution/` — the single action-resolution boundary.
- `src/ui/` — presentation that dispatches commands and renders results.
- `content/` — authored Resource definitions.
- `docs/STACK.md` — addon-first subsystem choices and integration boundaries.
- `tests/` — automated tests and invariants.

Git does not track empty directories. Directory contract documents establish the intended boundaries without adding dummy code or placeholder content.

## Pinned addons

- **gdUnit4 v6.2.3** — exact upstream commit pinned as a submodule at `vendor/gdUnit4`; only its official addon directory is staged.
- **Godot Resource Groups v0.4.2** — exact upstream commit pinned as a submodule at `vendor/godot-resource-groups`; only `addons/godot_resource_groups` is staged.
- **godot-sqlite v4.9** — official upstream `addons.zip` release archive, downloaded by the setup script and SHA-256 verified before extraction. Release asset digest: `95e91b72fe32984a84edaf6357a78753661f37a170cb362f5b948e0ede7c2cb0`. This release targets Godot 4.7.1 and is compatible with the locked 4.7.2 project.

Generated addon copies under `addons/` are ignored and recreated by `scripts/setup_addons.sh`. Source pins and dependency integrity data remain tracked.

## Local development

Use Godot 4.7.2-stable Standard and Python 3.10+.

Initialize the pinned submodules and stage all approved addons:

```sh
git submodule update --init --recursive
bash scripts/setup_addons.sh
```

The setup script downloads godot-sqlite v4.9, verifies the exact release SHA-256, and refuses to extract an archive that fails verification. Requires `curl`, `unzip`, and `sha256sum`.

Install the pinned lint/format tool:

```sh
python -m pip install -r requirements-dev.txt
```

Lint and format-check tracked project GDScript (excluding all vendored source):

```sh
gdlint $(git ls-files '*.gd' | grep -v '^vendor/')
gdformat --check $(git ls-files '*.gd' | grep -v '^vendor/')
```

Import and parse the project:

```sh
godot --headless --editor --path . --quit
```

Run gdUnit4 headlessly (v6 requires explicitly acknowledging headless limitations; this suite does not use UI interaction):

```sh
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests --ignoreHeadlessMode
```

CI runs these checks on pull requests and pushes to `main`. The gdUnit4 runner's orphan detection is part of the test gate.
