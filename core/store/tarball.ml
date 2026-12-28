type mode = Plain | Executable
type entry = { path : string; mode : mode; contents : string }
type error = Truncated | Path_too_long of string | Misplaced of string | Bad_header of string | Not_canonical

let block = 512
let padded length = (length + block - 1) / block * block

let header { path; mode; contents } =
  let bytes = Bytes.make block '\000' in
  let put at text = Bytes.blit_string text 0 bytes at (String.length text) in
  put 0 path;
  put 100 (match mode with Plain -> "0000644\000" | Executable -> "0000755\000");
  put 108 "0000000\000";
  put 116 "0000000\000";
  put 124 (Printf.sprintf "%011o\000" (String.length contents));
  put 136 "00000000000\000";
  put 148 "        ";
  put 156 "0";
  put 257 "ustar\000";
  put 263 "00";
  let sum = Bytes.fold_left (fun sum char -> sum + Char.code char) 0 bytes in
  put 148 (Printf.sprintf "%06o\000 " sum);
  Bytes.to_string bytes

let write entries =
  match
    List.find_map
      (fun { path; _ } ->
        if String.length path > 100 then Some (Path_too_long path) else Option.fold ~none:(Some (Misplaced path)) ~some:(Fun.const None) (Storage.Path.of_string path))
      entries
  with
  | Some error -> Error (`Tarball error)
  | None ->
      let buffer = Buffer.create 4096 in
      List.iter
        (fun entry ->
          Buffer.add_string buffer (header entry);
          Buffer.add_string buffer entry.contents;
          Buffer.add_string buffer (String.make (padded (String.length entry.contents) - String.length entry.contents) '\000'))
        entries;
      Buffer.add_string buffer (String.make (2 * block) '\000');
      Ok (Buffer.contents buffer)

let read bytes =
  let length = String.length bytes in
  let zero at = String.for_all (fun char -> char = '\000') (String.sub bytes at block) in
  let field at size =
    let text = String.sub bytes at size in
    Option.fold ~none:text ~some:(fun ending -> String.sub text 0 ending) (String.index_opt text '\000')
  in
  let octal at size = int_of_string_opt ("0o" ^ String.trim (field at size)) in
  let rec entries at found =
    match at + block <= length with
    | false -> Error (`Tarball Truncated)
    | true when zero at -> (
        match at + (2 * block) = length && zero (at + block) with
        | true -> Ok (List.rev found)
        | false -> Error (`Tarball Not_canonical))
    | true -> (
        let path = field at 100 in
        let summed =
          let sum = ref 0 in
          String.iteri (fun index char -> sum := !sum + if index >= 148 && index < 156 then Char.code ' ' else Char.code char) (String.sub bytes at block);
          !sum
        in
        match (field (at + 257) 6, bytes.[at + 156], octal (at + 148) 8, octal (at + 124) 12, field (at + 100) 8) with
        | "ustar", '0', Some sum, Some size, mode when sum = summed && (mode = "0000644" || mode = "0000755") ->
            if at + block + padded size > length then Error (`Tarball Truncated)
            else
              entries
                (at + block + padded size)
                ({ path; mode = (if mode = "0000755" then Executable else Plain); contents = String.sub bytes (at + block) size } :: found)
        | _ -> Error (`Tarball (Bad_header path)))
  in
  Result.bind (entries 0 []) (fun found ->
      Result.bind (write found) (fun again -> if String.equal again bytes then Ok found else Error (`Tarball Not_canonical)))
