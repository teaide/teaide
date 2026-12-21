(** A checklist pass over what the browser measured on one page: contrast, hierarchy, spacing on the scale, the type
    scale, overflow and truncation, the states it shows, density and target sizes, the insets of docs/design/DESIGN.md
    §4 (text kept off its region's edges, blocks on their heading's left edge, labels that never break inside a word,
    text never cut or covered, no holes in a column, a field's icons inside the field), and the WCAG 2 violations of
    axe-core and IBM Equal Access; on a widget alone, the Carbon rules of test/e2e/carbon-rules.mjs and its geometry
    probe. *)

(** What one check looks at. *)
type check =
  | Contrast
  | Hierarchy
  | Spacing
  | Type_scale
  | Overflow
  | States
  | Density
  | Inset  (** Text closer than the scale's inset to the side edge of its pane or region. *)
  | Alignment  (** A block under a heading that does not start on the heading's left edge. *)
  | Word_breaks  (** A word broken across lines in a heading, a table header, a tab or a button. *)
  | Clipped_text  (** Text cut by a box that hides its overflow, or lying under a sticky or fixed bar. *)
  | Gaps  (** A hole between siblings stacked in one column, wider than the scale's largest step. *)
  | Field_icons  (** A field's icon outside the field's box, or a field past its column's edge. *)
  | Accessibility  (** A WCAG 2 violation axe-core or IBM Equal Access found. *)
  | Hand_made
      (** Something drawn with characters where Carbon has a component: a table of pipes, a board of box-drawing or
          block characters, a checkbox of brackets, a status of emoji. *)
  | Repeated  (** A heading and the texts under it drawn more than once, word for word: three of the same block, or two with content. *)
  | Behaviour  (** The maker's, not a page's: driven as the person's words ask (a game's keys), it does not respond. *)
  | Carbon
      (** A widget breaking Carbon's layout rules (docs/design/carbon/): overlapping, past its edge or squeezed instead
          of stacked, text off the pane's inset, a control without its size, a browser tooltip. *)

(** How much a finding matters. *)
type severity =
  | Must_fix  (** Breaks reading or use: text under 3:1, the page scrolling sideways. *)
  | Should_fix
  | Consider
  | Verify  (** What one capture cannot tell; look at it yourself or shoot another state. *)

type finding = { check : check; severity : severity; summary : string; places : string list }

(** The page as the browser measured it ([audit.js]). *)
type measured

val measured : Yojson.Safe.t -> measured
val judge : Scale.t -> measured -> finding list
val checks : check list
val check_name : check -> string
val check_of_json : Yojson.Basic.t -> check
val widget_findings : finding list -> finding list

(** A finding as the person reads it: its check and summary, with each CSS selector said as the part it points at
    ("the heading", "a button", "a block"). The selectors stay in [places] and the journal. *)
val plain : finding -> string
val severity_name : severity -> string
