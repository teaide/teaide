type t = Dark | Light
type root
type event
type following = unit -> unit

external theme : root -> string Js.Nullable.t = "theme" [@@mel.get] [@@mel.scope "dataset"]
external root : root = "documentElement" [@@mel.scope "document"]
external changed : string -> event = "Event" [@@mel.new]
external dispatch : event -> unit = "dispatchEvent"
external heard : string -> (unit -> unit) -> unit = "addEventListener"
external unheard : string -> (unit -> unit) -> unit = "removeEventListener"

let event = "teaide-look"
let carbon t = match t with Dark -> "g100" | Light -> "g10"
let shown () = if Js.Nullable.toOption (theme root) = Some (carbon Light) then Light else Dark
let tell () = dispatch (changed event)

let follow again =
  heard event again;
  again

let leave following = unheard event following
