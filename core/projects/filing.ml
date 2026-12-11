type t = General | Project of string | Clone of string
type refusal = Unfenced | Unreadable of string | Missing of string | Unknown_target of string

let read answer =
  let text json key = Option.bind (Yojson.Safe.Util.to_string_option (Yojson.Safe.Util.member key json)) (fun value -> match String.trim value with "" -> None | value -> Some value) in
  match Plan.fenced answer with
  | None -> Error (`Filing Unfenced)
  | Some block -> (
      match Yojson.Safe.from_string block with
      | exception Yojson.Json_error report -> Error (`Filing (Unreadable report))
      | `Assoc _ as json -> (
          match text json "chat" with
          | None -> Error (`Filing (Missing "chat"))
          | Some "general" -> Ok General
          | Some "project" -> Option.to_result ~none:(`Filing (Missing "project")) (Option.map (fun name -> Project name) (text json "project"))
          | Some "clone" -> Option.to_result ~none:(`Filing (Missing "url")) (Option.map (fun url -> Clone url) (text json "url"))
          | Some other -> Error (`Filing (Unknown_target other)))
      | _ -> Error (`Filing (Unreadable "not an object")))

let instructions known =
  String.concat "\n"
    ([
       "A person started a new chat in TeaIDE without choosing a project. Decide from their first message where the chat belongs.";
       "- A general question or a request that needs no project's files stays in General.";
       "- A message about one of the person's projects goes to that project. Use a name from the list below, or a folder the message gives.";
       "- A message that gives a git repository's link (https, ssh or a local path to a repository) to work on clones it as a new project.";
       "Never guess a project the message does not point to; when unsure, keep the chat in General.";
       "";
       "The person's projects on this machine:";
     ]
    @ (match known with [] -> [ "(none yet)" ] | _ :: _ -> List.map (fun (name, folder) -> "- " ^ name ^ " (" ^ folder ^ ")") known)
    @ [
        "";
        "Reply with one ```json block and nothing after it, one of";
        "{\"chat\": \"general\"}";
        "{\"chat\": \"project\", \"project\": \"a name from the list, or a folder\"}";
        "{\"chat\": \"clone\", \"url\": \"the repository's link\"}";
      ])

let clone_folder ~projects url =
  let trimmed = List.fold_left (fun url suffix -> Option.value ~default:url (Filename.chop_suffix_opt ~suffix url)) (String.trim url) [ "/"; ".git"; "/" ] in
  let last = List.nth_opt (List.rev (String.split_on_char '/' (String.map (function ':' -> '/' | c -> c) trimmed))) 0 in
  let name = match Option.value ~default:"" last with "" | "." | ".." -> "project" | name -> name in
  Filename.concat projects name

let projects_folder () =
  Option.value
    ~default:(Filename.concat (Option.value ~default:"/" (Sys.getenv_opt "HOME")) "Work")
    (Option.bind (Sys.getenv_opt "TEAIDE_PROJECTS") (function "" -> None | folder -> Some folder))

let landing ~general (decision : Protocol.filing_decision) =
  match decision with
  | Filed_project { folder } | Filed_cloned { folder; _ } -> folder
  | Filed_general | Filed_unresolved _ | Filing_failed _ -> general
