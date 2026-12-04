(** Words that ask for a new app, with no model: "new app called star-field", "make a new canvas app star field",
    "новое приложение star-field". The rest of the sentence after the kind and "app" is its name. *)

(** An app the words asked for: its name and the example it starts from. *)
type t = { name : Apps.App.Name.t; starter : Apps.Starter.t }

val read : string -> t option
