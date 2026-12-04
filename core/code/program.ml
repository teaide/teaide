type t = { code : int; out : string }

let run program arguments =
  let read, write = Unix.pipe ~cloexec:true () in
  let null = Unix.openfile "/dev/null" [ O_WRONLY; O_CLOEXEC ] 0 in
  let closed descriptors = List.iter (fun descriptor -> try Unix.close descriptor with Unix.Unix_error _ -> ()) descriptors in
  match Unix.create_process program (Array.of_list (program :: arguments)) Unix.stdin write null with
  | exception Unix.Unix_error _ ->
      closed [ read; write; null ];
      None
  | pid -> (
      closed [ write; null ];
      let channel = Unix.in_channel_of_descr read in
      let out = In_channel.input_all channel in
      In_channel.close channel;
      let rec waited () = match Unix.waitpid [] pid with exception Unix.Unix_error (EINTR, _, _) -> waited () | _, status -> status in
      match waited () with
      | WEXITED 127 -> None
      | WEXITED code -> Some { code; out }
      | WSIGNALED _ | WSTOPPED _ -> None)
