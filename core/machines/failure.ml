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
  let text key = match Yojson.Safe.Util.member key json with `String text -> Some text | _ -> None | exception Yojson.Safe.Util.Type_error _ -> None in
  let report = Option.value ~default:"" (List.find_map text [ "report"; "output"; "fix" ]) in
  match Node.Control.code json with
  | "ssh_failed" | "host_unreachable" | "core_unreachable" | "core_closed" -> Unreachable { host; report }
  | "host_key_unknown" -> Key_unknown { host }
  | "host_key_changed" -> Key_changed { host }
  | "binary_mismatch" ->
      No_build
        { remote = text "remote"; fix = Option.value ~default:"build TeaIDE on a machine like it, run `teaide bundle FILE` there, and put the file in ~/.teaide/bundles" (text "fix") }
  | ("install_failed" | "checksum_mismatch" | "build_incomplete") as code ->
      No_build { remote = None; fix = "copying this build there failed (" ^ code ^ (match report with "" -> "" | report -> ": " ^ report) ^ "); connect again, or install it there with `teaide bundle`" }
  | "auth_failed" -> No_key { host }
  | "no_daemon" | "daemon_unreachable" -> No_daemon
  | code -> Refused { code; report = match report with "" -> Yojson.Safe.to_string json | report -> report }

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
