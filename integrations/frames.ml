type t = {
  unread : Buffer.t;
  mutable enough : int;  (** How many unread bytes the message begun needs to be whole. *)
}

let create () = { unread = Buffer.create 65536; enough = 0 }

let feed =
  let blank = Re.compile (Re.str "\r\n\r\n") in
  let length = Re.compile (Re.Perl.re ~opts:[ `Caseless; `Multiline ] "^[ \\t]*content-length[ \\t]*:[ \\t]*([0-9]+)[ \\t\\r]*$") in
  fun t bytes ->
    Buffer.add_string t.unread bytes;
    if Buffer.length t.unread < t.enough then []
    else
      let text = Buffer.contents t.unread in
      let left ~from ~enough bodies =
        Buffer.clear t.unread;
        Buffer.add_substring t.unread text from (String.length text - from);
        t.enough <- enough;
        List.rev bodies
      in
      let rec framed from bodies =
        match Re.exec_opt ~pos:from blank text with
        | None -> left ~from ~enough:0 bodies
        | Some found -> (
            let start = Re.Group.stop found 0 in
            let headers = String.sub text from (Re.Group.start found 0 - from) in
            match Option.bind (Re.exec_opt length headers) (fun found -> int_of_string_opt (Re.Group.get found 1)) with
            | None -> framed start bodies
            | Some size when String.length text - start < size -> left ~from ~enough:(start - from + size) bodies
            | Some size -> framed (start + size) (String.sub text start size :: bodies))
      in
      framed 0 []
