open Lwt.Syntax

type kept = { widget : Protocol.widget_id; source : string; previous : string option }

type check = New_frame | Unchanged | Responded | Awaits_person

type attempt = { source : string; previous : string option; check : check }

type t = {
  host : Widgets.Host.t;
  layer : Widgets.Layer.t;
  studio : Studio.t;
  lock : Lwt_mutex.t;
  attempts : (Widgets.Layer.Name.t, attempt) Hashtbl.t;
  revisions : int;
  captures : (Widgets.Layer.Name.t * Design.Shot.Viewport.t, int) Hashtbl.t;
  question : Protocol.question_id;
  shown : Protocol.chat_widget_preview -> unit;
  mutable revision : Protocol.widget_revision option;
  accepted : Protocol.widget_revision Lwt.t;
  accept : Protocol.widget_revision Lwt.u;
}

type preview = No_preview | Running_preview

type ending = Keep | Roll_back
type outcome = Kept of kept | Not_kept of Protocol.widget_id

let started host layer studio (effort : Tuning.Effort.t) ~question ~shown =
  let accepted, accept = Lwt.wait () in
  { host; layer; studio; lock = Lwt_mutex.create (); attempts = Hashtbl.create 2; revisions = effort.fixes; captures = Hashtbl.create 4; question; shown; revision = None; accepted; accept }

let accepted t = Lwt.protected t.accepted

let keep t revision =
  match (t.revision, Lwt.state t.accepted) with
  | Some shown, Sleep when shown = revision ->
      Lwt.wakeup t.accept revision;
      Lwt.return_ok ()
  | _, Return kept when kept = revision -> Lwt.return_ok ()
  | _ -> Lwt.return_error (Protocol.Tool_failed { integration = "widget"; tool = "preview"; report = "This preview has changed or the turn has ended." })


let changed t widget ~before ~after = Widgets.Layer.changed t.layer widget ~before ~after

let framed t widget source =
  Widgets.Host.framed t.host (Widgets.Layer.Name.widget widget) ~path:(Widgets.Layer.file t.layer widget) ~source

let frame (frame : Widgets.Host.frame) : Session_tools.Widget.frame =
  {
    tree = Derived.Foreign.taken frame.tree;
    parts = List.map (fun part -> Derived.Foreign.Foreign (Protocol.widget_part_to_json part)) frame.parts;
  }

