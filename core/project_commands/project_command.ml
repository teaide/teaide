(** What one argument of a command is: one of some words, any one word, or the program's stdin. *)
type parameter =
  | Choice of string list
  | Word of string  (** What the word is, for the model. *)
  | Input of string  (** What the consent card calls it, such as "your query". *)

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

let file ~project = List.fold_left Filename.concat project [ ".teaide"; "commands.json" ]

let declared ~project =
  let all items = List.fold_left (fun all item -> Result.bind all (fun done_ -> Result.map (fun item -> done_ @ [ item ]) item)) (Ok []) items in
  let lower first rest word =
    match String.length word > 0 && (match word.[0] with 'a' .. 'z' -> true | _ -> false) && String.for_all rest word with
    | true -> Ok word
    | false -> Error first
  in
  let parsed (name, json) =
    let field key = match json with `Assoc fields -> List.assoc_opt key fields | _ -> None in
    let text key = Option.bind (field key) (function `String text when String.trim text <> "" -> Some text | _ -> None) in
    let ( let* ) = Result.bind in
    let* _ =
      all
        (List.map
           (lower (Printf.sprintf "the command %S is not lowercase words joined by dots" name) (function 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false))
           (String.split_on_char '.' name))
    in
    let* program = Option.to_result ~none:(name ^ " names no program") (text "program") in
    let* parameters =
      match field "parameters" with
      | None -> Ok []
      | Some (`Assoc parameters) ->
          all
            (List.map
               (fun (key, kind) ->
                 let* key = lower (Printf.sprintf "%s: the parameter %S is not a lowercase name" name key) (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) key in
                 match kind with
                 | `Assoc [ ("choice", `List (_ :: _ as words)) ] ->
                     Result.map
                       (fun words -> (key, Choice words))
                       (all (List.map (function `String word when String.trim word <> "" -> Ok word | _ -> Error (Printf.sprintf "%s: the choices of %s are not words" name key)) words))
                 | `Assoc [ ("word", `String about) ] -> Ok (key, Word about)
                 | `Assoc [ ("input", `String noun) ] when String.trim noun <> "" -> Ok (key, Input noun)
                 | _ -> Error (Printf.sprintf "%s: %s is not {\"choice\": [...]}, {\"word\": \"...\"} or {\"input\": \"...\"}" name key))
               parameters)
      | Some _ -> Error (name ^ ": parameters is not an object")
    in
    let* pieces =
      match field "arguments" with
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
                 | `String argument -> Ok (Literal argument)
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
      match field "reach" with
      | None | Some (`String "changes") -> Ok Protocol.Call_changes
      | Some (`String "reads") -> Ok Protocol.Call_reads
      | Some _ -> Error (name ^ ": reach is \"reads\" or \"changes\"")
    in
    let* seconds = match field "seconds" with None -> Ok 60 | Some (`Int seconds) when seconds >= 1 && seconds <= 600 -> Ok seconds | Some _ -> Error (name ^ ": seconds is 1 to 600") in
    Ok
      {
        name;
        title = Option.value (text "title") ~default:(String.concat " " (List.concat_map (String.split_on_char '_') (String.split_on_char '.' name)));
        about = Option.value (text "about") ~default:("Runs " ^ program ^ ".");
        program;
        pieces;
        parameters;
        reach;
        seconds;
      }
  in
  match In_channel.with_open_bin (file ~project) In_channel.input_all with
  | exception Sys_error _ -> Ok []
  | text -> (
      match Yojson.Safe.from_string text with
      | exception Yojson.Json_error report -> Error (".teaide/commands.json is not JSON: " ^ report)
      | `Assoc fields -> (
          match List.assoc_opt "commands" fields with
          | Some (`Assoc commands) ->
              Result.bind (all (List.map parsed commands)) (fun commands ->
                  let tools = List.map (fun command -> String.map (function '.' -> '_' | c -> c) command.name) commands in
                  match List.length (List.sort_uniq compare tools) = List.length tools with
                  | true -> Ok commands
                  | false -> Error ".teaide/commands.json names two commands the same once dots are underscores")
          | None -> Ok []
          | Some _ -> Error ".teaide/commands.json: commands is not an object")
      | _ -> Error ".teaide/commands.json is not an object")

let name t = t.name
let seconds t = t.seconds
let reach t = t.reach
let command call = call.command

