type 'a t = { code : int; out : 'a }

let folded program arguments take first =
  match Child_output.read ~input:Inherit ~errors:Quiet program arguments (fun channel -> In_channel.fold_lines take first channel) with
  | Unix.WEXITED 127, _ | (WSIGNALED _ | WSTOPPED _), _ | exception Unix.Unix_error _ -> None
  | WEXITED code, out -> Some { code; out }
