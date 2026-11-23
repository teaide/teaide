type carry = {
  accept : Review.Item.t -> (unit, Protocol.problem) result Lwt.t;
  ask_changes : Review.Item.t -> note:string -> (unit, Protocol.problem) result Lwt.t;
}

type t = { log : Log.t; session : Protocol.session_id; carry : carry; mutable clock : Chat.Stamp.t; lock : Lwt_mutex.t }

let stamp_to_string (stamp : Chat.Stamp.t) = Printf.sprintf "%d.%d" stamp.time stamp.count

let stamp_of_string text =
  match String.split_on_char '.' text with
  | [ time; count ] -> Option.bind (int_of_string_opt time) (fun time -> Option.bind (int_of_string_opt count) (fun count -> Chat.Stamp.make ~time ~count))
  | _ -> None

let rulings log =
  List.filter_map
    (fun (event : Protocol.event) ->
      match event.body with
      | Review_ruled { item; by; name; role; verdict; stamp } ->
          Option.bind (Result.to_option (Handle.of_string by)) (fun by ->
              Option.map
                (fun stamp ->
                  {
                    Review.item = Review.Item.of_protocol item;
                    by;
                    name;
                    role = Role.of_protocol role;
                    verdict = (match verdict with Verdict_approve -> Review.Approve | Verdict_changes { note } -> Ask_changes note);
                    stamp;
                  })
                (stamp_of_string stamp))
      | _ -> None)
    (Log.since log 0)

let review log = Review.of_list (rulings log)

let create log ~session carry =
  { log; session; carry; clock = List.fold_left (fun clock (ruling : Review.ruling) -> Chat.Stamp.later clock ruling.stamp) Chat.Stamp.zero (rulings log); lock = Lwt_mutex.create () }

let opened t (item : Review.Item.t) =
  let events = Log.since t.log 0 in
  let found opens closes =
    List.fold_left
      (fun state (event : Protocol.event) -> match (opens event.body, closes event.body) with true, _ -> `Open | _, true -> `Closed | false, false -> state)
      `Missing events
  in
  match item with
  | Diff diff -> (
      match
        found
          (function Protocol.Diff_staged staged -> staged.diff = diff | _ -> false)
          (function Protocol.Diff_accepted settled -> settled.diff = diff | Diff_returned settled -> settled.diff = diff | _ -> false)
      with
      | `Open -> Ok ()
      | `Closed -> Error (Protocol.Diff_settled { diff })
      | `Missing -> Error (Protocol.Diff_not_found { diff }))
  | Layer proposal -> (
      match
        found
          (function Protocol.Layer_proposed proposed -> proposed.proposal = proposal | _ -> false)
          (function Protocol.Layer_accepted settled -> settled.proposal = proposal | Layer_declined settled -> settled.proposal = proposal | _ -> false)
      with
      | `Open -> Ok ()
      | `Closed -> Error (Protocol.Proposal_settled { proposal })
      | `Missing -> Error (Protocol.Proposal_not_found { proposal }))
  | Access access -> (
      match
        found
          (function Protocol.Access_asked asked -> asked.access = access | _ -> false)
          (function Protocol.Access_granted settled -> settled.access = access | Access_denied settled -> settled.access = access | _ -> false)
      with
      | `Open -> Ok ()
      | `Closed -> Error (Protocol.Access_settled { access })
      | `Missing -> Error (Protocol.Access_not_found { access }))
  | Pull { pull; _ } -> (
      match
        found
          (function Protocol.Pull_landed landed -> landed.snapshot.pull = pull | _ -> false)
          (function Protocol.Pull_ended ended -> ended.pull = pull | _ -> false)
      with
      | `Open -> Ok ()
      | `Closed -> Error (Protocol.Pull_settled { pull })
      | `Missing -> Error (Protocol.Pull_not_found { pull }))

let rule t (permit : Permit.t) ~need ~owns item verdict =
  match permit with
  | { right = Rule; member } ->
      Lwt_mutex.with_lock t.lock (fun () ->
          let known = review t.log in
          let before = Policy.stand need ~owns (Review.rulings known item) in
          match opened t item with
          | Error problem -> Lwt.return_error problem
          | Ok () when List.exists (fun (ruling : Review.ruling) -> Handle.compare ruling.by member.profile.handle = 0 && ruling.verdict = verdict) (Review.rulings known item) ->
              Lwt.return_error (Protocol.Already_ruled { item = Review.Item.to_protocol item })
          | Ok () -> (
              t.clock <- Chat.Stamp.next t.clock ~now:(int_of_float (Unix.gettimeofday () *. 1000.));
              let ruling = { Review.item; by = member.profile.handle; name = member.profile.name; role = member.role; verdict; stamp = t.clock } in
              ignore
                (Log.append t.log ~session:t.session
                   (Review_ruled
                      {
                        item = Review.Item.to_protocol item;
                        by = Handle.to_string ruling.by;
                        name = ruling.name;
                        role = Role.to_protocol ruling.role;
                        verdict = (match verdict with Approve -> Verdict_approve | Ask_changes note -> Verdict_changes { note });
                        stamp = stamp_to_string ruling.stamp;
                      }));
              let after = Policy.stand need ~owns (Review.rulings (Review.add known ruling) item) in
              if after <> before then ignore (Log.append t.log ~session:t.session (Review_stood { item = Review.Item.to_protocol item; standing = Policy.to_protocol after }));
              let carried =
                match (after, verdict) with
                | Approved _, _ -> t.carry.accept item
                | Changes_asked _, Ask_changes note -> t.carry.ask_changes item ~note
                | (Changes_asked _ | Waiting _), _ -> Lwt.return_ok ()
              in
              Lwt.map (Result.map (fun () -> after)) carried))
  | { right; member } -> Lwt.return_error (Protocol.Not_permitted { right = Right.to_string right; role = Role.to_protocol member.role })
