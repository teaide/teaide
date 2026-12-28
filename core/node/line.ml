type 'response state = Down of { attempt : int } | Dialing of { attempt : int } | Up of { channel : int } | Closed of 'response

type ('request, 'response) event =
  | Due
  | Failed of { channel : int }
  | Ready of { channel : int }
  | Finished of { channel : int }
  | Lost of { channel : int }
  | Answered of { channel : int; id : int; response : 'response }
  | Asked of 'request
  | Abandoned of 'response

type ('request, 'response) action =
  | Dial of { channel : int }
  | Dial_after of Duration.t
  | Transmit of { channel : int; id : int; request : 'request }
  | Deliver of { id : int; response : 'response }
  | Close of { channel : int }

type 'response stage =
  | Waiting of { attempt : int }
  | Joining of { attempt : int; channel : int }  (** Its channel is not open yet. *)
  | Joined of { attempt : int; channel : int }  (** Its channel is open, its dial not over. *)
  | Open of { channel : int }
  | Over of 'response

type ('request, 'response) t = { link : ('request, 'response) Link.t; stage : 'response stage; dialed : int; asked : int }

let follow t (link, actions) =
  List.fold_left
    (fun (t, told) (action : _ Link.action) ->
      match (action, t.stage) with
      | Dial { attempt; after }, _ -> ({ t with stage = Waiting { attempt } }, told @ [ Dial_after after ])
      | Deliver { id; response }, _ -> (t, told @ [ Deliver { id; response } ])
      | Transmit { id; request }, Open { channel } -> (t, told @ [ Transmit { channel; id; request } ])
      | Transmit _, (Waiting _ | Joining _ | Joined _ | Over _) -> (t, told))
    ({ t with link }, []) actions

let create ~session =
  let link, actions = Link.create ~session in
  follow { link; stage = Waiting { attempt = 0 }; dialed = 0; asked = 0 } (link, actions)

let standing held ~session =
  match (held, Link.standing (Option.map (fun t -> t.link) held) ~session) with
  | Some t, (_, []) -> (t, [])
  | (Some _ | None), (link, actions) -> follow { link; stage = Waiting { attempt = 0 }; dialed = 0; asked = 0 } (link, actions)

let step t event =
  match (t.stage, event) with
  | _, Asked request ->
      let link, asked, actions = Link.ask t.link request in
      follow { t with asked } (link, actions)
  | Waiting { attempt }, Due ->
      let channel = t.dialed + 1 in
      let t, told = follow { t with stage = Joining { attempt; channel }; dialed = channel } (Link.step t.link Dialed) in
      (t, told @ [ Dial { channel } ])
  | Joining { attempt; channel }, Ready ready when ready.channel = channel -> ({ t with stage = Joined { attempt; channel } }, [])
  | Joined { channel; _ }, Finished dial when dial.channel = channel -> follow { t with stage = Open { channel } } (Link.step t.link Opened)
  | Joining { channel; _ }, Failed dial when dial.channel = channel -> follow t (Link.step t.link Dropped)
  | Joined { channel; _ }, Failed dial when dial.channel = channel ->
      let t, told = follow t (Link.step t.link Dropped) in
      (t, Close { channel } :: told)
  | (Joined { channel; _ } | Open { channel }), Lost lost when lost.channel = channel -> follow t (Link.step t.link Dropped)
  | (Joined { channel; _ } | Open { channel }), Answered answer when answer.channel = channel ->
      follow t (Link.step t.link (Answered { id = answer.id; response = answer.response }))
  | (Waiting _ | Joining _), Abandoned response -> follow { t with stage = Over response } (Link.step t.link (Abandoned response))
  | (Joined { channel; _ } | Open { channel }), Abandoned response ->
      let t, told = follow { t with stage = Over response } (Link.step t.link (Abandoned response)) in
      (t, told @ [ Close { channel } ])
  | (Joined { channel; _ } | Open { channel }), Ready ready when ready.channel = channel -> (t, [])
  | (Waiting _ | Joining _ | Joined _ | Open _ | Over _), Ready { channel } -> (t, [ Close { channel } ])
  | (Joining _ | Joined _ | Open _ | Over _), Due
  | (Waiting _ | Joining _ | Joined _ | Open _ | Over _), (Failed _ | Finished _ | Lost _ | Answered _)
  | Over _, Abandoned _ ->
      (t, [])

let state t =
  match t.stage with
  | Waiting { attempt } -> Down { attempt }
  | Joining { attempt; _ } | Joined { attempt; _ } -> Dialing { attempt }
  | Open { channel } -> Up { channel }
  | Over response -> Closed response

let session t = Link.session t.link
let asked t = t.asked
