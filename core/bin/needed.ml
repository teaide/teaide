open Lwt.Syntax
open Jsonkit.Primitives

(** Whether a session still runs. *)
type state = Live [@name "running"] | Ending [@name "ending"] | Ended [@name "exited"] [@@deriving of_json] [@@compact_variants]

(** A terminal session, as far as what runs in it: a command of its own, or programs started from its shell. *)
type terminal = { state : state; command : string option; [@option] programs : int [@default 0] } [@@deriving of_json]

type sessions = { sessions : terminal list } [@@deriving of_json]

let standing ~log ~hub ~account ~wifi () : Resting.Standing.t Lwt.t =
  let events = Log.since log 0 in
  let queued = List.filter (fun (item : Chats.Delivery.message) -> match item.phase with Pending | Dispatching -> true | Failed _ -> false) (Chats.Delivery.of_events events) in
  let programs () =
    let* answer = Integration.Hub.call hub ~integration:"terminal" ~tool:"pty_list" (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t) in
    Lwt.return
      (List.filter
         (fun (terminal : terminal) -> match terminal with { state = Ended; _ } | { command = None; programs = 0; _ } -> false | _ -> true)
         (Option.fold ~none:[] ~some:(fun ({ sessions } : sessions) -> sessions)
            (Option.bind (Result.to_option answer) (fun json -> Result.to_option (Derived.read sessions_of_json json)))))
  in
  match (Cloud.Account.standing account, Devices.Wifi.standing wifi, Chats.going (Chats.of_events events []), queued, Roster.recurring events) with
  | Signed_in _, _, _, _, _ | _, Opened _, _, _, _ -> Lwt.return Resting.Standing.Reachable
  | (Unconfigured | Signed_out _), (Closed _ | Unavailable _), [], [], [] ->
      Lwt.map (function [] -> Resting.Standing.Idle | _ :: _ -> Working) (programs ())
  | (Unconfigured | Signed_out _), (Closed _ | Unavailable _), _, _, _ -> Lwt.return Resting.Standing.Working
