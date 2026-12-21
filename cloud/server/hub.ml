module Links = Map.Make (Int)
module Streams = Map.Make (String)
module Budgets = Map.Make (String)
module Servers = Map.Make (String)

type link = int

(** What a link does for its device. *)
type role = Dialing | Serving of { origin : Cloud_wire.Origin.t; candidates : Cloud_wire.Candidate.t list; doors : Cloud_wire.Door.t list }

type party = Device of Member.t | Guest of { host : Member.t; visit : Cloud_wire.Door.visit; expires : float }
type joined = { party : party; role : role }
type stream = { id : Cloud_wire.Stream.Id.t; opener : link; answerer : link }
type action = Send of { link : link; message : Cloud_wire.Link.Down.t } | Drop of link

type t = {
  budget : Limit.budget;
  next : link;
  links : joined Links.t;
  streams : stream Streams.t;
  buckets : Limit.t Budgets.t;
  visits : Limit.t Links.t;  (** Each guest's own bucket: a guest's streams never spend its host's account. *)
  held : int Links.t;  (** How many streams each guest has opened and not yet closed. *)
  servers : link list Servers.t;  (** Each device's serving links, most recent first. *)
}

(** How many guests share a door, and how many streams each holds at once. *)
type bounds = { at_a_door : int; per_guest : int }

let bounds = { at_a_door = 4; per_guest = 32 }
let empty budget =
  { budget; next = 0; links = Links.empty; streams = Streams.empty; buckets = Budgets.empty; visits = Links.empty; held = Links.empty; servers = Servers.empty }

let same_account (left : Member.t) (right : Member.t) = Cloud_wire.Account.Id.equal left.account right.account
let device joined = match joined.party with Device member -> Some member | Guest _ -> None

let presence t (member : Member.t) =
  let peers =
    Links.fold
      (fun _ joined peers ->
        match (joined.role, device joined) with
        | Serving { origin; candidates; _ }, Some serving when same_account serving member ->
            let device = serving.device in
            { Cloud_wire.Peer.device; origin; candidates }
            :: List.filter (fun (peer : Cloud_wire.Peer.t) -> not (Cloud_wire.Device.Id.equal peer.device.id device.id)) peers
        | Serving _, (Some _ | None) | Dialing, (Some _ | None) -> peers)
      t.links []
  in
  Links.fold
    (fun link joined actions ->
      match device joined with
      | Some told when same_account told member ->
          Send
            { link; message = Presence (List.filter (fun (peer : Cloud_wire.Peer.t) -> not (Cloud_wire.Device.Id.equal peer.device.id told.device.id)) (List.rev peers)) }
          :: actions
      | Some _ | None -> actions)
    t.links []

let join t member =
  let link = t.next in
  let t = { t with next = link + 1; links = Links.add link { party = Device member; role = Dialing } t.links } in
  (t, link, List.filter (function Send { link = told; _ } -> told = link | Drop _ -> false) (presence t member))

let offered t (visit : Cloud_wire.Door.visit) =
  Option.fold ~none:[]
    ~some:(List.filter_map (fun link ->
         Option.bind (Links.find_opt link t.links) (fun joined ->
             match (joined.role, device joined) with
             | Serving { doors; _ }, Some host ->
                 Option.map (fun door -> (link, host, door)) (List.find_opt (fun (door : Cloud_wire.Door.t) -> door.id = visit.door) doors)
             | Serving _, None | Dialing, (Some _ | None) -> None)))
    (Servers.find_opt (Cloud_wire.Device.Id.to_string visit.host) t.servers)

let served ~now (visit : Cloud_wire.Door.visit) =
  List.find_map (fun (link, host, door) ->
      Option.map (fun live -> (link, host, live)) (Option.bind (Cloud_wire.Door.live ~now door) (fun live -> Cloud_seal.Invited.unlocks live visit.key)))

let visit t ~now visit =
  let through =
    Links.cardinal
      (Links.filter
         (fun _ joined ->
           match joined.party with
           | Guest { visit = other; _ } ->
               Cloud_wire.Device.Id.equal other.host visit.Cloud_wire.Door.host && String.equal (other.door :> string) (visit.door :> string)
           | Device _ -> false)
         t.links)
  in
  match through < bounds.at_a_door with
  | true ->
      Option.map
        (fun (_, host, (door : Cloud_wire.Door.t)) ->
          let link = t.next and party = Guest { host; visit; expires = door.expires } in
          ({ t with next = link + 1; links = Links.add link { party; role = Dialing } t.links }, link, party))
        (served ~now visit (offered t visit))
  | false -> None

let other stream link = match stream.opener = link with true -> stream.answerer | false -> stream.opener

let tally t opener step =
  match Links.find_opt opener t.links with
  | Some { party = Guest _; _ } -> { t with held = Links.update opener (fun held -> Some (Option.value held ~default:0 + step)) t.held }
  | Some { party = Device _; _ } | None -> t

let depart t leaving =
  let gone link = List.mem_assoc link leaving in
  let t =
    {
      t with
      links = Links.filter (fun link _ -> not (gone link)) t.links;
      visits = Links.filter (fun link _ -> not (gone link)) t.visits;
      held = Links.filter (fun link _ -> not (gone link)) t.held;
      servers = Servers.filter_map (fun _ links -> match List.filter (fun link -> not (gone link)) links with [] -> None | live -> Some live) t.servers;
    }
  in
  let t, closed =
    Streams.fold
      (fun key stream (t, actions) ->
        let without = tally { t with streams = Streams.remove key t.streams } stream.opener (-1) in
        match (gone stream.opener, gone stream.answerer) with
        | false, false -> (t, actions)
        | true, true -> (without, actions)
        | true, false -> (without, Send { link = stream.answerer; message = Closed { stream = stream.id } } :: actions)
        | false, true -> (without, Send { link = stream.opener; message = Closed { stream = stream.id } } :: actions))
      t.streams (t, [])
  in
  let served = List.find_map (fun (_, joined) -> match (joined.role, device joined) with Serving _, Some member -> Some member | Serving _, None | Dialing, _ -> None) leaving in
  (t, closed @ Option.fold ~none:[] ~some:(presence t) served)

let streams t = Streams.cardinal t.streams
let leave t link = Option.fold ~none:(t, []) ~some:(fun joined -> depart t [ (link, joined) ]) (Links.find_opt link t.links)

let shut t leaving =
  let t, actions = depart t leaving in
  ( t,
    List.concat_map
      (fun (link, joined) -> match joined.party with Guest _ -> [ Send { link; message = Refused Door_closed }; Drop link ] | Device _ -> [ Drop link ])
      leaving
    @ actions )

let revoked t device =
  shut t
    (Links.bindings
       (Links.filter
          (fun _ joined ->
            match joined.party with
            | Device member -> Cloud_wire.Device.Id.equal member.device.id device
            | Guest { visit; _ } -> Cloud_wire.Device.Id.equal visit.host device)
          t.links))

let closed t ~now link =
  Option.bind (Links.find_opt link t.links) (fun joined ->
      match joined.party with
      | Guest { visit; expires; _ } -> (
          match offered t visit with
          | [] -> if now >= expires then Some (link, joined) else None
          | advertised -> if Option.is_none (served ~now visit advertised) then Some (link, joined) else None)
      | Device _ -> None)

let hear t ~now link message =
  match (Links.find_opt link t.links, closed t ~now link) with
  | None, _ -> (t, [])
  | Some _, Some ended -> shut t [ ended ]
  | Some joined, None -> (
      let refuse problem = Send { link; message = Refused problem } in
      let cost = match message with Cloud_wire.Link.Up.Frame { data; _ } -> 256. +. float_of_int (String.length data) | Serve _ | Open _ | Close _ -> 256. in
      let held stream = Option.bind (Streams.find_opt (Cloud_wire.Stream.Id.to_string stream) t.streams) (fun found -> match found.opener = link || found.answerer = link with true -> Some found | false -> None) in
      let guest_end stream =
        Option.bind (held stream) (fun found ->
            let far = other found link in
            match Links.find_opt far t.links with Some { party = Guest _; _ } -> Some far | Some { party = Device _; _ } | None -> None)
      in
      let account (member : Member.t) = `Account (Cloud_wire.Account.Id.to_string member.account) in
      let payer =
        match (message, joined.party) with
        | (Serve _ | Open _ | Frame _ | Close _), Guest _ -> `Visit link
        | (Frame { stream; _ } | Close { stream }), Device member -> Option.fold (guest_end stream) ~none:(account member) ~some:(fun guest -> `Visit guest)
        | (Serve _ | Open _), Device member -> account member
      in
      let charged budget bucket kept =
        match Limit.take budget (Option.value bucket ~default:(Limit.full budget ~now)) ~now ~cost with
        | Taken bucket -> `Paid (kept bucket)
        | Short { retry_after } -> `Short retry_after
      in
      let paid =
        match payer with
        | `Account key -> charged t.budget (Budgets.find_opt key t.buckets) (fun bucket -> { t with buckets = Budgets.add key bucket t.buckets })
        | `Visit guest ->
            charged
              { Limit.rate = t.budget.rate /. float_of_int bounds.at_a_door; burst = t.budget.burst /. float_of_int bounds.at_a_door }
              (Links.find_opt guest t.visits)
              (fun bucket -> { t with visits = Links.add guest bucket t.visits })
      in
      match (paid, message) with
      | `Short retry_after, Frame { stream; _ } ->
          let key = Cloud_wire.Stream.Id.to_string stream in
          Option.fold ~none:(t, [ refuse (Rate_limited { retry_after = Duration.to_seconds retry_after }) ])
            ~some:(fun found ->
              ( tally { t with streams = Streams.remove key t.streams } found.opener (-1),
                refuse (Rate_limited { retry_after = Duration.to_seconds retry_after })
                :: List.map (fun told -> Send { link = told; message = Closed { stream } }) [ found.opener; found.answerer ] ))
            (held stream)
      | `Short retry_after, (Serve _ | Open _ | Close _) -> (t, [ refuse (Rate_limited { retry_after = Duration.to_seconds retry_after }) ])
      | `Paid t, message -> (
          let opened stream answerer told =
            let key = Cloud_wire.Stream.Id.to_string stream in
            match (Streams.mem key t.streams, answerer) with
            | true, _ -> (t, [ refuse (Stream_taken stream); Send { link; message = Closed { stream } } ])
            | false, None -> (t, [ refuse (Peer_offline told); Send { link; message = Closed { stream } } ])
            | false, Some (answerer, message) -> (tally { t with streams = Streams.add key { id = stream; opener = link; answerer } t.streams } link 1, [ Send { link = answerer; message } ])
          in
          match (message, joined.party) with
          | Serve { origin; candidates; doors }, Device member ->
              let previous = match joined.role with Serving { doors; _ } -> doors | Dialing -> [] in
              let t =
                {
                  t with
                  links = Links.add link { joined with role = Serving { origin; candidates; doors } } t.links;
                  servers =
                    Servers.update (Cloud_wire.Device.Id.to_string member.device.id)
                      (fun links -> Some (link :: List.filter (( <> ) link) (Option.value ~default:[] links)))
                      t.servers;
                }
              in
              let closing =
                Links.bindings
                  (Links.filter
                     (fun _ other ->
                       match other.party with
                       | Guest { visit; _ } when Cloud_wire.Device.Id.equal visit.host member.device.id ->
                           List.exists (fun (door : Cloud_wire.Door.t) -> door.id = visit.door && Option.is_some (Cloud_seal.Invited.unlocks door visit.key)) previous
                           && Option.is_none (served ~now visit (offered t visit))
                       | Guest _ | Device _ -> false)
                     t.links)
              in
              let t, shutting = shut t closing in
              (t, presence t member @ shutting)
          | Serve _, Guest _ -> (t, [ refuse (Malformed { at = "kind"; expected = "open, frame or close: a guest serves no core" }) ])
          | Open { stream; peer }, Device member ->
              let serving =
                Links.fold
                  (fun candidate other found ->
                    match (other.role, device other) with
                    | Serving _, Some answering when same_account answering member && Cloud_wire.Device.Id.equal answering.device.id peer ->
                        Some (candidate, Cloud_wire.Link.Down.Opened { stream; peer = member.device.id })
                    | Serving _, (Some _ | None) | Dialing, (Some _ | None) -> found)
                  t.links None
              in
              opened stream serving peer
          | Open { stream; peer }, Guest { visit; _ } -> (
              match Option.value (Links.find_opt link t.held) ~default:0 < bounds.per_guest with
              | true ->
                  let serving =
                    match Cloud_wire.Device.Id.equal peer visit.host with
                    | true -> Option.map (fun (answerer, _, (door : Cloud_wire.Door.t)) -> (answerer, Cloud_wire.Link.Down.Visited { stream; door = door.id })) (served ~now visit (offered t visit))
                    | false -> None
                  in
                  opened stream serving peer
              | false -> (t, [ refuse Streams_full; Send { link; message = Closed { stream } } ]))
          | Frame { stream; data }, (Device _ | Guest _) ->
              Option.fold ~none:(t, [ refuse (Stream_unknown stream) ])
                ~some:(fun found ->
                  let receiver = other found link in
                  Option.fold (closed t ~now receiver)
                    ~none:(t, [ Send { link = receiver; message = Frame { stream; data } } ])
                    ~some:(fun ended -> shut t [ ended ]))
                (held stream)
          | Close { stream }, (Device _ | Guest _) ->
              Option.fold ~none:(t, [])
                ~some:(fun found ->
                  ( tally { t with streams = Streams.remove (Cloud_wire.Stream.Id.to_string stream) t.streams } found.opener (-1),
                    [ Send { link = other found link; message = Closed { stream } } ] ))
                (held stream)))
