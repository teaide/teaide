(** OAuth 2.1 as the MCP authorization spec asks: protected-resource metadata (RFC 9728),
    authorization server metadata (RFC 8414), dynamic client registration (RFC 7591), the
    authorization code with PKCE, and refresh tokens. *)

(** What a server's 401 says in its [WWW-Authenticate] header. *)
type challenge = { metadata : string option; scope : string option }

(** Who TeaIDE is to an authorization server. *)
type client =
  | Registered  (** Registered on the fly, when the server offers it. *)
  | Configured of { id : string; secret : string option }  (** Registered by the person beforehand. *)

(** A resource and the authorization server that guards it. *)
type discovery = private {
  resource : string;  (** The canonical URL of the server, sent as [resource]. *)
  issuer : string;
  authorization : string;
  token : string;
  registration : string option;
  scope : string option;
}

(** An authorization waiting for the person to log in. *)
type flow

(** A redirect that belongs to one flow. *)
type answer

(** Tokens for one resource, and what renewing them takes. *)
type grant

type error =
  | No_server of string  (** No authorization server metadata for this issuer. *)
  | No_pkce of string  (** This issuer does not offer PKCE with S256. *)
  | No_client of string  (** This issuer registers no clients on the fly, and none is configured. *)
  | Refused of { endpoint : string; status : int; code : string option }  (** With its OAuth error code. *)
  | Malformed of string  (** The endpoint at this URL answered something else than its JSON. *)
  | Denied of string  (** The redirect brought this OAuth error code instead of a code. *)
  | Wrong_issuer of string  (** The redirect came from this issuer, not the one asked. *)

val challenge : string option -> challenge
val discover : resource:string -> challenge -> (discovery, [> `Oauth of error | `Http of Http.error ]) result Lwt.t
val authorize : discovery -> client -> redirect:string -> (flow, [> `Oauth of error | `Http of Http.error ]) result Lwt.t
val url : flow -> string
val answered : flow -> (string * string) list -> answer option
val finish : answer -> (grant, [> `Oauth of error | `Http of Http.error ]) result Lwt.t
val access : now:float -> grant -> string option
val refreshed : grant -> (grant, [> `Oauth of error | `Http of Http.error ]) result Lwt.t option
val grant_of_json : Yojson.Safe.t -> grant option
val json_of_grant : grant -> Yojson.Safe.t
val json_of_discovery : discovery -> Yojson.Safe.t
val error_to_json : error -> Yojson.Basic.t
val challenge_to_json : challenge -> Yojson.Basic.t
