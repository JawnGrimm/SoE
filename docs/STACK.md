# Addon-First Architecture & Stack

This document is an architectural decision record for Scribe of Eras. It prevents coding agents and contributors from building bespoke versions of subsystems that the project has already selected.

## Rule: reuse before implementing

Before designing or writing a subsystem:

1. Check this stack and the installed/approved Godot addons.
2. Use the selected addon or engine feature for its stated responsibility.
3. Add only the project-specific integration, domain rules, and presentation glue.
4. Do not fork or replace an addon, or build a parallel subsystem, without an explicit reviewed architecture decision.

Addon-first does not mean that addons own game rules. Project domain logic remains in typed GDScript and the simulation command/resolution boundary.

## Selected subsystem responsibilities

| Subsystem | Selected technology | Responsibility |
|---|---|---|
| Campaign and historical-ledger persistence | **godot-sqlite** | SQLite-backed durable campaign state, history, and ledger records. |
| Authored content loading | **Godot Resource Groups** | Discover and load authored native Godot Resource definitions by group/category. |
| State transitions | **Godot State Charts** | Explicit state-machine behavior for systems that need state charts; do not create a competing hand-rolled chart framework. |
| Dialogue | **Dialogue Manager** | Dialogue authoring, sequencing, and runtime; connect dialogue outcomes to typed game commands. |
| Card UI | **SimpleCards** | Card-oriented UI presentation and interaction. |
| Camera | **Phantom Camera** | Camera behavior and camera tooling for supported scenes. |

These are selected architectural dependencies. Integrate each as the relevant layer is implemented; this foundation PR does not add gameplay integrations or pretend that the addons are already configured.

## Persistence boundary

- godot-sqlite is the durable storage subsystem for campaign state and the multi-era historical ledger.
- GDScript domain models and simulation rules define meaning, validation, consequences, and state transitions.
- Database access belongs behind a persistence boundary; UI and content Resources must not issue ad hoc SQL.
- Use schema/version migrations and explicit transaction boundaries when implementing persistence.
- Do not introduce a second persistence technology for the same campaign/ledger data without a reviewed decision.

## Content boundary

- Authored definitions are native typed Godot Resources stored and versioned in Git.
- Resource Groups are the content discovery/loading mechanism; content should not be rediscovered through custom directory-scanning registries.
- Resource schemas and validation live in `src/data/`; authored definitions live in `content/`.
- Dynamic campaign state is not authored content and must not be stored as static Resource definitions.

## Integration and dependency policy

- Keep addons as dependencies, not as the location for project-specific domain rules.
- Pin addon source to a reviewed release/tag or immutable commit when it is staged for implementation.
- Verify compatibility with the locked Godot **4.7.2-stable Standard** engine in CI before enabling an addon in production. Reassess after Godot 4.8 stable; do not silently change the engine pin.
- Record the exact source, version/commit, license, setup steps, and CI validation for each dependency when it is added.
- Do not add placeholder integration scripts, dummy scenes, empty stubs, or TODO-only scaffolding. A subsystem enters the repository when its intended contract and behavior can be implemented and tested.

## Scope of this document

This stack is locked at the architecture level. Actual addon installation, compatibility verification, SQLite schema, typed Resource blueprints, migrations, and subsystem integration are implementation work for subsequent reviewed PRs. No gameplay behavior is introduced by this document.
