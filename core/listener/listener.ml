open Jsonkit.Primitives

module Wire = struct
  type refusal = { problem : Protocol.problem } [@@deriving to_json]
  type device = { device : string; name : string; push : string option; reach : string } [@@deriving to_json]
  type paired = { device : string; name : string } [@@deriving to_json]
  type push = { key : string; note : string option } [@@deriving to_json]
  type failure = { reason : string } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type pairing = { code : string option; [@option] name : string option [@option] } [@@deriving of_json]
    type presence = { screen : string option; [@option] item : string option [@option] } [@@deriving of_json]
    type location = { here : presence option [@option] } [@@deriving of_json]
    type tag = { kind : string option; [@option] traceparent : string option [@option] } [@@deriving of_json]
    type frame = { event : tag option; [@option] reply : tag option [@option] } [@@deriving of_json]
  end

  let refusal problem = (refusal_to_json { problem } :> Yojson.Safe.t)
end

type call = { meth : string; path : string; query : (string * string) list; headers : (string * string) list; body : string }
type page = { status : Status.named; headers : (string * string) list; body : string }

type team = {
  door : Team.Door.t;
  judge : Team.Permit.t -> Protocol.command -> (Protocol.info, Protocol.problem) result Lwt.t;
  github : Team.Member.t -> token:string -> (string, Protocol.problem) result Lwt.t;
  layers : Team.Member.t -> string;
  surface : Team.Member.t -> string -> string;
  web : origin:string -> call -> page option Lwt.t;
  veil : Team.Veil.t;
}

