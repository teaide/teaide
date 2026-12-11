type destination = Named of string | Folder of Scope.place
type work = New_work | Same_work

type t =
  | Find of { name : string; under : Scope.place option }
  | Listing of Scope.place
  | Run of string
  | Open of Scope.place
  | Clone of { url : string; into : Scope.place }
  | Ask of string
  | Move of destination
  | Work of work

type error = Missing of string | Outside of string | Not_a_folder of string | Not_a_name of string | Not_a_lookup of string | Not_a_work of string

let clone_folder ~projects url =
  let trimmed = List.fold_left (fun url suffix -> Option.value ~default:url (Filename.chop_suffix_opt ~suffix url)) (String.trim url) [ "/"; ".git"; "/" ] in
  let last = List.nth_opt (List.rev (String.split_on_char '/' (String.map (function ':' -> '/' | c -> c) trimmed))) 0 in
  Filename.concat projects (match Option.value ~default:"" last with "" | "." | ".." -> "project" | name -> name)

let read scope ~projects ~tool arguments =
  let text key =
    match arguments with
    | `Assoc fields -> (match List.assoc_opt key fields with Some (`String value) when String.trim value <> "" -> Some (String.trim value) | _ -> None)
    | _ -> None
  in
  let needed key = Option.to_result ~none:(Missing key) (text key) in
  let placed words = Option.to_result ~none:(Outside words) (Scope.place scope words) in
  let folder words =
    Result.bind (placed words) (fun place ->
        match Sys.is_directory (Scope.path place) with
        | true -> Ok place
        | false | (exception Sys_error _) -> Error (Not_a_folder words))
  in
  match tool with
  | "find_project" ->
      Result.bind (needed "name") (fun name ->
          match (String.contains name '/', text "under") with
          | true, _ -> Error (Not_a_name name)
          | false, None -> Ok (Find { name; under = None })
          | false, Some under -> Result.map (fun under -> Find { name; under = Some under }) (folder under))
  | "folders" -> Result.map (fun place -> Listing place) (placed (Option.value ~default:"~" (text "path")))
  | "command" -> Result.map (fun line -> Run line) (needed "line")
  | "ask_person" -> Result.map (fun question -> Ask question) (needed "question")
  | "move_chat" ->
      Result.bind (needed "project") (fun project ->
          match String.contains project '/' || String.starts_with ~prefix:"~" project with
          | true -> Result.map (fun place -> Move (Folder place)) (folder project)
          | false -> Ok (Move (Named project)))
  | "start_work" -> (
      match text "work" with
      | None | Some "new" -> Ok (Work New_work)
      | Some "same" -> Ok (Work Same_work)
      | Some other -> Error (Not_a_work other))
  | "open_project" -> Result.bind (needed "path") (fun path -> Result.map (fun place -> Open place) (folder path))
  | "open" ->
      Option.fold (text "host")
        ~none:(Result.bind (needed "folder") (fun path -> Result.map (fun place -> Open place) (folder path)))
        ~some:(fun _ -> Error (Not_a_lookup "open"))
  | "clone_project" ->
      Result.bind (needed "url") (fun url ->
          let reached =
            match scope with
            | Person _ -> Ok url
            | Scratch _ ->
                let local = match String.starts_with ~prefix:"file://" url with true -> String.sub url 7 (String.length url - 7) | false -> url in
                Result.map (fun _ -> url) (placed local)
          in
          Result.bind reached (fun url -> Result.map (fun into -> Clone { url; into }) (placed (clone_folder ~projects url))))
  | other -> Error (Not_a_lookup other)

let projects () =
  Option.value
    ~default:(Filename.concat (Option.value ~default:"/" (Sys.getenv_opt "HOME")) "Work")
    (Option.bind (Sys.getenv_opt "TEAIDE_PROJECTS") (function "" -> None | folder -> Some folder))
