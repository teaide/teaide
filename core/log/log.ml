open Jsonkit.Primitives
open Derived.Lenient

type provenance = {
  seq : int option; [@option]
  ts : float option; [@option]
  session : string option; [@option]
  kind : string option; [@option]
}
[@@deriving of_json]

type mend = { backup : string; lines : int list }

type t = {
  events : Protocol.event Dynarray.t;
  channel : Out_channel.t;
  aside : string;
  grown : unit Lwt_condition.t;
  mended : mend option;
}

type error = Unreadable of string | Out_of_order of { line : int; seq : int }

let cap = 8 * 1024 * 1024

let set_aside ~aside ~seq ~ts ~session ~kind ~reason text =
  let file = Filename.concat aside (Printf.sprintf "%d.line" seq) in
  (match Sys.file_exists aside with true -> () | false -> Sys.mkdir aside 0o700);
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 file (fun channel -> Out_channel.output_string channel text);
  { Protocol.seq; ts; session; body = Log_set_aside { kind; reason; bytes = String.length text; file } }

let open_ ~dir =
  let folder = Filename.concat (Filename.concat dir ".teaide") "log" in
  let path = Filename.concat folder "events.jsonl" and aside = Filename.concat folder "set-aside" in
  let rec made dir =
    if not (Sys.file_exists dir) then (
      made (Filename.dirname dir);
      Sys.mkdir dir 0o700)
  in
  match
    made folder;
    if Sys.file_exists path then In_channel.with_open_bin path In_channel.input_all else ""
  with
  | exception Sys_error reason -> Error (`Log (Unreadable reason))
  | text -> (
      let complete =
        match String.rindex_opt text '\n' with
        | Some at -> String.sub text 0 (at + 1)
        | None -> ""
      in
      let events = Dynarray.create () in
      let loaded =
        String.split_on_char '\n' complete
        |> List.filter (fun line -> line <> "")
        |> List.mapi (fun at line -> (at + 1, line))
        |> List.fold_left
             (fun loaded (line, text) ->
               Result.bind loaded (fun (kept, strays, mended) ->
                   let expected = Dynarray.length events + 1 in
                   let parsed =
                     match (String.length text > cap, String.is_valid_utf_8 text) with
                     | true, _ -> Error (Protocol.Set_aside_too_large, None)
                     | false, false -> Error (Set_aside_not_utf8, None)
                     | false, true -> (
                         match Yojson.Safe.from_string text with
                         | exception Yojson.Json_error report -> Error (Set_aside_not_json { report }, None)
                         | json ->
                             Result.map_error
                               (fun (`Protocol fault) ->
                                 let report = match (fault : Protocol.fault) with Unknown_kind { kind } -> "unknown kind " ^ kind | Misshapen { report } -> report in
                                 (Protocol.Set_aside_not_event { report }, Some json))
                               (Older.read Protocol.event_parsed ~convert:Older.event json))
                   in
                   match parsed with
                   | Ok found when (Older.found found).Protocol.seq = expected -> (
                       Dynarray.add_last events (Older.found found);
                       match found with
                       | Current _ -> Ok (text :: kept, strays, mended)
                       | Converted { json; value = _ } -> Ok (Yojson.Safe.to_string json :: kept, strays, `Converted))
                   | Ok found -> (
                       match (Older.found found).seq with
                       | seq when seq >= 1 && seq < expected -> Ok (kept, line :: strays, mended)
                       | seq -> Error (`Log (Out_of_order { line; seq })))
                   | Error (reason, json) ->
                       let meta =
                         Option.value ~default:{ seq = None; ts = None; session = None; kind = None }
                           (Option.bind json (fun json -> Result.to_option (Derived.read provenance_of_json json)))
                       in
                       (match meta.seq with
                       | Some seq when seq >= 1 && seq < expected -> Ok (kept, line :: strays, mended)
                       | _ ->
                           let last_ts = Option.fold ~none:0. ~some:(fun (last : Protocol.event) -> last.ts) (Dynarray.find_last events) in
                           let event =
                             set_aside ~aside ~seq:expected
                               ~ts:(Option.value ~default:last_ts meta.ts)
                               ~session:(Protocol.Session_id (Option.value ~default:"log" meta.session))
                               ~kind:meta.kind ~reason text
                           in
                           Dynarray.add_last events event;
                           let rewritten = match mended with `Converted -> `Converted | `Kept | `Rewritten -> `Rewritten in
                           Ok (Yojson.Safe.to_string (Protocol.event_to_json event) :: kept, strays, rewritten))))
             (Ok ([], [], `Kept))
      in
      Result.bind loaded (fun (kept, strays, rewritten) ->
          match
            let rewrite () =
              let lines = String.concat "" (List.rev_map (fun line -> line ^ "\n") kept) in
              match rewritten with
              | `Converted -> Result.iter_error (fun (`Older report) -> raise (Sys_error report)) (Older.replace ~path ~was:text lines)
              | `Kept | `Rewritten ->
                  let fresh = path ^ ".part" in
                  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 fresh (fun channel -> Out_channel.output_string channel lines);
                  Sys.rename fresh path
            in
            let mended =
              match (strays, rewritten) with
              | [], `Kept ->
                  if String.length complete < String.length text then Unix.truncate path (String.length complete);
                  None
              | [], (`Rewritten | `Converted) ->
                  rewrite ();
                  None
              | _ :: _, (`Kept | `Rewritten | `Converted) ->
                  let backup = Printf.sprintf "%s.%d.bak" path (Instant.to_ms (Instant.now ())) in
                  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o600 backup (fun channel -> Out_channel.output_string channel text);
                  rewrite ();
                  Some { backup; lines = List.rev strays }
            in
            (mended, Out_channel.open_gen [ Open_wronly; Open_append; Open_creat; Open_binary ] 0o600 path)
          with
          | exception (Sys_error reason | Unix.Unix_error (_, _, reason)) -> Error (`Log (Unreadable reason))
          | mended, channel -> Ok { events; channel; aside; grown = Lwt_condition.create (); mended }))

let mended t = t.mended
let close t = Out_channel.close_noerr t.channel

let append t ~session body =
  let rec written json =
    let utf8 text =
      match String.is_valid_utf_8 text with
      | true -> text
      | false ->
          let buffer = Buffer.create (String.length text) in
          let rec copied at =
            match at < String.length text with
            | false -> Buffer.contents buffer
            | true ->
                let decoded = String.get_utf_8_uchar text at in
                (match Uchar.utf_decode_is_valid decoded with
                | true -> Buffer.add_utf_8_uchar buffer (Uchar.utf_decode_uchar decoded)
                | false -> Buffer.add_utf_8_uchar buffer Uchar.rep);
                copied (at + Uchar.utf_decode_length decoded)
          in
          copied 0
    in
    match json with
    | `String text -> `String (utf8 text)
    | `List items -> `List (List.map written items)
    | other -> Derived.Object.map (fun (name, value) -> (utf8 name, written value)) other
  in
  let given = { Protocol.seq = Dynarray.length t.events + 1; ts = Unix.gettimeofday (); session; body } in
  let json = written (Protocol.event_to_json given) in
  let line = Yojson.Safe.to_string json in
  let event =
    match String.length line > cap with
    | true ->
        set_aside ~aside:t.aside ~seq:given.seq ~ts:given.ts ~session ~kind:(Some (Protocol.event_kind given)) ~reason:Set_aside_too_large
          line
    | false -> Result.value ~default:given (Protocol.event_parsed json)
  in
  Out_channel.output_string t.channel (Yojson.Safe.to_string (Protocol.event_to_json event) ^ "\n");
  Out_channel.flush t.channel;
  Dynarray.add_last t.events event;
  Lwt_condition.broadcast t.grown ();
  event

let last t = Dynarray.length t.events

let since t seq =
  List.init (max 0 (last t - seq)) (fun at -> Dynarray.get t.events (seq + at))

(** What a widget's event restates each time the widget starts. *)
type standing = Installed of Protocol.widget_id | Live of Protocol.widget_id

let settled events =
  let standing (event : Protocol.event) =
    match event.body with
    | Widget_installed { widget; _ } -> Some (Installed widget)
    | Widget_live { widget; _ } -> Some (Live widget)
    | _ -> None
  in
  let ends = Hashtbl.create 64 in
  List.iter
    (fun (event : Protocol.event) ->
      Option.iter
        (fun standing -> Hashtbl.replace ends standing (Option.fold ~none:event.seq ~some:fst (Hashtbl.find_opt ends standing), event.seq))
        (standing event))
    events;
  List.filter
    (fun (event : Protocol.event) ->
      match Option.bind (standing event) (Hashtbl.find_opt ends) with Some (first, last) -> event.seq = first || event.seq = last | None -> true)
    events

let rec after t seq =
  if last t > seq then Lwt.return (since t seq)
  else Lwt.bind (Lwt_condition.wait t.grown) (fun () -> after t seq)

let awaited t ~from pick =
  let answer, answered = Lwt.task () in
  let rec looked from =
    Lwt.bind (after t from) (fun events ->
        match Lwt.state answer with
        | Return _ | Fail _ -> Lwt.return_unit
        | Sleep -> (
            match List.find_map (fun (event : Protocol.event) -> pick event.body) events with
            | None -> looked (from + List.length events)
            | Some found ->
                Lwt.wakeup_later answered found;
                Lwt.return_unit))
  in
  let looking = looked from in
  Lwt.on_failure looking (fun problem -> match Lwt.state answer with Sleep -> Lwt.wakeup_later_exn answered problem | Return _ | Fail _ -> ());
  Lwt.on_cancel answer (fun () -> Lwt.cancel looking);
  answer
