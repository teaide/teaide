type order = { name : Apps.App.Name.t; starter : Apps.Starter.t; author : string }
type refusal = Exists of string | Unwritable of { path : string; report : string } | Unmade of string
type made = { app : Apps.App.t; folder : string }
type state = Running | Loading | Broken of { code : string; report : string }

let write order ~within =
  let ( let* ) = Result.bind in
  let replaced ~old ~by text =
    let n = String.length old in
    let buffer = Buffer.create (String.length text) in
    let rec go i =
      if i > String.length text - n then Buffer.add_string buffer (String.sub text i (String.length text - i))
      else if String.sub text i n = old then begin
        Buffer.add_string buffer by;
        go (i + n)
      end
      else begin
        Buffer.add_char buffer text.[i];
        go (i + 1)
      end
    in
    go 0;
    Buffer.contents buffer
  in
  let* (example : Examples.t) =
    Option.fold ~none:(Error (`Scaffold (Unmade (Apps.Starter.to_string order.starter)))) ~some:Result.ok
      (List.find_opt (fun (example : Examples.t) -> example.kind = Apps.Starter.kind order.starter) Examples.all)
  in
  let unmade report = `Scaffold (Unmade (example.folder ^ ": " ^ report)) in
  let* (base : Apps.App.t) = Result.map_error (fun (`App error) -> unmade (Apps.App.explained error)) (Apps.App.parse example.app) in
  let module_name = Apps.App.Name.module_name order.name in
  let title =
    String.capitalize_ascii (String.concat " " (String.split_on_char '-' (Apps.App.Name.to_string order.name)))
  in
  let scheme =
    Option.bind base.scheme (fun _ -> Apps.App.Scheme_name.of_string (String.concat "" (String.split_on_char '-' (Apps.App.Name.to_string order.name))))
  in
  let* app =
    Result.map_error
      (fun (`App error) -> unmade (Apps.App.explained error))
      (Apps.App.make ~name:order.name ~title ~version:base.version ~author:order.author ~kinds:base.kinds ~scheme ~rights:base.rights ~server:base.server ~chat:base.chat ~bar:base.bar ~entries:(module_name, []))
  in
  let* replay =
    match Yojson.Safe.from_string example.replay with
    | `Assoc fields -> Ok (Yojson.Safe.pretty_to_string (`Assoc (List.map (fun (key, value) -> if key = "entry" then (key, `String module_name) else (key, value)) fields)) ^ "\n")
    | _ | (exception Yojson.Json_error _) -> Error (unmade "its replay is not a JSON object")
  in
  let source =
    example.source
    |> replaced ~old:("module " ^ example.module_name ^ " exposing") ~by:("module " ^ module_name ^ " exposing")
    |> replaced ~old:("{-| " ^ base.title ^ ":") ~by:("{-| " ^ title ^ ":")
    |> replaced ~old:("\"" ^ base.title ^ "\"") ~by:("\"" ^ title ^ "\"")
    |> fun source ->
    Option.fold ~none:source
      ~some:(fun (was, now) ->
        let was = Apps.App.Scheme_name.to_string was and now = Apps.App.Scheme_name.to_string now in
        source
        |> replaced ~old:("scheme = \"" ^ was ^ "\"") ~by:("scheme = \"" ^ now ^ "\"")
        |> replaced ~old:("\"" ^ was ^ ":") ~by:("\"" ^ now ^ ":")
        |> replaced ~old:("`" ^ was ^ ":`") ~by:("`" ^ now ^ ":`")
        |> replaced ~old:("`/" ^ was ^ "`") ~by:("`/" ^ now ^ "`"))
      (Option.bind base.scheme (fun was -> Option.map (fun now -> (was, now)) app.scheme))
  in
  let folder = Filename.concat within (Apps.App.Name.to_string order.name) in
  let rec made dir =
    if not (Sys.file_exists dir) then begin
      made (Filename.dirname dir);
      Sys.mkdir dir 0o755
    end
  in
  if Sys.file_exists folder then Error (`Scaffold (Exists folder))
  else
    try
      made (Filename.concat folder "tests");
      List.iter
        (fun (path, text) -> Out_channel.with_open_bin (Filename.concat folder path) (fun channel -> Out_channel.output_string channel text))
        [
          (module_name ^ ".elm", source);
          (Filename.concat "tests" "replay.json", replay);
          ("app.json", Apps.App.print app);
          ( "store.json",
            Yojson.Safe.pretty_to_string
              (`Assoc
                 [
                   ("summary", `String (title ^ ": say in one line what it does."));
                   ("licence", `String "MIT");
                   ("tags", `List [ `String (Apps.App.Kind.to_string (fst app.kinds)) ]);
                   ("screenshots", `List []);
                 ])
            ^ "\n" );
        ];
      Ok { app; folder }
    with Sys_error report -> Error (`Scaffold (Unwritable { path = folder; report }))

let explained = function
  | Exists folder -> folder ^ " is there already; pick another name or another folder."
  | Unwritable { path; report } -> "Could not write " ^ path ^ ": " ^ report
  | Unmade report -> "The example did not give an app: " ^ report

let host hub ~within ~author ~checked =
  let failed code fields = `Assoc (("code", `String code) :: fields) in
  let make arguments =
    let text key = Yojson.Safe.Util.(to_string_option (member key arguments)) in
    Lwt.return
      (match
         ( Option.bind (text "name") Apps.App.Name.of_string,
           Apps.Starter.of_string (Option.value (text "kind") ~default:"view") )
       with
      | None, _ -> Error (failed "bad_name" [ ("expected", `String "lowercase words joined by hyphens, such as star-field") ])
      | _, None -> Error (failed "unknown_kind" [ ("kinds", `List (List.map (fun starter -> `String (Apps.Starter.to_string starter)) Apps.Starter.all)) ])
      | Some name, Some starter ->
          Result.fold
            ~ok:(fun { app; folder } ->
              Ok
                (`Assoc
                   [
                     ("folder", `String folder);
                     ("app", Apps.App.to_json app);
                     ("next", `String "The core loads it live from there and asks the person once for its rights.");
                   ]))
            ~error:(fun (`Scaffold refusal) -> Error (failed "not_made" [ ("why", `String (explained refusal)) ]))
            (write { name; starter; author } ~within))
  in
  let property key about = (key, `Assoc [ ("type", `String "string"); ("description", `String about) ]) in
  let schema properties = `Assoc [ ("type", `String "object"); ("properties", `Assoc properties); ("required", `List (List.map (fun (key, _) -> `String key) properties)) ] in
  let folder arguments =
    Option.bind
      (Option.bind Yojson.Safe.Util.(to_string_option (member "app" arguments)) Apps.App.Name.of_string)
      (fun name -> match Filename.concat within (Apps.App.Name.to_string name) with folder when Sys.file_exists folder -> Some folder | _ -> None)
  in
  let unknown_app = Error (failed "unknown_app" [ ("expected", `String "the name of an app new_app made, such as star-field") ]) in
  let write arguments =
    let text key = Yojson.Safe.Util.(to_string_option (member key arguments)) in
    let placed file =
      match String.split_on_char '/' file with
      | [ "tests"; "replay.json" ] | [ "app.json" ] | [ "store.json" ] -> Some file
      | [ name ] when Filename.extension name = ".elm" && String.length name > 4 && Char.uppercase_ascii name.[0] = name.[0] && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' -> true | _ -> false) name -> Some file
      | _ -> None
    in
    Lwt.return
      (match (folder arguments, Option.bind (text "file") placed, text "text") with
      | None, _, _ -> unknown_app
      | Some _, None, _ -> Error (failed "bad_file" [ ("expected", `String "app.json, store.json, tests/replay.json or a module such as StarField.elm") ])
      | Some _, Some _, None -> Error (failed "no_text" [])
      | Some folder, Some file, Some text -> (
          match Out_channel.with_open_bin (Filename.concat folder file) (fun channel -> Out_channel.output_string channel text) with
          | () -> Ok (`Assoc [ ("written", `String (Filename.concat folder file)); ("next", `String "apps.check {app} compiles it and tells how it stands.") ])
          | exception Sys_error report -> Error (failed "unwritable" [ ("why", `String report) ])))
  in
  let check arguments =
    let rec settled tries folder =
      match (checked folder, tries) with
      | Loading, 0 -> Lwt.return (Ok (`Assoc [ ("state", `String "loading"); ("next", `String "It compiles; the core has not loaded it yet. Check again.") ]))
      | Loading, _ -> Lwt.bind (Lwt_unix.sleep 0.5) (fun () -> settled (tries - 1) folder)
      | Running, _ -> Lwt.return (Ok (`Assoc [ ("state", `String "running"); ("next", `String "It runs. The person allows its rights once, on a card, if it asks for any.") ]))
      | Broken { code; report }, _ -> Lwt.return (Ok (`Assoc [ ("state", `String "broken"); ("failure", `Assoc [ ("code", `String code); ("report", `String report) ]) ]))
    in
    Option.fold ~none:(Lwt.return unknown_app) ~some:(settled 30) (folder arguments)
  in
  Integration.Hub.host hub ~name:"apps" ~title:"Apps" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      {
        tool =
          {
            name = "write";
            about =
              "Writes one file of an app new_app made: its app.json, store.json, tests/replay.json or an Elm module. Then \
               check it.";
            access = Integration.Client.Changes;
            schema =
              schema
                [
                  property "app" "The app's name, such as star-field.";
                  property "file" "app.json, store.json, tests/replay.json or a module such as StarField.elm.";
                  property "text" "The file's whole text.";
                ];
            answer = None;
          };
        serve = write;
      };
      {
        tool =
          {
            name = "check";
            about =
              "Compiles an app as the core loads it and tells how it stands: {state: running}, {state: loading}, or \
               {state: broken, failure: {code, report}} with the compiler's report as data.";
            access = Integration.Client.Reads;
            schema = schema [ property "app" "The app's name, such as star-field." ];
            answer = None;
          };
        serve = check;
      };
      {
        tool =
          {
            name = "new_app";
            about =
              "Makes a new app in the person's widgets folder from the example of its kind: app.json, its entry module and \
               a replay test (docs/llms.txt). The core loads it live and asks the person once for its rights. Answers \
               {folder, app}.";
            access = Integration.Client.Changes;
            schema =
              `Assoc
                [
                  ("type", `String "object");
                  ( "properties",
                    `Assoc
                      [
                        ("name", `Assoc [ ("type", `String "string"); ("description", `String "Lowercase words joined by hyphens, such as star-field.") ]);
                        ( "kind",
                          `Assoc
                            [
                              ("type", `String "string");
                              ("enum", `List (List.map (fun starter -> `String (Apps.Starter.to_string starter)) Apps.Starter.all));
                              ("default", `String "view");
                              ("description", `String "The example it starts from.");
                            ] );
                      ] );
                  ("required", `List [ `String "name" ]);
                ];
            answer = None;
          };
        serve = make;
      };
    ]
