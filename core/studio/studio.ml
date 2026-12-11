open Lwt.Syntax

type caller =
  | Person
  | Agent of { agent : Protocol.agent_id; tree : string; staged : (string * string option) list; meter : Model.t -> Servers.Meter.t }
type t = { log : Log.t; session : Protocol.session_id; project : string; core : Servers.Core.t; search : Design.Search.t; shell : string Lwt.t }
type shot = { id : Design.Shot.Id.t; viewport : Design.Shot.Viewport.t; findings : Design.Critique.finding list option; blocked : string list }

let create log ~session ~project ~core ~data ~shell = { log; session; project; core; search = Design.Search.open_ ~data; shell }
let png t name =
  Option.bind (Design.Shot.Id.of_string name) (fun id ->
      match In_channel.with_open_bin (Design.Shot.path ~project:t.project id) In_channel.input_all with
      | exception Sys_error _ -> None
      | bytes -> Some bytes)

let opened t caller (target : Design.Target.t) =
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
  let+ source =
    match target with
    | Page url -> Lwt.return (Design.Browser.Address url)
    | File path -> Lwt.return (Design.Browser.Served { path; read })
    | Widget name -> Lwt.map (fun shell -> Design.Browser.Address (shell ^ "&arrangement=mobile&alone=" ^ name ^ "#/screen/" ^ name)) t.shell
  and+ design = read "DESIGN.md" in
  (source, Option.fold ~none:Design.Scale.carbon ~some:Design.Scale.of_design_md design)

let styles_path t id = Filename.remove_extension (Design.Shot.path ~project:t.project id) ^ ".styles.json"

