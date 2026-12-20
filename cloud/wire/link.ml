open Jsonkit.Primitives

type up_kind =
  | Serving [@name "serve"]
  | Opening [@name "open"]
  | Uploading [@name "frame"]
  | Closing [@name "close"]
[@@deriving json] [@@compact_variants]

type down_kind =
  | Present [@name "presence"]
  | Ready [@name "opened"]
  | Downloading [@name "frame"]
  | Done [@name "closed"]
  | Rejected [@name "refused"]
  | Received [@name "taken"]
[@@deriving json] [@@compact_variants]

type 'kind packet = {
  kind : 'kind;
  origin : string option; [@option] [@drop_default]
  candidates : Derived.Foreign.t list option; [@option] [@drop_default]
  stream : string option; [@option] [@drop_default]
  peer : string option; [@option] [@drop_default]
  data : Derived.Foreign.t option; [@option] [@drop_default]
  peers : Derived.Foreign.t list option; [@option] [@drop_default]
  problem : Derived.Foreign.t option; [@option] [@drop_default]
}
[@@deriving to_json]

let packet kind = { kind; origin = None; candidates = None; stream = None; peer = None; data = None; peers = None; problem = None }

type subprotocol = Link_v0 [@name "teaide.link.v0"] [@@deriving json] [@@compact_variants]

let offered words =
  match words with
  | [ protocol; session ] -> Option.map (fun Link_v0 -> session) (Derived.Word.read subprotocol_of_json protocol)
  | _ -> None

let chosen = Derived.Word.said subprotocol_to_json Link_v0

type batch = { batch : Derived.Foreign.t list } [@@deriving to_json]

let kind of_json json = Decode.parsed "kind" ~expected:"a known link message" (Derived.Word.read of_json) (Decode.string "kind" json)

module Up = struct
  type t =
    | Serve of { origin : Origin.t; candidates : Candidate.t list }
    | Open of { stream : Stream.Id.t; peer : Device.Id.t }
    | Frame of { stream : Stream.Id.t; data : string }
    | Close of { stream : Stream.Id.t }

  let to_json message =
    let wire =
      match message with
      | Serve { origin; candidates } ->
          let candidates = List.map (fun candidate -> Derived.Foreign.taken (Candidate.to_json candidate)) candidates in
          { (packet Serving) with origin = Some (Origin.to_string origin); candidates = Some candidates }
      | Open { stream; peer } -> { (packet Opening) with stream = Some (Stream.Id.to_string stream); peer = Some (Device.Id.to_string peer) }
      | Frame { stream; data } -> { (packet Uploading) with stream = Some (Stream.Id.to_string stream); data = Some (Derived.Foreign.taken (Decode.encoded data)) }
      | Close { stream } -> { (packet Closing) with stream = Some (Stream.Id.to_string stream) }
    in
    (packet_to_json up_kind_to_json wire :> Yojson.Safe.t)

  let said message =
    Derived.Word.said up_kind_to_json (match message with Serve _ -> Serving | Open _ -> Opening | Frame _ -> Uploading | Close _ -> Closing)

  let of_json json =
    let open Result.Syntax in
    let* kind = kind up_kind_of_json json in
    match kind with
    | Serving ->
        let* origin = Origin.of_json "origin" json in
        let* candidates = Decode.list "candidates" Candidate.of_json json in
        Ok (Serve { origin; candidates })
    | Opening ->
        let* stream = Stream.Id.of_json "stream" json in
        let* peer = Device.Id.of_json "peer" json in
        Ok (Open { stream; peer })
    | Uploading ->
        let* stream = Stream.Id.of_json "stream" json in
        let* data = Decode.octets "data" json in
        Ok (Frame { stream; data })
    | Closing -> Result.map (fun stream -> Close { stream }) (Stream.Id.of_json "stream" json)

  let batch_to_json messages =
    (batch_to_json { batch = List.map (fun message -> Derived.Foreign.taken (to_json message)) messages } :> Yojson.Safe.t)
  let batch_of_json json = Decode.list "batch" of_json json
end

module Down = struct
  type t =
    | Presence of Peer.t list
    | Opened of { stream : Stream.Id.t; peer : Device.Id.t }
    | Frame of { stream : Stream.Id.t; data : string }
    | Closed of { stream : Stream.Id.t }
    | Refused of Problem.t
    | Taken

  let to_json message =
    let wire =
      match message with
      | Presence peers -> { (packet Present) with peers = Some (List.map (fun peer -> Derived.Foreign.taken (Peer.to_json peer)) peers) }
      | Opened { stream; peer } -> { (packet Ready) with stream = Some (Stream.Id.to_string stream); peer = Some (Device.Id.to_string peer) }
      | Frame { stream; data } -> { (packet Downloading) with stream = Some (Stream.Id.to_string stream); data = Some (Derived.Foreign.taken (Decode.encoded data)) }
      | Closed { stream } -> { (packet Done) with stream = Some (Stream.Id.to_string stream) }
      | Refused problem -> { (packet Rejected) with problem = Some (Derived.Foreign.taken (Problem.to_json problem)) }
      | Taken -> packet Received
    in
    (packet_to_json down_kind_to_json wire :> Yojson.Safe.t)

  let of_json json =
    let open Result.Syntax in
    let* kind = kind down_kind_of_json json in
    match kind with
    | Present -> Result.map (fun peers -> Presence peers) (Decode.list "peers" Peer.of_json json)
    | Ready ->
        let* stream = Stream.Id.of_json "stream" json in
        let* peer = Device.Id.of_json "peer" json in
        Ok (Opened { stream; peer })
    | Downloading ->
        let* stream = Stream.Id.of_json "stream" json in
        let* data = Decode.octets "data" json in
        Ok (Frame { stream; data })
    | Done -> Result.map (fun stream -> Closed { stream }) (Stream.Id.of_json "stream" json)
    | Rejected -> Result.map (fun problem -> Refused problem) (Result.bind (Decode.field "problem" json) Problem.of_json)
    | Received -> Ok Taken
end
