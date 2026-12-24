type ended = { status : Unix.process_status; said : string list }
type t = Told of string | Ended of ended

let words = function
  | Told report -> report
  | Ended { status; said } ->
      let how =
        match status with
        | WEXITED code -> Printf.sprintf "it exited with %d" code
        | WSIGNALED signal | WSTOPPED signal -> "it was killed by " ^ Sys.signal_to_string signal
      in
      (match said with [] -> how | said -> how ^ ": " ^ String.concat " / " said)
