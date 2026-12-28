(* TeaIDE is killed at any moment while a chat works and words wait in its queue, once or more, and starts again over the
   same folder: no turn stays under way, every turn ends once, queued words are said once or shown as not sent, and words the
   chat took from the person are in it. *)
open QCheck2
open Lwt.Syntax

type takes = Answers of int | Never_answers [@@deriving show { with_path = false }]
type step = Queue of takes | Say of takes | Pass of int [@@deriving show { with_path = false }]

(** What the person does in one run, and how long after the chat opened the run is killed. *)
type run = { steps : step list; killed_after : int } [@@deriving show { with_path = false }]

let ended question = List.exists (function Protocol.Question_answered { question = known; _ } | Question_failed { question = known; _ } -> known = question | _ -> false)
let bodies (world : Chat_world.t) = List.map (fun (event : Protocol.event) -> event.body) (Log.since world.log 0)
let conversation world = List.find_map (function Protocol.Question_asked { conversation; _ } -> conversation | _ -> None) (bodies world)

let lived dir =
  let number, { steps; _ } = In_channel.with_open_bin (Filename.concat dir "run") (fun channel : (int * run) -> Marshal.from_channel channel) in
  let world = Chat_world.started dir in
  let words at takes =
    let does, after = match takes with Answers after -> ("answers", after) | Never_answers -> ("never", 0) in
    Printf.sprintf "word=r%dw%d; does=%s; after=%.3f;" number at does (Duration.to_seconds (Duration.of_ms after))
  in
  Lwt_main.run
    (Result.iter_error (fun _ -> failwith "cut off") (Converse.cut_off world.converse);
     let loop = Converse.Deliveries.run world.deliveries in
     let* conversation =
       match conversation world with
       | Some known -> Lwt.return known
       | None ->
           Lwt.map
             (function Ok (posted : Converse.posted) -> posted.conversation | Error problem -> failwith (Protocol.problem_name problem))
             (Converse.ask world.converse ~author:world.author ~context:`Null (words 0 (Answers 40)))
     in
     Out_channel.with_open_bin (Filename.concat dir "open") ignore;
     let* () =
       Lwt_list.iter_s
         (fun (at, step) ->
           match step with
           | Pass ms -> Duration.sleep (Duration.of_ms ms)
           | Queue takes ->
               Converse.waits world.converse (Thread_session { conversation }) { by = Chat_world.by; message = { text = words (at + 1) takes; attachments = [] } };
               Lwt.return_unit
           | Say takes ->
               Lwt.async (fun () ->
                   let text = words (at + 1) takes in
                   Lwt.map
                     (Result.iter (fun (_ : Converse.sent) ->
                          Out_channel.with_open_gen [ Open_append; Open_creat; Open_binary ] 0o600 (Filename.concat dir "taken") (fun channel -> output_string channel (text ^ "\n"))))
                     (Converse.sent world.converse ~author:world.author ~by:Chat_world.by ~attachments:[] ~context:`Null ~delivery:None conversation text));
               Lwt.return_unit)
         (List.mapi (fun at step -> (at, step)) steps)
     in
     loop)

