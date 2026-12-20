(** A document's display channel, with one paint and one acknowledgement per animation frame. *)
type 'a table
external table : unit -> 'a table = "Map" [@@mel.new]
external set : 'a table -> string -> 'a -> unit = "set" [@@mel.send]
external get : 'a table -> string -> 'a option = "get" [@@mel.send] [@@mel.return undefined_to_opt]
external clear : 'a table -> unit = "clear" [@@mel.send]
external remove : 'a table -> string -> unit = "delete" [@@mel.send]
external each : 'a table -> ('a -> string -> unit [@u]) -> unit = "forEach" [@@mel.send]

type edit = { path : Js.Json.t array }
external setting : edit -> Js.Json.t option = "set" [@@mel.get] [@@mel.return undefined_to_opt]
external child : Js.Json.t -> Js.Json.t -> Js.Json.t = "" [@@mel.get_index]
type copies = {
  replace : (Js.Json.t -> Js.Json.t -> Js.Json.t -> Js.Json.t [@u]);
  splice : (Js.Json.t -> edit -> Js.Json.t [@u]);
}

let patched copies tree edits =
  Array.fold_left (fun root edit ->
    let rec write index node =
      if index = Array.length edit.path then
        (match setting edit with Some value -> value | None -> (copies.splice node edit [@u]))
      else
        let key = edit.path.(index) in
        (copies.replace node key (write (index + 1) (child node key)) [@u])
    in
    write 0 root) tree edits

type snapshot = { version : int; tree : Js.Json.t }
type frame = { surface : string; version : int; base : int; edits : edit array }
type delivered = { surface : string; version : int; tree : Js.Json.t }
type attached = { surface : string; have : int }
type ack = { surface : string; version : int }
type visibility = Shown | Hidden
type schedule = Idle | Scheduled

type browser = {
  copies : copies;
  frame : ((unit -> unit [@u]) -> unit [@u]);
  soon : ((unit -> unit [@u]) -> unit [@u]);
  attach : (attached array -> unit [@u]);
  acknowledge : (ack array -> unit [@u]);
  deliver : (delivered array -> unit [@u]);
  visibility : (string -> string -> unit [@u]);
}

type channel = {
  received : (frame -> unit [@u]);
  opened : (unit -> unit [@u]);
  mount : (string -> unit [@u]);
  unmount : (string -> unit [@u]);
  held : snapshot table;
}

let display browser =
  let held = table () and fresh = table () and painted = table () in
  let mounted = table () and reported = table () in
  let entries map make =
    let values = ref [] in
    each map (fun [@u] value key -> values := make key value :: !values);
    Array.of_list (List.rev !values)
  in
  let once () =
    let state = ref Idle in
    fun enqueue run ->
      match !state with
      | Scheduled -> ()
      | Idle ->
          state := Scheduled;
          (enqueue (fun [@u] () -> state := Idle; run ()) [@u])
  in
  let paint = once () and ack = once () and report = once () in
  let flush () =
    let frames = entries fresh (fun surface (s : snapshot) ->
        set painted surface s.version;
        { surface; version = s.version; tree = s.tree }) in
    clear fresh;
    (browser.deliver frames [@u]);
    ack browser.frame (fun () ->
        let versions = entries painted (fun surface version -> { surface; version }) in
        clear painted;
        if Array.length versions > 0 then (browser.acknowledge versions [@u]))
  in
  let update () =
    each mounted (fun [@u] count surface ->
        let sight = if count > 0 then Shown else Hidden in
        if Option.value ~default:Hidden (get reported surface) <> sight then
          (browser.visibility surface (match sight with Shown -> "shown" | Hidden -> "hidden") [@u]);
        match sight with
        | Shown -> set reported surface Shown
        | Hidden -> remove mounted surface; remove reported surface)
  in
  let count surface step =
    set mounted surface (Option.value ~default:0 (get mounted surface) + step);
    report browser.soon update
  in
  { held;
    mount = (fun [@u] surface -> count surface 1);
    unmount = (fun [@u] surface -> count surface (-1));
    opened = (fun [@u] () ->
      clear reported;
      clear painted;
      (browser.attach (entries held (fun surface (s : snapshot) -> { surface; have = s.version })) [@u]);
      update ());
    received = (fun [@u] { surface; version; base; edits } ->
      let accept tree =
        let next = { version; tree = patched browser.copies tree edits } in
        set held surface next;
        set fresh surface next;
        paint browser.frame flush
      in
      match base, get held surface with
      | 0, _ -> accept Js.Json.null
      | _, Some known when known.version = base -> accept known.tree
      | _, previous ->
          let have = Option.fold ~none:0 ~some:(fun (s : snapshot) -> s.version) previous in
          (browser.attach [| { surface; have } |] [@u])) }

