type scope = Always | Within of string | Globs of Glob.t * Glob.t list | On_request of string
type t = { path : string; scope : scope; body : string }
type reason = Always_applies | Inside of { touched : string; directory : string } | Touches of { touched : string; glob : Glob.t } | Listed
type applied = { rule : t; reason : reason; fit : Protocol.fit; text : string }

let cap = 16_384

let read ~path text =
  let lines =
    List.map
      (fun line -> match String.ends_with ~suffix:"\r" line with true -> String.sub line 0 (String.length line - 1) | false -> line)
      (String.split_on_char '\n' text)
  in
  let front, rest =
    match lines with
    | first :: more when String.trim first = "---" ->
        let rec split before = function
          | [] -> ([], lines)
          | line :: after when String.trim line = "---" -> (List.rev before, after)
          | line :: after -> split (line :: before) after
        in
        split [] more
    | _ -> ([], lines)
  in
  let unquoted value =
    let value = String.trim value in
    match String.length value with
    | n when n >= 2 && (value.[0] = '"' || value.[0] = '\'') && value.[n - 1] = value.[0] -> String.sub value 1 (n - 2)
    | _ -> value
  in
  let meta =
    List.rev
      (List.fold_left
         (fun pairs line ->
           match (String.trim line, pairs) with
           | item, (key, values) :: older when String.starts_with ~prefix:"- " item ->
               (key, values @ [ unquoted (String.sub item 2 (String.length item - 2)) ]) :: older
           | entry, _ ->
               Option.fold ~none:pairs
                 ~some:(fun colon ->
                   let key = String.trim (String.sub entry 0 colon)
                   and value = String.trim (String.sub entry (colon + 1) (String.length entry - colon - 1)) in
                   let values =
                     match value with
                     | "" -> []
                     | flow when String.starts_with ~prefix:"[" flow && String.ends_with ~suffix:"]" flow ->
                         List.map unquoted (String.split_on_char ',' (String.sub flow 1 (String.length flow - 2)))
                     | plain -> List.map unquoted (String.split_on_char ',' plain)
                   in
                   (key, List.filter (fun value -> value <> "") values) :: pairs)
                 (String.index_opt entry ':'))
         [] front)
  in
  let values key = Option.value ~default:[] (List.assoc_opt key meta) in
  let scope =
    match (Filename.basename path, Filename.dirname path, values "alwaysApply", List.filter_map (fun glob -> Result.to_option (Glob.parse glob)) (values "globs"), values "description") with
    | "AGENTS.md", ".", _, _, _ -> Always
    | "AGENTS.md", directory, _, _, _ -> Within directory
    | _, _, [ "true" ], _, _ -> Always
    | _, _, _, glob :: globs, _ -> Globs (glob, globs)
    | _, _, _, [], (_ :: _ as description) -> On_request (String.concat ", " description)
    | _, _, _, [], [] -> Always
  in
  { path; scope; body = String.trim (String.concat "\n" rest) }

let readable ~project relative =
  match In_channel.with_open_bin (Filename.concat project relative) In_channel.input_all with
  | exception Sys_error _ -> None
  | text -> Some (read ~path:relative text)

let rule_files ~project =
  let folder = List.fold_left Filename.concat ".teaide" [ "rules" ] in
  match Sys.readdir (Filename.concat project folder) with
  | exception Sys_error _ -> []
  | names ->
      List.map (Filename.concat folder) (List.sort compare (List.filter (fun name -> Filename.check_suffix name ".md") (Array.to_list names)))

let distinct paths = List.fold_left (fun kept path -> match List.mem path kept with true -> kept | false -> kept @ [ path ]) [] paths

let found ~project ~touching =
  let rec ancestors = function "." | "/" | "" -> [] | directory -> directory :: ancestors (Filename.dirname directory) in
  let inside path = Filename.is_relative path && not (List.mem ".." (String.split_on_char '/' path)) in
  let nested = List.concat_map (fun path -> List.rev (ancestors (Filename.dirname path))) (List.filter inside touching) in
  List.filter_map (readable ~project)
    (distinct (("AGENTS.md" :: List.map (fun directory -> Filename.concat directory "AGENTS.md") nested) @ rule_files ~project))

