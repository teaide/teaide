(** TeaIDE's MCP server (docs/mcp.md): the tools generated from the protocol ([Mcp_api.Tool]), [listen], the
    hand-written tools of TeaIDE's integrations, the resources (the API reference, llms.txt, the widget library, and
    the person's event feed, which a client can subscribe to) and the recipes ([Mcp_api.Prompt]). Every call goes
    through what [person] does, which is one person's own checks: the server holds no rights of its own. *)

(** What an MCP session reaches as one person. *)
type person = {
  runs : Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t;
      (** A command as this person, the path their widgets' calls take. *)
  tools : Integration.Surface.t;  (** The hand-written tools of TeaIDE's integrations. *)
  calls : client:string -> Integration.Surface.entry -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t;
      (** One of them, as this person, for the client that calls it (its [clientInfo] name, which a card names). *)
  heard : after:int -> int * Yojson.Safe.t list;
      (** The events after a cursor that this person's page gets, as [event_to_json] writes them, and the cursor after them. *)
  later : int -> unit Lwt.t;  (** Resolves once the log holds an event after this cursor. *)
  drawn : Yojson.Safe.t -> Yojson.Safe.t;  (** An answer as this person may see it: a guest never gets a secret. *)
}

(** A document an agent reads, by its URI. *)
type resource = { uri : string; name : string; about : string; mime : string; text : string }

(** The URI of the person's event feed, which [resources/subscribe] follows. *)
val events : string

val documents : ?feed:(unit -> string) -> resource list -> Json_rpc.t -> Json_rpc.t option

(** One client's session: what it subscribed to, and where its notifications go. *)
type session

val session : unit -> session

(** Sends this session's notifications here from now on (an SSE stream, or a stdio client). *)
val notifying : session -> (Yojson.Basic.t -> unit Lwt.t) -> unit

(** Tells the session, for as long as it runs, each time the person's feed moves while it is subscribed to it. *)
val followed : person -> session -> unit Lwt.t

(** The answer to one JSON-RPC message: [None] for a notification. *)
val answer : resource list -> person -> session -> Json_rpc.t -> Json_rpc.t option Lwt.t
