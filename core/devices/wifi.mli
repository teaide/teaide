(** The person's Wi-Fi switch for this computer: off, or on with the private address and port phones on the same
    network open. It is kept in the TeaIDE home ([wifi.json]) so every core of the machine reads the same switch; one
    of them holds the door at a time. [TEAIDE_LAN] pins the address and port it opens; else it opens this machine's
    private IPv4 address on port 7777. Plain HTTP: anyone on that network can read the traffic. *)

type t

(** What the switch says now: on at an address and port; off, with what turning it on would open; or off with no way on. *)
type standing =
  | Opened of { lan : Lan.t; port : int }
  | Closed of { lan : Lan.t; port : int }
  | Unavailable of string  (** Off, and this machine has no private IPv4 address to open; why. *)

type error =
  | Unsaved of { path : string; report : string }
  | No_address of string  (** No private IPv4 address of this machine: it is on no local network. *)

val create : home:string -> pinned:Lan.t option -> t
val standing : t -> standing
val set : t -> Protocol.wifi_switch -> (standing, [> `Wifi of error ]) result
val origin : lan:Lan.t -> port:int -> string
