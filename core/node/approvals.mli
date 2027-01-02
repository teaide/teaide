(** Who waits for the person to open one folder to TeaIDE. Each asker asks in its own place, and a yes said in any of them
    lets everyone in. *)

type 'asker t

type 'asker event =
  | Wants of 'asker
  | Allowed  (** The person said yes, whoever asked. *)
  | Declined of 'asker  (** The person said no to this one only. *)
  | Left of 'asker  (** It ended before an answer. *)

type 'asker verdict =
  | Ask  (** Show the person this asker's own question. *)
  | Join  (** This asker's question is already shown. *)
  | Let_in of 'asker list
  | Turn_away of 'asker
  | Nothing

val fresh : 'asker t
val step : 'asker t -> 'asker event -> 'asker t * 'asker verdict
