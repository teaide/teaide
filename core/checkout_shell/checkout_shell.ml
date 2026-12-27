open Lwt.Syntax

let git ?input folder arguments =
  Lwt.map
    (function Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> Some out | Ok _ | Error (`Git_program _) -> None)
    (Git_program.run ?input ~env:[ ("GIT_OPTIONAL_LOCKS", "0") ] ([ "-C"; folder; "-c"; "core.fsmonitor=" ] @ arguments))

let split separator out = List.filter (fun part -> String.length part > 0) (String.split_on_char separator out)

module Checkout = struct
  type t = { folder : string; prefix : string; head : string; kept : string list }

  let of_folder folder =
    match Unix.realpath folder with
    | exception Unix.Unix_error _ -> Lwt.return_none
    | folder ->
        let* place = git folder [ "rev-parse"; "--show-prefix"; "--verify"; "HEAD" ]
        and* own = git folder [ "rev-parse"; "--path-format=absolute"; "--git-dir"; "--git-common-dir" ] in
        let+ modules = git folder [ "config"; "-z"; "--file"; ".gitmodules"; "--get-regexp"; "\\.path$" ] in
        (match (Option.map (String.split_on_char '\n') place, own) with
        | Some (prefix :: head :: _), Some own ->
            let submodules =
              List.filter_map
                (fun entry -> Option.map (fun at -> String.sub entry (at + 1) (String.length entry - at - 1)) (String.index_opt entry '\n'))
                (split '\000' (Option.value ~default:"" modules))
            in
            Some
              {
                folder;
                prefix;
                head;
                kept =
                  split '\n' own
                  @ List.map (fun path -> List.fold_left Filename.concat folder [ path; ".git" ]) submodules;
              }
        | (Some _ | None), (Some _ | None) -> None)
end

type writing = Nothing | Files
type ending = Exited of Exit_status.t | Overran of Duration.t | Halted
type record = Recorded of Tools.change list | Untold
type t = { output : string; ending : ending; record : record }
type error = No_sandbox | Barred of string
type limits = { within : Duration.t; halted : unit Lwt.t }

(** Settings in a checkout that something outside the sandbox obeys. *)
module Settings = struct
  type t =
    | Git [@name ".git"]
    | Teaide [@name ".teaide"]
    | Teagent [@name ".teagent"]
    | Claude [@name ".claude"]
    | Codex [@name ".codex"]
    | Cursor [@name ".cursor"]
    | Mcp [@name ".mcp.json"]
    | Envrc [@name ".envrc"]
    | Vscode [@name ".vscode"]
  [@@deriving to_json, enumerate] [@@compact_variants]
end

(** The files of [.teaide] an agent may read. *)
module Shared = struct
  type t =
    | Rules [@name "rules"]
    | Threads [@name "threads"]
    | Workspace [@name "workspace"]
    | Brief [@name "brief.md"]
  [@@deriving to_json, enumerate] [@@compact_variants]
end

(** The folders of the home folder's secret places that hold the person's skills, which a command may read. *)
module Skill_folder = struct
  type t = Codex [@name ".codex/skills"] | Claude [@name ".claude/skills"] [@@deriving to_json, enumerate] [@@compact_variants]
end

(** A variable of TeaIDE's environment a command is given; any other may hold a key. *)
module Variable = struct
  type t =
    | Path [@name "PATH"]
    | Home [@name "HOME"]
    | User [@name "USER"]
    | Logname [@name "LOGNAME"]
    | Shell [@name "SHELL"]
    | Lang [@name "LANG"]
    | Language [@name "LANGUAGE"]
    | Lc_all [@name "LC_ALL"]
    | Lc_ctype [@name "LC_CTYPE"]
    | Term [@name "TERM"]
    | Tz [@name "TZ"]
    | Opamroot [@name "OPAMROOT"]
    | Opam_switch_prefix [@name "OPAM_SWITCH_PREFIX"]
    | Ocamlpath [@name "OCAMLPATH"]
    | Ocamlfind_conf [@name "OCAMLFIND_CONF"]
    | Caml_ld_library_path [@name "CAML_LD_LIBRARY_PATH"]
    | Ocaml_toplevel_path [@name "OCAML_TOPLEVEL_PATH"]
    | Manpath [@name "MANPATH"]
    | Pkg_config_path [@name "PKG_CONFIG_PATH"]
    | Cargo_home [@name "CARGO_HOME"]
    | Rustup_home [@name "RUSTUP_HOME"]
    | Gopath [@name "GOPATH"]
    | Goroot [@name "GOROOT"]
    | Java_home [@name "JAVA_HOME"]
    | Nvm_dir [@name "NVM_DIR"]
    | Node_path [@name "NODE_PATH"]
    | Pyenv_root [@name "PYENV_ROOT"]
    | Virtual_env [@name "VIRTUAL_ENV"]
    | Developer_dir [@name "DEVELOPER_DIR"]
    | Sdkroot [@name "SDKROOT"]
  [@@deriving to_json, enumerate] [@@compact_variants]
end

(** The checkout as git told it before a command ran: at most 64 MB of its files, those git tracks first, and none over
    8 MB, so that a dump lying in the project is never held. *)
module Before = struct
  type side = Absent | Held of string | Unreadable

  type t = (string * side) list

  let most_of_one = 8 * 1024 * 1024
  let most_of_all = 64 * 1024 * 1024

  let side ~room folder path =
    let file = Filename.concat folder path in
    match Unix.lstat file with
    | exception Unix.Unix_error _ -> Absent
    | _ -> (
        match (Unix.stat file).st_size > min room most_of_one with
        | true | (exception Unix.Unix_error _) -> Unreadable
        | false -> ( match In_channel.with_open_bin file In_channel.input_all with text -> Held text | exception Sys_error _ -> Unreadable))

  let differing (checkout : Checkout.t) =
    let+ tracked = git checkout.folder [ "diff"; "--name-only"; "--no-renames"; "--relative"; "--ignore-submodules=all"; "-z"; checkout.head; "--"; "." ]
    and+ untracked = git checkout.folder [ "ls-files"; "--others"; "--exclude-standard"; "-z"; "--"; "." ] in
    Option.bind tracked (fun tracked -> Option.map (fun untracked -> split '\000' tracked @ split '\000' untracked) untracked)

  let taken (checkout : Checkout.t) =
    let kept (room, sides) path =
      let side = side ~room checkout.folder path in
      ((match side with Held text -> room - String.length text | Absent | Unreadable -> room), (path, side) :: sides)
    in
    Lwt.map (Option.map (fun paths -> snd (List.fold_left kept (most_of_all, []) paths))) (differing checkout)

  (** A committed file as git stores it. *)
  type stored = { path : string; blob : string; size : int }

  let committed (checkout : Checkout.t) paths =
    let lines each items = String.concat "" (List.map (fun item -> each item ^ "\n") items) in
    let asked = List.filter (fun path -> not (String.contains path '\n')) paths in
    let* found = git ~input:(lines (fun path -> Printf.sprintf "%s:%s%s" checkout.head checkout.prefix path) asked) checkout.folder [ "cat-file"; "--batch-check=%(objectname) %(objectsize)" ] in
    let stored path line = Scanf.sscanf_opt line "%s %d%!" (fun blob size -> { path; blob; size }) in
    let fits (room, kept) file = if file.size > min room most_of_one then (room, kept) else (room - file.size, file :: kept) in
    let told found =
      let found = List.filteri (fun at _ -> at < List.length asked) (String.split_on_char '\n' found) in
      if List.compare_lengths found asked <> 0 then Lwt.return_none
      else
        let known = List.filter_map Fun.id (List.map2 stored asked found) in
        let held = List.rev (snd (List.fold_left fits (most_of_all, []) known)) in
        let mark = Printf.sprintf "teaide-%s" (Digest.to_hex (Digest.string (String.concat " " (string_of_float (Unix.gettimeofday ()) :: List.map (fun file -> file.blob) held)))) in
        let+ texts =
          match held with
          | [] -> Lwt.return_some ""
          | _ :: _ ->
              git ~input:(lines (fun file -> Printf.sprintf "%s %s%s\n%s %s" file.blob checkout.prefix file.path mark mark) held) checkout.folder [ "cat-file"; "--filters"; "--batch=" ]
        in
        Option.bind texts (fun texts ->
            let parted = List.map (fun text -> String.sub text 1 (String.length text - 1)) (Re.split (Re.compile (Re.str (Printf.sprintf "\n%s missing\n" mark))) texts) in
            if List.compare_lengths parted held <> 0 then None
            else
              let sides = Hashtbl.create 64 in
              List.iter (fun path -> if String.contains path '\n' then Hashtbl.replace sides path Unreadable) paths;
              List.iter (fun file -> Hashtbl.replace sides file.path Unreadable) known;
              List.iter2 (fun file text -> Hashtbl.replace sides file.path (Held text)) held parted;
              Some (fun path -> Option.value ~default:Absent (Hashtbl.find_opt sides path)))
    in
    Option.fold ~none:Lwt.return_none ~some:told found

  let changes (checkout : Checkout.t) (t : t) =
    let earlier = Hashtbl.create 64 in
    List.iter (fun (path, side) -> Hashtbl.replace earlier path side) t;
    let* now = differing checkout in
    let compared now =
      let after = List.map (fun path -> (path, side ~room:most_of_one checkout.folder path)) (List.sort_uniq String.compare (now @ List.map fst t)) in
      let asked = List.filter_map (fun (path, after) -> match (after, Hashtbl.mem earlier path) with Unreadable, _ | _, true -> None | (Absent | Held _), false -> Some path) after in
      Lwt.map
        (Option.map (fun committed ->
             List.filter_map
               (fun (path, after) ->
                 let before = match after with Unreadable -> Unreadable | Absent | Held _ -> Option.value ~default:(committed path) (Hashtbl.find_opt earlier path) in
                 match (Tools.Path.of_string path, before, after) with
                 | Error (`Tools _), _, _ | _, Unreadable, _ | _, _, Unreadable | _, Absent, Absent -> None
                 | _, Held before, Held after when String.equal before after -> None
                 | Ok path, Held before, Held after -> Some { Tools.path; before = Some before; after = Some after }
                 | Ok path, Held before, Absent -> Some { path; before = Some before; after = None }
                 | Ok path, Absent, Held after -> Some { path; before = None; after = Some after })
               after))
        (match asked with [] -> Lwt.return_some (fun _ -> Absent) | _ :: _ -> committed checkout asked)
    in
    Option.fold ~none:Lwt.return_none ~some:compared now
