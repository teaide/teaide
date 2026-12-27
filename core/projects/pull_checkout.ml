type error =
  | Not_a_repository of string
  | Another_repository of { wanted : string; remotes : string list }
  | Git_failed of string

type source = { remote : string; repository : Pull_link.Repository.t; number : int }
type commits = { from : string; commit : string }

let explained = function
  | Not_a_repository folder -> folder ^ " is not a git repository."
  | Another_repository { wanted; remotes } ->
      "This project is not a clone of " ^ wanted ^ ": its remotes lead to "
      ^ (match remotes with [] -> "no GitHub repository" | remotes -> String.concat ", " remotes)
      ^ ". Open the project the pull request belongs to, or add its repository as a git remote."
  | Git_failed report -> report

let within project work =
  match (project : Project.t) with
  | Folder _ | General _ -> Lwt.return_error (`Pull_checkout (Not_a_repository (Project.folder project)))
  | Repository { common; _ } ->
      work (fun arguments -> Lwt.map (Result.map_error (fun (`Git report) -> `Pull_checkout (Git_failed report))) (Git.run common arguments))

let source project link =
  within project (fun git ->
      Lwt.map
        (fun listed ->
          Result.bind listed (fun listed ->
              let remotes =
                List.filter_map
                  (fun line ->
                    match String.split_on_char '\t' line with
                    | [ remote; address ] when String.ends_with ~suffix:" (fetch)" address ->
                        Option.map (fun repository -> (remote, repository)) (Pull_link.Repository.of_remote (String.sub address 0 (String.length address - String.length " (fetch)")))
                    | _ -> None)
                  (String.split_on_char '\n' listed)
              in
              let known = List.map (fun (_, repository) -> Pull_link.Repository.path repository) remotes in
              match (link : Pull_link.t) with
              | Numbered number ->
                  let main = List.find_map (fun wanted -> List.find_opt (fun (remote, _) -> String.equal remote wanted) remotes) [ "upstream"; "origin" ] in
                  Option.fold
                    ~none:(Error (`Pull_checkout (Another_repository { wanted = "a GitHub repository"; remotes = known })))
                    ~some:(fun (remote, repository) -> Ok { remote; repository; number })
                    (match (main, remotes) with Some main, _ -> Some main | None, first :: _ -> Some first | None, [] -> None)
              | Linked { repository; number } ->
                  let leading wanted = List.find_opt (fun (_, theirs) -> Pull_link.Repository.same repository theirs = wanted) remotes in
                  Option.fold
                    ~none:(Error (`Pull_checkout (Another_repository { wanted = Pull_link.Repository.path repository; remotes = known })))
                    ~some:(fun (remote, _) -> Ok { remote; repository; number })
                    (match leading `Same with Some found -> Some found | None -> leading `Same_by_alias)))
        (git [ "remote"; "-v" ]))

let fetched project { remote; number; _ } ~base_commit =
  let ( let** ) = Lwt_result.bind in
  let kept part = Printf.sprintf "refs/teaide/pull/%d/%s" number part in
  within project (fun git ->
      let** _ =
        git
          [
            "fetch"; "--no-tags"; "--no-write-fetch-head"; "--"; remote; Printf.sprintf "+refs/pull/%d/head:%s" number (kept "head"); Printf.sprintf "+%s:%s" base_commit (kept "base");
          ]
      in
      let** commit = git [ "rev-parse"; "--verify"; kept "head" ^ "^{commit}" ] in
      let commit = String.trim commit in
      Lwt_result.map (fun from -> { from = String.trim from; commit }) (git [ "merge-base"; kept "base"; commit ]))

let advanced ~folder ~from ~into =
  Lwt.bind (Git.run folder [ "rev-parse"; "HEAD" ]) (function
    | Ok at when String.equal (String.trim at) from -> Lwt.map (fun merged -> Option.map ignore (Result.to_option merged)) (Git.run folder [ "merge"; "--ff-only"; into ])
    | Ok _ | Error _ -> Lwt.return_none)

let places project { from; commit } path =
  Lwt.map
    (fun diff -> Pull_places.of_diff (Result.value ~default:"" diff))
    (Git.run (Project.folder project) [ "diff"; "--no-ext-diff"; "--no-textconv"; "--no-renames"; "--no-color"; "--unified=3"; from; commit; "--"; ":(literal,top)" ^ path ])
