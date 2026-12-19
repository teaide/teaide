type format = Json [@name "json"] | Html [@name "html"] [@@deriving json, enumerate] [@@compact_variants]

type error = Unreadable of Journal.error | Unwritable of { path : string; report : string } | Unordered of Period.error | Not_a_day of string

type written = { json : string; html : string; pack : Pack.t }

let text format pack = match format with Json -> Yojson.Safe.pretty_to_string (Pack.to_json pack) ^ "\n" | Html -> Report.html pack

let pack ~project ~now scope filters =
  match Journal.read (Journal.path ~project) with
  | Error (`Journal error) -> Error (`Export (Unreadable error))
  | Ok journal -> Ok (Pack.make ~folder:project ~generated:now scope filters journal)

let file path contents =
  match Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o644 path (fun channel -> Out_channel.output_string channel contents) with
  | exception Sys_error report -> Error (`Export (Unwritable { path; report }))
  | () -> Ok ()

let beside ~project ~now scope filters =
  Result.bind (pack ~project ~now scope filters) (fun pack ->
      let folder = List.fold_left Filename.concat project [ ".teaide"; "evidence" ] in
      let name =
        match scope with
        | Period period -> Printf.sprintf "evidence-%s-to-%s" (Day.to_string period.from) (Day.to_string period.until)
        | Change change -> "evidence-" ^ String.map (function ('a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_') as c -> c | _ -> '_') change
      in
      let json = Filename.concat folder (name ^ ".json") and html = Filename.concat folder (name ^ ".html") in
      match match Sys.file_exists folder with true -> () | false -> Sys.mkdir folder 0o755 with
      | exception Sys_error report -> Error (`Export (Unwritable { path = folder; report }))
      | () -> Result.bind (file json (text Json pack)) (fun () -> Result.map (fun () -> { json; html; pack }) (file html (text Html pack))))

let scope ~now (asked : Protocol.evidence_scope) =
  match asked with
  | Evidence_this_month -> Ok (Pack.Period (Period.this_month ~now))
  | Evidence_last_month -> Ok (Pack.Period (Period.last_month ~now))
  | Evidence_change { diff = Diff_id change } -> Ok (Pack.Change change)
  | Evidence_period { from; until } -> (
      match (Day.of_string from, Day.of_string until) with
      | Some from, Some until -> Result.map_error (fun (`Period error) -> `Export (Unordered error)) (Result.map (fun period -> Pack.Period period) (Period.make ~from ~until))
      | None, _ -> Error (`Export (Not_a_day from))
      | _, None -> Error (`Export (Not_a_day until)))

let explained = function
  | Unreadable error -> Journal.explained error
  | Unwritable { path; report } -> Printf.sprintf "%s is not written: %s" path report
  | Unordered error -> Period.explained error
  | Not_a_day given -> Printf.sprintf "%s is not a day written YYYY-MM-DD" given
