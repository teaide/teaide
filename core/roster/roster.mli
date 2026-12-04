(** The [agents] integration: goals, agents, what waits for the person, and each one's timeline,
    as tools the core answers itself. The palette lists them, Auto draws them, widgets call them
    through the [Agents] module, and agents call them like any integration, a changing call
    through the consent card. The Ask thread tools write as [owner], the person who runs the core. *)

val host :
  Log.t ->
  session:Protocol.session_id ->
  project:string ->
  skills:Skills.Catalog.roots ->
  Agents.t ->
  Converse.t ->
  owner:Chat.Author.t ->
  members:(unit -> Widgets.Host.member list) ->
  Integration.Hub.t ->
  (unit, [> `Hub of Integration.Hub.problem ]) result
