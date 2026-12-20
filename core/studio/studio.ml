open Lwt.Syntax
open Jsonkit.Primitives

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

module Browser_reply = struct
  open Derived.Lenient

  type point = { x : float; y : float } [@@deriving to_json]
  type location = { where : string option; [@option] chain : string list option [@option] } [@@deriving of_json]

  type area = {
    x : float option; [@option]
    y : float option; [@option]
    width : float option; [@option]
    height : float option; [@option]
  }
  [@@deriving of_json]

  type numbered = { number : int option; [@option] boxes : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type marking = { area : Derived.Foreign.t option; [@option] marks : numbered list option [@option] } [@@deriving of_json]

  type region = {
    x : Derived.Foreign.t option; [@option]
    y : Derived.Foreign.t option; [@option]
    width : Derived.Foreign.t option; [@option]
    height : Derived.Foreign.t option; [@option]
  }
  [@@deriving json]

  type diff = {
    png : string option; [@option]
    crops : Derived.Foreign.t list option; [@option]
    changed : int option; [@option]
    total : int option; [@option]
    resized : Derived.Foreign.t option; [@option]
    regions : Derived.Foreign.t list option; [@option]
  }
  [@@deriving of_json]

  type image = { png : string option [@option] } [@@deriving of_json]
end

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
        let points =
          list_to_json Browser_reply.point_to_json (List.map (fun (claim : Design.Critic.claim) : Browser_reply.point -> { x = claim.x; y = claim.y }) claims)
        in
        let* source, _ = Lwt.map Result.ok (opened t caller target) in
        let+ found = Lwt.map Result.ok (Design.Browser.visit source [ (viewport, 1) ] (fun _ tab -> Design.Browser.evaluate tab ("(" ^ Design.Scripts.probe ^ ")(" ^ Yojson.Basic.to_string points ^ ")"))) in
        let at json =
          match Derived.read Browser_reply.location_of_json json with
          | Ok { where = Some where; chain } -> Some { Design.Critic.where; chain = Option.value ~default:[] chain }
          | Ok _ | Error _ -> None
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

(** What [design.search] searches. *)
type domain =
  | Style [@name "style"]
  | Palette [@name "palette"]
  | Typography [@name "typography"]
  | Ux [@name "ux"]
  | Chart [@name "chart"]
  | Product [@name "product"]
  | Stack [@name "stack"]
[@@deriving json, jsonschema] [@@compact_variants]

type searching = {
  domain : domain; [@description "style, palette, typography, ux, chart, product or stack."]
  query : string option; [@option] [@description "Two to five words of one intent, such as dense developer tool dark."]
  stack : string option; [@option] [@description "With domain stack: react, nextjs, vue, svelte, html-tailwind, shadcn, flutter, swiftui and others."]
  limit : int option; [@option] [@description "How many results, 5 when left out, at most 50."]
  row : int option; [@option] [@description "One row by its number instead of a query."]
}
[@@deriving json, jsonschema]

type shooting = {
  url : string option; [@option] [@description "A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/."]
  file : string option; [@option] [@description "A file of your tree drawn as a page, such as design/status.html; its other files load beside it."]
  widget : string option; [@option] [@description "A widget TeaIDE runs, by its module name, such as Deploys."]
  label : string option; [@option] [@description "What this shot is, such as before or after."]
  viewports : string option; [@option] [@description "Comma-separated WIDTHxHEIGHT, such as 1440x900,390x844; 1440x900 when left out."]
}
[@@deriving json, jsonschema]

type zooming = {
  url : string option; [@option] [@description "A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/."]
  file : string option; [@option] [@description "A file of your tree drawn as a page, such as design/status.html; its other files load beside it."]
  widget : string option; [@option] [@description "A widget TeaIDE runs, by its module name, such as Deploys."]
  label : string option; [@option] [@description "What this shot is, such as before or after."]
  element : string option; [@option] [@description "A CSS selector, such as .w-table or #composer; the first visible match, with 16 px around it."]
  region : string option; [@option] [@description "x,y,width,height in CSS pixels of the page, instead of element."]
  viewport : string option; [@option] [@description "WIDTHxHEIGHT, 1440x900 when left out."]
}
[@@deriving json, jsonschema]

type comparing = {
  before : string; [@description "The shot before, such as sh41-1440x900."]
  after : string; [@description "The shot after."]
  label : string option; [@option] [@description "What this comparison is."]
}
[@@deriving json, jsonschema]

type reviewing = {
  shot : string; [@description "A shot design.critique took, such as sh41-1440x900."]
  against : string option; [@option] [@description "Another shot of the same thing, such as the one before a change."]
  subject : string option; [@option] [@description "What the shots show, such as the deploys page after the fix."]
}
[@@deriving json, jsonschema]

type critiquing = {
  url : string option; [@option] [@description "A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/."]
  file : string option; [@option] [@description "A file of your tree drawn as a page, such as design/status.html; its other files load beside it."]
  widget : string option; [@option] [@description "A widget TeaIDE runs, by its module name, such as Deploys."]
  label : string option; [@option] [@description "What this shot is, such as before or after."]
  viewport : string option; [@option] [@description "WIDTHxHEIGHT, 1440x900 when left out."]
}
[@@deriving json, jsonschema]

(** Why a call answered nothing, with what its code needs beside it. *)
type refusal = {
  code : string;
  tool : string option; [@option] [@drop_default]
  argument : string option; [@option] [@drop_default]
  url : string option; [@option] [@drop_default]
  file : string option; [@option] [@drop_default]
  widget : string option; [@option] [@drop_default]
  hint : string option; [@option] [@drop_default]
  asked : string option; [@option] [@drop_default] [@key "while"]
  waiting_for : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
  domain : string option; [@option] [@drop_default]
  domains : string list option; [@option] [@drop_default]
  stacks : string list option; [@option] [@drop_default]
  viewports : string list option; [@option] [@drop_default]
  expected : string option; [@option] [@drop_default]
  element : string option; [@option] [@drop_default]
  shot : string option; [@option] [@drop_default]
  fault : Protocol.model_fault option; [@option] [@drop_default]
}
[@@deriving to_json]

type ranked = { row : int; score : float; fields : Derived.Foreign.t } [@@deriving to_json]
type searched = { domain : string; query : string option; rows : int; results : ranked list } [@@deriving to_json]

(** A critique's finding, as its answers name it. *)
type found = { check : string; severity : string; summary : string; places : string list } [@@deriving to_json]

(** A shot, with its target when it is the whole answer and its critique when it was measured. *)
type described = {
  target : string option; [@option] [@drop_default]
  shot : string;
  width : int;
  height : int;
  label : string;
  see : string;
  blocked : string list;
  scale : string option; [@option] [@drop_default]
  findings : found list option; [@option] [@drop_default]
  passed : string list option; [@option] [@drop_default]
}
[@@deriving to_json]

type drawn = { target : string; shots : described list; see : string } [@@deriving to_json]
type box = { x : float; y : float; width : float; height : float } [@@deriving to_json]

(** What the page's script marks, and the part of the page it frames. *)
type mark = { number : int; selectors : string list } [@@deriving to_json]

type focus = { selector : string option; [@option] [@drop_default] region : box option [@option] [@drop_default] } [@@deriving to_json]
type marking = { marks : mark list; focus : focus } [@@deriving to_json]
type pixels = { width : int; height : int } [@@deriving to_json]

(** A finding drawn on a zoomed shot: the number beside its boxes. *)
type boxed = { id : int; check : string; severity : string; summary : string; places : string list; boxes : Derived.Foreign.t } [@@deriving to_json]

type zoomed = {
  target : string;
  shot : string;
  see : string;
  clip : box;
  pixels : pixels;
  device_pixels_per_css_pixel : float;
  findings : boxed list;
  elsewhere : int;
  blocked : string list;
}
[@@deriving to_json]

type cropped = { shot : string; region : Derived.Foreign.t } [@@deriving to_json]

type compared = {
  before : string;
  after : string;
  changed_pixels : int;
  ratio : float;
  resized : Derived.Foreign.t;
  regions : Derived.Foreign.t list;
  shot : string option;
  crops : cropped list;
  see : string;
  styles : Derived.Foreign.t option;
}
[@@deriving to_json]

(** Which shot the critic prefers: the one reviewed, the one it was held against, or neither. *)
type better = Shot [@name "shot"] | Against [@name "against"] | Neither [@name "neither"] [@@deriving to_json] [@@compact_variants]

type reviewed = { shot : string; standing : found list; dismissed : found list; seen : found list; better : better option } [@@deriving to_json]

let refusal code =
  {
    code;
    tool = None;
    argument = None;
    url = None;
    file = None;
    widget = None;
    hint = None;
    asked = None;
    waiting_for = None;
    report = None;
    domain = None;
    domains = None;
    stacks = None;
    viewports = None;
    expected = None;
    element = None;
    shot = None;
    fault = None;
  }

let tools t caller =
  let refused refusal = Lwt.return_error (refusal_to_json refusal :> Yojson.Safe.t) in
  let targeted ~url ~file ~widget =
    match (url, file, widget) with
    | Some url, _, _ -> Option.to_result ~none:{ (refusal "not_loopback") with url = Some url } (Design.Target.page url)
    | None, Some path, _ -> Option.to_result ~none:{ (refusal "outside_tree") with file = Some path } (Design.Target.file path)
    | None, None, Some name -> Option.to_result ~none:{ (refusal "not_a_widget") with widget = Some name } (Design.Target.widget name)
    | None, None, None -> Error { (refusal "missing_argument") with argument = Some "url, file or widget" }
  in
  let unseen : Design.Browser.error -> refusal = function
    | No_browser -> { (refusal "no_browser") with hint = Some "Install Google Chrome or Chromium, or set TEAIDE_CHROME to its executable." }
    | Exited asked -> { (refusal "browser_exited") with asked = Some asked }
    | Timed_out waiting -> { (refusal "timed_out") with waiting_for = Some waiting }
    | Refused report -> { (refusal "browser_refused") with report = Some report }
  in
  let found (finding : Design.Critique.finding) : found =
    {
      check = Design.Critique.check_name finding.check;
      severity = Design.Critique.severity_name finding.severity;
      summary = finding.summary;
      places = finding.places;
    }
  in
  let foreign json = Derived.Foreign.Foreign (Yojson.Safe.to_basic json) in
  let search { domain; query; stack; limit; row } ~given:_ =
    let written = Jsonkit.Primitives.string_of_json (domain_to_json domain) in
    match Design.Search.Domain.of_string ~stack written with
    | None ->
        refused { (refusal "unknown_domain") with domain = Some written; domains = Some Design.Search.Domain.names; stacks = Some Design.Search.Domain.stacks }
    | Some domain -> (
        match (Design.Search.table t.search domain, query, row) with
        | Error (`Search error), _, _ ->
            refused
              {
                (refusal "data_unreadable") with
                report =
                  Some
                    (match error with
                    | Unreadable report -> report
                    | Malformed { file; record } -> Printf.sprintf "%s: record %d has an unclosed quote" file record);
              }
        | Ok _, None, None -> refused { (refusal "missing_argument") with argument = Some "query" }
        | Ok table, query, row ->
            Lwt.return_ok
              (searched_to_json
                 {
                   domain = Design.Search.Domain.to_string domain;
                   query;
                   rows = Design.Search.Table.rows table;
                   results =
                     List.map
                       (fun (hit : Design.Search.hit) ->
                         {
                           row = hit.row;
                           score = Float.round (hit.score *. 1000.) /. 1000.;
                           fields = Derived.Foreign.of_json (Derived.Keyed.to_json string_to_json (Keyed hit.fields));
                         })
                       (Option.fold
                          ~none:(Design.Search.rank table ~query:(Option.value ~default:"" query) ~limit:(max 1 (min 50 (Option.value ~default:5 limit))))
                          ~some:(fun row -> Option.to_list (Design.Search.row table row))
                          row);
                 }
                :> Yojson.Safe.t))
  in
  let drawn look ~label ~written target =
    let viewports = List.filter_map Design.Shot.Viewport.of_string written in
    match (target, List.length viewports = List.length written && List.length viewports <= 4) with
    | Error refusal, _ -> refused refusal
    | Ok _, false -> refused { (refusal "bad_viewport") with viewports = Some written; expected = Some "up to four WIDTHxHEIGHT, 200 to 4096 each" }
    | Ok target, true -> (
        let label = Option.value ~default:"" label in
        let* shot = shoot t caller target ~label look viewports in
        match shot with
        | Error (`Browser error) -> refused (unseen error)
        | Ok (scale, taken) ->
            let described ~target (shot : shot) =
              {
                target;
                shot = Design.Shot.Id.to_string shot.id;
                width = shot.viewport.width;
                height = shot.viewport.height;
                label;
                see = Design.Shot.marker shot.id;
                blocked = shot.blocked;
                scale = Option.map (fun _ -> match scale.Design.Scale.source with Carbon -> "Carbon" | Design_md -> "DESIGN.md") shot.findings;
                findings = Option.map (List.map found) shot.findings;
                passed =
                  Option.map
                    (fun findings ->
                      List.filter_map
                        (fun check ->
                          match List.exists (fun (finding : Design.Critique.finding) -> finding.check = check && finding.severity <> Verify) findings with
                          | true -> None
                          | false -> Some (Design.Critique.check_name check))
                        Design.Critique.checks)
                    shot.findings;
              }
            in
            let target = Design.Target.describe target in
            Lwt.return_ok
              (match (look, taken) with
              | Design.Browser.Measured, [ one ] -> (described_to_json (described ~target:(Some target) one) :> Yojson.Safe.t)
              | _, taken ->
                  (drawn_to_json
                     {
                       target;
                       shots = List.map (described ~target:None) taken;
                       see = String.concat "\n" (List.map (fun (shot : shot) -> Design.Shot.marker shot.id) taken);
                     }
                    :> Yojson.Safe.t)))
  in
  let screenshot ({ url; file; widget; label; viewports } : shooting) ~given:_ =
    drawn Picture ~label ~written:(List.map String.trim (String.split_on_char ',' (Option.value ~default:"1440x900" viewports))) (targeted ~url ~file ~widget)
  in
  let critique ({ url; file; widget; label; viewport } : critiquing) ~given:_ =
    drawn Measured ~label ~written:[ Option.value ~default:"1440x900" viewport ] (targeted ~url ~file ~widget)
  in
  let zoom ({ url; file; widget; label; element; region; viewport } : zooming) ~given:_ =
    let focus =
      match (element, Option.map (fun region -> List.map (fun part -> float_of_string_opt (String.trim part)) (String.split_on_char ',' region)) region) with
      | Some selector, _ -> Ok { selector = Some selector; region = None }
      | None, Some [ Some x; Some y; Some width; Some height ] when width > 0. && height > 0. -> Ok { selector = None; region = Some { x; y; width; height } }
      | None, Some _ -> Error { (refusal "bad_region") with expected = Some "x,y,width,height in CSS pixels of the page" }
      | None, None -> Error { (refusal "missing_argument") with argument = Some "element or region" }
    in
    match (targeted ~url ~file ~widget, Design.Shot.Viewport.of_string (Option.value ~default:"1440x900" viewport), focus) with
    | Error refusal, _, _ | _, _, Error refusal -> refused refusal
    | Ok _, None, Ok _ -> refused { (refusal "bad_viewport") with expected = Some "WIDTHxHEIGHT, 200 to 4096 each" }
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
              let marking = { marks = List.map (fun (number, (finding : Design.Critique.finding)) -> { number; selectors = finding.places }) numbered; focus } in
              let* marked = Design.Browser.evaluate tab ("(" ^ Design.Scripts.marks ^ ")(" ^ Yojson.Basic.to_string (marking_to_json marking) ^ ")") in
              match Derived.read Browser_reply.marking_of_json marked with
              | Ok { area = Some given; marks } ->
                  let clip : Design.Browser.clip =
                    let (area : Browser_reply.area) =
                      Result.value ~default:{ x = None; y = None; width = None; height = None }
                        (Derived.Foreign.read Browser_reply.area_of_json given)
                    in
                    let number value = Option.value ~default:0. value in
                    let width = number area.width and height = number area.height in
                    { x = number area.x; y = number area.y; width; height; scale = Float.min 1. (500. /. Float.max 1. (Float.max width height)) }
                  in
                  let* png = Design.Browser.screenshot tab (Some clip) in
                  Lwt.return_ok (Ok (png, clip, numbered, Option.value ~default:[] marks, Design.Browser.blocked tab))
              | Ok _ | Error _ -> Lwt.return_ok (Error marked))
        in
        match zoomed with
        | Error (`Browser error) -> refused (unseen error)
        | Ok [ Error _ ] | Ok [] | Ok (_ :: _ :: _) -> refused { (refusal "element_not_found") with element }
        | Ok [ Ok (png, clip, numbered, marks, blocked) ] -> (
            let label = Option.value ~default:"zoom" label in
            let* kept = kept t caller ~target:(aimed target) ~label viewport ~png ~styles:None in
            match kept with
            | Error (`Store report) -> refused { (refusal "shot_not_kept") with report = Some report }
            | Ok id ->
                let boxes number =
                  Option.bind (List.find_opt (fun (mark : Browser_reply.numbered) -> mark.number = Some number) marks) (fun mark -> mark.boxes)
                in
                let pixels value = int_of_float (Float.round (value *. clip.scale *. 2.)) in
                let shown =
                  List.filter_map
                    (fun (id, finding) ->
                      match Option.map Derived.Foreign.given (boxes id) with
                      | Some (`List (_ :: _) as boxes) ->
                          let ({ check; severity; summary; places } : found) = found finding in
                          Some { id; check; severity; summary; places; boxes = foreign boxes }
                      | _ -> None)
                    numbered
                in
                Lwt.return_ok
                  (zoomed_to_json
                     {
                       target = Design.Target.describe target;
                       shot = Design.Shot.Id.to_string id;
                       see = Design.Shot.marker id;
                       clip = { x = clip.x; y = clip.y; width = clip.width; height = clip.height };
                       pixels = { width = pixels clip.width; height = pixels clip.height };
                       device_pixels_per_css_pixel = clip.scale *. 2.;
                       findings = shown;
                       elsewhere = List.length numbered - List.length shown;
                       blocked;
                     }
                    :> Yojson.Safe.t)))
  in
  let diff { before; after; label } ~given:_ =
    match (Design.Shot.Id.of_string before, Design.Shot.Id.of_string after) with
    | None, _ | _, None -> refused { (refusal "missing_argument") with argument = Some "before and after, two shot ids" }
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
        let unknown id = refused { (refusal "unknown_shot") with shot = Some (Design.Shot.Id.to_string id) } in
        match (bytes before, bytes after, logged after) with
        | None, _, _ -> unknown before
        | _, None, _ | _, _, None -> unknown after
        | Some old, Some fresh, Some (aim, wide, high) -> (
            let page = "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><title>diff</title><body></body></html>" in
            let read path = Lwt.return (List.assoc_opt path [ ("diff.html", page); ("before.png", old); ("after.png", fresh) ]) in
            let* compared =
              Design.Browser.visit (Served { path = "diff.html"; read })
                (Option.to_list (Design.Shot.Viewport.make ~width:800 ~height:600) |> List.map (fun viewport -> (viewport, 1)))
                (fun _ tab -> Design.Browser.evaluate tab (Design.Scripts.pixelmatch ^ "\n" ^ Design.Scripts.diff))
            in
            match compared with
            | Error (`Browser error) -> refused (unseen error)
            | Ok [] | Ok (_ :: _ :: _) -> refused { (refusal "browser_refused") with report = Some "no comparison came back" }
            | Ok [ result ] ->
                let viewport = Design.Shot.Viewport.make ~width:wide ~height:high in
                let result =
                  Result.value ~default:{ Browser_reply.png = None; crops = None; changed = None; total = None; resized = None; regions = None }
                    (Derived.read Browser_reply.diff_of_json result)
                in
                let label = Option.value ~default:"diff" label in
                let shown ~label png =
                  let decoded = Option.bind png (fun given -> Result.to_option (Base64.decode given)) in
                  Option.fold ~none:Lwt.return_none
                    ~some:(fun (viewport, png) -> Lwt.map Result.to_option (kept t caller ~target:aim ~label viewport ~png ~styles:None))
                    (Option.bind viewport (fun viewport -> Option.map (fun png -> (viewport, png)) decoded))
                in
                let* marked = shown ~label result.png in
                let* crops =
                  Lwt_list.filter_map_s
                    (fun crop ->
                      let png =
                        Option.bind (Result.to_option (Derived.Foreign.read Browser_reply.image_of_json crop)) (fun image -> image.png)
                      in
                      Lwt.map (Option.map (fun id -> (id, crop))) (shown ~label:(label ^ ": before | after") png))
                    (Option.value ~default:[] result.crops)
                in
                let snapshot id = match Yojson.Safe.from_file (styles_path t id) with exception (Sys_error _ | Yojson.Json_error _) -> None | json -> Some (Design.Styles.of_json json) in
                let changed = Option.value ~default:0 result.changed and total = Option.value ~default:1 result.total in
                let region value = Derived.Foreign.of_json (Browser_reply.region_to_json value) in
                let reported_region value =
                  region
                    (Result.value ~default:{ Browser_reply.x = None; y = None; width = None; height = None }
                       (Derived.Foreign.read Browser_reply.region_of_json value))
                in
                Lwt.return_ok
                  (compared_to_json
                     {
                       before = Design.Shot.Id.to_string before;
                       after = Design.Shot.Id.to_string after;
                       changed_pixels = changed;
                       ratio = Float.round (float_of_int changed /. float_of_int (max 1 total) *. 100000.) /. 100000.;
                       resized = Option.value ~default:(Derived.Foreign.of_json `Null) result.resized;
                       regions = List.filteri (fun at _ -> at < 8) (List.map reported_region (Option.value ~default:[] result.regions));
                       shot = Option.map Design.Shot.Id.to_string marked;
                       crops = List.map (fun (id, crop) -> { shot = Design.Shot.Id.to_string id; region = reported_region crop }) crops;
                       see = String.concat "\n" (List.map Design.Shot.marker (Option.to_list marked @ List.map fst crops));
                       styles =
                         Option.bind (snapshot before) (fun before ->
                             Option.map (fun after -> foreign (Design.Styles.diff_json (Design.Styles.diff ~before ~after))) (snapshot after));
                     }
                    :> Yojson.Safe.t)))
  in
  let review ({ shot; against; subject } : reviewing) ~given:_ =
    let events = Log.since t.log 0 in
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
    match
      ( Design.Shot.Id.of_string shot,
        Result.bind (Model.read ~project:t.project) (fun model ->
            Result.map (function Model.Own _ -> model | Helped helper -> Model.helping helper) (Model.worker Build.current model)) )
    with
    | None, _ -> refused { (refusal "missing_argument") with argument = Some "shot, a shot design.critique took" }
    | _, Error (`Model Protocol.Helpers_need_key) -> refused { (refusal "no_model") with hint = Some Model.helpers_need_key }
    | _, Error (`Model _) -> refused { (refusal "no_model") with hint = Some "The project has no .teaide/model.json." }
    | Some id, Ok read -> (
        let name = Design.Shot.Id.to_string id in
        let model =
          match caller with
          | Agent { meter; _ } -> meter read
          | Person ->
              Servers.Meter.bounded t.core ~name:("review " ^ name) ~project:t.project
                ~journal:(Servers.Journal.opened ~project:t.project (Review (Shot_id name)))
                ~tokens:(4 * Model.longest) read
        in
        let reviewable =
          Option.bind (shown id) (fun (aim, width, height) ->
              Option.bind (critiqued id) (fun findings ->
                  Option.bind (aimed_at aim) (fun target -> Option.map (fun viewport -> (target, viewport, findings)) (Design.Shot.Viewport.make ~width ~height))))
        in
        match reviewable with
        | None -> refused { (refusal "not_critiqued") with shot = Some name }
        | Some (target, viewport, findings) -> (
            let subject = Option.value ~default:(Design.Target.describe target) subject in
            let* criticised = criticise t caller model ~subject target viewport ~shots:[ id ] findings in
            let* better =
              Option.fold ~none:Lwt.return_none
                ~some:(fun against ->
                  Lwt.map
                    (fun preference -> Some (match preference with Design.Rounds.First -> Shot | Second -> Against | Neither -> Neither))
                    (preferred model ~subject ~first:[ id ] ~second:[ against ]))
                (Option.bind against Design.Shot.Id.of_string)
            in
            match criticised with
            | Error (`Browser error) -> refused (unseen error)
            | Error (`Critic report) -> refused { (refusal "critic_unreadable") with report = Some report }
            | Error (`Model fault) -> refused { (refusal "model_failed") with fault = Some fault }
            | Error (`Killed report) -> refused { (refusal "stopped") with report = Some report }
            | Ok criticism ->
                Lwt.return_ok
                  (reviewed_to_json
                     {
                       shot = name;
                       standing = List.map found criticism.standing;
                       dismissed =
                         List.filter_map
                           (fun (finding : Design.Critique.finding) ->
                             if finding.severity = Verify || List.mem finding criticism.standing then None else Some (found finding))
                           findings;
                       seen = List.map found criticism.seen;
                       better;
                     }
                    :> Yojson.Safe.t)))
  in
  [
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"search"
      ~about:
        "Searches the design data of the ui-ux-pro-max skill (styles, palettes, font pairings, UX guidelines, charts, product types, stack guidelines), best match first."
      Reads
      { schema = searching_jsonschema; of_json = searching_of_json }
      search;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"screenshot"
      ~about:
        "Draws a page, a file or a widget in a headless browser at up to four viewports and keeps each as a shot the review shows; answers each shot's id and the marker that shows it to a model."
      Reads
      { schema = shooting_jsonschema; of_json = shooting_of_json }
      screenshot;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"zoom"
      ~about:
        "Draws a page, a file or a widget at one viewport and shoots one element (a CSS selector) or one region of it at twice the pixels, at most about 1000 px on the long edge, with each critique finding drawn as a numbered box measured in the page; answers the findings with the same numbers and their boxes."
      Reads
      { schema = zooming_jsonschema; of_json = zooming_of_json }
      zoom;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"diff"
      ~about:
        "Compares two shots: the pixels that changed (pixelmatch's algorithm), the regions they make, a shot of them marked and shots of the largest regions before and after side by side, and what changed in each element's box and computed styles."
      Reads
      { schema = comparing_jsonschema; of_json = comparing_of_json }
      diff;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"review"
      ~about:
        "A critic apart from you looks at a shot design.critique took: one question per measured finding (\"no defect\" is a fine answer), and what else it sees, each checked at its point with elementFromPoint and kept as verify when no measurement names it. With against, it also says which of the two shots is better, asked in both orders."
      Reads
      { schema = reviewing_jsonschema; of_json = reviewing_of_json }
      review;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"critique"
      ~about:
        "Draws a page, a file or a widget at one viewport and checks it: contrast, hierarchy, spacing and type against the scale (Carbon's, or DESIGN.md's tokens block), overflow and truncation, the states it shows, density and target sizes. Answers the findings and the shot."
      Reads
      { schema = critiquing_jsonschema; of_json = critiquing_of_json }
      critique;
  ]

let serve t caller ~tool arguments =
  Option.fold
    ~none:(Lwt.return_error (refusal_to_json { (refusal "unknown_tool") with tool = Some tool } :> Yojson.Safe.t))
    ~some:(fun served -> Integration.Hub.gated ~project:t.project served arguments)
    (List.find_opt (fun served -> String.equal (Integration.Hub.offered served).name tool) (tools t caller))

let host t hub = Integration.Hub.host hub ~name:"design" ~title:"Design" ~category:"TeaIDE" ~changed:(fun () -> fst (Lwt.wait ())) (tools t Person)
