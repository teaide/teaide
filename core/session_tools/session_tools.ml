open Jsonkit.Primitives

type reading = { path : string [@description "The file, relative to the project's folder."] } [@@deriving json, jsonschema]

type writing = {
  path : string; [@description "The file, relative to the project's folder."]
  content : string; [@description "The file's whole new text."]
}
[@@deriving json, jsonschema]

type editing = {
  path : string; [@description "The file, relative to the project's folder."]
  old : string; [@description "Text the file holds exactly once, with its spaces and line breaks."]
  new_ : string; [@key "new"] [@description "The text to put in its place."]
}
[@@deriving json, jsonschema]

type searching = {
  pattern : string; [@description "A regular expression."]
  glob : string; [@description "The files to search, such as **/*.ml, or ** for every file."]
}
[@@deriving json, jsonschema]

type running = { command : string [@description "A shell command, run in the project's folder."] } [@@deriving json, jsonschema]

let module_name = "Session"

let tools =
  let offered name about access (arguments : _ Derived.arguments) tool =
    ( { Integration.Client.name; about; access; schema = Derived.declared arguments.schema; answer = None },
      fun given -> Result.map tool (Integration.Refusal.given name arguments given) )
  in
  [
    offered "read" "Reads a file of the project, with the edits of this turn." Reads
      { schema = reading_jsonschema; of_json = reading_of_json }
      (fun ({ path } : reading) -> Value.Read path);
    offered "grep" "Finds the lines that match a regular expression in the project's files, with the edits of this turn." Reads
      { schema = searching_jsonschema; of_json = searching_of_json }
      (fun ({ pattern; glob } : searching) -> Value.Grep { pattern; glob });
    offered "edit" "Replaces text the file holds exactly once. The edit lands in the project when your turn ends." Changes
      { schema = editing_jsonschema; of_json = editing_of_json }
      (fun ({ path; old; new_ } : editing) -> Value.Edit { path; old; new_ });
    offered "write" "Writes a file's whole text, making it when it is new. It lands in the project when your turn ends." Changes
      { schema = writing_jsonschema; of_json = writing_of_json }
      (fun ({ path; content } : writing) -> Value.Write { path; content });
    offered "shell"
      "Runs a shell command, such as a build or the tests, in a sealed copy of the project that has this turn's edits. \
       Files it changes in the project land with your edits; anything else it changes is thrown away. Answers the exit \
       code and the output. It has no network: a command that needs one, or that changes this computer, goes to \
       terminal__run_command, which asks the person first."
      Changes
      { schema = running_jsonschema; of_json = running_of_json }
      (fun ({ command } : running) -> Value.Shell command);
  ]

let surface hub = Integration.Surface.beside (module_name, List.map fst tools) hub

let called (entry : Integration.Surface.entry) arguments =
  Option.map
    (fun (_, read) -> Result.map_error (fun refusal -> Value.V_string (Yojson.Safe.to_string refusal)) (read arguments))
    (List.find_opt (fun ((offered : Integration.Client.tool), _) -> String.equal entry.call (Integration.Surface.call_name ~module_name offered.name)) tools)
