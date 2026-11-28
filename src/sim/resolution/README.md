# Action resolution

The authoritative choke point for player commands. Resolution validates permissions and state, applies consequences, records outcomes, and returns a typed result. Presentation must dispatch commands here instead of mutating simulation state.
