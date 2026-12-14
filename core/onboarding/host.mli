(** Onboarding and the organization's native work objects in a core whose person has joined an organization
    ([<config>/profile.json]). It logs [member.joined] the first time this project sees them; hosts the [work]
    integration (issues, boards and docs of [<config>/org/], with one-way imports of the Jira and Notion exports
    dropped into [<org>/imports/jira/] and [<org>/imports/notion/<export>/]) and the [onboarding] integration (the
    person's progress and the team's time to a first merged change, the people, access requests); and keeps the
    organization's access requests and this core's journal in step: a request this person may approve becomes
    [access.asked] in their review queue, a grant or a refusal reaches the requester's journal, and a grant turns
    the capability's integration on for them. [answer] answers a request as a person of the roster, who must be one
    of the capability's approvers. *)

type t

val start :
  Log.t ->
  session:Protocol.session_id ->
  config:string ->
  owner:Chat.Author.t ->
  Integration.Hub.t ->
  (t, [> `Profile of Profile.error | `Hub of Integration.Hub.problem ]) result

val run : t -> unit Lwt.t
val answer : t -> by:string -> access:Protocol.access_id -> Protocol.access_answer -> note:string -> (unit, Protocol.problem) result

(** Where an issue's status stands, whatever its name. *)
type category = To_do | In_progress | Done

(** What [work.update_issue] takes: an issue and the fields that change. *)
type updated = { id : Derived.Words.t; title : string option; status : string option; category : category option; assignee : string option }

val updated_of_json : Yojson.Basic.t -> updated
val updated_to_json : updated -> Yojson.Basic.t
