type t =
  | Idle
  | Asking of Clip.Id.t
  | Opening of Clip.Id.t
  | Recording of Clip.Id.t
  | Stopped of Clip.t
  | Denied of Clip.Id.t
  | Unavailable of { clip : Clip.Id.t; report : string }

type move =
  | Asked of Clip.Id.t
  | Allowed of Clip.Id.t
  | Declined of Clip.Id.t
  | Opened of Clip.Id.t
  | Saved of Clip.t
  | Failed of { clip : Clip.Id.t; report : string }
  | Deleted of Clip.Id.t

let idle = Idle

let moved state move =
  match (state, move) with
  | (Idle | Opening _ | Stopped _ | Denied _ | Unavailable _), Asked clip -> Ok (Asking clip)
  | Asking asked, Allowed clip when Clip.Id.equal asked clip -> Ok (Opening clip)
  | Asking asked, Declined clip when Clip.Id.equal asked clip -> Ok (Denied clip)
  | Opening opening, Opened clip when Clip.Id.equal opening clip -> Ok (Recording clip)
  | Recording recording, Saved clip when Clip.Id.equal recording clip.id -> Ok (Stopped clip)
  | (Asking at | Opening at | Recording at), Failed { clip; report } when Clip.Id.equal at clip -> Ok (Unavailable { clip; report })
  | Stopped saved, Deleted clip when Clip.Id.equal saved.id clip -> Ok Idle
  | _, Deleted _ -> Ok state
  | _, (Asked _ | Allowed _ | Declined _ | Opened _ | Saved _ | Failed _) -> Error (`Recorder move)

let moves widget events =
  let asked = Hashtbl.create 4 in
  List.filter_map
    (fun (event : Protocol.event) ->
      let ours owner found = Option.bind (match owner = widget with true -> Clip.Id.of_protocol found | false -> None) in
      match event.body with
      | Consent_asked { consent; asker = For_widget owner; call = Microphone_call { clip }; _ } ->
          ours owner clip (fun clip ->
              Hashtbl.replace asked consent clip;
              Some (Asked clip))
      | Consent_answered { consent; grant; _ } ->
          Option.bind (Hashtbl.find_opt asked consent) (fun clip ->
              match grant with Once | Always -> Some (Allowed clip) | Deny -> Some (Declined clip) | Grant_revoked -> None)
      | Clip_changed { widget = owner; clip; change } ->
          ours owner clip (fun id ->
              match change with
              | Clip_started -> Some (Opened id)
              | Clip_stopping -> None
              | Clip_saved { milliseconds } ->
                  Option.map (fun duration -> Saved (Clip.make ~id ~duration ~recorded:event.ts)) (Clip.Duration.of_milliseconds milliseconds)
              | Clip_failed { report } -> Some (Failed { clip = id; report })
              | Clip_deleted -> Some (Deleted id))
      | _ -> None)
    events

let of_log widget events = List.fold_left (fun state move -> Result.value ~default:state (moved state move)) Idle (moves widget events)

let of_clip clip events =
  List.find_map
    (fun (event : Protocol.event) ->
      match event.body with
      | Consent_asked { asker = For_widget widget; call = Microphone_call { clip = asked }; _ }
        when Option.fold ~none:false ~some:(Clip.Id.equal clip) (Clip.Id.of_protocol asked) ->
          Some (widget, of_log widget events)
      | _ -> None)
    events
