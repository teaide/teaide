module Clients = Map.Make (Int)

(** What is known of one client: the gapless prefix, and runs that start beyond it. *)
type known = { prefix : int; ahead : (int * int) list }

type t = known Clients.t

let empty = Clients.empty

let cover t update =
  let absorb { prefix; ahead } (first, after) =
    let rec grow prefix ahead =
      match List.partition (fun (first, _) -> first <= prefix) ahead with
      | [], ahead -> { prefix; ahead }
      | reached, ahead -> grow (List.fold_left (fun prefix (_, after) -> max prefix after) prefix reached) ahead
    in
    grow prefix ((first, after) :: ahead)
  in
  Result.fold ~error:(fun _ -> t)
    ~ok:
      (List.fold_left
         (fun t ({ client; first; after } : Update.run) ->
           Clients.update client
             (fun known -> Some (absorb (Option.value ~default:{ prefix = 0; ahead = [] } known) (first, after)))
             t)
         t)
    (Update.runs update)

let encode t =
  let out = Encoder.create () in
  let present = Clients.filter (fun _ { prefix; _ } -> prefix > 0) t in
  Encoder.varuint out (Clients.cardinal present);
  Clients.iter
    (fun client { prefix; _ } ->
      Encoder.varuint out client;
      Encoder.varuint out prefix)
    present;
  Encoder.contents out
