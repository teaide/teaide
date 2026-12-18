type t = { code : int; out : string }

let run program arguments =
  match Child_output.read ~input:Inherit ~errors:Quiet program arguments In_channel.input_all with
  | Unix.WEXITED 127, _ | (WSIGNALED _ | WSTOPPED _), _ | exception Unix.Unix_error _ -> None
  | WEXITED code, out -> Some { code; out }
