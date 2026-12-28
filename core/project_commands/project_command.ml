open Jsonkit.Primitives

(** What one argument of a command is: one of some words, any one word, or the program's stdin. *)
type parameter =
  | Choice of string list [@name "choice"]
  | Word of string [@name "word"]  (** What the word is, for the model. *)
  | Input of string [@name "input"]  (** What the consent card calls it, such as "your query". *)
[@@deriving json, jsonschema] [@@compact_variants]

(** One element of the program's argv: written in the declaration, or a parameter's value. *)
type piece = Literal of string | Slot of string

type t = {
  name : string;
  title : string;
  about : string;
  program : string;
  pieces : piece list;
  parameters : (string * parameter) list;
  reach : Protocol.call_reach;
  seconds : int;
}

type call = { command : t; values : (string * string) list; input : string option; arguments : Yojson.Safe.t }
type stamp = Unhosted | Hosted of float option
type timeout = { seconds : int } [@@deriving to_json, jsonschema]

(** What a command that changes the project left for the person's review. *)
type staged = { diff : string; files : string list } [@@deriving to_json, jsonschema]

type answer = {
  stdout : string;
  stderr : string;
  exit_code : int; [@key "exitCode"]
  took : Duration.t; [@key "durationMs"]
  timed_out : timeout option; [@key "timedOut"]
  staged : staged option; [@option] [@drop_default]
  dropped : string list option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

module Wire = struct
  module Field = struct
    type t = Missing | Given of Derived.Foreign.t

    let of_json json = Given (Derived.Foreign.of_json json)
  end

  type manifest = { commands : Field.t [@default Field.Missing] } [@@deriving of_json]

  module Loose_text = struct
    type t = Text of string option

    let of_json = function
      | `String words when String.trim words <> "" -> Text (Some words)
      | _ -> Text None
  end

  type declaration = {
    program : Loose_text.t option; [@option]
    title : Loose_text.t option; [@option]
    about : Loose_text.t option; [@option]
    parameters : Field.t; [@default Field.Missing]
    arguments : Field.t; [@default Field.Missing]
    reach : Field.t; [@default Field.Missing]
    seconds : Field.t; [@default Field.Missing]
  }
  [@@deriving of_json]

  type property = {
    kind : string; [@key "type"]
    enum : string list option; [@option] [@drop_default]
    description : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type command_schema = {
    kind : string; [@key "type"]
    properties : property Derived.Keyed.t;
    required : string list;
  }
  [@@deriving to_json]

  type slot = { slot : string } [@@deriving to_json]

  module Argument = struct
    type t = Written of string | Substitution of slot

    let to_json = function
      | Written text -> string_to_json text
      | Substitution slot -> slot_to_json slot
  end

  module Parameter = struct
    type t = Allowed of string list | In_argv | On_stdin

    let to_json = function
      | Allowed words -> list_to_json string_to_json words
      | In_argv -> string_to_json "word"
      | On_stdin -> string_to_json "input"
  end

  type consent_shape = {
    program : string;
    arguments : Argument.t list;
    parameters : (string * Parameter.t) list;
    reach : string;
  }
  [@@deriving to_json]
end

let file ~project = List.fold_left Filename.concat project [ ".teaide"; "commands.json" ]

let all items = List.fold_left (fun all item -> Result.bind all (fun done_ -> Result.map (fun item -> done_ @ [ item ]) item)) (Ok []) items

let unflagged word = if word = "" || word.[0] = '-' then None else Some word

let parsed (name, json) =
  let lower first rest word =
    match String.length word > 0 && (match word.[0] with 'a' .. 'z' -> true | _ -> false) && String.for_all rest word with
    | true -> Ok word
    | false -> Error first
  in
  let given : Wire.declaration =
    Option.value
      ~default:{ Wire.program = None; title = None; about = None; parameters = Wire.Field.Missing; arguments = Wire.Field.Missing; reach = Wire.Field.Missing; seconds = Wire.Field.Missing }
      (Result.to_option (Derived.Foreign.read Wire.declaration_of_json json))
  in
  let text value = Option.bind value (fun (Wire.Loose_text.Text words) -> words) in
  let supplied = function Wire.Field.Missing -> None | Wire.Field.Given value -> Some value in
  let kept value = Option.map Derived.Foreign.given (supplied value) in
  let open Result.Syntax in
  let* _ =
    all
      (List.map
         (lower (Printf.sprintf "the command %S is not lowercase words joined by dots" name) (function 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false))
         (String.split_on_char '.' name))
  in
  let whole word = if String.contains word '\000' then Error (Printf.sprintf "%s: %S has a NUL, which no program can be given" name word) else Ok word in
  let* program = Result.bind (Option.to_result ~none:(name ^ " names no program") (text given.program)) whole in
  let* program = Option.to_result ~none:(Printf.sprintf "%s: the program %S starts with a dash" name program) (unflagged program) in
  let* parameters =
    match Option.map (Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json)) (supplied given.parameters) with
    | None -> Ok []
    | Some (Ok (Derived.Keyed.Keyed parameters)) ->
        all
          (List.map
             (fun (key, kind) ->
               let* key = lower (Printf.sprintf "%s: the parameter %S is not a lowercase name" name key) (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) key in
               let invalid =
                 Printf.sprintf "%s: %s is not {\"choice\": [...]}, {\"word\": \"...\"} or {\"input\": \"...\"}" name key
               in
               let written =
                 match Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) kind with
                 | Ok (Derived.Keyed.Keyed [ (label, value) ]) -> (
                     match (label, Derived.Foreign.given value) with
                     | "choice", `List (_ :: _ as words) ->
                         Result.map
                           (fun words -> Choice words)
                           (all (List.map (function `String word -> Ok word | _ -> Error (Printf.sprintf "%s: the choices of %s are not words" name key)) words))
                     | "word", `String about -> Ok (Word about)
                     | "input", `String noun -> Ok (Input noun)
                     | _ -> Error invalid)
                 | Ok _ | Error _ -> Error invalid
               in
               let* kind = Result.fold ~ok:Result.ok ~error:(fun _ -> written) (Derived.Foreign.read parameter_of_json kind) in
               match kind with
               | Choice (_ :: _ as words) -> (
                   match List.find_opt (fun word -> String.trim word = "") words with
                   | None -> Result.map (fun words -> (key, Choice words)) (all (List.map whole words))
                   | Some _ -> Error (Printf.sprintf "%s: the choices of %s are not words" name key))
               | Word _ -> Ok (key, kind)
               | Input noun when String.trim noun <> "" -> Ok (key, kind)
               | Choice [] | Input _ -> Error invalid)
             parameters)
    | Some _ -> Error (name ^ ": parameters is not an object")
  in
  let* pieces =
    match kept given.arguments with
    | None -> Ok []
    | Some (`List arguments) ->
        all
          (List.map
             (function
               | `String argument when String.length argument > 2 && argument.[0] = '{' && argument.[String.length argument - 1] = '}' -> (
                   let slot = String.sub argument 1 (String.length argument - 2) in
                   match List.assoc_opt slot parameters with
                   | Some (Choice _ | Word _) -> Ok (Slot slot)
                   | Some (Input _) -> Error (Printf.sprintf "%s: %s is the input on stdin, never an argument" name slot)
                   | None -> Error (Printf.sprintf "%s: the argument %s names no parameter" name argument))
               | `String argument -> Result.map (fun text -> Literal text) (whole argument)
               | _ -> Error (name ^ ": an argument is not a string"))
             arguments)
    | Some _ -> Error (name ^ ": arguments is not a list")
  in
  let* () =
    match
      ( List.find_opt (fun (key, kind) -> match kind with Choice _ | Word _ -> not (List.mem (Slot key) pieces) | Input _ -> false) parameters,
        List.filter (fun (_, kind) -> match kind with Input _ -> true | Choice _ | Word _ -> false) parameters )
    with
    | Some (key, _), _ -> Error (Printf.sprintf "%s: no argument takes the parameter %s" name key)
    | None, _ :: _ :: _ -> Error (name ^ ": more than one input")
    | None, ([] | [ _ ]) -> Ok ()
  in
  let* reach =
    match kept given.reach with
    | None | Some (`String "changes") -> Ok Protocol.Call_changes
    | Some (`String "reads") -> Ok Protocol.Call_reads
    | Some _ -> Error (name ^ ": reach is \"reads\" or \"changes\"")
  in
  let* seconds = match kept given.seconds with None -> Ok 60 | Some (`Int seconds) when seconds >= 1 && seconds <= 600 -> Ok seconds | Some _ -> Error (name ^ ": seconds is 1 to 600") in
  Ok
    {
      name;
      title = Option.value (text given.title) ~default:(String.concat " " (List.concat_map (String.split_on_char '_') (String.split_on_char '.' name)));
      about = Option.value (text given.about) ~default:("Runs " ^ program ^ ".");
      program;
      pieces;
      parameters;
      reach;
      seconds;
    }

let of_text text =
  match Yojson.Safe.from_string text with
  | exception Yojson.Json_error report -> Error (".teaide/commands.json is not JSON: " ^ report)
  | json -> (
      match Derived.read Wire.manifest_of_json json with
      | Error _ -> Error ".teaide/commands.json is not an object"
      | Ok { commands = Wire.Field.Missing } -> Ok []
      | Ok { commands = Wire.Field.Given commands } -> (
          match Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) commands with
          | Error _ -> Error ".teaide/commands.json: commands is not an object"
          | Ok (Derived.Keyed.Keyed commands) ->
              Result.bind (all (List.map parsed commands)) (fun commands ->
                  let tools = List.map (fun command -> String.map (function '.' -> '_' | c -> c) command.name) commands in
                  match List.length (List.sort_uniq compare tools) = List.length tools with
                  | true -> Ok commands
                  | false -> Error ".teaide/commands.json names two commands the same once dots are underscores")))

let declared ~project = match In_channel.with_open_bin (file ~project) In_channel.input_all with exception Sys_error _ -> Ok [] | text -> of_text text

type entry = {
  title : string; [@description "What the person's consent card calls the command, in a few words."]
  about : string; [@description "What the command does, in one sentence, for the agents and widgets that call it."]
  program : string; [@description "The program it runs: a path inside the project, or a program on this machine's PATH."]
  arguments : string list;
      [@description "The program's arguments in order: each a literal word, or {name} where a choice or word parameter goes. The input never has a place here."]
  parameters : parameter Derived.Keyed.t;
      [@description
        "Each parameter by its name: [\"choice\", [words]] for one of fixed words, [\"word\", what it is] for one word that is never a flag, [\"input\", what the person calls it] for text on stdin, at most one."]
  reach : Protocol.call_reach; [@description "reads when the command only reads the project, changes when it writes files in it."]
  seconds : int; [@jsonschema.minimum 1] [@jsonschema.maximum 600] [@description "How long a run may take before it is stopped."]
}
[@@deriving json, jsonschema]

type declaration = {
  name : string; [@description "The command's name: lowercase words joined by dots, the tool and then the verb."]
  entry : entry; [@description "What .teaide/commands.json holds for it."]
}
[@@deriving json, jsonschema]

type proposal = Proposed of { declaration : declaration; command : t }

let proposed json =
  Result.bind
    (Result.map_error (fun (`Derived _) -> "the proposal does not fit the schema of a command declaration") (Derived.read declaration_of_json json))
    (fun declaration ->
      Result.map (fun command -> Proposed { declaration; command }) (parsed (declaration.name, Derived.Foreign.Foreign (entry_to_json declaration.entry))))

let proposed_command (Proposed { command; _ }) = command

let proposal_call (Proposed { declaration; command }) =
  Protocol.Command_proposal
    {
      command = command.name;
      title = command.title;
      program = command.program;
      arguments = List.map (function Literal text -> text | Slot key -> "{" ^ key ^ "}") command.pieces;
      parameters =
        List.map
          (fun (name, kind) ->
            match kind with
            | Choice words -> Protocol.Proposed_choice { name; words }
            | Word about -> Proposed_word { name; about }
            | Input noun -> Proposed_input { name; noun })
          command.parameters;
      reach = command.reach;
      seconds = command.seconds;
      entry = Yojson.Basic.pretty_to_string (Derived.Keyed.to_json entry_to_json (Derived.Keyed.Keyed [ (declaration.name, declaration.entry) ]));
    }

type book = { commands : Derived.Foreign.t Derived.Keyed.t [@default Derived.Keyed.Keyed []] } [@@deriving json]

let written ~project (Proposed { declaration; _ }) =
  let open Result.Syntax in
  let path = file ~project in
  let read shape text = Result.map_error (fun (`Derived _) -> ".teaide/commands.json is not an object") (Derived.parsed shape text) in
  let members = Derived.Keyed.of_json Derived.Foreign.of_json in
  let* { commands = Derived.Keyed.Keyed commands }, Derived.Keyed.Keyed before =
    match In_channel.with_open_bin path In_channel.input_all with
    | exception Sys_error _ -> Ok ({ commands = Derived.Keyed.Keyed [] }, Derived.Keyed.Keyed [])
    | text ->
        let* _ = of_text text in
        let* book = read book_of_json text in
        Result.map (fun before -> (book, before)) (read members text)
  in
  let* () =
    Option.fold ~none:(Ok ())
      ~some:(fun _ -> Error (Printf.sprintf ".teaide/commands.json already declares %s; propose it under another name" declaration.name))
      (List.find_opt (fun (key, _) -> key = declaration.name) commands)
  in
  let text =
    let (Derived.Keyed.Keyed now) = members (book_to_json { commands = Keyed (commands @ [ (declaration.name, Derived.Foreign.Foreign (entry_to_json declaration.entry)) ]) }) in
    let others = List.filter (fun (key, _) -> not (List.mem_assoc key now)) before in
    Yojson.Basic.pretty_to_string (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed (others @ now))) ^ "\n"
  in
  let* commands = of_text text in
  let* command = Option.to_result ~none:(declaration.name ^ " did not read back") (List.find_opt (fun (command : t) -> command.name = declaration.name) commands) in
  let folder = Filename.dirname path in
  match
    (match Sys.mkdir folder 0o755 with () -> () | exception Sys_error _ -> ());
    let draft = Filename.temp_file ~temp_dir:folder "commands" ".json" in
    try
      Out_channel.with_open_bin draft (fun channel -> output_string channel text);
      Unix.chmod draft (match Unix.stat path with { st_perm; _ } -> st_perm | exception Unix.Unix_error _ -> 0o644);
      Sys.rename draft path
    with failure ->
      Sys.remove draft;
      raise failure
  with
  | () -> Ok command
  | exception (Sys_error why | Unix.Unix_error (_, _, why)) -> Error ("could not write .teaide/commands.json: " ^ why)

let name (t : t) = t.name
let title (t : t) = t.title
let seconds (t : t) = t.seconds
let reach (t : t) = t.reach
let command call = call.command

let tool (t : t) : Integration.Client.tool =
  let described kind : Wire.property =
    match kind with
    | Choice words -> { kind = "string"; enum = Some words; description = None }
    | Word about -> { kind = "string"; enum = None; description = Some about }
    | Input noun -> { kind = "string"; enum = None; description = Some ("Given to the program on stdin: " ^ noun) }
  in
  {
    name = String.map (function '.' -> '_' | c -> c) t.name;
    about =
      t.about ^ " Runs " ^ t.program ^ " in a sealed copy of the project with no network"
      ^ (match t.reach with Call_reads -> "; it only reads." | Call_changes -> "; what it changes waits for the person's review.")
      ^ " Answers stdout, stderr, exitCode, durationMs and timedOut.";
    access = Changes;
    schema =
      (Wire.command_schema_to_json
         { kind = "object"; properties = Derived.Keyed.Keyed (List.map (fun (key, kind) -> (key, described kind)) t.parameters); required = List.map fst t.parameters }
        :> Yojson.Safe.t);
    answer = Some (Integration.Schema.of_json (Derived.declared answer_jsonschema));
  }

let called (t : t) arguments =
  match Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) arguments with
  | Ok (Derived.Keyed.Keyed fields) -> (
      match List.find_opt (fun (key, _) -> not (List.mem_assoc key t.parameters)) fields with
      | Some (key, _) -> Error (Printf.sprintf "%s takes no %s" t.name key)
      | None ->
          List.fold_left
            (fun call (key, kind) ->
              Result.bind call (fun call ->
                  let wordless = Error (Printf.sprintf "%s: %s is one word that does not start with a dash" t.name key) in
                  match (kind, Option.map Derived.Foreign.given (List.assoc_opt key fields)) with
                  | Choice words, Some (`String word) when List.mem word words -> Ok { call with values = call.values @ [ (key, word) ] }
                  | Choice words, _ -> Error (Printf.sprintf "%s: %s is one of %s" t.name key (String.concat ", " words))
                  | Word _, Some (`String word) when not (String.contains word '\000') ->
                      Option.fold ~none:wordless ~some:(fun word -> Ok { call with values = call.values @ [ (key, word) ] }) (unflagged word)
                  | Word _, _ -> wordless
                  | Input _, Some (`String text) when not (String.contains text '\000') -> Ok { call with input = Some text }
                  | Input _, _ -> Error (Printf.sprintf "%s: %s is text without NUL" t.name key)))
            (Ok { command = t; values = []; input = None; arguments })
            t.parameters)
  | _ -> Error (t.name ^ " takes an object of its arguments")

let consent call =
  let t = call.command in
  Protocol.Command_call
    {
      command = t.name;
      title = t.title;
      choices = List.map snd call.values;
      input = List.find_map (function _, Input noun -> Some noun | _, (Choice _ | Word _) -> None) t.parameters;
      reach = t.reach;
      shape =
        (let shape : Wire.consent_shape =
           {
             program = t.program;
             arguments = List.map (function Literal text -> Wire.Argument.Written text | Slot key -> Wire.Argument.Substitution { slot = key }) t.pieces;
             parameters =
               List.map
                 (fun (key, kind) ->
                   (key, match kind with Choice words -> Wire.Parameter.Allowed words | Word _ -> Wire.Parameter.In_argv | Input _ -> Wire.Parameter.On_stdin))
                 t.parameters;
             reach = (match t.reach with Call_reads -> "reads" | Call_changes -> "changes");
           }
         in
         "sha256:" ^ Digestif.SHA256.(to_hex (digest_string (Yojson.Basic.to_string (Wire.consent_shape_to_json shape)))));
      arguments = call.arguments;
    }

let nonce call = String.sub Digestif.SHA256.(to_hex (digest_string (call.command.name ^ "\000" ^ Option.value ~default:"" call.input))) 0 16

let script call =
  let nonce = nonce call in
  let argv =
    String.concat " "
      (List.map Filename.quote
         (call.command.program :: List.map (function Literal text -> text | Slot key -> Option.value ~default:"" (List.assoc_opt key call.values)) call.command.pieces))
  in
  Printf.sprintf "%s(exec %s) 2>\"$TMPDIR/teaide-stderr-%s\"%s\ncode=$?\nprintf '\\n%%s\\n' 'TEAIDE-STDERR-%s'\ncat \"$TMPDIR/teaide-stderr-%s\" 2>/dev/null\nexit $code\n"
    (Option.fold ~none:"" ~some:(fun text -> "printf '%s' " ^ Filename.quote text ^ " | ") call.input)
    argv nonce
    (Option.fold ~none:" </dev/null" ~some:(fun _ -> "") call.input)
    nonce nonce

let answered call ~output ~(ending : Contained.ending) ~took =
  let marker = "\nTEAIDE-STDERR-" ^ nonce call ^ "\n" in
  let rec last from found =
    match from + String.length marker <= String.length output with
    | false -> found
    | true -> last (from + 1) (match String.sub output from (String.length marker) = marker with true -> Some from | false -> found)
  in
  let stdout, stderr =
    Option.fold ~none:(output, "")
      ~some:(fun at -> (String.sub output 0 at, String.sub output (at + String.length marker) (String.length output - at - String.length marker)))
      (last 0 None)
  in
  {
    stdout;
    stderr;
    exit_code = (match ending with Exited code -> code | Stopped _ -> 124);
    took;
    timed_out = (match ending with Stopped seconds -> Some { seconds } | Exited _ -> None);
    staged = None;
    dropped = None;
  }

type hosted_fault = { code : string; detail : string } [@@deriving to_json]

let hosted hub ~project stamp =
  let now = match Unix.stat (file ~project) with { st_mtime; _ } -> Some st_mtime | exception Unix.Unix_error _ -> None in
  match stamp with
  | Hosted known when known = now -> stamp
  | Unhosted | Hosted _ -> (
      match declared ~project with
      | Error why ->
          Integration.Hub.noted hub ~integration:"commands" [ why ];
          Hosted now
      | Ok [] ->
          Integration.Hub.unhosted hub ~name:"commands";
          Hosted now
      | Ok commands ->
          let served t =
            Integration.Hub.served (tool t) ~touches:(Fun.const Integration.Touch.Project)
                (fun arguments ->
                  match (called t arguments, t.reach) with
                  | Error why, _ -> Lwt.return_error (hosted_fault_to_json { code = "bad_arguments"; detail = why } :> Yojson.Safe.t)
                  | Ok _, Call_changes ->
                      Lwt.return_error
                        (hosted_fault_to_json { code = "changes"; detail = t.name ^ " changes the project: it runs from a widget or an agent, whose changes go to review" } :> Yojson.Safe.t)
                  | Ok call, Call_reads ->
                      Lwt.map
                        (fun (ran : Contained.t) -> Ok (answer_to_json (answered call ~output:ran.output ~ending:ran.ending ~took:ran.took) :> Yojson.Safe.t))
                        (Contained.run ~project ~seconds:t.seconds (script call)))
          in
          (match Integration.Hub.host hub ~name:"commands" ~title:"Project commands" ~category:"TeaIDE" ~changed:(fun () -> fst (Lwt.wait ())) (List.map served commands) with
          | Ok () -> Integration.Hub.noted hub ~integration:"commands" []
          | Error _ -> Integration.Hub.noted hub ~integration:"commands" [ ".teaide/commands.json does not make an Elm module" ]);
          Hosted now)
