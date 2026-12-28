(* Stopped at any moment, a run of git is over at once and leaves nothing running, whatever git is doing; left alone, it
   tells all it wrote. *)
open QCheck2
open Lwt.Syntax

(** What git is busy with: nothing, a long count, words nobody reads yet, input it never takes, a helper of its own, 
    work it will not leave when asked, or nothing while a helper it left keeps its output open. *)
type busy = Quick | Counts | Floods | Leaves_input | Has_helper | Refuses_to_stop | Leaves_open [@@deriving show { with_path = false }]

type stop = Never | After of int [@@deriving show { with_path = false }]
type case = { busy : busy; stop : stop } [@@deriving show { with_path = false }]

let () =
  let folder = Filename.temp_dir "teaide-pbt-leftovers-" "" in
  let pids = Filename.concat folder "pids" and git = Filename.concat folder "git" in
  Out_channel.with_open_gen [ Open_wronly; Open_creat ] 0o755 git (fun channel ->
      Printf.fprintf channel
        {|#!/bin/sh
echo $$ >> '%s'
[ "$1" = -c ] && shift 2
case "$1" in
Quick) cat; echo done;;
Counts) exec sleep 20;;
Floods) while :; do echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || exit 1; done;;
Leaves_input) exec sleep 20;;
Has_helper) helper=; trap 'kill $helper; exit 143' TERM; sleep 20 & helper=$!; echo $helper >> '%s'; wait;;
Leaves_open) sleep 20 & echo $! >> '%s';;
Refuses_to_stop) trap '' TERM; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do sleep 1; done;;
esac
|}
        pids pids pids);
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
  let alive () =
    let rec still tries =
      match List.filter (fun pid -> match Unix.kill (int_of_string pid) 0 with () -> true | exception Unix.Unix_error _ -> false) (In_channel.with_open_bin pids In_channel.input_lines) with
      | _ :: _ when tries > 0 -> Unix.sleepf 0.02; still (tries - 1)
      | left -> left
    in
    still 10
  in
  Pbt.run
    [
      Test.make ~name:"a stopped run of git is over at once and leaves nothing behind" ~count:(Pbt.count 40) ~print:show_case case (fun { busy; stop } ->
          Out_channel.with_open_bin pids ignore;
          let outcome =
            Lwt_main.run
              (let run = Git_program.run ~input:(match busy with Quick | Leaves_input -> input | Counts | Floods | Has_helper | Refuses_to_stop | Leaves_open -> "") [ show_busy busy ] in
               let settled =
                 Lwt.catch
                   (fun () -> Lwt.map (function Ok (ran : Git_program.ran) -> `Told ran.out | Error (`Git_program Git_program.Not_installed) -> `Failed) run)
                   (function Lwt.Canceled -> Lwt.return `Stopped | _ -> Lwt.return `Failed)
               in
               let* () = match stop with Never -> Lwt.return_unit | After after -> Lwt.map (fun () -> Lwt.cancel run) (Duration.sleep (Duration.of_ms after)) in
               Duration.timeout (Duration.of_seconds 3.) ~late:`Goes_on settled)
          in
          let alive = alive () in
          List.iter (fun pid -> Unix.kill (int_of_string pid) Sys.sigkill) alive;
          match (outcome, stop, alive) with
          | _, _, _ :: _ -> Test.fail_report "a program goes on after its run is over"
          | `Goes_on, _, [] -> Test.fail_report "the run goes on after the stop"
          | `Failed, _, [] -> Test.fail_report "the run failed"
          | `Stopped, After _, [] -> true
          | `Told out, _, [] -> busy = Quick && out = input ^ "done\n" || Test.fail_report "not all it wrote is told"
          | `Stopped, Never, [] -> Test.fail_report "stopped by nobody");
      Test.make ~name:"a run with a limit is over soon after it, and tells what was read by then" ~count:(Pbt.count 20) ~print:Print.(pair show_busy int)
        Gen.(pair (oneof_list [ Quick; Counts; Floods; Has_helper; Refuses_to_stop; Leaves_open ]) (int_range 50 300))
        (fun (busy, limit) ->
          Out_channel.with_open_bin pids ignore;
          let run =
            Children.within ~limit:(Duration.of_ms limit) (git, [| "git"; show_busy busy |]) (fun process ->
                let* () = Lwt_io.close process#stdin in
                Lwt.bind (Lwt_io.read ~count:4 process#stdout) (fun first -> Lwt.map (fun _ -> first) (Lwt_io.read process#stdout)))
          in
          let outcome =
            Lwt_main.run
              (Duration.timeout (Duration.of_seconds 4.) ~late:`Goes_on (Lwt.catch (fun () -> Lwt.map (fun first -> `Told first) run) (fun _ -> Lwt.return `Failed)))
          in
          let alive = alive () in
          List.iter (fun pid -> Unix.kill (int_of_string pid) Sys.sigkill) alive;
          match (outcome, busy) with
          | `Goes_on, _ -> Test.fail_report "the run goes on after its limit"
          | `Told first, (Quick | Floods) -> first <> "" || Test.fail_report "what it read is lost"
          | `Failed, (Quick | Floods | Counts) -> Test.fail_report "the run failed"
          | `Failed, Leaves_open -> true
          | (`Told _ | `Failed), _ -> alive = [] || busy = Refuses_to_stop || Test.fail_report "a program goes on after its run is over");
    ]
