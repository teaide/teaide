(** The person's yes to a call that cannot be taken back, for agents and widgets alike: a
    consent card in the review queue, and what was granted for a whole goal or widget. All of
    it is a fold of the log. A call is steered when text from outside reached its arguments or
    the choice to make it: an answer of a call [untrusted] names (a name covers its module's
    calls), or of [fetch]. *)

(** What the person is asked (R-T142). *)
type question =
  | Plain of Protocol.consent_call  (** "Always", given before for the same call, answers it. *)
  | Steered of { call : Protocol.consent_call; by : string * string list }
      (** It follows text from outside, which the calls [by] brought; only the person answers it, every time. *)

val steering : untrusted:string list -> Value.source list -> Protocol.consent_call -> question

val teagent : Device.question -> question

(** What a call can do, as its consent card says it: [Call_reads] only for a terminal command TeaIDE knows reads and
    changes nothing (such as [sqlite3 -readonly], [git log], [ls]), written without a shell metacharacter outside
    quotes, its input at most one quoted here-document ([<<'SQL'] … [SQL], the last thing it holds) that [sqlite3]
    reads as queries; every other call changes something. *)
val reach : Protocol.consent_call -> Protocol.call_reach

val offer : Log.t -> session:Protocol.session_id -> Protocol.asker -> Protocol.consent_call -> unit

val ask : Log.t -> session:Protocol.session_id -> Protocol.asker -> question -> Device.consent Lwt.t

val gated :
  Log.t -> session:Protocol.session_id -> Protocol.asker -> question -> (unit -> 'a Lwt.t) -> ('a, [> `Declined ]) result Lwt.t
