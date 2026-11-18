type host

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  glyph : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external draw : host -> string -> unit = "draw" [@@mel.module "@teaide/facades/icon"]

(** One icon of @carbon/icons, by its Carbon name. *)
module Glyph : sig
  type t

  val of_json : Js.Json.t -> t option
  val name : t -> string
end = struct
  type t = string

  let known =
    [
      "folder";
      "document";
      "code";
      "chart--bar";
      "user";
      "settings";
      "warning";
      "checkmark";
      "information";
      "launch";
      "add";
      "edit";
      "trash-can";
      "search";
      "time";
      "overflow-menu--vertical";
      "notification";
      "bot";
      "meter";
      "connect";
      "warning--alt";
      "error--filled";
      "checkmark--filled";
      "warning--filled";
      "information--filled";
    ]

  let of_json json = Option.bind (Js.Json.decodeString json) (fun name -> List.find_opt (String.equal name) known)
  let name t = t
end

let () =
  define "x-icon" [| "glyph" |] (fun host ->
      {
        connected = (fun [@u] () -> ());
        disconnected = (fun [@u] () -> ());
        glyph = (fun [@u] json -> Option.iter (fun glyph -> draw host (Glyph.name glyph)) (Glyph.of_json json));
      })
