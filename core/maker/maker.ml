(** How one written file fared in the host. *)
type outcome = Runs | Breaks of Protocol.widget_failure | Silent

open Lwt.Syntax

type made = Made of Protocol.widget_id | Needs of string

type progress =
  | Asked of { attempt : int }
  | Answered of { attempt : int; input : int; output : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }

type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

let made log ~project ~skills ~folder ~on ~basis model wish =
  let patience = 30 in
  let system =
    String.concat "\n"
      [
        "You write widgets for TeaIDE in Dartea, the subset of Elm that the core interprets.";
        "Answer with exactly one ```elm block holding the whole module, and nothing else.";
        "The module name is the widget's name: Latin letters, starting with a capital, not taken (Bus, Widget, Feed, Auto, Live, Main, Agent, Teaide and the integration modules).";
        "Draw only with the constructors of the Widget module. Take data from Bus and the integration modules below; invent nothing.";
        "When none of the integrations below gives the data the person asks for, write no module: answer with one line `Needs: <the integration and what it must read>`, such as `Needs: a SQLite integration that lists the tables of a database file`.";
        "Start from the Auto module: first a widget that runs, such as `main = Auto.tool \"Title\" [ ... ] Jira.searchJiraIssuesUsingJqlFeed`, then customise only what the person asked for, reusing `Auto.view` for the parts you do not draw yourself.";
        "Make it look like TeaIDE, not like a generic dashboard: follow the carbon-design skill below (density, the colour budget, every state with its copy, readable in a 17 rem dock).";
        (match basis with
        | New_widget -> ""
        | Changing { widget = Widget_id name; _ } ->
            "This time you change a widget that exists, " ^ name ^ ": keep its module name, keep what the person did not ask to change, and send the whole module back.");
        "";
        Skills.Catalog.inlined ~cap:16_384 (Option.to_list (Skills.Catalog.find (Skills.Catalog.discover skills) "carbon-design"));
        "";
        (match In_channel.with_open_bin (List.fold_left Filename.concat project [ ".teaide"; "brief.md" ]) In_channel.input_all with
        | exception Sys_error _ -> "(the reference is not ready yet)"
        | text -> text);
      ]
  in
  let explained : Protocol.widget_failure -> string = function
    | Compile_failed { report } | Misshaped { report } -> report
    | Name_taken -> "This module name is reserved by the core."
    | Budget_exhausted -> "The widget ran out of its step budget and was stopped."
    | Crashed { report } -> "The widget crashed: " ^ report
    | Interpreter_stuck { report } -> "The interpreter failed: " ^ report
    | Undeclared { module_name; name } -> "There is no declaration of " ^ module_name ^ "." ^ name
    | Task_failed -> "A task of the widget ended in an error."
    | Calls_exhausted -> "The widget ran out of its call budget."
    | Call_blocked -> "The policy blocked a call of the widget."
    | Hole_reached -> "The widget reached a hole in the program."
    | Endless_commands -> "The widget keeps producing commands without end."
    | Restless_subscriptions -> "The widget's subscriptions never settle."
  in
  let code answer =
    let lines = String.split_on_char '\n' answer in
    let rec inside acc = function
      | [] -> List.rev acc
      | line :: _ when String.starts_with ~prefix:"```" (String.trim line) -> List.rev acc
      | line :: rest -> inside (line :: acc) rest
    in
    let rec opening = function
      | [] -> None
      | line :: rest when String.starts_with ~prefix:"```" (String.trim line) -> Some (String.concat "\n" (inside [] rest))
      | _ :: rest -> opening rest
    in
    Option.value ~default:answer (opening lines)
  in
  let named source =
    List.find_map
      (fun line ->
        match String.split_on_char ' ' (String.trim line) with
        | "module" :: name :: _ when String.length name > 0 && Char.uppercase_ascii name.[0] = name.[0] -> Some name
        | _ -> None)
      (String.split_on_char '\n' source)
  in
  let needed answer =
    List.find_map
      (fun line ->
        let line = String.trim line in
        match String.starts_with ~prefix:"Needs:" line with
        | true -> Some (String.trim (String.sub line 6 (String.length line - 6)))
        | false -> None)
      (String.split_on_char '\n' answer)
  in
  let settled name seen =
    let rec watch seen =
      Lwt.bind (Log.after log seen) (fun events ->
          let mine =
            List.find_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Widget_failed { widget = Widget_id widget; failure } when widget = name -> Some (Breaks failure)
                | Widget_live { widget = Widget_id widget; _ } when widget = name -> Some Runs
                | _ -> None)
              events
          in
          Option.fold ~none:(watch (Log.last log)) ~some:Lwt.return mine)
    in
    Lwt.pick [ watch seen; Lwt.map (fun () -> Silent) (Lwt_unix.sleep (Float.of_int patience)) ]
  in
  let rec attempt number history =
    Telemetry.Span.lwt Entry "maker.attempt" [ ("teaide.attempt", `Int number) ] @@ fun _ ->
    Lwt.bind (on (Asked { attempt = number })) (fun () ->
        Lwt.bind (Model.turn model ~cue:(Widget { wish }) ~system history) (function
          | Error (`Model fault) -> Lwt.return_error (Protocol.Model_failed { fault })
          | Ok (reply : Llm.reply) -> (
              let answer = reply.text in
              let* () = on (Answered { attempt = number; input = reply.usage.input + reply.usage.cached + reply.usage.written; output = reply.usage.output }) in
              let source = code answer in
              let again note = history @ [ { Llm.role = Assistant; text = answer }; { Llm.role = User; text = note } ] in
              match (named source, needed answer, basis) with
              | Some name, _, Changing { widget = Widget_id kept; _ } when name <> kept && number < 3 ->
                  attempt (number + 1) (again ("Keep the module name " ^ kept ^ ": this changes " ^ kept ^ " in place. Send the whole module again."))
              | None, Some integration, _ -> Lwt.return_ok (Needs integration)
              | None, None, _ when number < 3 -> attempt (number + 1) (again "It has no line `module Name exposing (main)`. Send the whole module.")
              | None, None, _ -> Lwt.return_error (Protocol.Model_sent_no_module { attempts = number })
              | Some name, _, _ ->
                  let widget = Protocol.Widget_id name and seen = Log.last log in
                  (match Sys.file_exists folder with
                  | true -> ()
                  | false -> ( try Sys.mkdir folder 0o755 with Sys_error _ -> ()));
                  Out_channel.with_open_bin (Filename.concat folder (name ^ ".elm")) (fun channel -> output_string channel source);
                  Lwt.bind (on (Wrote { attempt = number; widget })) (fun () ->
                      Lwt.bind (settled name seen) (function
                        | Runs -> Lwt.return_ok (Made widget)
                        | Silent -> Lwt.return_error (Protocol.Widget_unanswered { widget; seconds = patience })
                        | Breaks failure when number < 3 ->
                            Lwt.bind (on (Broke { attempt = number; widget; failure })) (fun () ->
                                attempt (number + 1) (again ("The core answered:\n" ^ explained failure ^ "\n\nFix it and send the whole module.")))
                        | Breaks failure -> Lwt.return_error (Protocol.Widget_build_failed { widget; attempts = number; failure }))))))
  in
  attempt 1
    [
      {
        Llm.role = User;
        text =
          (match basis with
          | New_widget -> "The person asks: " ^ wish
          | Changing { widget = Widget_id name; source } ->
              "The person asks you to change the widget " ^ name ^ ": " ^ wish ^ "\n\nIts whole source now:\n\n```elm\n" ^ source ^ "\n```");
      };
    ]

