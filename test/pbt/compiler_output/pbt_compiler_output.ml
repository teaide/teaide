(* Every message the compiler or dune prints is read with its place, kind and words, whatever stands between messages,
   and a place in bytes becomes the place in characters. *)
open QCheck2

type message = { path : string; lines : int * int; characters : int * int; kind : [ `Error | `Warning of int * string | `Alert of string ]; said : string list; excerpt : bool }

let printed { path; lines = first, last; characters = from, till; kind; said; excerpt } =
  let place = if first = last then Printf.sprintf "line %d" first else Printf.sprintf "lines %d-%d" first last in
  let word = match kind with `Error -> "Error" | `Warning (number, name) -> Printf.sprintf "Warning %d [%s]" number name | `Alert name -> "Alert " ^ name in
  [ Printf.sprintf "File \"%s\", %s, characters %d-%d:" path place from till ]
  @ (if excerpt then [ Printf.sprintf "%d | let x = f \"Error: no\"" first; "            ^^^^" ] else [])
  @ ((word ^ ": " ^ List.hd said) :: List.map (fun line -> "       " ^ line) (List.tl said))

let expected ({ path; lines = first, last; characters = from, till; kind; said; _ } : message) : Ocaml_output.problem =
  {
    path; line = first; column = from + 1; end_line = last; end_column = till + 1;
    severity = (match kind with `Error -> Error | `Warning _ -> Warning | `Alert _ -> Alert);
    code = (match kind with `Error -> None | `Warning (number, _) -> Some (string_of_int number) | `Alert name -> Some name);
    message = String.concat "\n" said;
  }

let message =
  Gen.(
    let words = oneof_list [ "Unbound value f"; "This expression has type int"; "but an expression was expected of type"; "string"; "é — unused"; "Hint: Did you mean g?" ] in
    let kind = oneof_weighted [ (3, pure `Error); (2, map (fun number -> `Warning (number, "unused-var-strict")) (int_range 1 70)); (1, oneof_list [ `Alert "deprecated"; `Alert "unsafe" ]) ] in
    map3
      (fun (path, first) (span, from, till) (kind, said, excerpt) -> { path; lines = (first, first + span); characters = (from, till); kind; said; excerpt })
      (pair (oneof_list [ "a.ml"; "src/my dir/b.mli"; "bin/dune" ]) (int_range 1 9999))
      (triple (int_range 0 3) (int_range 0 80) (int_range 0 80))
      (triple kind (list_size (int_range 1 3) words) bool))

let () =
  Pbt.run
    [
      Test.make ~name:"every message of a build is read whole, in order, whatever the build prints around it" ~count:(Pbt.count 1500)
        ~print:(fun (before, messages) -> String.concat "\n" (before @ List.concat_map printed messages))
        Gen.(pair (list_size (int_range 0 2) (oneof_list [ "Entering directory '/x'"; ""; "Done: 10% (1/9, 8 left)" ])) (list_size (int_range 0 5) message))
        (fun (before, messages) -> Ocaml_output.problems (String.concat "\n" (before @ List.concat_map printed messages) ^ "\n") = List.map expected messages);
      Test.make ~name:"a message with Windows line ends or in colour is the same message" ~count:(Pbt.count 300) ~print:(fun one -> String.concat "\n" (printed one)) message (fun one ->
          Ocaml_output.problems (String.concat "\r\n" (printed one)) = [ expected one ]
          && Ocaml_output.problems (String.concat "\n" (List.map (fun line -> "\x1b[1;31m" ^ line ^ "\x1b[0m") (printed one))) = [ expected one ]);
      Test.make ~name:"a place in bytes becomes the place in characters" ~count:(Pbt.count 800) ~print:Print.(pair string string)
        Gen.(let row = map (String.concat "") (list_size (int_range 0 9) (oneof_list [ "a"; "é"; "漢"; "🙂"; " " ])) in pair row row)
        (fun (before, marked) ->
          let characters text = String.fold_left (fun count byte -> if Char.code byte land 0xC0 = 0x80 then count else count + 1) 0 text in
          let one = expected { path = "a.ml"; lines = (2, 2); characters = (String.length before, String.length before + String.length marked); kind = `Error; said = [ "x" ]; excerpt = false } in
          let read = Ocaml_output.in_characters ("first\n" ^ before ^ marked ^ "\nlast") one in
          read.column = 1 + characters before && read.end_column = 1 + characters before + characters marked);
    ]
