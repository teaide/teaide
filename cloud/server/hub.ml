module Links = Map.Make (Int)
module Streams = Map.Make (String)
module Budgets = Map.Make (String)

type link = int

(** What a link does for its device. *)
type role = Dialing | Serving of { origin : Cloud_wire.Origin.t; candidates : Cloud_wire.Candidate.t list }

type joined = { member : Member.t; role : role }
type stream = { id : Cloud_wire.Stream.Id.t; opener : link; answerer : link }
type action = Send of { link : link; message : Cloud_wire.Link.Down.t } | Drop of link

type t = {
  budget : Limit.budget;
  next : link;
  links : joined Links.t;
  streams : stream Streams.t;
  buckets : Limit.t Budgets.t;
}

let empty budget = { budget; next = 0; links = Links.empty; streams = Streams.empty; buckets = Budgets.empty }
let same_account (left : Member.t) (right : Member.t) = Cloud_wire.Account.Id.equal left.account right.account

let presence t (member : Member.t) =
  let peers =
    Links.fold
      (fun _ joined peers ->
        match joined.role with
        | Serving { origin; candidates } when same_account joined.member member ->
            let device = joined.member.device in
            { Cloud_wire.Peer.device; origin; candidates }
            :: List.filter (fun (peer : Cloud_wire.Peer.t) -> not (Cloud_wire.Device.Id.equal peer.device.id device.id)) peers
        | Serving _ | Dialing -> peers)
      t.links []
  in
  Links.fold
    (fun link joined actions ->
      match same_account joined.member member with
      | true ->
          Send
            {
              link;
              message =
                Presence
                  (List.filter (fun (peer : Cloud_wire.Peer.t) -> not (Cloud_wire.Device.Id.equal peer.device.id joined.member.device.id)) (List.rev peers));
            }
          :: actions
      | false -> actions)
    t.links []

let join t member =
  let link = t.next in
  let t = { t with next = link + 1; links = Links.add link { member; role = Dialing } t.links } in
  (t, link, List.filter (function Send { link = told; _ } -> told = link | Drop _ -> false) (presence t member))

let other stream link = match stream.opener = link with true -> stream.answerer | false -> stream.opener

let depart t leaving =
  let gone link = List.mem_assoc link leaving in
  let t = { t with links = Links.filter (fun link _ -> not (gone link)) t.links } in
  let t, closed =
    Streams.fold
      (fun key stream (t, actions) ->
        let without = { t with streams = Streams.remove key t.streams } in
        match (gone stream.opener, gone stream.answerer) with
        | false, false -> (t, actions)
        | true, true -> (without, actions)
        | true, false -> (without, Send { link = stream.answerer; message = Closed { stream = stream.id } } :: actions)
        | false, true -> (without, Send { link = stream.opener; message = Closed { stream = stream.id } } :: actions))
      t.streams (t, [])
  in
  let served = List.find_map (fun (_, joined) -> match joined.role with Serving _ -> Some joined.member | Dialing -> None) leaving in
  (t, closed @ Option.fold ~none:[] ~some:(presence t) served)

let streams t = Streams.cardinal t.streams
let leave t link = Option.fold ~none:(t, []) ~some:(fun joined -> depart t [ (link, joined) ]) (Links.find_opt link t.links)

let revoked t device =
  let leaving = Links.bindings (Links.filter (fun _ joined -> Cloud_wire.Device.Id.equal joined.member.device.id device) t.links) in
  let t, actions = depart t leaving in
  (t, List.map (fun (link, _) -> Drop link) leaving @ actions)

let hear t ~now link message =
  match Links.find_opt link t.links with
  | None -> (t, [])
  | Some joined -> (
      let refuse problem = Send { link; message = Refused problem } in
      let account = Cloud_wire.Account.Id.to_string joined.member.account in
      let cost = match message with Cloud_wire.Link.Up.Frame { data; _ } -> 256. +. float_of_int (String.length data) | Serve _ | Open _ | Close _ -> 256. in
      let bucket = Option.value (Budgets.find_opt account t.buckets) ~default:(Limit.full t.budget ~now) in
      match (Limit.take t.budget bucket ~now ~cost, message) with
      | Short { retry_after }, Frame { stream; _ } ->
          let key = Cloud_wire.Stream.Id.to_string stream in
          let closing =
            Option.fold ~none:[]
              ~some:(fun found -> List.map (fun told -> Send { link = told; message = Closed { stream } }) [ found.opener; found.answerer ])
              (Streams.find_opt key t.streams)
          in
          ({ t with streams = Streams.remove key t.streams }, refuse (Rate_limited { retry_after = Duration.to_seconds retry_after }) :: closing)
      | Short { retry_after }, (Serve _ | Open _ | Close _) -> (t, [ refuse (Rate_limited { retry_after = Duration.to_seconds retry_after }) ])
      | Taken bucket, message -> (
          let t = { t with buckets = Budgets.add account bucket t.buckets } in
          let ends stream = Option.bind (Streams.find_opt (Cloud_wire.Stream.Id.to_string stream) t.streams) (fun found -> match found.opener = link || found.answerer = link with true -> Some found | false -> None) in
          match message with
          | Serve { origin; candidates } ->
              let t = { t with links = Links.add link { joined with role = Serving { origin; candidates } } t.links } in
              (t, presence t joined.member)
          | Open { stream; peer } -> (
              let key = Cloud_wire.Stream.Id.to_string stream in
              let serving =
                Links.fold
                  (fun candidate other found ->
                    match other.role with
                    | Serving _ when same_account other.member joined.member && Cloud_wire.Device.Id.equal other.member.device.id peer -> Some candidate
                    | Serving _ | Dialing -> found)
                  t.links None
              in
              match (Streams.mem key t.streams, serving) with
              | true, _ -> (t, [ refuse (Stream_taken stream); Send { link; message = Closed { stream } } ])
              | false, None -> (t, [ refuse (Peer_offline peer); Send { link; message = Closed { stream } } ])
              | false, Some answerer ->
                  ( { t with streams = Streams.add key { id = stream; opener = link; answerer } t.streams },
                    [ Send { link = answerer; message = Opened { stream; peer = joined.member.device.id } } ] ))
          | Frame { stream; data } ->
              Option.fold ~none:(t, [ refuse (Stream_unknown stream) ])
                ~some:(fun found -> (t, [ Send { link = other found link; message = Frame { stream; data } } ]))
                (ends stream)
          | Close { stream } ->
              Option.fold ~none:(t, [])
                ~some:(fun found ->
                  ({ t with streams = Streams.remove (Cloud_wire.Stream.Id.to_string stream) t.streams }, [ Send { link = other found link; message = Closed { stream } } ]))
                (ends stream)))