let ask log ~project ~skills ~reply wish =
  let info info = reply (Protocol.Info { info }) in
  match Model.read ~project with
  | Error (`Model setup) -> reply (Protocol.Problem { problem = Model_not_configured { setup } })
  | Ok model ->
      let attempts = ref 1 in
      Lwt.bind (info (Widget_requested { model = Model.name model })) (fun () ->
          Lwt.bind
            (made log ~project ~skills ~folder:(Filename.concat project "widgets") ~basis:New_widget
               ~on:(function
                 | Broke { attempt; widget; _ } -> info (Widget_retrying { widget; attempt = attempt + 1 })
                 | Asked { attempt } ->
                     attempts := attempt;
                     Lwt.return_unit
                 | Answered _ | Wrote _ -> Lwt.return_unit)
               model wish)
            (function
              | Ok (Made widget) -> info (Widget_ready { widget; attempt = !attempts })
              | Ok (Needs _) -> reply (Protocol.Problem { problem = Model_sent_no_module { attempts = 1 } })
              | Error problem -> reply (Protocol.Problem { problem })))

let wish text =
  List.find_map
    (fun prefix -> if String.starts_with ~prefix text then Some (String.trim (String.sub text (String.length prefix) (String.length text - String.length prefix))) else None)
    [ "widget:"; "Widget:"; "widget "; "Widget " ]
