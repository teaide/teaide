type t =
  | Repository of { common : string; main : string option; name : string }
  | Folder of { path : string; name : string }
  | General of { path : string }

let of_folder ~general:scratch folder =
  let real path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path in
  let path = real folder in
  let directory = match Sys.is_directory path with true -> Some path | false -> None | exception Sys_error _ -> None in
  Option.to_result ~none:(`Project folder) directory
  |> Result.map (fun path ->
  match (path = real scratch, Git.answer path [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ]) with
  | true, _ -> General { path }
  | false, None -> Folder { path; name = Filename.basename path }
  | false, Some common ->
      let common = real (String.trim common) in
      let main = match Filename.basename common with ".git" -> Some (Filename.dirname common) | _ -> None in
      let name =
        Option.fold
          ~none:(Option.value ~default:(Filename.basename common) (Filename.chop_suffix_opt ~suffix:".git" (Filename.basename common)))
          ~some:Filename.basename main
      in
      Repository { common; main; name })

let key = function Repository { common; _ } -> common | Folder { path; _ } | General { path } -> path
let name = function Repository { name; _ } | Folder { name; _ } -> name | General _ -> "General"
let folder = function Repository { common; main; _ } -> Option.value ~default:common main | Folder { path; _ } | General { path } -> path

let checkouts =
  let listed = Latest.create () in
  function
  | Repository { common; _ } -> Latest.read listed common (fun () -> Checkout.listed common)
  | Folder { path; _ } | General { path } -> Lwt.return_ok [ Checkout.unversioned path ]

let kind : t -> Protocol.project_kind = function
  | Repository { common; _ } -> Repository_project { common }
  | Folder _ -> Folder_project
  | General _ -> General_project

let permitted ~general ~known place =
  let key folder = Option.map key (Result.to_option (of_folder ~general folder)) in
  match Scope.permitted ~known place with
  | Some covered -> Some covered
  | None -> Option.bind (key (Scope.path place)) (fun sought -> List.find_map (fun folder -> match key folder = Some sought with true -> Some place | false -> None) known)