let survives runs =
  let dir = Chat_world.project () in
  let within = Filename.concat dir in
  List.iteri
    (fun number run ->
      Out_channel.with_open_bin (within "run") (fun channel -> Marshal.to_channel channel (number, run) []);
      (try Sys.remove (within "open") with Sys_error _ -> ());
      let child = Unix.create_process Sys.executable_name [| Sys.executable_name; "lives"; dir |] Unix.stdin Unix.stdout Unix.stderr in
      let rec opened tries = if (not (Sys.file_exists (within "open"))) && tries > 0 then (Unix.sleepf 0.01; opened (tries - 1)) in
      opened 1000;
      Unix.sleepf (Duration.to_seconds (Duration.of_ms run.killed_after));
      Unix.kill child Sys.sigkill;
      let rec gone () = match Unix.waitpid [] child with _, status -> status | exception Unix.Unix_error (EINTR, _, _) -> gone () in
      match gone () with WSIGNALED _ -> () | WEXITED _ | WSTOPPED _ -> Test.fail_report "a run ended by itself")
    runs;
  let world = Chat_world.started dir in
  Result.iter_error (fun _ -> failwith "cut off") (Converse.cut_off world.converse);
  let queue () = Chats.Delivery.of_events (Log.since world.log 0) in
  let came =
    Lwt_main.run
      (let loop = Converse.Deliveries.run world.deliveries in
       let under_way () =
         let all = bodies world in
         List.filter_map (function Protocol.Question_asked { question; _ } when not (ended question all) -> Some question | _ -> None) all
       in
       let rec quiet still =
         let waits = List.exists (fun (item : Chats.Delivery.message) -> match item.phase with Pending | Dispatching -> true | Failed _ -> false) (queue ()) in
         match (under_way (), waits) with
         | [], false -> Lwt.return `Quiet
         | going, _ ->
             if still > 12 then List.iter (fun question -> ignore (Converse.stopped world.converse question)) going;
             let* () = Duration.sleep (Duration.of_ms 25) in
             quiet (match going with [] -> 0 | _ :: _ -> if still > 12 then 0 else still + 1)
       in
       let+ came = Duration.timeout (Duration.of_seconds 10.) ~late:`Never_quiet (quiet 0) in
       Lwt.cancel loop;
       came)
  in
  let all = bodies world in
  let spoken =
    Option.fold ~none:[] ~some:(fun known -> List.map (fun (message : Lanes.Catchup.message) -> message.words) (Converse.spoken world.converse known)) (conversation world)
  in
  let failed = List.filter_map (fun (item : Chats.Delivery.message) -> match item.phase with Failed _ -> Some item.text | Pending | Dispatching -> None) (queue ()) in
  let reached = In_channel.with_open_bin (within "heard") In_channel.input_lines in
  let times text = List.length (List.filter (String.equal text) spoken) in
  if came = `Never_quiet then Test.fail_report "the chat still works, or words still wait";
  List.iter
    (function
      | Protocol.Question_asked { question; _ } ->
          let ends = List.length (List.filter (fun body -> ended question [ body ]) all) in
          if ends <> 1 then Test.fail_reportf "a turn ended %d times" ends
      | Chat_queued { text; _ } -> (
          match (times text, List.mem text failed) with
          | 1, false | 0, true -> ()
          | said, unsent -> Test.fail_reportf "%S was said %d times%s" text said (if unsent then " and is shown as not sent" else ""))
      | _ -> ())
    all;
  let taken = match In_channel.with_open_bin (within "taken") In_channel.input_lines with lines -> lines | exception Sys_error _ -> [] in
  List.iter (fun text -> if times text = 0 && not (List.mem text failed) then Test.fail_reportf "%S was taken from the person and is nowhere" text) taken;
  List.iter (fun text -> if times text > 1 then Test.fail_reportf "%S is in the chat twice" text) spoken;
  List.length (List.sort_uniq String.compare reached) = List.length reached || Test.fail_reportf "the program got the same words twice: %s" (String.concat " " reached)

let () =
  match Sys.argv with
  | [| _; "lives"; dir |] -> lived dir
  | _ ->
      let step =
        Gen.(
          let takes = oneof_weighted [ (6, map (fun after -> Answers after) (int_range 0 60)); (1, pure Never_answers) ] in
          oneof_weighted [ (5, map (fun takes -> Queue takes) takes); (2, map (fun takes -> Say takes) takes); (2, map (fun ms -> Pass ms) (int_range 0 80)) ])
      in
      let run = Gen.(map2 (fun steps killed_after -> { steps; killed_after }) (list_size (int_range 0 6) step) (oneof_weighted [ (3, int_range 0 60); (2, int_range 0 400) ])) in
      Pbt.run
        [
          Test.make ~name:"killed at any moment and started again, a chat works on nothing old, and its queued words are said once or shown as not sent" ~count:(Pbt.count 25)
            ~print:Print.(list show_run)
            Gen.(list_size (int_range 1 2) run)
            survives;
        ]
