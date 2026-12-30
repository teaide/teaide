(** Whether anybody or anything needs a core now, as the core itself says. *)

type t =
  | Idle [@name "idle"]  (** No page, no work: it may rest. *)
  | Watched [@name "watched"]  (** A page or a program is connected. *)
  | Working [@name "working"]  (** Work goes on, waits for the person or is due later. *)
  | Reachable [@name "reachable"]  (** Another device may come to it: the cloud, or the Wi-Fi door. *)
[@@deriving json, eq] [@@compact_variants]

(** The path a core answers its standing on. *)
val path : string

(** Asks the core at a seat, not counting the asker's [own] connections; [None] when it did not answer in time. *)
val told : own:int -> Seat.t -> t option Lwt.t

(** As [told], not counting the asker's [own] connections. A core that does not say is [Working]. *)
val asked : own:int -> Seat.t -> t Lwt.t

(** How long a core is given to answer. *)
val patience : Duration.t
