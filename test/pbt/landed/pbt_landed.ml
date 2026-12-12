(* An agent's edits written straight into a chat's checkout (core/staging, Landed): discarding every file, in any
   order, puts the tree back byte for byte; accepting never writes; a discard after an outside change is refused and
   writes nothing. *)
open QCheck2

let names = [ "a.ml"; "lib/b.ml"; "c/d/e.txt"; "README" ]
let contents = [ ""; "x\n"; "line one\nline two\n"; "no newline"; "é\n"; "line one\nline 2\n" ]

let tree =
  Gen.(
    map
      (List.filter_map (fun (name, kept) -> Option.map (fun text -> (name, text)) kept))
      (flatten_list (List.map (fun name -> map (fun kept -> (name, kept)) (option (oneof_list contents))) names)))

let steps = Gen.(list_size (int_range 1 4) (list_size (int_range 1 4) (pair (oneof_list names) (option (oneof_list contents)))))
let sorted = List.sort (fun (a, _) (b, _) -> String.compare a b)
let event body : Protocol.event = { seq = 0; ts = 0.; session = Protocol.Session_id "s"; body }

let on_disk root =
  let rec walk folder =
    List.concat_map
      (fun name ->
        let path = Filename.concat folder name in
        match Sys.is_directory path with
        | true -> walk path
        | false ->
            [ (String.sub path (String.length root + 1) (String.length path - String.length root - 1), In_channel.with_open_bin path In_channel.input_all) ])
      (List.sort String.compare (Array.to_list (Sys.readdir folder)))
  in
  walk root

let placed root (name, text) =
  let path = Filename.concat root name in
  ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname path ]));
  Out_channel.with_open_bin path (fun channel -> output_string channel text)

let planted files =
  let root = Filename.temp_dir "teaide-landed" "" in
  List.iter (placed root) files;
  root

let applied root steps =
  fst
    (List.fold_left
       (fun (events, number) edits ->
         let now = on_disk root in
         let changes =
           List.filter_map
             (fun (name, after) ->
               let before = List.assoc_opt name now in
               Option.map
                 (fun path -> { Tools.path; before; after })
                 (match Option.equal String.equal before after with true -> None | false -> Result.to_option (Tools.Path.of_string name)))
             (List.sort_uniq (fun (a, _) (b, _) -> String.compare a b) edits)
         in
         match Lwt_main.run (Staging.Landed.written ~checkout:root changes) with
         | Error reason -> failwith reason
         | Ok [] -> (events, number)
         | Ok taken ->
             let diff = Protocol.Diff_id ("d" ^ string_of_int number) in
             ( events
               @ [
                   event
                     (Protocol.Diff_staged { diff; author = By_agent (Agent_id "a1"); claim = ""; hunks = (Staging.of_changes taken).hunks; unshown = None });
                   event (Protocol.Diff_applied { diff; checkout = root; files = Staging.Landed.files taken });
                 ],
               number + 1 ))
       ([], 0) steps)

let shown events =
  List.concat_map
    (fun (event : Protocol.event) ->
      match event.body with Diff_staged { diff; hunks; _ } -> List.map (fun (hunk : Protocol.hunk) -> (diff, hunk.file)) hunks | _ -> [])
    events

let ruled ruling events (diff, file) =
  match Staging.Landed.ruled diff ~file ruling (Staging.Landed.of_events events) with
  | Error (`Unknown | `Kept_later | `Not_applied) -> Error `Refused
  | Error `Decided -> Ok (events, `Decided)
  | Ok step -> (
      match Lwt_main.run (Staging.Landed.carried step) with
      | Error `Moved -> Error `Refused
      | Ok () ->
          let diffs = match step with Kept -> [ diff ] | Restored { diffs; _ } -> diffs in
          Ok (events @ List.map (fun diff -> event (Protocol.Diff_file_ruled { diff; file; ruling })) diffs, `Done step))

let () =
  Pbt.run
    [
      Test.make ~name:"landed: discarding every file, in any order, puts the tree back byte for byte" ~count:(Pbt.count 200)
        Gen.(triple tree steps int)
        (fun (original, steps, seed) ->
          let root = planted original in
          let events = applied root steps in
          let order = Gen.generate1 ~rand:(Random.State.make [| seed |]) (Gen.shuffle_list (shown events)) in
          match List.fold_left (fun found pair -> Result.bind found (fun events -> Result.map fst (ruled File_discard events pair))) (Ok events) order with
          | Ok _ -> on_disk root = sorted original
          | Error `Refused -> false);
      Test.make ~name:"landed: accepting never writes" ~count:(Pbt.count 200) Gen.(pair tree steps) (fun (original, steps) ->
          let root = planted original in
          let events = applied root steps in
          let before = on_disk root in
          match
            List.fold_left
              (fun found pair ->
                Result.bind found (fun events ->
                    Result.bind (ruled File_accept events pair) (function
                      | events, `Done Staging.Landed.Kept -> Ok events
                      | _, (`Done (Restored _) | `Decided) -> Error `Refused)))
              (Ok events) (shown events)
          with
          | Ok _ -> on_disk root = before
          | Error `Refused -> false);
      Test.make ~name:"landed: a discard after an outside change is refused and writes nothing" ~count:(Pbt.count 200)
        Gen.(triple tree steps nat)
        (fun (original, steps, pick) ->
          let root = planted original in
          let events = applied root steps in
          match shown events with
          | [] -> true
          | pairs ->
              let ((_, file) as pair) = List.nth pairs (pick mod List.length pairs) in
              placed root (file, "an outside change\n");
              let before = on_disk root in
              (match ruled File_discard events pair with Error `Refused -> true | Ok _ -> false) && on_disk root = before);
    ]