end

let real path = match Unix.realpath path with path -> Some path | exception Unix.Unix_error _ -> None
let at_home path = Option.bind (Sys.getenv_opt (Derived.Word.said Variable.to_json Home)) (fun home -> real (Filename.concat home path))

let dotenvs (checkout : Checkout.t) =
  Lwt.map
    (fun listed -> List.map (Filename.concat checkout.folder) (split '\000' (Option.value ~default:"" listed)))
    (git checkout.folder [ "ls-files"; "--cached"; "--others"; "--directory"; "-z"; "--"; ":(glob)**/.env"; ":(glob)**/.env.*"; ":(exclude,glob)**/*.example"; ":(exclude,glob)**/*.sample"; ":(exclude,glob)**/*.template"; ":(exclude,glob)**/*.dist" ])

let recorded work = Duration.timeout (Duration.of_seconds 10.) ~late:None work

let within folder path = String.equal folder path || String.starts_with ~prefix:(folder ^ Filename.dir_sep) path

type place = Its_file | Setting | Outside

let place (checkout : Checkout.t) path =
  let rec settled path = match real path with Some path -> path | None -> Filename.concat (settled (Filename.dirname path)) (Filename.basename path) in
  let path = settled (match Filename.is_relative path with true -> Filename.concat checkout.folder path | false -> path) in
  match within checkout.folder path with
  | false -> Outside
  | true ->
      let inside = String.sub path (String.length checkout.folder) (String.length path - String.length checkout.folder) in
      let names = List.map String.lowercase_ascii (split '/' inside) in
      let settings = List.map (Derived.Word.said Settings.to_json) Settings.all in
      if List.exists (fun name -> List.mem name settings) names then Setting else Its_file

