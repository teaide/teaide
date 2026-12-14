type step =
  | Shows of string
  | Hides of string
  | Press of string
  | Key of string
  | Submit of { field : string; text : string }
  | Pointer of { press : Canvas.press; x : float; y : float }
  | Feed of { source : string; data : Yojson.Safe.t }
  | Answer of { call : string; answer : (Yojson.Safe.t, string) result }

(** What the replay has fed so far: each source's data, and each call's answer. *)
type fed = { sources : (string * Yojson.Safe.t) list; calls : (string * (Yojson.Safe.t, string) result) list }

type t = { entry : string; steps : step * step list }
type failure = Unreadable of string | Unbuilt of string | Failed of { step : int; report : string }

let of_json json =
  let unreadable report = Error (`Replay (Unreadable report)) in
  let number = function `Int n -> Some (Float.of_int n) | `Float f -> Some f | _ -> None in
  let step index (json : Yojson.Safe.t) =
    let wrong () = unreadable (Printf.sprintf "step %d is not one of shows, hides, press, key, submit, pointer, feed or answer, as the examples write them" index) in
    match json with
    | `Assoc [ ("shows", `String text) ] -> Ok (Shows text)
    | `Assoc [ ("hides", `String text) ] -> Ok (Hides text)
    | `Assoc [ ("press", `String label) ] -> Ok (Press label)
    | `Assoc [ ("key", `String key) ] -> Ok (Key key)
    | `Assoc [ ("submit", `Assoc fields) ] -> (
        match (List.sort compare fields) with [ ("field", `String field); ("text", `String text) ] -> Ok (Submit { field; text }) | _ -> wrong ())
    | `Assoc [ ("pointer", `Assoc fields) ] -> (
        match
          ( List.assoc_opt "press" fields,
            Option.bind (List.assoc_opt "x" fields) number,
            Option.bind (List.assoc_opt "y" fields) number,
            List.length fields )
        with
        | Some (`String "down"), Some x, Some y, 3 -> Ok (Pointer { press = Canvas.Down; x; y })
        | Some (`String "up"), Some x, Some y, 3 -> Ok (Pointer { press = Up; x; y })
        | Some (`String "move"), Some x, Some y, 3 -> Ok (Pointer { press = Move; x; y })
        | _ -> wrong ())
    | `Assoc [ ("feed", `Assoc fields) ] -> (
        match List.sort compare fields with [ ("data", data); ("source", `String source) ] -> Ok (Feed { source; data }) | _ -> wrong ())
    | `Assoc [ ("answer", `Assoc fields) ] -> (
        match List.sort compare fields with
        | [ ("call", `String call); ("data", data) ] -> Ok (Answer { call; answer = Ok data })
        | [ ("call", `String call); ("error", `String words) ] -> Ok (Answer { call; answer = Error words })
        | _ -> wrong ())
    | _ -> wrong ()
  in
  match json with
  | `Assoc fields -> (
      match (List.sort compare fields) with
      | [ ("entry", `String entry); ("steps", `List (first :: rest)) ] ->
          Result.bind (step 1 first) (fun first ->
              Result.map
                (fun rest -> { entry; steps = (first, rest) })
                (List.fold_right
                   (fun (index, json) kept -> Result.bind kept (fun kept -> Result.map (fun step -> step :: kept) (step index json)))
                   (List.mapi (fun index json -> (index + 2, json)) rest)
                   (Ok [])))
      | _ -> unreadable "a replay is {\"entry\": \"Module\", \"steps\": [at least one step]}")
  | _ -> unreadable "a replay is a JSON object"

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
  let rec texts (json : Yojson.Safe.t) = match json with `String text -> [ text ] | `List items -> List.concat_map texts items | `Assoc members -> List.concat_map (fun (_, member) -> texts member) members | _ -> [] in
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
        | `Assoc members -> List.find_map (fun (key, member) -> go (Wire.Key key :: path) member) members
        | _ -> None
    in
    go [] json
  in
  let member name value = function `Assoc members -> List.assoc_opt name members = Some value | _ -> false in
  let has name = function `Assoc members -> List.mem_assoc name members | _ -> false in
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
                    (Option.map (fun path -> path @ [ Wire.Key "onPress" ]) (path (fun node -> member "label" (`String label) node && has "onPress" node) json))
                    [] ("no button is labelled " ^ label)
              | Key key ->
                  acted
                    (Option.map (fun path -> path @ [ Wire.Key "onKey" ]) (path (fun node -> member "key" (`String key) node && has "onKey" node) json))
                    [] ("no Widget.keys binds " ^ key)
              | Submit { field; text } ->
                  acted
                    (Option.map (fun path -> path @ [ Wire.Key "onSubmit" ]) (path (fun node -> member "placeholder" (`String field) node && has "onSubmit" node) json))
                    [ Value.V_string text ] ("no field has the placeholder " ^ field)
              | Pointer { press; x; y } ->
                  acted
                    (Option.map
                       (fun path -> path @ [ Wire.Key "pointer"; Wire.Index 1 ])
                       (path (function `Assoc members -> (match List.assoc_opt "pointer" members with Some (`List (`String "Just" :: _)) -> true | _ -> false) | _ -> false) json))
                    [ Canvas.pointer press ~x ~y ] "no canvas has Canvas.onPointer"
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
