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

val ask : Log.t -> session:Protocol.session_id -> Protocol.asker -> question -> Device.consent Lwt.t

val gated :
  Log.t -> session:Protocol.session_id -> Protocol.asker -> question -> (unit -> 'a Lwt.t) -> ('a, [> `Declined ]) result Lwt.t