module Closed = struct
  type t = { secret : string list; fixed : string list }

  (** What a runtime keeps in its own folder that no command should read; the rest it needs itself. *)
  module Kept = struct
    type t =
      | Claude_login [@name ".credentials.json"]
      | Claude_projects [@name "projects"]
      | Claude_settings [@name "settings.json"]
      | Claude_pasted [@name "paste-cache"]
      | Claude_files [@name "file-history"]
      | History [@name "history.jsonl"]
      | Codex_login [@name "auth.json"]
      | Codex_config [@name "config.toml"]
      | Codex_sessions [@name "sessions"]
      | Codex_archived [@name "archived_sessions"]
    [@@deriving to_json, enumerate] [@@compact_variants]
  end

  let of_checkout (checkout : Checkout.t) =
    let children folder = match Sys.readdir folder with names -> List.map (Filename.concat folder) (Array.to_list names) | exception Sys_error _ -> [] in
    let rec around path =
      if String.equal path checkout.folder then [] else if within path checkout.folder then List.concat_map around (List.filter_map real (children path)) else [ path ]
    in
    let kept_by_runtime folder = List.filter_map (fun kept -> real (Filename.concat folder (Derived.Word.said Kept.to_json kept))) Kept.all in
    let at_home =
      List.concat_map
        (fun (secret : Shell_reach.Secret.t) ->
          let found = match secret with Processes | Dotenv -> None | _ -> at_home (Shell_reach.Secret.path secret) in
          match secret with
          | Claude | Codex -> List.concat_map kept_by_runtime (Option.to_list found)
          | _ -> List.concat_map around (Option.to_list found))
        Shell_reach.Secret.all
    in
    let moved = List.concat_map (fun name -> List.concat_map kept_by_runtime (Option.to_list (Sys.getenv_opt name))) [ "CLAUDE_CONFIG_DIR"; "CODEX_HOME" ] in
    let shared = List.map (Derived.Word.said Shared.to_json) Shared.all in
    let ours = List.filter (fun path -> not (List.mem (Filename.basename path) shared)) (children (Filename.concat checkout.folder (Derived.Word.said Settings.to_json Teaide))) in
    let+ dotenvs = dotenvs checkout in
    {
      secret = List.sort_uniq String.compare (at_home @ moved @ ours @ dotenvs);
      fixed = List.filter_map (fun settings -> match settings with Settings.Git -> None | _ -> Some (Filename.concat checkout.folder (Derived.Word.said Settings.to_json settings))) Settings.all;
    }
