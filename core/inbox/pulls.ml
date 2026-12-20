type identity = Owners_integration | Token of string
open Lwt.Syntax
open Jsonkit.Primitives

type t = {
  log : Log.t;
  session : Protocol.session_id;
  hub : Integration.Hub.t;
  lock : Lwt_mutex.t;
  mutable repository : string option;
  mutable me : string option;
  mutable passed : (int * string) list;  (** Pull requests read and left out, with their update time. *)
}

type error =
  | No_repository
  | Unreachable of { tool : string; report : string }
  | Unparsed of { number : int; part : string; found : string }

type refreshed = { repository : string; landed : Protocol.pull_id list; ended : Protocol.pull_id list }

let create log ~session hub = { log; session; hub; lock = Lwt_mutex.create (); repository = None; me = None; passed = [] }

module Wire = struct
  type pull_list = { owner : string; repo : string; state : string; per_page : int [@key "perPage"] } [@@deriving to_json]
  type inquire = { owner : string; repo : string; method_ : string [@key "method"]; pull_number : int [@key "pullNumber"] } [@@deriving to_json]
  type issue = { owner : string; repo : string; method_ : string [@key "method"]; issue_number : int } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type remote = { url : string option [@option] } [@@deriving of_json]
    type remotes = { remotes : remote list option [@option] } [@@deriving of_json]
    type person = { login : string option [@option] } [@@deriving of_json]
    type branch = { sha : string option [@option] } [@@deriving of_json]
    type pull = {
      number : int option; [@option]
      draft : bool option; [@option]
      updated_at : string option; [@option]
      head : branch option; [@option]
      body : string option; [@option]
      requested_reviewers : Derived.Foreign.t list option; [@option]
      merged : bool option; [@option]
      state : string option; [@option]
    }
    [@@deriving of_json]
    type issue = { title : string option [@option] } [@@deriving of_json]
    type review = { id : Derived.Foreign.t option; [@option] state : string option; [@option] user : person option [@option] } [@@deriving of_json]
  end
end

