open Jsonkit.Primitives

module Code = struct
  type t = { id : string; secret : string }
  type error = Malformed

  let hex length text = String.length text = length && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) text
  let make ~id ~secret = if hex 16 id && hex 64 secret then Ok { id; secret } else Error (`Code Malformed)

  let of_string text =
    match String.split_on_char '.' text with [ id; secret ] -> make ~id ~secret | _ -> Error (`Code Malformed)

  let to_string t = t.id ^ "." ^ t.secret
end

module Scope = struct
  type t = Project | Chat of Room.t
  type error = Malformed of string

  let of_string text =
    match String.index_opt text ':' with
    | None when text = "project" -> Ok Project
    | Some colon when String.sub text 0 colon = "chat" ->
        Result.map_error
          (fun (`Room (Room.Unknown_chat _)) -> `Scope (Malformed text))
          (Result.map (fun room -> Chat room) (Room.of_key (String.sub text (colon + 1) (String.length text - colon - 1))))
    | None | Some _ -> Error (`Scope (Malformed text))

  let to_string = function Project -> "project" | Chat room -> "chat:" ^ Room.to_key room

  let of_protocol : Protocol.invite_scope -> (t, [> `Room of Room.error ]) result = function
    | Scope_project -> Ok Project
    | Scope_chat { chat } -> Result.map (fun room -> Chat room) (Room.of_key chat)

  let to_protocol : t -> Protocol.invite_scope = function Project -> Scope_project | Chat room -> Scope_chat { chat = Room.to_key room }
end

(** Whom a link lets in: anyone who has it, or people who sign in to the cloud with a work account at the company's domain. *)
type audience = Anyone | Company of { name : Cloud_wire.Name.t; domain : Cloud_wire.Domain.t }

type state = Live | Revoked of { by : Handle.t; at : float }
type t = { id : string; handle : Handle.t; name : string; role : Role.t; scope : Scope.t; audience : audience; expires : float; by : Handle.t; state : state }
type refusal = Unknown_invite | Expired_invite of t | Revoked_invite of t
type error = Unreadable of string | Unwritable of { path : string; report : string }
type book = (t * string) list

let empty = []
let hex text = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq text)))
let digest secret = Digestif.SHA256.(to_hex (digest_string secret))

let mint book ~now ~lifetime ~by ~handle ~name ~role ~scope ~audience ~entropy =
  let id = hex (String.sub entropy 0 8) and secret = hex (String.sub entropy 8 32) in
  let invite = { id; handle; name; role; scope; audience; expires = now +. lifetime; by; state = Live } in
  (book @ [ (invite, digest secret) ], invite, { Code.id; secret })

let revoked ~now ~by invite = match invite.state with Live -> { invite with state = Revoked { by; at = now } } | Revoked _ -> invite

let revoke book ~now ~by id =
  match List.find_opt (fun (invite, _) -> invite.id = id) book with
  | None -> Error (`Invite Unknown_invite)
  | Some (invite, _) ->
      let changed = revoked ~now ~by invite in
      Ok (List.map (fun (known, hash) -> if known.id = id then (changed, hash) else (known, hash)) book, changed)

let revoke_person book ~now ~by handle =
  let changed =
    List.map (fun (invite, hash) -> if Handle.compare invite.handle handle = 0 then (revoked ~now ~by invite, hash) else (invite, hash)) book
  in
  ( changed,
    List.filter_map
      (fun ((invite, _), (before, _)) -> match (before.state, invite.state) with Live, Revoked _ -> Some invite | _ -> None)
      (List.combine changed book) )

let admit book ~now (code : Code.t) =
  match List.find_opt (fun (invite, _) -> invite.id = code.id) book with
  | None -> Error (`Invite Unknown_invite)
  | Some (_, hash) when not (Eqaf.equal hash (digest code.secret)) -> Error (`Invite Unknown_invite)
  | Some (({ state = Revoked _; _ } as invite), _) -> Error (`Invite (Revoked_invite invite))
  | Some (invite, _) when now >= invite.expires -> Error (`Invite (Expired_invite invite))
  | Some (invite, _) -> Ok invite

let invites book = List.map fst book

let keyed book ~now id =
  match List.find_opt (fun (invite, _) -> invite.id = id) book with
  | None -> Error (`Invite Unknown_invite)
  | Some (({ state = Revoked _; _ } as invite), _) -> Error (`Invite (Revoked_invite invite))
  | Some (invite, _) when now >= invite.expires -> Error (`Invite (Expired_invite invite))
  | Some (invite, hash) -> Ok (invite, hash)

let link_key (code : Code.t) = (code.id, digest code.secret)

