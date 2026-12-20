type t = (int * Value.t) list

type reading = Message of Value.t | Gone | Refused of Live.error

let empty = []
let kept = 32
let drawn ~version view renders = List.take kept ((version, view) :: List.remove_assoc version renders)

let message renders live ~version path arguments =
  let holding = List.find_map (fun (_, view) -> Option.map (fun _ -> view) (Wire.at view path)) in
  Option.fold ~none:Gone
    ~some:(fun view -> Result.fold ~ok:(fun message -> Message message) ~error:(fun error -> Refused error) (Live.message live ~view path arguments))
    (Option.fold ~none:(holding (List.take 1 renders)) ~some:holding
       (Option.bind version (fun version -> Option.map (fun at -> List.drop at renders) (List.find_index (fun (named, _) -> named = version) renders))))