let everywhere ~project =
  let skipped name = String.starts_with ~prefix:"." name || List.mem name [ "node_modules"; "_build"; "_opam"; "target"; "dist"; "build" ] in
  let folder path = match Sys.is_directory (Filename.concat project path) with exception Sys_error _ -> `File | true -> `Folder | false -> `File in
  let rec walk relative (seen, found) =
    match (seen >= 4000, match Sys.readdir (Filename.concat project relative) with exception Sys_error _ -> [||] | names -> names) with
    | true, _ -> (seen, found)
    | false, names ->
        Array.sort compare names;
        Array.fold_left
          (fun (seen, found) name ->
            let child = match relative with "." -> name | _ -> Filename.concat relative name in
            match (name, folder child) with
            | "AGENTS.md", `File -> (seen, found @ [ child ])
            | _, `Folder when not (skipped name) -> walk child (seen + 1, found)
            | _, (`Folder | `File) -> (seen, found))
          (seen, found) names
  in
  List.filter_map (readable ~project) (distinct (snd (walk "." (0, [])) @ rule_files ~project))

let applying ~cap ~touching rules =
  let under directory path = String.starts_with ~prefix:(directory ^ "/") path in
  let reasoned =
    List.filter_map
      (fun rule ->
        Option.map
          (fun reason -> (rule, reason))
          (match rule.scope with
          | Always -> Some Always_applies
          | Within directory ->
              List.find_map
                (fun touched -> match under directory touched with true -> Some (Inside { touched; directory }) | false -> None)
                touching
          | Globs (first, rest) ->
              List.find_map
                (fun touched ->
                  List.find_map
                    (fun glob -> match Glob.test glob touched with `Match -> Some (Touches { touched; glob }) | `Miss -> None)
                    (first :: rest))
                touching
          | On_request _ -> Some Listed))
      rules
  in
  let rank (rule, _) =
    match rule.scope with
    | Always when rule.path = "AGENTS.md" -> (0, 0, rule.path)
    | Always -> (1, 0, rule.path)
    | Within directory -> (2, List.length (String.split_on_char '/' directory), rule.path)
    | Globs _ -> (3, 0, rule.path)
    | On_request _ -> (4, 0, rule.path)
  in
  let _, _, kept =
    List.fold_left
      (fun (room, bodies, kept) (rule, reason) ->
        let whole = match rule.scope with On_request description -> description | Always | Within _ | Globs _ -> rule.body in
        match (List.mem (String.trim whole) bodies, List.exists (fun applied -> applied.rule.path = rule.path) kept) with
        | true, _ | _, true -> (room, bodies, kept)
        | false, false ->
            let text, fit = Clip.cut ~room whole in
            (room - String.length text, String.trim whole :: bodies, { rule; reason; fit; text } :: kept))
      (cap, [], [])
      (List.rev (List.stable_sort (fun a b -> compare (rank a) (rank b)) reasoned))
  in
  kept

let prompt applied =
  let quoted text = String.concat "&quot;" (String.split_on_char '"' text) in
  match List.filter (fun applied -> match applied.fit with Protocol.Left_out -> false | Whole | Clipped _ -> true) applied with
  | [] -> ""
  | shown ->
      String.concat "\n"
        (("<rules>"
         :: List.map
              (fun applied ->
                match applied.rule.scope with
                | On_request description ->
                    Printf.sprintf "<rule path=\"%s\" scope=\"on_request\" description=\"%s\"/>" (quoted applied.rule.path) (quoted description)
                | Always | Within _ | Globs _ -> Printf.sprintf "<rule path=\"%s\">\n%s\n</rule>" (quoted applied.rule.path) applied.text)
              shown)
        @ [ "</rules>" ])

let described rule : Protocol.rule_scope =
  match rule.scope with
  | Always -> Applies_always
  | Within directory -> Applies_within { directory }
  | Globs (glob, globs) -> Applies_to_globs { globs = List.map Glob.text (glob :: globs) }
  | On_request description -> Applies_on_request { description }

let to_protocol applied : Protocol.rule_applied =
  {
    path = applied.rule.path;
    scope = described applied.rule;
    reason =
      (match applied.reason with
      | Always_applies -> Because_always
      | Inside { touched; directory } -> Because_inside { path = touched; directory }
      | Touches { touched; glob } -> Because_touches { path = touched; glob = Glob.text glob }
      | Listed -> Because_listed);
    fit = applied.fit;
  }
