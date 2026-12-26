type host
type content
type observer

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]); key : (Js.Json.t -> unit[@u]) }

external define : string -> string array -> (host -> instance) -> unit = "define" [@@mel.module "@teaide/facades/define"]
external top : host -> float = "scrollTop" [@@mel.get]
external scroll : host -> float -> unit = "scrollTop" [@@mel.set]
external whole : host -> float = "scrollHeight" [@@mel.get]
external seen : host -> float = "clientHeight" [@@mel.get]
external content : host -> content Js.nullable = "firstElementChild" [@@mel.get]
external on : host -> string -> (unit -> unit) -> unit = "addEventListener" [@@mel.send]
external observer : (unit -> unit) -> observer = "ResizeObserver" [@@mel.new]
external observe_host : observer -> host -> unit = "observe" [@@mel.send]
external observe : observer -> content -> unit = "observe" [@@mel.send]
external stop : observer -> unit = "disconnect" [@@mel.send]

(** Where the reader is: at the end, which then stays in sight as the content grows, or further up, where nothing moves. *)
type reading = At_end | Further_up

(** How far from its end, in pixels, a scroller still counts as at it. *)
let slack = 32.

let () =
  define "x-end" [| "key" |] (fun host ->
      let reading = ref At_end and named = ref None and last = ref 0. in
      let settle () = match !reading with
        | At_end ->
            scroll host (whole host);
            last := top host
        | Further_up -> ()
      in
      let following = observer settle in
      on host "scroll" (fun () ->
          match seen host with
          | 0. -> ()
          | height ->
              let now = top host in
              reading := if whole host -. now -. height <= slack then At_end else if now < !last then Further_up else !reading;
              last := now);
      {
        connected =
          (fun [@u] () ->
            observe_host following host;
            Option.iter (observe following) (Js.Nullable.toOption (content host));
            reading := At_end;
            settle ());
        disconnected = (fun [@u] () -> stop following);
        key =
          (fun [@u] json ->
            let next = Js.Json.decodeString json in
            match Option.equal String.equal next !named with
            | true -> ()
            | false ->
                named := next;
                reading := At_end;
                settle ());
      })