let called t ~name request =
  let open Session_tools.Widget in
  let failure = ref None in
  let refused report = Lwt.return_error (Device.refused ~name report) in
  let answered (json : Yojson.Basic.t) = Lwt.return_ok (Value.V_json (json :> Yojson.Safe.t)) in
  let with_name name use =
    Option.fold ~none:(refused "Use an Elm module name for the widget.") ~some:use (Widgets.Layer.Name.parsed name)
  in
  let built widget source =
    let built result = answered (build_result_to_json result) in
    let failed problem =
      failure := Some (match problem with Protocol.Compile_failed { report } -> report | other -> Widgets.Host.failure_code other);
      match problem with
      | Protocol.Compile_failed { report } -> built (Compile_failed { report })
      | Name_taken -> refused "An app already provides this widget. Edit the app with apps.write, or choose a different widget name."
      | other -> built (Stopped { failure = Derived.Foreign.Foreign (Protocol.widget_failure_to_json other) })
    in
    let before = List.assoc_opt widget (Widgets.Layer.held t.layer) in
    let prior = Hashtbl.find_opt t.attempts widget in
    let previous = Option.fold ~none:before ~some:(fun (attempt : attempt) -> attempt.previous) prior in
    let outcome =
      match Elm_source.Header.read source with
      | Ok header when String.equal (Elm_source.Module_name.to_string header.name) (Widgets.Layer.Name.to_string widget) -> Ok ()
      | Ok _ | Error _ -> Error (Protocol.Compile_failed { report = "The source must declare a module with the widget's name and export main." })
    in
    match outcome with
    | Error failure -> failed failure
    | Ok () ->
        let last = t.revision in
        t.revision <- None;
        let* saved = changed t widget ~before ~after:(Some source) in
        (match saved with
        | Error (`Layer report) ->
            t.revision <- last;
            refused report
        | Ok () ->
            Hashtbl.replace t.attempts widget { source; previous; check = Unchanged };
            let* running = framed t widget source in
            match running with
            | Ok running ->
                Hashtbl.replace t.attempts widget { source; previous; check = New_frame };
                let revision : Protocol.widget_revision = { widget = Widgets.Layer.Name.widget widget; version = running.version } in
                t.revision <- Some revision;
                let title = Option.value ~default:(Widgets.Layer.Name.to_string widget) (Widgets.Layer.display_title source) in
                t.shown { question = t.question; revision; title };
                built (Running (frame running))
            | Error failure ->
                let* restored = changed t widget ~before:(Some source) ~after:before in
                (match restored with
                | Error (`Layer report) -> refused report
                | Ok () ->
                    t.revision <- last;
                    (match prior with Some attempt -> Hashtbl.replace t.attempts widget attempt | None -> Hashtbl.remove t.attempts widget);
                    failed failure))
  in
  let running widget use =
    Option.fold ~none:(refused "Build the widget in this turn first.")
      ~some:(fun (attempt : attempt) ->
        let* watched = framed t widget attempt.source in
        match watched with
        | Error failure -> refused (Widgets.Host.failure_code failure)
        | Ok running -> use attempt running)
      (Hashtbl.find_opt t.attempts widget)
  in
  Lwt_mutex.with_lock t.lock (fun () ->
      let+ outcome =
        match Lwt.state t.accepted with
        | Return _ -> refused "The person kept the preview. The turn is ending."
        | Fail _ | Sleep ->
        match request with
        | Build { name; source } -> with_name name (fun widget -> built widget source)
        | Library { page } ->
            let pages = List.map (fun (chapter : Widgets.Llms.chapter) -> { name = chapter.name; about = chapter.about }) Widgets.Llms.chapters in
            Option.fold
              ~none:(answered (library_result_to_json (Pages { pages })))
              ~some:(fun page ->
                Option.fold
                  ~none:(refused ("No page has this name. The pages are " ^ String.concat ", " (List.map (fun (page : page) -> page.name) pages) ^ "."))
                  ~some:(fun (chapter : Widgets.Llms.chapter) -> answered (library_result_to_json (Page { name = chapter.name; text = chapter.about ^ "\n\n" ^ chapter.text })))
                  (List.find_opt (fun (chapter : Widgets.Llms.chapter) -> String.equal (String.lowercase_ascii chapter.name) (String.lowercase_ascii page)) Widgets.Llms.chapters))
              page
        | Look { name; width = Number width } ->
            with_name name (fun widget ->
                match (Design.Target.widget name, Design.Shot.Viewport.make ~width ~height:900) with
                | Some target, Some viewport ->
                    let key = (widget, viewport) in
                    let captured = Option.value ~default:0 (Hashtbl.find_opt t.captures key) in
                    if captured > t.revisions then refused "The visual review at this width is complete. Use the earlier screenshots and findings."
                    else
                      running widget (fun _ _ ->
                          Hashtbl.replace t.captures key (captured + 1);
                          let* shot = Studio.shoot t.studio Person target ~label:name Measured [ viewport ] in
                          match shot with
                          | Ok (_, [ shot ]) ->
                              let findings =
                                Design.Critique.widget_findings (Option.value ~default:[] shot.findings)
                                |> List.filter_map (fun (finding : Design.Critique.finding) ->
                                       match finding.severity with Must_fix | Should_fix -> Some (Design.Critique.plain finding) | Consider | Verify -> None)
                              in
                              answered (look_result_to_json { shot = Design.Shot.Id.to_string shot.id; findings })
                          | Ok _ -> refused "The widget did not produce a screenshot."
                          | Error (`Browser (Refused report | Exited report | Timed_out report)) -> refused report
                          | Error (`Browser No_browser) -> refused "Chrome is unavailable for widget screenshots.")
                | _ -> refused "Choose a viewport width from 200 to 4096.")
        | Act { name; event = { path; text } } ->
            with_name name (fun widget -> running widget (fun attempt before ->
                let tested result =
                  (match result with Failed { report } -> failure := Some report | Changed _ | Unchanged _ | Needs_person _ -> ());
                  answered (act_result_to_json result)
                in
                let unverified () = Hashtbl.replace t.attempts widget { attempt with check = Unchanged } in
                let path : Yojson.Basic.t = Jsonkit.Primitives.list_to_json Derived.Foreign.to_json path in
                let* acted =
                  Widgets.Host.acted t.host ~widget:(Widgets.Layer.Name.widget widget) ~version:before.version ~path:(path :> Yojson.Safe.t) ~text ~question:t.question
                in
                match acted with
                | Error problem ->
                    unverified ();
                    tested (Failed { report = Protocol.problem_name problem })
                | Ok probe ->
                    let* after = framed t widget attempt.source in
                    (match (probe, after) with
                    | Nothing_there, _ ->
                        tested
                          (Failed
                             {
                               report =
                                 "No control is at this path. Start at the root of the frame's tree and end at the field that takes the event, for example \
                                  [2, 0, 1, \"onPress\"].";
                             })
                    | Needs_person, Ok after ->
                        Hashtbl.replace t.attempts widget { attempt with check = Awaits_person };
                        tested (Needs_person (frame after))
                    | Delivered, Ok after when after.tree <> before.tree ->
                        Hashtbl.replace t.attempts widget { attempt with check = Responded };
                        tested (Changed (frame after))
                    | Delivered, Ok after ->
                        (match attempt.check with New_frame | Unchanged -> unverified () | Responded | Awaits_person -> ());
                        tested (Unchanged (frame after))
                    | (Delivered | Needs_person), Error failure ->
                        unverified ();
                        tested (Failed { report = Widgets.Host.failure_code failure }))))
      in
      let preview =
        Hashtbl.to_seq_values t.attempts
        |> Seq.find_map (fun (attempt : attempt) ->
               match attempt.check with New_frame | Responded | Awaits_person -> Some Running_preview | Unchanged -> None)
        |> Option.value ~default:No_preview
      in
      (preview, outcome, !failure))

