type relation = Equal | Not_equal | At_least | Above | At_most | Below
type t = { bounds : (relation * Version.t) list; built_by : string option; libraries : string list }

(** A dune file as s-expressions. *)
type sexp = Atom of string | Node of sexp list

let read root =
  let text path =
    match In_channel.with_open_bin path (fun channel -> In_channel.really_input_string channel (min (1 lsl 20) (Int64.to_int (In_channel.length channel)))) with
    | Some text -> Some text
    | None | (exception Sys_error _) -> None
  in
  let relation = function
    | "=" -> Some Equal
    | "<>" | "!=" -> Some Not_equal
    | ">=" -> Some At_least
    | ">" -> Some Above
    | "<=" -> Some At_most
    | "<" -> Some Below
    | _ -> None
  in
  let bound operator version = Option.bind (relation operator) (fun relation -> Option.map (fun version -> (relation, version)) (Version.of_string version)) in
  let parsed text =
    let length = String.length text in
    let rec item i =
      if i >= length then (None, length)
      else
        match text.[i] with
        | ' ' | '\t' | '\n' | '\r' -> item (i + 1)
        | ';' -> item (Option.fold ~none:length ~some:(fun j -> j + 1) (String.index_from_opt text i '\n'))
        | ')' -> (None, i + 1)
        | '(' ->
            let rec items i found = match item i with Some one, next -> items next (one :: found) | None, next -> (List.rev found, next) in
            let found, next = items (i + 1) [] in
            (Some (Node found), next)
        | '"' ->
            let finish = Option.value ~default:length (String.index_from_opt text (i + 1) '"') in
            (Some (Atom (String.sub text (i + 1) (finish - i - 1))), finish + 1)
        | _ ->
            let rec stop j = if j >= length || String.contains " \t\n\r();\"" text.[j] then j else stop (j + 1) in
            let finish = stop i in
            (Some (Atom (String.sub text i (finish - i))), finish)
    in
    let rec all i found = if i >= length then List.rev found else match item i with Some one, next -> all next (one :: found) | None, next -> all next found in
    all 0 []
  in
  let rec constraints = function
    | Node [ Atom operator; Atom version ] -> Option.to_list (bound operator version)
    | Node (Atom "and" :: parts) -> List.concat_map constraints parts
    | Atom _ | Node _ -> []
  in
  let rec dune_bounds = function
    | Node (Atom "ocaml" :: parts) -> List.concat_map constraints parts
    | Node items -> List.concat_map dune_bounds items
    | Atom _ -> []
  in
  let opam_bounds text =
    let field = Re.compile (Re.Perl.re {|"ocaml"\s*\{([^}]*)\}|}) and part = Re.compile (Re.Perl.re {|^\s*(>=|<=|!=|=|>|<)\s*"([^"]+)"\s*$|}) in
    let rec from i found =
      match Re.exec_opt ~pos:i field text with
      | None -> found
      | Some group ->
          let inside = Re.Group.get group 1 in
          let parts =
            if String.contains inside '|' then []
            else
              List.filter_map
                (fun one ->
                  Option.bind (Re.exec_opt part one) (fun group ->
                      bound (Re.Group.get group 1) (Re.Group.get group 2)))
                (String.split_on_char '&' inside)
          in
          from (Re.Group.stop group 0) (found @ parts)
    in
    from 0 []
  in
  let listed = match Sys.readdir root with names -> List.sort compare (Array.to_list names) | exception Sys_error _ -> [] in
  let opam = List.filter (fun name -> Filename.check_suffix name ".opam" || Filename.check_suffix name ".opam.locked") listed in
  let locked =
    Option.fold ~none:[]
      ~some:(fun text ->
        List.concat_map (function Node [ Atom "version"; Atom version ] -> Option.to_list (bound "=" version) | Atom _ | Node _ -> []) (parsed text))
      (text (List.fold_left Filename.concat root [ "dune.lock"; "ocaml.pkg" ]))
  in
  let built_by =
    Option.bind (text (List.fold_left Filename.concat root [ "_build"; "log" ])) (fun log ->
        List.find_map
          (fun token ->
            if List.exists (fun compiler -> String.ends_with ~suffix:("/bin/" ^ compiler) token) [ "ocamlc.opt"; "ocamlopt.opt"; "ocamlc"; "ocamlopt" ] then
              Some (Filename.dirname (Filename.dirname token))
            else None)
          (String.split_on_char ' ' (String.map (function '\n' | '\t' | '(' | ')' -> ' ' | other -> other) log)))
  in
  let rec dune_files dir =
    match Sys.readdir dir with
    | exception Sys_error _ -> []
    | names ->
        List.concat_map
          (fun name ->
            let path = Filename.concat dir name in
            match (name, Sys.is_directory path) with
            | "dune", false -> [ path ]
            | _, true when name <> "" && name.[0] <> '.' && name.[0] <> '_' && not (List.mem name [ "node_modules"; "vendor" ]) -> dune_files path
            | _, (true | false) | (exception Sys_error _) -> [])
          (Array.to_list names)
  in
  let rec fields names = function
    | Node (Atom field :: values) when List.mem field names ->
        List.filter_map (function Atom name -> Some (List.hd (String.split_on_char '.' name)) | Node _ -> None) values
    | Node items -> List.concat_map (fields names) items
    | Atom _ -> []
  in
  let stanzas = List.concat_map (fun path -> Option.fold ~none:[] ~some:parsed (text path)) (dune_files root) in
  let defined = List.concat_map (fields [ "name"; "public_name" ]) stanzas in
  {
    libraries = List.sort_uniq compare (List.filter (fun library -> not (List.mem library defined)) (List.concat_map (fields [ "libraries" ]) stanzas));
    bounds =
      Option.fold ~none:[] ~some:(fun text -> List.concat_map dune_bounds (parsed text)) (text (Filename.concat root "dune-project"))
      @ List.concat_map (fun name -> Option.fold ~none:[] ~some:opam_bounds (text (Filename.concat root name))) opam
      @ locked;
    built_by;
  }
