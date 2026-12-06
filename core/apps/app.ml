module Name = struct
  type t = string

  let of_string text =
    let words = String.split_on_char '-' text in
    let lettered word = word <> "" && String.for_all (function 'a' .. 'z' | '0' .. '9' -> true | _ -> false) word in
    match (String.length text <= 40, words) with
    | true, first :: _ when List.for_all lettered words && (match first.[0] with 'a' .. 'z' -> true | _ -> false) -> Some text
    | _ -> None

  let to_string name = name
  let module_name name = String.concat "" (List.map String.capitalize_ascii (String.split_on_char '-' name))
end

module Version = struct
  type t = { major : int; minor : int; patch : int }

  let make ~major ~minor ~patch = if major >= 0 && minor >= 0 && patch >= 0 then Some { major; minor; patch } else None

  let of_string text =
    let number part = if part <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) part then int_of_string_opt part else None in
    match List.map number (String.split_on_char '.' text) with
    | [ Some major; Some minor; Some patch ] -> make ~major ~minor ~patch
    | _ -> None

  let to_string { major; minor; patch } = Printf.sprintf "%d.%d.%d" major minor patch
end

module Kind = struct
  type t = View | Canvas | Server | Filesystem | Agent | Layer | Game

  let all = [ View; Canvas; Server; Filesystem; Agent; Layer; Game ]

  let to_string = function
    | View -> "view"
    | Canvas -> "canvas"
    | Server -> "server"
    | Filesystem -> "filesystem"
    | Agent -> "agent"
    | Layer -> "layer"
    | Game -> "game"

  let of_string text = List.find_opt (fun kind -> to_string kind = text) all
end

module Scheme_name = struct
  type t = string

  let of_string text =
    match String.length text with
    | 0 -> None
    | length when length <= 40 && (match text.[0] with 'a' .. 'z' -> true | _ -> false) && String.for_all (function 'a' .. 'z' | '0' .. '9' -> true | _ -> false) text -> Some text
    | _ -> None

  let to_string name = name
end

type error =
  | Not_json of string
  | Missing of string
  | Unknown of string
  | Misshaped of { field : string; expected : string }
  | Repeated of { field : string; value : string }

let misshaped field expected = Error (`App (Misshaped { field; expected }))

let once field show items =
  let rec go seen = function
    | [] -> Ok ()
    | item :: _ when List.mem item seen -> Error (`App (Repeated { field; value = show item }))
    | item :: rest -> go (item :: seen) rest
  in
  go [] items

let host_name host = host <> "" && String.for_all (function 'a' .. 'z' | '0' .. '9' | '.' | '-' | ':' | '*' -> true | _ -> false) host

