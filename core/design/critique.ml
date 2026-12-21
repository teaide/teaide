type check =
  | Contrast [@name "contrast"]
  | Hierarchy [@name "hierarchy"]
  | Spacing [@name "spacing"]
  | Type_scale [@name "type_scale"]
  | Overflow [@name "overflow"]
  | States [@name "states"]
  | Density [@name "density"]
  | Inset [@name "inset"]
  | Alignment [@name "alignment"]
  | Word_breaks [@name "word_breaks"]
  | Clipped_text [@name "clipped_text"]
  | Gaps [@name "gaps"]
  | Field_icons [@name "field_icons"]
  | Accessibility [@name "accessibility"]
  | Hand_made [@name "hand_made"]
  | Repeated [@name "repeated"]
  | Behaviour [@name "behaviour"]
  | Carbon [@name "carbon"]
[@@deriving json] [@@compact_variants]

type severity = Must_fix [@name "must_fix"] | Should_fix [@name "should_fix"] | Consider [@name "consider"] | Verify [@name "verify"]
[@@deriving json] [@@compact_variants]

type finding = { check : check; severity : severity; summary : string; places : string list }

(** What lies under a text: a colour, or an image whose colour the browser does not say. *)
type layer = Image | Paint of Colour.t

type text = {
  where : string;
  words : string;
  chars : int;
  size : float;
  weight : int;
  line : float;
  colour : Colour.t option;
  layers : layer list;
  heading : [ `Heading | `Text ];
}

type overflow = { where : string; cut : [ `Ellipsis | `Clipped ]; wide : float; room : float; named : [ `Titled | `Untitled ] }
type target = { where : string; width : float; height : float }
type spaced = { where : string; value : float }

(** A line of text and how far it stands from the side edges of its region. *)
type inset = { where : string; words : string; left : float; right : float; region : string }

