(** Whether a person's [person.invited] is in the log yet. *)
type standing = Logged | Unlogged

type t = {
  log : Log.t;
  session : Protocol.session_id;
  mutable people : (Person.t * standing) list;
  mutable tokens : (string * Protocol.person_id) list;
}

let create log ~session ~owner =
  let logged =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Person_invited { person = Protocol.Person_id id as person; name; colour; role } ->
            Some
              ( Person.make ~id:person
                  ~name:
                    (Result.value (Person.Name.of_string name)
                       ~default:(Result.value (Person.Name.of_string id) ~default:owner))
                  ~colour:(Option.value ~default:Colour.Gray (Colour.of_string colour))
                  ~role,
                Logged )
        | _ -> None)
      (Log.since log 0)
  in
  let people =
    Option.fold
      (List.find_opt (fun ((person : Person.t), _) -> person.role = Protocol.Owner) logged)
      ~some:(fun _ -> logged)
      ~none:
        (( Person.make
             ~id:(Protocol.Person_id (Printf.sprintf "p%d" (List.length logged + 1)))
             ~name:owner ~colour:(Colour.nth (List.length logged)) ~role:Protocol.Owner,
           Unlogged )
        :: logged)
  in
  { log; session; people; tokens = [] }

let owner t = fst (List.find (fun ((person : Person.t), _) -> person.role = Protocol.Owner) t.people)

let own t token =
  let owner = owner t in
  t.tokens <- (token, owner.id) :: List.filter (fun (_, id) -> id <> owner.id) t.tokens

let holder t candidate =
  Option.bind
    (List.find_map (fun (token, id) -> if Eqaf.equal token candidate then Some id else None) t.tokens)
    (fun id -> List.find_map (fun ((person : Person.t), _) -> if person.id = id then Some person else None) t.people)

let enlist t (person : Person.t) =
  match List.find_map (fun ((known : Person.t), standing) -> if known.id = person.id then Some standing else None) t.people with
  | Some Unlogged ->
      ignore
        (Log.append t.log ~session:t.session
           (Protocol.Person_invited
              {
                person = person.id;
                name = Person.Name.to_string person.name;
                colour = Colour.to_string person.colour;
                role = person.role;
              }));
      t.people <-
        List.map
          (fun ((known : Person.t), standing) -> (known, if known.id = person.id then Logged else standing))
          t.people
  | Some Logged | None -> ()

let invite t name =
  enlist t (owner t);
  let guest =
    match
      List.find_opt
        (fun ((person : Person.t), _) ->
          person.role = Protocol.Guest && Person.Name.to_string person.name = Person.Name.to_string name)
        t.people
    with
    | Some (person, _) -> person
    | None ->
        let count = List.length t.people in
        let person =
          Person.make
            ~id:(Protocol.Person_id (Printf.sprintf "p%d" (count + 1)))
            ~name ~colour:(Colour.nth count) ~role:Protocol.Guest
        in
        t.people <- t.people @ [ (person, Unlogged) ];
        enlist t person;
        person
  in
  let token =
    In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel 32))
    |> String.to_seq
    |> Seq.map (fun c -> Printf.sprintf "%02x" (Char.code c))
    |> List.of_seq |> String.concat ""
  in
  t.tokens <- (token, guest.id) :: List.filter (fun (_, id) -> id <> guest.id) t.tokens;
  (guest, token)
