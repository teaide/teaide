(** Why the cloud server refused something, as [{code, ...}]. *)

type t =
  | Local_off  (** The local sign-in by name is off on this server. *)
  | Provider_off of Provider.t  (** This server has no client for this provider. *)
  | No_sso of string  (** No company's sign-in is set up for this email domain. *)
  | Sign_in_unknown  (** No pending sign-in has this poll secret: never started, cancelled, or already taken. *)
  | Sign_in_expired
  | Sign_in_failed of string  (** The provider refused, or its answer did not verify; what happened. *)
  | Unauthenticated  (** No session, or one the server does not know or that has expired. *)
  | Device_unknown
  | Device_revoked
  | Device_name_taken of Name.t
  | Challenge_unknown  (** Never issued, already used, or expired. *)
  | Signature_invalid
  | Rate_limited of { retry_after : float }
  | Sign_ins_full of { retry_after : float }  (** The server holds its most sign-ins under way; the oldest ends in [retry_after] seconds. *)
  | Peer_offline of Device.Id.t  (** No live device of the account serves under this id. *)
  | Stream_unknown of Stream.Id.t
  | Stream_taken of Stream.Id.t
  | Malformed of Decode.error
  | Door_closed  (** The door a guest came through closed: its invite was revoked or ran out, so the guest's link ends. *)
  | Domain_taken of Domain.t  (** Another account proved this domain first. *)
  | No_company  (** The account is in no company, and sets none up. *)
  | Not_admin
  | Outside_company of { domain : Domain.t; signed : Email.t option }  (** Not signed in with a work account at the domain, but as [signed]. *)
  | Sign_in_stale  (** Signed in at work too long ago to be let in without signing in again. *)
  | Pass_unknown  (** Never given, or run out. *)
  | Streams_full  (** A guest's link holds as many streams as a guest may. *)

val code : t -> string
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
