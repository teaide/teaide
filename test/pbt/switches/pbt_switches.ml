open QCheck2

let version = Gen.(map (fun (major, minor, patch) -> Printf.sprintf "%d.%d.%d" major minor patch) (triple (int_range 4 5) (int_range 0 14) (int_range 0 2)))
let parsed text = Option.get (Switches.Version.of_string text)

let relations : (Switches.Wanted.relation * string) list =
  [ (Equal, "="); (Not_equal, "!="); (At_least, ">="); (Above, ">"); (At_most, "<="); (Below, "<") ]

let holds (relation : Switches.Wanted.relation) (have : int * int * int) (bound : int * int * int) =
  match relation with
  | Equal -> have = bound
  | Not_equal -> have <> bound
  | At_least -> have >= bound
  | Above -> have > bound
  | At_most -> have <= bound
  | Below -> have < bound

let numbers text = Scanf.sscanf text "%d.%d.%d" (fun major minor patch -> (major, minor, patch))

let () =
  Pbt.run
    [
      Test.make
        ~name:
          "the switch chosen for a project holds its language server and an OCaml every bound admits; one is chosen whenever one \
           fits, and the switch that last built the project wins when it fits"
        ~count:(Pbt.count 500)
        ~print:(fun (switches, bounds, built) ->
          Printf.sprintf "switches: %s; bounds: %s; built by %s"
            (String.concat ", " (List.map (fun (name, ocaml, server) -> Printf.sprintf "%s %s%s" name ocaml (match server with `Has -> " ocamllsp" | `Lacks -> "")) switches))
            (String.concat " & " (List.map (fun (relation, bound) -> List.assoc relation relations ^ " " ^ bound) bounds))
            (Option.value ~default:"nothing" built))
        Gen.(
          let switch = triple (oneof_list [ "test54"; "default"; "4.14.0"; "5.3.0"; "ox" ]) version (oneof_list [ `Has; `Lacks ]) in
          let switches = map (List.sort_uniq (fun (a, _, _) (b, _, _) -> compare a b)) (list_size (int_range 0 6) switch) in
          let bounds = list_size (int_range 0 3) (pair (oneof_list (List.map fst relations)) version) in
          let built = option (oneof_list [ "test54"; "default"; "elsewhere" ]) in
          triple switches bounds built)
        (fun (switches, bounds, built) ->
          let made =
            List.map
              (fun (name, ocaml, server) ->
                Switches.Switch.make ~name ~prefix:("/opam/" ^ name) ~ocaml:(parsed ocaml) ~servers:(match server with `Has -> [ "ocamllsp" ] | `Lacks -> []) ~libraries:[])
              switches
          in
          let fits (_, ocaml, server) = server = `Has && List.for_all (fun (relation, bound) -> holds relation (numbers ocaml) (numbers bound)) bounds in
          let wanted : Switches.Wanted.t = { bounds = List.map (fun (relation, bound) -> (relation, parsed bound)) bounds; built_by = Option.map (fun name -> "/opam/" ^ name) built; libraries = [] } in
          match (Switches.Switch.chosen ~server:"ocamllsp" wanted made, List.filter fits switches) with
          | None, [] -> true
          | None, _ :: _ -> Test.fail_report "a switch fits, and none was chosen"
          | Some chosen, fitting -> (
              match List.find_opt (fun (name, _, _) -> name = chosen.name) fitting with
              | None -> Test.fail_reportf "%s was chosen without the server or with an OCaml a bound refuses" chosen.name
              | Some _ -> (
                  match List.find_opt (fun (name, _, _) -> Some name = built) fitting with
                  | Some (name, _, _) when name <> chosen.name -> Test.fail_reportf "%s last built the project and fits, and %s was chosen" name chosen.name
                  | Some _ | None -> true)));
      Test.make ~name:"a project's bounds come from dune-project, its opam files and lockfile, and the last build's compiler from _build/log"
        ~count:1 Gen.unit (fun () ->
          let root = Filename.temp_dir "teaide-switches-" "" in
          let write path text =
            let path = List.fold_left Filename.concat root path in
            (match Sys.mkdir (Filename.dirname path) 0o755 with () -> () | exception Sys_error _ -> ());
            Out_channel.with_open_bin path (fun channel -> output_string channel text)
          in
          write [ "dune-project" ] "(lang dune 3.17)\n(package\n (name demo)\n (depends\n  (ocaml\n   (and (>= 4.14) (< 5.5)))\n  dune))\n";
          write [ "demo.opam.locked" ] "depends: [\n  \"dune\" {= \"3.17.0\"}\n  \"ocaml\" {= \"5.4.0\"}\n]\n";
          write [ "_build"; "log" ] "# dune build\n$ (cd _build/default && /home/me/.opam/test54/bin/ocamlc.opt -w @1..3 -g -c x.ml)\n";
          let wanted = Switches.Wanted.read root in
          let shown = List.map (fun (relation, bound) -> (List.assoc relation relations, Switches.Version.to_string bound)) wanted.bounds in
          (shown = [ (">=", "4.14.0"); ("<", "5.5.0"); ("=", "5.4.0") ] && wanted.built_by = Some "/home/me/.opam/test54")
          || Test.fail_reportf "read %s, built by %s"
               (String.concat " & " (List.map (fun (relation, bound) -> relation ^ " " ^ bound) shown))
               (Option.value ~default:"nothing" wanted.built_by));
    ]
