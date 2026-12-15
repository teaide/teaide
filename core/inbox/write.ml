type event = Approve [@name "APPROVE"] | Request_changes [@name "REQUEST_CHANGES"] | Comment [@name "COMMENT"]
[@@deriving json] [@@compact_variants]
type t = { owner : string; repo : string; number : int; commit : string; event : event; body : string }
type error = Misshaped of string

let tool = "pull_request_review_write"

let of_ruling (snapshot : Protocol.pull_snapshot) (ruling : Protocol.pull_ruling) =
  let owner, repo =
    match String.index_opt snapshot.repository '/' with
    | Some slash -> (String.sub snapshot.repository 0 slash, String.sub snapshot.repository (slash + 1) (String.length snapshot.repository - slash - 1))
    | None -> (snapshot.repository, snapshot.repository)
  in
  let event, body = match ruling with Approve_pull -> (Approve, "") | Ask_changes { note } -> (Request_changes, note) | Comment_pull { note } -> (Comment, note) in
  { owner; repo; number = snapshot.number; commit = snapshot.revision; event; body }

let ruling write : Protocol.pull_ruling =
  match write.event with Approve -> Approve_pull | Request_changes -> Ask_changes { note = write.body } | Comment -> Comment_pull { note = write.body }

module Wire = struct
  open Jsonkit.Primitives

  type method_ = Create [@name "create"] [@@deriving json] [@@compact_variants]

  type t = {
    method_ : method_; [@key "method"]
    owner : string;
    repo : string;
    number : int; [@key "pullNumber"]
    commit : string; [@key "commitID"]
    event : event;
    body : string;
  }
  [@@deriving json]
end

let arguments write =
  (Wire.to_json
     { method_ = Create; owner = write.owner; repo = write.repo; number = write.number; commit = write.commit; event = write.event; body = write.body }
    :> Yojson.Safe.t)

let of_arguments json =
  match Derived.read Wire.of_json json with
  | Ok { method_ = Create; owner; repo; number; commit; event; body } -> Ok { owner; repo; number; commit; event; body }
  | Error _ -> Error (`Write (Misshaped (Yojson.Safe.to_string json)))
