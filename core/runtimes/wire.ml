open Lwt.Syntax

type line = To of Yojson.Safe.t | From of Yojson.Safe.t

(** A tape being played: what is left of it, each JSON-RPC id the tape used mapped to the one TeaIDE sent, and the
    lines released so far. *)
type tape = {
  mutable rest : line list;
  mutable ids : (Yojson.Safe.t * Yojson.Safe.t) list;
  released : Yojson.Safe.t Lwt_stream.t;
  push : Yojson.Safe.t option -> unit;
}

type source =
  | Process of { process : Lwt_process.process; recording : Out_channel.t option }
  | Played of tape

type t = { source : source; mutable sent : Yojson.Safe.t list }

let recorded recording key json =
  Option.iter
    (fun channel ->
      try
        Out_channel.output_string channel (Yojson.Safe.to_string (`Assoc [ (key, json) ]) ^ "\n");
        Out_channel.flush channel
      with Sys_error _ -> ())
    recording

let spawned =
  let opened = ref 0 in
  fun ?cwd ?environment ~name program args ->
    let process = Lwt_process.open_process ?cwd ?env:environment (program, Array.of_list (program :: args)) in
    let recording =
      Option.bind (Sys.getenv_opt "TEAIDE_WIRE_RECORD") (function
        | "" -> None
        | folder -> (
            incr opened;
            let path = Filename.concat folder (Printf.sprintf "%s-%d-%d.jsonl" name (Unix.getpid ()) !opened) in
            try
              let channel = Out_channel.open_gen [ Open_wronly; Open_creat; Open_trunc; Open_text ] 0o600 path in
              Out_channel.output_string channel (Yojson.Safe.to_string (`Assoc [ ("argv", `List (List.map (fun arg -> `String arg) (program :: args))) ]) ^ "\n");
              Some channel
            with Sys_error _ -> None))
    in
    { source = Process { process; recording }; sent = [] }

let release tape =
  let rec next () =
    match tape.rest with
    | From json :: rest ->
        tape.rest <- rest;
        let mapped =
          match json with
          | `Assoc fields when List.mem_assoc "id" fields && not (List.mem_assoc "method" fields) ->
              `Assoc (List.map (fun (key, value) -> (key, if key = "id" then Option.value ~default:value (List.assoc_opt value tape.ids) else value)) fields)
          | other -> other
        in
        tape.push (Some mapped);
        next ()
    | [] -> tape.push None
    | To _ :: _ -> ()
  in
  next ()

let taped lines =
  let released, push = Lwt_stream.create () in
  let tape = { rest = lines; ids = []; released; push } in
  release tape;
  { source = Played tape; sent = [] }

let tape_of_file path =
  List.filter_map
    (fun line ->
      match Yojson.Safe.from_string line with
      | `Assoc [ ("to", json) ] -> Some (To json)
      | `Assoc [ ("from", json) ] -> Some (From json)
      | _ | (exception Yojson.Json_error _) -> None)
    (List.filter (fun line -> String.trim line <> "") (In_channel.with_open_text path In_channel.input_lines))

let send t json =
  t.sent <- t.sent @ [ json ];
  match t.source with
  | Process { process; recording } ->
      recorded recording "to" json;
      Lwt_io.write_line process#stdin (Yojson.Safe.to_string json)
  | Played tape -> (
      let rec fits expected actual =
        match (expected, actual) with
        | `Assoc wanted, `Assoc given -> List.for_all (fun (key, value) -> Option.fold ~none:false ~some:(fits value) (List.assoc_opt key given)) wanted
        | `List wanted, `List given -> List.length wanted = List.length given && List.for_all2 fits wanted given
        | wanted, given -> wanted = given
      in
      let unnumbered = function `Assoc fields -> `Assoc (List.remove_assoc "id" fields) | other -> other in
      match tape.rest with
      | To expected :: rest when fits (unnumbered expected) json ->
          tape.rest <- rest;
          (match (expected, json) with
          | `Assoc wanted, `Assoc given -> (
              match (List.assoc_opt "id" wanted, List.assoc_opt "id" given) with
              | Some taped, Some sent -> tape.ids <- (taped, sent) :: tape.ids
              | _ -> ())
          | _ -> ());
          release tape;
          Lwt.return_unit
      | To expected :: _ -> Lwt.fail_with ("the tape expected " ^ Yojson.Safe.to_string expected ^ " but TeaIDE sent " ^ Yojson.Safe.to_string json)
      | From _ :: _ | [] -> Lwt.fail_with ("the tape expected nothing more but TeaIDE sent " ^ Yojson.Safe.to_string json))

let receive t =
  match t.source with
  | Played tape -> Lwt_stream.get tape.released
  | Process { process; recording } ->
      let rec next () =
        let* line = Lwt.catch (fun () -> Lwt_io.read_line_opt process#stdout) (fun _ -> Lwt.return_none) in
        match line with
        | None -> Lwt.return_none
        | Some line -> (
            match Yojson.Safe.from_string line with
            | json ->
                recorded recording "from" json;
                Lwt.return_some json
            | exception Yojson.Json_error _ -> next ())
      in
      next ()

let close t =
  match t.source with
  | Played tape ->
      tape.rest <- [];
      (try tape.push None with Lwt_stream.Closed -> ());
      Lwt.return_unit
  | Process { process; recording } ->
      let* () = Lwt.catch (fun () -> Lwt_io.close process#stdin) (fun _ -> Lwt.return_unit) in
      let* () = Lwt.pick [ Lwt.map ignore (Lwt.catch (fun () -> process#status) (fun _ -> Lwt.return (Unix.WEXITED 0))); Lwt.map (fun () -> process#terminate) (Lwt_unix.sleep 5.) ] in
      Option.iter (fun channel -> try Out_channel.close channel with Sys_error _ -> ()) recording;
      Lwt.catch (fun () -> Lwt.map ignore process#close) (fun _ -> Lwt.return_unit)

let sent t = t.sent
