open Jsonkit.Primitives

type cause = Stopped of string | Damaged | Unfetched of string

type t =
  | Unreachable of { host : string; report : string }
  | Key_unknown of { host : string }
  | Key_changed of { host : string }
  | No_build of { remote : string option; fix : string }
  | Unpublished of { host : string; version : string; held : string option }
  | Not_installed of { host : string; cause : cause }
  | No_key of { host : string }
  | No_daemon
  | Refused of { code : string; report : string }

(** The word a caller knows a failure by; one the daemon answered in its own words keeps the daemon's. *)
type kind =
  | Not_reached [@name "unreachable"]
  | New_key [@name "host_key_unknown"]
  | Other_key [@name "host_key_changed"]
  | Unbuilt [@name "no_build"]
  | Uninstalled [@name "not_installed"]
  | Keyless [@name "no_key"]
  | Daemonless [@name "no_daemon"]
[@@deriving to_json] [@@compact_variants]

(** A failure as a caller reads it. *)
type told = { code : string; exit : int; why : string } [@@deriving to_json]

let of_json ~host json =
  let fault = Option.value ~default:(Fault.coded Failed) (Fault.read json) in
  let report = Option.value ~default:"" (List.find_map Fun.id [ fault.report; fault.output; fault.fix ]) in
  match Derived.Word.read Fault.Code.of_json fault.code with
  | Some (Ssh_failed | Host_unreachable | Core_unreachable | Core_closed | Core_silent) -> Unreachable { host; report }
  | Some Host_key_unknown -> Key_unknown { host }
  | Some Host_key_changed -> Key_changed { host }
  | Some Binary_mismatch ->
      Option.fold
        ~none:
          (No_build
             { remote = Option.join fault.remote; fix = Option.value ~default:"build TeaIDE on a machine like it, run `teaide bundle FILE` there, and put the file in ~/.teaide/bundles" fault.fix })
        ~some:(fun version -> Unpublished { host; version; held = fault.given })
        fault.expected
  | Some Install_failed -> Not_installed { host; cause = Stopped report }
  | Some (Checksum_mismatch | Build_incomplete) -> Not_installed { host; cause = Damaged }
  | Some Download_failed -> Not_installed { host; cause = Unfetched report }
  | Some Auth_failed -> No_key { host }
  | Some (No_daemon | Daemon_unreachable) -> No_daemon
  | Some
      ( Bad_id | Bad_request | Bad_value | Bad_user | Bad_host | Bad_port | Bad_path | Unbracketed_ipv6 | Build_unreadable | Bundle_failed | Core_failed
      | Core_refused | Daemon_failed | Disconnected | Extra_argument | Failed | Folder_missing | Host_offline | Missing_argument | Missing_value
      | Not_a_directory | Target_empty | Tool_refused | Unknown_flag | Unknown_host | Unknown_project | Unknown_verb
      | Already_a_repository | Bad_jump | Bad_target | Clone_failed | Command_failed | Core_late | Folder_not_empty | Git_failed | Name_taken | No_project
      | Not_a_branch | Not_a_folder | Not_a_name | Only_agents_ask | Only_agents_branch | Only_agents_diff | Only_agents_groom | Only_agents_help | Only_agents_model | Only_agents_move | Only_agents_plan | Only_agents_unbranch | Only_agents_work | Only_agents_review | Not_a_pull
      | Outside_search_roots | Project_access_declined | Scratch_command | Unknown_machine | Unsafe_remote_home )
  | None ->
      Refused { code = fault.code; report = Option.value ~default:(Yojson.Safe.to_string json) (Derived.Words.spoken (Some report)) }

let explained =
  let told ~before ~after report = Option.fold ~none:"" ~some:(fun report -> before ^ report ^ after) (Derived.Words.spoken (Some report)) in
  function
  | Unreachable { host; report } ->
      "ssh could not reach " ^ host ^ told ~before:" (" ~after:")" report ^ ". Check the name, the network or the VPN, and that sshd runs there."
  | Key_unknown { host } ->
      host ^ "'s host key is not in your known_hosts yet. Check its fingerprint with `ssh " ^ host ^ "`, or let TeaIDE trust this new key once (ssh's accept-new)."
  | Key_changed { host } ->
      host ^ "'s host key changed since you last connected, so ssh refused it; someone may be in the middle. If you know why it changed, remove the old key with `ssh-keygen -R "
      ^ host ^ "` and connect again. TeaIDE never trusts a changed key."
  | No_build { remote; fix } -> "There is no TeaIDE build for " ^ Option.value ~default:"that machine's OS and processor" remote ^ ": " ^ fix ^ "."
  | Unpublished { host; version; held } ->
      "TeaIDE " ^ version ^ ", which runs on this computer, is not published for " ^ host ^ " yet, so there is nothing to install there. Connect again once it is out"
      ^ Option.fold ~none:"." ~some:(fun held -> ", or open TeaIDE " ^ held ^ " here: " ^ host ^ " has that one.") held
  | Not_installed { host; cause = Stopped report } ->
      "TeaIDE did not install on " ^ host ^ told ~before:". That machine said: " ~after:"" report ^ ". Check the free space and your rights in its home folder there, then connect again."
  | Not_installed { host; cause = Damaged } -> "What arrived on " ^ host ^ " is not the whole of TeaIDE, so it was not started. Connect again to copy it afresh."
  | Not_installed { host; cause = Unfetched why } ->
      "Neither this computer nor " ^ host ^ " could download TeaIDE" ^ told ~before:" (" ~after:")" why ^ ". Check the internet connection and connect again in a minute."
  | No_key { host } -> "ssh could not sign in to " ^ host ^ ": no key in your ssh agent is accepted there. Add one with `ssh-add`; TeaIDE never asks for a password."
  | No_daemon -> "This project does not run under TeaIDE's daemon, so it reaches no other machine. Open it with `teaide open`."
  | Refused { code; report } -> code ^ ": " ^ report

let exit_code = function Unreachable _ -> 10 | Key_unknown _ | Key_changed _ -> 11 | No_build _ | Unpublished _ | Not_installed _ -> 12 | No_key _ -> 13 | No_daemon -> 3 | Refused _ -> 1

let to_json failure =
  told_to_json
    {
      code =
        (let ours kind = Derived.Word.said kind_to_json kind in
        match failure with
        | Unreachable _ -> ours Not_reached
        | Key_unknown _ -> ours New_key
        | Key_changed _ -> ours Other_key
        | No_build _ | Unpublished _ -> ours Unbuilt
        | Not_installed _ -> ours Uninstalled
        | No_key _ -> ours Keyless
        | No_daemon -> ours Daemonless
        | Refused { code; _ } -> code);
      exit = exit_code failure;
      why = explained failure;
    }
