type mend = { backup : string; lines : int list }

type t = {
  events : Protocol.event Dynarray.t;
  channel : Out_channel.t;
  grown : unit Lwt_condition.t;
  mended : mend option;
}

type damage = Not_json of string | Not_event of Protocol.fault | Out_of_order of int
type error = Unreadable of string | Corrupt of { line : int; damage : damage }

let open_ ~dir =
  let folder = Filename.concat (Filename.concat dir ".teaide") "log" in
  let path = Filename.concat folder "events.jsonl" in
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
               Result.bind loaded (fun (kept, strays) ->
                   match Protocol.event_of_json (Yojson.Safe.from_string text) with
                   | Ok event when event.seq = Dynarray.length events + 1 ->
                       Dynarray.add_last events event;
                       Ok (text :: kept, strays)
                   | Ok event when event.seq >= 1 && event.seq <= Dynarray.length events -> Ok (kept, line :: strays)
                   | Ok event -> Error (`Log (Corrupt { line; damage = Out_of_order event.seq }))
                   | Error (`Protocol fault) -> Error (`Log (Corrupt { line; damage = Not_event fault }))
                   | exception Yojson.Json_error report -> Error (`Log (Corrupt { line; damage = Not_json report }))))
             (Ok ([], []))
      in
      Result.bind loaded (fun (kept, strays) ->
          match
            let mended =
              match strays with
              | [] ->
                  if String.length complete < String.length text then Unix.truncate path (String.length complete);
                  None
              | _ :: _ ->
                  let backup = Printf.sprintf "%s.%d.bak" path (int_of_float (Unix.gettimeofday () *. 1000.)) in
                  let fresh = path ^ ".part" in
                  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o600 backup (fun channel -> Out_channel.output_string channel text);
                  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 fresh (fun channel ->
                      List.iter (fun line -> Out_channel.output_string channel (line ^ "\n")) (List.rev kept));
                  Sys.rename fresh path;
                  Some { backup; lines = List.rev strays }
            in
            (mended, Out_channel.open_gen [ Open_wronly; Open_append; Open_creat; Open_binary ] 0o600 path)
          with
          | exception (Sys_error reason | Unix.Unix_error (_, _, reason)) ->
              Error (`Log (Unreadable reason))
          | mended, channel -> Ok { events; channel; grown = Lwt_condition.create (); mended }))

let mended t = t.mended

let append t ~session body =
  let event =
    { Protocol.seq = Dynarray.length t.events + 1; ts = Unix.gettimeofday (); session; body }
  in
  Out_channel.output_string t.channel (Yojson.Safe.to_string (Protocol.event_to_json event) ^ "\n");
  Out_channel.flush t.channel;
  Dynarray.add_last t.events event;
  Lwt_condition.broadcast t.grown ();
  event

let last t = Dynarray.length t.events

let since t seq =
  List.init (max 0 (last t - seq)) (fun at -> Dynarray.get t.events (seq + at))

let rec after t seq =
  if last t > seq then Lwt.return (since t seq)
  else Lwt.bind (Lwt_condition.wait t.grown) (fun () -> after t seq)

let rec awaited t ~from pick =
  Lwt.bind (after t from) (fun events ->
      Option.fold
        ~none:(awaited t ~from:(from + List.length events) pick)
        ~some:Lwt.return
        (List.find_map (fun (event : Protocol.event) -> pick event.body) events))
