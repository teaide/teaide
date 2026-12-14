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

(** One icon of @carbon/icons: its Carbon name, 16 px, or the name with [/20] for 20 px. *)
module Glyph : sig
  type t

  val of_json : Js.Json.t -> t option
  val name : t -> string
end = struct
  type t = string

  let known =
    [
      "folder";
      "checkbox";
      "checkbox--checked";
      "document";
      "code";
      "chart--bar";
      "user";
      "settings";
      "warning";
      "checkmark";
      "information";
      "circle--filled";
      "launch";
      "add";
      "edit";
      "trash-can";
      "search";
      "time";
      "subtract--alt";
      "circle-dash";
      "overflow-menu--vertical";
      "in-progress";
      "pending--filled";
      "checkmark--filled";
      "warning--alt--filled";
      "error--filled";
      "flag";
      "arrow--right";
      "view";
      "edit--off";
      "locked";
      "document--view";
      "renew";
      "stop--filled";
      "stop--filled--alt";
      "branch";
      "commit";
      "subtract";
      "plug";
      "notification/20";
      "task/20";
      "code/20";
      "open-panel--bottom/20";
      "open-panel--left/20";
      "keyboard/20";
      "add/20";
      "mobile/20";
      "mobile";
      "wifi";
      "share";
      "copy";
      "warning--filled";
      "arrow--left";
      "rule";
      "chat";
      "bot/20";
      "meter/20";
      "connect/20";
      "error--outline/20";
      "warning--alt/20";
      "search/20";
      "folder/20";
      "branch/20";
      "error--filled/20";
      "checkmark--filled/20";
      "warning--filled/20";
      "information--filled/20";
      "recently-viewed";
      "recently-viewed/20";
      "user--follow/20";
      "user--avatar/20";
      "switcher/20";
      "split-screen";
      "template";
      "folder--details";
      "pin--filled";
      "pin";
      "apps";
      "switcher";
      "grid";
      "help";
      "chart--network";
      "bot";
      "debug";
      "chemistry";
      "dashboard";
      "terminal";
      "maximize";
      "close";
      "column";
      "row";
      "overflow-menu--horizontal";
      "arrow--up";
      "arrow--down";
      "undo";
      "add-comment";
      "play--outline";
      "filter";
      "meter";
      "connect";
      "notification";
      "list";
      "compare";
      "open-panel--right";
      "open-panel--left";
      "open-panel--bottom";
      "keyboard";
      "stop--outline";
      "collapse-all";
      "document--add";
      "folder--add";
      "folder--open";
      "script";
      "data--base";
      "at";
      "attachment";
      "send";
      "microphone";
      "chevron--down";
      "chevron--right";
      "chevron--up";
      "group";
      "task";
      "security";
      "table";
      "error--outline";
      "dot-mark";
      "layers";
      "download";
      "virtual-machine";
      "machine-learning-model";
      "laptop";
      "idea";
      "shopping--bag";
      "game--console";
      "image";
      "paint-brush";
      "server--proxy";
      "certificate--check";
      "cursor--1";
      "touch--1";
      "html";
      "color-palette";
      "crop";
      "chevron--left";
      "earth";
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
