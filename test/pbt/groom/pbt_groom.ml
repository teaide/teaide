open QCheck2

let fenced json = "Here it is.\n\n```json\n" ^ Yojson.Safe.to_string json ^ "\n```\n"
let words = Gen.(map (String.concat " ") (list_size (int_range 1 5) (oneof_list [ "keep"; "the"; "password"; "out"; "of"; "logs"; "`ssh`"; "ключ"; "now" ])))
let seat = Gen.oneof_list Protocol.[ First_seat; Second_seat ]
let option_ = Gen.map3 (fun title reason by : Protocol.groom_option -> { title; reason; by }) words words (Gen.list_size (Gen.int_range 0 2) seat)
let question = Gen.map2 (fun question options : Protocol.groom_question -> { question; options }) words Gen.(list_size (int_range 2 3) option_)

let exchange =
  Gen.map (fun lines : Protocol.groom_exchange -> { lines }) Gen.(list_size (int_range 1 2) (map2 (fun by text : Protocol.groom_line -> { by; text }) seat words))

let talk =
  Gen.map3 (fun said questions settled : Protocol.groom_talk -> { said; questions; settled }) words Gen.(list_size (int_range 0 3) question) Gen.(list_size (int_range 0 4) exchange)

let step =
  Gen.map2
    (fun text place : Protocol.groom_step_line -> { text; place })
    words
    Gen.(option (map2 (fun path line : Protocol.citation -> { path; line }) (oneof_list [ "src/a.ml"; "b.elm" ]) (option (int_range 1 900))))

let task =
  let listed = Gen.(list_size (int_range 0 4) words) in
  Gen.map3
    (fun (title, goal) (within, without, done_when) steps : Protocol.groom_task -> { title; goal; within; without; steps; done_when })
    (Gen.pair words words) (Gen.triple listed listed listed)
    Gen.(list_size (int_range 1 5) step)

let said_talk (talk : Protocol.groom_talk) =
  let seat = function Protocol.First_seat -> `String "one" | Second_seat -> `String "two" in
  `Assoc
    [
      ("agreed", `String talk.said);
      ( "questions",
        `List
          (List.map
             (fun ({ question; options } : Protocol.groom_question) ->
               `Assoc
                 [
                   ("question", `String question);
                   ( "options",
                     `List
                       (List.map
                          (fun ({ title; reason; by } : Protocol.groom_option) ->
                            `Assoc [ ("title", `String title); ("reason", `String reason); ("by", `List (List.map seat by)) ])
                          options) );
                 ])
             talk.questions) );
      ( "settled",
        `List
          (List.map
             (fun ({ lines } : Protocol.groom_exchange) -> `List (List.map (fun ({ by; text } : Protocol.groom_line) -> `Assoc [ ("by", seat by); ("text", `String text) ]) lines))
             talk.settled) );
    ]

let said_task (task : Protocol.groom_task) =
  let listed lines = `List (List.map (fun line -> `String line) lines) in
  let place ({ path; line } : Protocol.citation) = ("path", `String path) :: Option.fold ~none:[] ~some:(fun line -> [ ("line", `Int line) ]) line in
  `Assoc
    [
      ("title", `String task.title);
      ("goal", `String task.goal);
      ("within", listed task.within);
      ("without", listed task.without);
      ("steps", `List (List.map (fun ({ text; place = at } : Protocol.groom_step_line) -> `Assoc (("text", `String text) :: Option.fold ~none:[] ~some:place at)) task.steps));
      ("done_when", listed task.done_when);
    ]

let groom id conversation stage : Protocol.groom =
  {
    groom = Groom_id id;
    conversation = Conversation_id conversation;
    turn = "t";
    after = "t";
    words = "w";
    first = { name = "Claude"; brand = "claude" };
    second = { name = "Codex"; brand = "openai" };
    partner = Codex_model { model = "m"; effort = "low" };
    stage;
  }

