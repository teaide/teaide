type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }
type published = Written | Held of (Ulid.t * Redaction.refusal) list

type t = {
  journal : string;
  sheets : string;
  inbox : string;
  mutable ledger : Ledger.t;
  mutable seen : (string * (float * int)) list;
  arrived : Event.t Dynarray.t;
  mutable last : Stamp.t;
  grew : unit Lwt_condition.t;
}

let unwritable path report = Error (`Store (Unwritable { path; report }))

let made dir =
  let rec made dir =
    if not (Sys.file_exists dir) then (
      made (Filename.dirname dir);
      Sys.mkdir dir 0o755)
  in
  match made dir with () -> Ok () | exception Sys_error report -> unwritable dir report

let record t events =
  match Ledger.unknown t.ledger events with
  | [] -> Ok ()
  | fresh -> (
      match
        Out_channel.with_open_gen [ Open_wronly; Open_append; Open_creat; Open_binary ] 0o600 t.journal (fun channel ->
            Out_channel.output_string channel (Sheet.write fresh);
            Out_channel.flush channel)
      with
      | exception Sys_error report -> unwritable t.journal report
      | () ->
          t.ledger <- List.fold_left (fun ledger event -> Ledger.add event ledger) t.ledger fresh;
          Dynarray.append_list t.arrived fresh;
          Lwt_condition.broadcast t.grew ();
          Ok ())

let converted json = Older.value Older.chat_event json

let today text = Option.value ~default:text (Older.lines Event.of_json ~convert:converted text)

let inbox home = List.fold_left Filename.concat home [ ".teaide"; "chat"; "inbox" ]

let delivered t =
  match Sys.readdir t.inbox with
  | exception Sys_error _ -> Ok 0
  | names ->
      List.fold_left
        (fun added name ->
          Result.bind added (fun added ->
              let path = Filename.concat t.inbox name in
              match In_channel.with_open_bin path In_channel.input_all with
              | exception Sys_error report -> Error (`Store (Unreadable { path; report }))
              | text ->
                  let events, _ = Sheet.read (today text) in
                  let before = Dynarray.length t.arrived in
                  Result.bind (record t events) (fun () ->
                      match Sys.remove path with
                      | () -> Ok (added + Dynarray.length t.arrived - before)
                      | exception Sys_error report -> unwritable path report)))
        (Ok 0)
        (List.sort String.compare (List.filter (fun name -> Filename.check_suffix name ".jsonl") (Array.to_list names)))

let deliver ~home events =
  let folder = inbox home in
  let open Result.Syntax in
  let* () = made folder in
  let path = Filename.concat folder (Ulid.to_string (Ulid.fresh ~time:(Instant.to_ms (Instant.now ()))) ^ ".jsonl") in
  let temporary = Filename.concat folder ("." ^ Filename.basename path ^ ".part") in
  match
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel -> Out_channel.output_string channel (Sheet.write events));
    Sys.rename temporary path
  with
  | () -> Ok ()
  | exception Sys_error report -> unwritable path report

