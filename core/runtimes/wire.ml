open Lwt.Syntax
open Jsonkit.Primitives

type line = To of Derived.Foreign.t | From of Derived.Foreign.t

(** The lines of a tape's file, each an object of one field: how the process was started, and what went each way. *)

type started = { argv : string list } [@@deriving to_json]
type given = { to_ : Derived.Foreign.t [@key "to"] } [@@deriving json] [@@disallow_extra_fields]
type said = { from : Derived.Foreign.t } [@@deriving json] [@@disallow_extra_fields]

(** A tape being played: what is left of it, each JSON-RPC id the tape used mapped to the one TeaIDE sent, and the
    lines released so far. *)
type tape = {
  mutable rest : line list;
  mutable ids : (Yojson.Basic.t * Yojson.Basic.t) list;
  mutable sent : Yojson.Basic.t list;  (** What TeaIDE sent so far, the last first. *)
  released : Derived.Foreign.t Lwt_stream.t;
  push : Derived.Foreign.t option -> unit;
}

type source =
  | Process of { process : Lwt_process.process_full; stderr : Last_words.t; recording : Out_channel.t option }
  | Played of tape

type t = source

let recorded recording line =
  Option.iter
    (fun channel ->
      try
        Out_channel.output_string channel (Yojson.Basic.to_string line ^ "\n");
        Out_channel.flush channel
      with Sys_error _ -> ())
    recording

let running : (int, Lwt_process.process_full) Hashtbl.t = Hashtbl.create 4

let spawned =
  let opened = ref 0 in
  fun ?cwd ?environment ~name program args ->
    let process = Lwt_process.open_process_full ?cwd ?env:environment (program, Array.of_list (program :: args)) in
    Hashtbl.replace running process#pid process;
    Lwt.on_termination process#status (fun () -> Hashtbl.remove running process#pid);
    let recording =
      Option.bind (Sys.getenv_opt "TEAIDE_WIRE_RECORD") (function
        | "" -> None
        | folder -> (
            incr opened;
            let path = Filename.concat folder (Printf.sprintf "%s-%d-%d.jsonl" name (Unix.getpid ()) !opened) in
            try
              let channel = Out_channel.open_gen [ Open_wronly; Open_creat; Open_trunc; Open_text ] 0o600 path in
              Out_channel.output_string channel (Yojson.Basic.to_string (started_to_json { argv = program :: args }) ^ "\n");
              Some channel
            with Sys_error _ -> None))
    in
    Process { process; stderr = Last_words.heard ~name process#stderr; recording }

let release tape =
  let rec next () =
    match tape.rest with
    | From said :: rest ->
        tape.rest <- rest;
        tape.push
          (Some
             (match Json_rpc.read said with
             | Some (Answer { id = Foreign id; result }) ->
                 Derived.Foreign.Foreign (Json_rpc.to_json Bare (Answer { id = Foreign (Option.value ~default:id (List.assoc_opt id tape.ids)); result }))
             | Some (Refusal { id = Foreign id; fault }) ->
                 Derived.Foreign.Foreign (Json_rpc.to_json Bare (Refusal { id = Foreign (Option.value ~default:id (List.assoc_opt id tape.ids)); fault }))
             | Some (Request _ | Notification _) | None -> said));
        next ()
    | [] -> tape.push None
    | To _ :: _ -> ()
  in
  next ()

let taped lines =
  let released, push = Lwt_stream.create () in
  let tape = { rest = lines; ids = []; sent = []; released; push } in
  release tape;
  Played tape

let tape_of_file path =
  List.filter_map
    (fun line ->
      Option.bind (Result.to_option (Derived.parsed Derived.Foreign.of_json line)) (fun line ->
          let read of_json = Result.to_option (Derived.Foreign.read of_json line) in
          Option.fold ~none:(Option.map (fun { from } -> From from) (read said_of_json)) ~some:(fun { to_ } -> Some (To to_)) (read given_of_json)))
    (List.filter (fun line -> String.trim line <> "") (In_channel.with_open_text path In_channel.input_lines))

let send t json =
  match t with
  | Process { process; recording; _ } ->
      recorded recording (given_to_json { to_ = Foreign json });
      Lwt_io.write_line process#stdin (Yojson.Basic.to_string json)
  | Played tape -> (
      tape.sent <- json :: tape.sent;
      let rec fits expected actual =
        match (expected, actual) with
        | `Assoc wanted, `Assoc given -> List.for_all (fun (key, value) -> Option.fold ~none:false ~some:(fits value) (List.assoc_opt key given)) wanted
        | `List wanted, `List given -> List.length wanted = List.length given && List.for_all2 fits wanted given
        | wanted, given -> wanted = given
      in
      let unnumbered = function `Assoc fields -> `Assoc (List.remove_assoc "id" fields) | other -> other in
      let numbered json = match Json_rpc.read (Foreign json) with Some (Request { id; _ } | Answer { id; _ } | Refusal { id; _ }) -> Some id | Some (Notification _) | None -> None in
      match tape.rest with
      | To (Foreign expected) :: rest when fits (unnumbered expected) json ->
          tape.rest <- rest;
          (match (numbered expected, numbered json) with
          | Some (Foreign taped), Some (Foreign sent) -> tape.ids <- (taped, sent) :: tape.ids
          | _ -> ());
          release tape;
          Lwt.return_unit
      | To (Foreign expected) :: _ -> Lwt.fail_with ("the tape expected " ^ Yojson.Basic.to_string expected ^ " but TeaIDE sent " ^ Yojson.Basic.to_string json)
      | From _ :: _ | [] -> Lwt.fail_with ("the tape expected nothing more but TeaIDE sent " ^ Yojson.Basic.to_string json))

let receive t =
  match t with
  | Played tape -> Lwt_stream.get tape.released
  | Process { process; recording; _ } ->
      let rec next () =
        let* line = Lwt.catch (fun () -> Lwt_io.read_line_opt process#stdout) (fun _ -> Lwt.return_none) in
        match line with
        | None -> Lwt.return_none
        | Some line -> (
            match Derived.parsed Derived.Foreign.of_json line with
            | Ok json ->
                recorded recording (said_to_json { from = json });
                Lwt.return_some json
            | Error _ -> next ())
      in
      next ()

let ended t : Problem.ended Lwt.t =
  match t with
  | Played _ -> Lwt.return { Problem.status = WEXITED 0; said = [] }
  | Process { process; stderr; _ } ->
      let* () = Duration.timeout (Duration.of_seconds 2.) ~late:() (Lwt.map ignore (Lwt.protected process#status)) in
      process#terminate;
      let* status = process#status in
      let+ said = Last_words.said stderr in
      { Problem.status; said }

let close t =
  match t with
  | Played tape ->
      tape.rest <- [];
      (try tape.push None with Lwt_stream.Closed -> ());
      Lwt.return_unit
  | Process { process; recording; _ } ->
      let* () = Duration.timeout (Duration.of_seconds 1.) ~late:() (Lwt.protected (Lwt.catch (fun () -> Lwt_io.close process#stdin) (fun _ -> Lwt.return_unit))) in
      let* () = Lwt.pick [ Lwt.map ignore (Lwt.catch (fun () -> process#status) (fun _ -> Lwt.return (Unix.WEXITED 0))); Lwt.map (fun () -> process#terminate) (Lwt_unix.sleep 5.) ] in
      Option.iter (fun channel -> try Out_channel.close channel with Sys_error _ -> ()) recording;
      Lwt.catch (fun () -> Lwt.map ignore process#close) (fun _ -> Lwt.return_unit)

let end_all () =
  let ended (process : Lwt_process.process_full) =
    process#kill Sys.sigterm;
    let* late = Duration.timeout (Duration.of_seconds 2.) ~late:`Lingering (Lwt.map (fun _ -> `Ended) (Lwt.protected process#status)) in
    (match late with `Lingering -> process#terminate | `Ended -> ());
    Lwt.return_unit
  in
  Lwt.join (List.map (fun process -> Lwt.catch (fun () -> ended process) (fun _ -> Lwt.return_unit)) (List.of_seq (Hashtbl.to_seq_values running)))

let pid t = match t with Played _ -> None | Process { process; _ } -> Some process#pid
let sent t = match t with Played tape -> List.rev tape.sent | Process _ -> []
