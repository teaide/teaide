(* An app server that keeps Codex's rules: one turn at a time on a thread, input given while one runs goes into it and
   begins no other, and a line it cannot read is lost, which it writes down. The first line of a prompt says how to answer:
   [say N piece K late MS], a reply of N characters in pieces of K, begun after so long. *)
open Lwt.Syntax
open Yojson.Safe.Util

let write name text = Out_channel.with_open_gen [ Open_append; Open_creat; Open_binary ] 0o600 name (fun channel -> output_string channel (text ^ "\n"))
let digest text = Digest.to_hex (Digest.string text)

let () =
  let reading = Duration.of_ms (int_of_string Sys.argv.(1)) and answers_first = Sys.argv.(2) = "answer" in
  let say json = Lwt.bind (Lwt_io.write_line Lwt_io.stdout (Yojson.Safe.to_string json)) (fun () -> Lwt_io.flush Lwt_io.stdout) in
  let reply id result = say (`Assoc [ ("id", id); ("result", result) ]) in
  let tell method_ params = say (`Assoc [ ("method", `String method_); ("params", `Assoc (("threadId", `String "T") :: params)) ]) in
  let running = ref None and begun = ref 0 in
  let turned ?error name status = ("turn", `Assoc ([ ("id", `String name); ("status", `String status) ] @ Option.to_list (Option.map (fun message -> ("error", `Assoc [ ("message", `String message) ])) error))) in
  let work name id text =
    let say, piece, late = Scanf.sscanf text "say %d piece %d late %d" (fun say piece late -> (say, piece, late)) in
    let* () = Duration.sleep (Duration.of_ms late) in
    let known () = reply id (`Assoc [ turned name "inProgress" ]) and started () = tell "turn/started" [ turned name "inProgress" ] in
    let* () = match answers_first with true -> Lwt.bind (known ()) started | false -> Lwt.bind (started ()) known in
    let whole = digest text ^ " " ^ String.concat "" (List.init say (fun at -> match at mod 7 with 0 -> "é" | 1 -> "😀" | 2 -> "\n" | 3 -> "\u{2028}" | 4 -> "\"" | _ -> "x")) in
    let rec pieces from =
      match String.length whole - from with
      | 0 -> Lwt.return_unit
      | _ ->
          let rec edge at = if at >= String.length whole then String.length whole else if Char.code whole.[at] land 0xc0 = 0x80 then edge (at + 1) else at in
          let until = edge (from + piece) in
          let* () = tell "item/agentMessage/delta" [ ("turnId", `String name); ("itemId", `String ("i" ^ name)); ("delta", `String (String.sub whole from (until - from))) ] in
          pieces until
    in
    let* () = pieces 0 in
    let* () = tell "item/completed" [ ("turnId", `String name); ("item", `Assoc [ ("type", `String "agentMessage"); ("id", `String ("i" ^ name)); ("text", `String whole) ]) ] in
    running := None;
    tell "turn/completed" [ turned name "completed" ]
  in
  let words params = String.concat "" (List.filter_map (fun input -> to_string_option (member "text" input)) (to_list (member "input" params))) in
  let taken json =
    let id = member "id" json and params = member "params" json in
    match to_string_option (member "method" json) with
    | Some ("thread/start" | "thread/resume") -> reply id (`Assoc [ ("thread", `Assoc [ ("id", `String "T") ]) ])
    | Some "turn/start" ->
        incr begun;
        let name = "U" ^ string_of_int !begun in
        (match !running with
        | Some _ -> reply id (`Assoc [ turned name "inProgress" ])
        | None ->
            let working, wake = Lwt.wait () in
            let work = Lwt.bind working (fun () -> work name id (words params)) in
            running := Some (name, id, work);
            Lwt.async (fun () -> Lwt.catch (fun () -> work) (fun _ -> Lwt.return_unit));
            Lwt.wakeup_later wake ();
            Lwt.return_unit)
    | Some "turn/steer" ->
        (match !running with
        | Some (name, _, _) when `String name = member "expectedTurnId" params ->
            write "steers" (digest (words params));
            reply id (`Assoc [ ("turnId", `String name) ])
        | Some _ | None -> say (`Assoc [ ("id", id); ("error", `Assoc [ ("code", `Int (-32600)); ("message", `String "no active turn to steer") ]) ]))
    | Some "turn/interrupt" ->
        (match !running with
        | Some (name, _, work) when `String name = member "turnId" params ->
            Lwt.cancel work;
            let* () = Duration.sleep (Duration.of_ms 20) in
            running := None;
            let* () = tell "turn/completed" [ turned name "interrupted" ] in
            reply id (`Assoc [])
        | Some _ | None -> say (`Assoc [ ("id", id); ("error", `Assoc [ ("code", `Int (-32600)); ("message", `String "no active turn to interrupt") ]) ]))
    | Some "initialized" | None -> Lwt.return_unit
    | Some _ -> reply id (`Assoc [])
  in
  let rec lines held =
    let* () = Duration.sleep reading in
    let* read = Lwt_io.read ~count:65536 Lwt_io.stdin in
    match read with
    | "" -> Lwt.return_unit
    | read -> (
        match List.rev (String.split_on_char '\n' read) with
        | [] | [ _ ] -> lines (read :: held)
        | last :: earlier ->
            let whole = match List.rev earlier with first :: rest -> String.concat "" (List.rev (first :: held)) :: rest | [] -> [] in
            List.iter
              (fun line ->
                match Yojson.Safe.from_string line with
                | json -> Lwt.async (fun () -> taken json)
                | exception Yojson.Json_error _ -> write "garbage" (String.sub line 0 (min 200 (String.length line))))
              whole;
            lines [ last ])
  in
  Lwt_main.run (lines [])
