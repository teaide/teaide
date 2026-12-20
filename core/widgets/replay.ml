type step =
  | Shows of string
  | Hides of string
  | Press of string
  | Key of string
  | Submit of { field : string; text : string }
  | Pointer of { press : Canvas.press; x : float; y : float }
  | Ticks of int
  | Feed of { source : string; data : Yojson.Safe.t }
  | Answer of { call : string; answer : (Yojson.Safe.t, string) result }

(** What the replay has fed so far: each source's data, and each call's answer. *)
type fed = { sources : (string * Yojson.Safe.t) list; calls : (string * (Yojson.Safe.t, string) result) list }

type t = { entry : string; steps : step * step list }
type failure = Unreadable of string | Unbuilt of string | Failed of { step : int; report : string }

module Control = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type t = {
    label : string option; [@option]
    key : string option; [@option]
    placeholder : string option; [@option]
    pointer : Derived.Foreign.t option; [@option]
    every : Derived.Foreign.t option; [@option]
  }
  [@@deriving of_json]
end

(** A replay file as it is written: each step an object with one key naming what it does. *)
module File = struct
  open Jsonkit.Primitives

  type submit = { field : string; text : string } [@@deriving of_json] [@@disallow_extra_fields]
  type press = Down [@name "down"] | Up [@name "up"] | Move [@name "move"] [@@deriving of_json] [@@compact_variants]
  type pointer = { press : press; x : float; y : float } [@@deriving of_json] [@@disallow_extra_fields]
  type feed = { source : string; data : Derived.Foreign.t } [@@deriving of_json] [@@disallow_extra_fields]
  type answered = { call : string; data : Derived.Foreign.t } [@@deriving of_json] [@@disallow_extra_fields]
  type refused = { call : string; error : string } [@@deriving of_json] [@@disallow_extra_fields]

  type step = {
    shows : string option; [@option] [@drop_default]
    hides : string option; [@option] [@drop_default]
    press : string option; [@option] [@drop_default]
    key : string option; [@option] [@drop_default]
    submit : submit option; [@option] [@drop_default]
    pointer : pointer option; [@option] [@drop_default]
    feed : feed option; [@option] [@drop_default]
    answer : Derived.Foreign.t option; [@option] [@drop_default]
    ticks : int option; [@option] [@drop_default]
  }
  [@@deriving of_json] [@@disallow_extra_fields]

  type t = { entry : string; steps : Derived.Foreign.t list } [@@deriving of_json] [@@disallow_extra_fields]
end

let of_json json =
  let unreadable report = Error (`Replay (Unreadable report)) in
  let step index json =
    let wrong () = unreadable (Printf.sprintf "step %d is not one of shows, hides, press, key, submit, pointer, feed, answer or ticks (at least one), as the examples write them" index) in
    let answer answer =
      match (Derived.Foreign.read File.answered_of_json answer, Derived.Foreign.read File.refused_of_json answer) with
      | Ok answered, _ -> Some (answered.call, Ok (Derived.Foreign.given answered.data))
      | Error _, Ok refused -> Some (refused.call, Error refused.error)
      | Error _, Error _ -> None
    in
    match Derived.Foreign.read File.step_of_json json with
    | Ok { shows = Some text; hides = None; press = None; key = None; submit = None; pointer = None; feed = None; answer = None; ticks = None } -> Ok (Shows text)
    | Ok { shows = None; hides = Some text; press = None; key = None; submit = None; pointer = None; feed = None; answer = None; ticks = None } -> Ok (Hides text)
    | Ok { shows = None; hides = None; press = Some label; key = None; submit = None; pointer = None; feed = None; answer = None; ticks = None } -> Ok (Press label)
    | Ok { shows = None; hides = None; press = None; key = Some key; submit = None; pointer = None; feed = None; answer = None; ticks = None } -> Ok (Key key)
    | Ok { shows = None; hides = None; press = None; key = None; submit = Some { field; text }; pointer = None; feed = None; answer = None; ticks = None } -> Ok (Submit { field; text })
    | Ok { shows = None; hides = None; press = None; key = None; submit = None; pointer = Some { press; x; y }; feed = None; answer = None; ticks = None } ->
        Ok (Pointer { press = (match press with Down -> Canvas.Down | Up -> Up | Move -> Move); x; y })
    | Ok { shows = None; hides = None; press = None; key = None; submit = None; pointer = None; feed = Some { source; data }; answer = None; ticks = None } ->
        Ok (Feed { source; data = Derived.Foreign.given data })
    | Ok { shows = None; hides = None; press = None; key = None; submit = None; pointer = None; feed = None; answer = Some given; ticks = None } ->
        Option.fold ~none:(wrong ()) ~some:(fun (call, answer) -> Ok (Answer { call; answer })) (answer given)
    | Ok { shows = None; hides = None; press = None; key = None; submit = None; pointer = None; feed = None; answer = None; ticks = Some count } when count > 0 -> Ok (Ticks count)
    | Ok _ | Error _ -> wrong ()
  in
  match (Derived.read File.of_json json, Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json) with
  | Ok { entry; steps = first :: rest }, _ ->
      Result.bind (step 1 first) (fun first ->
          Result.map
            (fun rest -> { entry; steps = (first, rest) })
            (List.fold_right
               (fun (index, json) kept -> Result.bind kept (fun kept -> Result.map (fun step -> step :: kept) (step index json)))
               (List.mapi (fun index json -> (index + 2, json)) rest)
               (Ok [])))
  | (Ok { steps = []; _ } | Error _), Ok _ -> unreadable "a replay is {\"entry\": \"Module\", \"steps\": [at least one step]}"
  | (Ok { steps = []; _ } | Error _), Error _ -> unreadable "a replay is a JSON object"

let parse text = match Yojson.Safe.from_string text with json -> of_json json | exception Yojson.Json_error report -> Error (`Replay (Unreadable report))

