module Branch = struct
  type t = string

  let of_string text =
    let name = String.trim text in
    let forbidden c = Char.code c < 0x20 || Char.code c = 0x7f || String.contains " ~^:?*[\\" c in
    let contains piece =
      let n = String.length piece in
      let rec at i = i + n <= String.length name && (String.sub name i n = piece || at (i + 1)) in
      at 0
    in
    let parts = String.split_on_char '/' name in
    match
      name = "" || name = "@" || name = "HEAD"
      || String.exists forbidden name
      || List.exists contains [ ".."; "@{"; "//" ]
      || String.starts_with ~prefix:"-" name
      || String.ends_with ~suffix:"." name
      || List.exists (fun part -> part = "" || String.starts_with ~prefix:"." part || String.ends_with ~suffix:".lock" part) parts
    with
    | true -> Error (`Branch text)
    | false -> Ok name

  let to_string t = t
end

type made = { path : string; branch : string; base : string; project : string; chat : Protocol.session_ref }
type owner = Persons | Made_for of made
type work = Open | Merged | Discarded
type changes = Clean | Uncommitted of int
type kept = Persons_worktree | Work_open | Has_changes of int
type removable = Removable of made [@@unboxed]
type verdict = Remove of removable | Keep of kept

let verdict owner work changes =
  match (owner, work, changes) with
  | Persons, _, _ -> Keep Persons_worktree
  | Made_for _, Open, _ -> Keep Work_open
  | Made_for _, (Merged | Discarded), Uncommitted files -> Keep (Has_changes files)
  | Made_for made, (Merged | Discarded), Clean -> Remove (Removable made)

let removing (Removable made) = made

let make ~home project ~chat ~base branch =
  match (project : Project.t) with
  | Folder _ | General _ -> Lwt.return_error (`Git (Project.folder project ^ " is not a git repository"))
  | Repository { common; name; _ } ->
      let path =
        List.fold_left Filename.concat home
          [ "worktrees"; name ^ "-" ^ String.sub (Digest.to_hex (Digest.string common)) 0 8; String.map (function '/' -> '-' | c -> c) branch ]
      in
      let remote =
        Lwt.map
          (fun remotes ->
            List.find_opt
              (fun remote -> remote <> "" && String.starts_with ~prefix:(remote ^ "/") base)
              (String.split_on_char '\n' (Result.value ~default:"" remotes)))
          (Git.run common [ "remote" ])
      in
      Lwt.bind remote (fun remote ->
          Lwt.bind
            (Option.fold ~none:(Lwt.return_ok "")
               ~some:(fun remote ->
                 let branch = String.sub base (String.length remote + 1) (String.length base - String.length remote - 1) in
                 Git.run common [ "fetch"; remote; "+refs/heads/" ^ branch ^ ":refs/remotes/" ^ remote ^ "/" ^ branch ])
               remote)
            (function
              | Error problem -> Lwt.return_error problem
              | Ok _ ->
                  Lwt.map
                    (Result.map (fun _ ->
                         let path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path in
                         { path; branch; base; project = common; chat }))
                    (Git.run common [ "worktree"; "add"; "-b"; branch; path; base ])))

let default_base project =
  match (project : Project.t) with
  | Folder _ | General _ -> Lwt.return_error (`Git (Project.folder project ^ " is not a git repository"))
  | Repository { common; _ } ->
      let rec first = function
        | [] -> Lwt.map (Result.map String.trim) (Git.run common [ "symbolic-ref"; "--short"; "HEAD" ])
        | (base, reference) :: rest ->
            Lwt.bind (Git.run common [ "rev-parse"; "--verify"; "--quiet"; reference ]) (function Ok _ -> Lwt.return_ok base | Error _ -> first rest)
      in
      Lwt.bind (Git.run common [ "symbolic-ref"; "--short"; "refs/remotes/origin/HEAD" ]) (function
        | Ok base -> Lwt.return_ok (String.trim base)
        | Error _ ->
            first
              [
                ("origin/main", "refs/remotes/origin/main");
                ("origin/master", "refs/remotes/origin/master");
                ("main", "refs/heads/main");
                ("master", "refs/heads/master");
              ])

let named project title =
  let words =
    List.filter (fun word -> word <> "")
      (String.split_on_char '-' (String.map (fun c -> match Char.lowercase_ascii c with ('a' .. 'z' | '0' .. '9') as c -> c | _ -> '-') title))
  in
  let slug =
    match
      List.fold_left
        (fun kept word ->
          match (kept, String.length kept + String.length word < 40) with
          | "", _ -> word
          | _, true -> kept ^ "-" ^ word
          | _, false -> kept)
        "" words
    with
    | "" -> "chat"
    | slug -> String.sub slug 0 (min 40 (String.length slug))
  in
  match (project : Project.t) with
  | Folder _ | General _ -> Lwt.return slug
  | Repository { common; _ } ->
      let rec free count =
        let name = match count with 1 -> slug | count -> slug ^ "-" ^ string_of_int count in
        match count >= 100 with
        | true -> Lwt.return name
        | false -> Lwt.bind (Git.run common [ "rev-parse"; "--verify"; "--quiet"; "refs/heads/" ^ name ]) (function Ok _ -> free (count + 1) | Error _ -> Lwt.return name)
      in
      free 1

let changes path =
  Lwt.map
    (Result.map (fun status ->
         match List.length (List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' status)) with 0 -> Clean | files -> Uncommitted files))
    (Git.run path [ "status"; "--porcelain"; "--untracked-files=all" ])

let work made = function
  | `Discarded -> Lwt.return Discarded
  | `Claimed_merged ->
      Lwt.map (function Ok _ -> Merged | Error (`Git _) -> Open) (Git.run made.project [ "merge-base"; "--is-ancestor"; made.branch; made.base ])

let remove (Removable made) =
  Lwt.bind (Git.run made.project [ "worktree"; "remove"; made.path ]) (function
    | Error problem -> Lwt.return_error problem
    | Ok _ -> Lwt.map (fun _ -> Ok made) (Git.run made.project [ "branch"; "-d"; made.branch ]))

let asked_away project owner path =
  Lwt.bind (Git.run (Project.folder project) [ "worktree"; "remove"; path ]) (function
    | Error problem -> Lwt.return_error problem
    | Ok _ -> (
        match owner with
        | Persons -> Lwt.return_ok ()
        | Made_for made -> Lwt.map (fun _ -> Ok ()) (Git.run made.project [ "branch"; "-d"; made.branch ])))

let owner_to_protocol : owner -> Protocol.checkout_owner = function
  | Persons -> Persons_checkout
  | Made_for { chat; base; branch; _ } -> Made_for_chat { chat; base; branch }

let made_to_json { path; branch; base; project; chat } =
  `Assoc
    [
      ("path", `String path);
      ("branch", `String branch);
      ("base", `String base);
      ("project", `String project);
      ("chat", Protocol.session_ref_to_json chat);
    ]

let made_of_json json =
  let text key = match Yojson.Safe.Util.member key json with `String value -> Some value | _ -> None in
  match (json, text "path", text "branch", text "base", text "project") with
  | `Assoc fields, Some path, Some branch, Some base, Some project ->
      Option.map
        (fun chat -> { path; branch; base; project; chat })
        (Result.to_option (Protocol.session_ref_of_json (Option.value ~default:`Null (List.assoc_opt "chat" fields))))
  | _ -> None
