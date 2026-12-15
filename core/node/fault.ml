open Jsonkit.Primitives
open Derived.Lenient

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
    code;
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
let code json = Option.fold ~none:"failed" ~some:(fun fault -> fault.code) (read json)
