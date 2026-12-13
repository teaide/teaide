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

type state = Live | Revoked of { by : Handle.t; at : float }
type t = { id : string; handle : Handle.t; name : string; role : Role.t; scope : Scope.t; expires : float; by : Handle.t; state : state }
type refusal = Unknown_invite | Expired_invite of t | Revoked_invite of t
type error = Unreadable of string | Unwritable of { path : string; report : string }
type book = (t * string) list

let empty = []
let hex text = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq text)))
let digest secret = Digestif.SHA256.(to_hex (digest_string secret))

let mint book ~now ~lifetime ~by ~handle ~name ~role ~scope ~entropy =
  let id = hex (String.sub entropy 0 8) and secret = hex (String.sub entropy 8 32) in
  let invite = { id; handle; name; role; scope; expires = now +. lifetime; by; state = Live } in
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

let to_json book =
  `Assoc
    [
      ( "invites",
        `List
          (List.map
             (fun (invite, hash) ->
               `Assoc
                 [
                   ("id", `String invite.id);
                   ("digest", `String hash);
                   ("handle", `String (Handle.to_string invite.handle));
                   ("name", `String invite.name);
                   ("role", `String (Role.to_string invite.role));
                   ("scope", `String (Scope.to_string invite.scope));
                   ("expires", `Float invite.expires);
                   ("by", `String (Handle.to_string invite.by));
                   ( "revoked",
                     match invite.state with
                     | Live -> `Null
                     | Revoked { by; at } -> `Assoc [ ("by", `String (Handle.to_string by)); ("at", `Float at) ] );
                 ])
             book) );
    ]

let of_json json =
  let open Yojson.Safe.Util in
  let entry json =
    let text name = match member name json with `String value -> Ok value | _ -> Error ("no " ^ name) in
    let number name = match member name json with `Float value -> Ok value | `Int value -> Ok (float_of_int value) | _ -> Error ("no " ^ name) in
    let handle name = Result.bind (text name) (fun found -> Result.map_error (fun (`Handle (Handle.Malformed found)) -> "not a handle: " ^ found) (Handle.of_string found)) in
    let open Result.Syntax in
    let* id = text "id" in
    let* hash = text "digest" in
    let* who = handle "handle" in
    let* name = text "name" in
    let* role = Result.bind (text "role") (fun found -> Result.map_error (fun (`Role (Role.Unknown found)) -> "not a role: " ^ found) (Role.of_string found)) in
    let* scope =
      match member "scope" json with
      | `Null -> Ok Scope.Project
      | `String found -> Result.map_error (fun (`Scope (Scope.Malformed found)) -> "not a scope: " ^ found) (Scope.of_string found)
      | _ -> Error "no scope"
    in
    let* expires = number "expires" in
    let* by = handle "by" in
    let* state =
      match member "revoked" json with
      | `Null -> Ok Live
      | revoked ->
          let* revoker = Result.bind (match member "by" revoked with `String value -> Ok value | _ -> Error "no revoker") (fun found -> Result.map_error (fun (`Handle (Handle.Malformed found)) -> "not a handle: " ^ found) (Handle.of_string found)) in
          let* at = match member "at" revoked with `Float value -> Ok value | `Int value -> Ok (float_of_int value) | _ -> Error "no revocation time" in
          Ok (Revoked { by = revoker; at })
    in
    Ok ({ id; handle = who; name; role; scope; expires; by; state }, hash)
  in
  match json with
  | `Assoc _ -> (
      match member "invites" json with
      | `List entries ->
          List.fold_left
            (fun book json -> Result.bind book (fun book -> Result.map (fun entry -> book @ [ entry ]) (Result.map_error (fun report -> `Invite (Unreadable report)) (entry json))))
            (Ok []) entries
      | _ -> Error (`Invite (Unreadable "no invites")))
  | _ -> Error (`Invite (Unreadable "not an object"))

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
