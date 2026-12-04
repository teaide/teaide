(** The person's yes to a call that cannot be taken back, for agents and widgets alike: a
    consent card in the review queue, and what was granted for a whole goal or widget. All of
    it is a fold of the log. *)

val ask : Log.t -> session:Protocol.session_id -> Protocol.asker -> Protocol.consent_call -> Device.consent Lwt.t

val gated :
  Log.t -> session:Protocol.session_id -> Protocol.asker -> Protocol.consent_call -> (unit -> 'a Lwt.t) -> ('a, [> `Declined ]) result Lwt.t