module Server = struct
  type registry = Npm | Pypi
  type reach = Nowhere | Anywhere | Only of string * string list
  type browser = No_browser | Headless_browser
  type files = No_server_files | Own_data

  type t = {
    name : Name.t;
    registry : registry;
    package : string;
    version : Version.t;
    args : string list;
    network : reach;
    browser : browser;
    files : files;
  }

  let registry_name = function Npm -> "npm" | Pypi -> "pypi"

  let command t =
    match t.registry with
    | Npm -> ("npx", [ "-y"; t.package ^ "@" ^ Version.to_string t.version ] @ t.args)
    | Pypi -> ("uvx", [ t.package ^ "==" ^ Version.to_string t.version ] @ t.args)

  let of_json json =
    let ( let* ) = Result.bind in
    let* members =
      match json with
      | `Assoc members ->
          let* () = once "server" Fun.id (List.map fst members) in
          Option.fold ~none:(Ok members)
            ~some:(fun (key, _) -> Error (`App (Unknown ("server." ^ key))))
            (List.find_opt (fun (key, _) -> not (List.mem key [ "name"; "npm"; "pypi"; "version"; "args"; "network"; "browser"; "files" ])) members)
      | _ -> misshaped "server" "an object"
    in
    let member key = List.assoc_opt key members in
    let text field expected parsed = function
      | Some (`String value) -> Option.fold ~none:(misshaped field expected) ~some:Result.ok (parsed value)
      | Some _ -> misshaped field expected
      | None -> Error (`App (Missing field))
    in
    let packaged registry text =
      let scoped, bare =
        match (String.starts_with ~prefix:"@" text, String.index_opt text '/') with
        | true, Some slash -> (Some (String.sub text 1 (slash - 1)), String.sub text (slash + 1) (String.length text - slash - 1))
        | true, None | false, _ -> (None, text)
      in
      let word allowed part = part <> "" && (match part.[0] with 'a' .. 'z' | '0' .. '9' -> true | _ -> false) && String.for_all allowed part in
      let npm = function 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' -> true | _ -> false in
      let pypi = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' | '_' -> true | _ -> false in
      match (registry, scoped, String.length text <= 214) with
      | Npm, Some scope, true when word npm scope && word npm bare -> Some (Npm, text)
      | Npm, None, true when word npm bare -> Some (Npm, text)
      | Pypi, None, true when word pypi (String.lowercase_ascii bare) -> Some (Pypi, text)
      | (Npm | Pypi), _, _ -> None
    in
    let* name = text "server.name" "lowercase words joined by hyphens, such as playwright" Name.of_string (member "name") in
    let* registry, package =
      match (member "npm", member "pypi") with
      | Some npm, None -> text "server.npm" "an npm package such as @playwright/mcp" (packaged Npm) (Some npm)
      | None, Some pypi -> text "server.pypi" "a PyPI package such as mcp-server-time" (packaged Pypi) (Some pypi)
      | Some _, Some _ -> misshaped "server" "one package: npm or pypi, not both"
      | None, None -> Error (`App (Missing "server.npm"))
    in
    let* version = text "server.version" "the exact version it runs, major.minor.patch, such as 0.0.86" Version.of_string (member "version") in
    let* args =
      match member "args" with
      | None -> Ok []
      | Some (`List items) ->
          List.fold_right
            (fun item kept ->
              Result.bind kept (fun kept ->
                  match item with
                  | `String arg when arg <> "" && not (String.contains arg '\000') -> Ok (arg :: kept)
                  | _ -> misshaped "server.args" "a list of arguments"))
            items (Ok [])
      | Some _ -> misshaped "server.args" "a list of arguments"
    in
    let* network =
      match member "network" with
      | None | Some (`String "none") -> Ok Nowhere
      | Some (`String "any") -> Ok Anywhere
      | Some (`Assoc [ ("hosts", `List (first :: rest)) ]) -> (
          let hosts = List.filter_map (function `String host when host_name host -> Some host | _ -> None) (first :: rest) in
          match (List.length hosts = List.length (first :: rest), hosts) with
          | true, first :: rest -> Result.map (fun () -> Only (first, rest)) (once "server.network.hosts" Fun.id (first :: rest))
          | _ -> misshaped "server.network.hosts" "host names such as context7.com")
      | Some _ -> misshaped "server.network" "none, any, or {\"hosts\": [...]}"
    in
    let* browser =
      match member "browser" with
      | None | Some (`String "none") -> Ok No_browser
      | Some (`String "headless") -> Ok Headless_browser
      | Some _ -> misshaped "server.browser" "none or headless"
    in
    let* files =
      match member "files" with
      | None | Some (`String "none") -> Ok No_server_files
      | Some (`String "data") -> Ok Own_data
      | Some _ -> misshaped "server.files" "none or data"
    in
    Ok { name; registry; package; version; args; network; browser; files }

  let to_json t =
    `Assoc
      ([ ("name", `String (Name.to_string t.name)); (registry_name t.registry, `String t.package); ("version", `String (Version.to_string t.version)) ]
      @ (match t.args with [] -> [] | args -> [ ("args", `List (List.map (fun arg -> `String arg) args)) ])
      @ [
          ( "network",
            match t.network with
            | Nowhere -> `String "none"
            | Anywhere -> `String "any"
            | Only (first, rest) -> `Assoc [ ("hosts", `List (List.map (fun host -> `String host) (first :: rest))) ] );
          ("browser", `String (match t.browser with No_browser -> "none" | Headless_browser -> "headless"));
          ("files", `String (match t.files with No_server_files -> "none" | Own_data -> "data"));
        ])
end

type network = No_network | Hosts of string * string list
type files = No_files | Files of Handler.Ceiling.access
type commands = No_commands | Commands

type rights = {
  modules : (string * Handler.Ceiling.access) list;
  calls : string list;
  files : files;
  commands : commands;
  network : network;
}

type t = {
  name : Name.t;
  title : string;
  version : Version.t;
  author : string;
  kinds : Kind.t * Kind.t list;
  scheme : Scheme_name.t option;
  rights : rights;
  server : Server.t option;
  entries : string * string list;
}

let rights ~modules ~calls ~files ~commands ~network =
  let ( let* ) = Result.bind in
  let named text =
    let part index word =
      word <> ""
      && (match (index, word.[0]) with 0, 'a' .. 'z' -> true | 0, _ -> false | _, ('a' .. 'z' | 'A' .. 'Z') -> true | _, _ -> false)
      && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) word
    in
    List.for_all Fun.id (List.mapi part (String.split_on_char '.' text))
  in
  let called text =
    match String.index_opt text '.' with
    | Some dot ->
        named (String.sub text 0 dot)
        && dot + 1 < String.length text
        && String.for_all (function ' ' | '\t' | '\n' | '\r' | '"' -> false | _ -> true) text
    | None -> false
  in
  let* () = once "rights.modules" Fun.id (List.map fst modules) in
  let* () = once "rights.calls" Fun.id calls in
  let* () =
    Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "rights.modules" "a module name such as jira or api.Github")
      (List.find_opt (fun (name, _) -> not (named name)) modules)
  in
  let* () =
    Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "rights.calls" "a call's full name such as teaide.open_file")
      (List.find_opt (fun call -> not (called call)) calls)
  in
  let* () =
    match network with
    | No_network -> Ok ()
    | Hosts (first, rest) ->
        let* () = once "rights.network.hosts" Fun.id (first :: rest) in
        Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "rights.network.hosts" "host names such as api.example.com")
          (List.find_opt
             (fun host -> not (host_name host))
             (first :: rest))
  in
  Ok { modules = List.sort compare modules; calls = List.sort compare calls; files; commands; network }

let make ~name ~title ~version ~author ~kinds ~scheme ~rights ~server ~entries =
  let ( let* ) = Result.bind in
  let* () =
    match (List.find_map (function Kind.Server | Filesystem as kind -> Some kind | View | Canvas | Agent | Layer | Game -> None) (fst kinds :: snd kinds), scheme) with
    | Some _, Some _ | None, None -> Ok ()
    | Some _, None -> Error (`App (Missing "scheme"))
    | None, Some _ -> misshaped "scheme" "left out: only a server or a filesystem answers a scheme"
  in
  let line text = String.trim text <> "" && not (String.contains text '\n') in
  let* () = if line title then Ok () else misshaped "title" "one line of text" in
  let* () = if line author then Ok () else misshaped "author" "one line of text" in
  let* () = once "kinds" Kind.to_string (fst kinds :: snd kinds) in
  let* () = once "entries" Fun.id (fst entries :: snd entries) in
  let* () =
    if
      List.for_all
        (fun entry ->
          entry <> ""
          && (match entry.[0] with 'A' .. 'Z' -> true | _ -> false)
          && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false) entry)
        (fst entries :: snd entries)
    then Ok ()
    else misshaped "entries" "module names such as StarField"
  in
  Ok { name; title; version; author; kinds; scheme; rights; server; entries }

let to_json t =
  let access_to_string : Handler.Ceiling.access -> string = function Reads -> "reads" | Acts -> "acts" in
  let strings items = `List (List.map (fun item -> `String item) items) in
  `Assoc
    ([
      ("name", `String (Name.to_string t.name));
      ("title", `String t.title);
      ("version", `String (Version.to_string t.version));
      ("author", `String t.author);
      ("kinds", strings (List.map Kind.to_string (fst t.kinds :: snd t.kinds)));
    ]
    @ Option.fold ~none:[] ~some:(fun scheme -> [ ("scheme", `String (Scheme_name.to_string scheme)) ]) t.scheme
    @ [
      ( "rights",
        `Assoc
          [
            ("modules", `Assoc (List.map (fun (name, access) -> (name, `String (access_to_string access))) t.rights.modules));
            ("calls", strings t.rights.calls);
            ("files", `String (match t.rights.files with No_files -> "none" | Files access -> access_to_string access));
            ("commands", `String (match t.rights.commands with No_commands -> "none" | Commands -> "run"));
            ("network", match t.rights.network with No_network -> `String "none" | Hosts (first, rest) -> `Assoc [ ("hosts", strings (first :: rest)) ]);
          ] );
    ]
    @ Option.fold ~none:[] ~some:(fun server -> [ ("server", Server.to_json server) ]) t.server
    @ [ ("entries", strings (fst t.entries :: snd t.entries)) ])

let of_json json =
  let ( let* ) = Result.bind in
  let fields field known = function
    | `Assoc members ->
        let* () = once field Fun.id (List.map fst members) in
        Option.fold ~none:(Ok members)
          ~some:(fun (key, _) -> Error (`App (Unknown (if field = "" then key else field ^ "." ^ key))))
          (List.find_opt (fun (key, _) -> not (List.mem key known)) members)
    | _ -> misshaped (if field = "" then "app.json" else field) "an object"
  in
  let text field expected parsed = function
    | `String value -> Option.fold ~none:(misshaped field expected) ~some:Result.ok (parsed value)
    | _ -> misshaped field expected
  in
  let texts field expected parsed = function
    | `List items ->
        List.fold_right
          (fun item kept -> Result.bind kept (fun kept -> Result.map (fun item -> item :: kept) (text field expected parsed item)))
          items (Ok [])
    | _ -> misshaped field ("a list of " ^ expected)
  in
  let some_of field = function [] -> misshaped field "at least one" | first :: rest -> Ok (first, rest) in
  let access field = text field "reads or acts" (function "reads" -> Some Handler.Ceiling.Reads | "acts" -> Some Acts | _ -> None) in
  let* top = fields "" [ "name"; "title"; "version"; "author"; "kinds"; "scheme"; "rights"; "server"; "entries" ] json in
  let required field = Option.fold ~none:(Error (`App (Missing field))) ~some:Result.ok (List.assoc_opt field top) in
  let* name = Result.bind (required "name") (text "name" "lowercase words joined by hyphens, such as star-field" Name.of_string) in
  let* title = Result.bind (required "title") (text "title" "text" Option.some) in
  let* version = Result.bind (required "version") (text "version" "major.minor.patch, such as 0.1.0" Version.of_string) in
  let* author = Result.bind (required "author") (text "author" "text" Option.some) in
  let* kinds =
    Result.bind (required "kinds") (fun kinds ->
        Result.bind
          (texts "kinds" (String.concat ", " (List.map Kind.to_string Kind.all)) Kind.of_string kinds)
          (some_of "kinds"))
  in
  let* scheme =
    Option.fold ~none:(Ok None)
      ~some:(fun scheme -> Result.map Option.some (text "scheme" "lowercase letters and digits starting with a letter, such as recipes" Scheme_name.of_string scheme))
      (List.assoc_opt "scheme" top)
  in
  let* entries = Result.bind (required "entries") (fun entries -> Result.bind (texts "entries" "module names" Option.some entries) (some_of "entries")) in
  let* given = fields "rights" [ "modules"; "calls"; "files"; "commands"; "network" ] (Option.value ~default:(`Assoc []) (List.assoc_opt "rights" top)) in
  let member key = List.assoc_opt key given in
  let* modules =
    match member "modules" with
    | None -> Ok []
    | Some (`Assoc members) ->
        Result.bind (once "rights.modules" Fun.id (List.map fst members)) (fun () ->
            List.fold_right
              (fun (name, value) kept -> Result.bind kept (fun kept -> Result.map (fun access -> (name, access) :: kept) (access ("rights.modules." ^ name) value)))
              members (Ok []))
    | Some _ -> misshaped "rights.modules" "an object of module names to reads or acts"
  in
  let* calls = Option.fold ~none:(Ok []) ~some:(texts "rights.calls" "call names" Option.some) (member "calls") in
  let* files =
    Option.fold ~none:(Ok No_files)
      ~some:(text "rights.files" "none, reads or acts" (function "none" -> Some No_files | "reads" -> Some (Files Reads) | "acts" -> Some (Files Acts) | _ -> None))
      (member "files")
  in
  let* commands =
    Option.fold ~none:(Ok No_commands) ~some:(text "rights.commands" "none or run" (function "none" -> Some No_commands | "run" -> Some Commands | _ -> None)) (member "commands")
  in
  let* network =
    match member "network" with
    | None | Some (`String "none") -> Ok No_network
    | Some (`Assoc _ as hosts) ->
        let* hosts = fields "rights.network" [ "hosts" ] hosts in
        Result.bind
          (Option.fold ~none:(Error (`App (Missing "rights.network.hosts"))) ~some:(texts "rights.network.hosts" "host names" Option.some) (List.assoc_opt "hosts" hosts))
          (fun hosts -> Result.map (fun (first, rest) -> Hosts (first, rest)) (some_of "rights.network.hosts" hosts))
    | Some _ -> misshaped "rights.network" "none, or {\"hosts\": [...]}"
  in
  let* rights = rights ~modules ~calls ~files ~commands ~network in
  let* server = Option.fold ~none:(Ok None) ~some:(fun server -> Result.map Option.some (Server.of_json server)) (List.assoc_opt "server" top) in
  make ~name ~title ~version ~author ~kinds ~scheme ~rights ~server ~entries

let parse text = match Yojson.Safe.from_string text with json -> of_json json | exception Yojson.Json_error report -> Error (`App (Not_json report))
let print t = Yojson.Safe.pretty_to_string (to_json t) ^ "\n"

let grants rights =
  List.map (fun (name, access) -> Handler.Ceiling.Module { name; access }) rights.modules
  @ List.map (fun call -> Handler.Ceiling.Call call) rights.calls
  @ (match rights.files with No_files -> [] | Files access -> [ Handler.Ceiling.Files access ])
  @ (match rights.commands with No_commands -> [] | Commands -> [ Handler.Ceiling.Commands ])
  @ match rights.network with No_network -> [] | Hosts (first, rest) -> [ Handler.Ceiling.Hosts (first :: rest) ]

let lines t =
  let served = Option.map (fun (server : Server.t) -> Name.to_string server.name) t.server in
  List.map
    (fun (name, access) ->
      match (name, (access : Handler.Ceiling.access)) with
      | "listen", _ -> "Follow feeds (listen)"
      | _ when Some name = served -> "Use " ^ name ^ ", the server it brings: what you do in the app runs it without asking again"
      | _, Reads -> "Read through " ^ name
      | _, Acts -> "Read and change through " ^ name ^ " (each change still asks you)")
    t.rights.modules
  @ List.map (fun call -> "Call " ^ call) t.rights.calls
  @ [
      (match t.rights.files with No_files -> "Project files: none" | Files Reads -> "Project files: read" | Files Acts -> "Project files: read and write");
      (match t.rights.commands with No_commands -> "Commands: none" | Commands -> "Commands: run them");
      (match t.rights.network with No_network -> "Network: none" | Hosts (first, rest) -> "Network: " ^ String.concat ", " (first :: rest));
    ]
  @ Option.fold ~none:[]
      ~some:(fun (server : Server.t) ->
        [
          "Runs " ^ server.package ^ " " ^ Version.to_string server.version ^ " from " ^ Server.registry_name server.registry
          ^ " on this machine, as you: TeaIDE does not sandbox it yet";
          (match server.network with
          | Nowhere -> "Its server's network: none"
          | Anywhere -> "Its server's network: any site"
          | Only (first, rest) -> "Its server's network: " ^ String.concat ", " (first :: rest));
        ]
        @ (match server.browser with No_browser -> [] | Headless_browser -> [ "Its server drives a headless browser with a fresh profile" ])
        @ (match server.files with No_server_files -> [] | Own_data -> [ "Its server keeps files in the app's own data folder" ])
        @ [ "Agents may call its " ^ Name.to_string server.name ^ " tools too; their changes still ask you" ])
      t.server

let explained = function
  | Not_json report -> "app.json is not JSON: " ^ report
  | Missing field -> "app.json has no " ^ field ^ "."
  | Unknown field -> "app.json has a field it does not know: " ^ field ^ "."
  | Misshaped { field; expected } -> "app.json's " ^ field ^ " should be " ^ expected ^ "."
  | Repeated { field; value } -> "app.json's " ^ field ^ " names " ^ value ^ " twice."
