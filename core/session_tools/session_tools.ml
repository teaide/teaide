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
    offered "edit" "Replaces text the file holds exactly once. The edit lands in the project before a command runs, or when your turn ends." Changes
      { schema = editing_jsonschema; of_json = editing_of_json }
      (fun ({ path; old; new_ } : editing) -> Value.Edit { path; old; new_ });
    offered "write" "Writes a file's whole text, making it when it is new. It lands in the project before a command runs, or when your turn ends." Changes
      { schema = writing_jsonschema; of_json = writing_of_json }
      (fun ({ path; content } : writing) -> Value.Write { path; content });
    offered "shell"
      "Runs a shell command, such as a build or the tests, in the project's folder, with this turn's edits. What it \
       changes in the project stays, and the person can discard it file by file. Answers the exit code and the output. \
       It has no network, writes nothing outside the project and cannot change git's state: a command that must goes to \
       terminal__run_command, which asks the person first."
      Changes
      { schema = running_jsonschema; of_json = running_of_json }
      (fun ({ command } : running) -> Value.Shell command);
  ]

let surface hub = Integration.Surface.beside (module_name, List.map fst tools) hub

let reading =
  Integration.Surface.of_integrations
    [ (module_name, List.filter (fun (tool : Integration.Client.tool) -> match tool.access with Reads -> true | Changes -> false) (List.map fst tools)) ]

let called (entry : Integration.Surface.entry) arguments =
  Option.map
    (fun (_, read) -> Result.map_error (fun refusal -> Value.V_string (Yojson.Safe.to_string refusal)) (read arguments))
    (List.find_opt (fun ((offered : Integration.Client.tool), _) -> String.equal entry.call (Integration.Surface.call_name ~module_name offered.name)) tools)

module Widget = struct
  open Jsonkit.Primitives

  type build = {
    name : string; [@description "The Elm module name of the widget."]
    source : string; [@description "The whole Elm module, exporting main."]
  }
  [@@deriving json, jsonschema]

  type look = {
    name : string; [@description "The name of the widget you built."]
    width : Derived.Number.t; [@description "The viewport width in CSS pixels, for example 390 or 1440."]
  }
  [@@deriving json, jsonschema]

  type event = {
    path : Derived.Foreign.t list; [@description "A JSON array of field names and zero-based indices from the root of the last frame's tree to the field of the control that takes the event, for example [2, 0, 1, \"onPress\"]."]
    text : string option; [@option] [@description "The new text for a field. Omit it for a press."]
  }
  [@@deriving json, jsonschema]

  type act = { name : string; event : event } [@@deriving json, jsonschema]

  type library = { page : string option [@option] [@description "The page to read, by its name in the list. Omit it for the list of pages."] }
  [@@deriving json, jsonschema]

  type request = Build of build | Look of look | Act of act | Library of library

  type step = Building | Looking | Testing | Reading

  type frame = {
    tree : Derived.Foreign.t; [@description "The rendered widget tree."]
    parts : Derived.Foreign.t list; [@description "The special surfaces in the frame."]
  }
  [@@deriving json, jsonschema]

  type build_result =
    | Compile_failed of { report : string } [@name "compile_failed"]
    | Stopped of { failure : Derived.Foreign.t } [@name "stopped"]
    | Running of frame [@name "running"]
  [@@deriving json, jsonschema]

  type act_result =
    | Changed of frame [@name "changed"]
    | Unchanged of frame [@name "unchanged"]
    | Needs_person of frame [@name "needs_person"]
    | Failed of { report : string } [@name "failed"]
  [@@deriving json, jsonschema]

  type look_result = { shot : string; findings : string list } [@@deriving json, jsonschema]

  type page = { name : string; about : string } [@@deriving json, jsonschema]

  type library_result =
    | Pages of { pages : page list } [@name "pages"]
    | Page of { name : string; text : string } [@name "page"]
  [@@deriving json, jsonschema]

  let module_name = "Widget"

  let tools =
    let offered step name about access (arguments : _ Derived.arguments) answer request =
      ( step,
        {
          Integration.Client.name;
          about;
          access;
          schema = Derived.declared arguments.schema;
          answer = Some (Integration.Schema.of_json (Derived.declared answer));
        },
        fun given -> Result.map request (Integration.Refusal.given name arguments given) )
    in
    [
      offered Reading "library"
        "Reads TeaIDE's documentation for writing a widget: the guide, the API of each library module and complete examples. Call it without a page for the list. It is the only place these are kept: they are no files on this computer."
        Reads { schema = library_jsonschema; of_json = library_of_json } library_result_jsonschema (fun library -> Library library);
      offered Building "build" "Builds the Elm widget in TeaIDE and runs it. Use the returned frame to check what it shows." Changes
        { schema = build_jsonschema; of_json = build_of_json } build_result_jsonschema (fun build -> Build build);
      offered Looking "look" "Takes a screenshot of the widget at the given width and reports findings from the design checks." Reads
        { schema = look_jsonschema; of_json = look_of_json } look_result_jsonschema (fun look -> Look look);
      offered Testing "act"
        "Sends an event to the widget in its sandbox. If it returns needs_person, the person's action is required to finish the check in the chat." Changes
        { schema = act_jsonschema; of_json = act_of_json } act_result_jsonschema (fun act -> Act act);
    ]

  let surface hub = Integration.Surface.beside (module_name, List.map (fun (_, tool, _) -> tool) tools) hub

  let step_of name =
    List.find_map
      (fun (step, tool, _) ->
        List.find_map
          (fun (entry : Integration.Surface.entry) -> if String.equal name entry.mcp then Some step else None)
          (Integration.Surface.entries (Integration.Surface.of_integrations [ (module_name, [ tool ]) ])))
      tools

  let called name arguments =
    Option.map
      (fun (step, _, read) -> Result.map (fun request -> (step, request)) @@ Result.map_error (fun refusal -> Value.V_string (Yojson.Safe.to_string refusal)) (read arguments))
      (List.find_opt (fun (_, (tool : Integration.Client.tool), _) -> String.equal name (Integration.Surface.call_name ~module_name tool.name)) tools)
end

module Declaration = struct
  let module_name = "Integration"

  let tool : Integration.Client.tool =
    {
      name = "declare";
      about =
        "Propose a typed project command for a widget. Add command saves its declaration. Each run asks for consent, uses a sealed copy and returns stdout, stderr, exitCode, durationMs and timedOut. Call it on demand from the widget's update with the generated Commands tool.";
      access = Changes;
      schema = Derived.declared Project_command.declaration_jsonschema;
      answer = None;
    }

  let surface surface = Integration.Surface.beside (module_name, [ tool ]) surface

  let called name arguments =
    if String.equal name (Integration.Surface.call_name ~module_name tool.name) then
      Some (Result.map_error (fun report -> Value.V_string report) (Project_command.proposed arguments))
    else None
end
