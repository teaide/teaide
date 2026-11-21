(** A private IPv4 address of this machine, and optionally a port, that the owner opted into ([TEAIDE_LAN]) so a phone
    on the same network can pair and connect without a tunnel. Plain HTTP: anyone on that network can read the traffic. *)

type t

type refusal =
  | Not_ipv4  (** Not four dotted decimal numbers, each 0 to 255. *)
  | Not_private  (** Outside 10/8, 172.16/12, 192.168/16 and 100.64/10: it could face the internet. *)
  | Bad_port  (** A port outside 1 to 65535. *)

val parse : string -> (t, [> `Lan of refusal ]) result
val address : t -> Unix.inet_addr
val port : t -> int option
val origin : t -> port:int -> string