let kept t caller ~(target : Protocol.design_target) ~label (viewport : Design.Shot.Viewport.t) ~png ~styles =
  let open Lwt_result.Syntax in
  let id = Design.Shot.id ~seq:(Log.last t.log + 1) viewport in
  let stored path content =
    Result.fold ~error:Lwt.return_error
      ~ok:(fun (os, file) -> Lwt.map (Result.map_error (fun (`Tools (Tools.Not_found report | Denied report | Conflict report | Unavailable report)) -> `Store report)) (Tools.write (Os.workspace os) file content))
      (Result.bind
         (Result.map_error (fun (`Root report) -> `Store report) (Servers.Root.granted ~project:t.project (Inside Design.Shot.folder)))
         (fun (os, folder) ->
           Result.map
             (fun file -> (os, file))
             (Result.map_error (fun (`Tools _) -> `Store ("not a shot file: " ^ path)) (Tools.Path.of_rooted ((folder :> string) ^ "/" ^ Filename.basename path)))))
  in
  let* () = stored (Design.Shot.path ~project:t.project id) png in
  let+ () = Option.fold ~none:(Lwt.return_ok ()) ~some:(fun styles -> stored (styles_path t id) (Yojson.Safe.to_string styles)) styles in
  ignore
    (Log.append t.log ~session:t.session
       (Design_shot
          {
            shot = Shot_id (Design.Shot.Id.to_string id);
            agent = (match caller with Person -> None | Agent { agent; _ } -> Some agent);
            target;
            width = viewport.width;
            height = viewport.height;
            label;
          }));
  id

let aimed : Design.Target.t -> Protocol.design_target = function
  | Page url -> Shot_of_page { url }
  | File path -> Shot_of_file { path }
  | Widget widget -> Shot_of_widget { widget }

let shoot t caller target ~label look viewports =
  let open Lwt_result.Syntax in
  let* source, scale = Lwt.map Result.ok (opened t caller target) in
  let* captures = Design.Browser.capture source viewports look in
  let+ shots =
    Lwt.map
      (List.fold_left (fun shots shot -> Result.bind shots (fun shots -> Result.map (fun shot -> shots @ [ shot ]) shot)) (Ok []))
      (Lwt_list.map_s
        (fun (capture : Design.Browser.capture) ->
          Lwt.map (Result.map_error (fun (`Store report) -> `Browser (Design.Browser.Refused ("the shot was not kept: " ^ report)))) @@
          Lwt_result.map (fun id ->
          let findings = Option.map (fun measured -> Design.Critique.judge scale (Design.Critique.measured measured)) capture.measured in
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
                                  | Field_icons -> Design_field_icons
                                  | Accessibility -> Design_accessibility
                                  | Hand_made -> Design_hand_made
                                  | Repeated -> Design_repeated
                                  | Behaviour -> Design_behaviour
                                  | Carbon -> Design_carbon);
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
          { id; viewport = capture.viewport; findings; blocked = capture.blocked })
          (kept t caller ~target:(aimed target) ~label capture.viewport ~png:capture.png ~styles:(Some capture.styles)))
        captures)
  in
  (scale, shots)

type criticism = { standing : Design.Critique.finding list; seen : Design.Critique.finding list }

let criticise t caller model ~subject target viewport ~shots findings =
  let open Lwt_result.Syntax in
  let items = Design.Critic.checklist findings in
  let* text =
    Servers.Turn.asked model ~cue:(Critiquing { subject }) ~system:Design.Critic.system
      [ Servers.Turn.person (Design.Critic.asked ~subject items ^ "\n\n" ^ String.concat "\n" (List.map Design.Shot.marker shots)) ]
  in
  let* answer = Lwt.return (Design.Critic.read text) in
  let* probed =
    match answer.claims with
    | [] -> Lwt.return_ok []
    | claims -> (
        let points = `List (List.map (fun (claim : Design.Critic.claim) -> `Assoc [ ("x", `Float claim.x); ("y", `Float claim.y) ]) claims) in
        let* source, _ = Lwt.map Result.ok (opened t caller target) in
        let+ found = Lwt.map Result.ok (Design.Browser.visit source [ (viewport, 1) ] (fun _ tab -> Design.Browser.evaluate tab ("(" ^ Design.Scripts.probe ^ ")(" ^ Yojson.Safe.to_string points ^ ")"))) in
        let at json =
          let open Yojson.Safe.Util in
          Option.map
            (fun where -> { Design.Critic.where; chain = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "chain" json))) })
            (to_string_option (member "where" json))
        in
        match (found, shots) with
        | Ok [ `List items ], _ -> List.mapi (fun index claim -> (claim, Option.bind (List.nth_opt items index) at)) claims
        | (Ok _ | Error _), first :: _ -> (
            match Yojson.Safe.from_file (styles_path t first) with
            | exception (Sys_error _ | Yojson.Json_error _) -> List.map (fun claim -> (claim, None)) claims
            | json ->
                let snapshot = Design.Styles.of_json json in
                List.map (fun (claim : Design.Critic.claim) -> (claim, Design.Styles.at snapshot ~x:claim.x ~y:claim.y)) claims)
        | (Ok _ | Error _), [] -> List.map (fun claim -> (claim, None)) claims)
  in
  Lwt.return_ok { standing = Design.Critic.confirmed items answer; seen = Design.Critic.verified ~measured:findings probed }

let preferred model ~subject ~first ~second =
  let asked order shown later =
    Lwt.map
      (function
        | Ok text -> Design.Critic.preference text
        | Error (`Model _ | `Killed _) -> Design.Rounds.Neither)
      (Servers.Turn.asked model ~cue:(Critiquing { subject = subject ^ " " ^ order }) ~system:Design.Critic.comparing
         [
           Servers.Turn.person
             (Design.Critic.compared ~subject ^ "\n\nThe first version:\n" ^ String.concat "\n" (List.map Design.Shot.marker shown) ^ "\n\nThe second version:\n"
             ^ String.concat "\n" (List.map Design.Shot.marker later));
         ])
  in
  let* shown = asked "(A, B)" first second in
  let+ swapped = asked "(B, A)" second first in
  Design.Rounds.agreed ~shown ~swapped

let serve t caller ~tool arguments =
  let failed code fields = `Assoc (("code", `String code) :: fields) in
  let text key = Yojson.Safe.Util.(to_string_option (member key arguments)) in
  let number key = match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None in
  let targeted () =
    match (text "url", text "file", text "widget") with
    | Some url, _, _ -> Option.to_result ~none:(failed "not_loopback" [ ("url", `String url) ]) (Design.Target.page url)
    | None, Some path, _ -> Option.to_result ~none:(failed "outside_tree" [ ("file", `String path) ]) (Design.Target.file path)
    | None, None, Some name -> Option.to_result ~none:(failed "not_a_widget" [ ("widget", `String name) ]) (Design.Target.widget name)
    | None, None, None -> Error (failed "missing_argument" [ ("argument", `String "url, file or widget") ])
  in
  let refused : Design.Browser.error -> Yojson.Safe.t = function
    | No_browser -> failed "no_browser" [ ("hint", `String "Install Google Chrome or Chromium, or set TEAIDE_CHROME to its executable.") ]
    | Exited asked -> failed "browser_exited" [ ("while", `String asked) ]
    | Timed_out waiting -> failed "timed_out" [ ("waiting_for", `String waiting) ]
    | Refused report -> failed "browser_refused" [ ("report", `String report) ]
  in
  let found (finding : Design.Critique.finding) =
    [
      ("check", `String (Design.Critique.check_name finding.check));
      ("severity", `String (Design.Critique.severity_name finding.severity));
      ("summary", `String finding.summary);
      ("places", `List (List.map (fun place -> `String place) finding.places));
    ]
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
      let target = targeted () in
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
          let* shot = shoot t caller target ~label look viewports in
          match shot with
          | Error (`Browser error) -> Lwt.return_error (refused error)
          | Ok (scale, taken) ->
              let described (shot : shot) =
                [
                  ("shot", `String (Design.Shot.Id.to_string shot.id));
                  ("width", `Int shot.viewport.width);
                  ("height", `Int shot.viewport.height);
                  ("label", `String label);
                  ("see", `String (Design.Shot.marker shot.id));
                  ("blocked", `List (List.map (fun url -> `String url) shot.blocked));
                ]
                @ Option.fold ~none:[]
                    ~some:(fun findings ->
                      [
                        ("scale", `String (match scale.Design.Scale.source with Carbon -> "Carbon" | Design_md -> "DESIGN.md"));
                        ( "findings",
                          `List
                            (List.map (fun finding -> `Assoc (found finding)) findings) );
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
                    shot.findings
              in
              Lwt.return_ok
                (match (look, taken) with
                | Measured, [ one ] -> `Assoc (("target", `String (Design.Target.describe target)) :: described one)
                | _, taken ->
                    `Assoc
                      [
                        ("target", `String (Design.Target.describe target));
                        ("shots", `List (List.map (fun shot -> `Assoc (described shot)) taken));
                        ("see", `String (String.concat "\n" (List.map (fun (shot : shot) -> Design.Shot.marker shot.id) taken)));
                      ])))
  | "zoom" -> (
      let viewport = Design.Shot.Viewport.of_string (Option.value ~default:"1440x900" (text "viewport")) in
      let focus =
        match (text "element", Option.map (fun region -> List.map (fun part -> float_of_string_opt (String.trim part)) (String.split_on_char ',' region)) (text "region")) with
        | Some selector, _ -> Ok (`Assoc [ ("selector", `String selector) ])
        | None, Some [ Some x; Some y; Some width; Some height ] when width > 0. && height > 0. ->
            Ok (`Assoc [ ("region", `Assoc [ ("x", `Float x); ("y", `Float y); ("width", `Float width); ("height", `Float height) ]) ])
        | None, Some _ -> Error (failed "bad_region" [ ("expected", `String "x,y,width,height in CSS pixels of the page") ])
        | None, None -> Error (failed "missing_argument" [ ("argument", `String "element or region") ])
      in
      match (targeted (), viewport, focus) with
      | Error refusal, _, _ | _, _, Error refusal -> Lwt.return_error refusal
      | Ok _, None, Ok _ -> Lwt.return_error (failed "bad_viewport" [ ("expected", `String "WIDTHxHEIGHT, 200 to 4096 each") ])
      | Ok target, Some viewport, Ok focus -> (
          let* source, scale = opened t caller target in
          let* zoomed =
            Design.Browser.visit source
              [ (viewport, 2) ]
              (fun _ tab ->
                let open Lwt_result.Syntax in
                let* measured = Design.Browser.evaluate tab Design.Scripts.audit in
                let numbered =
                  List.mapi
                    (fun at finding -> (at + 1, finding))
                    (List.filter
                       (fun (finding : Design.Critique.finding) -> finding.severity <> Verify)
                       (Design.Critique.judge scale (Design.Critique.measured measured)))
                in
                let asked =
                  `Assoc
                    [
                      ( "marks",
                        `List
                          (List.map
                             (fun (number, (finding : Design.Critique.finding)) ->
                               `Assoc [ ("number", `Int number); ("selectors", `List (List.map (fun place -> `String place) finding.places)) ])
                             numbered) );
                      ("focus", focus);
                    ]
                in
                let* marked = Design.Browser.evaluate tab ("(" ^ Design.Scripts.marks ^ ")(" ^ Yojson.Safe.to_string asked ^ ")") in
                let open Yojson.Safe.Util in
                let number key json = Option.value ~default:0. (to_number_option (member key json)) in
                match member "area" marked with
                | `Null -> Lwt.return_ok (Error marked)
                | area ->
                    let clip : Design.Browser.clip =
                      let width = number "width" area and height = number "height" area in
                      { x = number "x" area; y = number "y" area; width; height; scale = Float.min 1. (500. /. Float.max 1. (Float.max width height)) }
                    in
                    let* png = Design.Browser.screenshot tab (Some clip) in
                    Lwt.return_ok (Ok (png, clip, numbered, member "marks" marked, Design.Browser.blocked tab)))
          in
          match zoomed with
          | Error (`Browser error) -> Lwt.return_error (refused error)
          | Ok [ Error _ ] | Ok [] | Ok (_ :: _ :: _) -> Lwt.return_error (failed "element_not_found" [ ("element", Option.fold ~none:`Null ~some:(fun element -> `String element) (text "element")) ])
          | Ok [ Ok (png, clip, numbered, marks, blocked) ] ->
              let label = Option.value ~default:"zoom" (text "label") in
              let* kept = kept t caller ~target:(aimed target) ~label viewport ~png ~styles:None in
              match kept with
              | Error (`Store report) -> Lwt.return_error (failed "shot_not_kept" [ ("report", `String report) ])
              | Ok id -> (
                  let boxes number =
                    Option.value ~default:`Null
                      (List.find_map
                         (fun mark -> if Yojson.Safe.Util.(member "number" mark) = `Int number then Some (Yojson.Safe.Util.member "boxes" mark) else None)
                         (Yojson.Safe.Util.to_list marks))
                  in
                  let pixels value = `Int (int_of_float (Float.round (value *. clip.scale *. 2.))) in
                  let shown =
                    List.filter_map
                      (fun (number, finding) ->
                        match boxes number with `List (_ :: _) as boxes -> Some (`Assoc ((("id", `Int number) :: found finding) @ [ ("boxes", boxes) ])) | _ -> None)
                      numbered
                  in
                  Lwt.return_ok
                    (`Assoc
                      [
                        ("target", `String (Design.Target.describe target));
                        ("shot", `String (Design.Shot.Id.to_string id));
                        ("see", `String (Design.Shot.marker id));
                        ("clip", `Assoc [ ("x", `Float clip.x); ("y", `Float clip.y); ("width", `Float clip.width); ("height", `Float clip.height) ]);
                        ("pixels", `Assoc [ ("width", pixels clip.width); ("height", pixels clip.height) ]);
                        ("device_pixels_per_css_pixel", `Float (clip.scale *. 2.));
                        ("findings", `List shown);
                        ("elsewhere", `Int (List.length numbered - List.length shown));
                        ("blocked", `List (List.map (fun url -> `String url) blocked));
                      ]))))
  | "diff" -> (
      let shot key = Option.bind (text key) Design.Shot.Id.of_string in
      match (shot "before", shot "after") with
      | None, _ | _, None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "before and after, two shot ids") ])
      | Some before, Some after -> (
          let bytes id = match In_channel.with_open_bin (Design.Shot.path ~project:t.project id) In_channel.input_all with exception Sys_error _ -> None | png -> Some png in
          let logged id =
            List.find_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Design_shot { shot; target; width; height; _ } when shot = Shot_id (Design.Shot.Id.to_string id) -> Some (target, width, height)
                | _ -> None)
              (Log.since t.log 0)
          in
          match (bytes before, bytes after, logged after) with
          | None, _, _ -> Lwt.return_error (failed "unknown_shot" [ ("shot", `String (Design.Shot.Id.to_string before)) ])
          | _, None, _ | _, _, None -> Lwt.return_error (failed "unknown_shot" [ ("shot", `String (Design.Shot.Id.to_string after)) ])
          | Some old, Some fresh, Some (aim, wide, high) -> (
              let page = "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><title>diff</title><body></body></html>" in
              let read path = Lwt.return (List.assoc_opt path [ ("diff.html", page); ("before.png", old); ("after.png", fresh) ]) in
              let* compared =
                Design.Browser.visit (Served { path = "diff.html"; read })
                  (Option.to_list (Design.Shot.Viewport.make ~width:800 ~height:600) |> List.map (fun viewport -> (viewport, 1)))
                  (fun _ tab -> Design.Browser.evaluate tab (Design.Scripts.pixelmatch ^ "\n" ^ Design.Scripts.diff))
              in
              match compared with
              | Error (`Browser error) -> Lwt.return_error (refused error)
              | Ok [] | Ok (_ :: _ :: _) -> Lwt.return_error (failed "browser_refused" [ ("report", `String "no comparison came back") ])
              | Ok [ result ] ->
                  let open Yojson.Safe.Util in
                  let viewport =
                    Design.Shot.Viewport.make ~width:wide ~height:high
                  in
                  let decoded key json = Result.to_option (Base64.decode (Option.value ~default:"" (to_string_option (member key json)))) in
                  let label = Option.value ~default:"diff" (text "label") in
                  let shown ~label json =
                    Option.fold ~none:Lwt.return_none
                      ~some:(fun (viewport, png) -> Lwt.map Result.to_option (kept t caller ~target:aim ~label viewport ~png ~styles:None))
                      (Option.bind viewport (fun viewport -> Option.map (fun png -> (viewport, png)) (decoded "png" json)))
                  in
                  let* marked = shown ~label result in
                  let* crops =
                    Lwt_list.filter_map_s
                      (fun crop -> Lwt.map (Option.map (fun id -> (id, crop))) (shown ~label:(label ^ ": before | after") crop))
                      (Option.value ~default:[] (to_option to_list (member "crops" result)))
                  in
                  let snapshot id = match Yojson.Safe.from_file (styles_path t id) with exception (Sys_error _ | Yojson.Json_error _) -> None | json -> Some (Design.Styles.of_json json) in
                  let changed = Option.value ~default:0 (to_int_option (member "changed" result)) and total = Option.value ~default:1 (to_int_option (member "total" result)) in
                  let region json = `Assoc (List.map (fun key -> (key, member key json)) [ "x"; "y"; "width"; "height" ]) in
                  Lwt.return_ok
                    (`Assoc
                      [
                        ("before", `String (Design.Shot.Id.to_string before));
                        ("after", `String (Design.Shot.Id.to_string after));
                        ("changed_pixels", `Int changed);
                        ("ratio", `Float (Float.round (float_of_int changed /. float_of_int (max 1 total) *. 100000.) /. 100000.));
                        ("resized", member "resized" result);
                        ("regions", `List (List.filteri (fun at _ -> at < 8) (List.map region (Option.value ~default:[] (to_option to_list (member "regions" result))))));
                        ("shot", Option.fold ~none:`Null ~some:(fun id -> `String (Design.Shot.Id.to_string id)) marked);
                        ("crops", `List (List.map (fun (id, crop) -> `Assoc [ ("shot", `String (Design.Shot.Id.to_string id)); ("region", region crop) ]) crops));
                        ("see", `String (String.concat "\n" (List.map Design.Shot.marker (Option.to_list marked @ List.map fst crops))));
                        ( "styles",
                          match (snapshot before, snapshot after) with
                          | Some was, Some now -> Design.Styles.diff_json (Design.Styles.diff ~before:was ~after:now)
                          | None, _ | _, None -> `Null );
                      ]))))
  | "review" -> (
      let events = Log.since t.log 0 in
      let shot key = Option.bind (text key) Design.Shot.Id.of_string in
      let shown id =
        List.find_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Design_shot { shot; target; width; height; _ } when shot = Shot_id (Design.Shot.Id.to_string id) -> Some (target, width, height)
            | _ -> None)
          events
      and critiqued id =
        List.find_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Design_critiqued { shot; findings; _ } when shot = Shot_id (Design.Shot.Id.to_string id) ->
                Some
                  (List.map
                     (fun (finding : Protocol.design_finding) : Design.Critique.finding ->
                       {
                         check =
                           (match finding.check with
                           | Design_contrast -> Contrast
                           | Design_hierarchy -> Hierarchy
                           | Design_spacing -> Spacing
                           | Design_type_scale -> Type_scale
                           | Design_overflow -> Overflow
                           | Design_states -> States
                           | Design_density -> Density
                           | Design_inset -> Inset
                           | Design_alignment -> Alignment
                           | Design_word_breaks -> Word_breaks
                           | Design_clipped_text -> Clipped_text
                           | Design_gaps -> Gaps
                           | Design_field_icons -> Field_icons
                           | Design_accessibility -> Accessibility
                           | Design_hand_made -> Hand_made
                           | Design_repeated -> Repeated
                           | Design_behaviour -> Behaviour
                           | Design_carbon -> Carbon);
                         severity =
                           (match finding.severity with
                           | Must_fix -> Must_fix
                           | Should_fix -> Should_fix
                           | Consider_fixing -> Consider
                           | Verify_yourself -> Verify);
                         summary = finding.summary;
                         places = finding.places;
                       })
                     findings)
            | _ -> None)
          events
      in
      let aimed_at : Protocol.design_target -> Design.Target.t option = function
        | Shot_of_page { url } -> Design.Target.page url
        | Shot_of_file { path } -> Design.Target.file path
        | Shot_of_widget { widget } -> Design.Target.widget widget
      in
      match (shot "shot", Model.read ~project:t.project) with
      | None, _ -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "shot, a shot design.critique took") ])
      | _, Error (`Model _) -> Lwt.return_error (failed "no_model" [ ("hint", `String "The project has no .teaide/model.json.") ])
      | Some id, Ok read -> (
          let model =
            match caller with
            | Agent { meter; _ } -> meter read
            | Person ->
                Servers.Meter.bounded t.core ~name:("review " ^ Design.Shot.Id.to_string id) ~project:t.project
                  ~journal:(Servers.Journal.opened ~project:t.project (Review (Shot_id (Design.Shot.Id.to_string id))))
                  ~tokens:(4 * Model.longest) read
          in
          match (shown id, critiqued id) with
          | None, _ | _, None -> Lwt.return_error (failed "not_critiqued" [ ("shot", `String (Design.Shot.Id.to_string id)) ])
          | Some (aim, width, height), Some findings -> (
              match (aimed_at aim, Design.Shot.Viewport.make ~width ~height) with
              | None, _ | _, None -> Lwt.return_error (failed "not_critiqued" [ ("shot", `String (Design.Shot.Id.to_string id)) ])
              | Some target, Some viewport -> (
                  let subject = Option.value ~default:(Design.Target.describe target) (text "subject") in
                  let* criticised = criticise t caller model ~subject target viewport ~shots:[ id ] findings in
                  let* compared =
                    Option.fold ~none:(Lwt.return `Null)
                      ~some:(fun against ->
                        Lwt.map
                          (fun preference ->
                            `String (match preference with Design.Rounds.First -> "shot" | Second -> "against" | Neither -> "neither"))
                          (preferred model ~subject ~first:[ id ] ~second:[ against ]))
                      (shot "against")
                  in
                  match criticised with
                  | Error (`Browser error) -> Lwt.return_error (refused error)
                  | Error (`Critic report) -> Lwt.return_error (failed "critic_unreadable" [ ("report", `String report) ])
                  | Error (`Model fault) -> Lwt.return_error (failed "model_failed" [ ("fault", Protocol.model_fault_to_json fault) ])
                  | Error (`Killed report) -> Lwt.return_error (failed "stopped" [ ("report", `String report) ])
                  | Ok criticism ->
                      Lwt.return_ok
                        (`Assoc
                          [
                            ("shot", `String (Design.Shot.Id.to_string id));
                            ("standing", `List (List.map (fun finding -> `Assoc (found finding)) criticism.standing));
                            ( "dismissed",
                              `List
                                (List.filter_map
                                   (fun (finding : Design.Critique.finding) ->
                                     if finding.severity = Verify || List.mem finding criticism.standing then None else Some (`Assoc (found finding)))
                                   findings) );
                            ("seen", `List (List.map (fun finding -> `Assoc (found finding)) criticism.seen));
                            ("better", compared);
                          ])))))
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
    { tool = { name; about; access = Integration.Client.Reads; schema = schema properties required; answer = None }; serve = serve t Person ~tool:name }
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
      tool "zoom"
        "Draws a page, a file or a widget at one viewport and shoots one element (a CSS selector) or one region of it at twice the pixels, at most about 1000 px on the long edge, with each critique finding drawn as a numbered box measured in the page; answers the findings with the same numbers and their boxes."
        (target
        @ [
            ("element", "string", "A CSS selector, such as .w-table or #composer; the first visible match, with 16 px around it.");
            ("region", "string", "x,y,width,height in CSS pixels of the page, instead of element.");
            ("viewport", "string", "WIDTHxHEIGHT, 1440x900 when left out.");
          ])
        [];
      tool "diff"
        "Compares two shots: the pixels that changed (pixelmatch's algorithm), the regions they make, a shot of them marked and shots of the largest regions before and after side by side, and what changed in each element's box and computed styles."
        [
          ("before", "string", "The shot before, such as sh41-1440x900.");
          ("after", "string", "The shot after.");
          ("label", "string", "What this comparison is.");
        ]
        [ "before"; "after" ];
      tool "review"
        "A critic apart from you looks at a shot design.critique took: one question per measured finding (\"no defect\" is a fine answer), and what else it sees, each checked at its point with elementFromPoint and kept as verify when no measurement names it. With against, it also says which of the two shots is better, asked in both orders."
        [
          ("shot", "string", "A shot design.critique took, such as sh41-1440x900.");
          ("against", "string", "Another shot of the same thing, such as the one before a change.");
          ("subject", "string", "What the shots show, such as the deploys page after the fix.");
        ]
        [ "shot" ];
      tool "critique"
        "Draws a page, a file or a widget at one viewport and checks it: contrast, hierarchy, spacing and type against the scale (Carbon's, or DESIGN.md's tokens block), overflow and truncation, the states it shows, density and target sizes. Answers the findings and the shot."
        (target @ [ ("viewport", "string", "WIDTHxHEIGHT, 1440x900 when left out.") ])
        [];
    ]
