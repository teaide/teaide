type host
type people

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  here : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> Js.Json.t -> unit = "emit" [@@mel.module "@teaide/facades/define"]

external create : host -> (Js.Json.t -> unit) -> people = "people"
[@@mel.module "@teaide/facades/collab-people"]

external place : people -> Js.Json.t -> unit = "place" [@@mel.module "@teaide/facades/collab-people"]
external resume : people -> unit = "resume" [@@mel.module "@teaide/facades/collab-people"]
external pause : people -> unit = "pause" [@@mel.module "@teaide/facades/collab-people"]

(** Where a person is: the screen under the header, the file in the portal or the Code screen, and the queue item they face. *)
module Here : sig
  type t

  val of_json : Js.Json.t -> t option
  val to_json : t -> Js.Json.t
  val followed : t -> Js.Json.t
end = struct
  (** The screen under the header. *)
  type screen = Board | Widgets | Code | Screen of string

  (** What a person does with the queue item in front of them. *)
  type doing = Looking | Answering

  type t = { screen : screen; file : string option; item : (string * doing) option }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let text name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
        let prefix = "widget:" in
        let screen =
          Option.bind (text "screen") (function
            | "board" -> Some Board
            | "widgets" -> Some Widgets
            | "code" -> Some Code
            | name when String.length name > String.length prefix && String.sub name 0 (String.length prefix) = prefix
              ->
                Some (Screen (String.sub name (String.length prefix) (String.length name - String.length prefix)))
            | _ -> None)
        in
        Option.map
          (fun screen ->
            {
              screen;
              file = text "file";
              item =
                Option.map
                  (fun item -> (item, match text "doing" with Some "answering" -> Answering | Some _ | None -> Looking))
                  (text "item");
            })
          screen)

  let named { screen; file; _ } =
    [
      ("screen", Js.Json.string (match screen with Board -> "board" | Widgets -> "widgets" | Code -> "code" | Screen id -> "widget:" ^ id));
      ("file", Option.fold ~none:Js.Json.null ~some:Js.Json.string file);
    ]

  let to_json t =
    Js.Json.object_
      (Js.Dict.fromList
         (named t
         @ [
             ("item", Option.fold ~none:Js.Json.null ~some:(fun (item, _) -> Js.Json.string item) t.item);
             ("doing", Js.Json.string (match t.item with Some (_, Answering) -> "answering" | Some (_, Looking) | None -> "looking"));
           ]))

  let followed t = Js.Json.object_ (Js.Dict.fromList (named t))
end

(** The facade exists once the element was first connected; the place survives detaching. *)
type state = Waiting of Here.t option | Showing of { people : people; here : Here.t option }

let () =
  define "x-people" [| "here" |] (fun host ->
      let state = ref (Waiting None) in
      let shown people = Option.iter (fun here -> place people (Here.to_json here)) in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Showing { people; _ } -> resume people
            | Waiting here ->
                let people =
                  create host (fun json ->
                      Option.iter (fun here -> emit host "people-follow" (Here.followed here)) (Here.of_json json))
                in
                shown people here;
                resume people;
                state := Showing { people; here });
        disconnected = (fun [@u] () -> match !state with Showing { people; _ } -> pause people | Waiting _ -> ());
        here =
          (fun [@u] json ->
            let here = Here.of_json json in
            match !state with
            | Waiting _ -> state := Waiting here
            | Showing { people; _ } ->
                shown people here;
                state := Showing { people; here });
      })
