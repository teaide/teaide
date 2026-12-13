(** Whether an app's rights hold. Only provenance holds them without a card: a program the same bytes as one TeaIDE
    ships, or the rights the person allowed on the app's install card. Otherwise only the person's answer on the app's
    rights card does; nothing app.json says (its author, its name) counts. *)

(** A widget program's sources as read: app.json and its Elm files, or one Elm file. *)
type program

val program : string list -> program

(** [Shipped] when the program is the same bytes as one of the shipped twins, [Foreign] otherwise. *)
val copy : program option -> shipped:program list -> Consent.provenance

(** The person's answer on the app's rights card, for exactly these rights. *)
type answer = Unasked | Unanswered | Allowed | Denied

val standing : Consent.provenance option -> installed:string list option -> rights:string list -> answer -> Manifest.standing
