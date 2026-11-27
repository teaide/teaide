(** How one written file fared in the host. *)
type outcome = Runs | Breaks of Protocol.widget_failure | Silent

let ask log ~project ~skills ~reply wish =
  let problem problem = reply (Protocol.Problem { problem }) in
  let info info = reply (Protocol.Info { info }) in
  let patience = 30 in
  let system =
    String.concat "\n"
      [
        "You write widgets for TeaIDE in Dartea, the subset of Elm that the core interprets.";
        "Answer with exactly one ```elm block holding the whole module, and nothing else.";
        "The module name is the widget's name: Latin letters, starting with a capital, not taken (Bus, Widget, Feed, Auto, Live, Main, Agent, Teaide and the integration modules).";
        "Draw only with the constructors of the Widget module. Take data from Bus and the integration modules below; invent nothing.";
        "Start from the Auto module: first a widget that runs, such as `main = Auto.tool \"Title\" [ ... ] Jira.searchJiraIssuesUsingJqlFeed`, then customise only what the person asked for, reusing `Auto.view` for the parts you do not draw yourself.";
        "Make it look like TeaIDE, not like a generic dashboard: follow the carbon-design skill below (density, the colour budget, every state with its copy, readable in a 17 rem dock).";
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
  let rec attempt model number prompt =
    Telemetry.Span.lwt Entry "maker.attempt" [ ("teaide.attempt", `Int number) ] @@ fun _ ->
    Lwt.bind (Model.answer model ~system prompt) (function
      | Error (`Model fault) -> problem (Model_failed { fault })
      | Ok answer -> (
          let source = code answer in
          match named source with
          | None when number < 3 ->
              attempt model (number + 1)
                (prompt ^ "\n\nYour answer:\n" ^ answer ^ "\n\nIt has no line `module Name exposing (main)`. Send the whole module.")
          | None -> problem (Model_sent_no_module { attempts = number })
          | Some name ->
              let widget = Protocol.Widget_id name and seen = Log.last log in
              if not (Sys.file_exists (Filename.concat project "widgets")) then Sys.mkdir (Filename.concat project "widgets") 0o755;
              Out_channel.with_open_bin (List.fold_left Filename.concat project [ "widgets"; name ^ ".elm" ]) (fun channel ->
                  output_string channel source);
              Lwt.bind (settled name seen) (function
                | Runs -> info (Widget_ready { widget; attempt = number })
                | Silent -> problem (Widget_unanswered { widget; seconds = patience })
                | Breaks failure when number < 3 ->
                    Lwt.bind (info (Widget_retrying { widget; attempt = number + 1 })) (fun () ->
                        attempt model (number + 1)
                          (String.concat "\n\n"
                             [
                               prompt;
                               "Your code:\n```elm\n" ^ source ^ "\n```";
                               "The core answered:\n" ^ explained failure;
                               "Fix it and send the whole module.";
                             ]))
                | Breaks failure -> problem (Widget_build_failed { widget; attempts = number; failure }))))
  in
  match Model.read ~project with
  | Error (`Model setup) -> problem (Model_not_configured { setup })
  | Ok model ->
      Lwt.bind (info (Widget_requested { model = Model.name model })) (fun () -> attempt model 1 ("The person asks: " ^ wish))

let wish text =
  List.find_map
    (fun prefix -> if String.starts_with ~prefix text then Some (String.trim (String.sub text (String.length prefix) (String.length text - String.length prefix))) else None)
    [ "widget:"; "Widget:"; "widget "; "Widget " ]
