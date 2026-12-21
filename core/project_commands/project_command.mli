(** A command the project declares in [.teaide/commands.json] (docs/decisions.md, D112): one program with typed
    arguments, run contained with its argv quoted by the core and its input on stdin, answering stdout, stderr, the
    exit code and the time. Widgets and agents reach it as the [Commands] module; its consent card says it in words,
    and "Always" binds to its declared shape. *)

type t

(** One call of a command with arguments that fit its declaration. *)
type call

(** The project's commands; none when the file is absent, the reason when it does not parse. *)
val declared : project:string -> (t list, string) result

val name : t -> string

(** What its consent card calls it. *)
val title : t -> string

(** A command an agent proposes to declare, read from its answer: evidence that it parses as the project's own
    declarations do (D112, amended 2026-12-21). *)
type proposal

(** The schema of the answer [proposed] reads. *)
val declaration_jsonschema : Yojson.Basic.t

val proposed : Yojson.Safe.t -> (proposal, string) result
val proposed_command : proposal -> t

(** What the consent card shows of a proposal: the command in words, and the entry the core writes. *)
val proposal_call : proposal -> Protocol.consent_call

(** Adds the proposal to [.teaide/commands.json] once the person allowed it, keeping every command there, and answers
    the command as the file reads back; a name already declared is refused, and nothing is written when the result would
    not read. *)
val written : project:string -> proposal -> (t, string) result

(** The tool the [Commands] module calls it through, such as [sqlgg_generate] for [sqlgg.generate]. *)
val tool : t -> Integration.Client.tool

val called : t -> Yojson.Safe.t -> (call, string) result
val command : call -> t
val seconds : t -> int
val reach : t -> Protocol.call_reach

(** What the consent card shows: the command's words, the arguments' choices, what its input is, and its shape. *)
val consent : call -> Protocol.consent_call

(** The call as one contained shell command: the program and each argument quoted, the input piped in from the
    shell's own [printf], stderr kept apart behind a marker. *)
val script : call -> string

type timeout = { seconds : int }
type staged = { diff : string; files : string list }

(** What a command answers: what it printed, how it ended and, where it wrote files, what became of them. *)
type answer = {
  stdout : string;
  stderr : string;
  exit_code : int;
  took : Duration.t;
  timed_out : timeout option;
  staged : staged option;  (** The diff that waits for the person's review. *)
  dropped : string list option;  (** The files a command that only reads wrote in its sealed copy. *)
}

val answer_to_json : answer -> Yojson.Basic.t

(** The answer to the call from what the contained run printed, with nothing of the files it wrote. *)
val answered : call -> output:string -> ending:Contained.ending -> took:Duration.t -> answer

(** When the declarations were last hosted as the [Commands] integration. *)
type stamp = Unhosted | Hosted of float option

(** Hosts the declarations as the [Commands] integration again when [.teaide/commands.json] changed since [stamp]. *)
val hosted : Integration.Hub.t -> project:string -> stamp -> stamp
