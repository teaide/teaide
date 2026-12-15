type identity = { project : Ulid.t; checkout : Ulid.t } [@@deriving to_json]

module Stored = struct
  open Derived.Lenient

  type t = { project : Ulid.t option; [@option] checkout : Ulid.t option; [@option] id : Ulid.t option [@option] } [@@deriving of_json]
end
type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

let absolute dir = match Unix.realpath dir with path -> path | exception Unix.Unix_error _ -> dir

let git dir arguments =
  let read, write = Unix.pipe ~cloexec:true () in
  let quiet = Unix.openfile "/dev/null" [ Unix.O_WRONLY ] 0 in
  let answer =
    match Unix.create_process "git" (Array.of_list ("git" :: "-C" :: dir :: arguments)) Unix.stdin write quiet with
    | exception Unix.Unix_error _ ->
        Unix.close write;
        None
    | child ->
        Unix.close write;
        let output = In_channel.input_all (Unix.in_channel_of_descr read) in
        let rec reaped () = match Unix.waitpid [] child with _, status -> status | exception Unix.Unix_error (Unix.EINTR, _, _) -> reaped () in
        (match reaped () with Unix.WEXITED 0 -> Some (String.trim output) | WEXITED _ | WSIGNALED _ | WSTOPPED _ -> None)
  in
  Unix.close quiet;
  (try Unix.close read with Unix.Unix_error _ -> ());
  answer

let resolve dir =
  let folder = absolute dir in
  Option.value ~default:folder
    (Option.bind (git folder [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ]) (fun common ->
         if Filename.basename common = ".git" then Some (Filename.dirname common) else None))

let identity ~home =
  let folder = Filename.concat home ".teaide" in
  let path = Filename.concat folder "project.json" in
  let now () = int_of_float (Unix.gettimeofday () *. 1000.) in
  let derived () =
    match List.sort String.compare (List.filter (fun line -> line <> "") (String.split_on_char '\n' (Option.value ~default:"" (git home [ "rev-list"; "--max-parents=0"; "HEAD" ])))) with
    | root :: _ ->
        Ulid.make
          ~time:(1000 * Option.value ~default:0 (Option.bind (git home [ "log"; "-1"; "--format=%ct"; root ]) int_of_string_opt))
          ~entropy:(Digestif.SHA256.to_raw_string (Digestif.SHA256.digest_string ("teaide-project/" ^ root)))
    | [] -> Ulid.fresh ~time:(now ())
  in
  let written =
    match Yojson.Safe.from_file path with
    | json ->
        let saved = Option.value ~default:{ Stored.project = None; checkout = None; id = None } (Result.to_option (Derived.read Stored.of_json json)) in
        Ok (saved.project, Option.fold ~none:saved.id ~some:Option.some saved.checkout)
    | exception Yojson.Json_error report -> Error (`Home (Unreadable { path; report }))
    | exception Sys_error _ -> Ok (None, None)
  in
  Result.bind written (fun (project, checkout) ->
      let identity =
        { project = Option.fold ~none:(derived ()) ~some:Fun.id project; checkout = Option.fold ~none:(Ulid.fresh ~time:(now ())) ~some:Fun.id checkout }
      in
      match (project, checkout) with
      | Some _, Some _ -> Ok identity
      | None, _ | _, None -> (
          match
            (if not (Sys.file_exists folder) then Sys.mkdir folder 0o700);
            Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_text ] 0o600 path (fun channel ->
                Out_channel.output_string channel
                  (Yojson.Basic.pretty_to_string (identity_to_json identity) ^ "\n"))
          with
          | () -> Ok identity
          | exception Sys_error report -> Error (`Home (Unwritable { path; report }))))

let place ~home dir =
  let parts path = List.filter (fun part -> part <> "" && part <> ".") (String.split_on_char '/' (absolute path)) in
  let rec relative base target =
    match (base, target) with
    | b :: base, t :: target when b = t -> relative base target
    | _ -> List.map (fun _ -> "..") base @ target
  in
  Event.place
    ~worktree:(match relative (parts home) (parts dir) with [] -> "." | steps -> String.concat "/" steps)
    ~branch:(git dir [ "symbolic-ref"; "--short"; "-q"; "HEAD" ])