(** A block under a heading, and how far its left edge stands from the heading's. *)
type edge = { where : string; heading : string; offset : float }

(** A word a label breaks across lines. *)
type broken = { where : string; word : string; label : string }

(** A line of text cut by a box that hides its overflow, or covered by a bar. *)
type cut = { where : string; words : string; by : string; how : [ `Cut | `Covered ] }

(** The empty space between what two stacked siblings show. *)
type hole = { where : string; after : string; height : float }

(** How far a field's icon stands outside the field, or the field outside its column. *)
type astray = { where : string; past : float; what : [ `Icon | `Field ] }

(** A rule of an accessibility engine the page broke: which engine, how much it matters to axe (IBM's are all
    violations), what the rule asks and where. *)
type violation = { engine : [ `Axe | `Ibm ]; rule : string; impact : [ `Critical | `Serious | `Lesser ]; help : string; at : string list }

(** A Carbon rule a widget broke, as the rulebook's audit or its geometry probe filed it: the rule's id, which probe
    measure found it ("rule" for the audit's own), and the audit's words with the element. *)
type filed = { rule : string; kind : string; detail : string }

type measured = {
  viewport : float * float;
  page : float * float;
  texts : text list;
  spacing : spaced list;
  overflows : overflow list;
  targets : target list;
  insets : inset list;
  edges : edge list;
  breaks : broken list;
  cuts : cut list;
  holes : hole list;
  strays : astray list;
  violations : violation list;
  loading : int;
  errors : int;
  empty : int;
  emptied : string list;
  filed : filed list;
}

let checks = [ Contrast; Hierarchy; Spacing; Type_scale; Overflow; States; Density; Inset; Alignment; Word_breaks; Clipped_text; Gaps; Field_icons; Accessibility; Hand_made; Repeated; Carbon ]

let check_name check = Derived.Word.said check_to_json check

let severity_name severity = Derived.Word.said severity_to_json severity

(** What the audit script answers, each field read only when it has its type. *)
module Audit = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type size = { width : float option; [@option] height : float option [@option] } [@@deriving of_json]

  type text = {
    where : string option; [@option]
    text : string option; [@option]
    chars : float option; [@option]
    size : float option; [@option]
    weight : float option; [@option]
    line : float option; [@option]
    color : string option; [@option]
    backgrounds : string list option; [@option]
    heading : bool option; [@option]
  }
  [@@deriving of_json]

  type spaced = { where : string option; [@option] value : float option [@option] } [@@deriving of_json]

  type overflow = {
    where : string option; [@option]
    kind : string option; [@option]
    scroll : float option; [@option]
    client : float option; [@option]
    titled : bool option; [@option]
  }
  [@@deriving of_json]

  type target = { where : string option; [@option] width : float option; [@option] height : float option [@option] } [@@deriving of_json]

  type inset = {
    where : string option; [@option]
    text : string option; [@option]
    left : float option; [@option]
    right : float option; [@option]
    region : string option; [@option]
  }
  [@@deriving of_json]

  type edge = { where : string option; [@option] heading : string option; [@option] offset : float option [@option] } [@@deriving of_json]
  type broken = { where : string option; [@option] word : string option; [@option] label : string option [@option] } [@@deriving of_json]

  type cut = { where : string option; [@option] text : string option; [@option] by : string option; [@option] kind : string option [@option] }
  [@@deriving of_json]

  type hole = { where : string option; [@option] after : string option; [@option] hole : float option [@option] } [@@deriving of_json]
  type astray = { where : string option; [@option] past : float option; [@option] kind : string option [@option] } [@@deriving of_json]

  type violation = { rule : string option; [@option] impact : string option; [@option] help : string option; [@option] places : string list option [@option] }
  [@@deriving of_json]

  type states = {
    loading : float option; [@option]
    errors : float option; [@option]
    empty : float option; [@option]
    emptied : string list option; [@option]
  }
  [@@deriving of_json]

  type filed = { rule : string option; [@option] kind : string option; [@option] detail : string option [@option] } [@@deriving of_json]

  type t = {
    viewport : size option; [@option]
    page : size option; [@option]
    texts : text list option; [@option]
    spacing : spaced list option; [@option]
    overflows : overflow list option; [@option]
    targets : target list option; [@option]
    insets : inset list option; [@option]
    edges : edge list option; [@option]
    breaks : broken list option; [@option]
    clipped : cut list option; [@option]
    gaps : hole list option; [@option]
    fields : astray list option; [@option]
    axe : violation list option; [@option]
    ibm : violation list option; [@option]
    states : states option; [@option]
    carbon : filed list option; [@option]
  }
  [@@deriving of_json]
end

let measured json =
  let audit =
    Result.value (Derived.read Audit.of_json json) ~default:
      {
        Audit.viewport = None;
        page = None;
        texts = None;
        spacing = None;
        overflows = None;
        targets = None;
        insets = None;
        edges = None;
        breaks = None;
        clipped = None;
        gaps = None;
        fields = None;
        axe = None;
        ibm = None;
        states = None;
        carbon = None;
      }
  in
  let number value = Option.value ~default:0. value and text value = Option.value ~default:"" value and items value = Option.value ~default:[] value in
  let pair (size : Audit.size option) = Option.fold ~none:(0., 0.) ~some:(fun (size : Audit.size) -> (number size.width, number size.height)) size in
  let states = Option.value ~default:{ Audit.loading = None; errors = None; empty = None; emptied = None } audit.states in
  {
    viewport = pair audit.viewport;
    page = pair audit.page;
    texts =
      List.map
        (fun (item : Audit.text) : text ->
          {
            where = text item.where;
            words = text item.text;
            chars = int_of_float (number item.chars);
            size = number item.size;
            weight = int_of_float (number item.weight);
            line = number item.line;
            colour = Colour.of_css (text item.color);
            layers = List.filter_map (function "image" -> Some Image | css -> Option.map (fun colour -> Paint colour) (Colour.of_css css)) (items item.backgrounds);
            heading = (match item.heading with Some true -> `Heading | Some false | None -> `Text);
          })
        (items audit.texts);
    spacing = List.map (fun (item : Audit.spaced) : spaced -> { where = text item.where; value = number item.value }) (items audit.spacing);
    overflows =
      List.map
        (fun (item : Audit.overflow) : overflow ->
          {
            where = text item.where;
            cut = (match item.kind with Some "ellipsis" -> `Ellipsis | Some _ | None -> `Clipped);
            wide = number item.scroll;
            room = number item.client;
            named = (match item.titled with Some true -> `Titled | Some false | None -> `Untitled);
          })
        (items audit.overflows);
    targets = List.map (fun (item : Audit.target) : target -> { where = text item.where; width = number item.width; height = number item.height }) (items audit.targets);
    insets =
      List.map
        (fun (item : Audit.inset) : inset ->
          { where = text item.where; words = text item.text; left = number item.left; right = number item.right; region = text item.region })
        (items audit.insets);
    edges = List.map (fun (item : Audit.edge) : edge -> { where = text item.where; heading = text item.heading; offset = number item.offset }) (items audit.edges);
    breaks = List.map (fun (item : Audit.broken) : broken -> { where = text item.where; word = text item.word; label = text item.label }) (items audit.breaks);
    cuts =
      List.map
        (fun (item : Audit.cut) : cut ->
          { where = text item.where; words = text item.text; by = text item.by; how = (match item.kind with Some "covered" -> `Covered | Some _ | None -> `Cut) })
        (items audit.clipped);
    holes = List.map (fun (item : Audit.hole) : hole -> { where = text item.where; after = text item.after; height = number item.hole }) (items audit.gaps);
    strays =
      List.map
        (fun (item : Audit.astray) : astray ->
          { where = text item.where; past = number item.past; what = (match item.kind with Some "column" -> `Field | Some _ | None -> `Icon) })
        (items audit.fields);
    violations =
      List.concat_map
        (fun (found, engine) ->
          List.map
            (fun (item : Audit.violation) : violation ->
              {
                engine;
                rule = text item.rule;
                impact = (match (engine, text item.impact) with `Axe, "critical" -> `Critical | (`Axe, "serious" | `Ibm, _) -> `Serious | `Axe, _ -> `Lesser);
                help = text item.help;
                at = items item.places;
              })
            (items found))
        [ (audit.axe, `Axe); (audit.ibm, `Ibm) ];
    loading = int_of_float (number states.loading);
    errors = int_of_float (number states.errors);
    empty = int_of_float (number states.empty);
    emptied = items states.emptied;
    filed = List.map (fun (item : Audit.filed) : filed -> { rule = text item.rule; kind = text item.kind; detail = text item.detail }) (items audit.carbon);
  }

