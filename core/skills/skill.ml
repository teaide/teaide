module Name = struct
  type t = string

  let of_string text =
    let word part = part <> "" && String.for_all (function 'a' .. 'z' | '0' .. '9' -> true | _ -> false) part in
    match (String.length text, List.for_all word (String.split_on_char '-' text)) with
    | length, true when length <= 64 -> Some text
    | _, _ -> None

  let to_string t = t
end

module Source = struct
  type t = Built_in | Person | Org | Project

  let rank = function Built_in -> 0 | Person -> 1 | Org -> 2 | Project -> 3
  let to_string = function Built_in -> "built-in" | Person -> "person" | Org -> "org" | Project -> "project"
end

module Manifest = struct
  type error =
    | No_front_matter
    | Unterminated
    | Not_a_key of string
    | Repeated of string
    | Missing of string
    | Bad_name of string
    | Long_description of int
    | Bad_glob of string

  type t = { name : Name.t; description : string; globs : Assist.Glob.t list }

  let make ~name ~description ~globs =
    let spaced = String.map (fun c -> if Char.code c < 0x20 || c = '\x7f' then ' ' else c) description in
    match String.concat " " (List.filter (fun word -> word <> "") (String.split_on_char ' ' spaced)) with
    | "" -> Error (`Manifest (Missing "description"))
    | long when String.length long > 1024 -> Error (`Manifest (Long_description (String.length long)))
    | description -> Ok { name; description; globs }

  let parse text =
    let unquoted value =
      let length = String.length value in
      let unescaped escape inner =
        let buffer = Buffer.create length in
        let rec walk at =
          match (at < String.length inner, at + 1 < String.length inner) with
          | false, _ -> Buffer.contents buffer
          | true, true when inner.[at] = escape ->
              Buffer.add_char buffer (match (escape, inner.[at + 1]) with '\\', 'n' -> '\n' | '\\', 't' -> '\t' | _, other -> other);
              walk (at + 2)
          | true, _ ->
              Buffer.add_char buffer inner.[at];
              walk (at + 1)
        in
        walk 0
      in
      match (length >= 2 && value.[0] = value.[length - 1], value.[0]) with
      | exception Invalid_argument _ -> value
      | true, '"' -> unescaped '\\' (String.sub value 1 (length - 2))
      | true, '\'' -> unescaped '\'' (String.sub value 1 (length - 2))
      | _, _ -> value
    in
    let lines = String.split_on_char '\n' text in
    let bare line = String.trim (match String.ends_with ~suffix:"\r" line with true -> String.sub line 0 (String.length line - 1) | false -> line) in
    match lines with
    | first :: rest when bare first = "---" -> (
        let rec split before = function
          | [] -> None
          | line :: after when bare line = "---" -> Some (List.rev before, String.concat "\n" after)
          | line :: after -> split (line :: before) after
        in
        match split [] rest with
        | None -> Error (`Manifest Unterminated)
        | Some (front, body) -> (
            let key_of line =
              Option.bind (String.index_opt line ':') (fun colon ->
                  let key = String.sub line 0 colon in
                  match key <> "" && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' -> true | _ -> false) key with
                  | true -> Some (key, String.trim (String.sub line (colon + 1) (String.length line - colon - 1)))
                  | false -> None)
            in
            let folded =
              List.fold_left
                (fun gathered line ->
                  Result.bind gathered (fun pairs ->
                      let raw = match String.ends_with ~suffix:"\r" line with true -> String.sub line 0 (String.length line - 1) | false -> line in
                      match (String.trim raw, pairs, raw <> "" && (raw.[0] = ' ' || raw.[0] = '\t')) with
                      | "", _, _ -> Ok pairs
                      | comment, _, _ when comment.[0] = '#' -> Ok pairs
                      | item, (key, value, more) :: older, _ when String.starts_with ~prefix:"- " item || item = "-" ->
                          Ok ((key, value, more @ [ `Item (String.trim (String.sub item 1 (String.length item - 1))) ]) :: older)
                      | continued, (key, value, more) :: older, true -> Ok ((key, value, more @ [ `Line continued ]) :: older)
                      | _, _, true -> Error (`Manifest (Not_a_key (String.trim raw)))
                      | _, _, false ->
                          Option.fold
                            ~none:(Error (`Manifest (Not_a_key raw)))
                            ~some:(fun (key, value) ->
                              match List.exists (fun (known, _, _) -> known = key) pairs with
                              | true -> Error (`Manifest (Repeated key))
                              | false -> Ok ((key, value, []) :: pairs))
                            (key_of raw)))
                (Ok []) front
            in
            Result.bind folded (fun pairs ->
                let scalar key =
                  Option.map
                    (fun (_, value, more) ->
                      let lines = List.map (function `Item item -> "- " ^ item | `Line line -> line) more in
                      match value with
                      | ">" | ">-" | ">+" | "|" | "|-" | "|+" -> String.concat " " lines
                      | value -> String.concat " " (unquoted value :: lines))
                    (List.find_opt (fun (known, _, _) -> known = key) pairs)
                in
                let globs =
                  Option.fold ~none:[]
                    ~some:(fun (_, value, more) ->
                      let split flow =
                        let depth = ref 0 and quote = ref None and current = Buffer.create 16 and parts = ref [] in
                        String.iter
                          (fun c ->
                            match (c, !quote) with
                            | ('"' | '\''), None ->
                                quote := Some c;
                                Buffer.add_char current c
                            | c, Some open_ when c = open_ ->
                                quote := None;
                                Buffer.add_char current c
                            | '{', None ->
                                incr depth;
                                Buffer.add_char current c
                            | '}', None ->
                                decr depth;
                                Buffer.add_char current c
                            | ',', None when !depth <= 0 ->
                                parts := Buffer.contents current :: !parts;
                                Buffer.clear current
                            | c, _ -> Buffer.add_char current c)
                          flow;
                        List.rev (Buffer.contents current :: !parts)
                      in
                      let inline =
                        match value with
                        | "" -> []
                        | flow when String.starts_with ~prefix:"[" flow && String.ends_with ~suffix:"]" flow -> split (String.sub flow 1 (String.length flow - 2))
                        | plain -> split plain
                      in
                      List.filter (fun glob -> glob <> "")
                        (List.map (fun part -> unquoted (String.trim part)) (inline @ List.filter_map (function `Item item -> Some item | `Line _ -> None) more)))
                    (List.find_opt (fun (known, _, _) -> known = "globs") pairs)
                in
                match (scalar "name", scalar "description") with
                | None, _ -> Error (`Manifest (Missing "name"))
                | _, None -> Error (`Manifest (Missing "description"))
                | Some written, Some description ->
                    Option.fold
                      ~none:(Error (`Manifest (Bad_name written)))
                      ~some:(fun name ->
                        Result.bind
                          (List.fold_right
                             (fun glob parsed ->
                               Result.bind parsed (fun kept ->
                                   match Assist.Glob.parse glob with
                                   | Ok parsed -> Ok (parsed :: kept)
                                   | Error (`Glob _) -> Error (`Manifest (Bad_glob glob))))
                             globs (Ok []))
                          (fun globs -> Result.map (fun manifest -> (manifest, body)) (make ~name ~description ~globs)))
                      (Name.of_string (String.trim written)))))
    | _ -> Error (`Manifest No_front_matter)

  let render t ~body =
    let quoted text = "\"" ^ String.concat "\\\"" (String.split_on_char '"' (String.concat "\\\\" (String.split_on_char '\\' text))) ^ "\"" in
    String.concat "\n"
      ([ "---"; "name: " ^ t.name; "description: " ^ quoted t.description ]
      @ (match t.globs with [] -> [] | globs -> "globs:" :: List.map (fun glob -> "  - " ^ quoted (Assist.Glob.text glob)) globs)
      @ [ "---"; body ])
end

type t = { manifest : Manifest.t; source : Source.t; folder : string; body : string }
type error = Unreadable of string | Misnamed of { folder : string; name : string } | Invalid of Manifest.error

let read source folder =
  let path = Filename.concat folder "SKILL.md" in
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error report -> Error (`Skill (Unreadable report))
  | text -> (
      match Manifest.parse text with
      | Error (`Manifest error) -> Error (`Skill (Invalid error))
      | Ok (manifest, body) -> (
          match Filename.basename folder = manifest.name with
          | true -> Ok { manifest; source; folder; body }
          | false -> Error (`Skill (Misnamed { folder = Filename.basename folder; name = manifest.name }))))

