type side = { release : string; protocol : int }
type drift = Same | App_behind | Mac_behind
type t = Speaks of drift | Mac_older | App_older

(** One dotted part of a release: a number, kept with its digits, or a word. *)
type part = Number of int * string | Word of string

let protocol = 1

let between ~mac ~app =
  let parts release =
    List.map (fun text -> Option.fold ~none:(Word text) ~some:(fun number -> Number (number, text)) (int_of_string_opt text)) (String.split_on_char '.' release)
  in
  match Int.compare mac.protocol app.protocol with
  | 0 -> (
      match Stdlib.compare (parts mac.release) (parts app.release) with
      | 0 -> Speaks Same
      | order when order < 0 -> Speaks Mac_behind
      | _ -> Speaks App_behind)
  | order when order < 0 -> Mac_older
  | _ -> App_older
