(* Her device serves a room that says anything in any order and is cut off at any moment. Each turn she is given ends once,
   with its own words, unless the room wanted it no more; her agent does one thing at a time; no credential of hers goes
   up; an answer of hers is to the question she was looking at; and nothing of hers works on after the link. *)
open QCheck2
open Lwt.Syntax

(** What the room does with a call of her agent. *)
type answered = Answers of int | Answers_nothing | Never [@@deriving show { with_path = false }]

(** What her agent does with a turn, after some milliseconds. *)
type does =
  | Replies of int
  | Leaks  (** Its reply holds her credential. *)
  | Fails
  | Raises
  | Calls of answered list
  | Leaks_in_call
  | Works_on  (** Until somebody stops it. *)
[@@deriving show { with_path = false }]

type pay = Plan | Key [@@deriving show { with_path = false }]

type step =
  | Bring of pay
  | Grant of int
  | Turn of does
  | Over of int  (** The room wants a turn no more, counted back from the last. *)
  | Pause
  | Resume
  | Take_back
  | Ask of int  (** She answers after so long. *)
  | Ask_over of int
  | Garble
  | Pass of int
[@@deriving show { with_path = false }]

(** How the room goes: it says so, its connection ends, or everything it is sent fails from then on. *)
type ending = Stops | Closes | Breaks [@@deriving show { with_path = false }]

let secret = "sk-hers-0123456789"
let key = match Backing.api with Key key -> Backing.Key key | Plan _ -> failwith "an API key is a key"