let tool t : Integration.Client.tool =
  let described = function
    | Choice words -> `Assoc [ ("type", `String "string"); ("enum", `List (List.map (fun word -> `String word) words)) ]
    | Word about -> `Assoc [ ("type", `String "string"); ("description", `String about) ]
    | Input noun -> `Assoc [ ("type", `String "string"); ("description", `String ("Given to the program on stdin: " ^ noun)) ]
  in
  {
    name = String.map (function '.' -> '_' | c -> c) t.name;
    about =
      t.about ^ " Runs " ^ t.program ^ " in a sealed copy of the project with no network"
      ^ (match t.reach with Call_reads -> "; it only reads." | Call_changes -> "; what it changes waits for the person's review.")
      ^ " Answers stdout, stderr, exitCode, durationMs and timedOut.";
    access = Changes;
    schema =
      `Assoc
        [
          ("type", `String "object");
          ("properties", `Assoc (List.map (fun (key, kind) -> (key, described kind)) t.parameters));
          ("required", `List (List.map (fun (key, _) -> `String key) t.parameters));
        ];
    answer =
      Some
        (Fields
           [
             { key = "stdout"; need = Required; shape = Text };
             { key = "stderr"; need = Required; shape = Text };
             { key = "exitCode"; need = Required; shape = Whole };
             { key = "durationMs"; need = Required; shape = Whole };
             { key = "timedOut"; need = Required; shape = Nullable (Fields [ { key = "seconds"; need = Required; shape = Whole } ]) };
             { key = "staged"; need = Optional; shape = Fields [ { key = "diff"; need = Required; shape = Text }; { key = "files"; need = Required; shape = Many Text } ] };
             { key = "dropped"; need = Optional; shape = Many Text };
           ]);
  }

let called t arguments =
  match arguments with
  | `Assoc fields -> (
      match List.find_opt (fun (key, _) -> not (List.mem_assoc key t.parameters)) fields with
      | Some (key, _) -> Error (Printf.sprintf "%s takes no %s" t.name key)
      | None ->
          List.fold_left
            (fun call (key, kind) ->
              Result.bind call (fun call ->
                  match (kind, List.assoc_opt key fields) with
                  | Choice words, Some (`String word) when List.mem word words -> Ok { call with values = call.values @ [ (key, word) ] }
                  | Choice words, _ -> Error (Printf.sprintf "%s: %s is one of %s" t.name key (String.concat ", " words))
                  | Word _, Some (`String word) when word <> "" && word.[0] <> '-' && not (String.contains word '\000') -> Ok { call with values = call.values @ [ (key, word) ] }
                  | Word _, _ -> Error (Printf.sprintf "%s: %s is one word that does not start with a dash" t.name key)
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
        "sha256:"
        ^ Digestif.SHA256.(
            to_hex
              (digest_string
                 (Yojson.Safe.to_string
                    (`Assoc
                       [
                         ("program", `String t.program);
                         ("arguments", `List (List.map (function Literal text -> `String text | Slot key -> `Assoc [ ("slot", `String key) ]) t.pieces));
                         ( "parameters",
                           `List
                             (List.map
                                (fun (key, kind) ->
                                  `List
                                    [
                                      `String key;
                                      (match kind with Choice words -> `List (List.map (fun word -> `String word) words) | Word _ -> `String "word" | Input _ -> `String "input");
                                    ])
                                t.parameters) );
                         ("reach", `String (match t.reach with Call_reads -> "reads" | Call_changes -> "changes"));
                       ]))));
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
  Printf.sprintf "%s%s 2>\"$TMPDIR/teaide-stderr-%s\"%s\ncode=$?\nprintf '\\n%%s\\n' 'TEAIDE-STDERR-%s'\ncat \"$TMPDIR/teaide-stderr-%s\" 2>/dev/null\nexit $code\n"
    (Option.fold ~none:"" ~some:(fun text -> "printf '%s' " ^ Filename.quote text ^ " | ") call.input)
    argv nonce
    (Option.fold ~none:" </dev/null" ~some:(fun _ -> "") call.input)
    nonce nonce

let answered call ~output ~(ending : Contained.ending) ~duration_ms =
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
  [
    ("stdout", `String stdout);
    ("stderr", `String stderr);
    ("exitCode", `Int (match ending with Exited code -> code | Stopped _ -> 124));
    ("durationMs", `Int duration_ms);
    ("timedOut", match ending with Stopped seconds -> `Assoc [ ("seconds", `Int seconds) ] | Exited _ -> `Null);
  ]

let hosted hub ~project stamp =
  let now = match Unix.stat (file ~project) with { st_mtime; _ } -> Some st_mtime | exception Unix.Unix_error _ -> None in
  match stamp with
  | Hosted known when known = now -> stamp
  | Unhosted | Hosted _ -> (
      match declared ~project with
      | Error why ->
          Integration.Hub.noted hub ~integration:"commands" [ why ];
          Hosted now
      | Ok [] -> Hosted now
      | Ok commands ->
          let served t : Integration.Hub.served =
            {
              tool = tool t;
              serve =
                (fun arguments ->
                  match (called t arguments, t.reach) with
                  | Error why, _ -> Lwt.return_error (`Assoc [ ("code", `String "bad_arguments"); ("detail", `String why) ])
                  | Ok _, Call_changes ->
                      Lwt.return_error
                        (`Assoc [ ("code", `String "changes"); ("detail", `String (t.name ^ " changes the project: it runs from a widget or an agent, whose changes go to review")) ])
                  | Ok call, Call_reads ->
                      Lwt.map
                        (fun (ran : Contained.t) -> Ok (`Assoc (answered call ~output:ran.output ~ending:ran.ending ~duration_ms:ran.duration_ms)))
                        (Contained.run ~project ~seconds:t.seconds (script call)));
            }
          in
          (match Integration.Hub.host hub ~name:"commands" ~title:"Project commands" ~category:"TeaIDE" ~changed:(fun () -> fst (Lwt.wait ())) (List.map served commands) with
          | Ok () -> Integration.Hub.noted hub ~integration:"commands" []
          | Error _ -> Integration.Hub.noted hub ~integration:"commands" [ ".teaide/commands.json does not make an Elm module" ]);
          Hosted now)
