(** A checklist pass over what the browser measured on one page: contrast, hierarchy, spacing on the scale, the type
    scale, overflow and truncation, the states it shows, density and target sizes, and the insets of docs/design/DESIGN.md
    §4: text kept off its region's edges, blocks on their heading's left edge, labels that never break inside a word. *)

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
val severity_name : severity -> string
