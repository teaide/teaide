(* What is installed is always whole: an app's files, its record and its data agree after any order of installs, updates
   and removals, cut short anywhere or run at once, and no package writes outside its own folder. *)
open QCheck2

(** How a step runs: to its end, killed after so many microseconds, or at the same time as another. *)
type run = Whole | Cut of int | Beside of step

and step = Install of int * int | Update of int * int | Remove of int * Store.Installed.data

let names = [| "alpha"; "beta" |]

let rec shown = function
  | Install (app, version), run -> Printf.sprintf "install %s %d%s" names.(app) version (how run)
  | Update (app, version), run -> Printf.sprintf "update %s to %d%s" names.(app) version (how run)
  | Remove (app, data), run -> Printf.sprintf "remove %s, data %s%s" names.(app) (match data with Keep_data -> "kept" | Delete_data -> "deleted") (how run)

and how = function Whole -> "" | Cut after -> Printf.sprintf " (killed after %d us)" after | Beside other -> " beside " ^ shown (other, Whole)

let named app = Option.get (Apps.App.Name.of_string names.(app))
let secret = Store.Key.Secret.generate ()
let authors = Store.Authors.bound Store.Authors.empty ~handle:"teaide" (Store.Key.Secret.public secret)

let manifest name version =
  Printf.sprintf
    {|{ "name": "%s", "title": "App", "version": "%d.0.0", "author": "teaide", "kinds": [ "view" ], "rights": { "modules": {}, "calls": [], "files": "none", "commands": "none", "network": "none" }, "entries": [ "Main" ] }|}
    name version

