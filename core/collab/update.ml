type t = string
type incoming = Nothing | Changes of t
type run = { client : int; first : int; after : int }

let of_wire bytes = match bytes with "\000\000" -> Nothing | bytes -> Changes bytes
let to_string t = t

let runs t =
  Decoder.run t (fun cursor ->
      let utf16 text =
        String.fold_left
          (fun units c ->
            match Char.code c with
            | byte when byte land 0xc0 = 0x80 -> units
            | byte when byte >= 0xf0 -> units + 2
            | _ -> units + 1)
          0 text
      in
      let id () =
        ignore (Decoder.varuint cursor);
        ignore (Decoder.varuint cursor)
      in
      let repeat count read =
        for _ = 1 to count do
          read ()
        done;
        count
      in
      let content info =
        match info land 31 with
        | 1 -> Decoder.varuint cursor
        | 2 -> repeat (Decoder.varuint cursor) (fun () -> ignore (Decoder.var_bytes cursor))
        | 3 | 5 ->
            ignore (Decoder.var_bytes cursor);
            1
        | 4 -> utf16 (Decoder.var_bytes cursor)
        | 6 ->
            ignore (Decoder.var_bytes cursor);
            ignore (Decoder.var_bytes cursor);
            1
        | 7 ->
            (match Decoder.varuint cursor with 3 | 5 -> ignore (Decoder.var_bytes cursor) | _ -> ());
            1
        | 8 -> repeat (Decoder.varuint cursor) (fun () -> Decoder.any cursor)
        | 9 ->
            ignore (Decoder.var_bytes cursor);
            Decoder.any cursor;
            1
        | tag -> Decoder.unknown tag
      in
      let item info =
        if info land 0x80 <> 0 then id ();
        if info land 0x40 <> 0 then id ();
        if info land 0xc0 = 0 then (
          (match Decoder.varuint cursor with 1 -> ignore (Decoder.var_bytes cursor) | _ -> id ());
          if info land 0x20 <> 0 then ignore (Decoder.var_bytes cursor));
        content info
      in
      let section runs =
        let structs = Decoder.varuint cursor in
        let client = Decoder.varuint cursor in
        let closed first after runs = if after > first then { client; first; after } :: runs else runs in
        let rec structure left first clock runs =
          if left = 0 then closed first clock runs
          else
            let info = Decoder.uint8 cursor in
            match info land 31 with
            | 10 ->
                let skipped = clock + Decoder.varuint cursor in
                structure (left - 1) skipped skipped (closed first clock runs)
            | 0 -> structure (left - 1) first (clock + Decoder.varuint cursor) runs
            | _ -> structure (left - 1) first (clock + item info) runs
        in
        let clock = Decoder.varuint cursor in
        structure structs clock clock runs
      in
      let rec sections left runs = if left = 0 then runs else sections (left - 1) (section runs) in
      let runs = sections (Decoder.varuint cursor) [] in
      for _ = 1 to Decoder.varuint cursor do
        ignore (Decoder.varuint cursor);
        for _ = 1 to Decoder.varuint cursor do
          ignore (Decoder.varuint cursor);
          ignore (Decoder.varuint cursor)
        done
      done;
      List.rev runs)

let seed ~client ~root text =
  match text with
  | "" -> Nothing
  | text ->
      let out = Encoder.create () in
      List.iter (Encoder.varuint out) [ 1; 1; client; 0 ];
      Encoder.uint8 out 4;
      Encoder.varuint out 1;
      Encoder.var_bytes out root;
      Encoder.var_bytes out text;
      Encoder.varuint out 0;
      Changes (Encoder.contents out)
