(** Why the cloud server refused something, as [{code, ...}]. *)

type t =
  | One_account_only  (** This server already has its one account, under another name. *)
  | Unauthenticated  (** No session, or one the server does not know or that has expired. *)
  | Device_unknown
  | Device_revoked
  | Device_name_taken of Name.t
  | Challenge_unknown  (** Never issued, already used, or expired. *)
  | Signature_invalid
  | Rate_limited of { retry_after : float }
  | Peer_offline of Device.Id.t  (** No live device of the account serves under this id. *)
  | Stream_unknown of Stream.Id.t
  | Stream_taken of Stream.Id.t
  | Malformed of Decode.error

val code : t -> string
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
