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

let row item =
  let snapshot = item.snapshot in
  let (Protocol.Pull_id pull) = snapshot.pull in
  let optional = Option.fold ~none:`Null ~some:(fun text -> `String text) in
  let counted state = `Int (List.length (List.filter (fun (check : Protocol.pull_check) -> check.state = state) snapshot.checks)) in
  let standing, ruled_by =
    match standing item with
    | Waiting -> ("waiting", `Null)
    | Ruled { ruling = Approve_pull; name; _ } -> ("approved", `String name)
    | Ruled { ruling = Ask_changes _ | Comment_pull _; name; _ } -> ("changes_requested", `String name)
    | Ended Ended_merged -> ("merged", `Null)
    | Ended Ended_closed -> ("closed", `Null)
  in
  let said : Protocol.signal -> string = function
    | By_author { login } -> "opened by " ^ login
    | By_trailer { trailer } -> trailer
    | By_marker { marker } -> "the description says " ^ marker
    | By_check { app } -> "a check run by the app " ^ app
    | By_label { label } -> "the label " ^ label
    | By_branch { branch } -> "the branch " ^ branch
  in
  `Assoc
    [
      ("pull", `String pull);
      ("repository", `String snapshot.repository);
      ("number", `Int snapshot.number);
      ("title", `String snapshot.title);
      ("url", `String snapshot.url);
      ("author", `String snapshot.author);
      ("vendor", Yojson.Safe.Util.member "tag" (Protocol.vendor_to_json snapshot.attribution.vendor));
      ("agent", `String (Attribution.label snapshot.attribution.vendor));
      ("signal", `String (said snapshot.attribution.signal));
      ("asked_by", optional snapshot.asked_by);
      ("task", optional snapshot.task);
      ("task_link", optional snapshot.task_link);
      ("revision", `String snapshot.revision);
      ("standing", `String standing);
      ("ruled_by", ruled_by);
      ("checks", `Assoc [ ("passed", counted Check_passed); ("failed", counted Check_failed); ("pending", counted Check_pending) ]);
      ( "files",
        `List
          (List.map
             (fun (file : Protocol.pull_file) -> `Assoc [ ("path", `String file.path); ("additions", `Int file.additions); ("deletions", `Int file.deletions) ])
             snapshot.files) );
      ("additions", `Int (List.fold_left (fun sum (file : Protocol.pull_file) -> sum + file.additions) 0 snapshot.files));
      ("deletions", `Int (List.fold_left (fun sum (file : Protocol.pull_file) -> sum + file.deletions) 0 snapshot.files));
      ("issues", `List (List.map (fun (issue : Protocol.linked_issue) -> `Int issue.number) snapshot.issues));
    ]
