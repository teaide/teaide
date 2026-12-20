(** What the widget maker, the critic, the planner, the agents and questions need from the host: the model behind
    teagent's model server, metered against a job (R-T166, K2), where a job journals its turns, and a folder granted
    through one handle (R-T168, R-T171). Nothing here writes a widget or reaches the project's files. [granted] is the
    OS every program TeaIDE runs starts from: the project, with TeaIDE's own state withheld from every tool (R-T140)
    but for what agents read and propose changes to ([.teaide/rules], [threads], [workspace] and [brief.md]), and
    with the answers of the [untrusted] calls taken as text from outside (R-T142). *)

(** Where a job journals its host turns: [.teaide/log/goals], [questions] or [reviews] of the project, as
    [<key>.jsonl]; or, when TEAIDE_REPLAY_GOALS names a folder, that folder's [<key>.jsonl], replayed. [recorded] reads
    the events of such a file, or of an agent's, none when it cannot be read. *)
module Journal : sig
  (** What the job works on, which names its journal. *)
  type t = Goal of Protocol.goal_id | Question of Protocol.question_id | Review of Protocol.shot_id

  val opened : project:string -> t -> Job.Journal.t
  val recorded : string -> Driver.event list
end

(** Folders that programs or the host serve with the scheme protocol, mounted as [/<name>] in the OS of every goal,
    question and the core's root through a handle named apart (R-T182): an app's server or filesystem, a machine over
    ssh, and the core's own [/ui]. Each root is built once when it is mounted and put into every OS as it is (R-T179),
    so every goal stays a child of the core's root. Each answers through here, told which process asks (R-T183), so a
    server that restarts keeps its mount, a stopped one answers [Unavailable], and whoever mounted it hears when it
    goes offline or comes back. *)
module Mounts : sig
  type t

  (** What a mount's handle lets agents do: read it, or write it too, each write staged until the person approves it. *)
  type access = Reads | Writes

  (** How a mount answered last. *)
  type state = Online | Offline of string

  (** What answers a mount now: a server told who asks, or nothing, and why. *)
  type serving = Answering of (caller:Scheme.caller -> Scheme.request -> Scheme.response Lwt.t) | Stopped of string

  val mounted : t -> name:string -> handle:string -> access -> heard:(state -> unit) -> serving -> unit
  val kept : t -> name:string -> (caller:Scheme.caller -> Scheme.request -> Scheme.response Lwt.t) -> unit
  val unmounted : t -> name:string -> unit
  val answered : t -> name:string -> caller:Scheme.caller -> Scheme.request -> Scheme.response Lwt.t
  val offline : t -> string -> (string * string) option
  val named : t -> string list

  val outside : t -> Os.t -> Handler.outside list
  (** What [os] takes as text from outside, without the mounts the core itself keeps. *)

  val granted : t -> project:string -> apis:Api.t list -> untrusted:string list -> Os.t
end

(** The core's root job, parent of every goal's, question's and review's, served to [teagent --attach] (K6). *)
module Core : sig
  type t

  val started : widest:(Mounts.t -> Os.t) -> t
  val mounts : t -> Mounts.t
  val served : t -> project:string -> unit
  val child : t -> name:string -> journal:Job.Journal.t -> Os.t -> Job.Quota.t -> Job.t
end

(** The model behind teagent's model server: each turn is held against one job's tokens before it starts, cut to what
    the job has left, ended when the job ends, journaled in the job, and charged what it used. [quota] bounds a job's tokens
    and nothing else; [bounded] meters against a job of the core's root, named [name], over the project with such a
    quota; [charged] is what a turn costs its job, tokens read from the provider's cache at a tenth. *)
module Meter : sig
  type t

  (** What a meter hears of a turn while it runs: that it began, each piece the model streams, that it is over. *)
  type heard = Began | Streamed of Streaming.Event.t | Over

  (** What a charged turn took, what it was for, the model it ran on and the dollars its runtime estimated, if it did. *)
  type spent = { usage : Llm.usage; counted : Model.counted; thinking : string; seconds : float; cue : Model.cue; model : string; cost : float option }

  val charged : fresh:int -> cached:int -> output:int -> int

  val quota : tokens:int -> Job.Quota.t
  val metered :
    ?select:(Model.cue -> Model.t option) ->
    ?session:(Model.t -> Model.chat option) ->
    Model.t ->
    Job.t ->
    charged:(spent -> unit) ->
    heard:(heard -> unit) ->
    t
  val bounded : Core.t -> name:string -> project:string -> journal:Job.Journal.t -> tokens:int -> Model.t -> t
  val named : t -> string -> t

  val turn :
    t ->
    ?model:Model.t ->
    cue:Model.cue ->
    ?stable:string ->
    ?control:((string -> (unit, string) result Lwt.t) option -> unit) ->
    ?action:Protocol.provider_action ->
    ?tools:Model.tools ->
    ?chat:Model.chat ->
    system:string ->
    Llm.message list ->
    (Llm.reply, [> `Model of Protocol.model_fault | `Killed of string ]) result Lwt.t
end

(** A model turn the host makes itself and hands to the session that asked for it. *)
module Turn : sig
  (** One message of a conversation with the model. *)
  type said

  val person : string -> said
  val model : string -> said

  val asked :
    Meter.t ->
    cue:Model.cue ->
    ?stable:string ->
    system:string ->
    said list ->
    (string, [> `Model of Protocol.model_fault | `Killed of string ]) result Lwt.t
end

val granted : project:string -> apis:Api.t list -> untrusted:string list -> Os.t

(** A folder granted as the OS of the project whose programs hold only [layer : Handle Fs { read, write }] on it, a
    folder outside the project bound as the root [/layer]. TeaIDE's own state stays withheld but for that folder.
    teagent makes the folder on the first commit (R-T171), so the host never makes it first. *)
module Root : sig
  (** Where the folder is: under the project, by the names that lead to it, or outside it. *)
  type t = Inside of string list | Outside of string

  val placed : project:string -> string -> t
  val directory : project:string -> t -> string
  val granted : project:string -> t -> (Os.t * Tools.Path.t, [> `Root of string ]) result
end
