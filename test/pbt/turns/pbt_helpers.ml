(* An agent of a chat starts helpers, some at once, on its own model or another; each answers, asks the person, dies or
   never ends, while the person stops one, stops the turn or answers cards, and TeaIDE is killed at any moment: every
   helper ends once and before its chat's turn, its answer reaches the call that started it, nothing is asked or done
   after its end, and no process of it is left. *)
open QCheck2
open Lwt.Syntax
module Json = Yojson.Safe.Util

(** What a helper's program does: [Waits] ends only when its input closes, as Claude Code does, and [Never] not even then. *)
type does = Answers | Asks | Dies | Waits | Never | Reaches_further [@@deriving show { with_path = false }]
type on = Own | Named of string | Unknown [@@deriving show { with_path = false }]
type helper = { does : does; lasts : int; on : on } [@@deriving show { with_path = false }]
type move = Stop_helper of int | Stop_turn | Allow of int | Refuse of int [@@deriving show { with_path = false }]

(** The calls the chat's agent makes at the same time, each with its helpers, and what the person does at which moment. *)
type plan = { calls : helper list list; moves : (int * move) list } [@@deriving show { with_path = false }]

let named call at = Printf.sprintf "h%d_%d" call at

let appended file line =
  let channel = Unix.openfile file [ O_WRONLY; O_APPEND; O_CREAT ] 0o600 in
  let line = line ^ "\n" in
  ignore (Unix.write_substring channel line 0 (String.length line));
  Unix.close channel

let lines file = try In_channel.with_open_bin file In_channel.input_lines with Sys_error _ -> []

(* The stand-in for Claude Code this very program is when it is started as claude: the chat's agent, or a helper. *)
let claude () =
  let argv = Array.to_list Sys.argv in
  let rec after flag = function name :: value :: _ when String.equal name flag -> Some value | _ :: rest -> after flag rest | [] -> None in
  if List.mem "--version" argv then print_endline "1.0.0 (Claude Code)"
  else
    let session = Option.value ~default:"s" (List.find_map (fun flag -> after flag argv) [ "--session-id"; "--resume" ]) in
    let model = Option.value ~default:"default" (after "--model" argv) in
    let socket =
      Option.map (fun config -> List.nth (Json.convert_each Json.to_string (Yojson.Safe.from_string config |> Json.member "mcpServers" |> Json.member "teaide" |> Json.member "args")) 1) (after "--mcp-config" argv)
    in
    let say json = print_endline (Yojson.Safe.to_string json) in
    let asked requests =
      let fd = Unix.socket PF_UNIX SOCK_STREAM 0 in
      Unix.connect fd (ADDR_UNIX (Option.get socket));
      let output = Unix.out_channel_of_descr fd and input = Unix.in_channel_of_descr fd in
      List.iteri
        (fun id (tool, arguments) ->
          output_string output
            (Yojson.Safe.to_string
               (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Int id); ("method", `String "tools/call"); ("params", `Assoc [ ("name", `String tool); ("arguments", arguments) ]) ]));
          output_char output '\n')
        requests;
      flush output;
      List.map (fun _ -> Yojson.Safe.from_string (input_line input)) requests
    in
    let text reply =
      match Json.member "result" reply with
      | `Null -> "refused"
      | result -> String.concat "" (List.map (fun part -> Json.to_string (Json.member "text" part)) (Json.to_list (Json.member "content" result)))
    in
    let answered word =
      say (`Assoc [ ("type", `String "assistant"); ("uuid", `String ("a" ^ word)); ("session_id", `String session); ("message", `Assoc [ ("model", `String "m"); ("content", `List [ `Assoc [ ("type", `String "text"); ("text", `String word) ] ]) ]) ]);
      say
        (`Assoc
           [ ("type", `String "result"); ("subtype", `String "success"); ("is_error", `Bool false); ("session_id", `String session); ("total_cost_usd", `Int 0); ("result", `String word);
             ("usage", `Assoc [ ("input_tokens", `Int 1); ("output_tokens", `Int 1) ]) ])
    in
    let between text opening closing =
      Option.bind (Str.search_forward (Str.regexp_string opening) text 0 |> fun at -> Some (at + String.length opening)) (fun from ->
          let until = Str.search_forward (Str.regexp_string closing) text from in
          Some (String.sub text from (until - from)))
    in
    let turn given =
      say (`Assoc [ ("type", `String "user"); ("isReplay", `Bool true); ("session_id", `String session); ("uuid", `String "u") ]);
      match between given "<<" ">>" with
      | exception Not_found -> answered "Nothing."
      | None -> answered "Nothing."
      | Some script -> (
          match String.split_on_char ' ' script with
          | "calls" :: _ ->
              let calls = Json.to_list (Yojson.Safe.from_string (String.sub script 6 (String.length script - 6))) in
              List.iter (fun reply -> appended "answers" (Yojson.Safe.to_string (`List [ Json.member "id" reply; `String (text reply) ]))) (asked (List.map (fun crew -> ("node__use_helpers", crew)) calls));
              answered "All done."
          | [ word; does; lasts ] -> (
              appended "pids" (Printf.sprintf "%s %d %s" word (Unix.getpid ()) model);
              Unix.sleepf (float_of_string lasts);
              match does with
              | "Dies" -> exit 3
              | "Never" -> Unix.sleepf 600.
              | "Waits" -> while true do ignore (input_line stdin) done
              | "Asks" ->
                  ignore (asked [ ("probe__touch", `Assoc [ ("word", `String word) ]) ]);
                  answered ("Did " ^ word ^ ".")
              | "Reaches_further" ->
                  let crew = `Assoc [ ("helpers", `List [ `Assoc [ ("name", `String "nested"); ("task", `String "<<nested Answers 0>>") ] ]) ] in
                  appended "further" (String.concat "|" (List.map text (asked [ ("node__use_helpers", crew); ("node__use_model", `Assoc [ ("model", `String "m-two") ]) ])));
                  answered ("Did " ^ word ^ ".")
              | _ -> answered ("Did " ^ word ^ "."))
          | _ -> answered "Nothing.")
    in
    let rec listening () =
      match input_line stdin with
      | exception End_of_file -> ()
      | raw ->
          let given = Yojson.Safe.from_string raw in
          (match Json.member "type" given with
          | `String "control_request" ->
              let response =
                match Json.member "subtype" (Json.member "request" given) with
                | `String "initialize" ->
                    `Assoc [ ("models", `List (List.map (fun (value, name) -> `Assoc [ ("value", `String value); ("displayName", `String name) ]) [ ("m-one", "One"); ("m-two", "Two"); ("m-three", "Three") ])) ]
                | _ -> `Assoc [ ("mcpServers", `List []) ]
              in
              say (`Assoc [ ("type", `String "control_response"); ("response", `Assoc [ ("subtype", `String "success"); ("request_id", Json.member "request_id" given); ("response", response) ]) ])
          | `String "user" -> (
              match Json.member "content" (Json.member "message" given) with
              | `String text -> turn text
              | parts -> turn (String.concat "\n" (List.filter_map (fun part -> Json.to_string_option (Json.member "text" part)) (Json.to_list parts))))
          | _ -> ());
          listening ()
    in
    listening ()

let project =
  let installed =
    lazy
      (let bin = Filename.temp_dir "th" "" in
       Unix.symlink Sys.executable_name (Filename.concat bin "claude");
       Unix.putenv "PATH" (Printf.sprintf "%s:%s" bin (Sys.getenv "PATH")))
  in
  fun () ->
    let dir = Chat_world.project () in
    Lazy.force installed;
    Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "claude", "model": "m-one"}|});
    dir

type touching = { word : string }

let started dir =
  let world = Chat_world.started dir in
  let nowhere _ = Lwt.return_error "not here" in
  Agents.wire world.agents ~move:nowhere ~work:nowhere ~branch:nowhere ~unbranch:nowhere ~groom:(fun _ -> Error "not here") ~review:nowhere
    ~switch:(Converse.switched world.converse ~owner:world.author) ~hire:(Converse.hired world.converse ~owner:world.author);
  Result.iter_error (fun _ -> failwith "node") (Node.Served.host world.hub ~project:dir ~room:Node.Served.Project);
  let touching = { Derived.schema = Yojson.Basic.from_string {|{"type":"object","properties":{"word":{"type":"string"}}}|}; of_json = (fun json -> { word = Yojson.Basic.Util.(to_string (member "word" json)) }) } in
  Result.iter_error (fun _ -> failwith "probe")
    (Integration.Hub.host world.hub ~name:"probe" ~title:"Probe" ~category:"Test" ~changed:(fun () -> fst (Lwt.wait ()))
       [
         Integration.Hub.typed ~name:"touch" ~about:"Changes something." ~touches:(fun _ -> Integration.Touch.Nothing) Changes touching (fun { word } ~given:_ ->
             appended (Filename.concat dir "touched") word;
             Lwt.return_ok (`String "touched"));
       ]);
  world

let bodies (world : Chat_world.t) = List.map (fun (event : Protocol.event) -> event.body) (Log.since world.log 0)

let words { calls; _ } =
  let crew call helpers =
    `Assoc
      [
        ( "helpers",
          `List
            (List.mapi
               (fun at { does; lasts; on } ->
                 `Assoc
                   ([ ("name", `String (named call at)); ("task", `String (Printf.sprintf "<<%s %s %.3f>>" (named call at) (show_does does) (Duration.to_seconds (Duration.of_ms lasts)))) ]
                   @ match on with Own -> [] | Named model -> [ ("model", `String model) ] | Unknown -> [ ("model", `String "no-such-model") ]))
               helpers) );
      ]
  in
  let script = Yojson.Safe.to_string (`List (List.mapi crew calls)) in
  (* the helpers' own marks stand inside the chat's, so the outer ones end after the last list *)
  "<<calls " ^ String.concat "" (String.split_on_char '\n' (Str.global_replace (Str.regexp_string ">>") "\\u003e\\u003e" script)) ^ ">>"

let begun all =
  List.concat_map (function Protocol.Question_helped { question; helpers } -> List.map (fun (helper : Protocol.helper_begun) -> (question, helper)) helpers | _ -> []) all

let alive pid = match Unix.kill pid 0 with () -> true | exception Unix.Unix_error _ -> false

let holds dir all =
  let ends question = List.filter (function _, Protocol.Question_answered { question = known; _ } | _, Protocol.Question_failed { question = known; _ } -> known = question | _ -> false) (List.mapi (fun at body -> (at, body)) all) in
  List.iter
    (fun (chat, (helper : Protocol.helper_begun)) ->
      match ends helper.helper with
      | [ (over, _) ] ->
          List.iter (fun (chat_over, _) -> if chat_over < over then Test.fail_reportf "%s ended after its chat's turn" helper.name) (ends chat);
          List.iteri
            (fun at body ->
              match (body : Protocol.body) with
              | Question_step { question; _ } | Question_acted { question; _ } | Capability_asked { asker = Asked_by_question { question }; _ } when question = helper.helper && at > over ->
                  Test.fail_reportf "%s did something after its end" helper.name
              | _ -> ())
            all
      | several -> Test.fail_reportf "%s ended %d times" helper.name (List.length several))
    (begun all);
  let pids = List.filter_map (fun line -> match String.split_on_char ' ' line with [ word; pid; _ ] -> Some (word, int_of_string pid) | _ -> None) (lines (Filename.concat dir "pids")) in
  let rec gone tries =
    match List.filter (fun (_, pid) -> alive pid) pids with
    | [] -> ()
    | _ :: _ when tries > 0 ->
        Unix.sleepf 0.02;
        gone (tries - 1)
    | (word, pid) :: _ ->
        List.iter (fun (_, pid) -> try Unix.kill pid Sys.sigkill with Unix.Unix_error _ -> ()) pids;
        Test.fail_reportf "the process %d of %s is left" pid word
  in
  gone 150

let runs plan =
  let dir = project () in
  let world = started dir in
  let within = Filename.concat dir in
  let bodies () = bodies world in
  let conversation = ref None and wrong = ref [] in
  let work =
    let* _ = Model.offered ~project:dir in
    let* opened = Converse.ask world.converse ~author:world.author ~context:`Null (words plan) in
    let posted = match opened with Ok (posted : Converse.posted) -> posted | Error problem -> failwith (Protocol.problem_name problem) in
    conversation := Some posted.conversation;
    let turn = Option.get (List.find_map (function Protocol.Question_asked { question; _ } -> Some question | _ -> None) (bodies ())) in
    let answer_card at answer =
      let all = bodies () in
      let open_ =
        List.filter_map (function Protocol.Capability_asked { ask; _ } when not (List.exists (function Protocol.Capability_answered { ask = known; _ } -> known = ask | _ -> false) all) -> Some ask | _ -> None) all
      in
      match open_ with
      | [] -> ()
      | _ :: _ -> ignore (Log.append world.log ~session:Chat_world.session (Capability_answered { ask = List.nth open_ (at mod List.length open_); answer }))
    in
    let moving (at, move) =
      let+ () = Duration.sleep (Duration.of_ms at) in
      match move with
      | Stop_turn -> ignore (Converse.stopped world.converse turn)
      | Stop_helper at -> (
          match begun (bodies ()) with [] -> () | helpers -> ignore (Converse.stopped world.converse (snd (List.nth helpers (at mod List.length helpers))).helper))
      | Allow at -> answer_card at Protocol.Capability_once
      | Refuse at -> answer_card at Capability_not_now
    in
    let answered = Lwt.map (fun _ -> ()) posted.answer in
    let rec watching () =
      let all = bodies () in
      (match Converse.chat_state world.converse (Thread_session { conversation = posted.conversation }) with
      | Some (Chat_needs_capability { ask; asker; _ }) ->
          List.iter
            (function
              | Protocol.Capability_asked { ask = known; asker = Asked_by_question { question }; _ } when known = ask ->
                  let name = List.find_map (fun (_, (helper : Protocol.helper_begun)) -> if helper.helper = question then Some helper.name else None) (begun all) in
                  if name <> asker then wrong := "a card names someone else" :: !wrong;
                  if List.exists (function Protocol.Question_answered { question = over; _ } | Question_failed { question = over; _ } -> over = question | _ -> false) all then
                    wrong := "a card of a helper that ended is still shown" :: !wrong
              | _ -> ())
            all
      | Some _ | None -> ());
      Lwt.bind (Duration.sleep (Duration.of_ms 15)) watching
    in
    let watch = watching () in
    let* () = Lwt.join (List.map moving plan.moves) in
    let* () = Duration.timeout (Duration.of_ms 900) ~late:() (Lwt.protected answered) in
    ignore (Converse.stopped world.converse turn);
    let+ () = Duration.timeout (Duration.of_seconds 12.) ~late:() answered in
    Lwt.cancel watch
  in
  Lwt_main.run work;
  List.iter (fun why -> Test.fail_report why) !wrong;
  let all = bodies () in
  if not (List.exists (function Protocol.Question_asked _ -> true | _ -> false) all) then Test.fail_report "no turn";
  let parent_over = List.exists (function Protocol.Question_asked { question; _ } -> List.exists (function Protocol.Question_answered { question = known; _ } | Question_failed { question = known; _ } -> known = question | _ -> false) all | _ -> false) all in
  if not parent_over then Test.fail_report "the chat's turn did not end";
  holds dir all;
  let ending (helper : Protocol.helper_begun) =
    List.find_map
      (function
        | Protocol.Question_answered { question; answer; _ } when question = helper.helper -> Some (Ok answer) | Question_failed { question; fault } when question = helper.helper -> Some (Error fault) | _ -> None)
      all
  in
  let whole =
    List.exists
      (function
        | Protocol.Question_asked { question; _ } -> List.exists (function Protocol.Question_answered { question = known; _ } -> known = question | _ -> false) all | _ -> false)
      all
  in
  let helpers = List.map snd (begun all) in
  if List.exists (fun (helper : Protocol.helper_begun) -> String.equal helper.name "nested") helpers then Test.fail_report "a helper started a helper";
  let wanted name = List.find_map Fun.id (List.concat (List.mapi (fun call crew -> List.mapi (fun at helper -> if String.equal (named call at) name then Some helper else None) crew) plan.calls)) in
  List.iter
    (fun (helper : Protocol.helper_begun) ->
      let asked = Option.get (wanted helper.name) in
      match (asked.does, ending helper) with
      | (Answers | Asks | Reaches_further), Some (Ok answer) when String.equal answer ("Did " ^ helper.name ^ ".") -> ()
      | _, Some (Ok answer) -> Test.fail_reportf "%s answered %S" helper.name answer
      | _, Some (Error _) -> ()
      | _, None -> Test.fail_reportf "%s has no end" helper.name)
    helpers;
  List.iteri
    (fun call crew ->
      let unknown = List.exists (fun helper -> helper.on = Unknown) crew in
      let started = List.length (List.filter (fun (helper : Protocol.helper_begun) -> String.starts_with ~prefix:(Printf.sprintf "h%d_" call) helper.name) helpers) in
      if unknown && started > 0 then Test.fail_reportf "call %d started helpers though a model is not known" call;
      match started with 0 -> () | count when count = List.length crew -> () | count -> Test.fail_reportf "call %d started %d of %d" call count (List.length crew))
    plan.calls;
  List.iter
    (fun line ->
      match Yojson.Safe.from_string line with
      | `List [ `Int call; `String text ] when whole && List.exists (fun helper -> helper.on = Unknown) (List.nth plan.calls call) ->
          if not (List.for_all (fun code -> Str.string_match (Str.regexp (".*" ^ code)) text 0) [ "m-one"; "m-two"; "m-three" ]) then Test.fail_reportf "an unknown model was answered with %S" text
      | `List [ `Int call; `String text ] when String.starts_with ~prefix:"{" text ->
          List.iteri
            (fun at answer ->
              let word field = Json.to_string (Json.member field answer) in
              let name = named call at in
              if not (String.equal (word "name") name) then Test.fail_reportf "call %d got the answer of %s in place of %s" call (word "name") name;
              match ending (List.find (fun (helper : Protocol.helper_begun) -> String.equal helper.name name) helpers) with
              | Some (Ok said) when String.equal (word "ended") "done" && String.equal (word "answer") said -> ()
              | Some (Error (Ask_stopped { cause = Person_stopped })) when String.equal (word "ended") "stopped" -> ()
              | Some (Error _) when String.equal (word "ended") "failed" -> ()
              | Some _ | None -> Test.fail_reportf "%s ended otherwise than %S tells" name (Yojson.Safe.to_string answer))
            (Json.to_list (Json.member "helpers" (Yojson.Safe.from_string text)))
      | _ -> ())
    (lines (within "answers"));
  List.iter
    (fun line ->
      match String.split_on_char ' ' line with
      | [ word; _; model ] ->
          let on = match (Option.get (wanted word)).on with Named model -> model | Own | Unknown -> "m-one" in
          if not (String.equal on model) then Test.fail_reportf "%s ran on %s, not %s" word model on
      | _ -> ())
    (lines (within "pids"));
  List.iter
    (fun word ->
      let mine = List.find (fun (helper : Protocol.helper_begun) -> String.equal helper.name word) helpers in
      let allowed =
        List.exists
          (function
            | Protocol.Capability_asked { ask; asker = Asked_by_question { question }; _ } when question = mine.helper ->
                List.exists (function Protocol.Capability_answered { ask = known; answer = Capability_once } -> known = ask | _ -> false) all
            | _ -> false)
          all
      in
      if not allowed then Test.fail_reportf "%s changed something the person did not allow" word)
    (lines (within "touched"));
  (match Option.map (fun conversation -> Model.current ~project:dir (Thread_session { conversation })) !conversation with
  | Some (Some (Claude_model { model = "m-one" })) -> ()
  | _ -> Test.fail_report "the chat's own model changed");
  (match Option.bind !conversation (fun conversation -> Converse.chat_state world.converse (Thread_session { conversation })) with
  | Some (Chat_done | Chat_failed | Chat_idle) -> ()
  | Some _ | None -> Test.fail_report "the chat still shows work or a card");
  true

let lived dir =
  let plan = In_channel.with_open_bin (Filename.concat dir "plan") (fun channel : plan -> Marshal.from_channel channel) in
  let world = started dir in
  Lwt_main.run
    (let* _ = Model.offered ~project:dir in
     let* _ = Converse.ask world.converse ~author:world.author ~context:`Null (words plan) in
     Out_channel.with_open_bin (Filename.concat dir "open") ignore;
     fst (Lwt.wait ()))

let survives (plan, killed_after) =
  let dir = project () in
  let within = Filename.concat dir in
  Out_channel.with_open_bin (within "plan") (fun channel -> Marshal.to_channel channel plan []);
  let child = Unix.create_process Sys.executable_name [| Sys.executable_name; "lives"; dir |] Unix.stdin Unix.stdout Unix.stderr in
  let rec opened tries =
    if (not (Sys.file_exists (within "open"))) && tries > 0 then (
      Unix.sleepf 0.01;
      opened (tries - 1))
  in
  opened 1000;
  Unix.sleepf (Duration.to_seconds (Duration.of_ms killed_after));
  Unix.kill child Sys.sigkill;
  let rec reaped () = match Unix.waitpid [] child with _ -> () | exception Unix.Unix_error (EINTR, _, _) -> reaped () in
  reaped ();
  let world = Chat_world.started dir in
  Result.iter_error (fun _ -> failwith "cut off") (Converse.cut_off world.converse);
  holds dir (bodies world);
  let shown =
    List.concat_map
      (function Protocol.Question_asked { conversation = Some conversation; _ } -> [ conversation ] | _ -> [])
      (bodies world)
  in
  List.for_all
    (fun conversation ->
      match Converse.chat_state world.converse (Thread_session { conversation }) with
      | Some (Chat_done | Chat_failed | Chat_idle) -> true
      | Some _ | None -> Test.fail_report "after a restart the chat still shows work")
    shown

let () =
  match Sys.argv with
  | argv when String.equal (Filename.basename argv.(0)) "claude" -> ( try claude () with End_of_file -> ())
  | [| _; "lives"; dir |] -> lived dir
  | _ ->
      let helper =
        Gen.(
          map3
            (fun does lasts on -> { does; lasts; on })
            (oneof_weighted [ (5, pure Answers); (3, pure Asks); (1, pure Dies); (1, pure Waits); (1, pure Never); (1, pure Reaches_further) ])
            (int_range 0 150)
            (oneof_weighted [ (4, pure Own); (3, pure (Named "m-two")); (2, pure (Named "m-three")); (1, pure Unknown) ]))
      in
      let calls = Gen.(list_size (int_range 1 2) (list_size (int_range 1 3) helper)) in
      let move = Gen.(oneof_weighted [ (4, map (fun at -> Stop_helper at) (int_range 0 5)); (1, pure Stop_turn); (4, map (fun at -> Allow at) (int_range 0 5)); (2, map (fun at -> Refuse at) (int_range 0 5)) ]) in
      let plan =
        Gen.(
          oneof_weighted
            [
              (4, map2 (fun calls moves -> { calls; moves }) calls (list_size (int_range 0 5) (pair (int_range 0 700) move)));
              ( 1,
                map
                  (fun at -> { calls = [ [ { does = Asks; lasts = 0; on = Own }; { does = Never; lasts = 0; on = Own } ] ]; moves = [ (at, Stop_helper 0) ] })
                  (int_range 200 600) );
            ])
      in
      Pbt.run
        [
          Test.make ~name:"in any order of starts, cards and stops each helper ends once, answers its own call and leaves nothing behind" ~count:(Pbt.count 30) ~print:show_plan plan runs;
          Test.make ~name:"killed at any moment and started again, TeaIDE has no helper under way and none of their processes" ~count:(Pbt.count 10)
            ~print:Print.(pair show_plan int)
            Gen.(
              pair
                (map
                   (fun { calls; moves } -> { calls = List.map (List.map (fun helper -> match helper.does with Never -> { helper with does = Waits } | Answers | Asks | Dies | Waits | Reaches_further -> helper)) calls; moves })
                   plan)
                (int_range 0 500))
            survives;
        ]
