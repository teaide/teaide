(** What a person may run, as one check: the right their role must hold for the command, then, for a guest held to one
    chat, that chat's limits ([Asks.command]), then never a file of secrets for a guest ([Veil.command]). Their page,
    their widgets and their agents over MCP pass this same check, so an agent never gets more than its person. A guest
    never settles what is the owner's own ([owners], from [Sight.owners]). *)

val theirs : Veil.reader -> owners:(Sight.owned -> Sight.owned option) -> Protocol.command -> (Protocol.command, Protocol.problem) result

val command :
  Member.t ->
  Sight.held option ->
  Veil.reader ->
  owners:(Sight.owned -> Sight.owned option) ->
  Protocol.command ->
  (Permit.t * Protocol.command, Protocol.problem) result