let () =
  Pbt.run
    [
      Test.make ~name:"groom: a settled talk reads back whole" ~count:(Pbt.count 300) talk (fun talk -> Groom.compared (fenced (said_talk talk)) = Ok talk);
      Test.make ~name:"groom: a written task reads back whole" ~count:(Pbt.count 300) task (fun task -> Groom.written (fenced (said_task task)) = Ok task);
      Test.make ~name:"groom: a step's closing stop goes, so its file can follow it" ~count:(Pbt.count 200)
        Gen.(pair task (oneof_list [ "."; ":"; " ."; ".:" ]))
        (fun (task, stop) ->
          let stopped = List.map (fun (step : Protocol.groom_step_line) -> { step with text = step.text ^ stop }) task.steps in
          Groom.written (fenced (said_task { task with steps = stopped })) = Ok task);
      Test.make ~name:"groom: any text is read or refused, never raised" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          match (Groom.compared text, Groom.written text) with Error (`Groom refusal), Error (`Groom _) -> Groom.explained refusal <> "" | _ -> false);
      Test.make ~name:"groom: a question with one answer, and a task with no steps, are refused" ~count:(Pbt.count 200)
        Gen.(triple talk task (pair words option_))
        (fun (talk, task, (asked, only)) ->
          Groom.compared (fenced (said_talk { talk with questions = [ { question = asked; options = [ only ] } ] })) = Error (`Groom (Lone_option asked))
          && Groom.written (fenced (said_task { task with steps = [] })) = Error (`Groom No_steps));
      Test.make ~name:"groom: answers are taken only when each question has one of its own" ~count:(Pbt.count 500)
        Gen.(pair talk (list_size (int_range 0 4) (int_range (-1) 3)))
        (fun (talk, options) ->
          let right =
            List.length options >= List.length talk.questions
            && List.for_all2 (fun (q : Protocol.groom_question) at -> at >= 0 && at < List.length q.options) talk.questions (List.take (List.length talk.questions) options)
          in
          match Groom.replied talk options with
          | Ok (Picked picks) -> right && List.map fst picks = talk.questions && List.for_all2 (fun ((q : Protocol.groom_question), picked) at -> List.nth q.options at = picked) picks (List.take (List.length picks) options)
          | Error (`Groom (Unanswered _)) -> not right
          | Ok (Left_to_models | In_words _) | Error (`Groom _) -> false);
      Test.make ~name:"groom: the same model twice is told apart, two models keep their names" ~count:(Pbt.count 100)
        Gen.(pair (oneof_list [ "Claude"; "Codex" ]) (oneof_list [ "Claude"; "Codex" ]))
        (fun (one, two) ->
          let pair = Groom.sides ~first:{ name = one; brand = "" } ~second:{ name = two; brand = "" } in
          pair.first.name = one && pair.first.name <> pair.second.name && (one = two || pair.second.name = two));
      Test.make ~name:"groom: neither draft's prompt carries the other's words, and the comparison carries both" ~count:(Pbt.count 100) words (fun asked ->
          let pair = Groom.sides ~first:{ name = "Claude"; brand = "" } ~second:{ name = "Codex"; brand = "" } in
          let has part text = Option.is_some (List.find_opt (fun at -> String.sub text at (String.length part) = part) (List.init (max 0 (String.length text - String.length part + 1)) Fun.id)) in
          let compared = Groom.comparing pair ~words:asked { one = "ONE-DRAFT"; two = "TWO-DRAFT" } in
          has asked (Groom.drafting pair First_seat ~recalled:"" asked) && has asked (Groom.drafting pair Second_seat ~recalled:"" asked) && has "ONE-DRAFT" compared && has "TWO-DRAFT" compared);
      Test.make ~name:"groom: the log keeps each groom once, as it last stood, in the order they came up" ~count:(Pbt.count 300)
        Gen.(list_size (int_range 0 20) (pair (int_range 0 4) (oneof_list Protocol.[ Groom_offered; Groom_declined; Groom_stopped; Groom_comparing { step = None } ])))
        (fun moves ->
          let events =
            List.mapi
              (fun at (id, stage) : Protocol.event -> { seq = at + 1; ts = float_of_int at; session = Session_id "s"; body = Groom_changed { groom = groom (string_of_int id) "c" stage } })
              moves
          in
          let first id = Option.get (List.find_index (fun (known, _) -> known = id) moves) in
          let last id = List.assoc id (List.rev moves) in
          let ids = List.sort (fun one other -> Int.compare (first one) (first other)) (List.sort_uniq Int.compare (List.map fst moves)) in
          Groom.of_events events = List.map (fun id -> (float_of_int (first id), groom (string_of_int id) "c" (last id))) ids);
    ]
