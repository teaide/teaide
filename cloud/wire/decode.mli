(** Reading the cloud's JSON messages: each failure names the field and what it should have held. *)

(** Where a message is not the shape it should be. *)
type error = { at : string; expected : string }

val field : string -> Yojson.Safe.t -> (Yojson.Safe.t, [> `Cloud_wire of error ]) result
val string : string -> Yojson.Safe.t -> (string, [> `Cloud_wire of error ]) result
val number : string -> Yojson.Safe.t -> (float, [> `Cloud_wire of error ]) result
val octets : string -> Yojson.Safe.t -> (string, [> `Cloud_wire of error ]) result
val list : string -> (Yojson.Safe.t -> ('a, ([> `Cloud_wire of error ] as 'e)) result) -> Yojson.Safe.t -> ('a list, 'e) result
val parsed : string -> expected:string -> ('a -> 'b option) -> ('a, ([> `Cloud_wire of error ] as 'e)) result -> ('b, 'e) result
val encoded : string -> Yojson.Safe.t

(** Octets as unpadded base64url, and back. *)
val base64url : string -> string

val of_base64url : string -> (string, [ `Msg of string ]) result
val json_of_error : error -> Yojson.Safe.t
val error_of_json : Yojson.Safe.t -> (error, [> `Cloud_wire of error ]) result
