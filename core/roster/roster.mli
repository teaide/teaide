(** The [agents] integration: goals, agents, what waits for the person, and each one's timeline,
    as tools the core answers itself. The palette lists them, Auto draws them, widgets call them
    through the [Agents] module, and agents call them like any integration, a changing call
    through the consent card. *)

val host : Log.t -> session:Protocol.session_id -> project:string -> Agents.t -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
