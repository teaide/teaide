(** The web for a turn the person allowed it: a search through one backend, and a page read as text. TeaIDE hosts it
    as two integrations every turn sees, [web] ([Web.search], [Web.fetch]) and [capabilities]
    ([Capabilities.request]); the agents' handlers let a call through only with the turn's grant. *)

(** One search result. *)
type hit = { title : string; url : string; snippet : string }

(** A page as the model reads it: its title and its text without markup. *)
type readable = { title : string; text : string }

(** Where searches go, chosen in the order written. *)
type backend =
  | Stubbed of string option  (** A scratch run or a test: only the searches and pages of [TEAIDE_WEB_STUB], a file. *)
  | Endpoint of string  (** A SearXNG-compatible JSON search at this address, from [TEAIDE_WEB_SEARCH]. *)
  | Claude_code of string  (** Claude Code's own WebSearch, run as [claude -p] with only that tool, on the person's login. *)
  | Unavailable  (** None of these on this computer. *)

type error =
  | No_search  (** No backend to search with. *)
  | Unrecorded of string  (** A scratch run met a search or a page its stub file does not hold. *)
  | Unreached of string
  | Answered of int  (** The server answered with this status instead of a page. *)
  | Unreadable of string  (** The search backend's answer held no results TeaIDE could read. *)
  | Not_text of string  (** A page of this media type, which TeaIDE does not read. *)

val backend : unit -> backend

val search : backend -> string -> (hit list, [> `Web of error ]) result Lwt.t
val fetch : backend -> Capability.Url.t -> (readable, [> `Web of error ]) result Lwt.t

val readable : string -> readable

val json_of_error : error -> Yojson.Safe.t

val host : Integration.Hub.t -> backend -> (unit, [> `Hub of Integration.Hub.problem ]) result
