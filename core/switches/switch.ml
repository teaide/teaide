type t = { name : string; prefix : string; ocaml : Version.t; servers : string list; libraries : string list }

let make ~name ~prefix ~ocaml ~servers ~libraries = { name; prefix; ocaml; servers; libraries }

let found ~servers =
  let root =
    match Sys.getenv_opt "OPAMROOT" with
    | Some root when root <> "" -> root
    | Some _ | None -> Filename.concat (Option.value ~default:"" (Sys.getenv_opt "HOME")) ".opam"
  in
  let names = match Sys.readdir root with names -> List.sort compare (Array.to_list names) | exception Sys_error _ -> [] in
  let installed = Re.compile (Re.Perl.re {|"ocaml\.([0-9][^"]*)"|}) in
  List.filter_map
    (fun name ->
      let prefix = Filename.concat root name in
      Option.map
        (fun ocaml ->
          {
            name;
            prefix;
            ocaml;
            servers =
              List.filter
                (fun server ->
                  match Unix.access (List.fold_left Filename.concat prefix [ "bin"; server ]) [ Unix.X_OK ] with
                  | () -> true
                  | exception Unix.Unix_error _ -> false)
                servers;
            libraries = (match Sys.readdir (Filename.concat prefix "lib") with found -> Array.to_list found | exception Sys_error _ -> []);
          })
        (Option.bind
           (match In_channel.with_open_bin (List.fold_left Filename.concat prefix [ ".opam-switch"; "switch-state" ]) In_channel.input_all with
           | text -> Some text
           | exception Sys_error _ -> None)
           (fun state -> Option.bind (Re.exec_opt installed state) (fun group -> Version.of_string (Re.Group.get group 1)))))
    names

let chosen ~server (wanted : Wanted.t) switches =
  let admits (relation : Wanted.relation) order =
    match relation with
    | Equal -> order = 0
    | Not_equal -> order <> 0
    | At_least -> order >= 0
    | Above -> order > 0
    | At_most -> order <= 0
    | Below -> order < 0
  in
  let fitting =
    List.filter
      (fun switch ->
        List.mem server switch.servers && List.for_all (fun (relation, version) -> admits relation (Version.compare switch.ocaml version)) wanted.bounds)
      switches
  in
  let newest =
    match fitting with
    | [] -> None
    | first :: rest ->
        Some
          (List.fold_left
             (fun best switch ->
               let held (candidate : t) = List.length (List.filter (fun library -> List.mem library candidate.libraries) wanted.libraries) in
               match (compare (held switch) (held best), Version.compare switch.ocaml best.ocaml) with
               | 0, 0 when String.compare switch.name best.name < 0 -> switch
               | 0, order when order > 0 -> switch
               | more, _ when more > 0 -> switch
               | _ -> best)
             first rest)
  in
  Option.fold ~none:newest ~some:Option.some (List.find_opt (fun switch -> Some switch.prefix = wanted.built_by) fitting)