let holds (steps, ending) =
  let raised = ref [] in
  Lwt.async_exception_hook := (fun problem -> raised := Printexc.to_string problem :: !raised);
  let down, to_her = Lwt_stream.create () and up, to_room = Lwt_stream.create () in
  let phase = ref `Open in
  let close () =
    let was = !phase in
    phase := `Closed;
    (match was with `Open -> to_her None | `Broken | `Closed -> ());
    (match was with `Open | `Broken -> to_room None | `Closed -> ());
    Lwt.return_unit
  in
  let side mine theirs =
    let send text =
      match !phase with
      | `Open ->
          let* () = Lwt.pause () in
          if !phase = `Open then theirs (Some text);
          Lwt.return_unit
      | `Broken | `Closed -> Lwt.fail (Unix.Unix_error (EPIPE, "write", ""))
    in
    { Cloud.Tunnel.send; receive = (fun () -> Lwt_stream.get mine); close }
  in
  let does : (int, does) Hashtbl.t = Hashtbl.create 8 and unwanted : (int, unit) Hashtbl.t = Hashtbl.create 8 in
  let working = ref 0 and calling = ref 0 and looking = ref 0 in
  let outcomes = ref [] and answers = ref [] in
  let counted count work =
    incr count;
    Lwt.finalize work (fun () ->
        decr count;
        Lwt.return_unit)
  in
  let think ({ text; relay; _ } : Bringing.Serving.turn) =
    counted working @@ fun () ->
    if !working > 1 then Test.fail_report "her agent works on two turns at once";
    let turn = int_of_string text in
    let said reply = Lwt.return_ok { Bringing.Serving.reply; tokens = 1; cost = None } in
    let did = Printf.sprintf "did %d" turn in
    let called at arguments =
      counted calling @@ fun () ->
      let+ answer = relay (Json_rpc.request ~id:at ~params:(`String arguments) "tools/call") in
      if Option.is_none answer then Test.fail_report "a call of her agent got no answer"
    in
    match Hashtbl.find does turn with
    | Replies after ->
        let* () = Duration.sleep (Duration.of_ms after) in
        said did
    | Leaks -> said (did ^ " with " ^ secret)
    | Fails -> Lwt.return_error ("could not " ^ secret)
    | Raises -> failwith "broke"
    | Calls answered ->
        let* () = Lwt.join (List.mapi (fun at answered -> called ((turn * 100) + at) (Marshal.to_string (answered : answered) [] |> Base64.encode_string)) answered) in
        said did
    | Leaks_in_call ->
        let* () = called (turn * 100) secret in
        said did
    | Works_on -> fst (Lwt.task ())
  in
  let pay = ref Key in
  let device =
    {
      Bringing.Serving.offer = Offer { device = "laptop"; author = "Asya"; email = "asya@example.invalid"; offers = [] };
      secrets = Brought.Wire.Secrets.of_list [ secret ];
      agent = (fun _ _ -> Some { name = "Codex"; label = "m"; skills = []; backing = (match !pay with Plan -> Plan Chatgpt | Key -> key); think });
      answers =
        (function
        | Request _ -> Lwt.return Brought.Wire.No
        | Running { command } ->
            counted looking @@ fun () ->
            if !looking > 1 then Test.fail_report "she is asked two things at once";
            let ask, after = Scanf.sscanf command "%d %d" (fun ask after -> (ask, after)) in
            let+ () = Duration.sleep (Duration.of_ms after) in
            (match ask mod 2 with 0 -> Brought.Wire.Yes | _ -> No));
      say = ignore;
    }
  in
  let invite = "i" and secret_key = String.make 32 'k' in
  let run () =
    let her = Bringing.Link.opened ~invite ~key:secret_key (side down to_room) and room = Bringing.Link.answered ~keyed:(fun _ -> Some secret_key) (side up to_her) in
    let* her = her and* room = room in
    let her = Result.get_ok (Result.map_error (fun (`Link problem) -> failwith (Bringing.Link.describe problem)) her) in
    let room = match room with Ok (_, room) -> room | Error (`Link problem) -> failwith (Bringing.Link.describe problem) in
    let say message = Lwt.catch (fun () -> Bringing.Link.send room (Yojson.Basic.to_string (Brought.Wire.down_to_json message))) (fun _ -> Lwt.return_unit) in
    let rec heard () =
      let* frame = Bringing.Link.receive room in
      match frame with
      | None -> Lwt.return_unit
      | Some text ->
          let has part = match Str.search_forward (Str.regexp_string part) text 0 with _ -> true | exception Not_found -> false in
          if has secret then Test.fail_reportf "her credential went up: %s" text;
          (match Brought.Wire.up_of_json (Yojson.Basic.from_string text) with
          | Replied { turn; text } ->
              if text <> Printf.sprintf "did %d" turn then Test.fail_reportf "turn %d was answered with %S" turn text;
              outcomes := (turn, `Replied) :: !outcomes
          | Turn_failed { turn; _ } -> outcomes := (turn, `Failed) :: !outcomes
          | Owner_answered { ask; answer } ->
              if (match ask mod 2 with 0 -> answer <> Yes | _ -> answer <> No) then Test.fail_reportf "question %d got the answer of another" ask;
              answers := ask :: !answers
          | Mcp { call; message } -> (
              match Json_rpc.read message with
              | Some (Request { id; params = Some (Foreign (`String told)); _ }) -> (
                  match (Marshal.from_string (Base64.decode_exn told) 0 : answered) with
                  | Never -> ()
                  | Answers_nothing -> Lwt.async (fun () -> say (Mcp_answer { call; answer = None }))
                  | Answers after ->
                      Lwt.async (fun () ->
                          let* () = Duration.sleep (Duration.of_ms after) in
                          say (Mcp_answer { call; answer = Some (Foreign (Json_rpc.to_json Versioned (Json_rpc.answer ~id `Null))) })))
              | Some _ | None -> Test.fail_report "a call came up changed")
          | Offer _ | Brought _ | Not_brought _ | Spent _ | Paused _ | Taken_back -> ());
          heard ()
    in
    let serving = Bringing.Serving.served device her in
    let hearing = heard () in
    let turns = ref 0 and asks = ref 0 in
    let stuck = function Works_on -> true | Calls answered -> List.mem Never answered | Replies _ | Leaks | Fails | Raises | Leaks_in_call -> false in
    let over turn =
      Hashtbl.replace unwanted turn ();
      say (Turn_over { turn })
    in
    let taken = function
      | Bring by ->
          pay := by;
          say (Bring_asked { runtime = Runtime_codex; terms = { sight = Sight_every_chat; requests = Requests_not_taken; skills = Skills_off; spend = 1; joining = None } })
      | Grant lane -> say (Granted { agent = "a"; lane = string_of_int lane })
      | Turn what ->
          incr turns;
          Hashtbl.replace does !turns what;
          say (Turn { turn = !turns; text = string_of_int !turns })
      | Over back -> over (max 1 (!turns - back))
      | Pause -> say (Pause_asked Brought_paused)
      | Resume -> say (Pause_asked Brought_working)
      | Take_back ->
          for turn = 1 to !turns do Hashtbl.replace unwanted turn () done;
          say Take_back_asked
      | Ask after ->
          incr asks;
          say (Owner_asked { ask = !asks; about = Running { command = Printf.sprintf "%d %d" !asks after } })
      | Ask_over back -> say (Ask_over { ask = max 1 (!asks - back) })
      | Garble -> Bringing.Link.send room {|{"kind":"of a later TeaIDE"}|}
      | Pass ms -> Duration.sleep (Duration.of_ms ms)
    in
    let* () = Lwt_list.iter_s taken steps in
    let* () =
      match ending with
      | Closes | Breaks -> Lwt.return_unit
      | Stops ->
          let* () = Lwt_list.iter_s (fun turn -> if stuck (Hashtbl.find does turn) then over turn else Lwt.return_unit) (List.init !turns succ) in
          let owed () = List.filter (fun turn -> not (Hashtbl.mem unwanted turn || List.mem_assoc turn !outcomes)) (List.init !turns succ) in
          let rec settled left =
            match (owed (), left) with
            | [], _ -> Lwt.return_unit
            | turn :: _, 0 -> Test.fail_reportf "turn %d (%s) never ends" turn (show_does (Hashtbl.find does turn))
            | _ :: _, _ -> Lwt.bind (Duration.sleep (Duration.of_ms 5)) (fun () -> settled (left - 1))
          in
          settled 400
    in
    let* () =
      match ending with
      | Stops -> say (Stopped { why = "over" })
      | Closes -> close ()
      | Breaks ->
          phase := `Broken;
          to_her None;
          Lwt.return_unit
    in
    let* over = Duration.timeout (Duration.of_seconds 2.) ~late:`Serves_on (Lwt.map (fun () -> `Over) serving) in
    if over = `Serves_on then Test.fail_report "she serves a link that is gone";
    let* () = close () in
    let* () = hearing in
    let+ () = Duration.sleep (Duration.of_ms 5) in
    if !working > 0 then Test.fail_report "her agent works on after the link";
    if !calling > 0 then Test.fail_report "a call waits on after the link";
    if !looking > 0 then Test.fail_report "she is asked on after the link"
  in
  Lwt_main.run (Lwt.pick [ run (); Lwt.bind (Duration.sleep (Duration.of_seconds 6.)) (fun () -> Test.fail_report "the room and her device wait for each other") ]);
  let twice known = List.length (List.sort_uniq compare known) <> List.length known in
  if twice (List.map fst !outcomes) then Test.fail_report "a turn ended twice";
  if twice !answers then Test.fail_report "a question was answered twice";
  match !raised with [] -> true | problem :: _ -> Test.fail_reportf "raised past everyone: %s" problem

let () =
  let open Gen in
  let ms = int_range 0 6 in
  let answered = oneof_weighted [ (4, map (fun after -> Answers after) ms); (1, pure Answers_nothing); (1, pure Never) ] in
  let does =
    oneof_weighted
      [ (4, map (fun after -> Replies after) ms); (1, pure Leaks); (1, pure Fails); (1, pure Raises); (3, map (fun calls -> Calls calls) (list_size (int_range 1 3) answered)); (1, pure Leaks_in_call); (1, pure Works_on) ]
  in
  let step =
    oneof_weighted
      [
        (2, map (fun pay -> Bring pay) (oneof_list [ Plan; Key ]));
        (1, map (fun lane -> Grant lane) (int_range 0 1));
        (8, map (fun does -> Turn does) does);
        (2, map (fun back -> Over back) (int_range 0 3));
        (1, pure Pause);
        (2, pure Resume);
        (1, pure Take_back);
        (2, map (fun after -> Ask after) ms);
        (1, map (fun back -> Ask_over back) (int_range 0 2));
        (1, pure Garble);
        (3, map (fun after -> Pass after) ms);
      ]
  in
  let case = pair (map2 (fun pay steps -> Bring pay :: steps) (oneof_list [ Plan; Key ]) (list_size (int_range 0 16) step)) (oneof_list [ Stops; Closes; Breaks ]) in
  Pbt.run
    [
      Test.make ~name:"her device ends each turn once with its own words, tells no credential, and works on nothing once the link is gone" ~count:(Pbt.count 100)
        ~print:Print.(pair (list show_step) show_ending) (no_shrink case) holds;
    ]
