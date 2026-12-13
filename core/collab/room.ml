type hand = Writes | Reads
type sight = Everyone | Through of (Yojson.Safe.t -> Yojson.Safe.t option)
type peer = { socket : Socket.t; person : Person.t; number : int; hand : hand; sight : sight }

type t = {
  store : Store.t;
  mutable peers : peer list;
  states : (int, Awareness.entry * int) Hashtbl.t;
  mutable joined : int;
}

type refusal = Stale | Unshareable
type left = Occupied | Deserted
type presence = { person : Person.t; here : Yojson.Safe.t }

let open_ ~dir doc =
  Result.bind (Store.open_ ~dir doc) (fun store ->
      let seeded =
        match (doc, Store.updates store) with
        | Doc.File { path; version }, [] -> (
            match Workspace.read path with
            | Workspace.Text { text; version = current } when current = version -> (
                let lines =
                  match String.split_on_char '\r' text with
                  | first :: rest ->
                      String.concat "\n"
                        (first
                        :: List.map
                             (fun part ->
                               if String.starts_with ~prefix:"\n" part then String.sub part 1 (String.length part - 1)
                               else part)
                             rest)
                  | [] -> text
                in
                match
                  Update.seed ~client:(int_of_string ("0x" ^ String.sub (Doc.key doc) 0 7)) ~root:"text" lines
                with
                | Update.Nothing -> Ok ()
                | Update.Changes update -> Store.append store update)
            | Workspace.Text _ -> Error (`Room Stale)
            | Workspace.Binary | Workspace.Too_large _ -> Error (`Room Unshareable)
            | exception Unix.Unix_error _ -> Error (`Room Stale))
        | Doc.File _, _ :: _ | Doc.Session, _ -> Ok ()
      in
      Result.map (fun () -> { store; peers = []; states = Hashtbl.create 8; joined = 0 }) seeded)

let message kind build =
  let out = Encoder.create () in
  Encoder.varuint out kind;
  build out;
  Socket.Binary (Encoder.contents out)

let sync step bytes =
  message 0 (fun out ->
      Encoder.varuint out step;
      Encoder.var_bytes out bytes)

let awareness entries = message 1 (fun out -> Encoder.var_bytes out (Awareness.encode entries))
let deliver peer message = Lwt.catch (fun () -> Socket.send peer.socket message) (fun _ -> Lwt.return_unit)

let broadcast peers message =
  List.iter (fun peer -> Lwt.async (fun () -> deliver peer message)) peers

let seen viewer ~owner (entry : Awareness.entry) =
  match (viewer.sight, entry.presence) with
  | Everyone, _ | Through _, Awareness.Gone -> entry
  | Through _, Awareness.Present _ when owner = viewer.number -> entry
  | Through lens, Awareness.Present state -> Option.fold ~none:{ entry with presence = Awareness.Gone } ~some:(fun _ -> entry) (lens state)

let present t viewer =
  Hashtbl.fold
    (fun _ ((entry : Awareness.entry), owner) found ->
      match entry.presence with Awareness.Present _ -> seen viewer ~owner entry :: found | Awareness.Gone -> found)
    t.states []

let join t person socket hand sight =
  t.joined <- t.joined + 1;
  let peer = { socket; person; number = t.joined; hand; sight } in
  t.peers <- peer :: t.peers;
  Lwt.bind
    (deliver peer (sync 0 (State_vector.encode (Store.state_vector t.store))))
    (fun () ->
      Lwt.map (fun () -> peer)
        (match present t peer with [] -> Lwt.return_unit | entries -> deliver peer (awareness entries)))

let receive t peer bytes =
  let read cursor =
    match Decoder.varuint cursor with
    | 0 -> (
        match Decoder.varuint cursor with
        | 0 ->
            ignore (Decoder.var_bytes cursor);
            `Asked
        | 1 | 2 -> `Changed (Update.of_wire (Decoder.var_bytes cursor))
        | step -> Decoder.unknown step)
    | 1 -> `Aware (Decoder.var_bytes cursor)
    | 3 -> `Queried
    | kind -> Decoder.unknown kind
  in
  match Decoder.run bytes read with
  | Error (`Decoder _) | Ok (`Changed Update.Nothing) -> Lwt.return_unit
  | Ok `Asked ->
      Lwt.bind
        (Lwt_list.iter_s (fun update -> deliver peer (sync 2 (Update.to_string update))) (Store.updates t.store))
        (fun () -> deliver peer (sync 1 "\000\000"))
  | Ok (`Changed (Update.Changes update)) ->
      (match peer.hand with
      | Reads -> ()
      | Writes ->
      Result.iter
        (fun () ->
          broadcast
            (List.filter (fun other -> other.number <> peer.number) t.peers)
            (sync 2 (Update.to_string update)))
        (Store.append t.store update));
      Lwt.return_unit
  | Ok (`Aware bytes) ->
      Result.iter
        (fun entries ->
          match
            List.filter_map
              (fun (entry : Awareness.entry) ->
                match Hashtbl.find_opt t.states entry.client with
                | Some (_, owner) when owner <> peer.number -> None
                | Some _ | None ->
                    let stamped = Awareness.stamp peer.person entry in
                    Hashtbl.replace t.states entry.client (stamped, peer.number);
                    Some stamped)
              entries
          with
          | [] -> ()
          | accepted -> List.iter (fun viewer -> Lwt.async (fun () -> deliver viewer (awareness (List.map (seen viewer ~owner:peer.number) accepted)))) t.peers)
        (Awareness.decode bytes);
      Lwt.return_unit
  | Ok `Queried -> deliver peer (awareness (present t peer))

let leave t peer =
  t.peers <- List.filter (fun other -> other.number <> peer.number) t.peers;
  let departed =
    Hashtbl.fold
      (fun _ ((entry : Awareness.entry), owner) found ->
        if owner = peer.number then { entry with clock = entry.clock + 1; presence = Awareness.Gone } :: found
        else found)
      t.states []
  in
  List.iter (fun (entry : Awareness.entry) -> Hashtbl.remove t.states entry.client) departed;
  (match departed with [] -> () | entries -> broadcast t.peers (awareness entries));
  match t.peers with [] -> Deserted | _ :: _ -> Occupied

let present_people t =
  List.filter_map
    (fun ((entry : Awareness.entry), number) ->
      match entry.presence with
      | Awareness.Gone -> None
      | Awareness.Present state ->
          Option.map
            (fun (peer : peer) : presence -> { person = peer.person; here = Yojson.Safe.Util.member "here" (match state with `Assoc _ -> state | _ -> `Assoc []) })
            (List.find_opt (fun (peer : peer) -> peer.number = number) t.peers))
    (List.of_seq (Hashtbl.to_seq_values t.states))

let close t = Store.close t.store
