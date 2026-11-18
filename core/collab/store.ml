(** Where appended updates go: nowhere until the first one, then an open file. *)
type sink = Unopened | Appending of Out_channel.t

type t = {
  path : string;
  updates : Update.t Dynarray.t;
  mutable covered : State_vector.t;
  mutable sink : sink;
}

type error = Unreadable of string

let open_ ~dir doc =
  let path = Filename.concat dir (Doc.key doc ^ ".ylog") in
  let rec made dir =
    if not (Sys.file_exists dir) then (
      made (Filename.dirname dir);
      Sys.mkdir dir 0o700)
  in
  let records text =
    let rec from at found =
      match String.length text - at with
      | left when left >= 4 -> (
          match Int32.to_int (String.get_int32_be text at) with
          | length when length >= 0 && left - 4 >= length ->
              from (at + 4 + length) (String.sub text (at + 4) length :: found)
          | _ -> (at, List.rev found))
      | _ -> (at, List.rev found)
    in
    from 0 []
  in
  match
    made dir;
    if Sys.file_exists path then In_channel.with_open_bin path In_channel.input_all else ""
  with
  | exception Sys_error reason -> Error (`Store (Unreadable reason))
  | text -> (
      let complete, found = records text in
      match if complete < String.length text then Unix.truncate path complete with
      | exception Unix.Unix_error (_, _, reason) -> Error (`Store (Unreadable reason))
      | () ->
          let t = { path; updates = Dynarray.create (); covered = State_vector.empty; sink = Unopened } in
          List.iter
            (fun bytes ->
              match Update.of_wire bytes with
              | Update.Nothing -> ()
              | Update.Changes update ->
                  Dynarray.add_last t.updates update;
                  t.covered <- State_vector.cover t.covered update)
            found;
          Ok t)

let updates t = Dynarray.to_list t.updates
let state_vector t = t.covered

let append t update =
  let write channel =
    let bytes = Update.to_string update in
    let length = Bytes.create 4 in
    Bytes.set_int32_be length 0 (Int32.of_int (String.length bytes));
    Out_channel.output_bytes channel length;
    Out_channel.output_string channel bytes;
    Out_channel.flush channel;
    Dynarray.add_last t.updates update;
    t.covered <- State_vector.cover t.covered update
  in
  let channel =
    match t.sink with
    | Appending channel -> Ok channel
    | Unopened -> (
        match Out_channel.open_gen [ Open_wronly; Open_append; Open_creat; Open_binary ] 0o600 t.path with
        | exception Sys_error reason -> Error (`Store (Unreadable reason))
        | channel ->
            t.sink <- Appending channel;
            Ok channel)
  in
  Result.bind channel (fun channel ->
      match write channel with exception Sys_error reason -> Error (`Store (Unreadable reason)) | () -> Ok ())

let close t =
  match t.sink with
  | Unopened -> ()
  | Appending channel ->
      Out_channel.close_noerr channel;
      t.sink <- Unopened
