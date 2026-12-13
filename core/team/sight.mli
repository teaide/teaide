(** Which logged events reach a socket. The owner and the owner's phones get them all; anyone else in the project never
    gets the owner's own devices (pairings and their revocations). *)

(** Who reads the feed. *)
type reader = Owner | Guest

val shown : reader -> Protocol.event -> Protocol.event option