(** A pointer sequence may activate either its original tap or its hold, never both. *)
type motion = Waiting | Dragging | Fired | Cancelled
type origin = Indicator | Widget
type gesture = {
  move : (float -> float -> unit [@u]);
  hold : (unit -> unit [@u]);
  finish : (unit -> string [@u]);
}

let holdDelay = 500
let settleDelay = 160

let turn key page count =
  match key with
  | "ArrowLeft" -> max 0 (page - 1)
  | "ArrowRight" -> max 0 (min (count - 1) (page + 1))
  | _ -> page

let gesture target x y activate =
  let origin = match target with "indicator" -> Indicator | _ -> Widget in
  let state = ref Waiting in
  let fire () = state := Fired; (activate () [@u]) in
  { move = (fun [@u] left top ->
      let up = y -. top and dx = abs_float (x -. left) in
      match !state, origin with
      | (Fired | Cancelled), _ -> ()
      | Waiting, _ when dx *. dx +. up *. up <= 100. -> ()
      | _, Indicator when up > dx -> if up >= 44. then fire () else state := Dragging
      | _ -> state := Cancelled);
    hold = (fun [@u] () -> match !state with Waiting -> fire () | _ -> ());
    finish = (fun [@u] () -> match !state with Waiting -> "tap" | _ -> "suppress") }

(** Service-worker decisions that must work before the page starts. *)
type response
type 'a promise
external race : 'a promise array -> 'a promise = "race" [@@mel.scope "Promise"]
external after : 'a promise -> ('a -> 'b promise [@u]) -> 'b promise = "then" [@@mel.send]
external recover : 'a promise -> (unit -> 'a promise [@u]) -> 'a promise = "catch" [@@mel.send]

type network = {
  request : (string -> response promise [@u]);
  timeout : (int -> unit promise [@u]);
  cached : (string -> response promise -> response promise [@u]);
  failed : (unit -> response promise [@u]);
}

let respond network action path =
  let answer = (network.request action [@u]) in
  let fallback = match action with "navigate" -> "offline.html" | _ -> path in
  let offline () = (network.cached fallback (network.failed () [@u]) [@u]) in
  let late = after (network.timeout 4000 [@u]) (fun [@u] _ ->
      match action with "navigate" -> offline () | _ -> (network.cached fallback answer [@u])) in
  recover (race [| answer; late |]) (fun [@u] () -> offline ())

let resource verb origin own mode path =
  if verb <> "GET" || origin <> own then "pass"
  else if mode = "navigate" then "navigate"
  else if String.starts_with ~prefix:"/shots/" path then "pass"
  else match String.rindex_opt path '.' with
    | None -> "pass"
    | Some dot ->
        match String.sub path dot (String.length path - dot) with
        | ".html" | ".js" | ".mjs" | ".css" | ".woff" | ".woff2" | ".png" | ".svg" | ".webmanifest" -> "asset"
        | _ -> "pass"

let destination kind id =
  match kind with
  | "" -> "#/inbox"
  | "decision" | "consent" | "diff" | "conflict" -> "#/item/" ^ kind ^ ":" ^ id
  | "question" -> "#/threads"
  | _ -> "#/goals"


let activity attention idle =
  match attention with "here" when idle < 300000. -> "report" | _ -> "quiet"
