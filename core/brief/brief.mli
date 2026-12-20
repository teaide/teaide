(** What the widget maker tells its model of the code a widget calls. Elm modules are cut into declarations and shown
    as a caller reads them: doc comments, signatures, and the types a caller builds or matches. The core's primitives
    go into every brief; of the other modules (the integrations and the Bus), a brief carries only the tools the ask's
    words and the tools' typed answers name, with a one-line index of the rest that the model can ask to see. *)

(** An Elm module cut at its top level. *)
module Elm : sig
  (** A top-level declaration as a caller reads it: its name, its interface (the doc comment with a function's
      signature, a type alias whole, a custom type whole when its constructors are exposed and only its head when they
      are not), the capitalised names its code mentions and the record fields it declares. *)
  type declaration = private { name : string; interface : string; mentions : string list; fields : string list }

  (** A module's name, the text of its doc comment and its exposed declarations, in order. *)
  type t = private { name : string; about : string; declarations : declaration list }

  (** Nothing when the source has no module line. Lines from one equal to [until] on are left out. *)
  val parse : ?until:string -> string -> t option
end

(** One tool of a module, as a widget calls it: the module, the tool's name ([runCommand]), and its declarations: the
    call, its [Feed], [Live] and [Once] forms, and the types their signatures reach. *)
module Tool : sig
  type t = private { module_name : string; name : string; declarations : Elm.declaration list }
end

(** What a widget may call: the primitives, which every widget uses, and the other modules, cut into tools. *)
module Catalogue : sig
  type t

  (** From the sources of the primitives and of the other modules; a source with no module line is left out. *)
  val make : primitives:string list -> modules:string list -> t

  val tools : t -> Tool.t list
end

(** The tools one ask needs, in the catalogue's order. *)
module Choice : sig
  type t = private Tool.t list

  (** The tools the ask's words name: by the words of a tool's name, of its doc's first paragraph and of its answer's
      fields, and by a few kin words ("cli" for a command, a path for the files); at most eight, the best first. When
      the ask names a module ("from Grafana"), they come from the modules it names only. *)
  val asked : Catalogue.t -> string -> t

  (** With what the model asked to see: ["Module"] for every tool of a module, ["Module.tool"] for one. Names the
      catalogue does not have are left out. *)
  val widened : Catalogue.t -> string list -> t -> t

  (** What [later] holds that [earlier] does not. *)
  val added : earlier:t -> later:t -> t
end

(** A brief in two parts: what stays the same for every ask on one catalogue (the primitives and the index of every
    tool), which a provider may cache, and what this ask needs. *)
type t = { stable : string; asked : string }

val made : Catalogue.t -> Choice.t -> t

(** The declarations of these tools, a fenced block per module. *)
val shown : Choice.t -> string

(** The names a model's answer asks to see: the items of its lines starting with [Show:]. *)
val requested : string -> string list
