type host
type player
type phone

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  state : (Js.Json.t -> unit[@u]);
}

(** Callbacks one [x-media] gives to [define.js]: its lifecycle, the address the core signed, and the turn of the press that loaded it. *)
type media = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  address : (Js.Json.t -> unit[@u]);
  turn : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> 'instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external watch : host -> (unit -> unit) -> unit = "watch" [@@mel.module "@teaide/facades/controlled"]
external hold : host -> bool -> unit = "hold" [@@mel.module "@teaide/facades/controlled"]
external player : host -> string -> player Js.Nullable.t = "querySelector" [@@mel.send]
external play : player -> unit Js.Promise.t = "play" [@@mel.send]
external failure : player -> Js.Json.t Js.Nullable.t = "error" [@@mel.get]
external source : player -> string -> unit = "src" [@@mel.set]
external phone : phone Js.Undefined.t = "TeaidePhone" [@@mel.scope "globalThis"]
external reached : phone -> string -> string Js.Nullable.t Js.Promise.t = "media" [@@mel.send]

(** The state the model holds for the toggle inside; a click shows it until the model changes it. *)
module Switch = struct
  type t = On | Off

  let of_json json =
    Option.bind (Js.Json.decodeString json) (function "On" -> Some On | "Off" -> Some Off | _ -> None)

  let shown = function On -> true | Off -> false
end

(** The turns of the presses whose player this page started already, whichever [x-media] drew it. *)
module Started = struct
  let turns : (int, unit) Hashtbl.t = Hashtbl.create 8
end

(** Whether an [x-media] is on the page. *)
type place = Detached | Attached

(** Where an [x-media]'s player loads from: still asked of the Mac through the cloud, or ready. *)
type source = Asked of string | Ready

let () =
  define "x-controlled" [| "state" |] (fun host ->
      let held = ref None in
      let apply () = Option.iter (fun state -> hold host (Switch.shown state)) !held in
      watch host apply;
      {
        connected = (fun [@u] () -> apply ());
        disconnected = (fun [@u] () -> ());
        state =
          (fun [@u] json ->
            held := Switch.of_json json;
            apply ());
      });
  define "x-media" [| "address"; "turn" |] (fun host ->
      let place = ref Detached and turn = ref None and loading = ref Ready in
      let start () =
        match (!place, !loading, !turn, Js.Nullable.toOption (player host "audio, video")) with
        | Attached, Ready, Some given, Some found when not (Hashtbl.mem Started.turns given) ->
            Hashtbl.replace Started.turns given ();
            ignore
              (Js.Promise.catch
                 (fun _ ->
                   emit host (Option.fold ~none:"media-held" ~some:(fun _ -> "media-unplayable") (Js.Nullable.toOption (failure found))) "";
                   Js.Promise.resolve ())
                 (play found))
        | (Attached | Detached), (Asked _ | Ready), _, _ -> ()
      in
      let sourced address =
        Option.iter
          (fun phone ->
            loading := Asked address;
            ignore
              (Js.Promise.then_
                 (fun url ->
                   (match !loading with
                   | Asked asked when String.equal asked address ->
                       Option.iter (fun url -> Option.iter (fun found -> source found url) (Js.Nullable.toOption (player host "audio, video, img"))) (Js.Nullable.toOption url);
                       loading := Ready;
                       start ()
                   | Asked _ | Ready -> ());
                   Js.Promise.resolve ())
                 (reached phone address)))
          (Js.Undefined.toOption phone)
      in
      {
        connected =
          (fun [@u] () ->
            place := Attached;
            start ());
        disconnected = (fun [@u] () -> place := Detached);
        address =
          (fun [@u] json -> Option.iter sourced (Option.bind (Js.Json.decodeString json) (fun address -> if String.starts_with ~prefix:"media/" address then Some address else None)));
        turn =
          (fun [@u] json ->
            turn := Option.map int_of_float (Js.Json.decodeNumber json);
            start ());
      })
