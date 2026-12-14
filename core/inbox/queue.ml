type ruled = { revision : string; ruling : Protocol.pull_ruling; by : Protocol.person_id; name : string; review : string }
type standing = Waiting | Ruled of ruled | Ended of Protocol.pull_ending
type item = { snapshot : Protocol.pull_snapshot; rulings : ruled list; ending : Protocol.pull_ending option }

module Pulls = Map.Make (String)

(** What the log said of each pull request; a ruling or an ending may arrive before any snapshot of it. *)
type entry = { known : Protocol.pull_snapshot option; given : ruled list; ended : Protocol.pull_ending option }

type t = entry Pulls.t

let empty = Pulls.empty

let order (snapshot : Protocol.pull_snapshot) = (snapshot.updated, snapshot.revision, snapshot)

let merge =
  let joined left right =
    let newer left right = if compare (order left) (order right) >= 0 then left else right in
    {
      known = (match (left.known, right.known) with Some l, Some r -> Some (newer l r) | Some only, None | None, Some only -> Some only | None, None -> None);
      given = List.sort_uniq compare (left.given @ right.given);
      ended = max left.ended right.ended;
    }
  in
  Pulls.union (fun _ left right -> Some (joined left right))

let one (Protocol.Pull_id pull) entry t = merge t (Pulls.singleton pull entry)
let add (snapshot : Protocol.pull_snapshot) t = one snapshot.pull { known = Some snapshot; given = []; ended = None } t
let rule pull ruled t = one pull { known = None; given = [ ruled ]; ended = None } t
let end_ pull ending t = one pull { known = None; given = []; ended = Some ending } t

let of_events events =
  List.fold_left
    (fun t (event : Protocol.event) ->
      match event.body with
      | Pull_landed { snapshot } -> add snapshot t
      | Pull_ruled { pull; revision; ruling; by; name; review } -> rule pull { revision; ruling; by; name; review } t
      | Pull_ended { pull; ending } -> end_ pull ending t
      | _ -> t)
    empty events

let item entry = Option.map (fun snapshot -> { snapshot; rulings = entry.given; ending = entry.ended }) entry.known
let items t = List.filter_map (fun (_, entry) -> item entry) (Pulls.bindings t)
let find t (Protocol.Pull_id pull) = Option.bind (Pulls.find_opt pull t) item

let standing item =
  let verdict (ruled : ruled) =
    ruled.revision = item.snapshot.revision && match ruled.ruling with Approve_pull | Ask_changes _ -> true | Comment_pull _ -> false
  in
  match (item.ending, List.rev (List.filter verdict item.rulings)) with
  | Some ending, _ -> Ended ending
  | None, latest :: _ -> Ruled latest
  | None, [] -> Waiting

let news t (snapshot : Protocol.pull_snapshot) =
  let (Protocol.Pull_id pull) = snapshot.pull in
  match Pulls.find_opt pull t with
  | Some { ended = Some _; _ } -> None
  | Some { known = Some known; _ } when compare (order known) (order snapshot) >= 0 -> None
  | Some _ | None -> Some snapshot

module Row = struct
  open Jsonkit.Primitives

  type vendor =
    | Claude_code [@name "claude_code"]
    | Codex [@name "codex"]
    | Cursor [@name "cursor"]
    | Copilot [@name "copilot"]
    | Devin [@name "devin"]
    | Other_bot [@name "other_bot"]
    | Human [@name "human"]
  [@@deriving json, jsonschema] [@@compact_variants]

  type standing =
    | Waiting [@name "waiting"]
    | Approved [@name "approved"]
    | Changes_requested [@name "changes_requested"]
    | Merged [@name "merged"]
    | Closed [@name "closed"]
  [@@deriving to_json] [@@compact_variants]

  type checks = { passed : int; failed : int; pending : int } [@@deriving to_json]
  type file = { path : string; additions : int; deletions : int } [@@deriving to_json]

  type t = {
    pull : string;
    repository : string;
    number : int;
    title : string;
    url : string;
    author : string;
    vendor : vendor;
    agent : string;
    signal : string;
    asked_by : string option;
    task : string option;
    task_link : string option;
    revision : string;
    standing : standing;
    ruled_by : string option;
    checks : checks;
    files : file list;
    additions : int;
    deletions : int;
    issues : int list;
  }
  [@@deriving to_json]
end

let row item : Row.t =
  let snapshot = item.snapshot in
  let (Protocol.Pull_id pull) = snapshot.pull in
  let counted state = List.length (List.filter (fun (check : Protocol.pull_check) -> check.state = state) snapshot.checks) in
  let summed count = List.fold_left (fun sum (file : Protocol.pull_file) -> sum + count file) 0 snapshot.files in
  let (standing : Row.standing), ruled_by =
    match standing item with
    | Waiting -> (Waiting, None)
    | Ruled { ruling = Approve_pull; name; _ } -> (Approved, Some name)
    | Ruled { ruling = Ask_changes _ | Comment_pull _; name; _ } -> (Changes_requested, Some name)
    | Ended Ended_merged -> (Merged, None)
    | Ended Ended_closed -> (Closed, None)
  in
  {
    pull;
    repository = snapshot.repository;
    number = snapshot.number;
    title = snapshot.title;
    url = snapshot.url;
    author = snapshot.author;
    vendor =
      (match snapshot.attribution.vendor with
      | Claude_code -> Claude_code
      | Codex -> Codex
      | Cursor -> Cursor
      | Copilot -> Copilot
      | Devin -> Devin
      | Other_bot -> Other_bot
      | Human -> Human);
    agent = Attribution.label snapshot.attribution.vendor;
    signal =
      (match snapshot.attribution.signal with
      | By_author { login } -> "opened by " ^ login
      | By_trailer { trailer } -> trailer
      | By_marker { marker } -> "the description says " ^ marker
      | By_check { app } -> "a check run by the app " ^ app
      | By_label { label } -> "the label " ^ label
      | By_branch { branch } -> "the branch " ^ branch);
    asked_by = snapshot.asked_by;
    task = snapshot.task;
    task_link = snapshot.task_link;
    revision = snapshot.revision;
    standing;
    ruled_by;
    checks = { passed = counted Check_passed; failed = counted Check_failed; pending = counted Check_pending };
    files = List.map (fun (file : Protocol.pull_file) : Row.file -> { path = file.path; additions = file.additions; deletions = file.deletions }) snapshot.files;
    additions = summed (fun file -> file.additions);
    deletions = summed (fun file -> file.deletions);
    issues = List.map (fun (issue : Protocol.linked_issue) -> issue.number) snapshot.issues;
  }
