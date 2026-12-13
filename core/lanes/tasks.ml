type claim = Open | Held of { agent : string; holds : string list; lease : Lease.t }
type task = { number : int; title : string; claim : claim }
type t = { tasks : task list; last : Lease.t option }
type refusal = Unknown_task of int | Untitled | Stale of { task : int; seen : Lease.t; current : Lease.t } | Held_by of { task : int; agent : string }
type moved = { task : int; from : string option; before : Lease.t option; lease : Lease.t }
type held = { lease : Lease.t }

let empty = { tasks = []; last = None }
let tasks t = t.tasks
let last t = t.last
let fresh t = Option.fold ~none:Lease.first ~some:Lease.next t.last
let found number t = Option.to_result ~none:(Unknown_task number) (List.find_opt (fun (task : task) -> task.number = number) t.tasks)

let changed number claim lease t =
  { tasks = List.map (fun (task : task) -> if task.number = number then { task with claim } else task) t.tasks; last = Some lease }

let titled title = match String.trim title with "" -> Error Untitled | title -> Ok title

let written ~title t =
  Result.map
    (fun title ->
      let number = 1 + List.fold_left (fun top (task : task) -> max top task.number) 0 t.tasks in
      ({ t with tasks = t.tasks @ [ { number; title; claim = Open } ] }, number))
    (titled title)

let retitled number ~title t =
  Result.bind (titled title) (fun title ->
      Result.map
        (fun _ -> { t with tasks = List.map (fun (task : task) -> if task.number = number then { task with title } else task) t.tasks })
        (found number t))

let behind number ~seen ~current = if (seen : Lease.t) < current then Some (Stale { task = number; seen; current }) else None

let claimed number ~agent ~holds ~seen t =
  Result.bind (found number t) (fun (task : task) ->
      let lease = fresh t in
      let taken () = Ok (changed number (Held { agent; holds; lease }) lease t, lease) in
      match (task.claim, seen) with
      | Open, _ -> taken ()
      | Held held, Some seen -> (
          match (behind number ~seen ~current:held.lease, held.agent = agent && seen = held.lease) with
          | Some stale, _ -> Error stale
          | None, true -> taken ()
          | None, false -> Error (Held_by { task = number; agent = held.agent }))
      | Held held, None -> Error (Held_by { task = number; agent = held.agent }))

let given number ~agent ~seen t =
  Result.bind (found number t) (fun (task : task) ->
      let lease = fresh t in
      match (task.claim, seen) with
      | Open, _ -> Ok (changed number (Held { agent; holds = []; lease }) lease t, { task = number; from = None; before = None; lease })
      | Held held, Some seen -> (
          match (behind number ~seen ~current:held.lease, held.agent = agent || seen <> held.lease) with
          | Some stale, _ -> Error stale
          | None, true -> Error (Held_by { task = number; agent = held.agent })
          | None, false ->
              Ok (changed number (Held { held with agent; lease }) lease t, { task = number; from = Some held.agent; before = Some held.lease; lease }))
      | Held held, None -> Error (Held_by { task = number; agent = held.agent }))

let acting number ~agent ~lease t =
  Result.bind (found number t) (fun (task : task) ->
      match task.claim with
      | Open -> Error (Unknown_task number)
      | Held held -> (
          match (behind number ~seen:lease ~current:held.lease, held.agent = agent && lease = held.lease) with
          | Some stale, _ -> Error stale
          | None, true -> Ok { lease }
          | None, false -> Error (Held_by { task = number; agent = held.agent })))

let held_lease (held : held) = held.lease

let holder t name =
  List.find_map
    (fun (task : task) -> match task.claim with Held held when List.mem name held.holds -> Some (held.agent, held.lease) | Held _ | Open -> None)
    t.tasks