(** Where a hand-written tool of TeaIDE's integrations is answered, and whether it changes something. *)
type placed = { integration : string; tool : string; access : Integration.Client.access }

(** The person's answer on the card an agent's changing call raises. *)
type allowed = Allowed | Declined

(** What the core's MCP endpoint ([/mcp], docs/mcp.md) serves beside the protocol's own tools. *)
type mcp = {
  tools : unit -> Integration.Surface.t;  (** The hand-written tools of TeaIDE's integrations. *)
  placed : string -> placed option;  (** One of them, by its call name, such as [apps.new_app]. *)
  asked : said:string -> Protocol.consent_call -> allowed Lwt.t;  (** A consent card on the owner's page, saying [said]. *)
  resources : Mcp_server.resource list;
}

type commands = {
  handle :
    by:Protocol.steerer ->
    runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    Protocol.command ->
    unit Lwt.t;
  owned :
    call:string -> integration:string -> tool:string -> arguments:Yojson.Safe.t -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** A tool call from the owner's own shell, over the socket it opened as the owner: where the owner's ssh hosts
          lead is read without a card while it lasts. No agent, MCP client, widget or guest comes this way. *)
  watch : sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  display : Display.t;
  reaches : Protocol.widget_id -> Display.reach;
  layouts : Layout.Store.t;
  team : team;
  standing : unit -> Trust.standing;
  folder : string;
  host : unit -> string;
  trusted : unit -> (unit, Protocol.problem) result Lwt.t;
  secret : integration:string -> variable:string -> string -> (unit, Protocol.problem) result Lwt.t;
  use : integration:string -> [ `Demo | `Live | `Off ] -> (unit, Protocol.problem) result Lwt.t;
  pages : (string * string) list;
  relay : here:(Protocol.command -> unit Lwt.t) -> reply:(Protocol.reply -> unit Lwt.t) -> Relay.t;
  mcp : mcp;
}
type push_key = { key : string; note : string option }

type cloud = {
  sign_in : Protocol.cloud_way -> (Protocol.reply, Protocol.problem) result Lwt.t;
  stop : unit -> (unit, Protocol.problem) result;
  reopen : unit -> (unit, Protocol.problem) result Lwt.t;
  sign_out : unit -> (unit, Protocol.problem) result Lwt.t;
  revoke : string -> (unit, Protocol.problem) result Lwt.t;
  colleagues : unit -> Cloud_wire.Company.t option;
  company : Protocol.company_act -> (unit, Protocol.problem) result Lwt.t;
  here : by:string -> string option;
  doors_changed : unit -> unit;
}

let clips_route = "/clips/"
let media_route = "/media/"

type models = { handle : Protocol.command -> Protocol.reply option; offered : unit -> [ `Changed | `Same ] Lwt.t }

type clips = {
  capture : take:string -> Protocol.dictation_step -> (unit, Protocol.problem) result option;
  play : path:string -> key:string -> (string, [ `Forbidden | `Missing ]) result;
  remote : path:string -> (Clips.Remote.t, [ `Forbidden ]) result;
}

type notifier = {
  key : unit -> (push_key, string) result Lwt.t;
  subscribe : device:Protocol.device_id -> Yojson.Safe.t -> (unit, Protocol.problem) result;
  unsubscribe : device:Protocol.device_id -> endpoint:string -> unit;
  test : device:Protocol.device_id -> (unit, Protocol.problem) result Lwt.t;
}

type started = {
  url : string;
  origin : string;
  reach : unit -> Protocol.reach * string;
  stopped : unit Lwt.t;
  relayed : Devices.Device.t -> Lwt_unix.file_descr -> unit Lwt.t;
  invited : string -> Lwt_unix.file_descr -> unit Lwt.t;
  keyed : string -> (string * Team.Invite.audience) option;
  doors : unit -> (string * string * float) list;
  redeem :
    bond:(Devices.Credential.t -> Devices.Registry.bond) ->
    code:string ->
    name:string ->
    ( Devices.Device.t * Devices.Credential.t,
      [ `Unpaired | `Refused of [ `Registry of Devices.Registry.refusal | `Name of Collab.Person.Name.refusal | `Pairing of Devices.Pairing.error ] ] )
    result;
}

(** The launch secret; a socket that does not present it is refused. *)
module Token : sig
  type t

  val fresh : unit -> t
  val seated : Resting.Seat.t -> t
  val to_string : t -> string
  val matches : t -> string -> t option
end = struct
  type t = string

  let fresh () =
    In_channel.with_open_bin "/dev/urandom" (fun channel ->
        Option.get (In_channel.really_input_string channel 32))
    |> String.to_seq
    |> Seq.map (fun c -> Printf.sprintf "%02x" (Char.code c))
    |> List.of_seq |> String.concat ""

  let seated (seat : Resting.Seat.t) = seat.token
  let to_string t = t
  let matches t candidate = if Eqaf.equal t candidate then Some t else None
end

(** A GET or POST request line and its headers, names lowercased. *)
module Request : sig
  (** What a request does: fetch, post or patch a body, or delete. *)
  type verb = Get | Post of string | Patch of string | Delete

  type t = private {
    verb : verb;
    path : string;
    query : (string * string) list;
    headers : (string * string) list;
  }

  val header : string -> t -> string option
  val parameter : string -> t -> string option
  val read : Lwt_io.input_channel -> t option Lwt.t
end = struct
  type verb = Get | Post of string | Patch of string | Delete

  type t = {
    verb : verb;
    path : string;
    query : (string * string) list;
    headers : (string * string) list;
  }

  let header name request = List.assoc_opt name request.headers
  let parameter name request = List.assoc_opt name request.query

  let read input =
    let split on text =
      Option.map
        (fun at -> (String.sub text 0 at, String.sub text (at + 1) (String.length text - at - 1)))
        (String.index_opt text on)
    in
    let rec headers acc count =
      if count > 64 then Lwt.return_none
      else
        Lwt.bind (Lwt_io.read_line_opt input) (fun line ->
            match Option.map String.trim line with
            | None -> Lwt.return_none
            | Some "" -> Lwt.return_some (List.rev acc)
            | Some line ->
                headers
                  (Option.fold ~none:acc
                     ~some:(fun (name, value) ->
                       (String.lowercase_ascii name, String.trim value) :: acc)
                     (split ':' line))
                  (count + 1))
    in
    Lwt.bind (Lwt_io.read_line_opt input) (fun line ->
        match Option.map (fun line -> String.split_on_char ' ' (String.trim line)) line with
        | Some [ ("GET" | "POST" | "PATCH" | "DELETE") as method_; target; _ ] ->
            Lwt.bind (headers [] 0) (function
              | None -> Lwt.return_none
              | Some headers -> (
                  let path, query =
                    Option.fold ~none:(target, "")
                      ~some:(fun pair -> pair)
                      (split '?' target)
                  in
                  let request verb =
                    Some
                      {
                        verb;
                        path;
                        query =
                          String.split_on_char '&' query |> List.filter_map (split '=');
                        headers;
                      }
                  in
                  match (method_, Option.bind (List.find_map (function "content-length", length -> Some length | _ -> None) headers) int_of_string_opt) with
                  | ("POST" | "PATCH"), Some length when length >= 0 && length <= 16 * 1024 * 1024 ->
                      let body = Bytes.create length in
                      Lwt.map
                        (fun () -> request (if method_ = "POST" then Post (Bytes.to_string body) else Patch (Bytes.to_string body)))
                        (Lwt_io.read_into_exactly input body 0 length)
                  | ("POST" | "PATCH"), _ -> Lwt.return_none
                  | "DELETE", _ -> Lwt.return (request Delete)
                  | _ -> Lwt.return (request Get)))
        | Some _ | None -> Lwt.return_none)
end

(** Who is behind a request: the owner by the launch token, a person of the roster by an invite or an SSO session (with
    how they show in the session), or a paired device by its cookie. *)
(** Where a connection's commands come from: the shell's own socket, or an MCP client's session. *)
type channel = Shell_socket | Mcp_session

type principal = Launch | Member of { member : Team.Member.t; person : Collab.Person.t; entry : Team.Door.entry } | Phone of Devices.Device.t

(** What one person's connection runs, as that person: their page's socket, or an MCP call of their agent. *)
type acts = {
  say : Protocol.reply -> unit Lwt.t;  (** A reply to them, narrowed to the chat a guest is held to. *)
  problem : Protocol.problem -> unit Lwt.t;
  chat : Team.Room.t option;  (** The one chat a guest is held to. *)
  called : (string, Team.Asks.call) Hashtbl.t;  (** The reads of the held chat each tool call is, by its call id. *)
  member : Team.Member.t;
  speaker : Protocol.steerer;
  runs : Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t;
      (** A command as this person, with their own rights and room limits: what their widgets' calls and their agents' MCP calls run. *)
  dispatched : Protocol.command -> unit Lwt.t;  (** A command of their page, its replies said to them. *)
  relay : unit -> Relay.t;
  relaying : Relay.t option ref;
  following : unit Lwt.t ref;
}

(** A WebSocket upgrade that passed the origin and credential checks. *)
module Upgrade : sig
  type t = private { key : string; accept : string; principal : principal }

  (** Why a socket is not opened; [Lapsed] carries the accept key, to tell a lapsed invite so. *)
  type refusal = Not_websocket | Wrong_origin | Wrong_token | Lapsed of string

  val admit :
    origin:(string -> string option) ->
    principal:(Request.t -> principal option) ->
    lapsed:(Request.t -> Team.Invite.t option) ->
    Request.t ->
    (t, [> `Upgrade of refusal ]) result
end = struct
  type t = { key : string; accept : string; principal : principal }
  type refusal = Not_websocket | Wrong_origin | Wrong_token | Lapsed of string

  let admit ~origin ~principal ~lapsed (request : Request.t) =
    let header name = List.assoc_opt name request.headers in
    let accepted key = Digestif.SHA1.(to_raw_string (digest_string (key ^ "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))) |> Base64.encode_exn in
    match (header "sec-websocket-key", Option.bind (header "origin") origin, principal request) with
    | Some key, Some _, Some principal -> Ok { key; accept = accepted key; principal }
    | Some _, None, _ -> Error (`Upgrade Wrong_origin)
    | Some key, Some _, None -> Error (`Upgrade (Option.fold (lapsed request) ~none:Wrong_token ~some:(fun _ -> Lapsed (accepted key))))
    | None, _, _ -> Error (`Upgrade Not_websocket)
end

(** WebSocket frames: server frames out, client frames in. *)
module Frame : sig
  type incoming = Text of string | Close | Ignored

  val read : Lwt_io.input_channel -> incoming Lwt.t
  val text : string -> string
  val close : string
end = struct
  type incoming = Text of string | Close | Ignored

  let read input =
    let bytes length =
      let buffer = Bytes.create length in
      Lwt.map (fun () -> buffer) (Lwt_io.read_into_exactly input buffer 0 length)
    in
    let frame () =
      Lwt.bind (bytes 2) (fun head ->
          let final = match Char.code (Bytes.get head 0) land 0x80 with 0 -> `More | _ -> `Final in
          let opcode = Char.code (Bytes.get head 0) land 0x0f in
          let length =
            match Char.code (Bytes.get head 1) land 0x7f with
            | 126 -> Lwt.map (fun b -> Bytes.get_uint16_be b 0) (bytes 2)
            | 127 -> Lwt.map (fun b -> Int64.to_int (Bytes.get_int64_be b 0)) (bytes 8)
            | short -> Lwt.return short
          in
          Lwt.bind length (fun length ->
              if length < 0 || length > 32 * 1024 * 1024 then Lwt.fail_with "oversized frame"
              else
                Lwt.bind (bytes 4) (fun mask ->
                    Lwt.map
                      (fun payload ->
                        Bytes.iteri (fun at c -> Bytes.set payload at (Char.chr (Char.code c lxor Char.code (Bytes.get mask (at land 3))))) payload;
                        (final, opcode, Bytes.to_string payload))
                      (bytes length))))
    in
    let rec rest parts size =
      Lwt.bind (frame ()) (fun (final, opcode, payload) ->
          match (opcode, final) with
          | 0x0, _ when size + String.length payload > 32 * 1024 * 1024 -> Lwt.fail_with "oversized message"
          | 0x0, `Final -> Lwt.return (Text (String.concat "" (List.rev (payload :: parts))))
          | 0x0, `More -> rest (payload :: parts) (size + String.length payload)
          | 0x8, _ -> Lwt.return Close
          | _, _ -> rest parts size)
    in
    Lwt.bind (frame ()) (fun (final, opcode, payload) ->
        match (opcode, final) with
        | 0x1, `Final -> Lwt.return (Text payload)
        | 0x1, `More -> rest [ payload ] (String.length payload)
        | 0x8, _ -> Lwt.return Close
        | _, _ -> Lwt.return Ignored)

  let text payload =
    let length = String.length payload in
    let header =
      if length < 126 then Printf.sprintf "\x81%c" (Char.chr length)
      else if length < 65536 then
        Printf.sprintf "\x81\x7e%c%c" (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
      else
        let size = Bytes.create 8 in
        Bytes.set_int64_be size 0 (Int64.of_int length);
        "\x81\x7f" ^ Bytes.to_string size
    in
    header ^ payload

  let close = "\x88\x00"
end

(** Which socket a request came in on: the loopback one, or the owner's opted-in LAN address that admits only devices. *)
type side =
  | Loopback
  | Network
  | Relayed of Devices.Device.t  (** A paired phone through the cloud, proved by its stream (core/cloud/phone.ml). *)
  | Invited of string  (** A guest through the cloud, whose stream proved this invite's secret. *)

type wifi = { switch : Devices.Wifi.t; moved : unit -> unit }

(** This core's Wi-Fi door: shut, held at an origin with the promise that cuts its connections, or wanted at an origin another process holds. *)
type door = Shut | Held of { origin : string; socket : Lwt_unix.file_descr; cut : unit Lwt.t * unit Lwt.u } | Waiting of string

let start ?callback ~root ~kept ~log ?collab ?pty ?linked ?pairing ?wifi ?notifier ?cloud ?shots ?attachments ?clips ?models ?seat ?needed commands =
  let token = Option.fold seat ~none:(Token.fresh ()) ~some:Token.seated in
  let connected = ref 0 in
  Option.iter (fun relay -> Collab.Relay.own relay (Token.to_string token)) collab;
  let listen address port =
    let socket = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
    Lwt_unix.set_close_on_exec socket;
    Lwt_unix.setsockopt socket Unix.SO_REUSEADDR true;
    Lwt.catch
      (fun () ->
        Lwt.map
          (fun () ->
            Lwt_unix.listen socket 16;
            ( socket,
              match Lwt_unix.getsockname socket with
              | Unix.ADDR_INET (_, port) -> port
              | Unix.ADDR_UNIX _ -> 0 ))
          (Lwt_unix.bind socket (Unix.ADDR_INET (address, port))))
      (fun failure -> Lwt.bind (Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit)) (fun () -> Lwt.reraise failure))
  in
  let anywhere () = listen Unix.inet_addr_loopback 0 in
  Lwt.bind
    (Option.fold seat ~none:(anywhere ())
       ~some:(fun (seat : Resting.Seat.t) -> Lwt.catch (fun () -> listen Unix.inet_addr_loopback seat.port) (fun _ -> anywhere ())))
    (fun (socket, port) ->
      let origin = Printf.sprintf "http://127.0.0.1:%d" port in
      let assets = Assets.create ~root ~kept in
      let respond output status headers body =
        Lwt_io.write output
          (Printf.sprintf "HTTP/1.1 %s\r\n%sContent-Length: %d\r\nConnection: close\r\n\r\n%s" (Status.line status)
             (String.concat "" (List.map (fun (k, v) -> k ^ ": " ^ v ^ "\r\n") headers))
             (String.length body) body)
      in
      let answer output status ?(headers = []) json =
        Lwt.bind
          (respond output status
             (("Content-Type", "application/json") :: ("Cache-Control", "no-store") :: headers)
             (Yojson.Safe.to_string json))
          (fun () -> Lwt_io.flush output)
      in
      let cookie (request : Request.t) =
        Option.bind (Request.header "cookie" request) (fun header ->
            List.find_map
              (fun part ->
                Option.bind (String.index_opt part '=') (fun at ->
                    if String.trim (String.sub part 0 at) = "teaide_device" then
                      Some (String.trim (String.sub part (at + 1) (String.length part - at - 1)))
                    else None))
              (String.split_on_char ';' header))
      in
      let standing side request =
        match side with
        | Relayed device -> Some (Devices.Registry.Paired device)
        | Invited _ -> None
        | Loopback | Network ->
        Option.bind pairing (fun pairing -> Option.bind (cookie request) (Devices.Pairing.holder pairing))
      in
      let phone side request =
        Option.bind (standing side request) (function Devices.Registry.Paired device -> Some device | Devices.Registry.Revoked _ -> None)
      in
      let entered side candidate =
        Option.fold (Token.matches token candidate)
          ~some:(fun _ -> Some Launch)
          ~none:
            (Option.map
               (fun ((member : Team.Member.t), entry) ->
                 let name =
                   Result.value (Collab.Person.Name.of_string member.profile.name)
                     ~default:(Result.get_ok (Collab.Person.Name.of_string (Team.Handle.to_string member.profile.handle)))
                 in
                 Member
                   {
                     member;
                     entry;
                     person =
                       Option.fold collab
                         ~none:(Collab.Person.make ~id:(Protocol.Person_id (Team.Handle.to_string member.profile.handle)) ~name ~colour:Collab.Colour.Gray ~role:Protocol.Guest)
                         ~some:(fun relay -> Collab.Relay.welcome relay name);
                   })
               (Team.Door.enter commands.team.door ~way:(match side with Invited _ -> Through_cloud | Loopback | Network | Relayed _ -> Straight) candidate))
      in
      let app_origin = Option.value (Sys.getenv_opt "TEAIDE_APP_ORIGIN") ~default:Release.app_origin in
      let principal side (request : Request.t) =
        let tokened =
          match side with
          | Relayed _ -> None
          | Loopback -> Option.bind (Request.parameter "token" request) (entered side)
          | Invited invite ->
              Option.bind (Option.bind (Request.parameter "token" request) (entered side)) (function
                | Member { entry = Team.Door.By_invite admitted; _ } as guest when String.equal admitted.id invite -> Some guest
                | Member { entry = Team.Door.By_invite _ | Team.Door.Launch | Team.Door.By_sso _; _ } | Launch | Phone _ -> None)
          | Network ->
              Option.bind (Option.bind (Request.parameter "token" request) (entered side)) (function
                | Member { entry = Team.Door.By_invite _; _ } as guest -> Some guest
                | Member { entry = Team.Door.Launch | Team.Door.By_sso _; _ } | Launch | Phone _ -> None)
        in
        Option.fold tokened ~some:Option.some ~none:(Option.map (fun device -> Phone device) (phone side request))
      in
      let gate = ref Shut in
      let settle = ref (fun () -> Lwt.return_unit) in
      let lan_origin () = match !gate with Held { origin; _ } | Waiting origin -> Some origin | Shut -> None in
      let origins side sent =
        match side with
        | Network -> Option.bind (lan_origin ()) (fun lan_origin -> if sent = lan_origin then Some sent else None)
        | Relayed _ | Invited _ -> if sent = app_origin then Some sent else None
        | Loopback ->
            Option.fold collab
              ~none:(if sent = origin then Some sent else None)
              ~some:(fun relay -> Collab.Relay.origin relay ~local:origin sent)
      in
      let owner = Option.fold collab ~none:(Protocol.Person_id "owner") ~some:(fun relay -> (Collab.Relay.owner relay).id) in
      let fresh =
        let sockets = ref 0 in
        fun () ->
          incr sockets;
          !sockets
      in
      let reach () =
        match (Option.bind collab Collab.Relay.remote, lan_origin ()) with
        | Some remote, _ -> (Protocol.Remote, Collab.Origin.to_string remote)
        | None, Some lan_origin -> (Protocol.Lan, lan_origin)
        | None, None -> (Protocol.Local, origin)
      in
      let guarded principal serving =
        match (principal, pairing) with
        | Phone device, Some pairing -> Lwt.pick [ serving; Lwt.protected (Devices.Pairing.revoked pairing device.id) ]
        | Member { member; entry; _ }, _ -> Lwt.pick [ serving; Team.Door.ended commands.team.door member.profile.handle entry ]
        | (Launch | Phone _), _ -> serving
      in
      let who = function Launch | Phone _ -> Team.Door.owner commands.team.door | Member { member; _ } -> member in
      let held = function
        | Member { entry = By_invite { scope = Chat room; _ }; _ } -> Some room
        | Member { entry = By_invite { scope = Project; _ } | Launch | By_sso _; _ } | Launch | Phone _ -> None
      in
      let sees : _ -> Team.Veil.reader = function Launch | Phone _ -> Owner | Member _ -> Guest in
      let owners owned = Team.Sight.owners (Log.since log 0) owned in
      let guest = Team.Sight.Guest (fun widget -> match commands.reaches widget with Withheld -> Owners | Sent -> Anyones) in
      let latest = Hashtbl.create 4 in
      let now room =
        let last = Log.last log in
        match Hashtbl.find_opt latest (Team.Room.to_key room) with
        | Some (seen, chat) when seen = last -> chat
        | Some _ | None ->
            let chat = Team.Sight.seen room (Log.since log 0) in
            Hashtbl.replace latest (Team.Room.to_key room) (last, chat);
            chat
      in
      let reachable principal id = Option.fold (held principal) ~none:(Some id) ~some:(fun room -> Team.Sight.holds (now room) id) in
      let permit member right =
        Result.map_error
          (fun (`Permit (Team.Permit.Lacks { role; right; _ })) -> Protocol.Not_permitted { right = Team.Right.to_string right; role = Team.Role.to_protocol role })
          (Team.Permit.grant member right)
      in
      let may member command = permit member (Team.Right.needed command) in
      let admission principal =
        let admitted = who principal in
        Protocol.Member_admitted
          {
            person = Team.Handle.to_string admitted.profile.handle;
            name = admitted.profile.name;
            role = Team.Role.to_protocol admitted.role;
            seat = Team.Seat.to_protocol admitted.seat;
            rights = List.map Team.Right.to_string (Team.Right.held admitted.role);
            github = admitted.profile.github;
            invitation =
              (match principal with
              | Member { entry = By_invite invite; _ } ->
                  let home = Option.value ~default:"" (Sys.getenv_opt "HOME") in
                  Some
                    {
                      Protocol.host = commands.host ();
                      project = Filename.basename commands.folder;
                      folder =
                        (match home <> "" && String.starts_with ~prefix:(home ^ "/") commands.folder with
                        | true -> "~" ^ String.sub commands.folder (String.length home) (String.length commands.folder - String.length home)
                        | false -> commands.folder);
                      expires = int_of_float invite.expires;
                      scope = Team.Invite.Scope.to_protocol invite.scope;
                      chat =
                        (match invite.scope with
                        | Project -> None
                        | Chat room ->
                            let held = Team.Sight.seen room (Log.since log 0) in
                            Option.map (fun title -> { Protocol.title; branch = Team.Sight.branch held }) (Team.Sight.title held));
                    }
              | Member { entry = Launch | By_sso _; _ } | Launch | Phone _ -> None);
          }
      in
      let door principal : Collab.Relay.door =
        let member = who principal in
        {
          admitted = admission principal;
          drawn = Team.Veil.drawn commands.team.veil (sees principal);
          hides =
            (fun doc ->
              match doc with
              | Collab.Doc.Session -> Ok doc
              | File { path; _ } -> Result.map (fun _ -> doc) (Team.Veil.opens commands.team.veil (sees principal) (Workspace.Path.relative path)));
          may = (fun command -> Result.map ignore (Team.Admission.command member (Option.map now (held principal)) (sees principal) ~owners command));
          reach =
            Option.fold (held principal) ~none:Collab.Relay.Whole ~some:(fun room ->
                Collab.Relay.Held
                  {
                    sight =
                      (fun () ->
                        let reader = ref (Team.Sight.Held (Team.Sight.hold room)) in
                        fun event ->
                          let next, shown = Team.Sight.shown !reader event in
                          reader := next;
                          shown);
                    replies = Team.Asks.reply (now room) ~called:(fun _ -> None);
                    opens =
                      (fun doc ->
                        match doc with
                        | Collab.Doc.Session -> Ok Collab.Room.Writes
                        | File _ -> Result.map (fun _ -> Collab.Room.Reads) (Team.Asks.room_file (now room) (Collab.Doc.to_string doc)));
                    lens =
                      (fun state ->
                        let location = Result.to_option (Derived.read Wire.Read.location_of_json state) in
                        let item = Option.bind (Option.bind location (fun location -> location.here)) (fun here -> here.item) in
                        Option.bind item (fun item -> Option.map (fun _ -> state) (Team.Room.names room item)));
                  });
          invite =
            (fun ~name ~role ~hours ~scope ~audience ->
              Result.bind
                (permit member Team.Right.Invite)
                (fun permit ->
                  Result.bind
                    (match (audience, Option.bind cloud (fun cloud -> cloud.colleagues ())) with
                    | Some Protocol.Audience_anyone, _ | None, None -> Ok Team.Invite.Anyone
                    | (Some Protocol.Audience_company | None), Some { name; domain; _ } -> Ok (Company { name; domain })
                    | Some Audience_company, None -> Error Protocol.Invite_no_company)
                  @@ fun audience ->
                  Result.bind
                    (match (Option.bind cloud (fun cloud -> cloud.here ~by:(String.capitalize_ascii member.profile.name)), audience, reach ()) with
                    | Some mac, Anyone, _ -> Ok (fun code -> Printf.sprintf "%s/#invite=%s&%s" app_origin code mac)
                    | Some mac, Company { name; domain }, _ ->
                        Ok
                          (fun code ->
                            Printf.sprintf "%s/#invite=%s&%s&opens=%s&company=%s&domain=%s" app_origin code mac
                              (match scope with Some (Protocol.Scope_chat _) -> "chat" | Some Scope_project | None -> "project")
                              (Cloud_wire.Decode.base64url (Cloud_wire.Name.to_string name))
                              (Cloud_wire.Domain.to_string domain))
                    | None, Anyone, ((Protocol.Remote | Protocol.Lan), shared) -> Ok (fun code -> Printf.sprintf "%s/?token=%s" shared code)
                    | None, Anyone, (Protocol.Local, _) | None, Company _, _ -> Error Protocol.Invite_unreachable)
                  @@ fun linked ->
                  Result.bind
                    (Result.map_error
                       (fun (`Room (Team.Room.Unknown_chat chat)) -> Protocol.Invite_chat_unknown { chat })
                       (Option.fold ~none:(Ok Team.Invite.Scope.Project) ~some:Team.Invite.Scope.of_protocol scope))
                  @@ fun scope ->
                  match
                    Team.Door.invite commands.team.door permit ~name:(Collab.Person.Name.to_string name)
                      ~role:(Option.fold ~none:Team.Role.Member ~some:Team.Role.of_protocol role)
                      ~hours:(Option.value ~default:72 hours)
                      ~scope ~audience
                  with
                  | Ok (invite, code) ->
                      Option.iter (fun cloud -> cloud.doors_changed ()) cloud;
                      let person = Option.fold collab ~none:(Protocol.Person_id (Team.Handle.to_string invite.handle)) ~some:(fun relay -> (Collab.Relay.welcome relay name).id) in
                      Ok
                        (Protocol.Invite_minted
                           {
                             person;
                             name = invite.name;
                             link = linked (Team.Invite.Code.to_string code);
                             invite = invite.id;
                             role = Team.Role.to_protocol invite.role;
                             expires = int_of_float invite.expires;
                             scope = Some (Team.Invite.Scope.to_protocol invite.scope);
                             company = (match invite.audience with Anyone -> None | Company { name; _ } -> Some (Cloud_wire.Name.to_string name));
                           })
                  | Error (`Door (Team.Door.Unwritable { path; report })) -> Error (Protocol.Roster_unwritten { path; report })
                  | Error (`Door (Team.Door.Unknown_invite invite)) -> Error (Protocol.Invite_unknown { invite })
                  | Error (`Door (Team.Door.Departed handle)) -> Error (Protocol.Invite_unknown { invite = Team.Handle.to_string handle })
                  | Error (`Door (Team.Door.Not_permitted right)) -> Error (Protocol.Not_permitted { right = Team.Right.to_string right; role = Team.Role.to_protocol member.role })
                  | Error (`Door Team.Door.Outside_not_allowed) -> Error Protocol.Invite_company_only
                  | Error (`Door (Team.Door.Above_inviter { role; inviter })) ->
                      Error (Protocol.Invite_role_above { role = Team.Role.to_protocol role; inviter = Team.Role.to_protocol inviter })));
          revoke =
            (fun invite ->
              Result.bind
                (permit member Team.Right.Invite)
                (fun permit ->
                  Result.map_error
                    (function
                      | `Door (Team.Door.Unwritable { path; report }) -> Protocol.Roster_unwritten { path; report }
                      | `Door (Team.Door.Unknown_invite _ | Departed _ | Not_permitted _ | Outside_not_allowed | Above_inviter _) -> Protocol.Invite_unknown { invite })
                    (Team.Door.revoke commands.team.door permit invite)));
        }
      in
      let serve_file output (request : Request.t) =
        match List.assoc_opt request.path commands.pages with
        | Some text -> respond output Status.Success [ ("Content-Type", "text/plain; charset=utf-8"); ("Cache-Control", "no-store"); ("X-Content-Type-Options", "nosniff") ] text
        | None -> (
            match
              Assets.answer assets ~path:request.path ~accept_encoding:(Request.header "accept-encoding" request)
                ~if_none_match:(Request.header "if-none-match" request)
            with
            | Assets.Found { headers; body } -> respond output Status.Success headers body
            | Assets.Unchanged headers ->
                Lwt_io.write output
                  (Printf.sprintf "HTTP/1.1 %s\r\n%sConnection: close\r\n\r\n" (Status.line Not_modified)
                     (String.concat "" (List.map (fun (k, v) -> k ^ ": " ^ v ^ "\r\n") headers)))
            | Assets.Missing -> respond output Status.Not_found [] "")
      in
      let devices side output (request : Request.t) =
        Option.fold
          ~none:(fun () -> Lwt.bind (serve_file output request) (fun () -> Lwt_io.flush output))
          ~some:(fun pairing () ->
            let sent = Option.bind (Request.header "origin" request) (origins side) in
            match (request.verb, request.path, sent) with
            | Request.Get, "/device", _ -> (
                match standing side request with
                | Some (Devices.Registry.Paired device) ->
                    let reached, _ = reach () in
                    let (Protocol.Device_id id) = device.id in
                    answer output Status.Success
                      (Wire.device_to_json
                         { device = id; name = Collab.Person.Name.to_string device.name;
                           push = Option.map (fun _ -> "/push-key") notifier; reach = Protocol.reach_name reached }
                       :> Yojson.Safe.t)
                | Some (Devices.Registry.Revoked device) -> answer output Status.Unauthorized (Wire.refusal (Credential_revoked { device }))
                | None -> answer output Status.Unauthorized (Wire.refusal Device_unpaired))
            | Request.Get, "/push-key", _ -> (
                match (standing side request, notifier) with
                | Some (Devices.Registry.Paired _), Some notifier ->
                    Lwt.bind (notifier.key ()) (function
                      | Ok { key; note } ->
                          answer output Status.Success (Wire.push_to_json { key; note } :> Yojson.Safe.t)
                      | Error reason -> answer output Status.Unavailable (Wire.failure_to_json { reason } :> Yojson.Safe.t))
                | Some (Devices.Registry.Paired _), None ->
                    answer output Status.Unavailable (Wire.failure_to_json { reason = "Push notifications are off in the core on your computer." } :> Yojson.Safe.t)
                | Some (Devices.Registry.Revoked device), _ -> answer output Status.Unauthorized (Wire.refusal (Credential_revoked { device }))
                | None, _ -> answer output Status.Unauthorized (Wire.refusal Device_unpaired))
            | Request.Post body, "/pair", Some sent -> (
                let given = Option.value ~default:{ Wire.Read.code = None; name = None } (Result.to_option (Derived.parsed Wire.Read.pairing_of_json body)) in
                let code = Option.value ~default:"" given.code and name = Option.value ~default:"" given.name in
                match Devices.Pairing.redeem pairing ~master:(Token.to_string token) ~code ~name with
                | Ok (device, credential) ->
                    let (Protocol.Device_id id) = device.id in
                    answer output Status.Success
                      ~headers:
                        [
                          ( "Set-Cookie",
                            "teaide_device=" ^ Devices.Credential.to_string credential ^ "; Path=/; Max-Age=31536000; HttpOnly; SameSite=Strict"
                            ^ if String.starts_with ~prefix:"https://" sent then "; Secure" else "" );
                        ]
                      (Wire.paired_to_json { device = id; name = Collab.Person.Name.to_string device.name } :> Yojson.Safe.t)
                | Error (`Registry Devices.Registry.Code_unknown) -> answer output Status.Bad_request (Wire.refusal Pairing_code_unknown)
                | Error (`Registry Devices.Registry.Code_used) -> answer output Status.Bad_request (Wire.refusal Pairing_code_used)
                | Error (`Registry Devices.Registry.Code_expired) -> answer output Status.Bad_request (Wire.refusal Pairing_code_expired)
                | Error (`Registry Devices.Registry.Locked) -> answer output Status.Too_many_requests (Wire.refusal Pairing_locked)
                | Error (`Registry (Devices.Registry.Device_unknown device)) -> answer output Status.Bad_request (Wire.refusal (Device_unknown { device }))
                | Error (`Name Collab.Person.Name.Empty) -> answer output Status.Bad_request (Wire.refusal Name_empty)
                | Error (`Name Collab.Person.Name.Too_long) -> answer output Status.Bad_request (Wire.refusal (Name_too_long { name }))
                | Error (`Name Collab.Person.Name.Not_text) -> answer output Status.Bad_request (Wire.refusal (Name_not_text { name }))
                | Error (`Pairing (Devices.Pairing.Unwritable report)) -> answer output Status.Internal_error (Wire.refusal (Pairing_unsaved { report })))
            | Request.Post _, "/unpair", Some _ -> (
                match phone side request with
                | Some device ->
                    ignore (Devices.Pairing.revoke pairing ~by:Protocol.By_device device.id);
                    answer output Status.Success
                      ~headers:[ ("Set-Cookie", "teaide_device=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict") ]
                      (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t)
                | None -> answer output Status.Unauthorized (Wire.refusal Device_unpaired))
            | Request.Post _, ("/pair" | "/unpair"), None -> Lwt.bind (respond output Status.Forbidden [] "") (fun () -> Lwt_io.flush output)
            | _ -> Lwt.bind (serve_file output request) (fun () -> Lwt_io.flush output))
          (match side with Invited _ -> None | Loopback | Network | Relayed _ -> pairing)
          ()
      in
      let acting channel principal inbound =
        let chat = held principal in
        let called = Hashtbl.create 8 in
        let say reply =
          Option.fold
            (Option.fold chat ~none:(Some reply) ~some:(fun room -> Team.Asks.reply (now room) ~called:(Hashtbl.find_opt called) reply))
            ~none:Lwt.return_unit
            ~some:(fun reply -> inbound (Protocol.Replied reply))
        in
        let problem problem = say (Problem { problem }) in
        let socket = fresh () in
        let member = who principal in
        let speaker =
          {
            Protocol.person = Team.Handle.to_string member.profile.handle;
            name =
              (match principal with
              | Member { person; _ } -> Collab.Person.Name.to_string person.name
              | Launch | Phone _ -> String.capitalize_ascii member.profile.name);
          }
        in
        let following = ref Lwt.return_unit in
        let viewing ~device ~form : Layout.Store.viewer =
          match principal with
          | Launch -> { person = owner; device; form }
          | Member { person; _ } -> { person = person.id; device; form }
          | Phone phone ->
              let (Protocol.Device_id id) = phone.id in
              { person = owner; device = id; form }
        in
        let relaying = ref None in
        let paired pairing replaces =
          match principal with
          | Launch ->
              let reached, base = reach () in
              Result.map_error
                (fun (`Pairing (Devices.Pairing.Unwritable report)) -> Protocol.Pairing_unsaved { report })
                (Result.map
                   (fun (minted : Devices.Pairing.minted) ->
                     Protocol.Pairing_minted { pairing = minted.pairing; code = minted.code; link = minted.link; qr = minted.qr; lifetime = minted.lifetime; reach = reached })
                   (Devices.Pairing.offer pairing ~base ~replaces))
          | Member _ | Phone _ -> Error Protocol.Owner_only
        in
        let unpaired pairing device =
          let revoked by =
            Result.map ignore
              (Result.map_error
                 (function `Registry _ -> Protocol.Device_unknown { device } | `Pairing (Devices.Pairing.Unwritable report) -> Protocol.Pairing_unsaved { report })
                 (Devices.Pairing.revoke pairing ~by device))
          in
          match principal with
          | Launch -> revoked By_owner
          | Phone own when own.id = device -> revoked By_device
          | Member _ | Phone _ -> Error Protocol.Owner_only
        in
        let soon answer =
          let patience = Duration.of_seconds 10. in
          Duration.timeout patience ~late:(Error (Protocol.Cloud_unreachable { report = "no answer in " ^ Duration.said patience })) answer
        in
        let rec runs asked =
          match Team.Admission.command member (Option.map now chat) (sees principal) ~owners asked with
          | Error refused -> Lwt.return_error refused
          | Ok (_, command) -> (
          match (command, principal, cloud) with
          | Protocol.Wifi_set _, (Member _ | Phone _), _ -> Lwt.return_error Protocol.Owner_only
          | Protocol.Wifi_set { switch }, Launch, _ ->
              Option.fold wifi
                ~none:(Lwt.return_error (Protocol.Wifi_unavailable { report = "This core has no Wi-Fi switch." }))
                ~some:(fun wifi ->
                  match Devices.Wifi.set wifi.switch switch with
                  | Error (`Wifi (Devices.Wifi.Unsaved { path; report })) -> Lwt.return_error (Protocol.Wifi_unsaved { path; report })
                  | Error (`Wifi (Devices.Wifi.No_address report)) -> Lwt.return_error (Protocol.Wifi_unavailable { report })
                  | Ok standing ->
                      prerr_endline
                        (match standing with
                        | Opened { lan; port } -> "teaide: phones on this Wi-Fi may open " ^ Devices.Wifi.origin ~lan ~port ^ " (plain HTTP), until the owner turns it off"
                        | Closed _ | Unavailable _ -> "teaide: phones on this Wi-Fi no longer reach this computer");
                      Lwt.map (fun () -> Ok []) (!settle ()))
          | Protocol.Presence_read, _, _ ->
              let people, typists = Option.fold collab ~none:([], []) ~some:Collab.Relay.here in
              let listed =
                List.fold_left
                  (fun (kept : Protocol.presence_person list) (presence : Collab.Room.presence) ->
                    let (Protocol.Person_id id) = presence.person.id in
                    let here =
                      Option.value ~default:{ Wire.Read.screen = None; item = None } (Result.to_option (Derived.read Wire.Read.presence_of_json presence.here))
                    in
                    let shown : Protocol.presence_person =
                      {
                        person = id;
                        name = Collab.Person.Name.to_string presence.person.name;
                        screen = here.screen;
                        item = here.item;
                        typing = List.find_map (fun ((typist : Collab.Person.t), item) -> if typist.id = presence.person.id then Some item else None) typists;
                      }
                    in
                    match List.find_opt (fun (known : Protocol.presence_person) -> known.person = id) kept with
                    | Some { item = Some _; _ } -> kept
                    | Some _ -> List.map (fun (known : Protocol.presence_person) -> if known.person = id then shown else known) kept
                    | None -> kept @ [ shown ])
                  [] people
              in
              Lwt.return_ok
                (Option.to_list
                   (Option.fold chat ~none:(Some (Protocol.Presence_listed { people = listed })) ~some:(fun room ->
                        Team.Asks.reply (now room) ~called:(fun _ -> None) (Protocol.Presence_listed { people = listed }))))
          | Protocol.Presence_typing { state }, _, _ ->
              Option.iter
                (fun relay ->
                  Collab.Relay.typed relay
                    (match principal with Member { person; _ } -> person | Launch | Phone _ -> Collab.Relay.owner relay)
                    (match state with Typing_in { item } -> Some item | Typing_stopped -> None))
                collab;
              Lwt.return_ok []
          | (Protocol.Cloud_sign_in _ | Cloud_sign_in_stop | Cloud_sign_in_reopen | Cloud_sign_out | Cloud_revoke _ | Cloud_company _), (Member _ | Phone _), _ -> Lwt.return_error Protocol.Owner_only
          | (Protocol.Cloud_sign_in _ | Cloud_sign_in_stop | Cloud_sign_in_reopen | Cloud_sign_out | Cloud_revoke _ | Cloud_company _), Launch, None -> Lwt.return_error Protocol.Cloud_unconfigured
          | Protocol.Cloud_sign_in { way }, Launch, Some cloud -> soon (Lwt.map (Result.map (fun reply -> [ reply ])) (cloud.sign_in way))
          | Protocol.Cloud_sign_in_stop, Launch, Some cloud -> Lwt.return (Result.map (fun () -> []) (cloud.stop ()))
          | Protocol.Cloud_sign_in_reopen, Launch, Some cloud -> soon (Lwt.map (Result.map (fun () -> [])) (cloud.reopen ()))
          | Protocol.Cloud_sign_out, Launch, Some cloud -> soon (Lwt.map (Result.map (fun () -> [])) (cloud.sign_out ()))
          | Protocol.Cloud_revoke { device }, Launch, Some cloud -> soon (Lwt.map (Result.map (fun () -> [])) (cloud.revoke device))
          | Protocol.Cloud_company { act }, Launch, Some cloud -> soon (Lwt.map (Result.map (fun () -> [])) (cloud.company act))
          | Protocol.Push_test { device }, _, _ -> (
              match (principal, notifier) with
              | _, None -> Lwt.return_error (Protocol.Push_failed { device; report = "Push notifications are off in the core on your computer." })
              | Launch, Some notifier -> soon (Lwt.map (Result.map (fun () -> [ Protocol.Info { info = Push_sent { device } } ])) (notifier.test ~device))
              | Phone own, Some notifier when own.id = device -> soon (Lwt.map (Result.map (fun () -> [ Protocol.Info { info = Push_sent { device } } ])) (notifier.test ~device))
              | (Member _ | Phone _), Some _ -> Lwt.return_error Protocol.Owner_only)
          | _ -> (
              match (command, principal, pairing) with
              | Protocol.Person_invite { name; role; hours; scope; audience }, (Launch | Member _), _ ->
                  Lwt.return
                    (Result.bind
                       (Result.map_error
                          (function
                            | `Name Collab.Person.Name.Empty -> Protocol.Name_empty
                            | `Name Collab.Person.Name.Too_long -> Protocol.Name_too_long { name }
                            | `Name Collab.Person.Name.Not_text -> Protocol.Name_not_text { name })
                          (Collab.Person.Name.of_string name))
                       (fun name -> Result.map (fun minted -> [ minted ]) ((door principal).invite ~name ~role ~hours ~scope ~audience)))
              | Protocol.Invite_revoke { invite }, (Launch | Member _), _ -> Lwt.return (Result.map (fun () -> []) ((door principal).revoke invite))
              | (Protocol.Person_invite _ | Invite_revoke _), Phone _, _ -> Lwt.return_error Protocol.Owner_only
              | Protocol.Device_pair { replaces }, _, Some pairing -> Lwt.return (Result.map (fun minted -> [ minted ]) (paired pairing replaces))
              | Protocol.Device_revoke { device }, _, Some pairing -> Lwt.return (Result.map (fun () -> []) (unpaired pairing device))
              | Protocol.Device_decline { pairing = offer }, Launch, Some pairing ->
                  Lwt.return (Result.map_error (fun (`Pairing (Devices.Pairing.Unwritable report)) -> Protocol.Pairing_unsaved { report }) (Result.map (fun () -> []) (Devices.Pairing.decline pairing offer)))
              | Protocol.Device_asks, (Launch | Phone _), Some pairing ->
                  Lwt.return_ok
                    [
                      Protocol.Pairing_asks
                        { asks = List.map (fun (ask : Devices.Pairing.asked) -> { Protocol.pairing = ask.pairing; name = ask.name; code = ask.code; expires = ask.expires }) (Devices.Pairing.asks pairing) };
                    ]
              | Protocol.Device_asks, Member _, _ | Protocol.Device_asks, _, None -> Lwt.return_ok [ Protocol.Pairing_asks { asks = [] } ]
              | Protocol.Device_decline _, (Member _ | Phone _), Some _ -> Lwt.return_error Protocol.Owner_only
              | (Protocol.Device_pair _ | Device_revoke _ | Device_decline _), _, None ->
                  Lwt.return_error (Protocol.Wrong_channel { kind = Protocol.command_kind command })
              | _ ->
                  let heard = ref [] in
                  Lwt.map
                    (fun () ->
                      let replies =
                        List.filter_map
                          (fun reply -> Option.fold chat ~none:(Some reply) ~some:(fun room -> Team.Asks.reply (now room) ~called:(Hashtbl.find_opt called) reply))
                          (List.rev !heard)
                      in
                      Option.fold ~none:(Ok replies) ~some:Result.error (List.find_map (function Protocol.Problem { problem } -> Some problem | _ -> None) replies))
                    (commands.handle ~by:speaker ~runs command ~reply:(fun reply ->
                         (match reply with
                         | Protocol.Info { info = Goal_started { goal } } | Chat_opened { session = Goal_session { goal } } -> Team.Door.asked commands.team.door member goal
                         | _ -> ());
                         heard := reply :: !heard;
                         Lwt.return_unit))))
        in
        let rec personal command =
          match (command, pairing, notifier) with
          | Protocol.Chat_relay { project; command = inner }, _, _ ->
              Some
                (match (principal, Option.bind (Result.to_option (Protocol.command_parsed inner)) Relay.Command.of_protocol) with
                | (Launch | Phone _), Some relayed -> Relay.send (relay ()) ~project relayed
                | (Launch | Phone _), None -> problem (Relay_refused { project; report = "Only a chat's own commands go to the core of its project." })
                | Member _, _ -> problem Owner_only)
          | Protocol.Conversation_set { setting = Set_deleted; _ }, _, _ -> (match principal with Launch | Phone _ -> None | Member _ -> Some (problem Owner_only))
          | Protocol.Device_pair { replaces }, Some pairing, _ -> Some (Result.fold ~ok:say ~error:problem (paired pairing replaces))
          | Protocol.Device_revoke { device }, Some pairing, _ -> Some (Result.fold ~ok:Lwt.return ~error:problem (unpaired pairing device))
          | (Protocol.Device_asks | Device_decline _), _, _ -> Some (Lwt.bind (runs command) (Result.fold ~ok:(Lwt_list.iter_s say) ~error:problem))
          | Protocol.Push_subscribe { subscription }, _, Some notifier ->
              Some
                (match principal with
                | Phone own -> Result.fold ~ok:Lwt.return ~error:problem (notifier.subscribe ~device:own.id subscription)
                | Launch | Member _ -> problem Device_only)
          | Protocol.Push_unsubscribe { endpoint }, _, Some notifier ->
              Some
                (match principal with
                | Phone own -> Lwt.return (notifier.unsubscribe ~device:own.id ~endpoint)
                | Launch | Member _ -> problem Device_only)
          | Protocol.Push_test { device }, _, Some notifier ->
              Some
                (match principal with
                | Launch ->
                    Lwt.bind (soon (notifier.test ~device)) (Result.fold ~ok:(fun () -> say (Info { info = Push_sent { device } })) ~error:problem)
                | Phone own when own.id = device ->
                    Lwt.bind (soon (notifier.test ~device)) (Result.fold ~ok:(fun () -> say (Info { info = Push_sent { device } })) ~error:problem)
                | Member _ | Phone _ -> problem Owner_only)
          | Protocol.Dictation_prepare, _, _ ->
              Some (match principal with Launch | Phone _ -> say (Dictation_offered { offer = Dictation.offer () }) | Member _ -> problem Owner_only)
          | Protocol.Dictation_audio { take; step }, _, _ ->
              Some
                (match principal with
                | Launch | Phone _ -> (
                    match Option.bind clips (fun (clips : clips) -> clips.capture ~take step) with
                    | Some captured -> Result.fold ~ok:Lwt.return ~error:problem captured
                    | None ->
                        Lwt.async (fun () ->
                            Dictation.listen ~take step ~answer:(Result.fold ~ok:(fun (text, stage) -> say (Dictation_heard { take; text; stage })) ~error:problem));
                        Lwt.return_unit)
                | Member _ -> problem Owner_only)
          | (Protocol.Model_settings _ | Model_configure _ | Chat_model _ | Dictation_configure _), _, _ ->
              Some
                (match principal with
                | Launch | Phone _ ->
                    let answer () = Option.bind models (fun (models : models) -> models.handle command) in
                    (match answer () with
                    | Some reply ->
                        (match (command, models) with
                        | Model_settings _, Some models ->
                            Lwt.async (fun () ->
                                Lwt.bind (models.offered ()) (function
                                  | `Changed -> Option.fold ~none:Lwt.return_unit ~some:say (answer ())
                                  | `Same -> Lwt.return_unit))
                        | _ -> ());
                        say reply
                    | None -> say (Protocol.Model_settings_refused { reason = "Model settings are unavailable." }))
                | Member _ ->
                    (match command with
                    | Model_settings _ -> say (Protocol.Model_settings_refused { reason = "Only the project owner can open model settings." })
                    | _ -> problem Owner_only))
          | Protocol.Trust_review _, _, _ ->
              Some
                (match (principal, commands.standing ()) with
                | Launch, Trusted -> say (Info { info = Folder_trusted })
                | Launch, Untrusted runs -> say (Trust_asked { runs; folder = Some commands.folder })
                | (Phone _ | Member _), _ -> problem Owner_only)
          | Protocol.Trust_grant { runs }, _, _ ->
              Some
                (match (principal, commands.standing ()) with
                | Launch, Trusted -> say (Info { info = Folder_trusted })
                | Launch, Untrusted now when now = runs ->
                    Lwt.bind (commands.trusted ()) (Result.fold ~ok:(fun () -> say (Info { info = Folder_trusted })) ~error:problem)
                | Launch, Untrusted now -> say (Trust_asked { runs = now; folder = Some commands.folder })
                | (Phone _ | Member _), (Trusted | Untrusted _) -> problem Owner_only)
          | Protocol.Run_answer { answer; _ }, _, _ ->
              Some
                (match (principal, answer, commands.standing ()) with
                | Launch, Run_allowed, Untrusted _ -> Lwt.bind (commands.trusted ()) (Result.fold ~ok:(fun () -> commands.handle ~by:speaker ~runs ~reply:say command) ~error:problem)
                | Launch, (Run_allowed | Run_not_now), _ -> commands.handle ~by:speaker ~runs ~reply:say command
                | (Phone _ | Member _), _, _ -> problem Owner_only)
          | Protocol.Layout_attach { device; form }, _, _ ->
              let viewer = viewing ~device ~form in
              Lwt.cancel !following;
              let rec follow since =
                Lwt.bind (Layout.Store.changed commands.layouts ~since) (fun (stamp, commits) ->
                    Lwt.bind
                      (match List.find_opt (fun (person, by) -> person = viewer.person && by <> socket) commits with
                      | Some _ -> say (Layout.Store.arrangement commands.layouts viewer)
                      | None -> Lwt.return_unit)
                      (fun () -> follow stamp))
              in
              following := follow (Layout.Store.stamp commands.layouts);
              Some (say (Layout.Store.arrangement commands.layouts viewer))
          | Protocol.Layout_commit { device; form; layout; changes }, _, _ ->
              Some (Lwt.return (Layout.Store.commit commands.layouts (viewing ~device ~form) ~by:socket ~layout changes))
          | Protocol.Layout_save { pack; name; frame }, _, _ ->
              Some
                (match Layout.Layer.save ~folder:(commands.team.layers member) ~pack ~name frame with
                | Ok path -> say (Layout_saved { pack; name; path })
                | Error (`Layer (Layout.Layer.Unreadable (Layout.Frame.Misshaped { part; found }))) -> problem (Layout_unreadable { report = part ^ ": " ^ found })
                | Error (`Layer (Layout.Layer.Unnamed pack)) -> problem (Layout_unreadable { report = "not a pack: " ^ pack })
                | Error (`Layer (Layout.Layer.Unwritable { path; report })) -> problem (Layout_unsaved { path; report }))
          | (Protocol.Diff_accept _ | Diff_return _ | Layer_accept _ | Layer_decline _ | Access_answer _ | Pull_rule _), _, _ ->
              Some
                (Result.fold
                   ~ok:(fun permit ->
                     Lwt.async (fun () ->
                         Lwt.bind (commands.team.judge permit command) (Result.fold ~ok:(fun info -> say (Info { info })) ~error:problem));
                     Lwt.return_unit)
                   ~error:problem (permit member Team.Right.Rule))
          | Protocol.Github_connect { token }, _, _ ->
              Some
                (Lwt.async (fun () ->
                     Lwt.bind (commands.team.github member ~token) (Result.fold ~ok:(fun login -> say (Info { info = Github_saved { login } })) ~error:problem));
                 Lwt.return_unit)
          | Protocol.Integration_secret { integration; variable; value }, _, _ ->
              Some
                (match principal with
                | Launch ->
                    Lwt.bind (commands.secret ~integration ~variable value)
                      (Result.fold ~ok:(fun () -> say (Info { info = Secret_kept { integration; variable } })) ~error:problem)
                | Member _ | Phone _ -> problem Owner_only)
          | Protocol.Person_active, _, _ -> Some (match principal with Member _ -> Lwt.return_unit | Launch | Phone _ -> commands.handle ~by:speaker ~runs ~reply:say command)
          | Protocol.Integration_use { integration; use }, _, _ ->
              Some
                (match principal with
                | Launch ->
                    Lwt.bind
                      (commands.use ~integration (match use with Demo_side -> `Demo | Live_side -> `Live | Off_side -> `Off))
                      (Result.fold ~ok:(fun () -> say (Info { info = Integration_used { integration; use } })) ~error:problem)
                | Member _ | Phone _ -> problem Owner_only)
          | Protocol.Tool_call ({ integration = "agents" | "room"; arguments; _ } as call), _, _ ->
              Option.map
                (fun (Derived.Keyed.Keyed fields) ->
                  let caller = Derived.Foreign.of_json (Protocol.steerer_to_json speaker) in
                  let arguments = Derived.Keyed.to_json Derived.Foreign.to_json (Derived.Keyed.Keyed (("caller", caller) :: List.remove_assoc "caller" fields)) in
                  commands.handle ~by:speaker ~runs ~reply:say (Tool_call { call with arguments = (arguments :> Yojson.Safe.t) }))
                (Result.to_option (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) arguments))
          | (Protocol.Browser_look _ | Browser_fit _ | Browser_open _ | Browser_go _ | Browser_pick _ | Browser_hover _ | Browser_copy _ | Browser_logs), _, _ ->
              Lwt.async (fun () -> Lwt.catch (fun () -> commands.handle ~by:speaker ~runs ~reply:say command) (fun _ -> Lwt.return_unit));
              Some Lwt.return_unit
          | (Protocol.Input_submit _ | Chat_say _ | Chat_start _ | Chat_new _), _, _ ->
              Some
                (commands.handle ~by:speaker ~runs command ~reply:(fun reply ->
                     (match reply with
                     | Protocol.Info { info = Goal_started { goal } } | Chat_opened { session = Goal_session { goal } } ->
                         Team.Door.asked commands.team.door member goal
                     | _ -> ());
                     say reply))
          | _ -> None
        and dispatched command =
          match Result.bind (may member command) (fun _ -> Team.Admission.theirs (sees principal) ~owners command) with
          | Error refused -> problem refused
          | Ok _ -> (
              match (personal command, channel, principal, command) with
              | Some handled, _, _, _ -> handled
              | None, Shell_socket, (Launch | Phone _), Protocol.Tool_call { call; integration; tool; arguments } ->
                  Lwt.async (fun () -> Lwt.catch (fun () -> commands.owned ~call ~integration ~tool ~arguments ~reply:say) (fun _ -> Lwt.return_unit));
                  Lwt.return_unit
              | None, (Shell_socket | Mcp_session), _, _ -> commands.handle ~by:speaker ~runs ~reply:say command)
        and relay () =
          match !relaying with
          | Some relay -> relay
          | None ->
              let relay = commands.relay ~here:dispatched ~reply:say in
              relaying := Some relay;
              relay
        in
        { say; problem; chat; called; member; speaker; runs; dispatched; relay; relaying; following }
      in
      let stream principal input output (upgrade : Upgrade.t) =
        let send text =
          Telemetry.Metric.add Ws_frames 1 [ ("teaide.direction", `String "out") ];
          Telemetry.Metric.add Ws_bytes (String.length text) [ ("teaide.direction", `String "out") ];
          Lwt.catch
            (fun () -> Lwt.protected (Lwt_io.atomic (fun output -> Lwt.bind (Lwt_io.write output (Frame.text text)) (fun () -> Lwt_io.flush output)) output))
            (function Unix.Unix_error _ | Lwt_io.Channel_closed _ -> Lwt.return_unit | other -> Lwt.reraise other)
        in
        let inbound frame =
          let json = Team.Veil.drawn commands.team.veil (sees principal) (Protocol.inbound_to_json frame) in
          let text = Yojson.Safe.to_string json in
          match String.length text <= Log.cap && String.is_valid_utf_8 text with
          | true -> send text
          | false ->
              let shown = Result.to_option (Derived.read Wire.Read.frame_of_json json) in
              let kind, seq =
                match frame with
                | Protocol.Logged event -> (Option.bind shown (fun shown -> Option.bind shown.event (fun tag -> tag.kind)), Some event.seq)
                | Replied _ -> (Option.bind shown (fun shown -> Option.bind shown.reply (fun tag -> tag.kind)), None)
              in
              send
                (Yojson.Safe.to_string
                   (Protocol.inbound_to_json
                      (Replied (Problem { problem = Frame_unsendable { kind = Option.value ~default:"" kind; seq; bytes = String.length text } }))))
        in
        let { say; problem; chat; called; member; speaker = _; runs = _; dispatched; relay; relaying; following } = acting Shell_socket principal inbound in
        let rec feed reader seq =
          Lwt.bind (Log.after log seq) (fun events ->
              let reader, shown =
                List.fold_left
                  (fun (reader, shown) event ->
                    let reader, seen = Team.Sight.shown reader event in
                    (reader, Option.fold ~none:shown ~some:(fun event -> event :: shown) seen))
                  (reader, []) events
              in
              Lwt.bind (Lwt_list.iter_s (fun event -> inbound (Protocol.Logged event)) (Log.settled (List.rev shown))) (fun () -> feed reader (seq + List.length events)))
        in
        let reader seq =
          match (principal, chat) with
          | Member _, Some room -> Team.Sight.Held (Team.Sight.seen room (List.filteri (fun at _ -> at < seq) (Log.since log 0)))
          | Member _, None -> guest
          | (Launch | Phone _), _ -> Team.Sight.Owner
        in
        let feeding = ref Lwt.return_unit and watching = ref Lwt.return_unit in
        let compositor =
          Display.attach commands.display ~alias:(commands.team.surface member)
            ~reaches:
              (match (principal, chat) with
              | Member _, Some room -> fun widget -> Option.fold ~none:Display.Withheld ~some:commands.reaches (Team.Sight.shows (now room) widget)
              | Member _, None -> commands.reaches
              | (Launch | Phone _), _ -> fun _ -> Display.Sent)
            ~send:say ()
        in
        let greeting () =
          Lwt.bind (say (admission principal)) (fun () ->
              match (principal, commands.standing ()) with
              | Launch, Untrusted runs -> say (Trust_asked { runs; folder = Some commands.folder })
              | Launch, Trusted | (Phone _ | Member _), (Trusted | Untrusted _) -> Lwt.return_unit)
        in
        let rec listen () =
          Lwt.bind (Frame.read input) (function
            | Frame.Close -> Lwt.return_unit
            | Frame.Ignored -> listen ()
            | Frame.Text text ->
                Telemetry.Metric.add Ws_frames 1 [ ("teaide.direction", `String "in") ];
                Telemetry.Metric.add Ws_bytes (String.length text) [ ("teaide.direction", `String "in") ];
                let handled =
                  match Yojson.Safe.from_string text with
                  | exception Yojson.Json_error report -> problem (Command_not_json { report })
                  | json -> (
                      let gated =
                        Result.bind
                          (Result.map_error (fun (`Protocol fault) -> Protocol.Command_unreadable { fault }) (Protocol.command_parsed json))
                          (fun asked ->
                            Option.fold chat ~none:(Ok asked) ~some:(fun room ->
                                let seen = now room in
                                Result.map
                                  (fun admitted ->
                                    (match admitted with
                                    | Protocol.Tool_call { call; integration; tool; arguments } ->
                                        Result.iter (Hashtbl.replace called call) (Team.Asks.call seen ~integration ~tool arguments)
                                    | _ -> ());
                                    admitted)
                                  (Team.Asks.command seen asked)))
                        |> fun admitted -> Result.bind admitted (Team.Veil.command (sees principal))
                      in
                      match gated with
                      | Ok (Protocol.Log_since { seq }) ->
                          Lwt.cancel !feeding;
                          feeding := feed (reader seq) seq;
                          Lwt.return_unit
                      | Ok (Protocol.Source_watch { sources } as command) ->
                          Result.fold (may member command) ~error:problem ~ok:(fun _ ->
                              let relayed, local =
                                List.partition_map (fun source -> Option.fold ~none:(Either.Right source) ~some:Either.left (Relay.Source.of_string source)) sources
                              in
                              Lwt.cancel !watching;
                              watching := commands.watch ~sources:local ~reply:say;
                              match (principal, relayed, !relaying) with
                              | (Launch | Phone _), _ :: _, _ | (Launch | Phone _), [], Some _ -> Relay.watch (relay ()) relayed
                              | (Launch | Phone _), [], None | Member _, _, _ -> Lwt.return_unit)
                      | Ok (Protocol.Display_attach { surfaces }) -> Lwt.return (Display.held compositor surfaces)
                      | Ok (Protocol.Display_acks { acks }) -> Lwt.return (Display.acked compositor acks)
                      | Ok (Protocol.Surface_visibility { surface; visibility }) -> Lwt.return (Display.seen compositor surface visibility)
                      | Ok command ->
                          let kind = Protocol.command_kind command in
                          let traceparent = Option.bind (Result.to_option (Derived.read Wire.Read.tag_of_json json)) (fun tag -> tag.traceparent) in
                          Telemetry.Span.lwt
                            (Option.fold ~none:Telemetry.Span.Entry
                               ~some:(fun context -> Telemetry.Span.Remote context)
                               (Option.bind traceparent Telemetry.Context.of_traceparent))
                            ("command " ^ kind)
                            [ ("teaide.command", `String kind) ]
                            (fun _ -> dispatched command)
                      | Error refused -> problem refused)
                in
                Lwt.bind handled listen)
        in
        Lwt.bind
          (Lwt_io.write output
             (Printf.sprintf
                "HTTP/1.1 %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n"
                (Status.line Switching_protocols) upgrade.accept))
          (fun () ->
            Lwt.bind (Lwt_io.flush output) (fun () ->
                Lwt.finalize
                  (fun () ->
                    Lwt.catch
                      (fun () ->
                        Lwt.bind (greeting ()) (fun () ->
                            match principal with
                            | Member { member; entry; _ } ->
                                Lwt.pick
                                  [ listen (); Lwt.bind (Team.Door.ended commands.team.door member.profile.handle entry) (fun () -> problem Admission_ended) ]
                            | Launch | Phone _ -> listen ()))
                      (fun _ -> Lwt.return_unit))
                  (fun () ->
                    Lwt.cancel !feeding;
                    Lwt.cancel !watching;
                    Lwt.cancel !following;
                    Option.iter (fun relay -> Lwt.async (fun () -> Lwt.catch (fun () -> Relay.close relay) (fun _ -> Lwt.return_unit))) !relaying;
                    Display.detach compositor;
                    Lwt.catch (fun () -> Lwt_io.write output Frame.close) (fun _ -> Lwt.return_unit))))
      in
      let hosts () =
        let named address =
          match String.split_on_char '/' address with
          | _ :: "" :: authority :: _ -> List.hd (String.split_on_char ':' authority)
          | _ -> address
        in
        [ "127.0.0.1"; "localhost"; "[::1]" ]
        @ Option.to_list (Option.map named (lan_origin ()))
        @ Option.to_list (Option.map (fun relay -> named (Collab.Origin.to_string relay)) (Option.bind collab Collab.Relay.remote))
      in
      let addressed (request : Request.t) =
        Option.bind (Request.header "host" request) (fun host ->
            let name = if String.starts_with ~prefix:"[" host then List.hd (String.split_on_char ']' host) ^ "]" else List.hd (String.split_on_char ':' host) in
            List.find_opt (fun known -> String.lowercase_ascii name = known) (hosts ()))
      in
      let mcp_sessions = Hashtbl.create 4 in
      let mcp_person principal : Mcp_server.person =
        let open Lwt.Syntax in
        let veiled = Team.Veil.drawn commands.team.veil (sees principal) in
        let held_tools surface = Option.fold (held principal) ~none:surface ~some:(fun _ -> Integration.Surface.keeping ~modules:[ "agents"; "room" ] surface) in
        {
          runs = (fun command -> (acting Mcp_session principal (fun _ -> Lwt.return_unit)).runs command);
          tools = held_tools (commands.mcp.tools ());
          calls =
            (fun ~client entry arguments ->
              let refused problem = Lwt.return_error (Wire.refusal problem) in
              match commands.mcp.placed entry.call with
              | None -> refused (Protocol.Wrong_channel { kind = "tool.call" })
              | Some { integration; tool; access } -> (
                  let call = "mcp-" ^ String.sub (Token.to_string (Token.fresh ())) 0 12 in
                  let answered, wake = Lwt.wait () in
                  let settle outcome = match Lwt.state answered with Sleep -> Lwt.wakeup_later wake outcome | Return _ | Fail _ -> () in
                  let acts =
                    acting Mcp_session principal (function
                      | Protocol.Replied (Tool_answered { call = id; result }) when id = call -> Lwt.return (settle (Ok result))
                      | Protocol.Replied (Tool_refused { call = id; problem }) when id = call -> Lwt.return (settle (Error (Wire.refusal problem)))
                      | Protocol.Replied (Problem { problem }) -> Lwt.return (settle (Error (Wire.refusal problem)))
                      | Protocol.Replied _ | Logged _ -> Lwt.return_unit)
                  in
                  let command = Protocol.Tool_call { call; integration; tool; arguments } in
                  match
                    Result.bind
                      (Option.fold acts.chat ~none:(Ok ()) ~some:(fun room ->
                           Result.map (Hashtbl.replace acts.called call) (Team.Asks.call (now room) ~integration ~tool arguments)))
                      (fun () -> Result.map snd (Team.Admission.command acts.member (Option.map now acts.chat) (sees principal) ~owners command))
                  with
                  | Error problem -> refused problem
                  | Ok command ->
                      let* allowed =
                        match access with
                        | Integration.Client.Reads -> Lwt.return Allowed
                        | Changes ->
                            commands.mcp.asked
                              ~said:
                                (client ^ " over MCP: " ^ Mcp_api.Said.tool ~about:entry.tool.about arguments ^ "\n"
                                ^ Mcp_api.Said.details arguments)
                              (Integration_call { integration; tool; arguments })
                      in
                      match allowed with
                      | Declined -> refused (Protocol.Tool_failed { integration; tool; report = "the person declined" })
                      | Allowed ->
                          Lwt.async (fun () -> acts.dispatched command);
                          let patience = Duration.of_seconds 300. in
                          Lwt.pick
                            [
                              answered;
                              Lwt.bind (Duration.sleep patience) (fun () -> refused (Protocol.Tool_failed { integration; tool; report = "no answer in " ^ Duration.said patience }));
                            ]));
          heard =
            (fun ~after ->
              let reader =
                match (principal, held principal) with
                | Member _, Some room -> Team.Sight.Held (Team.Sight.seen room (List.filter (fun (event : Protocol.event) -> event.seq <= after) (Log.since log 0)))
                | Member _, None -> guest
                | (Launch | Phone _), _ -> Team.Sight.Owner
              in
              let _, shown =
                List.fold_left
                  (fun (reader, shown) event ->
                    let reader, seen = Team.Sight.shown reader event in
                    (reader, Option.fold ~none:shown ~some:(fun event -> veiled (Protocol.event_to_json event) :: shown) seen))
                  (reader, []) (Log.since log after)
              in
              (Log.last log, List.rev shown));
          later = (fun cursor -> Lwt.map ignore (Log.after log cursor));
          drawn = veiled;
        }
      in
      let mcp_served (request : Request.t) output =
        let open Lwt.Syntax in
        let header name = List.assoc_opt name request.headers in
        let answer_json status ?(headers = []) json =
          Lwt.bind (respond output status (("Content-Type", "application/json") :: ("Cache-Control", "no-store") :: headers) (Yojson.Safe.to_string json)) (fun () -> Lwt_io.flush output)
        in
        let bare status = Lwt.bind (respond output status [] "") (fun () -> Lwt_io.flush output) in
        let candidate =
          match Option.map (String.split_on_char ' ') (header "authorization") with
          | Some [ scheme; credential ] when String.lowercase_ascii scheme = "bearer" -> Some credential
          | Some _ | None -> Request.parameter "token" request
        in
        let handle = function Launch | Phone _ -> "owner" | Member { member; _ } -> Team.Handle.to_string member.profile.handle in
        match (Option.bind (header "origin") (fun sent -> Option.fold ~none:(Some sent) ~some:(fun _ -> None) (origins Loopback sent)), Option.bind candidate (entered Loopback)) with
        | Some _, _ -> bare Status.Forbidden
        | None, None -> bare Status.Unauthorized
        | None, Some principal -> (
            let known = Option.bind (header "mcp-session-id") (fun id -> Option.map (fun found -> (id, found)) (Hashtbl.find_opt mcp_sessions id)) in
            match (request.verb, header "mcp-session-id", known) with
            | _, Some _, Some (_, (owner, _)) when owner <> handle principal -> bare Status.Forbidden
            | _, Some _, None -> bare Status.Not_found
            | Post body, _, _ -> (
                let person = mcp_person principal in
                let id, session = Option.value known ~default:(String.sub (Token.to_string (Token.fresh ())) 0 32, (handle principal, Mcp_server.session ())) in
                let answered message = Mcp_server.answer commands.mcp.resources person (snd session) message in
                let written message = (Json_rpc.to_json Versioned message :> Yojson.Safe.t) in
                let read json = Json_rpc.read (Derived.Foreign.taken json) in
                match Yojson.Safe.from_string body with
                | exception Yojson.Json_error report -> answer_json Status.Bad_request (written (Json_rpc.refusal ~id:(Foreign `Null) ~code:(-32700) report))
                | json ->
                    let batch, messages = match json with `List items -> (`Batch, List.filter_map read items) | one -> (`One, Option.to_list (read one)) in
                    (match (known, messages) with
                    | None, [ (Request { method_ = "initialize"; _ } | Notification { method_ = "initialize"; _ }) ] -> Hashtbl.replace mcp_sessions id session
                    | Some _, _ | None, _ -> ());
                    let headers = [ ("Mcp-Session-Id", id) ] in
                    let* answers = Lwt.map (List.filter_map Fun.id) (Lwt_list.map_s answered messages) in
                    match (batch, answers) with
                    | _, [] -> Lwt.bind (respond output Status.Accepted headers "") (fun () -> Lwt_io.flush output)
                    | `Batch, answers -> answer_json Status.Success ~headers (`List (List.map written answers))
                    | `One, answer :: _ -> answer_json Status.Success ~headers (written answer))
            | Get, Some _, Some (_, (_, session)) ->
                let person = mcp_person principal in
                let* () = Lwt_io.write output ("HTTP/1.1 " ^ Status.line Success ^ "\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nConnection: keep-alive\r\n\r\n") in
                let* () = Lwt_io.flush output in
                let sent text = Lwt_io.atomic (fun output -> Lwt.bind (Lwt_io.write output text) (fun () -> Lwt_io.flush output)) output in
                Mcp_server.notifying session (fun json -> sent ("event: message\ndata: " ^ Yojson.Basic.to_string json ^ "\n\n"));
                let rec beating () = Lwt.bind (Lwt_unix.sleep 15.) (fun () -> Lwt.bind (sent ": beat\n\n") beating) in
                Lwt.catch (fun () -> Lwt.pick [ Mcp_server.followed person session; beating () ]) (fun _ -> Lwt.return_unit)
            | Delete, Some id, Some _ ->
                Hashtbl.remove mcp_sessions id;
                bare Status.Success
            | (Get | Delete), _, _ | Patch _, _, _ -> bare Status.Method_not_allowed)
      in
      let connection side fd =
        let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
        let local = match side with Loopback | Relayed _ | Invited _ -> origin | Network -> Option.value (lan_origin ()) ~default:origin in
        incr connected;
        Lwt.finalize
          (fun () ->
            Lwt.catch
              (fun () ->
                Lwt.bind (Request.read input) (function
                  | None -> Lwt.return_unit
                  | Some request when Option.is_none (addressed request) ->
                      Lwt.bind (respond output Status.Misdirected [] "") (fun () -> Lwt_io.flush output)
                  | Some ({ verb = Post body; path = "/v1/traces"; _ } as request) when side = Loopback ->
                      let status =
                        match
                          ( Option.bind (Request.parameter "token" request) (Token.matches token),
                            Request.header "origin" request )
                        with
                        | None, _ -> Status.Forbidden
                        | Some _, Some sent when sent <> origin -> Status.Forbidden
                        | Some _, (Some _ | None) -> (
                            match Telemetry.Browser.received body with
                            | Ok () -> Status.Success
                            | Error (`Browser Telemetry.Browser.Not_recording) -> Status.Accepted
                            | Error (`Browser (Telemetry.Browser.Not_json | Not_traces)) -> Status.Bad_request)
                      in
                      Lwt.bind (respond output status [ ("Content-Type", "application/json") ] "{}") (fun () -> Lwt_io.flush output)
                  | Some ({ verb = Get; path; _ } as request) when side = Loopback && path = Resting.Standing.path ->
                      let asker = 1 + Option.value ~default:0 (Option.bind (Request.parameter "own" request) int_of_string_opt) in
                      Lwt.bind
                        (match (principal side request, needed) with
                        | Some Launch, Some _ when !connected > asker -> answer output Status.Success (Resting.Standing.to_json Watched :> Yojson.Safe.t)
                        | Some Launch, Some needed -> Lwt.bind (needed ()) (fun now -> answer output Status.Success (Resting.Standing.to_json now :> Yojson.Safe.t))
                        | Some Launch, None -> respond output Status.Not_found [] ""
                        | (Some (Phone _ | Member _) | None), _ -> respond output Status.Forbidden [] "")
                        (fun () -> Lwt_io.flush output)
                  | Some ({ verb = Get; path; _ } as request) when String.starts_with ~prefix:"/shots/" path && String.ends_with ~suffix:".png" path ->
                      let name = String.sub path 7 (String.length path - 11) in
                      Lwt.bind
                        (match (Option.map (fun admitted -> reachable admitted (Team.Sight.Shot (Shot_id name))) (principal side request), Option.bind shots (fun found -> found name)) with
                        | (None | Some None), _ -> respond output Status.Forbidden [] ""
                        | Some (Some _), None -> respond output Status.Not_found [] ""
                        | Some (Some _), Some png -> respond output Status.Success [ ("Content-Type", "image/png"); ("Cache-Control", "no-store") ] png)
                        (fun () -> Lwt_io.flush output)
                  | Some ({ verb = Get; path; _ } as request) when String.starts_with ~prefix:clips_route path ->
                      Lwt.bind
                        (match Option.map (fun (clips : clips) -> clips.play ~path ~key:(Option.value ~default:"" (Request.parameter "key" request))) clips with
                        | Some (Ok wav) -> (
                            let whole = String.length wav in
                            let kept = [ ("Content-Type", "audio/wav"); ("Accept-Ranges", "bytes"); ("Cache-Control", "private, no-store"); ("X-Content-Type-Options", "nosniff") ] in
                            match Option.map (fun range -> Scanf.sscanf_opt range "bytes=%u-%s%!" (fun first last -> (first, int_of_string_opt last))) (Request.header "range" request) with
                            | Some (Some (first, last)) when first < whole ->
                                let last = min (whole - 1) (Option.value ~default:(whole - 1) last) in
                                respond output Status.Partial_content
                                  (("Content-Range", Printf.sprintf "bytes %d-%d/%d" first last whole) :: kept)
                                  (String.sub wav first (max 0 (last - first + 1)))
                            | Some _ | None -> respond output Status.Success kept wav)
                        | Some (Error `Missing) -> respond output Status.Not_found [] ""
                        | Some (Error `Forbidden) | None -> respond output Status.Forbidden [] "")
                        (fun () -> Lwt_io.flush output)
                  | Some { verb = Get; path; _ } when String.starts_with ~prefix:media_route path ->
                      Lwt.bind
                        (match (Option.map (fun (clips : clips) -> clips.remote ~path) clips, side) with
                        | Some (Ok remote), (Loopback | Network) ->
                            respond output Status.Found [ ("Location", Clips.Remote.url remote); ("Cache-Control", "private, no-store"); ("Referrer-Policy", "no-referrer") ] ""
                        | Some (Ok remote), (Relayed _ | Invited _) ->
                            respond output Status.Success [ ("Content-Type", "text/uri-list"); ("Cache-Control", "private, no-store") ] (Clips.Remote.url remote)
                        | (Some (Error `Forbidden) | None), _ -> respond output Status.Forbidden [] "")
                        (fun () -> Lwt_io.flush output)
                  | Some ({ verb = Get; path; _ } as request) when String.starts_with ~prefix:"/attachments/" path ->
                      let name = String.sub path 13 (String.length path - 13) in
                      Lwt.bind
                        (match (Option.map (fun admitted -> reachable admitted (Team.Sight.Attachment name)) (principal side request), Option.bind attachments (fun found -> found name)) with
                        | (None | Some None), _ -> respond output Status.Forbidden [] ""
                        | Some (Some _), None -> respond output Status.Not_found [] ""
                        | Some (Some _), Some (media, bytes) ->
                            respond output Status.Success [ ("Content-Type", media); ("Cache-Control", "private, max-age=31536000, immutable"); ("X-Content-Type-Options", "nosniff"); ("Content-Security-Policy", "sandbox") ] bytes)
                        (fun () -> Lwt_io.flush output)
                  | Some request when side = Loopback && (String.starts_with ~prefix:"/sso/" request.path || String.starts_with ~prefix:"/scim/" request.path) ->
                      let meth, body =
                        match request.verb with Get -> ("GET", "") | Post body -> ("POST", body) | Patch body -> ("PATCH", body) | Delete -> ("DELETE", "")
                      in
                      Lwt.bind (commands.team.web ~origin { meth; path = request.path; query = request.query; headers = request.headers; body }) (function
                        | Some page -> Lwt.bind (respond output page.status (("Cache-Control", "no-store") :: page.headers) page.body) (fun () -> Lwt_io.flush output)
                        | None -> Lwt.bind (respond output Status.Not_found [] "") (fun () -> Lwt_io.flush output))
                  | Some request when side = Loopback && request.path = "/mcp" -> mcp_served request output
                  | Some request when request.path = "/room/link" && Option.is_some linked && Option.is_some (Request.header "sec-websocket-key" request) ->
                      Option.fold ~none:Lwt.return_unit
                        ~some:(fun (key, served) -> Lwt.bind (Collab.Socket.accept ~key input output) served)
                        (Option.bind (Request.header "sec-websocket-key" request) (fun key -> Option.map (fun served -> (key, served)) linked))
                  | Some request -> (
                      let admitted =
                        Upgrade.admit ~origin:(origins side) ~principal:(principal side)
                          ~lapsed:(fun request ->
                            match side with
                            | Relayed _ -> None
                            | Loopback | Network | Invited _ -> Option.bind (Request.parameter "token" request) (Team.Door.lapsed commands.team.door))
                          request
                      in
                      match
                        ( Option.bind collab (fun relay ->
                              if String.starts_with ~prefix:"/collab/" request.path then Some relay else None),
                          Option.bind pty (fun route -> route ~path:request.path ~query:request.query),
                          admitted )
                      with
                      | Some relay, _, _ -> (
                          match (side, principal side request) with
                          | Relayed _, (None | Some (Launch | Member _)) | Network, (None | Some Launch) | Invited _, _ -> Lwt.bind (respond output Status.Forbidden [] "") (fun () -> Lwt_io.flush output)
                          | _, Some (Phone device) ->
                              guarded (Phone device)
                                (Collab.Relay.serve relay ~local ~vouched:(Collab.Relay.owner relay)
                                   { path = request.path; query = request.query; headers = request.headers }
                                   input output)
                          | (Loopback | Network), Some (Member { person; _ } as principal) ->
                              guarded principal
                                (Collab.Relay.serve relay ~local ~vouched:person ~door:(door principal)
                                   { path = request.path; query = request.query; headers = request.headers }
                                   input output)
                          | Loopback, Some Launch ->
                              Collab.Relay.serve relay ~local ~door:(door Launch) { path = request.path; query = request.query; headers = request.headers } input output
                          | Loopback, None -> Collab.Relay.serve relay ~local { path = request.path; query = request.query; headers = request.headers } input output)
                      | None, Some terminal, Ok upgrade -> (
                          match (side, permit (who upgrade.principal) Team.Right.Steer, held upgrade.principal) with
                          | Loopback, Ok _, None -> guarded upgrade.principal (Lwt.bind (Collab.Socket.accept ~key:upgrade.key input output) terminal)
                          | (Network | Relayed _ | Invited _), (Ok _ | Error _), _ | Loopback, Error _, _ | Loopback, Ok _, Some _ -> Lwt.bind (respond output Status.Forbidden [] "") (fun () -> Lwt_io.flush output))
                      | None, None, Ok ({ principal = Member _; _ } as upgrade) when request.path = "/ws" -> stream upgrade.principal input output upgrade
                      | None, None, Ok upgrade when request.path = "/ws" -> guarded upgrade.principal (stream upgrade.principal input output upgrade)
                      | None, None, Ok _ -> Lwt.bind (respond output Status.Not_found [] "") (fun () -> Lwt_io.flush output)
                      | None, _, Error (`Upgrade Upgrade.Not_websocket) -> (
                          match (request.path, callback, side) with
                          | "/oauth/callback", Some answered, Loopback ->
                              Lwt.bind
                                (Lwt.bind (answered request.query) (fun page ->
                                     respond output Status.Success
                                       [ ("Content-Type", "text/html; charset=utf-8"); ("Cache-Control", "no-store") ]
                                       page))
                                (fun () -> Lwt_io.flush output)
                          | _ -> devices side output request)
                      | None, _, Error (`Upgrade (Upgrade.Lapsed accept)) when request.path = "/ws" ->
                          Lwt.bind
                            (Lwt_io.write output
                               (Printf.sprintf "HTTP/1.1 %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n%s%s" (Status.line Switching_protocols) accept
                                  (Frame.text (Yojson.Safe.to_string (Protocol.inbound_to_json (Replied (Problem { problem = Admission_ended })))))
                                  Frame.close))
                            (fun () -> Lwt_io.flush output)
                      | None, _, Error (`Upgrade (Upgrade.Wrong_origin | Upgrade.Wrong_token | Upgrade.Lapsed _)) ->
                          Lwt.bind (respond output Status.Forbidden [] "") (fun () -> Lwt_io.flush output))))
              (fun _ -> Lwt.return_unit))
          (fun () ->
            decr connected;
            Lwt.catch (fun () -> Lwt_unix.close fd) (fun _ -> Lwt.return_unit))
      in
      let rec accept side socket ended =
        Lwt.bind (Lwt_unix.accept socket) (fun (fd, _) ->
            Lwt_unix.set_close_on_exec fd;
            (try Lwt_unix.setsockopt fd Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
            Lwt.async (fun () -> Lwt.pick [ connection side fd; Lwt.protected ended ]);
            accept side socket ended)
      in
      let shut () =
        match !gate with
        | Held held ->
            gate := Shut;
            (try Lwt.wakeup_later (snd held.cut) () with Invalid_argument _ -> ());
            Lwt.catch (fun () -> Lwt_unix.close held.socket) (fun _ -> Lwt.return_unit)
        | Waiting _ | Shut ->
            gate := Shut;
            Lwt.return_unit
      in
      let opened lan port =
        let wanted = Devices.Wifi.origin ~lan ~port and was = !gate in
        Lwt.bind (shut ()) (fun () ->
            Lwt.catch
              (fun () ->
                Lwt.map
                  (fun (socket, _) ->
                    let cut = Lwt.wait () in
                    gate := Held { origin = wanted; socket; cut };
                    Lwt.async (fun () -> Lwt.catch (fun () -> accept Network socket (fst cut)) (fun _ -> Lwt.return_unit)))
                  (listen (Devices.Lan.address lan) port))
              (function
                | Unix.Unix_error (error, _, _) ->
                    (match was with
                    | Waiting known when String.equal known wanted -> ()
                    | Held _ | Waiting _ | Shut ->
                        prerr_endline (Printf.sprintf "the Wi-Fi door at %s waits: %s (another core or program holds it)" wanted (Unix.error_message error)));
                    gate := Waiting wanted;
                    Lwt.return_unit
                | other -> Lwt.reraise other))
      in
      let turning = Lwt_mutex.create () in
      let step (wifi : wifi) =
        Lwt_mutex.with_lock turning (fun () ->
            let before = lan_origin () in
            Lwt.map
              (fun () -> if not (Option.equal String.equal before (lan_origin ())) then wifi.moved ())
              (match (Devices.Wifi.standing wifi.switch, !gate) with
              | (Closed _ | Unavailable _), _ -> shut ()
              | Opened { lan; port }, Held { origin = held; _ } when String.equal held (Devices.Wifi.origin ~lan ~port) -> Lwt.return_unit
              | Opened { lan; port }, (Held _ | Waiting _ | Shut) -> opened lan port))
      in
      let rec keep wifi = Lwt.bind (step wifi) (fun () -> Lwt.bind (Lwt_unix.sleep 2.) (fun () -> keep wifi)) in
      Option.iter
        (fun wifi ->
          settle := (fun () -> step wifi);
          Lwt.async (fun () -> keep wifi))
        wifi;
      Lwt.return
        {
          url = Printf.sprintf "%s/?token=%s" origin (Token.to_string token);
          origin;
          reach;
          stopped = accept Loopback socket (fst (Lwt.wait ()));
          relayed = (fun device fd -> connection (Relayed device) fd);
          invited = (fun invite fd -> connection (Invited invite) fd);
          keyed = (fun invite -> Option.map (fun ((invite : Team.Invite.t), digest) -> (digest, invite.audience)) (Team.Door.keyed commands.team.door ~way:Through_cloud invite));
          doors =
            (fun () ->
              List.filter_map (fun (invite : Team.Invite.t) -> Option.map (fun (_, digest) -> (invite.id, digest, invite.expires)) (Team.Door.keyed commands.team.door ~way:Through_cloud invite.id))
                (Team.Door.invites commands.team.door));
          redeem =
            (fun ~bond ~code ~name ->
              Option.fold pairing ~none:(Error `Unpaired) ~some:(fun pairing ->
                  Result.map_error (fun failure -> `Refused failure) (Devices.Pairing.redeem ~bond pairing ~master:(Token.to_string token) ~code ~name)));
        })
