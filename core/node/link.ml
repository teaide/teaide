type 'response state = Down of { attempt : int } | Dialing of { attempt : int } | Up | Closed of 'response

type ('request, 'response) action =
  | Transmit of { id : int; request : 'request }
  | Deliver of { id : int; response : 'response }
  | Dial of { attempt : int; after : Duration.t }

type 'response event = Dialed | Opened | Dropped | Answered of { id : int; response : 'response } | Abandoned of 'response
type ('request, 'response) t = { session : string; state : 'response state; next : int; pending : (int * 'request) list }

let create ~session = ({ session; state = Down { attempt = 0 }; next = 1; pending = [] }, [ Dial { attempt = 0; after = Duration.zero } ])

let standing held ~session =
  match held with Some ({ state = Down _ | Dialing _ | Up; _ } as t) -> (t, []) | Some { state = Closed _; _ } | None -> create ~session:(session ())

let ask t request =
  let id = t.next in
  let t = { t with next = id + 1 } in
  match t.state with
  | Closed response -> (t, id, [ Deliver { id; response } ])
  | Up -> ({ t with pending = t.pending @ [ (id, request) ] }, id, [ Transmit { id; request } ])
  | Down _ | Dialing _ -> ({ t with pending = t.pending @ [ (id, request) ] }, id, [])

let step t event =
  let backoff attempt = Duration.of_seconds (Float.min 10. (0.25 *. (2. ** float_of_int (max 0 (attempt - 1))))) in
  let retry attempt = ({ t with state = Down { attempt } }, [ Dial { attempt; after = backoff attempt } ]) in
  match (t.state, event) with
  | Closed _, _ -> (t, [])
  | Down { attempt }, Dialed -> ({ t with state = Dialing { attempt } }, [])
  | (Down _ | Dialing _), Opened -> ({ t with state = Up }, List.map (fun (id, request) -> Transmit { id; request }) t.pending)
  | Up, Dropped -> retry 1
  | Dialing { attempt }, Dropped -> retry (attempt + 1)
  | _, Answered { id; response } ->
      Option.fold ~none:(t, [])
        ~some:(fun _ -> ({ t with pending = List.remove_assoc id t.pending }, [ Deliver { id; response } ]))
        (List.assoc_opt id t.pending)
  | _, Abandoned response -> ({ t with state = Closed response; pending = [] }, List.map (fun (id, _) -> Deliver { id; response }) t.pending)
  | (Dialing _ | Up), Dialed | Up, Opened | Down _, Dropped -> (t, [])

let state t = t.state
let pending t = List.map fst t.pending
let session t = t.session