let read (t : t) ~tool arguments =
  Lwt.map
    (Result.map_error (fun error -> `Pulls (Unreachable { tool = "github." ^ tool; report = Yojson.Basic.to_string (Integration.Hub.error_to_json error) })))
    (Integration.Hub.call t.hub ~integration:"github" ~tool arguments)

let ( let** ) = Lwt_result.bind
let empty_arguments = (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t)

let pull_fields json =
  Option.value
    ~default:{ Wire.Read.number = None; draft = None; updated_at = None; head = None; body = None; requested_reviewers = None; merged = None; state = None }
    (Result.to_option (Derived.read Wire.Read.pull_of_json json))

let refresh (t : t) =
  let remembered fetch keep known =
    Option.fold
      ~none:
        (Lwt_result.map
           (fun found ->
             keep found;
             found)
           (fetch ()))
      ~some:Lwt.return_ok known
  in
  Lwt_mutex.with_lock t.lock (fun () ->
      let** repository =
        remembered
          (fun () ->
            let from_remote url =
             let marker = "github.com" in
             let rec at index =
               if index + String.length marker > String.length url then None
               else if String.sub url index (String.length marker) = marker then Some (String.sub url (index + String.length marker) (String.length url - index - String.length marker))
               else at (index + 1)
             in
             Option.bind (at 0) (fun rest ->
                 match List.filter (fun part -> part <> "") (String.split_on_char '/' (String.map (fun c -> if c = ':' then '/' else c) rest)) with
                 | owner :: name :: _ -> Some (owner ^ "/" ^ if String.ends_with ~suffix:".git" name then String.sub name 0 (String.length name - 4) else name)
                 | _ -> None)
           in
           Lwt.map
             (fun remotes ->
               Result.bind
                 (Result.map_error
                    (fun error -> `Pulls (Unreachable { tool = "git.git_remotes"; report = Yojson.Basic.to_string (Integration.Hub.error_to_json error) }))
                    remotes)
                 (fun answer ->
                   Option.to_result ~none:(`Pulls No_repository)
                     (match Derived.read Wire.Read.remotes_of_json answer with
                     | Ok { remotes = Some remotes } -> List.find_map (fun (remote : Wire.Read.remote) -> Option.bind remote.url from_remote) remotes
                     | Ok _ | Error _ -> None)))
             (Integration.Hub.call t.hub ~integration:"git" ~tool:"git_remotes" empty_arguments))
          (fun found -> t.repository <- Some found)
          t.repository
      in
      let** me =
        remembered
          (fun () -> Lwt_result.map (fun answer -> (match Derived.read Wire.Read.person_of_json answer with Ok { login } -> Option.value ~default:"" login | Error _ -> "")) (read t ~tool:"get_me" empty_arguments))
          (fun found -> t.me <- Some found)
          t.me
      in
      let owner, repo = match String.index_opt repository '/' with Some slash -> (String.sub repository 0 slash, String.sub repository (slash + 1) (String.length repository - slash - 1)) | None -> (repository, repository) in
      let inquire number method_ = read t ~tool:"pull_request_read" (Wire.inquire_to_json { owner; repo; method_; pull_number = number } :> Yojson.Safe.t) in
      let** listed = read t ~tool:"list_pull_requests" (Wire.pull_list_to_json { owner; repo; state = "open"; per_page = 100 } :> Yojson.Safe.t) in
      let opened =
        match listed with
        | `List pulls -> List.filter (fun (pull : Wire.Read.pull) -> pull.draft <> Some true) (List.map pull_fields pulls)
        | _ -> []
      in
      let queue = Queue.of_events (Log.since t.log 0) in
      let number (pull : Wire.Read.pull) = Option.value ~default:0 pull.number in
      let updated (pull : Wire.Read.pull) = Option.value ~default:"" pull.updated_at in
      let pulled (pull : Wire.Read.pull) =
        let known = Queue.find queue (Snapshot.key ~repository (number pull)) in
        let unchanged =
          match (known, Option.bind pull.head (fun head -> head.sha)) with
          | Some item, Some revision when revision = item.snapshot.revision && updated pull = item.snapshot.updated -> `Unchanged
          | None, _ when List.mem (number pull, updated pull) t.passed -> `Unchanged
          | (Some _ | None), _ -> `Changed
        in
        match unchanged with
        | `Unchanged -> Lwt.return_ok None
        | `Changed ->
            let method_ name = inquire (number pull) name in
            let** got = method_ "get" in
            let** files = method_ "get_files" in
            let** commits = method_ "get_commits" in
            let** checks = method_ "get_check_runs" in
            let** statuses = method_ "get_status" in
            let** threads = method_ "get_review_comments" in
            let details = pull_fields got in
            let* issues =
              Lwt_list.filter_map_s
                (fun issue ->
                  Lwt.map
                    (Result.fold ~error:(fun _ -> None) ~ok:(fun answer ->
                         match Derived.read Wire.Read.issue_of_json answer with
                         | Ok { title = Some title } -> Some ({ number = issue; title } : Protocol.linked_issue)
                         | Ok _ | Error _ -> None))
                    (read t ~tool:"issue_read" (Wire.issue_to_json { owner; repo; method_ = "get"; issue_number = issue } :> Yojson.Safe.t)))
                (Snapshot.linked (Option.value ~default:"" details.body))
            in
            let asked =
              let own reviewer =
                match Derived.Foreign.given reviewer with
                | `String name -> String.equal name me
                | _ -> (match Derived.Foreign.read Wire.Read.person_of_json reviewer with Ok { login } -> login = Some me | Error _ -> false)
              in
              match details.requested_reviewers with Some reviewers when List.exists own reviewers -> `Asks_me | _ -> `Asks_others
            in
            Lwt.return
              (Result.fold
                 ~error:(fun (`Snapshot (Snapshot.Misshaped { part; found })) -> Error (`Pulls (Unparsed { number = number pull; part; found })))
                 ~ok:(fun (snapshot : Protocol.pull_snapshot) ->
                   match (snapshot.attribution.vendor, known, asked) with
                   | (Claude_code | Codex | Cursor | Copilot | Devin), _, _ | (Human | Other_bot), Some _, _ | (Human | Other_bot), None, `Asks_me -> Ok (Some snapshot)
                   | (Human | Other_bot), None, `Asks_others ->
                       t.passed <- (number pull, updated pull) :: t.passed;
                       Ok None)
                 (Snapshot.parse ~repository { pull = got; files; commits; checks; statuses; threads; issues }))
      in
      let** snapshots =
        Lwt_list.fold_left_s (fun gathered pull -> match gathered with Error _ -> Lwt.return gathered | Ok found -> Lwt_result.map (fun more -> Option.to_list more @ found) (pulled pull)) (Ok []) opened
      in
      let queue = Queue.of_events (Log.since t.log 0) in
      let landed =
        List.filter_map
          (fun snapshot ->
            Option.map
              (fun (fresh : Protocol.pull_snapshot) ->
                ignore (Log.append t.log ~session:t.session (Pull_landed { snapshot = fresh }));
                fresh.pull)
              (Queue.news queue snapshot))
          (List.rev snapshots)
      in
      let still = List.map (fun pull -> Snapshot.key ~repository (number pull)) opened in
      let gone =
        List.filter
          (fun (item : Queue.item) -> item.snapshot.repository = repository && item.ending = None && not (List.mem item.snapshot.pull still))
          (Queue.items queue)
      in
      let* ended =
        Lwt_list.filter_map_s
          (fun (item : Queue.item) ->
            Lwt.map
              (Result.fold ~error:(fun _ -> None)
                 ~ok:(fun answer ->
                   Option.map
                     (fun ending ->
                       ignore (Log.append t.log ~session:t.session (Pull_ended { pull = item.snapshot.pull; ending }));
                       item.snapshot.pull)
                     (match pull_fields answer with
                     | { merged = Some true; _ } -> Some Protocol.Ended_merged
                     | { state = Some "closed"; _ } -> Some Protocol.Ended_closed
                     | _ -> None)))
              (inquire item.snapshot.number "get"))
          gone
      in
      Lwt.return_ok { repository; landed; ended })

let rule (t : t) ~by ~name ~identity pull ruling =
  match Queue.find (Queue.of_events (Log.since t.log 0)) pull with
  | None -> Lwt.return_error (Protocol.Pull_not_found { pull })
  | Some item -> (
      let standing =
        match Queue.standing item with
        | Ended ending -> Queue.Ended ending
        | Waiting | Ruled _ -> (
            match
              List.find_opt
                (fun (ruled : Queue.ruled) ->
                  ruled.by = by && ruled.revision = item.snapshot.revision && match ruled.ruling with Comment_pull _ -> false | Approve_pull | Ask_changes _ -> true)
                item.rulings
            with
            | Some ruled -> Queue.Ruled ruled
            | None -> Queue.Waiting)
      in
      match (standing, ruling) with
      | (Ended _ | Ruled _), _ -> Lwt.return_error (Protocol.Pull_settled { pull })
      | Waiting, (Protocol.Ask_changes { note } | Comment_pull { note }) when String.trim note = "" -> Lwt.return_error (Protocol.Pull_note_empty { pull })
      | Waiting, (Approve_pull | Ask_changes _ | Comment_pull _) -> (
          let write = Write.of_ruling item.snapshot ruling in
          let arguments = Write.arguments write in
          let* consent = Consent.ask t.log ~session:t.session (For_review pull) (Plain (Integration_call { integration = "github"; tool = Write.tool; arguments })) in
          match consent with
          | Declines -> Lwt.return_error (Protocol.Pull_declined { pull })
          | Agrees -> (
              let* written =
                match identity with
                | Owners_integration -> Integration.Hub.call t.hub ~integration:"github" ~tool:Write.tool arguments
                | Token token -> Integration.Hub.call_as t.hub ~integration:"github" ~secret:("GITHUB_PERSONAL_ACCESS_TOKEN", token) ~tool:Write.tool arguments
              in
              match written with
              | Error error -> Lwt.return_error (Protocol.Pull_unwritten { pull; report = Yojson.Basic.to_string (Integration.Hub.error_to_json error) })
              | Ok answer ->
                  let review =
                    match Derived.read Wire.Read.review_of_json answer with
                    | Error _ -> ""
                    | Ok { id; state; user } ->
                        let label =
                          match id with
                          | Some (Derived.Foreign.Foreign (`Int id)) -> string_of_int id
                          | Some (Derived.Foreign.Foreign (`String id)) -> id
                          | _ -> Option.value ~default:"" state
                        in
                        label ^ Option.fold ~none:"" ~some:(fun login -> " by " ^ login) (Option.bind user (fun user -> user.login))
                  in
                  ignore (Log.append t.log ~session:t.session (Pull_ruled { pull; revision = item.snapshot.revision; ruling = Write.ruling write; by; name; review }));
                  Lwt.return_ok ())))

type wanted =
  | Waiting [@name "waiting"]
  | Approved [@name "approved"]
  | Changes_requested [@name "changes_requested"]
  | Merged [@name "merged"]
  | Closed [@name "closed"]
  | All [@name "all"]
[@@deriving json, jsonschema] [@@compact_variants]

type listing = {
  vendor : Queue.Row.vendor option; [@option] [@description "Only this vendor's pull requests."]
  standing : wanted option; [@option] [@description "waiting, approved, changes_requested, merged, closed or all."]
}
[@@deriving json, jsonschema]

type listed = { pulls : Queue.Row.t list } [@@deriving to_json]
type read_now = { repository : string; landed : string list; ended : string list } [@@deriving to_json]

(** Why a refresh read nothing, as a caller reads it. *)
type unread = {
  code : string;
  why : string option; [@option] [@drop_default]
  tool : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
  number : int option; [@option] [@drop_default]
  part : string option; [@option] [@drop_default]
  found : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let host (t : t) =
  let pulls { vendor; standing } ~given:_ =
    let stands : Queue.Row.standing option =
      match standing with
      | None | Some Waiting -> Some Waiting
      | Some Approved -> Some Approved
      | Some Changes_requested -> Some Changes_requested
      | Some Merged -> Some Merged
      | Some Closed -> Some Closed
      | Some All -> None
    in
    let fits wanted found = Option.fold ~none:true ~some:(fun wanted -> wanted = found) wanted in
    Lwt.return_ok
      (listed_to_json
         {
           pulls =
             List.filter
               (fun (row : Queue.Row.t) -> fits vendor row.vendor && fits stands row.standing)
               (List.map Queue.row (Queue.items (Queue.of_events (Log.since t.log 0))));
         }
        :> Yojson.Safe.t)
  in
  let refreshing () ~given:_ =
    let unread code = { code; why = None; tool = None; report = None; number = None; part = None; found = None } in
    Lwt.map
      (Result.fold
         ~ok:(fun ({ repository; landed; ended } : refreshed) ->
           let ids = List.map (fun (Protocol.Pull_id id) -> id) in
           Ok (read_now_to_json { repository; landed = ids landed; ended = ids ended } :> Yojson.Safe.t))
         ~error:(fun (`Pulls error) ->
           Error
             (unread_to_json
                (match error with
                | No_repository -> { (unread "no_repository") with why = Some "the project has no github.com remote" }
                | Unreachable { tool; report } -> { (unread "unreachable") with tool = Some tool; report = Some report }
                | Unparsed { number; part; found } -> { (unread "unparsed") with number = Some number; part = Some part; found = Some found })
               :> Yojson.Safe.t)))
      (refresh t)
  in
  Integration.Hub.host t.hub ~name:"queue" ~title:"Review queue" ~category:"TeaIDE"
    ~changed:(fun () -> Lwt.map ignore (Log.after t.log (Log.last t.log)))
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"pulls"
        ~about:
          "The pull requests in the review queue, from any agent or person: {pulls: [{pull, repository, number, title, url, author, vendor, agent, \
           signal, asked_by, task, task_link, revision, standing, ruled_by, checks: {passed, failed, pending}, files, additions, deletions, issues}]}. \
           vendor is claude_code, codex, cursor, copilot, devin, other_bot or human; standing is waiting (the default), approved, changes_requested, \
           merged, closed or all."
        Reads
        { schema = listing_jsonschema; of_json = listing_of_json }
        pulls;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"refresh"
        ~about:"Reads the open pull requests of the project's GitHub repository now and lands new ones in the review queue: {repository, landed, ended}." Reads
        Derived.nothing refreshing;
    ]

let run (t : t) =
  let every = Option.value ~default:120. (Option.bind (Sys.getenv_opt "TEAIDE_QUEUE_EVERY") float_of_string_opt) in
  let rec loop () =
    let* refreshed = refresh t in
    let* () =
      Lwt_unix.sleep
        (match refreshed with
        | Ok _ | Error (`Pulls No_repository) -> every
        | Error (`Pulls (Unreachable _ | Unparsed _)) -> Float.min every 5.)
    in
    loop ()
  in
  let* () = Integration.Hub.connected t.hub in
  loop ()
