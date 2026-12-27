(* The command an agent runs is told from the agent's other programs, and ending it ends all it started and nothing else. *)
open QCheck2
open Lwt.Syntax

(** Whose clock [ps] writes: macOS gives hundredths of a second, Linux whole hours always. *)
type ps = Mac | Linux [@@deriving show { with_path = false }]

let () =
  let runtime = 100 in
  let words = Gen.oneof_list [ "git log -S'a b'"; "npm test"; "sleep 20"; "for f in *; do cat \"$f\"; done" ] in
  let written ps (each : Running_command.process) =
    let clock ~exact span =
      let whole = Duration.to_ms span / 1000 in
      let days = whole / 86_400 and hours = whole / 3600 mod 24 and minutes = whole / 60 mod 60 and seconds = whole mod 60 in
      match (ps, exact) with
      | Mac, `Hundredths -> Printf.sprintf "%d:%02d.%02d" (whole / 60) seconds (Duration.to_ms span mod 1000 / 10)
      | (Mac | Linux), _ -> (if days > 0 then Printf.sprintf "%d-" days else "") ^ Printf.sprintf "%02d:%02d:%02d" hours minutes seconds
    in
    Printf.sprintf "%5d %5d %5d %11s %9s %s" each.pid each.parent each.group (clock ~exact:`Seconds each.age) (clock ~exact:`Hundredths each.spent) each.line
  in
  let span = Gen.map (fun seconds -> Duration.of_seconds (float_of_int seconds)) (Gen.oneof [ Gen.int_range 0 90; Gen.int_range 0 400_000 ]) in
  let table =
    let open Gen in
    let row at =
      let* parent = oneof_list (1 :: runtime :: List.init at (fun earlier -> 101 + earlier)) and* own_group = oneof_weighted [ (2, pure `Own); (1, pure `Shared) ] and* age = span and* spent = span and* line = words in
      let pid = 101 + at in
      pure { Running_command.pid; parent; group = (match own_group with `Own -> pid | `Shared -> parent); age; spent; line }
    in
    let* count = int_range 0 8 in
    let+ rows = flatten_list (List.init count row) in
    { Running_command.pid = runtime; parent = 1; group = runtime; age = Duration.zero; spent = Duration.zero; line = "claude" } :: rows
  in
  let print rows = String.concat "\n" (List.map (written Linux) rows) in
  let alive pid = match Unix.kill pid 0 with () -> true | exception Unix.Unix_error _ -> false in
  Pbt.run
    [
      Test.make ~name:"what ps writes is read back, on macOS and on Linux" ~count:(Pbt.count 300) Gen.(pair (oneof_list [ Mac; Linux ]) table) (fun (ps, rows) ->
          Running_command.of_ps (String.concat "\n" (List.map (written ps) rows)) = rows);
      Test.make ~name:"only a program the agent started is ever taken for its command" ~count:(Pbt.count 500) ~print:(fun (rows, _, _) -> print rows) Gen.(triple table words span) (fun (rows, line, ago) ->
          match Running_command.find ~runtime ~line ~ago rows with
          | None -> true
          | Some found ->
              let group = List.filter (fun (each : Running_command.process) -> Running_command.Pulse.(state ~now:0. (seen ~now:0. ~written:0 found [ each ] (first ~now:0.))) <> Over) rows in
              let rec from_runtime pid = pid = runtime || Option.fold ~none:false ~some:(fun (each : Running_command.process) -> from_runtime each.parent) (List.find_opt (fun (each : Running_command.process) -> each.pid = pid) rows) in
              group <> [] && List.for_all (fun (each : Running_command.process) -> each.pid <> runtime && from_runtime each.pid) (List.filter (fun (each : Running_command.process) -> each.pid = each.group) group));
      Test.make ~name:"another command that runs alone is never taken for one that has not begun" ~count:(Pbt.count 300) ~print:Print.(pair string string)
        Gen.(pair (map (fun words -> "make wanted " ^ words) (string_size ~gen:(char_range 'a' 'm') (int_range 1 8))) (map (fun words -> "sh -c watch " ^ words) (string_size ~gen:(char_range 'n' 'z') (int_range 1 8))))
        (fun (line, other) ->
          let row pid parent line = { Running_command.pid; parent; group = pid; age = Duration.zero; spent = Duration.zero; line } in
          let find rows = Running_command.find ~runtime ~line ~ago:Duration.zero (row runtime 1 "claude" :: rows) in
          find [ row 101 runtime other ] = None && find [ row 101 runtime other; row 102 runtime ("sh -c " ^ line) ] <> None);
      Test.make ~name:"a command is idle only after half a minute without output or work" ~count:(Pbt.count 300)
        Gen.(list_size (int_range 1 30) (triple (int_range 1 20) (int_range 0 1) (int_range 0 1)))
        (fun looks ->
          let row spent = { Running_command.pid = 101; parent = runtime; group = 101; age = Duration.zero; spent; line = "npm test" } in
          let agent = { Running_command.pid = runtime; parent = 1; group = runtime; age = Duration.zero; spent = Duration.zero; line = "claude" } in
          let command = Option.get (Running_command.find ~runtime ~line:"npm test" ~ago:Duration.zero [ agent; row Duration.zero ]) in
          let start = Running_command.Pulse.(seen ~now:0. ~written:0 command [ row Duration.zero ] (first ~now:0.)) in
          let _, _, _, _, holds =
            List.fold_left
              (fun (now, moved, (written, spent), pulse, holds) (after, more, work) ->
                let now = now +. float_of_int after and written = written + more and spent = spent + work in
                let moved = if more + work > 0 then now else moved in
                let pulse = Running_command.Pulse.seen ~now ~written command [ row (Duration.of_seconds (float_of_int spent)) ] pulse in
                let right = match Running_command.Pulse.state ~now pulse with Idle { since } -> since = moved && now -. moved >= 30. | Working -> now -. moved < 30. | Over -> false in
                (now, moved, (written, spent), pulse, holds && right))
              (0., 0., (0, 0), start, true) looks
          in
          holds);
      Test.make ~name:"any bytes a command writes are shown as characters, without colours or lines drawn over" ~count:(Pbt.count 500) ~print:String.escaped
        Gen.(map (String.concat "") (list (oneof [ string_size ~gen:char (int_range 0 6); oneof_list [ "\027[32m"; "\027[0m"; "\027[2K"; "\r"; "\n"; "\r\n"; "10%"; "é"; "\027]0;title\007" ] ])))
        (fun bytes ->
          let shown = Running_command.Live.readable bytes in
          String.is_valid_utf_8 shown && String.for_all (fun char -> char = '\n' || char = '\t' || (Char.code char >= 32 && Char.code char <> 127)) shown);
      Test.make ~name:"a line drawn over many times is shown as it was left, in no colour" ~count:(Pbt.count 200)
        Gen.(list_size (int_range 1 5) (list_size (int_range 1 4) (string_size ~gen:(char_range 'a' 'z') (int_range 1 6))))
        (fun lines ->
          let drawn states = String.concat "\r" (List.map (fun state -> "\027[1;32m" ^ state ^ "\027[0m") states) in
          String.equal (Running_command.Live.readable (String.concat "\r\n" (List.map drawn lines))) (String.concat "\n" (List.map (fun states -> List.nth states (List.length states - 1)) lines)));
      Test.make ~name:"ending one command ends its helpers too, and leaves the agent and its other command" ~count:(Pbt.count 8) Gen.(pair (oneof_list [ ""; "trap '' TERM;" ]) (int_range 0 2))
        (fun (stubborn, helpers) ->
          let folder = Filename.temp_dir "teaide-pbt-running-" "" in
          let out = Filename.concat folder "out" in
          let script name seconds = Printf.sprintf "%s %s echo %s; sleep %d; sleep %d" stubborn (String.concat " " (List.init helpers (fun _ -> Printf.sprintf "sleep %d &" seconds))) name seconds seconds in
          let apart = "perl -e 'setpgrp; exec @ARGV'" in
          let agent = Printf.sprintf "%s sh -c %s >%s & %s sh -c %s >/dev/null & wait" apart (Filename.quote (script "wanted" 31)) (Filename.quote out) apart (Filename.quote (script "other" 32)) in
          let pid = Unix.create_process "/bin/sh" [| "sh"; "-c"; agent |] Unix.stdin Unix.stdout Unix.stderr in
          Fun.protect
            ~finally:(fun () ->
              let rows = Lwt_main.run (Running_command.processes ()) in
              List.iter (fun (each : Running_command.process) -> if each.parent = pid && each.group = each.pid then try Unix.kill (-each.group) Sys.sigkill with Unix.Unix_error _ -> ()) rows;
              Unix.kill pid Sys.sigkill;
              let rec reaped () = match Unix.waitpid [] pid with _ -> () | exception Unix.Unix_error (EINTR, _, _) -> reaped () | exception Unix.Unix_error (ECHILD, _, _) -> () in
              reaped ())
            (fun () ->
              Lwt_main.run
                (let find line =
                   let rec go left =
                     let* rows = Running_command.processes () in
                     match Running_command.find ~runtime:pid ~line ~ago:(Duration.of_seconds 5.) rows with
                     | None when left > 0 -> Lwt.bind (Duration.sleep (Duration.of_ms 50)) (fun () -> go (left - 1))
                     | found -> Lwt.return (Option.get found)
                   in
                   go 60
                 in
                 let* wanted = find (script "wanted" 31) in
                 let* other = find (script "other" 32) in
                 let* file = Running_command.output wanted in
                 let* () = Running_command.ended wanted in
                 let* () = Duration.sleep (Duration.of_ms 100) in
                 let+ rows = Running_command.processes () in
                 let over command = Running_command.Pulse.(state ~now:0. (seen ~now:0. ~written:0 command (List.filter (fun (each : Running_command.process) -> not (String.ends_with ~suffix:"<defunct>" each.line)) rows) (first ~now:0.))) = Over in
                 let same path = Option.fold ~none:false ~some:(fun file -> (Unix.stat file).st_ino = (Unix.stat path).st_ino) file in
                 same out && over wanted && (not (over other)) && alive pid)));
    ]