let judge (scale : Scale.t) measured =
  let places wheres = List.filteri (fun at _ -> at < 5) (List.sort_uniq compare wheres) in
  let px value = Printf.sprintf "%gpx" (Float.round (value *. 10.) /. 10.) in
  let contrast =
    let white = Colour.make ~red:255. ~green:255. ~blue:255. ~alpha:1. in
    let failing =
      List.filter_map
        (fun (text : text) ->
          Option.bind text.colour (fun colour ->
              match List.exists (function Image -> true | Paint _ -> false) text.layers with
              | true -> None
              | false ->
                  let below = List.fold_right (fun layer under -> match layer with Paint paint -> Colour.over paint under | Image -> under) text.layers white in
                  let seen = Colour.over colour below in
                  let ratio = Colour.contrast seen below in
                  let needed = if text.size >= 24. || (text.size >= 18.66 && text.weight >= 700) then 3. else 4.5 in
                  if ratio +. 0.005 < needed then Some (ratio, needed, text, seen, below) else None))
        measured.texts
      |> List.sort (fun (a, _, _, _, _) (b, _, _, _, _) -> Float.compare a b)
    in
    match failing with
    | [] -> []
    | (worst, _, text, seen, below) :: _ ->
        [
          {
            check = Contrast;
            severity = (if worst < 3. then Must_fix else Should_fix);
            summary =
              Printf.sprintf "%d of %d texts are under their contrast minimum (4.5:1, 3:1 for large text); the worst is %.1f:1, %s on %s: \"%s\""
                (List.length failing) (List.length measured.texts) worst (Colour.to_hex seen) (Colour.to_hex below) text.words;
            places = places (List.map (fun (_, _, (text : text), _, _) -> text.where) failing);
          };
        ]
  in
  let hierarchy =
    match measured.texts with
    | [] -> []
    | texts ->
        let by_size =
          List.fold_left
            (fun sizes (text : text) ->
              let chars = Option.value ~default:0 (List.assoc_opt text.size sizes) in
              (text.size, chars + text.chars) :: List.remove_assoc text.size sizes)
            [] texts
        in
        let body = fst (List.fold_left (fun (best, most) (size, chars) -> if chars > most || (chars = most && size < best) then (size, chars) else (best, most)) (0., -1) by_size) in
        let top = List.fold_left (fun top (text : text) -> Float.max top text.size) 0. texts in
        let leading = List.filter (fun (text : text) -> text.size = top) texts in
        let bold = List.filter (fun (text : text) -> text.weight >= 600) texts in
        List.concat
          [
            (if List.length texts >= 3 && body > 0. && top /. body < 1.15 then
               [ { check = Hierarchy; severity = Should_fix; summary = Printf.sprintf "Nothing stands out: the largest text is %s against %s body text" (px top) (px body); places = [] } ]
             else []);
            (if List.length leading >= 4 && top > body then
               [
                 {
                   check = Hierarchy;
                   severity = Consider;
                   summary = Printf.sprintf "%d texts share the largest size (%s), so none of them leads" (List.length leading) (px top);
                   places = places (List.map (fun (text : text) -> text.where) leading);
                 };
               ]
             else []);
            (if List.length texts >= 15 && not (List.exists (fun (text : text) -> text.heading = `Heading) texts) then
               [ { check = Hierarchy; severity = Consider; summary = Printf.sprintf "No headings: %d texts and none is marked as one (h1–h6 or role=heading)" (List.length texts); places = [] } ]
             else []);
            (if List.length texts >= 10 && 2 * List.length bold > List.length texts then
               [ { check = Hierarchy; severity = Consider; summary = Printf.sprintf "%d of %d texts are bold, which flattens emphasis" (List.length bold) (List.length texts); places = places (List.map (fun (text : text) -> text.where) bold) } ]
             else []);
          ]
  in
  let tally values =
    List.fold_left
      (fun counted (off : Scale.off) ->
        let key = Float.round (off.value *. 10.) /. 10. in
        match List.assoc_opt key counted with
        | Some (nearest, times) -> (key, (nearest, times + 1)) :: List.remove_assoc key counted
        | None -> (key, (off.nearest, 1)) :: counted)
      [] values
    |> List.sort (fun (_, (_, a)) (_, (_, b)) -> compare b a)
    |> List.filteri (fun at _ -> at < 6)
    |> List.map (fun (value, (nearest, times)) -> Printf.sprintf "%s ×%d (nearest %s)" (px value) times (px nearest))
    |> String.concat ", "
  in
  let named = match scale.source with Carbon -> "Carbon" | Design_md -> "DESIGN.md" in
  let spacing =
    let off = List.filter_map (fun (spaced : spaced) -> Option.map (fun found -> (spaced, found)) (Scale.off scale.spacing spaced.value)) measured.spacing in
    match off with
    | [] -> []
    | off ->
        [
          {
            check = Spacing;
            severity = (if 10 * List.length off >= List.length measured.spacing then Should_fix else Consider);
            summary =
              Printf.sprintf "%d of %d spacing values are off the %s scale: %s" (List.length off) (List.length measured.spacing) named (tally (List.map snd off));
            places = places (List.map (fun ((spaced : spaced), _) -> spaced.where) off);
          };
        ]
  in
  let type_scale =
    let sizes = List.sort_uniq Float.compare (List.map (fun (text : text) -> text.size) measured.texts) in
    let off = List.filter_map (fun (text : text) -> Option.map (fun found -> (text, found)) (Scale.off scale.type_sizes text.size)) measured.texts in
    let small = List.filter (fun (text : text) -> text.size > 0. && text.size < 12.) measured.texts in
    List.concat
      [
        (match off with
        | [] -> []
        | off ->
            [
              {
                check = Type_scale;
                severity = Should_fix;
                summary = Printf.sprintf "%d texts use sizes off the %s type scale: %s" (List.length off) named (tally (List.map snd off));
                places = places (List.map (fun ((text : text), _) -> text.where) off);
              };
            ]);
        (if List.length sizes > 6 then
           [ { check = Type_scale; severity = Consider; summary = Printf.sprintf "%d text sizes in one view (%s); three or four read as a system" (List.length sizes) (String.concat ", " (List.map px sizes)); places = [] } ]
         else []);
        (match small with
        | [] -> []
        | (first : text) :: _ ->
            [ { check = Type_scale; severity = Should_fix; summary = Printf.sprintf "%d texts are under 12px, such as \"%s\" at %s" (List.length small) first.words (px first.size); places = places (List.map (fun (text : text) -> text.where) small) } ]);
      ]
  in
  let overflow =
    let width, _ = measured.viewport and wide, _ = measured.page in
    let clipped = List.filter (fun (cut : overflow) -> cut.cut = `Clipped) measured.overflows in
    let untitled = List.filter (fun (cut : overflow) -> cut.cut = `Ellipsis && cut.named = `Untitled) measured.overflows in
    List.concat
      [
        (if width > 0. && wide > width +. 1. then
           [ { check = Overflow; severity = Must_fix; summary = Printf.sprintf "The page scrolls sideways: it is %s wide in a %s viewport" (px wide) (px width); places = [] } ]
         else []);
        (match clipped with
        | [] -> []
        | clipped ->
            [
              {
                check = Overflow;
                severity = Should_fix;
                summary =
                  Printf.sprintf "%d elements cut their content off, by up to %s (it is wider than their box and overflow hides it)" (List.length clipped)
                    (px (List.fold_left (fun most (cut : overflow) -> Float.max most (cut.wide -. cut.room)) 0. clipped));
                places = places (List.map (fun (cut : overflow) -> cut.where) clipped);
              };
            ]);
        (match untitled with
        | [] -> []
        | untitled ->
            [
              {
                check = Overflow;
                severity = Consider;
                summary = Printf.sprintf "%d truncated texts have no tooltip or label with the whole text" (List.length untitled);
                places = places (List.map (fun (cut : overflow) -> cut.where) untitled);
              };
            ]);
      ]
  in
  let states =
    let seen = [ (measured.loading, "a loading state", "loading"); (measured.errors, "an error", "error"); (measured.empty, "an empty state", "empty") ] in
    let shown = List.filter_map (fun (count, shown, _) -> if count > 0 then Some shown else None) seen
    and unseen = List.filter_map (fun (count, _, state) -> if count > 0 then None else Some state) seen in
    List.concat
      [
        (match (measured.emptied, measured.empty) with
        | _ :: _, 0 ->
            [ { check = States; severity = Should_fix; summary = "An empty list or table shows nothing and says nothing: give it an empty state"; places = places measured.emptied } ]
        | _, _ -> []);
        [
          {
            check = States;
            severity = Verify;
            summary =
              Printf.sprintf "This capture shows %s. Shoot or check what it does not show (%s) before calling it done"
                (match shown with [] -> "the loaded state only" | shown -> String.concat ", " shown)
                (String.concat ", " (unseen @ [ "long text"; "narrow widths" ]));
            places = [];
          };
        ];
      ]
  in
  let density =
    let small = List.filter (fun (target : target) -> target.width > 0. && target.height > 0. && (target.width < 24. || target.height < 24.)) measured.targets in
    let tight = List.filter (fun (text : text) -> text.line > 0. && text.chars > 60 && text.line < 1.15 *. text.size) measured.texts in
    List.concat
      [
        (match small with
        | [] -> []
        | small ->
            [
              {
                check = Density;
                severity = Should_fix;
                summary = Printf.sprintf "%d of %d interactive targets are smaller than 24×24px (WCAG 2.5.8)" (List.length small) (List.length measured.targets);
                places = places (List.map (fun (target : target) -> target.where) small);
              };
            ]);
        (match tight with
        | [] -> []
        | tight ->
            [
              {
                check = Density;
                severity = Consider;
                summary = Printf.sprintf "%d paragraphs set their line height under 1.15 times the size" (List.length tight);
                places = places (List.map (fun (text : text) -> text.where) tight);
              };
            ]);
      ]
  in
  let inset =
    let gap (line : inset) = Float.min line.left line.right in
    let close = List.filter (fun line -> gap line < scale.inset -. 0.5) measured.insets in
    match close with
    | [] -> []
    | first :: rest ->
        let worst = List.fold_left (fun (kept : inset) line -> if gap line < gap kept then line else kept) first rest in
        [
          {
            check = Inset;
            severity = (if gap worst < 4. then Should_fix else Consider);
            summary =
              Printf.sprintf "%d texts are closer than %s to the side edge of their pane or region; the closest, \"%s\", is %s from the %s edge of %s"
                (List.length close) (px scale.inset) worst.words (px (gap worst))
                (if worst.left <= worst.right then "left" else "right")
                worst.region;
            places = places (List.map (fun (line : inset) -> line.where) close);
          };
        ]
  in
  let alignment =
    match List.filter (fun (edge : edge) -> Float.abs edge.offset > 1.) measured.edges with
    | [] -> []
    | (first :: _) as off ->
        [
          {
            check = Alignment;
            severity = Should_fix;
            summary =
              Printf.sprintf "%d blocks do not start on the left edge of the heading above them; one is %s %s of \"%s\"" (List.length off)
                (px (Float.abs first.offset))
                (if first.offset > 0. then "right" else "left")
                first.heading;
            places = places (List.map (fun (edge : edge) -> edge.where) off);
          };
        ]
  in
  let word_breaks =
    match measured.breaks with
    | [] -> []
    | (first :: _) as breaks ->
        [
          {
            check = Word_breaks;
            severity = Should_fix;
            summary =
              Printf.sprintf "%d words break across lines inside a heading, a table header, a tab or a button, such as \"%s\" in \"%s\": wrap between words or cut with an ellipsis and a title"
                (List.length breaks) first.word first.label;
            places = places (List.map (fun (broken : broken) -> broken.where) breaks);
          };
        ]
  in
  let clipped_text =
    match measured.cuts with
    | [] -> []
    | (first : cut) :: _ as cuts ->
        [
          {
            check = Clipped_text;
            severity = Should_fix;
            summary =
              Printf.sprintf "%d lines of text are cut or covered, such as \"%s\", %s %s" (List.length cuts) first.words
                (match first.how with `Cut -> "cut by" | `Covered -> "under")
                first.by;
            places = places (List.map (fun (cut : cut) -> cut.where) cuts);
          };
        ]
  in
  let gaps =
    let largest = List.fold_left Float.max 0. (List.filter (fun step -> step <= 48.) scale.spacing) in
    let wide = List.filter (fun (hole : hole) -> hole.height > largest +. 4.) measured.holes in
    match wide with
    | [] -> []
    | first :: rest ->
        let widest = List.fold_left (fun (kept : hole) (hole : hole) -> if hole.height > kept.height then hole else kept) first rest in
        [
          {
            check = Gaps;
            severity = Should_fix;
            summary =
              Printf.sprintf "%d holes wider than %s open between siblings stacked in one column; the widest, %s, comes after %s" (List.length wide) (px largest)
                (px widest.height) widest.after;
            places = places (List.map (fun (hole : hole) -> hole.where) wide);
          };
        ]
  in
  let field_icons =
    match List.filter (fun (stray : astray) -> stray.past > 1.) measured.strays with
    | [] -> []
    | (first : astray) :: _ as strays ->
        [
          {
            check = Field_icons;
            severity = Should_fix;
            summary =
              Printf.sprintf "%d fields have an icon outside their box or run past their column, one by %s (%s)" (List.length strays) (px first.past)
                (match first.what with `Icon -> "an icon" | `Field -> "the field");
            places = places (List.map (fun (stray : astray) -> stray.where) strays);
          };
        ]
  in
  let accessibility =
    List.map
      (fun violation ->
        {
          check = Accessibility;
          severity = (match violation.impact with `Critical -> Must_fix | `Serious -> Should_fix | `Lesser -> Consider);
          summary = Printf.sprintf "%s %s: %s" (match violation.engine with `Axe -> "axe-core" | `Ibm -> "IBM Equal Access") violation.rule violation.help;
          places = places violation.at;
        })
      measured.violations
  in
  let hand_made =
    let drawn (text : text) =
      let words = text.words and n = String.length text.words in
      let has piece =
        let k = String.length piece in
        let rec at i = i + k <= n && (String.sub words i k = piece || at (i + 1)) in
        at 0
      in
      let rec scan i =
        if i + 2 >= n then None
        else
          match (words.[i], words.[i + 1], words.[i + 2]) with
          | '\xE2', ('\x94' | '\x95'), _ -> Some `Box
          | '\xE2', '\x96', c when c >= '\x80' && c <= '\x9F' -> Some `Blocks
          | '\xE2', '\x9C', ('\x85' | '\x94' | '\x96') | '\xE2', '\x9D', '\x8C' | '\xE2', '\x9A', '\xA0' -> Some `Emoji
          | '\xF0', '\x9F', ('\x9F' | '\x94') -> Some `Emoji
          | _ -> scan (i + 1)
      in
      match scan 0 with
      | Some kind -> Some kind
      | None when has "+--" || has "--+" || has "|--" -> Some `Box
      | None when has "[x]" || has "[X]" || has "[ ]" -> Some `Brackets
      | None when List.length (String.split_on_char '|' words) >= 3 && has " | " -> Some `Pipes
      | None -> None
    in
    let found = List.filter_map (fun (text : text) -> Option.map (fun kind -> (kind, text)) (drawn text)) measured.texts in
    List.filter_map
      (fun (kind, instead) ->
        match List.filter (fun (seen, _) -> seen = kind) found with
        | [] -> None
        | ((_, (first : text)) :: _ as drawn) ->
            Some
              {
                check = Hand_made;
                severity = Should_fix;
                summary = Printf.sprintf "%d texts are drawn with characters, such as \"%s\": %s" (List.length drawn) first.words instead;
                places = places (List.map (fun (_, (text : text)) -> text.where) drawn);
              })
      [
        (`Pipes, "a table of pipes is Widget.table or Widget.keyedTable");
        (`Box, "a board or a box of line characters is a Widget.grid of tiles, a Widget.table or a Widget.panel");
        (`Blocks, "a bar of block characters is Widget.progress, Widget.gauge or a chart");
        (`Brackets, "a checkbox of brackets is Widget.checkbox or a status icon with its word");
        (`Emoji, "a status of emoji is Widget.status, a status icon in a row, or a tag with a word");
      ]
  in
  let repeated =
    let blocks =
      List.rev_map List.rev
        (List.fold_left
           (fun blocks (text : text) ->
             match (text.heading, blocks) with
             | `Heading, _ -> [ text ] :: blocks
             | `Text, block :: rest -> (text :: block) :: rest
             | `Text, [] -> blocks)
           [] measured.texts)
    in
    let said block = List.map (fun (text : text) -> text.words) block in
    List.filter_map
      (fun (block : text list) ->
        let copies = List.filter (fun other -> said other = said block) blocks in
        match (copies, block) with
        | ([] | [ _ ]), _ | _, [] -> None
        | _ :: _ :: rest, (heading : text) :: shown ->
            let severity = match (rest, shown) with _ :: _, _ -> Some Must_fix | [], _ :: _ -> Some Should_fix | [], [] -> None in
            Option.map
              (fun severity ->
                {
                  check = Repeated;
                  severity;
                  summary =
                    Printf.sprintf "The block under \"%s\" is drawn %d times, word for word: draw it once, or give each its own content" heading.words
                      (List.length copies);
                  places = places (List.concat_map (fun copy -> List.filter_map (fun (text : text) -> match text.heading with `Heading -> Some text.where | `Text -> None) copy) copies);
                })
              severity)
      (List.sort_uniq (fun a b -> compare (said a) (said b)) blocks)
  in
  let carbon =
    let width, _ = measured.viewport in
    let said (filed : filed) =
      let has word = match Str.search_forward (Str.regexp_string word) filed.detail 0 with _ -> true | exception Not_found -> false in
      match (filed.rule, filed.kind) with
      | "C-GRID-21", "words" -> Some (Must_fix, "Text is squeezed into a column too narrow to read; let the row stack")
      | "C-GRID-21", _ when has " overlap by " -> Some (Must_fix, "Two controls overlap; lay them out in a column or a grid")
      | "C-GRID-21", _ when has "under 8 rem" -> Some (Must_fix, "A field is squeezed narrower than 8 rem; a row of fields should stack at this width")
      | "C-GRID-21", _ -> Some (Must_fix, "Something runs past the widget's edge instead of wrapping or stacking")
      | "C-GRID-11", _ -> Some (Should_fix, "Text stands off the pane's inset; keep it on the edge the rest of the pane's text starts on")
      | "C-COMP-1", _ -> Some (Should_fix, "A Carbon control is drawn without its size")
      | "C-COMP-4", _ -> Some (Should_fix, "Something shows the browser's own tooltip instead of a Carbon one")
      | _ -> None
    in
    let found = List.filter_map (fun filed -> Option.map (fun told -> (told, filed.detail)) (said filed)) measured.filed in
    List.map
      (fun (severity, summary) ->
        {
          check = Carbon;
          severity;
          summary = Printf.sprintf "%s (at %g px wide)" summary width;
          places = places (List.filter_map (fun (told, detail) -> match told = (severity, summary) with true -> Some detail | false -> None) found);
        })
      (List.sort_uniq compare (List.map fst found))
  in
  List.concat [ contrast; hierarchy; spacing; type_scale; overflow; states; density; inset; alignment; word_breaks; clipped_text; gaps; field_icons; accessibility; hand_made; repeated; carbon ]

let widget_findings findings =
  List.filter_map
    (fun (finding : finding) ->
      match finding.check with
      | Spacing | Type_scale | Hierarchy | Accessibility -> None
      | Contrast | Overflow | States | Density | Inset | Alignment | Word_breaks | Clipped_text | Gaps | Field_icons | Hand_made | Repeated | Behaviour | Carbon -> Some finding)
    findings

let plain (finding : finding) =
  let named selector =
    let last = Option.value ~default:"" (List.nth_opt (List.rev (List.filter (fun part -> part <> "" && part <> ">") (String.split_on_char ' ' selector))) 0) in
    let cut = Option.value ~default:(String.length last) (List.find_map (fun at -> match String.contains ".#[:" last.[at] with true -> Some at | false -> None) (List.init (String.length last) Fun.id)) in
    let contains word =
      let size = String.length word in
      List.exists (fun at -> String.sub last at size = word) (List.init (max 0 (String.length last - size + 1)) Fun.id)
    in
    match (String.sub last 0 cut, List.find_opt contains [ "heading"; "button"; "table"; "tab"; "field"; "list" ]) with
    | ("h1" | "h2" | "h3" | "h4" | "h5" | "h6"), _ | _, Some "heading" -> "the heading"
    | "button", _ | _, Some "button" -> "a button"
    | ("table" | "th" | "td" | "tr"), _ | _, Some "table" -> "the table"
    | ("input" | "textarea" | "select"), _ | _, Some "field" -> "a field"
    | ("img" | "svg"), _ -> "an image"
    | "label", _ -> "a label"
    | ("ul" | "ol" | "li"), _ | _, Some "list" -> "the list"
    | _, Some "tab" -> "a tab"
    | _, (Some _ | None) -> "a block"
  in
  let selector token =
    token = ">"
    || (not (Str.string_match (Str.regexp {|^#[0-9a-fA-F]+[,;:.)]?$|}) token 0))
       && Str.string_match (Str.regexp {|^\([a-z][a-z0-9-]*\)?\([.#][A-Za-z_-][A-Za-z0-9_-]*\|\[[^ ]*\]\|:[a-z-]+\)+[,;:.)]?$|}) token 0
  in
  let closed kept = function
    | [] -> kept
    | last :: _ as run ->
        let mark = match String.length last with 0 -> "" | size -> (match String.contains ",;:.)" last.[size - 1] with true -> String.make 1 last.[size - 1] | false -> "") in
        (named (String.concat " " (List.rev run)) ^ mark) :: kept
  in
  let rec said kept run = function
    | [] -> List.rev (closed kept run)
    | token :: rest when selector token -> said kept (token :: run) rest
    | token :: rest -> said (token :: closed kept run) [] rest
  in
  check_name finding.check ^ ": " ^ String.concat " " (said [] [] (String.split_on_char ' ' finding.summary))
