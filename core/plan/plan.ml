module Task = struct
  type t = { title : string; brief : string }

  let title_of brief =
    let line =
      Option.value ~default:""
        (List.find_opt (fun line -> line <> "") (List.map String.trim (String.split_on_char '\n' brief)))
    in
    let line =
      String.concat " "
        (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\t' | '\r' | '\012' | '\011' -> ' ' | c -> c) line)))
    in
    let line =
      List.fold_left
        (fun line prefix -> if String.starts_with ~prefix line then String.trim (String.sub line (String.length prefix) (String.length line - String.length prefix)) else line)
        line [ "- "; "* "; "### "; "## "; "# " ]
    in
    let chars text = String.fold_left (fun count c -> if Char.code c land 0xC0 = 0x80 then count else count + 1) 0 text in
    let ticks text = String.fold_left (fun count c -> if c = '`' then count + 1 else count) 0 text in
    let words text = List.filter (fun word -> word <> "") (String.split_on_char ' ' text) in
    let balanced text =
      match ticks text mod 2 with
      | 0 -> text
      | _ -> String.trim (String.sub text 0 (String.rindex text '`'))
    in
    let labelled =
      Option.bind (String.index_opt line ':') (fun at ->
          let label = String.trim (String.sub line 0 at) in
          match (label, chars label <= 40, List.length (words label) <= 6, ticks label mod 2) with
          | "", _, _, _ -> None
          | label, true, true, 0 -> Some label
          | _ -> None)
    in
    let clause =
      List.fold_left
        (fun clause separator ->
          let n = String.length separator in
          let rec cut at =
            if at + n > String.length clause then clause
            else if at >= 2 && String.sub clause at n = separator && ticks (String.sub clause 0 at) mod 2 = 0 then String.sub clause 0 at
            else cut (at + 1)
          in
          cut 0)
        line [ ". "; "; "; " — "; " – "; " (" ]
    in
    let fitted =
      match chars clause <= 40 with
      | true -> clause
      | false ->
          let kept, _ =
            List.fold_left
              (fun (kept, size) word ->
                match (kept, size + 1 + chars word <= 40) with
                | [], _ -> ([ word ], chars word)
                | _, true -> (kept @ [ word ], size + 1 + chars word)
                | _, false -> (kept, 41))
              ([], 0) (words clause)
          in
          let joined = String.concat " " kept in
          let joined =
            match chars joined <= 39 with
            | true -> joined
            | false ->
                let rec cut at seen =
                  match (at >= String.length joined, seen = 39 && Char.code joined.[at] land 0xC0 <> 0x80) with
                  | true, _ | _, true -> String.sub joined 0 at
                  | false, false -> cut (at + 1) (if Char.code joined.[at] land 0xC0 = 0x80 then seen else seen + 1)
                in
                cut 0 0
          in
          let text = balanced joined in
          let text = match text with "" -> String.concat "" (String.split_on_char '`' (String.concat " " kept)) | text -> text in
          let trimmed =
            List.fold_left
              (fun text suffix -> if String.ends_with ~suffix text then String.sub text 0 (String.length text - String.length suffix) else text)
              text [ ","; ":"; ";"; "." ]
          in
          trimmed ^ "…"
    in
    match labelled with Some label -> label | None -> balanced fitted

  let make ~title ~brief =
    match (String.trim title, String.trim brief) with
    | "", _ | _, "" -> None
    | title, brief -> Some { title; brief }

  let of_brief brief = match String.trim brief with "" -> None | brief -> Some { title = title_of brief; brief }
  let planner = { title = "Plan the goal"; brief = "Plan the goal" }
end

type navigation = Open_project | Open_worktree

type t =
  | Navigate of { project : string; destination : navigation }
  | One of Task.t
  | Split of { first : Task.t; second : Task.t; rest : Task.t list; why : string }
  | No_work of string
  | Workspace of { surface : Protocol.workspace_surface; task : Task.t }
  | Ambiguous of { question : string; options : string list }

type refusal = Unfenced | Unreadable of string | Missing of string | Unexplained | Unknown_target of string

let tasks = function
  | One task -> [ task ]
  | Split { first; second; rest; _ } -> first :: second :: rest
  | No_work _ | Workspace _ | Ambiguous _ | Navigate _ -> []

let fenced answer =
  let lines = String.split_on_char '\n' answer in
  let rec opened = function
    | [] -> None
    | line :: rest when String.starts_with ~prefix:"```json" (String.trim line) -> Some (closed [] rest)
    | _ :: rest -> opened rest
  and closed kept = function
    | [] -> String.concat "\n" (List.rev kept)
    | line :: _ when String.starts_with ~prefix:"```" (String.trim line) -> String.concat "\n" (List.rev kept)
    | line :: rest -> closed (line :: kept) rest
  in
  match (opened lines, String.trim answer) with
  | Some block, _ -> Some block
  | None, text when String.starts_with ~prefix:"{" text -> Some text
  | None, _ -> None

module Wire = struct
  open Derived.Lenient

  type task = { brief : Derived.Words.t option; [@option] title : Derived.Words.t option [@option] } [@@deriving of_json]

  type plan = {
    target : Derived.Words.t option; [@option]
    no_work : Derived.Words.t option; [@option]
    split : Derived.Words.t option; [@option]
    surface : Derived.Words.t option; [@option]
    project : Derived.Words.t option; [@option]
    destination : Derived.Words.t option; [@option]
    question : Derived.Words.t option; [@option]
    tasks : Derived.Foreign.t list option; [@option]
    options : Derived.Words.t list option; [@option]
  }
  [@@deriving of_json]
end

let read answer =
  let block = fenced answer in
  let text words = Option.map (fun (value : Derived.Words.t) -> (value :> string)) words in
  let pointing brief =
    let lowered = String.lowercase_ascii brief in
    List.find_opt
      (fun piece ->
        let n = String.length piece in
        let rec at i = i + n <= String.length lowered && (String.sub lowered i n = piece || at (i + 1)) in
        at 0)
      [
        "above"; "below"; "the first part"; "the second part"; "the other part"; "the first task"; "the other task"; "previous part";
        "previous task"; "other agent"; "another agent"; "выше"; "ниже"; "первой част"; "другой задач"; "другого агента";
      ]
  in
  let standing tasks =
    List.map
      (fun (task : Task.t) ->
        match pointing task.brief with
        | None -> task
        | Some _ ->
            {
              task with
              brief =
                String.concat "\n\n"
                  (task.brief
                  :: "The other tasks of this goal, for reference. Other agents do them in their own copies of the project; you see only this brief, so take what you share with them from here:"
                  :: List.filter_map
                       (fun (other : Task.t) -> if other == task then None else Some ("### " ^ other.title ^ "\n\n" ^ other.brief))
                       tasks);
            })
      tasks
  in
  let listed json =
    List.fold_left
      (fun found item ->
        Result.bind found (fun found ->
            match Derived.Foreign.read Wire.task_of_json item with
            | Ok { brief = Some brief; title } ->
                let brief = (brief : Derived.Words.t :> string) and title = text title in
                Option.fold ~none:(Error (Missing "brief"))
                  ~some:(fun task -> Ok (found @ [ task ]))
                  (Option.fold ~none:(Task.of_brief brief) ~some:(fun title -> Task.make ~title ~brief) title)
            | Ok _ | Error _ -> Error (Missing "brief")))
      (Ok [])
      (Option.value ~default:[] json)
  in
  match block with
  | None -> Error Unfenced
  | Some block -> (
      match Yojson.Safe.from_string block with
      | exception Yojson.Json_error report -> Error (Unreadable report)
      | json -> (
          match Derived.read Wire.plan_of_json json with
          | Error _ -> Error (Unreadable "not a JSON object")
          | Ok json -> (
              match Option.value ~default:"project" (text json.target) with
              | "project" -> (
                  match (text json.no_work, listed json.tasks) with
                  | Some reason, _ -> Ok (No_work reason)
                  | None, Error refusal -> Error refusal
                  | None, Ok [] -> Error (Missing "tasks")
                  | None, Ok [ task ] -> Ok (One task)
                  | None, Ok (_ :: _ :: _ as tasks) -> (
                      match (text json.split, standing tasks) with
                      | None, _ -> Error Unexplained
                      | Some why, first :: second :: rest -> Ok (Split { first; second; rest; why })
                      | Some _, ([] | [ _ ]) -> Error (Missing "tasks")))
              | "workspace" -> (
                  match (listed json.tasks, text json.surface) with
                  | Error refusal, _ -> Error refusal
                  | Ok [], _ -> Error (Missing "tasks")
                  | Ok (task :: _), (None | Some "widget") -> Ok (Workspace { surface = Widget; task })
                  | Ok (task :: _), Some "layer" -> Ok (Workspace { surface = Layer; task })
                  | Ok _, Some other -> Error (Unknown_target ("workspace " ^ other)))
              | "navigation" -> (
                  match (text json.project, text json.destination) with
                  | None, _ -> Error (Missing "project")
                  | Some project, Some "project" -> Ok (Navigate { project; destination = Open_project })
                  | Some project, Some "worktree" -> Ok (Navigate { project; destination = Open_worktree })
                  | Some _, None -> Error (Missing "destination")
                  | Some _, Some other -> Error (Unknown_target ("navigation " ^ other)))
              | "ambiguous" ->
                  (match text json.question with
                  | None -> Error (Missing "question")
                  | Some question ->
                      let options =
                        List.fold_left
                          (fun options label ->
                            let label = Derived.Words.said label in
                            if List.mem label options then options else label :: options)
                          [] (Option.value ~default:[] json.options)
                        |> List.rev
                      in
                      let options =
                        match options with [ _; _ ] | [ _; _; _ ] -> options | _ -> []
                      in
                      Ok (Ambiguous { question; options }))
              | other -> Error (Unknown_target other))))

let legacy answer =
  List.filter_map
    (fun line ->
      let line = String.trim line in
      Option.bind
        (List.find_map
           (fun prefix ->
             match String.starts_with ~prefix line with
             | true -> Some (String.sub line (String.length prefix) (String.length line - String.length prefix))
             | false -> None)
           [ "- "; "* " ])
        Task.of_brief)
    (String.split_on_char '\n' answer)

let explained = function
  | Unfenced -> "The planner answered without the ```json block of its plan."
  | Unreadable report -> "The planner's plan is not JSON: " ^ report
  | Missing field -> "The planner's plan has no " ^ field ^ "."
  | Unexplained -> "The planner split the goal into several tasks without saying why in split."
  | Unknown_target target -> "The planner named an unknown target: " ^ target
let progress_line text =
  let line = String.trim text in
  match line with
  | "" -> None
  | _ ->
      if List.exists (fun prefix -> String.starts_with ~prefix line) [ "{"; "["; "```" ] then None else Some line

let public_message text =
  let rec prose = function
    | line :: rest
      when not (List.exists (fun prefix -> String.starts_with ~prefix (String.trim line)) [ "`"; "{"; "[" ]) ->
        line :: prose rest
    | _ -> []
  in
  match String.trim (String.concat "\n" (prose (String.split_on_char '\n' (Edits.prose text)))) with
  | "" -> None
  | public -> Some public
