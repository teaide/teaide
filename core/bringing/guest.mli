(** The guest's side of a brought agent ([teaide bring LINK]): her own core, on her own device, links to the room's
    core with her invite ({!Link}), offers the runtimes her TeaIDE project sets up (Codex through its app server,
    Claude Code natively), and when she brings one, runs its turns here with her own login. One on her plan answers
    only her ({!Backing}): it is brought only when it takes no requests from others. The runtime's only tool
    is TeaIDE's MCP server, which this side relays up the link unread; the room's core answers each message in her
    agent's lane. No credential of hers is ever sent: every message up passes {!Brought.Wire.Outbound}. *)

(** Who she is in her commits. *)
type author = { name : string; email : string }

(** What the room asks her, and her answer: on her terminal, or from a test's script. *)
type answers = Brought.Wire.about -> Brought.Wire.answer Lwt.t

(** One MCP message relayed up and answered: its method and the milliseconds the round trip took. *)
type relayed = { meth : string; millis : float }

type error =
  | Unreadable_link of string  (** Not an invite link of TeaIDE. *)
  | Unreachable of string
  | Refused of string  (** The room's core refused the link. *)

val run :
  project:string -> author:author -> answers:answers -> say:(string -> unit) -> relayed:(relayed -> unit) -> string -> (unit, [> `Guest of error ]) result Lwt.t

val describe : error -> string
