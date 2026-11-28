open Lwt.Syntax

type caller = Person | Agent of { agent : Protocol.agent_id; tree : string; staged : (string * string option) list }
type t = { log : Log.t; session : Protocol.session_id; project : string; search : Design.Search.t; shell : string Lwt.t }

let create log ~session ~project ~data ~shell = { log; session; project; search = Design.Search.open_ ~data; shell }
let png t name =
  Option.bind (Design.Shot.Id.of_string name) (fun id ->
      match In_channel.with_open_bin (Design.Shot.path ~project:t.project id) In_channel.input_all with
      | exception Sys_error _ -> None
      | bytes -> Some bytes)

let serve t caller ~tool arguments =
  let failed code fields = `Assoc (("code", `String code) :: fields) in
  let text key = Yojson.Safe.Util.(to_string_option (member key arguments)) in
  let number key = match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None in
  let read path =
    let root, staged = match caller with Person -> (t.project, []) | Agent { tree; staged; _ } -> (tree, staged) in
    Lwt.return
      (Option.fold
         ~none:
           (match (Unix.realpath root, Unix.realpath (Filename.concat root path)) with
           | exception Unix.Unix_error _ -> None
           | inside, real when String.starts_with ~prefix:(inside ^ "/") real -> (
               match In_channel.with_open_bin real In_channel.input_all with exception Sys_error _ -> None | text -> Some text)
           | _, _ -> None)
         ~some:Fun.id (List.assoc_opt path staged))
  in
  match tool with
  | "search" -> (
      match text "domain" with
      | None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "domain") ])
      | Some written -> (
          match Design.Search.Domain.of_string ~stack:(text "stack") written with
          | None ->
              Lwt.return_error
                (failed "unknown_domain"
                   [
                     ("domain", `String written);
                     ("domains", `List (List.map (fun name -> `String name) Design.Search.Domain.names));
                     ("stacks", `List (List.map (fun name -> `String name) Design.Search.Domain.stacks));
                   ])
          | Some domain -> (
              match (Design.Search.table t.search domain, text "query", number "row") with
              | Error (`Search error), _, _ ->
                  Lwt.return_error
                    (failed "data_unreadable"
                       [
                         ( "report",
                           `String
                             (match error with
                             | Unreadable report -> report
                             | Malformed { file; record } -> Printf.sprintf "%s: record %d has an unclosed quote" file record) );
                       ])
              | Ok _, None, None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "query") ])
              | Ok table, query, row ->
                  let hits =
                    Option.fold
                      ~none:(Design.Search.rank table ~query:(Option.value ~default:"" query) ~limit:(max 1 (min 50 (Option.value ~default:5 (number "limit")))))
                      ~some:(fun row -> Option.to_list (Design.Search.row table row))
                      row
                  in
                  Lwt.return_ok
                    (`Assoc
                      [
                        ("domain", `String (Design.Search.Domain.to_string domain));
                        ("query", Option.fold ~none:`Null ~some:(fun query -> `String query) query);
                        ("rows", `Int (Design.Search.Table.rows table));
                        ( "results",
                          `List
                            (List.map
                               (fun (hit : Design.Search.hit) ->
                                 `Assoc
                                   [
                                     ("row", `Int hit.row);
                                     ("score", `Float (Float.round (hit.score *. 1000.) /. 1000.));
                                     ("fields", `Assoc (List.map (fun (name, value) -> (name, `String value)) hit.fields));
                                   ])
                               hits) );
                      ]))))
  | ("screenshot" | "critique") as asked -> (
      let look = match asked with "critique" -> Design.Browser.Measured | _ -> Design.Browser.Picture in
      let target =
        match (text "url", text "file", text "widget") with
        | Some url, _, _ -> Option.to_result ~none:(failed "not_loopback" [ ("url", `String url) ]) (Design.Target.page url)
        | None, Some path, _ -> Option.to_result ~none:(failed "outside_tree" [ ("file", `String path) ]) (Design.Target.file path)
        | None, None, Some name -> Option.to_result ~none:(failed "not_a_widget" [ ("widget", `String name) ]) (Design.Target.widget name)
        | None, None, None -> Error (failed "missing_argument" [ ("argument", `String "url, file or widget") ])
      in
      let written =
        match look with
        | Measured -> [ Option.value ~default:"1440x900" (text "viewport") ]
        | Picture -> List.map String.trim (String.split_on_char ',' (Option.value ~default:"1440x900" (text "viewports")))
      in
      let viewports = List.filter_map Design.Shot.Viewport.of_string written in
      match (target, List.length viewports = List.length written && List.length viewports <= 4) with
      | Error refused, _ -> Lwt.return_error refused
      | Ok _, false ->
          Lwt.return_error (failed "bad_viewport" [ ("viewports", `List (List.map (fun viewport -> `String viewport) written)); ("expected", `String "up to four WIDTHxHEIGHT, 200 to 4096 each") ])
      | Ok target, true -> (
          let label = Option.value ~default:"" (text "label") in
          let* source =
            match target with
            | Page url -> Lwt.return (Design.Browser.Address url)
            | File path -> Lwt.return (Design.Browser.Served { path; read })
            | Widget name -> Lwt.map (fun shell -> Design.Browser.Address (shell ^ "&arrangement=mobile#/screen/" ^ name)) t.shell
          in
          let* design = read "DESIGN.md" in
          let scale = Option.fold ~none:Design.Scale.carbon ~some:Design.Scale.of_design_md design in
          let* captured = Design.Browser.capture source viewports look in
          match captured with
          | Error (`Browser error) ->
              Lwt.return_error
                (match error with
                | No_browser -> failed "no_browser" [ ("hint", `String "Install Google Chrome or Chromium, or set TEAIDE_CHROME to its executable.") ]
                | Exited asked -> failed "browser_exited" [ ("while", `String asked) ]
                | Timed_out waiting -> failed "timed_out" [ ("waiting_for", `String waiting) ]
                | Refused report -> failed "browser_refused" [ ("report", `String report) ])
          | Ok captures ->
              let folder = List.fold_left Filename.concat t.project [ ".teaide"; "design"; "shots" ] in
              ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; folder ]));
              let protocol_target : Protocol.design_target =
                match target with Page url -> Shot_of_page { url } | File path -> Shot_of_file { path } | Widget widget -> Shot_of_widget { widget }
              in
              let taken =
                List.map
                  (fun (capture : Design.Browser.capture) ->
                    let id = Design.Shot.id ~seq:(Log.last t.log + 1) capture.viewport in
                    Out_channel.with_open_bin (Design.Shot.path ~project:t.project id) (fun channel -> output_string channel capture.png);
                    ignore
                      (Log.append t.log ~session:t.session
                         (Design_shot
                            {
                              shot = Shot_id (Design.Shot.Id.to_string id);
                              agent = (match caller with Person -> None | Agent { agent; _ } -> Some agent);
                              target = protocol_target;
                              width = capture.viewport.width;
                              height = capture.viewport.height;
                              label;
                            }));
                    let findings =
                      Option.map (fun measured -> Design.Critique.judge scale (Design.Critique.measured measured)) capture.measured
                    in
                    Option.iter
                      (fun findings ->
                        ignore
                          (Log.append t.log ~session:t.session
                             (Design_critiqued
                                {
                                  shot = Shot_id (Design.Shot.Id.to_string id);
                                  scale = (match scale.source with Carbon -> "Carbon" | Design_md -> "DESIGN.md");
                                  findings =
                                    List.map
                                      (fun (finding : Design.Critique.finding) : Protocol.design_finding ->
                                        {
                                          check =
                                            (match finding.check with
                                            | Contrast -> Design_contrast
                                            | Hierarchy -> Design_hierarchy
                                            | Spacing -> Design_spacing
                                            | Type_scale -> Design_type_scale
                                            | Overflow -> Design_overflow
                                            | States -> Design_states
                                            | Density -> Design_density
                                            | Inset -> Design_inset
                                            | Alignment -> Design_alignment
                                            | Word_breaks -> Design_word_breaks
                                            | Clipped_text -> Design_clipped_text
                                            | Gaps -> Design_gaps
                                            | Field_icons -> Design_field_icons);
                                          severity =
                                            (match finding.severity with
                                            | Must_fix -> Must_fix
                                            | Should_fix -> Should_fix
                                            | Consider -> Consider_fixing
                                            | Verify -> Verify_yourself);
                                          summary = finding.summary;
                                          places = finding.places;
                                        })
                                      findings;
                                })))
                      findings;
                    (id, capture, findings))
                  captures
              in
              let described (id, (capture : Design.Browser.capture), findings) =
                [
                  ("shot", `String (Design.Shot.Id.to_string id));
                  ("width", `Int capture.viewport.width);
                  ("height", `Int capture.viewport.height);
                  ("label", `String label);
                  ("see", `String (Design.Shot.marker id));
                  ("blocked", `List (List.map (fun url -> `String url) capture.blocked));
                ]
                @ Option.fold ~none:[]
                    ~some:(fun findings ->
                      [
                        ("scale", `String (match scale.source with Carbon -> "Carbon" | Design_md -> "DESIGN.md"));
                        ( "findings",
                          `List
                            (List.map
                               (fun (finding : Design.Critique.finding) ->
                                 `Assoc
                                   [
                                     ("check", `String (Design.Critique.check_name finding.check));
                                     ("severity", `String (Design.Critique.severity_name finding.severity));
                                     ("summary", `String finding.summary);
                                     ("places", `List (List.map (fun place -> `String place) finding.places));
                                   ])
                               findings) );
                        ( "passed",
                          `List
                            (List.filter_map
                               (fun check ->
                                 match
                                   List.exists
                                     (fun (finding : Design.Critique.finding) -> finding.check = check && finding.severity <> Verify)
                                     findings
                                 with
                                 | true -> None
                                 | false -> Some (`String (Design.Critique.check_name check)))
                               Design.Critique.checks) );
                      ])
                    findings
              in
              Lwt.return_ok
                (match (look, taken) with
                | Measured, [ one ] -> `Assoc (("target", `String (Design.Target.describe target)) :: described one)
                | _, taken ->
                    `Assoc
                      [
                        ("target", `String (Design.Target.describe target));
                        ("shots", `List (List.map (fun shot -> `Assoc (described shot)) taken));
                        ("see", `String (String.concat "\n" (List.map (fun (id, _, _) -> Design.Shot.marker id) taken)));
                      ])))
  | other -> Lwt.return_error (failed "unknown_tool" [ ("tool", `String other) ])

let host t hub =
  let schema properties required =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc (List.map (fun (key, kind, about) -> (key, `Assoc [ ("type", `String kind); ("description", `String about) ])) properties));
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let target =
    [
      ("url", "string", "A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/.");
      ("file", "string", "A file of your tree drawn as a page, such as design/status.html; its other files load beside it.");
      ("widget", "string", "A widget TeaIDE runs, by its module name, such as Deploys.");
      ("label", "string", "What this shot is, such as before or after.");
    ]
  in
  let tool name about properties required : Integration.Hub.served =
    { tool = { name; about; access = Integration.Client.Reads; schema = schema properties required }; serve = serve t Person ~tool:name }
  in
  Integration.Hub.host hub ~name:"design" ~title:"Design" ~category:"TeaIDE" ~changed:(fun () -> fst (Lwt.wait ()))
    [
      tool "search"
        "Searches the design data of the ui-ux-pro-max skill (styles, palettes, font pairings, UX guidelines, charts, product types, stack guidelines), best match first."
        [
          ("domain", "string", "style, palette, typography, ux, chart, product or stack.");
          ("query", "string", "Two to five words of one intent, such as dense developer tool dark.");
          ("stack", "string", "With domain stack: react, nextjs, vue, svelte, html-tailwind, shadcn, flutter, swiftui and others.");
          ("limit", "integer", "How many results, 5 when left out, at most 50.");
          ("row", "integer", "One row by its number instead of a query.");
        ]
        [ "domain" ];
      tool "screenshot" "Draws a page, a file or a widget in a headless browser at up to four viewports and keeps each as a shot the review shows; answers each shot's id and the marker that shows it to a model."
        (target @ [ ("viewports", "string", "Comma-separated WIDTHxHEIGHT, such as 1440x900,390x844; 1440x900 when left out.") ])
        [];
      tool "critique"
        "Draws a page, a file or a widget at one viewport and checks it: contrast, hierarchy, spacing and type against the scale (Carbon's, or DESIGN.md's tokens block), overflow and truncation, the states it shows, density and target sizes. Answers the findings and the shot."
        (target @ [ ("viewport", "string", "WIDTHxHEIGHT, 1440x900 when left out.") ])
        [];
    ]
