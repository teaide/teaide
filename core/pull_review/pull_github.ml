open Jsonkit.Primitives

type error = Not_installed | Refused of string
type told = { title : string; author : string; base : string; head : string; base_commit : string; url : string; checks : Protocol.pull_checks }

let explained = function
  | Not_installed -> "GitHub's program gh is not installed on this computer. Install it from cli.github.com, then sign in with gh auth login."
  | Refused said -> said

module Read = struct
  open Derived.Lenient

  type person = { login : string } [@@deriving of_json]
  type check = { conclusion : string option; [@option] state : string option; [@option] status : string option [@option] } [@@deriving of_json]

  type pull = {
    title : string;
    author : person;
    base : string; [@key "baseRefName"]
    head : string; [@key "headRefName"]
    base_commit : string; [@key "baseRefOid"]
    url : string;
    checks : check list option; [@key "statusCheckRollup"] [@option]
  }
  [@@deriving of_json]

  type page = { html_url : string } [@@deriving of_json]
end

module Post = struct
  type event = Approve [@name "APPROVE"] | Request_changes [@name "REQUEST_CHANGES"] | Comment [@name "COMMENT"] [@@deriving to_json] [@@compact_variants]
  type side = Left [@name "LEFT"] | Right [@name "RIGHT"] [@@deriving to_json] [@@compact_variants]
  type comment = { path : string; line : int; side : side; body : string } [@@deriving to_json]
  type t = { commit_id : string; event : event; body : string; comments : comment list } [@@deriving to_json]
end

(** A state of a check, whichever of GitHub's two kinds of check it is of. *)
type state =
  | Success [@name "SUCCESS"]
  | Neutral [@name "NEUTRAL"]
  | Skipped [@name "SKIPPED"]
  | Failure [@name "FAILURE"]
  | Error_ [@name "ERROR"]
  | Cancelled [@name "CANCELLED"]
  | Timed_out [@name "TIMED_OUT"]
  | Action_required [@name "ACTION_REQUIRED"]
  | Startup_failure [@name "STARTUP_FAILURE"]
[@@deriving of_json] [@@compact_variants]

let checks states : Protocol.pull_checks =
  let failed, running =
    List.fold_left
      (fun (failed, running) state ->
        match Derived.read state_of_json (`String state) with
        | Ok (Success | Neutral | Skipped) -> (failed, running)
        | Ok (Failure | Error_ | Cancelled | Timed_out | Action_required | Startup_failure) -> (failed + 1, running)
        | Error _ -> (failed, running + 1))
      (0, 0) states
  in
  match (states, failed, running) with
  | [], _, _ -> Checks_none
  | _ :: _, 0, 0 -> Checks_pass
  | _ :: _, 0, _ -> Checks_running
  | _ :: _, failed, _ -> Checks_fail { count = failed }

let gh ?(input = "") arguments =
  let program =
    List.find_map
      (fun folder ->
        let path = Filename.concat folder "gh" in
        match (Filename.is_relative folder, Unix.access path [ X_OK ]) with false, () -> Some path | true, () -> None | exception Unix.Unix_error _ -> None)
      (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
  in
  Option.fold
    ~none:(Lwt.return_error (`Github Not_installed))
    ~some:(fun program ->
      let environment = Array.append (Unix.environment ()) [| "GH_PROMPT_DISABLED=1"; "GH_NO_UPDATE_NOTIFIER=1"; "NO_COLOR=1" |] in
      Lwt.catch
        (fun () ->
          Children.within ~limit:(Duration.of_seconds 60.) ~cwd:(Filename.get_temp_dir_name ()) ~env:environment
            (program, Array.of_list ("gh" :: arguments))
            (fun process ->
              let written = Lwt.catch (fun () -> Lwt.bind (Lwt_io.write process#stdin input) (fun () -> Lwt_io.close process#stdin)) (fun _ -> Lwt.return_unit) in
              Lwt.bind
                (Lwt.both written (Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr)))
                (fun ((), (out, err)) ->
                  Lwt.map
                    (function
                      | Unix.WEXITED 0 -> Ok out
                      | WEXITED _ | WSIGNALED _ | WSTOPPED _ ->
                          Error (`Github (Refused (match (String.trim err, String.trim out) with "", "" -> "gh stopped without a word." | "", said | said, _ -> said))))
                    process#status)))
        (function Lwt.Canceled as stopped -> Lwt.fail stopped | problem -> Lwt.return_error (`Github (Refused (Printexc.to_string problem)))))
    program

let unread = `Github (Refused "gh answered something TeaIDE could not read.")

let told repository number =
  Lwt.map
    (fun answer ->
      Result.bind answer (fun out ->
          Result.fold
            ~error:(fun (`Derived _) -> Error unread)
            ~ok:(fun ({ title; author; base; head; base_commit; url; checks = found } : Read.pull) ->
              Ok
                {
                  title;
                  author = author.login;
                  base;
                  head;
                  base_commit;
                  url;
                  checks =
                    checks
                      (List.map
                         (fun (check : Read.check) ->
                           Option.value ~default:"" (List.find_map (fun said -> Option.bind said (function "" -> None | said -> Some said)) [ check.conclusion; check.state; check.status ]))
                         (Option.value ~default:[] found));
                })
            (Derived.parsed Read.pull_of_json out)))
    (gh
       [ "pr"; "view"; string_of_int number; "-R"; Pull_link.Repository.full repository; "--json"; "title,author,baseRefName,headRefName,baseRefOid,url,statusCheckRollup" ])

let posted outgoing =
  Post.to_json
    {
      commit_id = (Pull_review.Outgoing.pull outgoing).commit;
      event = (match Pull_review.Outgoing.answer outgoing with Review_approve -> Approve | Review_changes -> Request_changes | Review_comment -> Comment);
      body = Pull_review.Outgoing.words outgoing;
      comments =
        List.map
          (fun (remark : Protocol.review_remark) : Post.comment ->
            let side, line = match remark.line with Old_line { line } -> (Post.Left, line) | New_line { line } -> (Post.Right, line) in
            { path = remark.path; line; side; body = remark.text })
          (Pull_review.Outgoing.remarks outgoing);
    }

let sent outgoing =
  let pull = Pull_review.Outgoing.pull outgoing in
  Lwt.map
    (fun answer -> Result.bind answer (fun out -> Result.fold ~error:(fun (`Derived _) -> Error unread) ~ok:(fun ({ html_url } : Read.page) -> Ok html_url) (Derived.parsed Read.page_of_json out)))
    (gh
       ~input:(Yojson.Basic.to_string (posted outgoing))
       [ "api"; "--hostname"; pull.host; "--method"; "POST"; Printf.sprintf "repos/%s/pulls/%d/reviews" pull.repository pull.number; "--input"; "-" ])
