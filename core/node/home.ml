type t = { root : string; run : string }

let private_folder path =
  let rec make path =
    if not (Sys.file_exists path) then (
      make (Filename.dirname path);
      try Unix.mkdir path 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())
  in
  make path;
  match Unix.lstat path with
  | { Unix.st_kind = S_DIR; st_uid; _ } when st_uid = Unix.getuid () -> Unix.chmod path 0o700
  | _ -> failwith (path ^ " is not a folder of this user (a link or another user's)")

let at root =
  let root = if Filename.is_relative root then Filename.concat (Sys.getcwd ()) root else root in
  private_folder root;
  let run =
    let near = Filename.concat root "run" in
    if String.length near <= 70 then near
    else
      Printf.sprintf "/tmp/teaide-%d-%s" (Unix.getuid ())
        (String.sub Digestif.SHA256.(to_hex (digest_string root)) 0 12)
  in
  private_folder run;
  { root; run }

let resolve () =
  at
    (Option.value
       (Option.bind (Sys.getenv_opt "TEAIDE_HOME") (function "" -> None | home -> Some home))
       ~default:(Filename.concat (Option.value ~default:"/tmp" (Sys.getenv_opt "HOME")) ".teaide"))

let socket t = Filename.concat t.run "daemon.sock"
let registry t = Filename.concat t.root "projects.json"
let cores t = Filename.concat t.root "cores.json"
let hosts t = Filename.concat t.root "hosts.json"

let logs t =
  let folder = Filename.concat t.root "logs" in
  private_folder folder;
  folder

let bundles t = Filename.concat t.root "bundles"

let general t =
  let folder = Filename.concat t.root "launcher" in
  private_folder folder;
  folder

let launcher t =
  let folder = general t in
  let state = Filename.concat folder ".teaide" in
  private_folder state;
  Out_channel.with_open_bin (Filename.concat state "integrations.json") (fun channel ->
      Out_channel.output_string channel
        "{\"integrations\": [{\"name\": \"git\", \"title\": \"Git\", \"category\": \"Code\", \"use\": \"demo\", \"demo\": {\"command\": \"teaide-mcp\", \"args\": [\"git\"]}}]}\n");
  folder

let readied t folder =
  let real path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path in
  let general = general t in
  match real folder = real general with
  | false -> None
  | true ->
      let quiet arguments = Sys.command (Filename.quote_command ~stdout:"/dev/null" ~stderr:"/dev/null" "git" ("-C" :: general :: arguments)) in
      (match quiet [ "rev-parse"; "--verify"; "--quiet"; "HEAD" ] with
      | 0 -> ()
      | _ ->
          ignore (quiet [ "init"; "--quiet"; "-b"; "main" ]);
          ignore (quiet [ "-c"; "user.name=TeaIDE"; "-c"; "user.email=teaide@localhost"; "commit"; "--quiet"; "--allow-empty"; "-m"; "General" ]));
      Some general
