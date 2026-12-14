open Jsonkit.Primitives

type t = { mode : Protocol.command_mode; muted : Protocol.notice_kind list; seen : int }

let fold ~viewer events =
  List.fold_left
    (fun t (event : Protocol.event) ->
      match event.body with
      | Viewer_set { viewer = who; setting } when who = viewer -> (
          match setting with
          | Set_notify { kind; choice = Notify_off } -> { t with muted = kind :: List.filter (fun muted -> muted <> kind) t.muted }
          | Set_notify { kind; choice = Notify_on } -> { t with muted = List.filter (fun muted -> muted <> kind) t.muted }
          | Set_mode { mode } -> { t with mode }
          | Set_seen { seq } -> { t with seen = max t.seen seq })
      | _ -> t)
    { mode = Goal_mode; muted = []; seen = 0 }
    events

let wanted t kind : Protocol.notify = match List.mem kind t.muted with true -> Notify_off | false -> Notify_on

let unread t notices =
  List.filter
    (fun (notice : Notice.t) -> notice.seq > t.seen && wanted t (Notice.kind notice.about) = Notify_on)
    notices

module Shown = struct
  type notify = { kind : Protocol.notice_kind; choice : Protocol.notify } [@@deriving to_json]
  type t = { mode : Protocol.command_mode; notify : notify list; seen : int } [@@deriving to_json]
end

let to_json t = Shown.to_json { mode = t.mode; notify = List.map (fun kind -> { Shown.kind; choice = wanted t kind }) Notice.kinds; seen = t.seen }
