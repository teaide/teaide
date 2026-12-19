open Jsonkit.Primitives
open Derived.Lenient

(** What a refusal is, as its [code] says it. *)
module Code = struct
  type t =
    | Already_a_repository [@name "already_a_repository"]
    | Auth_failed [@name "auth_failed"]
    | Bad_id [@name "bad_id"]
    | Bad_jump [@name "bad_jump"]
    | Bad_request [@name "bad_request"]
    | Bad_target [@name "bad_target"]
    | Bad_value [@name "bad_value"]
    | Bad_user [@name "bad_user"]
    | Bad_host [@name "bad_host"]
    | Bad_port [@name "bad_port"]
    | Bad_path [@name "bad_path"]
    | Clone_failed [@name "clone_failed"]
    | Command_failed [@name "command_failed"]
    | Core_late [@name "core_late"]
    | Folder_not_empty [@name "folder_not_empty"]
    | Git_failed [@name "git_failed"]
    | Name_taken [@name "name_taken"]
    | No_project [@name "no_project"]
    | Not_a_branch [@name "not_a_branch"]
    | Not_a_folder [@name "not_a_folder"]
    | Not_a_name [@name "not_a_name"]
    | Only_agents_ask [@name "only_agents_ask"]
    | Only_agents_branch [@name "only_agents_branch"]
    | Only_agents_move [@name "only_agents_move"]
    | Only_agents_unbranch [@name "only_agents_unbranch"]
    | Only_agents_work [@name "only_agents_work"]
    | Outside_search_roots [@name "outside_search_roots"]
    | Project_access_declined [@name "project_access_declined"]
    | Scratch_command [@name "scratch_command"]
    | Unbracketed_ipv6 [@name "unbracketed_ipv6"]
    | Binary_mismatch [@name "binary_mismatch"]
    | Build_incomplete [@name "build_incomplete"]
    | Build_unreadable [@name "build_unreadable"]
    | Bundle_failed [@name "bundle_failed"]
    | Checksum_mismatch [@name "checksum_mismatch"]
    | Core_closed [@name "core_closed"]
    | Core_failed [@name "core_failed"]
    | Core_refused [@name "core_refused"]
    | Core_unreachable [@name "core_unreachable"]
    | Daemon_failed [@name "daemon_failed"]
    | Daemon_unreachable [@name "daemon_unreachable"]
    | Disconnected [@name "disconnected"]
    | Extra_argument [@name "extra_argument"]
    | Failed [@name "failed"]
    | Folder_missing [@name "folder_missing"]
    | Host_key_changed [@name "host_key_changed"]
    | Host_key_unknown [@name "host_key_unknown"]
    | Host_offline [@name "host_offline"]
    | Host_unreachable [@name "host_unreachable"]
    | Install_failed [@name "install_failed"]
    | Missing_argument [@name "missing_argument"]
    | Missing_value [@name "missing_value"]
    | No_daemon [@name "no_daemon"]
    | Not_a_directory [@name "not_a_directory"]
    | Ssh_failed [@name "ssh_failed"]
    | Target_empty [@name "target_empty"]
    | Tool_refused [@name "tool_refused"]
    | Unknown_flag [@name "unknown_flag"]
    | Unknown_host [@name "unknown_host"]
    | Unknown_machine [@name "unknown_machine"]
    | Unknown_project [@name "unknown_project"]
    | Unknown_verb [@name "unknown_verb"]
    | Unsafe_remote_home [@name "unsafe_remote_home"]
  [@@deriving json] [@@compact_variants]
end

type t = {
  code : string;
  verb : string option; [@option] [@drop_default]
  flag : string option; [@option] [@drop_default]
  argument : string option; [@option] [@drop_default]
  value : string option; [@option] [@drop_default]
  expected : string option; [@option] [@drop_default]
  given : string option; [@option] [@drop_default]
  text : string option; [@option] [@drop_default]
  local : string option; [@option] [@drop_default]
  remote : string option option; [@option] [@drop_default]
  local_protocol : int option; [@option] [@drop_default]
  remote_protocol : Derived.Foreign.t option; [@option] [@drop_default]
  project : string option; [@option] [@drop_default]
  host : string option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  missing : string option; [@option] [@drop_default]
  status : Derived.Foreign.t option; [@option] [@drop_default]
  build : string option; [@option] [@drop_default]
  output : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
  problem : Derived.Foreign.t option; [@option] [@drop_default]
  fix : string option; [@option] [@drop_default]
  file : string option; [@option] [@drop_default]
}
[@@deriving json]

let coded code =
  {
    code = Derived.Word.said Code.to_json code;
    verb = None;
    flag = None;
    argument = None;
    value = None;
    expected = None;
    given = None;
    text = None;
    local = None;
    remote = None;
    local_protocol = None;
    remote_protocol = None;
    project = None;
    host = None;
    path = None;
    missing = None;
    status = None;
    build = None;
    output = None;
    report = None;
    problem = None;
    fix = None;
    file = None;
  }

let json fault = (to_json fault :> Yojson.Safe.t)
let read json = Result.to_option (Derived.read of_json json)
let code json = Option.bind (read json) (fun fault -> Derived.Word.read Code.of_json fault.code)
