val project_file : string -> string
val anthropic_key : project:string -> string option
val settings : project:string -> Protocol.project_models
val managed : project:string -> Yojson.Safe.t list option
val fields : Protocol.configured_model -> (string * Yojson.Safe.t) list
val configure : project:string -> Protocol.configured_model -> string option -> (Protocol.project_models, string) result
val choice : project:string -> Protocol.session_ref -> Protocol.configured_model option
val record : project:string -> Protocol.session_ref -> Protocol.configured_model option -> (unit, string) result
val choose : project:string -> Protocol.session_ref -> Protocol.configured_model option -> (unit, string) result
