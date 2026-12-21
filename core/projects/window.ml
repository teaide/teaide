type listed = Protocol.chat_project * Protocol.chat_row list

(** Where the journal says a listed chat is now. *)
type standing = Here | Gone of string  (** It left for the project with this key. *)

(** A chat across projects: a thread is one wherever it is, a goal is its project's. *)
type identity = Thread of Protocol.conversation_id | Goal of string * Protocol.goal_id

let present places (project : Protocol.chat_project) rows =
  List.filter
    (fun (row : Protocol.chat_row) -> match Places.presence places { project = project.key; session = row.session } with Present -> true | Gone -> false)
    rows

let merged ~(this : Protocol.chat_project) ~own listed ~known places =
  let candidates =
    List.concat_map
      (fun ((project : Protocol.chat_project), rows) -> List.map (fun row -> (project, row)) (present places project rows))
      ((this, own) :: List.filter (fun ((project : Protocol.chat_project), _) -> project.key <> this.key) listed)
  in
  let identity ((project : Protocol.chat_project), (row : Protocol.chat_row)) =
    match row.session with Thread_session { conversation } -> Thread conversation | Goal_session { goal } -> Goal (project.key, goal)
  in
  let filing (project : Protocol.chat_project) (row : Protocol.chat_row) =
    List.find_map Fun.id [ Places.filing places { project = project.key; session = row.session }; row.filing ]
  in
  let standing ((project : Protocol.chat_project), (row : Protocol.chat_row)) =
    match (row.session, filing project row) with Thread_session _, Some (Filing_left { into }) -> Gone into | Goal_session _, _ | Thread_session _, (Some _ | None) -> Here
  in
  let arrived (row : Protocol.chat_row) into =
    Option.map
      (fun (project : Protocol.chat_project) ->
        let checkout =
          List.find_map Fun.id [ List.find_opt (fun (checkout : Protocol.checkout) -> checkout.kind = Main_folder) project.checkouts; List.nth_opt project.checkouts 0 ]
        in
        {
          row with
          place = Option.map (fun checkout : Protocol.chat_location -> { project = project.key; name = project.name; kind = project.kind; checkout }) checkout;
          filing = Places.filing places { project = project.key; session = row.session };
        })
      (List.find_opt (fun (project : Protocol.chat_project) -> project.key = into) known)
  in
  let chosen candidate =
    let same = List.filter (fun other -> identity other = identity candidate) candidates in
    match List.find_opt (fun other -> standing other = Here) same with
    | Some (project, row) -> Some { row with filing = filing project row }
    | None ->
        let rec settled (row : Protocol.chat_row) into seen =
          match Places.filing places { project = into; session = row.session } with
          | Some (Filing_left { into = next }) ->
              if List.mem next seen then None else settled row next (next :: seen)
          | Some _ | None -> arrived row into
        in
        List.find_map (fun ((_, row) as other) -> match standing other with Gone into -> settled row into [ into ] | Here -> None) same
  in
  let firsts =
    List.fold_left (fun kept candidate -> if List.exists (fun seen -> identity seen = identity candidate) kept then kept else kept @ [ candidate ]) [] candidates
  in
  List.filter_map chosen firsts

let projects listed known =
  List.fold_left
    (fun kept ((project : Protocol.chat_project), rows) ->
      match (rows, List.exists (fun (other : Protocol.chat_project) -> other.key = project.key) kept) with
      | _ :: _, false -> kept @ [ project ]
      | [], _ | _, true -> kept)
    known listed
