type presence = Present of Yojson.Safe.t | Gone
type entry = { client : int; clock : int; presence : presence }

let decode bytes =
  Decoder.run bytes (fun cursor ->
      List.init (Decoder.varuint cursor) (fun _ ->
          let client = Decoder.varuint cursor in
          let clock = Decoder.varuint cursor in
          let presence =
            match Yojson.Safe.from_string (Decoder.var_bytes cursor) with
            | `Null -> Gone
            | state -> Present state
            | exception Yojson.Json_error _ -> Gone
          in
          { client; clock; presence }))

let encode entries =
  let out = Encoder.create () in
  Encoder.varuint out (List.length entries);
  List.iter
    (fun { client; clock; presence } ->
      Encoder.varuint out client;
      Encoder.varuint out clock;
      Encoder.var_bytes out (match presence with Present state -> Yojson.Safe.to_string state | Gone -> "null"))
    entries;
  Encoder.contents out

let stamp (person : Person.t) entry =
  match entry.presence with
  | Gone -> entry
  | Present state ->
      let fields = match state with `Assoc fields -> fields | _ -> [] in
      let hex = Colour.hex person.colour in
      let user =
        `Assoc
          [
            ("name", `String (Person.Name.to_string person.name));
            ("color", `String hex);
            ("colorLight", `String (hex ^ "33"));
          ]
      in
      {
        entry with
        presence =
          Present
            (`Assoc
               (("person", Person.to_json person)
               :: ("user", user)
               :: List.filter (fun (name, _) -> name <> "person" && name <> "user") fields));
      }