let run modules t =
  let open Lwt_result.Syntax in
  let said (error : [< Live.error ]) =
    match error with
    | `Interp Interp.Budget_exhausted -> "it ran out of its step budget"
    | `Interp (Interp.Crashed report | Interp.Stuck report | Interp.Too_large report) | `Live report -> report
    | `Undeclared (global : Value.global) -> "there is no declaration of " ^ global.module_name ^ "." ^ global.name
  in
  let main = { Value.module_name = t.entry; name = "main" } in
  let sources = Host.libraries (List.map snd modules) @ modules in
  let* program =
    Lwt.return
      (Result.map_error
         (fun report -> `Replay (Unbuilt report))
         (Result.map (Interp.load ~budget:(Each 5_000_000)) (Lang.compile_modules (Lang.Calls.plugging Host.hosted Lang.Calls.pure) sources ~entries:[ main ])))
  in
  let ran fed task =
    let handler : unit Handler.t =
      {
        perform =
          (fun tool _ () ->
            match tool with
            | Call { name; _ } when String.starts_with ~prefix:"listen." name ->
                let source = String.sub name 7 (String.length name - 7) in
                Lwt.return
                  (Handler.Performed
                     ( Option.fold ~none:(Error (Value.V_string ("nothing was fed to " ^ source))) ~some:(fun data -> Ok (Value.V_json data)) (List.assoc_opt source fed.sources),
                       () ))
            | Call { name; _ } ->
                Lwt.return
                  (Handler.Performed
                     ( Option.fold
                         ~none:(Error (Value.V_string (name ^ " is not answered in a replay")))
                         ~some:(Result.fold ~ok:(fun data -> Ok (Value.V_json data)) ~error:(fun words -> Error (Value.V_string words)))
                         (List.assoc_opt name fed.calls),
                       () ))
            | Open _ | Duplicate _ -> Lwt.return (Handler.Performed (Ok Value.V_unit, ()))
            | Read _ | Write _ | Edit _ | Grep _ | Shell _ | Run _ | Enter _ | Leave | Merge _ | Send _ | Receive _ -> Lwt.return Handler.Blocked);
      }
    in
    Lwt.map
      (fun (outcome, ()) ->
        match (outcome : Handler.outcome) with
        | Finished (Ok message) -> Ok message
        | Finished (Error (`Interp error)) -> Error (said (`Interp error))
        | Finished (Error (`Failed _ | `Exhausted)) | Stopped _ | Reached _ -> Error "a task of the program did not finish")
      (Handler.interpret (Kernel.Process.of_table Kernel.Table.empty) handler program () task)
  in
  let rec settled fed fuel live = function
    | [] -> Lwt.return_ok live
    | _ :: _ when fuel = 0 -> Lwt.return_error "the program keeps producing commands"
    | task :: rest ->
        let* message = ran fed task in
        let* live, more = Lwt.return (Result.map_error said (Live.updated live message)) in
        settled fed (fuel - 1) live (rest @ more)
  in
  let* live =
    Lwt.map
      (Result.map_error (fun report -> `Replay (Unbuilt report)))
      (let* live, tasks = Lwt.return (Result.map_error said (Live.started program main)) in
       settled { sources = []; calls = [] } 64 live tasks)
  in
  let shown live =
    Result.bind (Result.map_error said (Live.drawn live)) (fun value ->
        Result.map (fun _ -> value) (Result.map_error (function Protocol.Misshaped { report } -> report | failure -> Host.failure_code failure) (Host.displayed value)))
  in
  let rec texts (json : Yojson.Safe.t) =
    match json with
    | `String text -> [ text ]
    | `List items -> List.concat_map texts items
    | other -> Option.fold ~none:[] ~some:(List.concat_map (fun (_, child) -> texts child)) (Derived.Object.fields other)
  in
  let holds part text =
    let n = String.length part in
    let rec at i = i + n <= String.length text && (String.sub text i n = part || at (i + 1)) in
    at 0
  in
  let path test json =
    let rec go path (json : Yojson.Safe.t) =
      if test json then Some (List.rev path)
      else
        match json with
        | `List items -> List.find_map Fun.id (List.mapi (fun index item -> go (Wire.Index index :: path) item) items)
        | other ->
            Option.bind (Derived.Object.fields other) (List.find_map (fun (key, child) -> go (Wire.Key key :: path) child))
    in
    go [] json
  in
  let control pick wanted handler json =
    match Derived.read Control.of_json json, Derived.read Derived.Keys.of_json json with
    | Ok fields, Ok (Derived.Keys.Keys keys) -> pick fields = Some wanted && List.mem handler keys
    | _ -> false
  in
  let pointer json =
    match Derived.read Control.of_json json with
    | Ok { pointer = Some value; _ } -> (match Derived.Foreign.given value with `List (`String "Just" :: _) -> true | _ -> false)
    | Ok _ | Error _ -> false
  in
  let rec steps number fed live = function
    | [] -> Lwt.return (Result.map ignore (Result.map_error (fun report -> `Replay (Failed { step = number; report })) (shown live)))
    | step :: rest ->
        let failed report = Lwt.return_error (`Replay (Failed { step = number; report })) in
        Lwt.bind
          (match shown live with
          | Error report -> Lwt.return_error report
          | Ok value -> (
              let json = Wire.json value in
              let acted found arguments missing =
                Option.fold ~none:(Lwt.return_error missing)
                  ~some:(fun path ->
                    let* message = Lwt.return (Result.map_error said (Live.message live ~view:value path arguments)) in
                    let* live, tasks = Lwt.return (Result.map_error said (Live.updated live message)) in
                    Lwt_result.map (fun live -> (fed, live)) (settled fed 64 live tasks))
                  found
              in
              match step with
              | Shows part -> Lwt.return (if List.exists (holds part) (texts json) then Ok (fed, live) else Error ("the view does not show " ^ part))
              | Hides part -> Lwt.return (if List.exists (holds part) (texts json) then Error ("the view still shows " ^ part) else Ok (fed, live))
              | Answer { call; answer } -> Lwt.return (Ok ({ fed with calls = (call, answer) :: List.remove_assoc call fed.calls }, live))
              | Press label ->
                  acted
                    (Option.map (fun path -> path @ [ Wire.Key "onPress" ]) (path (control (fun fields -> fields.Control.label) label "onPress") json))
                    [] ("no button is labelled " ^ label)
              | Key key ->
                  acted
                    (Option.map (fun path -> path @ [ Wire.Key "onKey" ]) (path (control (fun fields -> fields.Control.key) key "onKey") json))
                    [] ("no Widget.keys binds " ^ key)
              | Submit { field; text } ->
                  acted
                    (Option.map (fun path -> path @ [ Wire.Key "onSubmit" ]) (path (control (fun fields -> fields.Control.placeholder) field "onSubmit") json))
                    [ Value.V_string text ] ("no field has the placeholder " ^ field)
              | Pointer { press; x; y } ->
                  acted
                    (Option.map
                       (fun path -> path @ [ Wire.Key "pointer"; Wire.Index 1 ])
                       (path pointer json))
                    [ Canvas.pointer press ~x ~y ] "no canvas has Canvas.onPointer"
              | Ticks count ->
                  let rec ticked left (fed, live) =
                    match (left, Result.map (fun value -> (value, path (control (fun fields -> Option.map ignore fields.Control.every) () "onTick") (Wire.json value))) (shown live)) with
                    | 0, _ -> Lwt.return_ok (fed, live)
                    | _, Ok (_, None) when left = count -> Lwt.return_error "the view has no clock: no Widget.onFrame or Widget.every"
                    | _, Ok (_, None) -> Lwt.return_ok (fed, live)
                    | _, Error report -> Lwt.return_error report
                    | _, Ok (value, Some found) ->
                        let* message = Lwt.return (Result.map_error said (Live.message live ~view:value (found @ [ Wire.Key "onTick" ]) [])) in
                        let* live, tasks = Lwt.return (Result.map_error said (Live.updated live message)) in
                        Lwt_result.bind (settled fed 64 live tasks) (fun live -> ticked (left - 1) (fed, live))
                  in
                  ticked count (fed, live)
              | Feed { source; data } -> (
                  let fed = { fed with sources = (source, data) :: List.remove_assoc source fed.sources } in
                  match Result.map (List.find_opt (fun (listening : Live.listening) -> listening.source = source)) (Live.listening live) with
                  | Error error -> Lwt.return_error (said error)
                  | Ok None -> Lwt.return_error ("the program does not listen to " ^ source)
                  | Ok (Some listening) ->
                      let* message = ran fed listening.task in
                      let* live, tasks = Lwt.return (Result.map_error said (Live.updated live message)) in
                      Lwt_result.map (fun live -> (fed, live)) (settled fed 64 live tasks))))
          (function Error report -> failed report | Ok (fed, live) -> steps (number + 1) fed live rest)
  in
  steps 1 { sources = []; calls = [] } live (fst t.steps :: snd t.steps)

let explained = function
  | Unreadable report -> "The replay cannot be read: " ^ report
  | Unbuilt report -> "The app does not build: " ^ report
  | Failed { step; report } -> Printf.sprintf "Step %d: %s" step report
