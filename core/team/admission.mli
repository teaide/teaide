(** What a person may run, as one check: the right their role must hold for the command, then, for a guest held to one
    chat, that chat's limits ([Asks.command]), then never a file of secrets for a guest ([Veil.command]). Their page,
    their widgets and their agents over MCP pass this same check, so an agent never gets more than its person. A guest
    never answers an ask that is the owner's own ([owners], from [Sight.owners_ask]). *)

val theirs : Veil.reader -> owners:(Protocol.consent_id -> Protocol.consent_id option) -> Protocol.command -> (Protocol.command, Protocol.problem) result

val command :
  Member.t ->
  Sight.held option ->
  Veil.reader ->
  owners:(Protocol.consent_id -> Protocol.consent_id option) ->
  Protocol.command ->
  (Permit.t * Protocol.command, Protocol.problem) result
