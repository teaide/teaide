type entry = { alias : string; hostname : string option; user : string option; port : int option; jump : string option }
type files = { read : string -> string option; matching : string -> string list }

(** A field of a machine while the config is read: not given yet, or given, kept only when it is plain. *)
type 'a slot = Open | Taken of 'a option

(** A machine while the config is read. *)
type draft = { named : string; host : string slot; login : string slot; reached : int slot; through : string slot }

(** Which lines the options that follow apply to: none of the machines, these aliases, or a [Match] block. *)
type block = Global | Hosts of string list | Matching

let plain also value =
  match (value, String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' -> true | c -> String.contains also c) value) with
  | "", _ | _, false -> None
  | _, true -> Some value

let on_disk =
  let globbed name pattern =
    let rec at p n =
      match (p < String.length pattern, n < String.length name) with
      | false, ended -> not ended
      | true, _ when pattern.[p] = '*' -> at (p + 1) n || (n < String.length name && at p (n + 1))
      | true, false -> false
      | true, true -> (pattern.[p] = '?' || pattern.[p] = name.[n]) && at (p + 1) (n + 1)
    in
    at 0 0 in
  {
    read = (fun path -> match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None);
    matching =
      (fun pattern ->
        match String.exists (fun c -> c = '*' || c = '?') pattern with
        | false -> [ pattern ]
        | true -> (
            match Sys.readdir (Filename.dirname pattern) with
            | exception Sys_error _ -> []
            | names ->
                List.map (Filename.concat (Filename.dirname pattern))
                  (List.sort compare (List.filter (fun name -> globbed name (Filename.basename pattern)) (Array.to_list names)))));
  }

let parsed ~home files path =
  let tokens line =
    let finished current found = match current with [] -> found | _ -> String.concat "" (List.rev_map (String.make 1) current) :: found in
    let rec walk at quoted current found =
      match (at < String.length line, quoted) with
      | false, _ -> List.rev (finished current found)
      | true, `Quoted when line.[at] = '"' -> walk (at + 1) `Bare current found
      | true, `Quoted -> walk (at + 1) `Quoted (line.[at] :: current) found
      | true, `Bare -> (
          match (line.[at], current) with
          | '"', _ -> walk (at + 1) `Quoted current found
          | '#', [] -> List.rev found
          | (' ' | '\t' | '\r'), _ -> walk (at + 1) `Bare [] (finished current found)
          | c, _ -> walk (at + 1) `Bare (c :: current) found)
    in
    match walk 0 `Bare [] [] with
    | [] -> []
    | first :: rest -> (
        let rest = match rest with "=" :: after -> after | given :: after when String.starts_with ~prefix:"=" given -> String.sub given 1 (String.length given - 1) :: after | _ -> rest in
        match String.index_opt first '=' with
        | Some at -> String.sub first 0 at :: List.filter (fun word -> word <> "") (String.sub first (at + 1) (String.length first - at - 1) :: rest)
        | None -> first :: rest) in
  let expanded given =
    match (given, Filename.is_relative given) with
    | "~", _ -> home
    | _, _ when String.starts_with ~prefix:"~/" given -> Filename.concat home (String.sub given 2 (String.length given - 2))
    | _, true -> List.fold_left Filename.concat home [ ".ssh"; given ]
    | _, false -> given
  in
  let given slot value = match slot with Open -> Taken value | Taken _ -> slot in
  let set key value draft =
    match key with
    | "hostname" -> { draft with host = given draft.host (Option.bind value (plain "%")) }
    | "user" -> { draft with login = given draft.login (Option.bind value (plain "%")) }
    | "port" ->
        {
          draft with
          reached =
            given draft.reached
              (Option.bind (Option.bind value (plain "")) (fun value ->
                   Option.bind (int_of_string_opt value) (fun port -> match port >= 1 && port <= 65535 with true -> Some port | false -> None)));
        }
    | _ -> { draft with through = given draft.through (Option.bind value (function "none" -> None | value -> plain "@:,%[]" value)) }
  in
  let rec read depth block drafts path =
    match (depth > 16, files.read path) with
    | true, _ | _, None -> drafts
    | false, Some text ->
        snd
          (List.fold_left
             (fun (block, drafts) line ->
               match tokens line with
               | [] -> (block, drafts)
               | keyword :: arguments -> (
                   match (String.lowercase_ascii keyword, block) with
                   | "host", _ ->
                       let aliases = List.filter_map (plain "") arguments in
                       ( Hosts aliases,
                         drafts
                         @ List.filter_map
                             (fun named ->
                               match List.exists (fun draft -> draft.named = named) drafts with
                               | true -> None
                               | false -> Some { named; host = Open; login = Open; reached = Open; through = Open })
                             (List.sort_uniq compare aliases) )
                   | "match", _ -> (Matching, drafts)
                   | "include", Matching -> (block, drafts)
                   | "include", (Global | Hosts _) ->
                       (block, List.fold_left (fun drafts pattern -> List.fold_left (read (depth + 1) block) drafts (files.matching (expanded pattern))) drafts arguments)
                   | (("hostname" | "user" | "port" | "proxyjump") as key), Hosts aliases ->
                       (block, List.map (fun draft -> match List.mem draft.named aliases with true -> set key (List.nth_opt arguments 0) draft | false -> draft) drafts)
                   | _, (Global | Hosts _ | Matching) -> (block, drafts)))
             (block, drafts) (String.split_on_char '\n' text))
  in
  let value = function Open -> None | Taken value -> value in
  List.map
    (fun draft -> { alias = draft.named; hostname = value draft.host; user = value draft.login; port = value draft.reached; jump = value draft.through })
    (read 0 Global [] path)