let import t =
  Result.bind (delivered t) (fun handed ->
  Result.map (fun added -> handed + added) @@
  match Sys.readdir t.sheets with
  | exception Sys_error _ -> Ok 0
  | names ->
      List.fold_left
        (fun added name ->
          Result.bind added (fun added ->
              let path = Filename.concat t.sheets name in
              match Unix.stat path with
              | exception Unix.Unix_error _ -> Ok added
              | { st_mtime; st_size; _ } when List.assoc_opt name t.seen = Some (st_mtime, st_size) -> Ok added
              | { st_mtime; st_size; _ } -> (
                  match In_channel.with_open_bin path In_channel.input_all with
                  | exception Sys_error report -> Error (`Store (Unreadable { path; report }))
                  | text ->
                      let events, _ = Sheet.read (today text) in
                      let before = Dynarray.length t.arrived in
                      Result.map
                        (fun () ->
                          t.seen <- (name, (st_mtime, st_size)) :: List.remove_assoc name t.seen;
                          added + Dynarray.length t.arrived - before)
                        (record t events))))
        (Ok 0)
        (List.sort String.compare (List.filter (fun name -> Filename.check_suffix name ".jsonl") (Array.to_list names))))

let open_ ~home =
  let folder = Filename.concat home ".teaide" in
  let journal = Filename.concat (Filename.concat folder "chat") "journal.jsonl" in
  let open Result.Syntax in
  let* () = made (Filename.dirname journal) in
  let* text =
    match In_channel.with_open_bin journal In_channel.input_all with
    | text -> Ok text
    | exception Sys_error _ when not (Sys.file_exists journal) -> Ok ""
    | exception Sys_error report -> Error (`Store (Unreadable { path = journal; report }))
  in
  let complete = match String.rindex_opt text '\n' with Some at -> String.sub text 0 (at + 1) | None -> "" in
  let* () =
    if String.length complete < String.length text then
      match Unix.truncate journal (String.length complete) with () -> Ok () | exception Unix.Unix_error (_, _, report) -> unwritable journal report
    else Ok ()
  in
  let events, _ = Sheet.read (Older.journal ~path:journal Event.of_json ~convert:converted complete) in
  let ledger = List.fold_left (fun ledger event -> Ledger.add event ledger) Ledger.empty events in
  let arrived = Dynarray.of_list (Ledger.events ledger) in
  let t =
    {
      journal;
      sheets = Filename.concat folder "threads";
      inbox = inbox home;
      ledger;
      seen = [];
      arrived;
      last = Ledger.clock ledger;
      grew = Lwt_condition.create ();
    }
  in
  Result.map (fun _ -> t) (import t)

let ledger t = t.ledger
let sheet t id = Filename.concat t.sheets (Ulid.to_string id ^ ".jsonl")

let publish t ~secrets id =
  let path = sheet t id in
  let events = List.filter (fun event -> Event.reach event = Published) (Ledger.of_conversation t.ledger id) in
  let kept, held =
    List.partition_map
      (fun (event : Event.t) ->
        Result.fold ~ok:Either.left ~error:(fun (`Redaction refusal) -> Either.right (event.id, refusal)) (Redaction.published secrets event))
      events
  in
  let open Result.Syntax in
  let* () = made t.sheets in
  let attributes = Filename.concat t.sheets ".gitattributes" in
  match
    if not (Sys.file_exists attributes) then
      Out_channel.with_open_text attributes (fun channel -> Out_channel.output_string channel "*.jsonl merge=union\n");
    let temporary = path ^ ".tmp" in
    Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel (Sheet.write kept));
    Sys.rename temporary path;
    Unix.stat path
  with
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> unwritable path report
  | { st_mtime; st_size; _ } ->
      let name = Filename.basename path in
      t.seen <- (name, (st_mtime, st_size)) :: List.remove_assoc name t.seen;
      Ok (match held with [] -> Written | _ :: _ -> Held held)

let withdraw t id =
  let path = sheet t id in
  match Sys.remove path with
  | () -> Ok ()
  | exception Sys_error _ when not (Sys.file_exists path) -> Ok ()
  | exception Sys_error report -> unwritable path report

let stamp t =
  let next = Stamp.next (Stamp.later t.last (Ledger.clock t.ledger)) ~now:(Instant.to_ms (Instant.now ())) in
  t.last <- next;
  next

let version t = Dynarray.length t.arrived
let since t seen = List.init (max 0 (Dynarray.length t.arrived - seen)) (fun at -> Dynarray.get t.arrived (seen + at))

let rec grown t seen =
  if Dynarray.length t.arrived > seen then Lwt.return_unit else Lwt.bind (Lwt_condition.wait t.grew) (fun () -> grown t seen)

let conversations ~home =
  let folder = Filename.concat home ".teaide" in
  let journal = List.fold_left Filename.concat folder [ "chat"; "journal.jsonl" ] in
  let sheets = Filename.concat folder "threads" in
  let read path text = match In_channel.with_open_bin path In_channel.input_all with exception Sys_error _ -> [] | read -> fst (Sheet.read (text read)) in
  let shared =
    match Sys.readdir sheets with
    | exception Sys_error _ -> []
    | names -> List.concat_map (fun name -> if Filename.check_suffix name ".jsonl" then read (Filename.concat sheets name) today else []) (Array.to_list names)
  in
  let events = read journal (Older.journal ~path:journal Event.of_json ~convert:converted) @ shared in
  List.length (Ledger.conversations (List.fold_left (fun ledger event -> Ledger.add event ledger) Ledger.empty events))
