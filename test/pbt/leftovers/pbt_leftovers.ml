(* Stopped at any moment, a run of git is over at once and leaves nothing running, whatever git is doing; left alone, it
   tells all it wrote. *)
open QCheck2
open Lwt.Syntax

(** What git is busy with: nothing, a long count, words nobody reads yet, input it never takes, a helper of its own, or
    work it will not leave when asked. *)
type busy = Quick | Counts | Floods | Leaves_input | Has_helper | Refuses_to_stop [@@deriving show { with_path = false }]

type stop = Never | After of int [@@deriving show { with_path = false }]
type case = { busy : busy; stop : stop } [@@deriving show { with_path = false }]

let () =
  let folder = Filename.temp_dir "teaide-pbt-leftovers-" "" in
  let pids = Filename.concat folder "pids" and git = Filename.concat folder "git" in
  Out_channel.with_open_gen [ Open_wronly; Open_creat ] 0o755 git (fun channel ->
      Printf.fprintf channel
        {|#!/bin/sh
echo $$ >> '%s'
case "$1" in
Quick) cat; echo done;;
Counts) exec sleep 20;;
Floods) while :; do echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || exit 1; done;;
Leaves_input) exec sleep 20;;
Has_helper) sleep 20 & helper=$!; echo $helper >> '%s'; trap 'kill $helper; exit 143' TERM; wait;;
Refuses_to_stop) trap '' TERM; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do sleep 1; done;;
esac
|}
        pids pids);
  Unix.putenv "PATH" (folder ^ ":" ^ Unix.getenv "PATH");
  let stop = Gen.(map (fun after -> After after) (int_range 0 150)) in
  let case =
    Gen.(
      oneof_weighted
        [
          (1, map (fun stop -> { busy = Quick; stop }) (oneof [ pure Never; stop ]));
          (4, map2 (fun busy stop -> { busy; stop }) (oneof_list [ Counts; Floods; Leaves_input; Has_helper; Refuses_to_stop ]) stop);
        ])
  in
  let input = String.make 200_000 'i' in
  Pbt.run
    [
      Test.make ~name:"a stopped run of git is over at once and leaves nothing behind" ~count:(Pbt.count 40) ~print:show_case case (fun { busy; stop } ->
          Out_channel.with_open_bin pids ignore;
          let outcome =
            Lwt_main.run
              (let run = Git_program.run ~input:(match busy with Quick | Leaves_input -> input | Counts | Floods | Has_helper | Refuses_to_stop -> "") [ show_busy busy ] in
               let settled =
                 Lwt.catch
                   (fun () -> Lwt.map (function Ok (ran : Git_program.ran) -> `Told ran.out | Error (`Git_program Git_program.Not_installed) -> `Failed) run)
                   (function Lwt.Canceled -> Lwt.return `Stopped | _ -> Lwt.return `Failed)
               in
               let* () = match stop with Never -> Lwt.return_unit | After after -> Lwt.map (fun () -> Lwt.cancel run) (Duration.sleep (Duration.of_ms after)) in
               Duration.timeout (Duration.of_seconds 3.) ~late:`Goes_on settled)
          in
          let alive = List.filter (fun pid -> match Unix.kill (int_of_string pid) 0 with () -> true | exception Unix.Unix_error _ -> false) (In_channel.with_open_bin pids In_channel.input_lines) in
          List.iter (fun pid -> Unix.kill (int_of_string pid) Sys.sigkill) alive;
          match (outcome, stop, alive) with
          | _, _, _ :: _ -> Test.fail_report "a program goes on after its run is over"
          | `Goes_on, _, [] -> Test.fail_report "the run goes on after the stop"
          | `Failed, _, [] -> Test.fail_report "the run failed"
          | `Stopped, After _, [] -> true
          | `Told out, _, [] -> busy = Quick && out = input ^ "done\n" || Test.fail_report "not all it wrote is told"
          | `Stopped, Never, [] -> Test.fail_report "stopped by nobody");
    ]
