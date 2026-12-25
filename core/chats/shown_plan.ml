(** Where a step stands: not begun, running since a time, or finished after so many seconds, when it was seen to run. *)
type standing = Waiting | Running of float | Finished of float option

type t = { since : float; steps : (string * standing) list }

let since t = t.since

let told ~at steps known =
  let before = Option.fold ~none:[] ~some:(fun t -> t.steps) known in
  {
    since = Option.fold ~none:at ~some:since known;
    steps =
      List.map
        (fun ({ title; stage } : Protocol.plan_step) ->
          ( title,
            match (stage, List.assoc_opt title before) with
            | Step_todo, _ -> Waiting
            | Step_doing, Some (Running from) -> Running from
            | Step_doing, (Some (Waiting | Finished _) | None) -> Running at
            | Step_done, Some (Finished took) -> Finished took
            | Step_done, Some (Running from) -> Finished (Some (Float.max 0. (at -. from)))
            | Step_done, (Some Waiting | None) -> Finished None ))
        steps;
  }

let lines ~over t =
  List.map
    (fun (title, standing) : Protocol.plan_line ->
      {
        title;
        progress =
          (match (standing, over) with
          | Waiting, _ | Running _, `Over -> Step_waiting
          | Running since, `Going -> Step_running { since }
          | Finished seconds, _ -> Step_finished { seconds });
      })
    t.steps
