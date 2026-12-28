(* Messages of any length to Codex and back, on one app server that reads as slowly as it likes, with corrections on the
   way and stops at any moment followed at once by the next message. What was sent arrives whole, each message gets its
   own whole answer, and nothing of a stopped one reaches the next. *)
open QCheck2
open Lwt.Syntax

(** What the person does while it works, some milliseconds after sending. *)
type meanwhile = Waits | Corrects of { after : int; length : int } | Stops of int [@@deriving show { with_path = false }]

type message = { length : int; say : int; piece : int; late : int; meanwhile : meanwhile } [@@deriving show { with_path = false }]

(** Which Codex tells first: the turn's id as the answer, or that it started. *)
type telling = Answer_first | Started_first [@@deriving show { with_path = false }]

type case = { reading : int; telling : telling; messages : message list } [@@deriving show { with_path = false }]

let text length = String.concat "" (List.init length (fun at -> match at mod 11 with 0 -> "ж" | 1 -> "\n" | 2 -> "👩‍💻" | 3 -> "\\" | 4 -> "\u{2029}" | 5 -> "\000" | _ -> "a"))

let holds { reading; telling; messages } =
  let folder = Pbt.temp_dir "tt-codex" in
  let program = Filename.concat (Sys.getcwd ()) "fake_codex.exe" in
  let lines name = match In_channel.with_open_bin (Filename.concat folder name) In_channel.input_lines with lines -> lines | exception Sys_error _ -> [] in
  let wire = Runtimes.Wire.spawned ~cwd:folder ~name:"codex" program [ string_of_int reading; (match telling with Answer_first -> "answer" | Started_first -> "started") ] in
  let settings = { Runtimes.Codex_server.cwd = folder; model = None; effort = "low"; tools = None } in
  let taken codex thread { length; say; piece; late; meanwhile } =
    let prompt = Printf.sprintf "say %d piece %d late %d\n%s" say piece late (text length) in
    let steer = ref None in
    let work =
      Runtimes.Codex_server.turn ~servers:(Theirs { folder = Trusted; asked = (fun _ -> Lwt.return Runtimes.Own_server.Allowed) }) codex settings ~thread
        ~operation:(Prompt { text = prompt; images = [] }) ~heard:ignore ~control:(fun control -> steer := control)
    in
    let meantime =
      match meanwhile with
      | Waits -> Lwt.return_none
      | Stops after ->
          let+ () = Duration.sleep (Duration.of_ms after) in
          Lwt.cancel work;
          None
      | Corrects { after; length } -> (
          let* () = Duration.sleep (Duration.of_ms after) in
          match !steer with
          | None -> Lwt.return_none
          | Some steer ->
              let+ confirmed = steer (text length) in
              Option.map (fun () -> Digest.to_hex (Digest.string (text length))) (Result.to_option confirmed))
    in
    let settled =
      Lwt.catch
        (fun () -> Lwt.map (Result.fold ~ok:(fun (turned : Runtimes.Codex_server.turned) -> `Said (Streaming.Reply.text turned.reply)) ~error:(fun problem -> `Failed (Runtimes.Problem.words problem))) work)
        (function Lwt.Canceled -> Lwt.return `Stopped | problem -> Lwt.fail problem)
    in
    let* outcome = Duration.timeout (Duration.of_seconds 15.) ~late:`Hangs settled in
    let+ corrected = Duration.timeout (Duration.of_seconds 5.) ~late:None meantime in
    let digest = Digest.to_hex (Digest.string prompt) in
    (match (outcome, meanwhile) with
    | `Stopped, Stops _ -> ()
    | `Said answer, _ ->
        if not (String.starts_with ~prefix:(digest ^ " ") answer) then Test.fail_reportf "a message of %d was answered as another: %s" length (String.sub answer 0 (min 60 (String.length answer)));
        let characters = String.fold_left (fun count c -> if Char.code c land 0xc0 = 0x80 then count else count + 1) 0 answer - 33 in
        if characters <> say then Test.fail_reportf "of %d characters %d came" say characters
    | `Failed why, _ -> Test.fail_reportf "a message of %d failed: %s" length why
    | `Hangs, _ -> Test.fail_reportf "a message of %d is never answered" length
    | `Stopped, (Waits | Corrects _) -> Test.fail_report "nobody stopped it");
    Option.iter (fun digest -> if not (List.mem digest (lines "steers")) then Test.fail_report "a confirmed correction did not arrive whole") corrected
  in
  Lwt_main.run
    (let* opened = Runtimes.Codex_server.opened wire in
     match opened with
     | Error problem -> Test.fail_reportf "it did not open: %s" (Runtimes.Problem.words problem)
     | Ok codex ->
         Lwt.finalize
           (fun () -> Lwt_list.iteri_s (fun at message -> taken codex (match at with 0 -> Runtimes.Codex_server.Fresh Kept | _ -> Resumed "T") message) messages)
           (fun () -> Runtimes.Codex_server.closed codex));
  match lines "garbage" with [] -> true | broken :: _ -> Test.fail_reportf "Codex was sent what it cannot read: %s" broken

let () =
  let open Gen in
  let length = oneof_weighted [ (3, int_range 0 200); (3, int_range 1000 20_000); (1, int_range 100_000 300_000) ] in
  let meanwhile =
    oneof_weighted
      [ (3, pure Waits); (2, map (fun after -> Stops after) (int_range 0 60)); (2, map2 (fun after length -> Corrects { after; length }) (int_range 0 60) length) ]
  in
  let message =
    map3
      (fun length (say, piece) (late, meanwhile) -> { length; say; piece; late; meanwhile })
      length
      (oneof [ pair (int_range 0 300) (int_range 1 20); pair (int_range 5_000 60_000) (int_range 4 4000) ])
      (pair (oneof_list [ 0; 0; 10; 40 ]) meanwhile)
  in
  Pbt.run
    [
      Test.make ~name:"a message to Codex of any length arrives whole and gets its own whole answer, whatever was stopped or corrected before it" ~count:(Pbt.count 25) ~print:show_case
        (map3 (fun reading telling messages -> { reading; telling; messages }) (oneof_list [ 0; 0; 1; 3 ]) (oneof_list [ Answer_first; Started_first ]) (list_size (int_range 1 5) message))
        holds;
    ]