module Stored = struct
  type revocation = { by : string; at : float } [@@deriving to_json]
  type company = { name : string; domain : string } [@@deriving to_json]
  type entry = { id : string; digest : string; handle : string; name : string; role : string; scope : string; company : company option; [@option] [@drop_default] expires : float; by : string; revoked : revocation option }
  [@@deriving to_json]
  type t = { invites : entry list } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient
    type revocation = { by : string option; [@option] at : float option [@option] } [@@deriving of_json]
    type company = { name : string option; [@option] domain : string option [@option] } [@@deriving of_json]
    type entry = {
      id : string option; [@option]
      digest : string option; [@option]
      handle : string option; [@option]
      name : string option; [@option]
      role : string option; [@option]
      scope : Derived.Foreign.t option; [@option]
      company : Derived.Foreign.t option; [@option]
      expires : float option; [@option]
      by : string option; [@option]
      revoked : Derived.Foreign.t option; [@option]
    }
    [@@deriving of_json]
    type t = { invites : Derived.Foreign.t list option [@option] } [@@deriving of_json]
  end
end

let to_json book =
  let invites =
    List.map
      (fun (invite, digest) ->
        {
          Stored.id = invite.id; digest; handle = Handle.to_string invite.handle; name = invite.name;
          role = Role.to_string invite.role; scope = Scope.to_string invite.scope;
          company = (match invite.audience with Anyone -> None | Company { name; domain } -> Some { name = Cloud_wire.Name.to_string name; domain = Cloud_wire.Domain.to_string domain });
          expires = invite.expires;
          by = Handle.to_string invite.by;
          revoked = (match invite.state with Live -> None | Revoked { by; at } -> Some { by = Handle.to_string by; at });
        })
      book
  in
  (Stored.to_json { invites } :> Yojson.Safe.t)

let of_json json =
  let open Result.Syntax in
  let require name = Option.to_result ~none:("no " ^ name) in
  let handle found = Result.map_error (fun (`Handle (Handle.Malformed found)) -> "not a handle: " ^ found) (Handle.of_string found) in
  let given field = Option.bind field (function Derived.Foreign.Foreign `Null -> None | Derived.Foreign.Foreign _ as given -> Some given) in
  let entry json =
    let* input = Result.map_error (fun _ -> "no id") (Derived.Foreign.read Stored.Read.entry_of_json json) in
    let* id = require "id" input.id in
    let* hash = require "digest" input.digest in
    let* who = Result.bind (require "handle" input.handle) handle in
    let* name = require "name" input.name in
    let* role = Result.bind (require "role" input.role) (fun found -> Result.map_error (fun (`Role (Role.Unknown found)) -> "not a role: " ^ found) (Role.of_string found)) in
    let* scope =
      match given input.scope with
      | None -> Ok Scope.Project
      | Some (Derived.Foreign.Foreign (`String found)) -> Result.map_error (fun (`Scope (Scope.Malformed found)) -> "not a scope: " ^ found) (Scope.of_string found)
      | Some _ -> Error "no scope"
    in
    let* audience =
      match given input.company with
      | None -> Ok Anyone
      | Some company -> (
          let* company = Result.map_error (fun _ -> "no company") (Derived.Foreign.read Stored.Read.company_of_json company) in
          match (Option.bind company.name Cloud_wire.Name.of_string, Option.bind company.domain Cloud_wire.Domain.of_string) with
          | Some name, Some domain -> Ok (Company { name; domain })
          | None, _ | _, None -> Error "no company")
    in
    let* expires = require "expires" input.expires in
    let* by = Result.bind (require "by" input.by) handle in
    let* state =
      match given input.revoked with
      | None -> Ok Live
      | Some revoked ->
          let* revocation = Result.map_error (fun _ -> "no revoker") (Derived.Foreign.read Stored.Read.revocation_of_json revoked) in
          let* by = Result.bind (require "revoker" revocation.by) handle in
          let* at = require "revocation time" revocation.at in
          Ok (Revoked { by; at })
    in
    Ok ({ id; handle = who; name; role; scope; audience; expires; by; state }, hash)
  in
  Result.map_error (fun report -> `Invite (Unreadable report))
    (let* input = Result.map_error (fun _ -> "not an object") (Derived.read Stored.Read.of_json json) in
     let* invites = require "invites" input.invites in
     List.fold_left
       (fun book json -> Result.bind book (fun book -> Result.map (fun entry -> entry :: book) (entry json)))
       (Ok []) invites
     |> Result.map List.rev)

let read ~path =
  match Yojson.Safe.from_file path with
  | json -> of_json json
  | exception Sys_error _ -> Ok empty
  | exception Yojson.Json_error report -> Error (`Invite (Unreadable report))

let write ~path book =
  let temporary = path ^ ".tmp" in
  try
    let channel = open_out_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary in
    Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel (Yojson.Safe.to_string (to_json book)));
    Unix.chmod temporary 0o600;
    Sys.rename temporary path;
    Ok ()
  with Sys_error report | Unix.Unix_error (_, _, report) -> Error (`Invite (Unwritable { path; report }))
