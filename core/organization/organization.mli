(** The organization's layer of a core (docs/business.md, the shared review queue): the roster's people come in
    ([Team.Door]), rule on the shared queue under the review policy ([Team.Desk], [Team.Policy] with the project's
    CODEOWNERS), write their pull request rulings to GitHub under their own identity, sign in through the
    organization's identity provider ([/sso/start], [/sso/callback]) and are deprovisioned by it ([/scim/v2/Users]). *)

(** How a settled ruling is carried out where the core keeps that item. *)
type carry = {
  diff : Protocol.command -> (unit, Protocol.problem) result Lwt.t;  (** [diff.accept] or [diff.return] through the kernel. *)
  layer : Protocol.proposal_id -> [ `Accept | `Decline ] -> (unit, Protocol.problem) result;
  access : by:string -> Protocol.access_id -> Protocol.access_answer -> note:string -> (unit, Protocol.problem) result;
}

val team :
  Log.t ->
  session:Protocol.session_id ->
  project:string ->
  config:string ->
  door:Team.Door.t ->
  Integration.Hub.t ->
  pulls:Inbox.Pulls.t ->
  carry ->
  Server.team

(** The people besides the owner whose own desktops the workspace program builds when they come in. *)
val viewers : door:Team.Door.t -> unit -> Layers.Stack.viewer list