end

module Watched = struct
  type t = { checkout : Checkout.t; mutable before : Before.t option }

  let looked t = Lwt.map (fun before -> t.before <- before) (recorded (Before.taken t.checkout))

  let of_checkout checkout =
    let t = { checkout; before = None } in
    Lwt.map (fun () -> t) (looked t)

  let changed t =
    let* changes = Option.fold ~none:Lwt.return_none ~some:(fun before -> recorded (Before.changes t.checkout before)) t.before in
    Lwt.map (fun () -> Option.fold ~none:Untold ~some:(fun changes -> Recorded changes) changes) (looked t)
end

(** The system's sandbox program, by where it is. *)
module Sandbox = struct
  type t = Seatbelt [@name "/usr/bin/sandbox-exec"] | Bubblewrap [@name "/usr/bin/bwrap"] [@@deriving to_json, enumerate] [@@compact_variants]

  (** What the sandbox lets a command reach, as real paths. *)
  type reach = { checkout : Checkout.t; writing : writing; scratch : string; secret : string list; opened : string list; fixed : string list }

  (** How bwrap shows a path of the machine. *)
  type binding = Read_only [@name "--ro-bind"] | Writable [@name "--bind"] [@@deriving to_json] [@@compact_variants]

  let program t = Derived.Word.said to_json t

  let placeholders t { writing; fixed; _ } =
    match (t, writing) with
    | Bubblewrap, Files -> List.filter (fun path -> not (Sys.file_exists path)) fixed
    | Bubblewrap, Nothing | Seatbelt, (Nothing | Files) -> []

  let sealed t ({ checkout; writing; scratch; secret; opened; fixed } as reach) =
    let seatbelt () =
      let subpaths paths = String.concat " " (List.map (Printf.sprintf "(subpath %S)") paths) in
      let rule verdict paths = match paths with [] -> "" | _ :: _ -> Printf.sprintf "(%s %s)\n" verdict (subpaths paths) in
      let dotenv ending = Printf.sprintf "(require-all (subpath %S) (regex #\"/[.]env%s$\"))" checkout.folder ending in
      let writable = match writing with Nothing -> [ scratch ] | Files -> [ scratch; checkout.folder ] in
      [
        "-p";
        "(version 1)\n(deny default)\n(allow process-exec process-fork)\n(allow signal (target same-sandbox))\n\
         (allow process-info* (target self))\n(allow sysctl-read)\n(allow file-read*)\n\
         (allow file-ioctl (literal \"/dev/null\") (regex #\"^/dev/fd/\") (regex #\"^/dev/tty\"))\n\
         (allow mach-lookup (global-name \"com.apple.system.opendirectoryd.libinfo\") \
         (global-name \"com.apple.system.notification_center\") (global-name \"com.apple.system.logger\"))\n\
         (allow ipc-posix-shm-read-data ipc-posix-shm-read-metadata)\n"
        ^ rule "deny file-read*" secret
        ^ rule "allow file-read*" [ checkout.folder ]
        ^ rule "deny file-read*" [ Filename.concat checkout.folder (Derived.Word.said Settings.to_json Teaide) ]
        ^ rule "allow file-read*" opened
        ^ Printf.sprintf "(deny file-read* %s %s)\n(allow file-read* %s)\n" (dotenv "") (dotenv "[.][^/]*") (dotenv "[.]([^/]*[.])?(example|sample|template|dist)")
        ^ rule "allow file-write*" writable
        ^ "(allow file-write* (literal \"/dev/null\") (literal \"/dev/zero\") (regex #\"^/dev/fd/\") (regex #\"^/dev/tty\") \
           (regex #\"^/private/tmp/diff[.][^/]+$\"))\n"
        ^ rule "deny file-write*" fixed;
      ]
    in
    let bubblewrap () =
      let masked path = match Sys.is_directory path with true -> [ "--tmpfs"; path ] | false -> [ "--ro-bind"; "/dev/null"; path ] | exception Sys_error _ -> [] in
      let there paths = List.filter Sys.file_exists paths in
      let bound binding path = [ Derived.Word.said binding_to_json binding; path; path ] in
      let+ dotenvs = dotenvs checkout in
      [ "--ro-bind"; "/"; "/"; "--dev"; "/dev"; "--proc"; "/proc"; "--tmpfs"; "/tmp" ]
      @ List.concat_map (fun path -> [ "--tmpfs"; path ]) (there [ "/run" ])
      @ List.concat_map masked secret
      @ bound (match writing with Nothing -> Read_only | Files -> Writable) checkout.folder
      @ List.concat_map (bound Read_only) (there fixed)
      @ List.concat_map (fun path -> [ Derived.Word.said binding_to_json Read_only; "/dev/null"; path ]) (placeholders t reach)
      @ List.concat_map masked (there [ Filename.concat checkout.folder (Derived.Word.said Settings.to_json Teaide) ])
      @ List.concat_map (bound Read_only) opened
      @ List.concat_map masked dotenvs
      @ bound Writable scratch
      @ [ "--chdir"; checkout.folder; "--unshare-all"; "--die-with-parent" ]
    in
    match t with Seatbelt -> Lwt.return (seatbelt ()) | Bubblewrap -> bubblewrap ()
end

let run (checkout : Checkout.t) writing { within; halted } command =
  match List.find_opt (fun sandbox -> Sys.file_exists (Sandbox.program sandbox)) Sandbox.all with
  | None -> Lwt.return_error (`Checkout_shell No_sandbox)
  | Some sandbox ->
      let scratch = Unix.realpath (Filename.temp_dir "teaide-shell" "") in
      let inside path = Filename.concat checkout.folder path in
      let reach =
        {
          Sandbox.checkout;
          writing;
          scratch;
          secret =
            List.filter_map
              (fun (secret : Shell_reach.Secret.t) ->
                match secret with
                | Processes | Dotenv -> None
                | _ -> at_home (Shell_reach.Secret.path secret))
              Shell_reach.Secret.all;
          opened = List.filter_map (fun shared -> real (List.fold_left Filename.concat checkout.folder [ Derived.Word.said Settings.to_json Teaide; Derived.Word.said Shared.to_json shared ])) Shared.all
            @ List.filter_map (fun folder -> at_home (Derived.Word.said Skill_folder.to_json folder)) Skill_folder.all;
          fixed = List.sort_uniq String.compare (List.map (fun settings -> inside (Derived.Word.said Settings.to_json settings)) Settings.all @ List.filter_map real checkout.kept);
        }
      in
      let ran () =
        let+ sealed = Sandbox.sealed sandbox reach in
        let shell, arguments = Toolchain.wrapped ~root:checkout.folder "/bin/sh" [ "-c"; command ] in
        let supervised =
          "trap 'kill -9 -$job; exit 143' TERM\nif command -v setsid >/dev/null; then setsid \"$@\" </dev/null 2>&1 &\nelse set -m; \"$@\" </dev/null 2>&1 &\nfi\njob=$!\nexec 2>/dev/null\nwait $job\ncode=$?\nkill -9 -$job\nexit $code"
        in
        let env =
          Array.of_list
            (List.filter_map (fun variable -> let name = Derived.Word.said Variable.to_json variable in Option.map (fun value -> name ^ "=" ^ value) (Sys.getenv_opt name)) Variable.all
            @ List.map (fun (name, folder) -> name ^ "=" ^ Filename.concat scratch folder) [ ("TMPDIR", ""); ("XDG_CACHE_HOME", "cache"); ("PYTHONPYCACHEPREFIX", "pycache"); ("npm_config_cache", "npm"); ("PIP_CACHE_DIR", "pip") ]
            @ [ "GIT_OPTIONAL_LOCKS=0"; "npm_config_ignore_scripts=true" ])
        in
        (Lwt_process.open_process_in ~cwd:checkout.folder ~env ~stdin:`Dev_null
           ("/bin/sh", Array.of_list ([ "sh"; "-c"; supervised; "teaide"; Sandbox.program sandbox ] @ sealed @ (shell :: arguments))))
      in
      let printed = Buffer.create 4096 and kept = 200 * 1024 in
      let rec heard channel =
        let* chunk = Lwt_io.read ~count:4096 channel in
        match String.length chunk with
        | 0 -> Lwt.return_unit
        | _ ->
            Buffer.add_string printed (String.sub chunk 0 (min (String.length chunk) (kept - Buffer.length printed)));
            heard channel
      in
      let ended () =
        let placed = Sandbox.placeholders sandbox reach in
        let* process = ran () in
        Lwt.finalize
          (fun () ->
            Lwt.pick
              [
                (let* () = heard process#stdout in
                 Lwt.map (fun status -> Exited (Exit_status.of_unix status)) process#status);
                Lwt.map (fun () -> Overran within) (Duration.sleep within);
                Lwt.map (fun () -> Halted) (Lwt.protected halted);
              ])
          (fun () ->
            process#kill Sys.sigterm;
            let+ _ = process#close in
            List.iter
              (fun path -> match Unix.lstat path with { st_kind = S_REG; st_size = 0; _ } -> Unix.unlink path | _ -> () | exception Unix.Unix_error _ -> ())
              placed)
      in
      let barred ending =
        match (sandbox, ending) with
        | Sandbox.Seatbelt, _ | Bubblewrap, (Exited (Exited 0) | Overran _ | Halted) -> Lwt.return_none
        | Bubblewrap, Exited _ ->
            Lwt_process.with_process_full
              (Sandbox.program sandbox, [| "bwrap"; "--ro-bind"; "/"; "/"; "--unshare-all"; "/bin/sh"; "-c"; ":" |])
              (fun probe ->
                let* words = Lwt_io.read probe#stderr in
                Lwt.map (fun status -> match Exit_status.of_unix status with Exited 0 -> None | _ -> Some (String.trim words)) probe#status)
      in
      Lwt.finalize
        (fun () ->
          let* before = match writing with Nothing -> Lwt.return_some [] | Files -> recorded (Before.taken checkout) in
          let* ending = ended () in
          let* barred = barred ending in
          let+ changes =
            match writing with
            | Nothing -> Lwt.return_some []
            | Files -> Option.fold ~none:Lwt.return_none ~some:(fun before -> recorded (Before.changes checkout before)) before
          in
          let output =
            let text = Buffer.contents printed and clean = Buffer.create (Buffer.length printed) in
            let rec decode at =
              if at < String.length text then (
                let decoded = String.get_utf_8_uchar text at in
                Buffer.add_utf_8_uchar clean (Uchar.utf_decode_uchar decoded);
                decode (at + Uchar.utf_decode_length decoded))
            in
            decode 0;
            Buffer.contents clean
          in
          Option.fold
            ~none:(Ok { output; ending; record = Option.fold ~none:Untold ~some:(fun changes -> Recorded changes) changes })
            ~some:(fun words -> Error (`Checkout_shell (Barred words)))
            barred)
        (fun () -> Lwt.map ignore (Lwt_process.exec ("/bin/rm", [| "rm"; "-rf"; scratch |])))
