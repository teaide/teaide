type t = {
  log : Log.t;
  project : Workspace.t;
  dir : string;
  remote : Origin.t option;
  people : People.t;
  threads : Threads.t;
  rooms : (string, Room.t) Hashtbl.t;
  conversations : conversations option;
  present : Room.presence list -> unit;  (** Told who is in the session's presence room whenever that may have changed. *)
}

and conversations = {
  command : Person.t -> Protocol.command -> (Protocol.reply option, Protocol.problem) result Lwt.t;
  recorded : int -> (int * Protocol.reply list) Lwt.t;
}

type settings = { owner : Person.Name.t; remote : Origin.t option }

type reach =
  | Whole
  | Held of {
      sight : unit -> Protocol.event -> Protocol.event option;
      replies : Protocol.reply -> Protocol.reply option;
      opens : Doc.t -> (Room.hand, Protocol.problem) result;
      lens : Yojson.Safe.t -> Yojson.Safe.t option;
    }

type door = {
  may : Protocol.command -> (unit, Protocol.problem) result;
  invite : name:Person.Name.t -> role:Protocol.team_role option -> hours:int option -> scope:Protocol.invite_scope option -> (Protocol.reply, Protocol.problem) result;
  revoke : string -> (unit, Protocol.problem) result;
  admitted : Protocol.reply;
  reach : reach;
  drawn : Yojson.Safe.t -> Yojson.Safe.t;
  hides : Doc.t -> (Doc.t, Protocol.problem) result;
}

type request = { path : string; query : (string * string) list; headers : (string * string) list }

let create ~log ~session ~dir ?conversations ?(present = ignore) { owner; remote } =
  {
    log;
    project = Workspace.at dir;
    dir = Filename.concat (Filename.concat dir ".teaide") "collab";
    remote;
    people = People.create log ~session ~owner;
    threads = Threads.create log ~session;
    rooms = Hashtbl.create 8;
    conversations;
    present;
  }

let owner t = People.owner t.people

let own t token = People.own t.people token

let origin (t : t) ~local sent =
  if String.equal sent local then Some sent
  else Option.map Origin.to_string (Option.bind t.remote (fun remote -> Origin.matches remote sent))

let person t token = People.holder t.people token
let welcome t name = People.welcome t.people name
let remote (t : t) = t.remote

let here (t : t) =
  Option.fold ~none:([], []) ~some:(fun room -> (Room.present_people room, Room.typing room)) (Hashtbl.find_opt t.rooms (Doc.key Doc.Session))

let typed (t : t) person item = Option.iter (fun room -> Room.typed room person item) (Hashtbl.find_opt t.rooms (Doc.key Doc.Session))

let serve (t : t) ~local ?vouched ?door { path; query; headers } input output =
  let decoded text =
    let rec from at found =
      match String.index_from_opt text at '%' with
      | None -> Some (String.concat "" (List.rev (String.sub text at (String.length text - at) :: found)))
      | Some escape when escape + 2 < String.length text ->
          Option.bind
            (int_of_string_opt ("0x" ^ String.sub text (escape + 1) 2))
            (fun code ->
              from (escape + 3) (String.make 1 (Char.chr code) :: String.sub text at (escape - at) :: found))
      | Some _ -> None
    in
    from 0 []
  in
  let reach = Option.fold ~none:Whole ~some:(fun (door : door) -> door.reach) door in
  let feed (person : Person.t) socket =
    let say inbound =
      Socket.send socket
        (Socket.Text (Option.fold door ~none:(Feed.frame inbound) ~some:(fun (door : door) -> Yojson.Safe.to_string (door.drawn (Protocol.inbound_to_json inbound)))))
    in
    let sight = match reach with Whole -> Option.some | Held held -> held.sight () in
    let problem problem = say (Protocol.Replied (Problem { problem })) in
    let rec forward seq =
      Lwt.bind (Log.after t.log seq) (fun events ->
          Lwt.bind
            (Lwt_list.iter_s
               (fun event ->
                 Option.fold ~none:Lwt.return_unit
                   ~some:(fun event -> say (Protocol.Logged event))
                   (Option.bind (sight event) Feed.carried))
               events)
            (fun () -> forward (seq + List.length events)))
    in
    let threaded thread = function
      | Ok () -> Lwt.return_unit
      | Error (`Thread Threads.Unknown_thread) -> problem (Thread_not_found { thread })
      | Error (`Thread Threads.Resolved_thread) -> problem (Thread_closed { thread })
    in
    let execute = function
      | Feed.Invite { name; role; hours; scope } when Option.is_some door ->
          Option.fold ~none:Lwt.return_unit
            ~some:(fun door -> Result.fold ~ok:(fun reply -> say (Protocol.Replied reply)) ~error:problem (door.invite ~name ~role ~hours ~scope))
            door
      | Feed.Revoke invite ->
          Option.fold ~none:(problem Owner_only) ~some:(fun door -> Result.fold ~ok:Lwt.return ~error:problem (door.revoke invite)) door
      | Feed.Invite { name; _ } -> (
          match person.role with
          | Protocol.Owner ->
              let guest, token = People.invite t.people name in
              say
                (Protocol.Replied
                   (Invite_minted
                      {
                        person = guest.id;
                        name = Person.Name.to_string guest.name;
                        link =
                          Printf.sprintf "%s/?token=%s" (Option.fold ~none:local ~some:Origin.to_string t.remote) token;
                        invite = "";
                        role = Role_approver;
                        expires = 0;
                        scope = None;
                      }))
          | Protocol.Guest -> problem Owner_only)
      | Feed.Start { target; text } ->
          People.enlist t.people person;
          Threads.start t.threads ~author:person.id target text;
          Lwt.return_unit
      | Feed.Reply { thread; text } ->
          People.enlist t.people person;
          threaded thread (Threads.reply t.threads ~author:person.id thread text)
      | Feed.Resolve thread ->
          People.enlist t.people person;
          threaded thread (Threads.resolve t.threads ~by:person.id thread)
      | Feed.Converse command ->
          Option.fold
            ~none:(problem (Wrong_channel { kind = "conversation" }))
            ~some:(fun conversations ->
              Lwt.bind (conversations.command person command) (function
                | Ok (Some reply) -> say (Protocol.Replied reply)
                | Ok None -> Lwt.return_unit
                | Error refused -> problem refused))
            t.conversations
    in
    let rec listen () =
      Lwt.bind (Socket.receive socket) (function
        | None -> Lwt.return_unit
        | Some (Socket.Binary _) -> listen ()
        | Some (Socket.Text frame) ->
            Lwt.bind
              (Result.fold
                 ~ok:(fun (command, parsed) ->
                   Result.fold ~ok:(fun () -> execute parsed) ~error:problem (Option.fold ~none:(Ok ()) ~some:(fun door -> door.may command) door))
                 ~error:problem (Feed.parse t.project frame))
              listen)
    in
    let admitted =
      Protocol.Person_admitted
        {
          person = person.id;
          name = Person.Name.to_string person.name;
          colour = Colour.to_string person.colour;
          role = person.role;
        }
    in
    Lwt.bind
      (Lwt.bind (say (Protocol.Replied admitted)) (fun () -> Option.fold ~none:Lwt.return_unit ~some:(fun door -> say (Protocol.Replied door.admitted)) door))
      (fun () ->
        let forwarding = Lwt.catch (fun () -> forward 0) (fun _ -> Lwt.return_unit) in
        let rec told seen conversations =
          Lwt.bind (conversations.recorded seen) (fun (seen, replies) ->
              Lwt.bind
                (Lwt_list.iter_s
                   (fun reply -> say (Protocol.Replied reply))
                   (match reach with Whole -> replies | Held held -> List.filter_map held.replies replies))
                (fun () -> told seen conversations))
        in
        let telling =
          Option.fold ~none:Lwt.return_unit ~some:(fun conversations -> Lwt.catch (fun () -> told 0 conversations) (fun _ -> Lwt.return_unit)) t.conversations
        in
        Lwt.finalize listen (fun () ->
            Lwt.cancel forwarding;
            Lwt.cancel telling;
            Lwt.return_unit))
  in
  let share doc hand sight person socket =
    let key = Doc.key doc in
    let opened =
      match Hashtbl.find_opt t.rooms key with
      | Some room -> Ok room
      | None ->
          Result.map
            (fun room ->
              Hashtbl.replace t.rooms key room;
              room)
            (Room.open_ ~dir:t.dir doc)
    in
    match opened with
    | Error (`Room _ | `Store _) -> Socket.close socket Socket.Refused
    | Ok room ->
        let told people = match doc with Doc.Session -> t.present people | Doc.File _ -> () in
        Lwt.bind (Room.join room person socket hand sight) (fun peer ->
            let rec listen () =
              Lwt.bind (Socket.receive socket) (function
                | None -> Lwt.return_unit
                | Some (Socket.Binary bytes) ->
                    Lwt.bind (Room.receive room peer bytes) (fun () ->
                        told (Room.present_people room);
                        listen ())
                | Some (Socket.Text _) -> listen ())
            in
            Lwt.finalize listen (fun () ->
                (match Room.leave room peer with
                | Room.Deserted ->
                    Room.close room;
                    Hashtbl.remove t.rooms key;
                    told []
                | Room.Occupied -> told (Room.present_people room));
                Lwt.return_unit))
  in
  let header name = List.assoc_opt name headers in
  let prefix = "/collab/" in
  let name =
    if String.starts_with ~prefix path then
      decoded (String.sub path (String.length prefix) (String.length path - String.length prefix))
    else None
  in
  match
    ( header "sec-websocket-key",
      Option.bind (header "origin") (origin t ~local),
      Option.fold vouched ~none:(Option.bind (List.find_map (function "token", value -> Some value | _ -> None) query) (person t)) ~some:Option.some,
      name )
  with
  | Some key, Some _, Some person, Some "feed" -> Lwt.bind (Socket.accept ~key input output) (feed person)
  | Some key, Some _, Some person, Some name -> (
      match Doc.parse t.project name with
      | Ok doc -> (
          match (reach, Option.fold door ~none:(Ok doc) ~some:(fun (door : door) -> door.hides doc)) with
          | _, Error _ -> Socket.respond output Status.Forbidden
          | reach, Ok doc -> (
          match reach with
          | Whole -> Lwt.bind (Socket.accept ~key input output) (share doc Room.Writes Room.Everyone person)
          | Held held ->
              Result.fold
                ~ok:(fun hand -> Lwt.bind (Socket.accept ~key input output) (share doc hand (Room.Through held.lens) person))
                ~error:(fun _ -> Socket.respond output Status.Forbidden)
                (held.opens doc)))
      | Error (`Doc _) -> Socket.respond output Status.Not_found)
  | Some _, None, _, _ | Some _, _, None, _ -> Socket.respond output Status.Forbidden
  | _ -> Socket.respond output Status.Not_found
