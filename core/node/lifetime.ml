type t = int

let given () = Option.bind (Option.bind (Sys.getenv_opt "TEAIDE_LIVES_WITH") int_of_string_opt) (fun pid -> match pid > 1 with true -> Some pid | false -> None)

let rec ended pid =
  match Unix.kill pid 0 with
  | () | (exception Unix.Unix_error (EPERM, _, _)) -> Lwt.bind (Lwt_unix.sleep 1.) (fun () -> ended pid)
  | exception Unix.Unix_error _ -> Lwt.return_unit
