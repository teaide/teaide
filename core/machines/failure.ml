open Jsonkit.Primitives

type t =
  | Unreachable of { host : string; report : string }
  | Key_unknown of { host : string }
  | Key_changed of { host : string }
  | No_build of { remote : string option; fix : string }
  | No_key of { host : string }
  | No_daemon
  | Refused of { code : string; report : string }

(** A failure as a caller reads it. *)
type told = { code : string; exit : int; why : string } [@@deriving to_json]

let of_json ~host json =
  let fault = Option.value ~default:(Node.Fault.coded Failed) (Node.Fault.read json) in
  let report = Option.value ~default:"" (List.find_map Fun.id [ fault.report; fault.output; fault.fix ]) in
  match Derived.Word.read Node.Fault.Code.of_json fault.code with
  | Some (Ssh_failed | Host_unreachable | Core_unreachable | Core_closed) -> Unreachable { host; report }
  | Some Host_key_unknown -> Key_unknown { host }
  | Some Host_key_changed -> Key_changed { host }
  | Some Binary_mismatch ->
      No_build
        { remote = Option.join fault.remote; fix = Option.value ~default:"build TeaIDE on a machine like it, run `teaide bundle FILE` there, and put the file in ~/.teaide/bundles" fault.fix }
  | Some (Install_failed | Checksum_mismatch | Build_incomplete) ->
      No_build { remote = None; fix = "installing TeaIDE there failed (" ^ fault.code ^ (match report with "" -> "" | report -> ": " ^ report) ^ "); connect again, or install it there with `teaide bundle`" }
  | Some Download_failed ->
      No_build
        {
          remote = None;
          fix = "neither this machine nor the host could download the release (" ^ report ^ "); connect again once one of them reaches the internet, or put a bundle in ~/.teaide/bundles";
        }
  | Some Auth_failed -> No_key { host }
  | Some (No_daemon | Daemon_unreachable) -> No_daemon
  | Some
      ( Bad_id | Bad_request | Bad_value | Bad_user | Bad_host | Bad_port | Bad_path | Unbracketed_ipv6 | Build_unreadable | Bundle_failed | Core_failed
      | Core_refused | Daemon_failed | Disconnected | Extra_argument | Failed | Folder_missing | Host_offline | Missing_argument | Missing_value
      | Not_a_directory | Target_empty | Tool_refused | Unknown_flag | Unknown_host | Unknown_project | Unknown_verb
      | Already_a_repository | Bad_jump | Bad_target | Clone_failed | Command_failed | Core_late | Folder_not_empty | Git_failed | Name_taken | No_project
      | Not_a_branch | Not_a_folder | Not_a_name | Only_agents_ask | Only_agents_branch | Only_agents_diff | Only_agents_groom | Only_agents_move | Only_agents_plan | Only_agents_unbranch | Only_agents_work
      | Outside_search_roots | Project_access_declined | Scratch_command | Unknown_machine | Unsafe_remote_home )
  | None ->
      Refused { code = fault.code; report = match report with "" -> Yojson.Safe.to_string json | report -> report }

let explained = function
  | Unreachable { host; report } ->
      "ssh could not reach " ^ host ^ (match report with "" -> "" | report -> " (" ^ report ^ ")") ^ ". Check the name, the network or the VPN, and that sshd runs there."
  | Key_unknown { host } ->
      host ^ "'s host key is not in your known_hosts yet. Check its fingerprint with `ssh " ^ host ^ "`, or let TeaIDE trust this new key once (ssh's accept-new)."
  | Key_changed { host } ->
      host ^ "'s host key changed since you last connected, so ssh refused it; someone may be in the middle. If you know why it changed, remove the old key with `ssh-keygen -R "
      ^ host ^ "` and connect again. TeaIDE never trusts a changed key."
  | No_build { remote; fix } -> "There is no TeaIDE build for " ^ Option.value ~default:"that machine's OS and processor" remote ^ ": " ^ fix ^ "."
  | No_key { host } -> "ssh could not sign in to " ^ host ^ ": no key in your ssh agent is accepted there. Add one with `ssh-add`; TeaIDE never asks for a password."
  | No_daemon -> "This project does not run under TeaIDE's daemon, so it reaches no other machine. Open it with `teaide open`."
  | Refused { code; report } -> code ^ ": " ^ report

let exit_code = function Unreachable _ -> 10 | Key_unknown _ | Key_changed _ -> 11 | No_build _ -> 12 | No_key _ -> 13 | No_daemon -> 3 | Refused _ -> 1

let to_json failure =
  told_to_json
    {
      code =
        (match failure with
        | Unreachable _ -> "unreachable"
        | Key_unknown _ -> "host_key_unknown"
        | Key_changed _ -> "host_key_changed"
        | No_build _ -> "no_build"
        | No_key _ -> "no_key"
        | No_daemon -> "no_daemon"
        | Refused { code; _ } -> code);
      exit = exit_code failure;
      why = explained failure;
    }
