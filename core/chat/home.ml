type identity = { project : Ulid.t; checkout : Ulid.t } [@@deriving to_json]

module Stored = struct
  open Derived.Lenient

  type t = { project : Ulid.t option; [@option] checkout : Ulid.t option; [@option] id : Ulid.t option [@option] } [@@deriving of_json]
end
type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

let absolute dir = match Unix.realpath dir with path -> path | exception Unix.Unix_error _ -> dir

let git dir arguments =
  match Git_program.read ~input:Inherit ~errors:Quiet ("-C" :: dir :: arguments) In_channel.input_all with
  | Ok (Unix.WEXITED 0, output) -> Some (String.trim output)
  | Ok ((WEXITED _ | WSIGNALED _ | WSTOPPED _), _) | Error (`Git_program Git_program.Not_installed) | exception Unix.Unix_error _ -> None

let resolve dir =
  let folder = absolute dir in
  Option.value ~default:folder
    (Option.bind (git folder [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ]) (fun common ->
         if Filename.basename common = ".git" then Some (Filename.dirname common) else None))

let folder home = Filename.concat home ".teaide"
let kept home = Filename.concat (folder home) "project.json"

let stored ~home =
  let path = kept home in
  match Yojson.Safe.from_file path with
  | json ->
      let saved = Option.value ~default:{ Stored.project = None; checkout = None; id = None } (Result.to_option (Derived.read Stored.of_json json)) in
      Ok (saved.project, Option.fold ~none:saved.id ~some:Option.some saved.checkout)
  | exception Yojson.Json_error report -> Error (`Home (Unreadable { path; report }))
  | exception Sys_error _ -> Ok (None, None)

let checkout ~home = Option.bind (Result.to_option (stored ~home)) snd

let identity ~home =
  let folder = folder home and path = kept home in
  let now () = Instant.to_ms (Instant.now ()) in
  let derived () =
    match List.sort String.compare (List.filter (fun line -> line <> "") (String.split_on_char '\n' (Option.value ~default:"" (git home [ "rev-list"; "--max-parents=0"; "HEAD" ])))) with
    | root :: _ ->
        Ulid.make
          ~time:(Duration.to_ms (Duration.of_seconds (float_of_int (Option.value ~default:0 (Option.bind (git home [ "log"; "-1"; "--format=%ct"; root ]) int_of_string_opt)))))
          ~entropy:(Digestif.SHA256.to_raw_string (Digestif.SHA256.digest_string ("teaide-project/" ^ root)))
    | [] -> Ulid.fresh ~time:(now ())
  in
  Result.bind (stored ~home) (fun (project, checkout) ->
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
