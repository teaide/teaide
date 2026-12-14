module Files = Map.Make (String)

type error = Unwritable of { path : string; report : string }
type t = { folder : string; mutable ledger : Ledger.t; mutable seen : (float * int) Files.t; mutable clock : Chat.Stamp.t }

let refresh t =
  let names = match Sys.readdir t.folder with names -> List.filter (fun name -> Filename.extension name = ".jsonl") (Array.to_list names) | exception Sys_error _ -> [] in
  let fresh =
    List.concat_map
      (fun name ->
        let path = Filename.concat t.folder name in
        match Unix.stat path with
        | exception Unix.Unix_error _ -> []
        | { st_mtime; st_size; _ } when Files.find_opt name t.seen = Some (st_mtime, st_size) -> []
        | { st_mtime; st_size; _ } -> (
            t.seen <- Files.add name (st_mtime, st_size) t.seen;
            match In_channel.with_open_bin path In_channel.input_all with
            | exception Sys_error _ -> []
            | text ->
                let today = Option.value ~default:text (Older.lines Event.of_json ~convert:(fun json -> Older.value Older.work_event json) text) in
                Ledger.unknown t.ledger (fst (Sheet.read ~of_json:Event.of_json today))))
      (List.sort compare names)
  in
  t.ledger <- List.fold_left (fun ledger event -> Ledger.add event ledger) t.ledger fresh;
  t.clock <- Chat.Stamp.later t.clock (Ledger.clock t.ledger);
  fresh

let open_ ~folder =
  let t = { folder; ledger = Ledger.empty; seen = Files.empty; clock = Chat.Stamp.zero } in
  ignore (refresh t);
  t

let ledger t = t.ledger

let stamp t =
  t.clock <- Chat.Stamp.next t.clock ~now:(int_of_float (Unix.gettimeofday () *. 1000.));
  t.clock

let record t events =
  let fresh = Ledger.unknown t.ledger events in
  t.ledger <- List.fold_left (fun ledger event -> Ledger.add event ledger) t.ledger fresh;
  t.clock <- Chat.Stamp.later t.clock (Ledger.clock t.ledger);
  let subjects = List.sort_uniq Chat.Ulid.compare (List.map (fun (event : Event.t) -> event.subject) fresh) in
  let written path text =
    match
      (try Unix.mkdir t.folder 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
      Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text)
    with
    | () -> Ok ()
    | exception (Sys_error report | Unix.Unix_error (_, report, _)) -> Error (`Store (Unwritable { path; report }))
  in
  List.fold_left
    (fun outcome subject ->
      Result.bind outcome (fun () ->
          let name = Chat.Ulid.to_string subject ^ ".jsonl" in
          let path = Filename.concat t.folder name in
          Result.map
            (fun () -> Option.iter (fun ({ Unix.st_mtime; st_size; _ } : Unix.stats) -> t.seen <- Files.add name (st_mtime, st_size) t.seen) (try Some (Unix.stat path) with Unix.Unix_error _ -> None))
            (written path (Sheet.write ~to_json:Event.to_json ~compare:Event.compare (Ledger.of_subject t.ledger subject)))))
    (match fresh with [] -> Ok () | _ :: _ -> written (Filename.concat t.folder ".gitattributes") "*.jsonl merge=union\n")
    subjects