let packages =
  Array.init 2 (fun app ->
      Array.init 4 (fun version ->
          let folder = Pbt.temp_dir "teaide-pbt-installed-made" in
          let write path text = Out_channel.with_open_bin (Filename.concat folder path) (fun channel -> output_string channel text) in
          write "app.json" (manifest names.(app) (version + 1));
          write "Main.elm" (Printf.sprintf "main = %d" version);
          Unix.mkdir (Filename.concat folder "assets") 0o755;
          List.iter (fun at -> write (Printf.sprintf "assets/%d.txt" at) (String.make (at * 700) (Char.chr (97 + version)))) (List.init (3 + version) Fun.id);
          let ( let* ) = Result.bind in
          match
            let* package = Store.Package.pack folder in
            Store.Package.signed secret package
          with
          | Ok package -> package
          | Error (`Package error) -> failwith (Store.Package.explained error)))

let rec tree folder relative =
  Array.to_list (Sys.readdir (Filename.concat folder relative))
  |> List.concat_map (fun name ->
         let inner = if relative = "" then name else relative ^ "/" ^ name in
         let full = Filename.concat folder inner in
         if Sys.is_directory full then tree folder inner else [ (inner, In_channel.with_open_bin full In_channel.input_all) ])
  |> List.sort compare

let judged package = Store.Verdict.of_package authors ~listed:None package

let taken ~config = function
  | Install (app, version) ->
      let package = packages.(app).(version) in
      ignore (Store.Installed.install ~config package (judged package) ~source:"test" (Consented [ string_of_int version ]))
  | Update (app, version) ->
      let package = packages.(app).(version) in
      Option.iter
        (fun installed -> ignore (Store.Installed.update ~config installed package (judged package) ~source:"test" (Consented [ string_of_int version ])))
        (Store.Installed.find ~config (named app))
  | Remove (app, data) -> Option.iter (fun installed -> ignore (Store.Installed.remove ~config installed data)) (Store.Installed.find ~config (named app))

let forked work =
  match Unix.fork () with
  | 0 ->
      (try work () with failure -> prerr_endline (Printexc.to_string failure));
      Unix._exit 0
  | child -> child

let whole ~config app =
  let name = named app in
  let folder = Store.Installed.code ~config name in
  let loaded = List.mem folder (Store.Installed.folders ~config) in
  match Store.Installed.find ~config name with
  | None -> if loaded then Test.fail_reportf "%s is loaded, and not installed" names.(app) else None
  | Some installed -> (
      match List.find_opt (fun version -> Store.Package.Hash.equal (Store.Package.hash packages.(app).(version)) installed.hash) [ 0; 1; 2; 3 ] with
      | None -> Test.fail_report "installed is no package given"
      | Some version ->
          if not loaded then Test.fail_reportf "%s is installed, and not loaded" names.(app);
          if installed.app <> Store.Package.app packages.(app).(version) then Test.fail_reportf "the record says %d, the files another" version;
          if installed.grant <> Consented [ string_of_int version ] then Test.fail_reportf "version %d runs with another's rights" version;
          if tree folder "" <> Store.Package.files packages.(app).(version) then Test.fail_reportf "the files are not version %d's" version;
          Some version)

let step =
  Gen.(
    let app = int_range 0 1 and version = int_range 0 3 in
    oneof_weighted
      [
        (3, map2 (fun app version -> Install (app, version)) app version);
        (4, map2 (fun app version -> Update (app, version)) app version);
        (2, map2 (fun app data -> Remove (app, data)) app (oneof_list [ Store.Installed.Keep_data; Delete_data ]));
      ])

(** What one step may leave of an app, from what was there. *)
let after before = function
  | Install (_, version) -> [ Some (Option.value ~default:version before) ]
  | Update (_, version) -> [ Option.map (max version) before ]
  | Remove _ -> [ None ]

let of_step = function Install (app, _) | Update (app, _) | Remove (app, _) -> app

let archive entries =
  let block = 512 in
  let padded text = text ^ String.make ((block - (String.length text mod block)) mod block) '\000' in
  let header path size =
    let bytes = Bytes.make block '\000' in
    List.iter
      (fun (at, text) -> Bytes.blit_string text 0 bytes at (String.length text))
      [ (0, path); (100, "0000644"); (108, "0000000"); (116, "0000000"); (124, Printf.sprintf "%011o" size); (136, "00000000000"); (148, "        "); (156, "0"); (257, "ustar"); (263, "00") ];
    Bytes.blit_string (Printf.sprintf "%06o\000 " (Bytes.fold_left (fun sum char -> sum + Char.code char) 0 bytes)) 0 bytes 148 8;
    Bytes.to_string bytes
  in
  String.concat "" (List.map (fun (path, text) -> header path (String.length text) ^ padded text) entries) ^ String.make (2 * block) '\000'

let () =
  Pbt.run
    [
      Test.make ~name:"after any installs, updates and removals, killed anywhere or two at once, each app is a whole version with its own record, and its data is lost only when asked"
        ~count:(Pbt.count 120) ~print:Print.(list shown)
        Gen.(list_size (int_range 1 8) (pair step (oneof_weighted [ (2, pure Whole); (4, map (fun after -> Cut after) (int_range 0 2500)); (2, map (fun other -> Beside other) step) ])))
        (fun steps ->
          let config = Pbt.temp_dir "teaide-pbt-installed" in
          let data app = Filename.concat (Store.Storage.folder (Store.Storage.of_app ~config (named app))) "kept" in
          ignore
            (List.fold_left
               (fun (state, stored) (step, run) ->
                 let steps =
                   match run with
                   | Whole ->
                       taken ~config step;
                       [ [ step ] ]
                   | Cut after ->
                       let child = forked (fun () -> taken ~config step) in
                       Unix.sleepf (float_of_int after /. 1_000_000.);
                       Unix.kill child Sys.sigkill;
                       ignore (Unix.waitpid [] child);
                       [ []; [ step ] ]
                   | Beside other ->
                       let child = forked (fun () -> taken ~config other) in
                       taken ~config step;
                       ignore (Unix.waitpid [] child);
                       [ [ step; other ]; [ other; step ]; [ step ]; [ other ] ]
                 in
                 let now = List.map (whole ~config) [ 0; 1 ] in
                 let reached = List.map (fun steps -> List.mapi (fun app before -> List.fold_left (fun before step -> if of_step step = app then List.concat_map (fun before -> after before step) before else before) [ before ] steps) state) steps in
                 if not (List.exists (fun reached -> List.for_all2 List.mem now reached) reached) then
                   Test.fail_reportf "after %s: %s" (shown (step, run)) (Print.(list (option int)) now);
                 let deleting app =
                   List.exists (function Remove (removed, Store.Installed.Delete_data) -> removed = app | Install _ | Update _ | Remove _ -> false)
                     (step :: (match run with Beside other -> [ other ] | Whole | Cut _ -> []))
                 in
                 List.iteri
                   (fun app stored -> match stored with `Stored when not (deleting app || Sys.file_exists (data app)) -> Test.fail_reportf "the data of %s is lost" names.(app) | `Stored | `Nothing -> ())
                   stored;
                 let stored =
                   List.mapi
                     (fun app version ->
                       if Option.is_some version then
                         Result.iter_error
                           (fun (`Storage error) -> Test.fail_report (Store.Storage.explained error))
                           (Store.Storage.written (Store.Storage.of_app ~config (named app)) Store.Storage.Quota.default (Option.get (Store.Storage.Path.of_string "kept")) "mine");
                       if Sys.file_exists (data app) then `Stored else `Nothing)
                     now
                 in
                 (now, stored))
               ([ None; None ], [ `Nothing; `Nothing ])
               steps);
          true);
      Test.make ~name:"a package writes only in its own folder, each of its files as it was signed, or is refused whole" ~count:(Pbt.count 300)
        ~print:Print.(list string)
        Gen.(list_size (int_range 1 4) (map (String.concat "/") (list_size (int_range 1 5) (oneof_list [ ".."; "."; ""; "a"; "A"; "app.json"; "APP.json"; "data"; "install.json"; "a\\b"; "\u{e9}"; "e\u{301}" ]))))
        (fun paths ->
          let config = Pbt.temp_dir "teaide-pbt-installed-evil" in
          let files = List.sort_uniq (fun (a, _) (b, _) -> compare a b) (("app.json", manifest "alpha" 1) :: List.map (fun path -> (path, "from " ^ path)) paths) in
          let whole_config () = List.filter (fun (path, _) -> path <> "apps/.lock") (tree config "") in
          match Store.Package.of_bytes (archive files) with
          | Error _ -> true
          | Ok package -> (
              match Store.Installed.install ~config package Store.Verdict.Unsigned ~source:"test" Unasked with
              | Error _ -> whole_config () = [] || Test.fail_reportf "refused, and left %s" (Print.(list string) (List.map fst (whole_config ())))
              | Ok _ ->
                  let written path = In_channel.with_open_bin (List.fold_left Filename.concat config [ "apps"; "alpha"; "app"; path ]) In_channel.input_all in
                  let found = List.filter (fun (path, _) -> path <> "apps/alpha/install.json") (whole_config ()) in
                  List.length found = List.length files
                  && List.for_all (fun (path, _) -> String.starts_with ~prefix:"apps/alpha/app/" path) found
                  && List.for_all (fun (path, text) -> written path = text) files
                  || Test.fail_reportf "wrote %s" (Print.(list string) (List.map fst found))));
    ]
