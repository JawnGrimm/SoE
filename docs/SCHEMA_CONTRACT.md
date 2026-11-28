# Authored Content Schema Contract

This document is the authoritative content-schema contract for Scribe of Eras. It is versioned with the implementation; no external GDD is assumed.

## Gameplay progression

The authored gameplay loop is **Assignments → Challenges → Epics**. Assignments are the repeatable professional activity; completed activity records may participate in Challenge conditions. Challenges may initiate or advance longer Epics. These Resources define authored possibilities, not live campaign state.

All six definitions are native Godot Resources. Their `id` is a globally unique, non-empty `StringName`; `display_name` is a non-empty human-readable `String`. Arrays and dictionaries are authored data, not hard-coded era/resource registries. Metadata is an extensibility dictionary and is not a substitute for required typed fields.

## Resource schemas

| Resource | Required fields |
|---|---|
| EraDef | `id: StringName`, `display_name: String`, `order_index: int`, `resource_keys: Array[StringName]`, `skill_keys: Array[StringName]`, `document_medium: StringName`, `transition_expr: String`, `metadata: Dictionary` |
| CareerDef | `id: StringName`, `display_name: String`, `available_era_ids: Array[StringName]`, `ranks: Array[Dictionary]` (each has `id`, `display_name`, `min_xp`), `primary_skill_keys: Array[StringName]`, `metadata: Dictionary` |
| InstitutionDef | `id: StringName`, `display_name: String`, `era_ids: Array[StringName]`, `starting_resources: Dictionary`, `authority_tags: Array[StringName]`, `metadata: Dictionary` |
| AssignmentDef | `id: StringName`, `display_name: String`, `era_ids: Array[StringName]`, `career_ids: Array[StringName]`, `institution_ids: Array[StringName]`, `required_skills: Dictionary`, `allowed_actions: Array[StringName]`, `forgery_allowed: bool`, `base_exposure_risk: float`, `precondition_expr: String`, `action_outcomes: Dictionary`, `metadata: Dictionary` |
| ChallengeDef | `id: StringName`, `display_name: String`, `era_ids: Array[StringName]`, `trigger_expr: String`, `severity: int` (1–5), `resolution_options: Array[Dictionary]`, `metadata: Dictionary` |
| EpicDef | `id: StringName`, `display_name: String`, `era_ids: Array[StringName]`, `start_condition_expr: String`, `stages: Array[Dictionary]`, `metadata: Dictionary` |

### Nested record contracts

- Career rank records require non-empty `id`, non-empty `display_name`, and integer `min_xp >= 0`.
- Each AssignmentDef `allowed_actions` entry is a data-driven action key (for example stamps, forgeries, silences, alliances). `action_outcomes` must contain a matching key for every allowed action. Each outcome value is a Dictionary describing official and hidden/forensic consequences; the schema deliberately leaves consequence vocabulary extensible.
- Challenge resolution records require non-empty `id`, non-empty `label`, a String `condition_expr`, and an `effects` Dictionary. An empty `condition_expr` means the option is unconditional; non-empty expressions are syntax-checked. Effects must be able to represent loss, demotion, exile, and succession outcomes; these are authored outcomes, not hard-coded branches in the validator.
- Epic stage records require non-empty `id` and an `effects` Dictionary. Every non-terminal stage requires a non-empty, syntactically valid `advance_expr`; the terminal stage may use an empty String because no further stage transition is required. Effects may represent institutional and era shifts.

## Validation and references

- IDs are globally unique across all six categories; duplicate IDs are rejected even when the Resources have different types. IDs and display names cannot be blank.
- Era order indices are unique and non-negative.
- Required non-empty arrays: EraDef `resource_keys` and `skill_keys`; CareerDef `available_era_ids`, `ranks`, and `primary_skill_keys`; InstitutionDef `era_ids`; AssignmentDef `era_ids` and `allowed_actions`; ChallengeDef `era_ids` and `resolution_options`; EpicDef `era_ids` and `stages`.
- Challenge severity is in the inclusive range 1–5.
- Era references resolve against EraDef IDs; career references resolve against CareerDef IDs; institution references resolve against InstitutionDef IDs. This applies to CareerDef.available_era_ids, InstitutionDef.era_ids, AssignmentDef.era_ids/career_ids/institution_ids, ChallengeDef.era_ids, and EpicDef.era_ids.
- Every AssignmentDef allowed action must have an action_outcomes entry.
- Every non-empty expression field is syntax-checked: EraDef.transition_expr, AssignmentDef.precondition_expr, ChallengeDef.trigger_expr, every resolution option condition_expr, EpicDef.start_condition_expr, and every Epic stage advance_expr.

## Condition expressions

Expressions use Godot 4.7.2's built-in `Expression`. The expression parser receives an explicit `PackedStringArray` of input names. Expressions must parse successfully; runtime evaluation for boolean conditions must return a Boolean. Context keys are supplied as named expression inputs in deterministic sorted-key order. Empty optional expression strings are allowed; Challenge trigger_expr and Epic start_condition_expr are required and non-empty. Expressions are authored data only and must not use custom scripting, arbitrary script loading, or mutation as a substitute for domain effects.

## Resource Groups

The Resource Groups v0.4.2 addon discovers `.tres` assets through a ResourceGroup's `base_folder`, `includes`, `excludes`, and generated `paths`. Runtime loading uses `ResourceGroup.load_all()`; the editor scanner rebuilds `paths`. The production group targets `res://content/`. Tests may inject an explicit ResourceGroup instance/path or an explicit Resource array, so fixture assets remain isolated under `tests/fixtures/`.

## Scope boundary

PR #3 implements schemas, cataloguing, validation, expression parsing, and tests only. Simulation engines under `src/sim/` and presentation scenes under `src/ui/` are later work (PR #4 onward). The production `content/` directory contains only its ResourceGroup definition until real authored content is approved.
