(** The theme this device shows: dark, light, or whatever the device itself is set to. The choice is a cookie, so every
    window of the Mac app shares it, whatever port its project has; [localStorage] keeps it where a browser drops script
    cookies after a week. Bundled as [www/look.js], the global [TeaideLook], and loaded before the sheets, so no window
    opens in the wrong theme. *)

type choice = [ `dark | `light | `system ] [@@deriving jsConverter]
type root
type media
type meta
type page

external root : root = "documentElement" [@@mel.scope "document"]
external dress : root -> string -> string -> unit = "setAttribute" [@@mel.send]
external dressed : root -> string -> string Js.Nullable.t = "getAttribute" [@@mel.send]
external cookies : string = "cookie" [@@mel.scope "document"]
external keep_cookie : page -> string -> unit = "cookie" [@@mel.set]
external document : page = "document"
external stored : string -> string Js.Nullable.t = "getItem" [@@mel.scope "localStorage"]
external store : string -> string -> unit = "setItem" [@@mel.scope "localStorage"]
external media : string -> media = "matchMedia"
external matches : media -> bool = "matches" [@@mel.get]
external on_media : media -> (_[@mel.as "change"]) -> (unit -> unit) -> unit = "addEventListener" [@@mel.send]
external on_window : string -> (unit -> unit) -> unit = "addEventListener"
external found : string -> meta Js.Nullable.t = "querySelector" [@@mel.scope "document"]
external paint : meta -> string -> unit = "content" [@@mel.set]

type event

external changed : string -> event = "Event" [@@mel.new]
external tell : event -> bool = "dispatchEvent"

let name = "teaide-look"
let light = media "(prefers-color-scheme: light)"

let chosen () =
  let cookie =
    Js.String.split ~sep:"; " cookies |> Array.to_list
    |> List.find_map (fun held -> match Js.String.split ~sep:"=" held with [| key; value |] when key = name -> choiceFromJs value | _ -> None)
  in
  let kept () = try Option.bind (Js.Nullable.toOption (stored name)) choiceFromJs with _ -> None in
  Option.value (match cookie with Some _ -> cookie | None -> kept ()) ~default:`dark

let show () =
  let theme, ground =
    match (chosen (), matches light) with
    | `light, _ | `system, true -> ("g10", "#f0f0f0")
    | `dark, _ | `system, false -> ("g100", "#161616")
  in
  Option.iter (fun meta -> paint meta ground) (Js.Nullable.toOption (found "meta[name=theme-color]"));
  if Js.Nullable.toOption (dressed root "data-theme") <> Some theme then begin
    dress root "data-theme" theme;
    ignore (tell (changed name))
  end

let keep choice =
  let word = choiceToJs choice in
  keep_cookie document (name ^ "=" ^ word ^ "; path=/; max-age=31536000; samesite=lax");
  try store name word with _ -> ()

let choose word =
  Option.iter keep (choiceFromJs word);
  show ()

let word () = choiceToJs (chosen ())

let () =
  keep (chosen ());
  show ();
  on_media light show;
  on_window "focus" show
