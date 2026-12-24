type pair = { first : Protocol.groom_side; second : Protocol.groom_side }
type drafts = { one : string; two : string }

type reply =
  | Picked of (Protocol.groom_question * Protocol.groom_option) list
  | Left_to_models
  | In_words of string

type refusal = Unfenced | Misread | Lone_option of string | No_steps | Unanswered of string

let explained = function
  | Unfenced -> "the answer has no ```json block"
  | Misread -> "the ```json block does not fit the schema"
  | Lone_option question -> "the question \"" ^ question ^ "\" needs at least two options"
  | No_steps -> "the task names no steps"
  | Unanswered question -> "\"" ^ question ^ "\" has no answer yet"

(** What the models answer with. *)
module Wire = struct
  open Jsonkit.Primitives

  type seat = One [@name "one"] | Two [@name "two"] [@@deriving json, jsonschema] [@@compact_variants]

  type choice = {
    title : Derived.Words.t; [@description "The answer, in two to six words."]
    reason : Derived.Words.t; [@description "What speaks for it, or what it costs, in one plain sentence."]
    by : seat list; [@description "Whose draft wanted it; empty when it was in neither."]
  }
  [@@deriving json, jsonschema]

  type question = {
    question : Derived.Words.t; [@description "One short question about what the person wants, not about the code."]
    options : choice list; [@description "Two answers, three at most."]
  }
  [@@deriving json, jsonschema]

  type line = { by : seat; text : Derived.Words.t [@description "What it said, in one or two plain sentences."] } [@@deriving json, jsonschema]

  type compared = {
    agreed : Derived.Words.t; [@description "What both drafts agree on, in one plain sentence that says what will be done."]
    questions : question list;
        [@description "Only what the person alone can decide: what they want, what they give up. At most three, and none when the drafts and the code settle it all."]
    settled : line list list; [@description "Where the drafts differed and the code settles it: each an exchange of one or two lines, what one said and what the other answers. At most five."]
  }
  [@@deriving json, jsonschema]

  type step = {
    text : Derived.Words.t; [@description "The step, in a few words."]
    path : string option; [@option] [@description "The file it is about, from the project's root."]
    line : int option; [@option] [@description "The line in that file, when you have read it."]
  }
  [@@deriving json, jsonschema]

  type task = {
    title : Derived.Words.t; [@description "What will be true when it is done, in a few words."]
    goal : Derived.Words.t; [@description "One plain sentence for the person."]
    within : Derived.Words.t list; [@description "What this task does, each in a few words."]
    without : Derived.Words.t list; [@description "What it leaves out on purpose."]
    steps : step list; [@description "The steps in order."]
    done_when : Derived.Words.t list; [@description "What can be checked at the end."]
  }
  [@@deriving json, jsonschema]
end

let shaped schema = "Answer with one ```json block and nothing else. It fits this JSON schema:\n" ^ Yojson.Basic.to_string schema

let sides ~(first : Protocol.groom_side) ~(second : Protocol.groom_side) =
  { first; second = (match String.equal first.name second.name with true -> { second with name = "a second " ^ second.name } | false -> second) }

let reading =
  "You only read now: look at the project's files with the tools you have, and change nothing. No one writes code before the person says so."

let plainly = "Write in the language of the person's request, in plain short words they understand without knowing the code."

let drafting pair seat ~recalled words =
  let mine, other = match (seat : Protocol.groom_seat) with First_seat -> (pair.first, pair.second) | Second_seat -> (pair.second, pair.first) in
  String.concat "\n\n"
    (Option.to_list (Derived.Words.spoken (Some recalled))
    @ [
         Printf.sprintf
           "You are %s. The person asked for the task below, and it is not thought through yet. You and %s each draft it alone, without seeing the other's draft; then the drafts are compared."
           mine.name other.name;
         reading;
         "Read the code the task touches. Then write your draft in Markdown, at most 400 words: what the person wants, what belongs in the task and what does not, the steps with their files as path:line, what can go wrong, how to tell it is done, and the choices only the person can make, each with your own pick and why.";
         plainly;
         "The task:\n" ^ words;
       ])

let comparing pair ~words { one; two } =
  String.concat "\n\n"
    [
      Printf.sprintf "Two models drafted the person's task apart: %s is one, %s is two. Settle the drafts." pair.first.name pair.second.name;
      reading;
      "Where they differ, look in the code and settle it yourself; the better reason wins, whoever gave it. Leave to the person only what is a matter of what they want.";
      plainly;
      "The task:\n" ^ words;
      "Draft one:\n" ^ one;
      "Draft two:\n" ^ two;
      shaped Wire.compared_jsonschema;
    ]

let parsed of_json answer =
  Result.bind (Option.to_result ~none:(`Groom Unfenced) (Plan.fenced answer)) (fun block -> Result.map_error (fun (`Derived _) -> `Groom Misread) (Derived.parsed of_json block))

let compared answer =
  let seat = function Wire.One -> Protocol.First_seat | Two -> Second_seat in
  Result.bind (parsed Wire.compared_of_json answer) (fun ({ agreed; questions; settled } : Wire.compared) ->
      let question ({ question; options } : Wire.question) =
        {
          Protocol.question = Derived.Words.said question;
          options =
            List.map
              (fun ({ title; reason; by } : Wire.choice) : Protocol.groom_option ->
                { title = Derived.Words.said title; reason = Derived.Words.said reason; by = List.map seat by })
              options;
        }
      in
      Option.fold
        ~none:
          (Ok
             {
               Protocol.said = Derived.Words.said agreed;
               questions = List.map question questions;
               settled =
                 List.filter_map
                   (function
                     | [] -> None
                     | _ :: _ as lines ->
                         Some { Protocol.lines = List.map (fun ({ by; text } : Wire.line) : Protocol.groom_line -> { by = seat by; text = Derived.Words.said text }) lines })
                   settled;
             })
        ~some:(fun ({ question; _ } : Wire.question) -> Error (`Groom (Lone_option (Derived.Words.said question))))
        (List.find_opt (function ({ options = [] | [ _ ]; _ } : Wire.question) -> true | _ -> false) questions))