let finished t ending =
  Lwt_mutex.with_lock t.lock (fun () ->
      let attempts = List.of_seq (Hashtbl.to_seq t.attempts) in
      Hashtbl.clear t.attempts;
      t.revision <- None;
      Lwt_list.filter_map_s
        (fun (widget, (attempt : attempt)) ->
          let restore outcome =
            Lwt.map (fun _ -> outcome) (changed t widget ~before:(Some attempt.source) ~after:attempt.previous)
          in
          let widget_id = Widgets.Layer.Name.widget widget in
          let chosen =
            match (Lwt.state t.accepted, ending, attempt.check) with
            | Return revision, _, _ when revision.widget = widget_id -> `Keep
            | Return _, _, _ | _, Roll_back, _ -> `Restore
            | _, Keep, Unchanged -> `Unverified
            | _, Keep, (New_frame | Responded | Awaits_person) -> `Keep
          in
          match chosen with
          | `Restore -> restore None
          | `Unverified -> restore (Some (Not_kept widget_id))
          | `Keep ->
              let* running = framed t widget attempt.source in
              (match running with
              | Error _ -> restore (Some (Not_kept widget_id))
              | Ok _ when attempt.previous = Some attempt.source -> Lwt.return_none
              | Ok _ -> Lwt.return_some (Kept { widget = widget_id; source = attempt.source; previous = attempt.previous })))
        attempts)

let image studio (entry : Integration.Surface.entry) value =
  if String.equal entry.call (Integration.Surface.call_name ~module_name:"Widget" "look") then
    match value with
    | Value.V_json json ->
        Option.bind (Result.to_option (Derived.read Session_tools.Widget.look_result_of_json json)) (fun shot ->
            Option.map (fun png -> ("image/png", Base64.encode_string png)) (Studio.png studio shot.shot))
    | _ -> None
  else None
