let unknown () = Error (`Cloud_wire { Decode.at = "kind"; expected = "a known link message" })

module Up = struct
  type t =
    | Serve of { origin : Origin.t; candidates : Candidate.t list }
    | Open of { stream : Stream.Id.t; peer : Device.Id.t }
    | Frame of { stream : Stream.Id.t; data : string }
    | Close of { stream : Stream.Id.t }

  let to_json = function
    | Serve { origin; candidates } ->
        `Assoc [ ("kind", `String "serve"); ("origin", Origin.to_json origin); ("candidates", `List (List.map Candidate.to_json candidates)) ]
    | Open { stream; peer } -> `Assoc [ ("kind", `String "open"); ("stream", Stream.Id.to_json stream); ("peer", Device.Id.to_json peer) ]
    | Frame { stream; data } -> `Assoc [ ("kind", `String "frame"); ("stream", Stream.Id.to_json stream); ("data", Decode.encoded data) ]
    | Close { stream } -> `Assoc [ ("kind", `String "close"); ("stream", Stream.Id.to_json stream) ]

  let of_json json =
    let ( let* ) = Result.bind in
    let* kind = Decode.string "kind" json in
    match kind with
    | "serve" ->
        let* origin = Origin.of_json "origin" json in
        let* candidates = Decode.list "candidates" Candidate.of_json json in
        Ok (Serve { origin; candidates })
    | "open" ->
        let* stream = Stream.Id.of_json "stream" json in
        let* peer = Device.Id.of_json "peer" json in
        Ok (Open { stream; peer })
    | "frame" ->
        let* stream = Stream.Id.of_json "stream" json in
        let* data = Decode.octets "data" json in
        Ok (Frame { stream; data })
    | "close" -> Result.map (fun stream -> Close { stream }) (Stream.Id.of_json "stream" json)
    | _ -> unknown ()

  let batch_to_json messages = `Assoc [ ("batch", `List (List.map to_json messages)) ]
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

  let to_json = function
    | Presence peers -> `Assoc [ ("kind", `String "presence"); ("peers", `List (List.map Peer.to_json peers)) ]
    | Opened { stream; peer } -> `Assoc [ ("kind", `String "opened"); ("stream", Stream.Id.to_json stream); ("peer", Device.Id.to_json peer) ]
    | Frame { stream; data } -> `Assoc [ ("kind", `String "frame"); ("stream", Stream.Id.to_json stream); ("data", Decode.encoded data) ]
    | Closed { stream } -> `Assoc [ ("kind", `String "closed"); ("stream", Stream.Id.to_json stream) ]
    | Refused problem -> `Assoc [ ("kind", `String "refused"); ("problem", Problem.to_json problem) ]
    | Taken -> `Assoc [ ("kind", `String "taken") ]

  let of_json json =
    let ( let* ) = Result.bind in
    let* kind = Decode.string "kind" json in
    match kind with
    | "presence" -> Result.map (fun peers -> Presence peers) (Decode.list "peers" Peer.of_json json)
    | "opened" ->
        let* stream = Stream.Id.of_json "stream" json in
        let* peer = Device.Id.of_json "peer" json in
        Ok (Opened { stream; peer })
    | "frame" ->
        let* stream = Stream.Id.of_json "stream" json in
        let* data = Decode.octets "data" json in
        Ok (Frame { stream; data })
    | "closed" -> Result.map (fun stream -> Closed { stream }) (Stream.Id.of_json "stream" json)
    | "refused" -> Result.map (fun problem -> Refused problem) (Result.bind (Decode.field "problem" json) Problem.of_json)
    | "taken" -> Ok Taken
    | _ -> unknown ()
end