let replied (talk : Protocol.groom_talk) options =
  let rec paired questions options =
    match (questions, options) with
    | [], _ -> Ok []
    | (question : Protocol.groom_question) :: rest, _ ->
        Result.bind
          (Option.to_result ~none:(`Groom (Unanswered question.question))
             (Option.bind (List.nth_opt options 0) (fun at -> if at < 0 then None else List.nth_opt question.options at)))
          (fun picked -> Result.map (List.cons (question, picked)) (paired rest (List.drop 1 options)))
  in
  Result.map (fun picks -> Picked picks) (paired talk.questions options)

let writing ~words (talk : Protocol.groom_talk) reply =
  let question ({ question; options } : Protocol.groom_question) =
    question ^ "\n" ^ String.concat "\n" (List.map (fun ({ title; reason; _ } : Protocol.groom_option) -> "- " ^ title ^ ": " ^ reason) options)
  in
  let asked = String.concat "\n\n" (List.map question talk.questions) in
  String.concat "\n\n"
    (List.concat
       [
         [ "Two models thought the person's task through and settled what they could. Write the task down for the agent that will do it.";
         reading;
         plainly;
         "The task as the person said it:\n" ^ words;
         "What the models agree on:\n" ^ talk.said ];
         (match talk.settled with
         | [] -> []
         | settled -> [
             "What they settled:\n"
             ^ String.concat "\n"
                 (List.map (fun ({ lines } : Protocol.groom_exchange) -> "- " ^ String.concat " / " (List.map (fun ({ text; _ } : Protocol.groom_line) -> text) lines)) settled) ]);
         (match (talk.questions, reply) with
         | [], (Picked _ | Left_to_models) -> []
         | _ :: _, Picked picks -> [
             "What the person decided:\n"
             ^ String.concat "\n" (List.map (fun ((asked : Protocol.groom_question), (picked : Protocol.groom_option)) -> "- " ^ asked.question ^ " " ^ picked.title) picks) ]
         | _ :: _, Left_to_models -> [ "The person leaves these to you; pick the safer answer to each and say it in the task:\n" ^ asked ]
         | _, In_words said -> [ "They were asked:\n" ^ asked ^ "\n\nThe person answers in their own words, which win over the options:\n" ^ said ]);
         [ "Name a file or a line only when you have read it."; shaped Wire.task_jsonschema ];
       ])

let written answer =
  let stepped text =
    let rec closed at = match at > 0 && String.contains ".:;, " text.[at - 1] with true -> closed (at - 1) | false -> at in
    match closed (String.length text) with 0 -> text | length -> String.sub text 0 length
  in
  Result.bind (parsed Wire.task_of_json answer) (fun (task : Wire.task) ->
      let said = List.map Derived.Words.said in
      match task.steps with
      | [] -> Error (`Groom No_steps)
      | _ :: _ ->
          Ok
            {
              Protocol.title = Derived.Words.said task.title;
              goal = Derived.Words.said task.goal;
              within = said task.within;
              without = said task.without;
              steps =
                List.map
                  (fun ({ text; path; line } : Wire.step) : Protocol.groom_step_line ->
                    { text = stepped (Derived.Words.said text); place = Option.map (fun path -> { Protocol.path; line }) (Derived.Words.spoken path) })
                  task.steps;
              done_when = said task.done_when;
            })

let again refusal = "That could not be read: " ^ explained refusal ^ ". Give the whole answer again, right this time."

let told (task : Protocol.groom_task) =
  let listed title = function [] -> [] | lines -> [ "## " ^ title ^ "\n\n" ^ String.concat "\n" lines ] in
  let dashed = List.map (( ^ ) "- ") in
  String.concat "\n\n"
    ([ "# " ^ task.title; task.goal ]
    @ listed "In this task" (dashed task.within)
    @ listed "Not in this task" (dashed task.without)
    @ listed "Steps"
        (List.mapi
           (fun at ({ text; place } : Protocol.groom_step_line) ->
             Printf.sprintf "%d. %s%s" (at + 1) text
               (Option.fold ~none:""
                  ~some:(fun ({ path; line } : Protocol.citation) -> ": `" ^ path ^ Option.fold ~none:"" ~some:(Printf.sprintf ":%d") line ^ "`")
                  place))
           task.steps)
    @ listed "Done when" (dashed task.done_when))

let of_events events =
  List.rev
    (List.fold_left
       (fun known (event : Protocol.event) ->
         match event.body with
         | Groom_changed { groom } -> (
             match List.partition (fun (_, (held : Protocol.groom)) -> held.groom = groom.groom) known with
             | [], _ -> (event.ts, groom) :: known
             | _ :: _, _ -> List.map (fun ((at, (held : Protocol.groom)) as kept) -> if held.groom = groom.groom then (at, groom) else kept) known)
         | _ -> known)
       [] events)

type standing = Under_way of string | Awaits_person | Over

let standing (groom : Protocol.groom) =
  let doing words step = Under_way (Option.value ~default:words step) in
  match groom.stage with
  | Groom_reading _ -> Under_way "Grooming the task"
  | Groom_comparing { step } -> doing "Comparing the drafts" step
  | Groom_writing { step; _ } -> doing "Writing the task" step
  | Groom_offered | Groom_asking _ | Groom_ready _ -> Awaits_person
  | Groom_declined | Groom_started _ | Groom_stopped | Groom_failed _ -> Over
