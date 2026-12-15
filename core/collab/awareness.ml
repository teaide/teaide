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

module Wire = struct
  open Jsonkit.Primitives

  type user = { name : string; color : string; color_light : string [@key "colorLight"] } [@@deriving to_json]
end

let stamp (person : Person.t) entry =
  match entry.presence with
  | Gone -> entry
  | Present state ->
      let Derived.Keyed.Keyed fields =
        Result.value ~default:(Derived.Keyed.Keyed []) (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) state)
      in
      let color = Colour.hex person.colour in
      let user = Wire.user_to_json { name = Person.Name.to_string person.name; color; color_light = color ^ "33" } in
      let presence =
        Derived.Keyed.Keyed
          (("person", Derived.Foreign.taken (Person.to_json person))
          :: ("user", Derived.Foreign.of_json user)
          :: List.filter (fun (name, _) -> name <> "person" && name <> "user") fields)
      in
      { entry with presence = Present (Derived.Keyed.to_json Derived.Foreign.to_json presence :> Yojson.Safe.t) }
