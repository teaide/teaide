open Lwt.Syntax

module Trial = struct
  type t = Fine | Garbled of string | Failing of string | Empty of string | Silent of string list

  let judged ~fed ~silent tree =
    let text (json : Yojson.Safe.t) = match json with `String text -> text | _ -> "" in
    let rec seen (json : Yojson.Safe.t) =
      match json with
      | `List [ `String "Notification"; `Assoc fields ] when List.assoc_opt "kind" fields = Some (`String "Error") ->
          [ `Error (String.concat ": " (List.filter (( <> ) "") [ text (Option.value ~default:`Null (List.assoc_opt "title" fields)); text (Option.value ~default:`Null (List.assoc_opt "subtitle" fields)) ])) ]
      | `List [ `String "Callout"; `Assoc fields ] when List.assoc_opt "kind" fields = Some (`String "Error") ->
          `Error (text (Option.value ~default:`Null (List.assoc_opt "label" fields))) :: seen (Option.value ~default:`Null (List.assoc_opt "body" fields))
      | `List [ `String "EmptyState"; `Assoc fields ] ->
          [ `Empty (String.concat ": " (List.filter (( <> ) "") [ text (Option.value ~default:`Null (List.assoc_opt "title" fields)); text (Option.value ~default:`Null (List.assoc_opt "text" fields)) ])) ]
      | `List items -> List.concat_map seen items
      | `Assoc members -> List.concat_map (fun (_, value) -> seen value) members
      | _ -> []
    in
    let found = seen tree in
    let errors = List.filter_map (function `Error text -> Some text | `Empty _ -> None) found in
    let contains piece whole =
      let n = String.length piece in
      let rec at i = i + n <= String.length whole && (String.sub whole i n = piece || at (i + 1)) in
      at 0
    in
    match
      ( List.find_opt (contains "did not fit") errors,
        errors,
        List.find_map (function `Empty text -> Some text | `Error _ -> None) found,
        fed,
        silent )
    with
    | Some garbled, _, _, _, _ -> Garbled garbled
    | None, first :: _, _, _, _ -> Failing first
    | None, [], Some empty, _ :: _, _ -> Empty empty
    | None, [], (Some _ | None), _, (_ :: _ as silent) -> Silent silent
    | None, [], (Some _ | None), _, [] -> Fine

  let retry = function
    | Fine | Silent _ -> None
    | Garbled line ->
        Some
          ("The widget ran against the live integrations and its data did not fit: " ^ line
         ^ ". Decode the integration's answer only with its typed calls (nameLive, nameOnce) and the types they give; never write a decoder for it yourself.")
    | Failing shown ->
        Some ("The widget ran against the live integrations and shows an error on its first data: " ^ shown ^ ". Check the arguments of its calls against the integration's tools.")
    | Empty shown ->
        Some
          ("The widget ran against the live integrations and shows its empty state although data came: " ^ shown
         ^ ". Check the arguments (paths, patterns, filters) and that the view reads the part of the answer that holds the items.")

  let describe = function
    | Fine -> "it ran against the live integrations and drew their data"
    | Garbled line -> "on live data, the data did not fit: " ^ line
    | Failing shown -> "on live data, it shows an error: " ^ shown
    | Empty shown -> "on live data, it shows its empty state: " ^ shown
    | Silent sources -> "these sources had not answered yet: " ^ String.concat ", " sources
end


type checked = Clean | Left of Design.Critique.finding list | Unchecked of string
type made = Made of { widget : Protocol.widget_id; trial : Trial.t; checked : checked } | Needs of string

type progress =
  | Asked of { attempt : int }
  | Answered of { attempt : int; input : int; output : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
  | Tried of { attempt : int; widget : Protocol.widget_id; trial : Trial.t }
  | Reviewed of { round : int; widget : Protocol.widget_id; tally : Design.Rounds.tally }
  | Criticising of { round : int; widget : Protocol.widget_id }
  | Criticised of { round : int; widget : Protocol.widget_id; dismissed : int; seen : int }
  | Fixing of { round : int; widget : Protocol.widget_id }
  | Kept of { round : int; widget : Protocol.widget_id }

type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

type bench = {
  sight : Protocol.widget_id -> Widgets.Host.sighting option Lwt.t;
  outlines : unit -> string list;
  studio : Studio.t;
  caller : Studio.caller;
  again : unit -> unit Lwt.t;
}

(** How one written file fared in the host. *)
type outcome = Runs | Breaks of Protocol.widget_failure | Silent

(** Whether an empty state on first data already went back to the model once; the second time it is the project's own. *)
type emptiness = Unasked | Asked_once

(** What the model has been told so far: whether an empty state on first data went back once, the tools its brief
    showed, how many times it asked to see more, and the last module it has, which blocks of changes apply to. *)
type told = { emptiness : emptiness; shown : Brief.Choice.t; looked : int; draft : string option }

(** A version the self-review shot: its round, its source and what the critique found in it. *)
type version = { round : int; source : string; findings : Design.Critique.finding list; shots : Design.Shot.Id.t list }

let made log ~skills ~folder ~on ~basis ~bench ~(tuning : Tuning.t) model wish =
  let rec anew work =
    Lwt.bind
      (Lwt.pick [ Lwt.map (fun result -> `Done result) (work ()); Lwt.map (fun () -> `Again) (bench.again ()) ])
      (function `Done result -> Lwt.return result | `Again -> anew work)
  in
  let critic_patience = 90. in
  let critic = match tuning.steps.critic with Maker_model -> Some model | Critic_named name -> Some (Model.named model name) | No_critic -> None in
  let shots studio caller (Protocol.Widget_id name) ~label =
    anew @@ fun () ->
    Option.fold
      ~none:(Lwt.return_error (`Browser (Design.Browser.Refused ("not a widget name: " ^ name))))
      ~some:(fun target ->
        Lwt.map (Result.map snd)
          (Studio.shoot studio caller target ~label Measured
             (List.filter_map (fun (width, height) -> Design.Shot.Viewport.make ~width ~height) [ (288, 720); (960, 720) ])))
      (Design.Target.widget name)
  in
  let patience = 30 in
  let attempts = tuning.effort.attempts and fixes = tuning.effort.fixes in
  let catalogue =
    Brief.Catalogue.make
      ~primitives:[ Widgets.Library.widget; Widgets.Library.action; Widgets.Library.feed; Widgets.Library.auto ]
      ~modules:(Widgets.Library.bus :: bench.outlines ())
  in
  let referenced text =
    let tokens = ref [] and token = Buffer.create 16 in
    let flush () =
      (match String.index_opt (Buffer.contents token) '.' with
      | Some at when at > 0 && Buffer.nth token 0 >= 'A' && Buffer.nth token 0 <= 'Z' && at + 1 < Buffer.length token -> tokens := Buffer.contents token :: !tokens
      | Some _ | None -> ());
      Buffer.clear token
    in
    String.iter (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' -> Buffer.add_char token c | _ -> flush ()) text;
    flush ();
    List.rev !tokens
  in
  let chosen =
    let asked = Brief.Choice.asked catalogue wish in
    match basis with New_widget -> asked | Changing { source; _ } -> Brief.Choice.widened catalogue (referenced source) asked
  in
  let brief = Brief.made catalogue chosen in
  let found = Skills.Catalog.discover skills in
  let stable =
    String.concat "\n"
      [
        "You write widgets for TeaIDE in Dartea, the subset of Elm that the core interprets.";
        "Answer with exactly one ```elm block holding the whole module, and nothing else.";
        "The module name is the widget's name: Latin letters, starting with a capital, not taken (Bus, Widget, Feed, Auto, Live, Main, Agent, Teaide and the integration modules).";
        "Draw only with the constructors of the Widget module. Take data from Bus and the integration modules; invent nothing.";
        "When no integration gives the data the person asks for, write no module: answer with one line `Needs: <the integration and what it must read>`, such as `Needs: a SQLite integration that lists the tables of a database file`.";
        "Integration answers are typed: a tool with a typed answer has `nameLive arguments ToMsg` (a Sub, for a tool that only reads) and `nameOnce arguments ToMsg` (a Cmd), and both hand your update a `Feed T` of the record type T its module declares. Use them, keep the Feed in your model and draw each of its states; never write a decoder for an integration's answer. A tool without a typed answer is drawn with `Auto.view` or `Auto.tool`.";
        "Make it look like TeaIDE, not like a generic dashboard: follow the carbon-design and project-widgets skills below (Carbon components before anything drawn by hand, density, the colour budget, every state with its copy, readable in a 17 rem dock, a live tile face).";
        "After it builds, the core runs it once against the live integrations and then shoots it at a dock's and a tab's size and measures the shots: what goes wrong comes back to you to fix.";
        Edits.asked;
        "";
        Skills.Catalog.inlined ~cap:tuning.caps.skills (List.filter_map (Skills.Catalog.find found) [ "carbon-design"; "project-widgets" ]);
        "";
        brief.stable;
      ]
  in
  let system =
    String.concat "\n\n"
      (List.filter (( <> ) "")
         [
           brief.asked;
           (match (chosen :> Brief.Tool.t list) with
           | [] -> ""
           | _ :: _ ->
               Option.fold ~none:""
                 ~some:(fun skill -> Result.fold ~ok:(fun text -> "## Patterns for data widgets\n\n" ^ String.trim text) ~error:(fun _ -> "") (Skills.Skill.file skill "reference/patterns.md"))
                 (Skills.Catalog.find found "project-widgets"));
           (match basis with
           | New_widget -> ""
           | Changing { widget = Widget_id name; _ } ->
               "This time you change a widget that exists, " ^ name ^ ": keep its module name, keep what the person did not ask to change, and send the whole module back.");
         ])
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
  let written ~draft answer : (string, [ `Edits of Edits.error ]) result =
    match (Edits.parse answer, draft) with
    | Some edits, Some draft -> Edits.apply edits draft
    | Some _, None | None, _ -> Ok (code answer)
  in
  let unapplied (`Edits (error : Edits.error)) =
    let piece = match error with Missing piece | Repeated piece -> piece in
    Printf.sprintf "A block of your changes did not apply: its search text was found %s in the module:\n%s\n\nSend the whole module."
      (match error with Missing _ -> "nowhere" | Repeated _ -> "more than once")
      (match String.length piece > 400 with true -> String.sub piece 0 400 ^ "…" | false -> piece)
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
  let built name source =
    let seen = Log.last log in
    (match Sys.file_exists folder with
    | true -> ()
    | false -> ( try Sys.mkdir folder 0o755 with Sys_error _ -> ()));
    Out_channel.with_open_bin (Filename.concat folder (name ^ ".elm")) (fun channel -> output_string channel source);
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
    Lwt.map (fun outcome -> (seen, outcome)) (Lwt.pick [ watch seen; Lwt.map (fun () -> Silent) (Lwt_unix.sleep (Float.of_int patience)) ])
  in
  let turned number history =
    Lwt.bind (anew (fun () -> Model.turn model ~cue:(Widget { wish }) ~stable ~system history)) (function
      | Error (`Model fault) -> Lwt.return_error fault
      | Ok (reply : Llm.reply) ->
          Lwt.map
            (fun () -> Ok reply.text)
            (on (Answered { attempt = number; input = reply.usage.input + reply.usage.cached + reply.usage.written; output = reply.usage.output })))
  in
  let tried widget seen =
    Lwt.map
      (Option.fold
         ~none:
           (Option.fold ~none:(Trial.Silent []) ~some:(fun failure -> Trial.Failing (explained failure))
              (List.find_map
                 (fun (event : Protocol.event) -> match event.body with Widget_failed { widget = failed; failure } when failed = widget -> Some failure | _ -> None)
                 (Log.since log seen)))
         ~some:(fun (sighting : Widgets.Host.sighting) -> Trial.judged ~fed:sighting.fed ~silent:sighting.silent sighting.tree))
      (anew (fun () -> bench.sight widget))
  in
  let reviewed (Protocol.Widget_id name as widget) ~trial ~source ~history =
    let fix_note findings shots =
      String.concat "\n"
        ([ "The widget runs. Its self-review shot it at a dock's and a tab's size; the critique measured these, a critic apart from you kept them, and \"verify\" ones the critic saw without a measurement:" ]
        @ List.map
            (fun (finding : Design.Critique.finding) ->
              Printf.sprintf "- [%s] %s: %s%s" (Design.Critique.severity_name finding.severity) (Design.Critique.check_name finding.check) finding.summary
                (match finding.places with [] -> "" | places -> " (" ^ String.concat ", " places ^ ")"))
            findings
        @ [ String.concat "\n" (List.map (fun (shot : Studio.shot) -> Design.Shot.marker shot.id) shots); "Fix these and keep everything else as it is: send the blocks of changes, or the whole module." ])
    in
    let weighty (finding : Design.Critique.finding) = match finding.severity with Must_fix | Should_fix -> true | Consider | Verify -> false in
    let finished ~on_disk first rest =
      let order ((_, tally) : version * Design.Rounds.tally) = (tally.must_fix, tally.should_fix, tally.consider) in
      let least = List.fold_left (fun least version -> min least (order version)) (order first) rest in
      let* preference =
        match (List.filter (fun version -> order version = least) (first :: rest), critic) with
        | (earliest, _) :: (_ :: _ as later), Some critic ->
            let latest, _ = List.nth later (List.length later - 1) in
            Lwt.map
              (fun preference -> Some (earliest.round, latest.round, preference))
              (anew (fun () ->
                   Lwt.pick
                     [
                       Studio.preferred critic
                         ~subject:(Printf.sprintf "the widget %s, round %d against round %d" name earliest.round latest.round)
                         ~first:earliest.shots ~second:latest.shots;
                       Lwt.map (fun () -> Design.Rounds.Neither) (Lwt_unix.sleep critic_patience);
                     ]))
        | ([ _ ] | []), _ | _, None -> Lwt.return_none
      in
      let prefer (a : version) (b : version) =
        Option.fold ~none:Design.Rounds.Neither
          ~some:(fun (earliest, latest, preference) -> if a.round = earliest && b.round = latest then preference else Design.Rounds.Neither)
          preference
      in
      let best, tally = Design.Rounds.best ~prefer (first, rest) in
      let+ () =
        match best.source = on_disk with
        | true -> Lwt.return_unit
        | false -> Lwt.bind (built name best.source) (fun _ -> on (Kept { round = best.round; widget }))
      in
      Made
        {
          widget;
          trial;
          checked = (match (tally.must_fix, tally.should_fix) with 0, 0 -> Clean | _ -> Left (List.filter weighty best.findings));
        }
    in
    let rec round number source history versions =
      let* shot = shots bench.studio bench.caller widget ~label:(Printf.sprintf "self-review %d" number) in
      match (shot, versions) with
      | Error (`Browser error), None ->
          Lwt.return
            (Made
               {
                 widget;
                 trial;
                 checked =
                   Unchecked
                     (match error with
                     | Design.Browser.No_browser -> "no Chrome or Chromium on this machine"
                     | Exited asked -> "the browser stopped while " ^ asked
                     | Timed_out waiting -> "the browser timed out waiting for " ^ waiting
                     | Refused report -> "the browser refused: " ^ report);
               })
      | Error (`Browser _), Some (first, rest) -> finished ~on_disk:source first rest
      | Ok shots, _ -> (
          let measured =
            List.filter
              (fun (finding : Design.Critique.finding) -> match finding.check with Spacing | Type_scale | Hierarchy | Accessibility -> false | _ -> true)
              (List.concat_map (fun (shot : Studio.shot) -> Option.value ~default:[] shot.findings) shots)
          in
          let judgement (finding : Design.Critique.finding) =
            match finding.check with
            | States | Gaps | Inset | Alignment | Hand_made -> weighty finding
            | Contrast | Hierarchy | Spacing | Type_scale | Overflow | Density | Word_breaks | Clipped_text | Field_icons | Accessibility -> false
          in
          let* criticised =
            match (List.find_opt judgement measured, critic, shots, Design.Target.widget name) with
            | None, _, _, _ -> Lwt.return_error (`Critic "nothing that needs judgement")
            | Some _, None, _, _ -> Lwt.return_error (`Critic "no critic")
            | Some _, Some critic, (first_shot : Studio.shot) :: _, Some target ->
                let* () = on (Criticising { round = number; widget }) in
                anew (fun () ->
                    Lwt.pick
                      [
                        Studio.criticise bench.studio bench.caller critic ~subject:(Printf.sprintf "the widget %s, round %d" name number) target first_shot.viewport
                          ~shots:(List.map (fun (shot : Studio.shot) -> shot.id) shots)
                          measured;
                        Lwt.map (fun () -> Error (`Critic "the critic did not answer in time")) (Lwt_unix.sleep critic_patience);
                      ])
            | Some _, Some _, [], _ | Some _, Some _, _, None -> Lwt.return_error (`Critic "nothing to show")
          in
          let findings = Result.fold ~ok:(fun (criticism : Studio.criticism) -> criticism.standing @ criticism.seen) ~error:(fun _ -> measured) criticised in
          let* () =
            Result.fold ~error:(fun _ -> Lwt.return_unit)
              ~ok:(fun (criticism : Studio.criticism) ->
                on
                  (Criticised
                     {
                       round = number;
                       widget;
                       dismissed = List.length (List.filter (fun (finding : Design.Critique.finding) -> finding.severity <> Verify) measured) - List.length criticism.standing;
                       seen = List.length criticism.seen;
                     }))
              criticised
          in
          let tally = Design.Rounds.tally findings in
          let* () = on (Reviewed { round = number; widget; tally }) in
          let version = ({ round = number; source; findings; shots = List.map (fun (shot : Studio.shot) -> shot.id) shots }, tally) in
          let first, rest = Option.fold ~none:(version, []) ~some:(fun (first, rest) -> (first, rest @ [ version ])) versions in
          match (tally.must_fix + tally.should_fix, number < fixes) with
          | 0, _ | _, false -> finished ~on_disk:source first rest
          | _, true -> (
              let note = fix_note (List.filter (fun (finding : Design.Critique.finding) -> weighty finding || finding.severity = Verify) findings) shots in
              let history = history @ [ { Llm.role = User; text = note } ] in
              let* () = on (Fixing { round = number + 1; widget }) in
              let* answer = turned (attempts + number + 1) history in
              match Result.map (fun answer -> (answer, written ~draft:(Some source) answer)) answer with
              | Error _ | Ok (_, Error _) -> finished ~on_disk:source first rest
              | Ok (_, Ok fixed) when fixed = source || named fixed <> Some name -> finished ~on_disk:source first rest
              | Ok (answer, Ok fixed) -> (
                  let* () = on (Wrote { attempt = attempts + number + 1; widget }) in
                  let* _, outcome = built name fixed in
                  match outcome with
                  | Runs -> round (number + 1) fixed (history @ [ { Llm.role = Assistant; text = answer } ]) (Some (first, rest))
                  | Breaks failure ->
                      let* () = on (Broke { attempt = attempts + number + 1; widget; failure }) in
                      finished ~on_disk:fixed first rest
                  | Silent -> finished ~on_disk:fixed first rest)))
    in
    round 0 source history None
  in
  let rec attempt number history (told : told) =
    Telemetry.Span.lwt Entry "maker.attempt" [ ("teaide.attempt", `Int number) ] @@ fun _ ->
    let* () = on (Asked { attempt = number }) in
    let* answer = turned number history in
    match answer with
    | Error fault -> Lwt.return_error (Protocol.Model_failed { fault })
    | Ok answer -> (
        let again note = history @ [ { Llm.role = Assistant; text = answer }; { Llm.role = User; text = note } ] in
        let reference names =
          let later = Brief.Choice.widened catalogue names told.shown in
          let added = Brief.Choice.added ~earlier:told.shown ~later in
          (later, match (added :> Brief.Tool.t list) with [] -> "" | _ :: _ -> Brief.shown added)
        in
        match written ~draft:told.draft answer with
        | Error unfit when number < attempts -> attempt (number + 1) (again (unapplied unfit)) told
        | Error (`Edits _) -> Lwt.return_error (Protocol.Model_sent_no_module { attempts = number })
        | Ok source -> (
            let told = { told with draft = Option.fold ~none:told.draft ~some:(fun _ -> Some source) (named source) } in
            match (named source, needed answer, Brief.requested answer, basis) with
            | None, _, (_ :: _ as names), _ when told.looked < 2 ->
                let shown, text = reference names in
                attempt number
                  (again
                     (match text with
                     | "" -> "Everything you asked to see is in the brief already. Write the widget now: send the whole module."
                     | text -> "What you asked to see, as the modules declare it:\n\n" ^ text ^ "\n\nNow write the widget: send the whole module."))
                  { told with shown; looked = told.looked + 1 }
            | Some name, _, _, Changing { widget = Widget_id kept; _ } when name <> kept && number < attempts ->
                attempt (number + 1) (again ("Keep the module name " ^ kept ^ ": this changes " ^ kept ^ " in place. Send the whole module again.")) told
            | None, Some integration, _, _ -> Lwt.return_ok (Needs integration)
            | None, None, _, _ when number < attempts -> attempt (number + 1) (again "It has no line `module Name exposing (main)`. Send the whole module.") told
            | None, None, _, _ -> Lwt.return_error (Protocol.Model_sent_no_module { attempts = number })
            | Some name, _, _, _ -> (
                let widget = Protocol.Widget_id name in
                let* () = on (Wrote { attempt = number; widget }) in
                let* seen, outcome = built name source in
                match outcome with
                | Silent -> Lwt.return_error (Protocol.Widget_unanswered { widget; seconds = patience })
                | Breaks failure when number < attempts ->
                    let* () = on (Broke { attempt = number; widget; failure }) in
                    let shown, text = reference (referenced (explained failure)) in
                    attempt (number + 1)
                      (again
                         ("The core answered:\n" ^ explained failure
                         ^ (match text with "" -> "" | text -> "\n\nWhat it calls, as the modules declare it:\n\n" ^ text)
                         ^ "\n\nFix it: send the blocks of changes, or the whole module."))
                      { told with shown }
                | Breaks failure -> Lwt.return_error (Protocol.Widget_build_failed { widget; attempts = number; failure })
                | Runs -> (
                    let* trial = tried widget seen in
                    let* () = on (Tried { attempt = number; widget; trial }) in
                    let kept = history @ [ { Llm.role = Assistant; text = answer } ] in
                    match (trial, Trial.retry trial, told.emptiness) with
                    | Trial.Empty _, Some _, Asked_once -> Lwt.map Result.ok (reviewed widget ~trial ~source ~history:kept)
                    | _, Some note, _ when number < attempts ->
                        attempt (number + 1) (again (note ^ "\n\nFix it: send the blocks of changes, or the whole module.")) (match trial with Empty _ -> { told with emptiness = Asked_once } | _ -> told)
                    | _, (Some _ | None), _ -> Lwt.map Result.ok (reviewed widget ~trial ~source ~history:kept)))))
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
    { emptiness = Unasked; shown = chosen; looked = 0; draft = (match basis with New_widget -> None | Changing { source; _ } -> Some source) }

let checked_line = function
  | Clean -> "Checked: no must-fix findings"
  | Unchecked why -> "Not checked: " ^ why
  | Left findings -> (
      let must = List.filter (fun (finding : Design.Critique.finding) -> finding.severity = Must_fix) findings in
      let named findings = String.concat "; " (List.map (fun (finding : Design.Critique.finding) -> Design.Critique.check_name finding.check ^ ": " ^ finding.summary) findings) in
      match must with
      | [] -> Printf.sprintf "Checked: no must-fix findings; %d to fix: %s" (List.length findings) (named findings)
      | must -> Printf.sprintf "Checked: %d must-fix %s left: %s" (List.length must) (match must with [ _ ] -> "finding" | _ -> "findings") (named must))

let ask log ~project ~skills ~bench ~reply wish =
  let info info = reply (Protocol.Info { info }) in
  match Model.read ~project with
  | Error (`Model setup) -> reply (Protocol.Problem { problem = Model_not_configured { setup } })
  | Ok model ->
      let attempts = ref 1 in
      Lwt.bind (info (Widget_requested { model = Model.name model })) (fun () ->
          Lwt.bind
            (made log ~skills ~folder:(Filename.concat project "widgets") ~basis:New_widget ~bench ~tuning:Tuning.stock
               ~on:(function
                 | Broke { attempt; widget; _ } -> info (Widget_retrying { widget; attempt = attempt + 1 })
                 | Asked { attempt } ->
                     attempts := attempt;
                     Lwt.return_unit
                 | Answered _ | Wrote _ | Tried _ | Reviewed _ | Criticising _ | Criticised _ | Fixing _ | Kept _ -> Lwt.return_unit)
               model wish)
            (function
              | Ok (Made { widget; _ }) -> info (Widget_ready { widget; attempt = !attempts })
              | Ok (Needs _) -> reply (Protocol.Problem { problem = Model_sent_no_module { attempts = 1 } })
              | Error problem -> reply (Protocol.Problem { problem })))

let wish text =
  List.find_map
    (fun prefix -> if String.starts_with ~prefix text then Some (String.trim (String.sub text (String.length prefix) (String.length text - String.length prefix))) else None)
    [ "widget:"; "Widget:"; "widget "; "Widget " ]

