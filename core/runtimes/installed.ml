type t = string

let of_program program =
  match Filename.is_implicit program && String.equal (Filename.basename program) program with
  | false -> List.find_opt Sys.file_exists [ program ]
  | true ->
      List.find_opt Sys.file_exists
        (List.map (fun folder -> Filename.concat folder program) (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))))

let path t = t

(** The versions told so far, by the file and when it last changed. *)
let told : (string * float, string) Hashtbl.t = Hashtbl.create 2

let version t =
  match (Unix.stat t).st_mtime with
  | exception Unix.Unix_error _ -> Lwt.return_none
  | changed ->
      Option.fold
        ~none:
          (Lwt.map
             (fun printed ->
               let version = Option.map (fun numbers -> Re.Group.get numbers 0) (Re.exec_opt (Re.compile Re.(seq [ rep1 digit; rep1 (seq [ char '.'; rep1 digit ]) ])) printed) in
               Option.iter (Hashtbl.replace told (t, changed)) version;
               version)
             (Lwt.catch
                (fun () -> Lwt_process.pread ~timeout:(Duration.to_seconds (Duration.of_seconds 5.)) ~stdin:`Dev_null ~stderr:`Dev_null (t, [| t; "--version" |]))
                (function Lwt.Canceled -> Lwt.fail Lwt.Canceled | _ -> Lwt.return "")))
        ~some:Lwt.return_some
        (Hashtbl.find_opt told (t, changed))
