type t = { events : Protocol.event list; lines : (int, string) Hashtbl.t }

type error = Unreadable of string

let path ~project = List.fold_left Filename.concat project [ ".teaide"; "log"; "events.jsonl" ]

let made pairs =
  let lines = Hashtbl.create (List.length pairs) in
  List.iter (fun ((event : Protocol.event), line) -> Hashtbl.replace lines event.seq line) pairs;
  { events = List.map fst pairs; lines }

let of_lines lines =
  made
    (List.filter_map
       (fun line ->
         match Yojson.Safe.from_string line with
         | exception Yojson.Json_error _ -> None
         | json -> Option.map (fun event -> (Older.found event, line)) (Result.to_option (Older.read Protocol.event_parsed ~convert:Older.event json)))
       lines)

let read file =
  match In_channel.with_open_bin file In_channel.input_all with
  | exception Sys_error report -> Error (`Journal (Unreadable report))
  | text ->
      let ended = match String.rindex_opt text '\n' with Some at -> String.sub text 0 at | None -> "" in
      Ok (of_lines (List.filter (fun line -> line <> "") (String.split_on_char '\n' ended)))

let before t =
  let lines = Hashtbl.copy t.lines in
  Hashtbl.filter_map_inplace (fun _ line -> Some (Yojson.Safe.to_string (Older.event_before (Yojson.Safe.from_string line)))) lines;
  { t with lines }

let events t = t.events
let line t seq = Hashtbl.find_opt t.lines seq

let upto t last =
  made (List.filter_map (fun (event : Protocol.event) -> match event.seq <= last with true -> Option.map (fun line -> (event, line)) (line t event.seq) | false -> None) t.events)

let last t = List.fold_left (fun highest (event : Protocol.event) -> max highest event.seq) 0 t.events
let explained (Unreadable report) = "the journal is not readable: " ^ report
