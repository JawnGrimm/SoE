# Source architecture contract

The source tree contains production GDScript only. It is divided by responsibility; authored historical content is not embedded in scripts.

- `core/` owns deterministic primitives, stable IDs, the discrete clock, and typed command/result contracts.
- `data/` owns typed Resource schemas and schema/reference validation.
- `sim/career/` owns player career state and career rules.
- `sim/world/` owns world actors, institutions, resource flows, Challenges, and Epics.
- `sim/resolution/` owns the authoritative command validation and consequence-resolution boundary.
- `ui/` owns presentation and command dispatch; it may not mutate simulation state.

Simulation and presentation must not depend on persistence implementation details. No module is created until it contains a complete, needed contract or implementation.
