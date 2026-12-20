module Paths = Map.Make (String)

(** Per path: where it first comes, newest first, and how many commits changed it. *)
type t = (int * int) Paths.t

let empty = Paths.empty

let read root =
  Option.fold ~none:empty
    ~some:(fun out ->
      fst
        (List.fold_left
           (fun (known, next) path ->
             match (path, Paths.find_opt path known) with
             | "", _ -> (known, next)
             | _, Some (first, times) -> (Paths.add path (first, times + 1) known, next)
             | _, None -> (Paths.add path (next, 1) known, next + 1))
           (empty, 0)
           (String.split_on_char '\n' out)))
    (match Git_program.read ~input:Inherit ~errors:Quiet [ "-C"; root; "log"; "-n"; "300"; "--format="; "--name-only"; "--relative"; "--no-renames" ] In_channel.input_all with
    | Ok (Unix.WEXITED 0, out) -> Some out
    | Ok _ | Error (`Git_program Git_program.Not_installed) | exception Unix.Unix_error _ -> None)

let recency t path = Option.map fst (Paths.find_opt path t)
let churn t path = Option.fold ~none:0 ~some:snd (Paths.find_opt path t)
