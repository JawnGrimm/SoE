class_name ActionCommandValidator
extends RefCounted


static func is_valid(
	command: ActionCommand, expected: StringName, clock: SimClock, resolver_ready: bool
) -> bool:
	return (
		resolver_ready
		and command != null
		and command.action_type == expected
		and not command.actor_id.is_empty()
		and command.issued_tick == clock.tick
	)
