open Jsonkit.Primitives

type author = { handle : string; key : Key.Public.t }

type mismatch =
  | Hash_differs of { listed : Package.Hash.t; found : Package.Hash.t }
  | Forged
  | Author_differs of { app : string; sealed : string }
  | Not_the_authors_key of author

type t = Verified of author | Unknown_author of author | Unsigned | Mismatch of mismatch

let of_package authors ~listed package =
  let app = Package.app package in
  match (listed, Package.seal package) with
  | Some listed, _ when not (Package.Hash.equal listed (Package.hash package)) -> Mismatch (Hash_differs { listed; found = Package.hash package })
  | _, None -> Unsigned
  | _, Some seal when seal.author <> app.author -> Mismatch (Author_differs { app = app.author; sealed = seal.author })
  | _, Some seal ->
      let author = { handle = seal.author; key = seal.key } in
      Option.fold ~none:(Mismatch Forged)
        ~some:(fun _ ->
          match Authors.keys authors seal.author with
          | [] -> Unknown_author author
          | keys when List.exists (Key.Public.equal seal.key) keys -> Verified author
          | _ :: _ -> Mismatch (Not_the_authors_key author))
        (Key.verified seal.key seal.signature (Package.message package))

let sealed = function
  | Verified { handle; key } -> Protocol.Seal_verified { author = handle; key = Key.Public.to_string key }
  | Unknown_author { handle; key } -> Seal_unknown { author = handle; key = Key.Public.to_string key }
  | Unsigned | Mismatch _ -> Seal_none

let said = function
  | Verified { handle; _ } -> "verified: signed by " ^ handle ^ "'s key"
  | Unknown_author { handle; key } -> "signed by a key no store vouches for as " ^ handle ^ "'s (" ^ Key.Public.to_string key ^ ")"
  | Unsigned -> "unsigned"
  | Mismatch (Hash_differs { listed; found }) ->
      "refused: the store lists " ^ Package.Hash.to_string listed ^ ", and the package is " ^ Package.Hash.to_string found
  | Mismatch Forged -> "refused: its signature does not match its content"
  | Mismatch (Author_differs { app; sealed }) -> "refused: app.json names " ^ app ^ ", and the seal " ^ sealed
  | Mismatch (Not_the_authors_key { handle; key }) -> "refused: " ^ Key.Public.to_string key ^ " is not one of " ^ handle ^ "'s keys"

module Told = struct
  open Derived.Lenient

  type seal =
    | Verified [@name "verified"]
    | Unknown_author [@name "unknown_author"]
    | Unsigned [@name "unsigned"]
    | Refused [@name "refused"]
  [@@deriving json] [@@compact_variants]

  type t = {
    seal : seal;
    author : string option; [@option] [@drop_default]
    key : string option; [@option] [@drop_default]
    said : string option; [@option] [@drop_default]
  }
  [@@deriving json]
end

let told verdict : Told.t =
  let sealed seal { handle; key } : Told.t = { seal; author = Some handle; key = Some (Key.Public.to_string key); said = None } in
  match verdict with
  | Verified author -> sealed Verified author
  | Unknown_author author -> sealed Unknown_author author
  | Unsigned | Mismatch _ -> { seal = Unsigned; author = None; key = None; said = None }

let to_json verdict = (Told.to_json (told verdict) :> Yojson.Safe.t)

let of_json json =
  Option.bind (Result.to_option (Derived.read Told.of_json json)) (fun (told : Told.t) ->
      let author = Option.bind told.author (fun handle -> Option.map (fun key -> { handle; key }) (Option.bind told.key Key.Public.of_string)) in
      match told.seal with
      | Verified -> Option.map (fun author -> Verified author) author
      | Unknown_author -> Option.map (fun author -> Unknown_author author) author
      | Unsigned -> Some Unsigned
      | Refused -> None)
