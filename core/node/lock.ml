type whereabouts = Starting | Serving of string
type holder = { pid : int; since : float; at : whereabouts }
type t = { path : string; holder : holder }
type taken = Held of t | Running of holder
type standing = Live of holder | Stale
type error = Unwritable of string

let located project = List.fold_left Filename.concat project [ ".teaide"; "core.lock" ]

let written path (holder : holder) =
  let fresh = Printf.sprintf "%s.%d" path (Unix.getpid ()) in
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 fresh (fun channel ->
      Out_channel.output_string channel
        (Yojson.Safe.to_string
           (`Assoc
              [
                ("pid", `Int holder.pid);
                ("since", `Float holder.since);
                ("address", match holder.at with Starting -> `Null | Serving address -> `String address);
              ])
        ^ "\n"));
  fresh

let read path =
  match Yojson.Safe.from_file path with
  | exception (Sys_error _ | Yojson.Json_error _) -> None
  | json -> (
      let open Yojson.Safe.Util in
      match (member "pid" json, to_number_option (member "since" json), member "address" json) with
      | `Int pid, Some since, `String address -> Some { pid; since; at = Serving address }
      | `Int pid, Some since, `Null -> Some { pid; since; at = Starting }
      | _ -> None)

let current ~project =
  let path = located project in
  let lives (holder : holder) =
    match Unix.kill holder.pid 0 with
    | () -> Some holder
    | exception Unix.Unix_error (Unix.EPERM, _, _) -> Some holder
    | exception Unix.Unix_error _ -> None
  in
  let answers (holder : holder) =
    match holder.at with
    | Starting -> Some holder
    | Serving address -> (
        let port =
          Option.bind (Re.exec_opt (Re.Perl.compile_pat "^http://127\\.0\\.0\\.1:([0-9]+)/") address) (fun found -> int_of_string_opt (Re.Group.get found 1))
        in
        Option.bind port (fun port ->
            let socket = Unix.socket PF_INET SOCK_STREAM 0 in
            Fun.protect
              ~finally:(fun () -> Unix.close socket)
              (fun () ->
                match Unix.connect socket (ADDR_INET (Unix.inet_addr_loopback, port)) with
                | () -> Some holder
                | exception Unix.Unix_error _ -> None)))
  in
  Option.fold ~none:Stale ~some:(fun holder -> Live holder) (Option.bind (Option.bind (read path) lives) answers)

let take ~project =
  let path = located project in
  let holder = { pid = Unix.getpid (); since = Unix.gettimeofday (); at = Starting } in
  let rec attempt tries =
    match
      (match Sys.file_exists (Filename.dirname path) with true -> () | false -> Sys.mkdir (Filename.dirname path) 0o755);
      let fresh = written path holder in
      Fun.protect ~finally:(fun () -> try Sys.remove fresh with Sys_error _ -> ()) (fun () -> Unix.link fresh path)
    with
    | () -> Ok (Held { path; holder })
    | exception Unix.Unix_error (Unix.EEXIST, _, _) -> (
        match (current ~project, tries) with
        | Live running, _ -> Ok (Running running)
        | Stale, 0 -> Error (`Lock (Unwritable ("a stale lock stays at " ^ path)))
        | Stale, _ ->
            (try Sys.remove path with Sys_error _ -> ());
            attempt (tries - 1))
    | exception Unix.Unix_error (problem, _, _) -> Error (`Lock (Unwritable (Unix.error_message problem)))
    | exception Sys_error report -> Error (`Lock (Unwritable report))
  in
  attempt 3

let serving t address =
  match read t.path with
  | Some { pid; _ } when pid = t.holder.pid -> ( try Sys.rename (written t.path { t.holder with at = Serving address }) t.path with Sys_error _ -> ())
  | Some _ | None -> ()

let release t =
  match read t.path with
  | Some { pid; _ } when pid = t.holder.pid -> ( try Sys.remove t.path with Sys_error _ -> ())
  | Some _ | None -> ()
