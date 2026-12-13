type runtime = Claude_code | Codex

module Id = struct
  type t = string

  let of_string text =
    match String.trim text = text && text <> "" && String.for_all (fun c -> c > ' ' && c < '\127') text with
    | true -> Some text
    | false -> None

  let to_string t = t

  let fresh =
    let state = lazy (Random.State.make_self_init ()) in
    fun () ->
    let bytes = Bytes.init 16 (fun _ -> Char.chr (Random.State.bits (Lazy.force state) land 0xff)) in
    Bytes.set bytes 6 (Char.chr ((Char.code (Bytes.get bytes 6) land 0x0f) lor 0x40));
    Bytes.set bytes 8 (Char.chr ((Char.code (Bytes.get bytes 8) land 0x3f) lor 0x80));
    let hex = String.concat "" (List.init 16 (fun at -> Printf.sprintf "%02x" (Char.code (Bytes.get bytes at)))) in
    String.concat "-" [ String.sub hex 0 8; String.sub hex 8 4; String.sub hex 12 4; String.sub hex 16 4; String.sub hex 20 12 ]

  let equal = String.equal
end

type place = { runtime : runtime; session : Id.t; mark : string }
type next = Opening | Continuing of place | Branching of place
type refusal = Same_session of Id.t

let towards runtime next =
  match next with
  | (Continuing place | Branching place) when place.runtime = runtime -> next
  | Continuing _ | Branching _ | Opening -> Opening

let forked ~parent session =
  match Id.equal parent.session session with
  | true -> Error (`Native_session (Same_session session))
  | false -> Ok session

let rec fresh_fork ~parent = Result.fold ~ok:Fun.id ~error:(fun (`Native_session (Same_session _)) -> fresh_fork ~parent) (forked ~parent (Id.fresh ()))

let runtime_to_string = function Claude_code -> "claude_code" | Codex -> "codex"
let runtime_of_string = function "claude_code" -> Some Claude_code | "codex" -> Some Codex | _ -> None

let place_to_json { runtime; session; mark } =
  [ ("runtime", `String (runtime_to_string runtime)); ("session", `String session); ("mark", `String mark) ]

let place_of_json fields =
  let text name = match List.assoc_opt name fields with Some (`String value) -> Some value | Some _ | None -> None in
  Option.bind (Option.bind (text "runtime") runtime_of_string) (fun runtime ->
      Option.bind (Option.bind (text "session") Id.of_string) (fun session ->
          Option.map (fun mark -> { runtime; session; mark }) (text "mark")))
