open Jsonkit.Primitives

type order = { name : Apps.App.Name.t; starter : Apps.Starter.t; author : string }
type refusal = Exists of string | Unwritable of { path : string; report : string } | Unmade of string
type made = { app : Apps.App.t; folder : string }
type state = Running | Loading | Broken of { code : string; report : string }

(** The module a replay runs. *)
type entry = { entry : string } [@@deriving to_json]

(** What a new app's store.json starts with. *)
type listing = { summary : string; licence : string; tags : string list; screenshots : string list } [@@deriving to_json]

(** What [make] answers: where the app is, its manifest and what happens next. *)
type scaffolded = { folder : string; app : Derived.Foreign.t; next : string } [@@deriving to_json]

let write order ~within =
  let open Result.Syntax in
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
    | json ->
        Result.fold
          ~ok:(fun _ -> Ok (Yojson.Safe.pretty_to_string (Derived.merged ~own:[ "entry" ] (entry_to_json { entry = module_name }) json) ^ "\n"))
          ~error:(fun _ -> Error (unmade "its replay is not a JSON object"))
          (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json)
    | exception Yojson.Json_error _ -> Error (unmade "its replay is not a JSON object")
  in
  let* renamed =
    Result.map_error
      (function
        | `Module_name (Elm_source.Module_name.Misshaped segment) -> unmade (segment ^ " is no Elm module name")
        | `Header error -> unmade ("its module line did not read: " ^ Elm_source.Header.show_error error))
      (Result.bind (Elm_source.Module_name.of_string module_name) (fun named -> Elm_source.Header.renamed named example.source))
  in
  let source =
    renamed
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
            Yojson.Basic.pretty_to_string
              (listing_to_json
                 { summary = title ^ ": say in one line what it does."; licence = "MIT"; tags = [ Apps.App.Kind.to_string (fst app.kinds) ]; screenshots = [] })
            ^ "\n" );
        ];
      Ok { app; folder }
    with Sys_error report -> Error (`Scaffold (Unwritable { path = folder; report }))

let explained = function
  | Exists folder -> folder ^ " is there already; pick another name or another folder."
  | Unwritable { path; report } -> "Could not write " ^ path ^ ": " ^ report
  | Unmade report -> "The example did not give an app: " ^ report

type ordered = {
  name : string; [@description "Lowercase words joined by hyphens, such as star-field."]
  kind : Apps.Starter.t; [@default Apps.Starter.View] [@description "The example it starts from."]
}
[@@deriving json, jsonschema]

type written = {
  app : string; [@description "The app's name, such as star-field."]
  file : string; [@description "app.json, store.json, tests/replay.json or a module such as StarField.elm."]
  text : string; [@description "The file's whole text."]
}
[@@deriving json, jsonschema]

type checked = { app : string [@description "The app's name, such as star-field."] } [@@deriving json, jsonschema]

(** Why a call did nothing: what it should have named, or what went wrong. *)
type failed = {
  code : string;
  expected : string option; [@option] [@drop_default]
  why : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type failure = { code : string; report : string } [@@deriving to_json]

(** How an app stands, as [check] answers it. *)
type standing = {
  state : string;
  next : string option; [@option] [@drop_default]
  failure : failure option; [@option] [@drop_default]
}
[@@deriving to_json]

type wrote = { written : string; next : string } [@@deriving to_json]

let host hub ~within ~author ~checked =
  let expecting code expected = Error (failed_to_json { code; expected = Some expected; why = None } :> Yojson.Safe.t) in
  let undone code why = Error (failed_to_json { code; expected = None; why = Some why } :> Yojson.Safe.t) in
  let make { name; kind } ~given:_ =
    Lwt.return
      (Option.fold
         (Apps.App.Name.of_string name)
         ~none:(expecting "bad_name" "lowercase words joined by hyphens, such as star-field")
         ~some:(fun name ->
           Result.fold
             ~ok:(fun ({ app; folder } : made) ->
               Ok
                 (scaffolded_to_json
                    { folder; app = Derived.Foreign.taken (Apps.App.to_json app); next = "The core loads it live from there and asks the person once for its rights." }
                   :> Yojson.Safe.t))
             ~error:(fun (`Scaffold refusal) -> undone "not_made" (explained refusal))
             (write { name; starter = kind; author } ~within)))
  in
  let found app =
    Option.bind (Apps.App.Name.of_string app) (fun name ->
        match Filename.concat within (Apps.App.Name.to_string name) with folder when Sys.file_exists folder -> Some folder | _ -> None)
  in
  let unknown_app = expecting "unknown_app" "the name of an app new_app made, such as star-field" in
  let write { app; file; text } ~given:_ =
    let placed =
      match String.split_on_char '/' file with
      | [ "tests"; "replay.json" ] | [ "app.json" ] | [ "store.json" ] -> Some file
      | [ name ] when Filename.extension name = ".elm" && String.length name > 4 && Char.uppercase_ascii name.[0] = name.[0] && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' -> true | _ -> false) name -> Some file
      | _ -> None
    in
    Lwt.return
      (match (found app, placed) with
      | None, _ -> unknown_app
      | Some _, None -> expecting "bad_file" "app.json, store.json, tests/replay.json or a module such as StarField.elm"
      | Some folder, Some file -> (
          match Out_channel.with_open_bin (Filename.concat folder file) (fun channel -> Out_channel.output_string channel text) with
          | () -> Ok (wrote_to_json { written = Filename.concat folder file; next = "apps.check {app} compiles it and tells how it stands." } :> Yojson.Safe.t)
          | exception Sys_error report -> undone "unwritable" report))
  in
  let check ({ app } : checked) ~given:_ =
    let stands standing = Lwt.return_ok (standing_to_json standing :> Yojson.Safe.t) in
    let rec settled tries folder =
      match (checked folder, tries) with
      | Loading, 0 -> stands { state = "loading"; next = Some "It compiles; the core has not loaded it yet. Check again."; failure = None }
      | Loading, _ -> Lwt.bind (Lwt_unix.sleep 0.5) (fun () -> settled (tries - 1) folder)
      | Running, _ -> stands { state = "running"; next = Some "It runs. The person allows its rights once, on a card, if it asks for any."; failure = None }
      | Broken { code; report }, _ -> stands { state = "broken"; next = None; failure = Some { code; report } }
    in
    Option.fold ~none:(Lwt.return unknown_app) ~some:(settled 30) (found app)
  in
  Integration.Hub.host hub ~name:"apps" ~title:"Apps" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"write"
        ~about:"Writes one file of an app new_app made: its app.json, store.json, tests/replay.json or an Elm module. Then check it." Changes
        { schema = written_jsonschema; of_json = written_of_json }
        write;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"check"
        ~about:
          "Compiles an app as the core loads it and tells how it stands: {state: running}, {state: loading}, or {state: broken, failure: {code, \
           report}} with the compiler's report as data."
        Reads
        { schema = checked_jsonschema; of_json = checked_of_json }
        check;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"new_app"
        ~about:
          "Makes a new app in the person's widgets folder from the example of its kind: app.json, its entry module and a replay test \
           (docs/llms.txt). The core loads it live and asks the person once for its rights. Answers {folder, app}."
        Changes
        { schema = ordered_jsonschema; of_json = ordered_of_json }
        make;
    ]
