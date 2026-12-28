(* The messages of a language server or a debug adapter are read whole and in order, wherever the bytes are cut and
   whatever the program prints between them. *)
open QCheck2

(** What comes on the wire: a message under its headers, or something that is none. *)
type item = Message of { before : string; key : string; after : string; body : string } | Noise of string

let item =
  Gen.(
    oneof_weighted
      [
        ( 4,
          map3
            (fun (before, after) key body -> Message { before; key; after; body })
            (pair
               (oneof_list [ ""; "Content-Type: application/vscode-jsonrpc; charset=utf-8\r\n"; "a warning\n"; "listening on 127.0.0.1:80\n"; "\n" ])
               (oneof_list [ ""; "\r\nContent-Type: application/vscode-jsonrpc; charset=utf-8" ]))
            (oneof_list [ "Content-Length: "; "content-length:"; "Content-Length : " ])
            (oneof [ Pbt.utf8; pure "Content-Length: 5\r\n\r\nabcde" ]) );
        (1, map (fun text -> Noise text) (oneof_list [ "Content-Length: -7\r\n\r\n"; "Content-Length: many\r\n\r\n"; "no header\r\n\r\n"; "\r\n\r\n"; "Content-Length: 0x2\r\n\r\n" ]));
      ])

let written = function Message { before; key; after; body } -> Printf.sprintf "%s%s%d%s\r\n\r\n%s" before key (String.length body) after body | Noise text -> text

let () =
  Pbt.run
    [
      Test.make ~name:"every framed message is read once, in order, wherever its bytes are cut" ~count:(Pbt.count 2000)
        ~print:Print.(pair (fun items -> String.escaped (String.concat "" (List.map written items))) (list int))
        Gen.(pair (list_size (int_range 0 8) item) (list_size (int_range 0 10) (int_range 0 400)))
        (fun (items, cuts) ->
          let wire = String.concat "" (List.map written items) in
          let cuts = List.sort_uniq Int.compare (0 :: String.length wire :: List.filter (fun at -> at < String.length wire) cuts) in
          let rec parts = function from :: (till :: _ as rest) -> String.sub wire from (till - from) :: parts rest | [ _ ] | [] -> [] in
          let frames = Frames.create () in
          let got = List.concat_map (Frames.feed frames) (parts cuts) in
          got = List.filter_map (function Message { body; _ } -> Some body | Noise _ -> None) items || Test.fail_reportf "got %s" (Print.(list string) got));
    ]