let name t = t.manifest.name

type file_error = Outside of string | Absent of string | Not_text of string | Too_large of { path : string; bytes : int }

let files t =
  let rec walk relative found =
    match Sys.readdir (Filename.concat t.folder relative) with
    | exception Sys_error _ -> found
    | names ->
        Array.sort compare names;
        Array.fold_left
          (fun found name ->
            let child = match relative with "" -> name | _ -> relative ^ "/" ^ name in
            match (String.starts_with ~prefix:"." name, List.length found >= 500, Unix.lstat (Filename.concat t.folder child)) with
            | exception Unix.Unix_error _ -> found
            | true, _, _ | _, true, _ -> found
            | false, false, { st_kind = S_DIR; _ } -> walk child found
            | false, false, { st_kind = S_REG; _ } when child <> "SKILL.md" -> found @ [ child ]
            | false, false, _ -> found)
          found names
  in
  walk "" []

let file t asked =
  let parts = String.split_on_char '/' asked in
  match
    ( asked = "" || asked.[0] = '/' || String.contains asked '\\' || String.contains asked '\x00'
      || List.exists (fun part -> part = "" || part = "." || part = "..") parts,
      Unix.realpath t.folder )
  with
  | exception Unix.Unix_error _ -> Error (`Skill_file (Absent asked))
  | true, _ -> Error (`Skill_file (Outside asked))
  | false, root -> (
      match Unix.realpath (List.fold_left Filename.concat t.folder parts) with
      | exception Unix.Unix_error _ -> Error (`Skill_file (Absent asked))
      | real when not (String.starts_with ~prefix:(root ^ "/") real) -> Error (`Skill_file (Outside asked))
      | real -> (
          match Unix.stat real with
          | exception Unix.Unix_error _ -> Error (`Skill_file (Absent asked))
          | { st_kind = S_REG; st_size; _ } when st_size > 1_048_576 -> Error (`Skill_file (Too_large { path = asked; bytes = st_size }))
          | { st_kind = S_REG; _ } -> (
              match In_channel.with_open_bin real In_channel.input_all with
              | exception Sys_error _ -> Error (`Skill_file (Absent asked))
              | text when String.contains text '\x00' -> Error (`Skill_file (Not_text asked))
              | text -> Ok text)
          | _ -> Error (`Skill_file (Absent asked))))
