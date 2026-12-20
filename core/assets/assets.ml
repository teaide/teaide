module Encoding = struct
  type t = Gzip | Identity

  let accepted header =
    let coding item =
      let name, params =
        Option.fold ~none:(item, "")
          ~some:(fun at -> (String.sub item 0 at, String.sub item (at + 1) (String.length item - at - 1)))
          (String.index_opt item ';')
      in
      let quality =
        List.find_map
          (fun param ->
            match String.split_on_char '=' param with
            | [ name; value ] when String.lowercase_ascii (String.trim name) = "q" -> float_of_string_opt (String.trim value)
            | _ -> None)
          (String.split_on_char ';' params)
      in
      (String.lowercase_ascii (String.trim name), Option.value quality ~default:1.)
    in
    let codings = List.map coding (String.split_on_char ',' (Option.value header ~default:"")) in
    Option.fold ~none:Identity
      ~some:(fun quality -> if quality > 0. then Gzip else Identity)
      (List.find_map (fun name -> List.assoc_opt name codings) [ "gzip"; "x-gzip"; "*" ])
end

(** Whether gzip shrinks a file: text does, fonts and images are compressed already. *)
type packing = Compressible | Packed

(** What a file is served as. *)
type kind = { media : string; packing : packing }

(** A version of a file: its modification time and size. *)
type stamp = { mtime : float; size : int }

type t = {
  root : string;
  kept : string;  (** The folder gzipped files are kept in between runs, by their path and stamp. *)
  gzipped : (string, stamp * string) Hashtbl.t;
}

type answer =
  | Missing
  | Unchanged of (string * string) list
  | Found of { headers : (string * string) list; body : string }

let create ~root ~kept = { root; kept; gzipped = Hashtbl.create 64 }

let answer t ~path ~accept_encoding ~if_none_match =
  let path = if path = "/" then "/index.html" else path in
  let parts = String.split_on_char '/' path |> List.filter (fun part -> part <> "") in
  let file = List.fold_left Filename.concat t.root parts in
  let kind =
    List.assoc_opt (Filename.extension file)
      [
        (".html", { media = "text/html; charset=utf-8"; packing = Compressible });
        (".js", { media = "text/javascript"; packing = Compressible });
        (".mjs", { media = "text/javascript"; packing = Compressible });
        (".css", { media = "text/css"; packing = Compressible });
        (".woff2", { media = "font/woff2"; packing = Packed });
        (".woff", { media = "font/woff"; packing = Packed });
        (".svg", { media = "image/svg+xml"; packing = Compressible });
        (".png", { media = "image/png"; packing = Packed });
        (".webmanifest", { media = "application/manifest+json"; packing = Compressible });
        (".txt", { media = "text/plain; charset=utf-8"; packing = Compressible });
      ]
  in
  let served kind stamp =
    let encoding = match kind.packing with Packed -> Encoding.Identity | Compressible -> Encoding.accepted accept_encoding in
    let tag =
      Printf.sprintf "\"%Lx-%x%s\"" (Int64.bits_of_float stamp.mtime) stamp.size
        (match encoding with Gzip -> "-gzip" | Identity -> "")
    in
    let revalidated =
      ("Cache-Control", "no-cache") :: ("ETag", tag)
      :: (match kind.packing with Compressible -> [ ("Vary", "Accept-Encoding") ] | Packed -> [])
    in
    let held =
      Option.bind if_none_match (fun header ->
          List.find_opt
            (fun candidate -> candidate = "*" || candidate = tag)
            (List.map
               (fun candidate ->
                 let candidate = String.trim candidate in
                 if String.starts_with ~prefix:"W/" candidate then String.sub candidate 2 (String.length candidate - 2) else candidate)
               (String.split_on_char ',' header)))
    in
    let found () =
      let contents () = In_channel.with_open_bin file In_channel.input_all in
      let gzip contents =
        let input = De.bigstring_create De.io_buffer_size and output = De.bigstring_create De.io_buffer_size in
        let compressed = Buffer.create (String.length contents / 4) in
        let position = ref 0 in
        let refill buffer =
          let length = min (String.length contents - !position) De.io_buffer_size in
          for at = 0 to length - 1 do
            Bigarray.Array1.unsafe_set buffer at (String.unsafe_get contents (!position + at))
          done;
          position := !position + length;
          length
        in
        let flush buffer length =
          for at = 0 to length - 1 do
            Buffer.add_char compressed (Bigarray.Array1.unsafe_get buffer at)
          done
        in
        Gz.Higher.compress ~level:6 ~w:(De.Lz77.make_window ~bits:15) ~q:(De.Queue.create 0x1000) ~refill ~flush ()
          (Gz.Higher.configuration Gz.Unix (fun () -> 0l))
          input output;
        Buffer.contents compressed
      in
      let body, coded =
        match encoding with
        | Identity -> (contents (), [])
        | Gzip -> (
            ( (match Option.bind (Hashtbl.find_opt t.gzipped file) (fun (kept, body) -> if kept = stamp then Some body else None) with
              | Some body -> body
              | None ->
                  let stored = Filename.concat t.kept (Digest.to_hex (Digest.string (Marshal.to_string (file, stamp) [])) ^ ".gz") in
                  let body =
                    match In_channel.with_open_bin stored In_channel.input_all with
                    | body -> body
                    | exception Sys_error _ ->
                        let body = gzip (contents ()) in
                        (try
                           (match Sys.mkdir t.kept 0o700 with () -> () | exception Sys_error _ -> ());
                           let written = Filename.temp_file ~temp_dir:t.kept "gzipping" ".gz" in
                           Out_channel.with_open_bin written (fun channel -> Out_channel.output_string channel body);
                           Sys.rename written stored
                         with Sys_error _ -> ());
                        body
                  in
                  Hashtbl.replace t.gzipped file (stamp, body);
                  body),
              [ ("Content-Encoding", "gzip") ] ))
      in
      Found
        {
          headers =
            (("Content-Type", kind.media) :: revalidated)
            @ coded
            @ [ ("Referrer-Policy", "no-referrer"); ("X-Content-Type-Options", "nosniff") ];
          body;
        }
    in
    Option.fold ~none:found ~some:(fun _ () -> Unchanged revalidated) held ()
  in
  match (List.find_opt (fun part -> part = ".." || part = ".") parts, kind) with
  | Some _, _ | None, None -> Missing
  | None, Some kind -> (
      match
        match Unix.stat file with
        | { st_kind = Unix.S_REG; st_mtime; st_size; _ } -> served kind { mtime = st_mtime; size = st_size }
        | _ -> Missing
      with
      | answer -> answer
      | exception (Unix.Unix_error _ | Sys_error _) -> Missing)
