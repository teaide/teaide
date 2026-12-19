type t = { name : Module_name.t; exposing : Exposing.t; doc : string option; imports : Import.t list; declarations : Declaration.t list }
[@@deriving eq, show]

let print t =
  let import (i : Import.t) =
    String.concat ""
      ([ "import "; Module_name.to_string i.name ]
      @ Option.fold ~none:[] ~some:(fun alias -> [ " as "; Upper.to_string alias ]) i.alias
      @ Option.fold ~none:[] ~some:(fun exposed -> [ " exposing "; Print.exposing exposed ]) i.exposing)
  in
  let parts = List.filter (function [] -> false | _ :: _ -> true) [ [ Print.header t.name t.exposing ]; Print.documented t.doc; List.map import t.imports ] in
  String.concat "\n"
    (List.concat (List.mapi (fun index part -> (match index with 0 -> [] | _ -> [ "" ]) @ part) parts)
    @ List.concat_map (fun declaration -> "" :: "" :: Print.declaration declaration) t.declarations
    @ [ "" ])
