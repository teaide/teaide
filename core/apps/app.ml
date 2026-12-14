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
  type t =
    | View [@name "view"]
    | Canvas [@name "canvas"]
    | Server [@name "server"]
    | Filesystem [@name "filesystem"]
    | Agent [@name "agent"]
    | Layer [@name "layer"]
    | Game [@name "game"]
  [@@deriving json, jsonschema] [@@compact_variants]

  let all = [ View; Canvas; Server; Filesystem; Agent; Layer; Game ]
  let to_string kind = Yojson.Basic.Util.to_string (to_json kind)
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

module Chat = struct
  type opener = { subject : Protocol.subject_kind; view : string option }
  type preview = { subject : Protocol.subject_kind; matching : string option; height : Chat_api.Height.t }
  type listening = Deaf | Listening of { events : Chat_api.Activity.listen * Chat_api.Activity.listen list; reading : Chat_api.Activity.reading }
  type act = Say | Rule_changes
  type t = { opens : opener list; previews : preview list; listening : listening; appears : Chat_api.Appearance.place list; acts : act list }

  let none = { opens = []; previews = []; listening = Deaf; appears = []; acts = [] }
  let act_to_string = function Say -> "chat.say" | Rule_changes -> "changes.rule"

  let make ~opens ~previews ~listening ~appears ~acts =
    let ( let* ) = Result.bind in
    let word text = text <> "" && String.length text <= 40 && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) text in
    let line text = String.trim text <> "" && String.length text <= 200 && not (String.contains text '\n') in
    let* () = once "chat.opens" Chat_api.Subject.kind_to_string (List.map (fun (opener : opener) -> opener.subject) opens) in
    let* () =
      once "chat.previews" Fun.id
        (List.map (fun (preview : preview) -> Chat_api.Subject.kind_to_string preview.subject ^ Option.fold ~none:"" ~some:(fun pattern -> " " ^ pattern) preview.matching) previews)
    in
    let* () =
      Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "chat.opens.as" "a short lowercase word such as diff")
        (List.find_opt (fun (opener : opener) -> Option.fold ~none:false ~some:(fun view -> not (word view)) opener.view) opens)
    in
    let* () =
      Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "chat.previews.match" "one line, such as figma.com/file/*")
        (List.find_opt (fun (preview : preview) -> Option.fold ~none:false ~some:(fun pattern -> not (line pattern)) preview.matching) previews)
    in
    let* () =
      match listening with
      | Deaf -> Ok ()
      | Listening { events = first, rest; _ } -> once "chat.listens" Chat_api.Activity.listen_to_string (first :: rest)
    in
    let* () =
      once "chat.appears"
        (fun (place : Chat_api.Appearance.place) -> match place with Inline -> "inline" | Banner -> "banner" | Cover _ -> "cover")
        appears
    in
    let* () = once "chat.acts" act_to_string acts in
    Ok { opens; previews; listening; appears; acts }

  let to_json t =
    let strings items = `List (List.map (fun item -> `String item) items) in
    let some field = function [] -> [] | items -> [ (field, `List items) ] in
    `Assoc
      (some "opens"
         (List.map
            (fun (opener : opener) ->
              `Assoc
                (("subject", `String (Chat_api.Subject.kind_to_string opener.subject)) :: Option.fold ~none:[] ~some:(fun view -> [ ("as", `String view) ]) opener.view))
            t.opens)
      @ some "previews"
          (List.map
             (fun (preview : preview) ->
               `Assoc
                 ((("subject", `String (Chat_api.Subject.kind_to_string preview.subject)) :: Option.fold ~none:[] ~some:(fun pattern -> [ ("match", `String pattern) ]) preview.matching)
                 @ [ ("height", `Int (Chat_api.Height.to_int preview.height)) ]))
             t.previews)
      @ (match t.listening with
        | Deaf -> []
        | Listening { events = first, rest; reading } ->
            ("listens", strings (List.map Chat_api.Activity.listen_to_string (first :: rest)))
            :: (match reading with Words -> [ ("reads", `String "words") ] | Blind -> []))
      @ some "appears"
          (List.map
             (fun (place : Chat_api.Appearance.place) ->
               match place with
               | Inline -> `String "inline"
               | Banner -> `String "banner"
               | Cover seconds -> `Assoc [ ("cover", `Assoc [ ("seconds", `Int (Chat_api.Seconds.to_int seconds)) ]) ])
             t.appears)
      @ some "acts" (List.map (fun act -> `String (act_to_string act)) t.acts))

  let of_json json =
    let ( let* ) = Result.bind in
    let fields field known = function
      | `Assoc members ->
          let* () = once field Fun.id (List.map fst members) in
          Option.fold ~none:(Ok members)
            ~some:(fun (key, _) -> Error (`App (Unknown (field ^ "." ^ key))))
            (List.find_opt (fun (key, _) -> not (List.mem key known)) members)
      | _ -> misshaped field "an object"
    in
    let each field expected parsed = function
      | None -> Ok []
      | Some (`List items) ->
          List.fold_right
            (fun item kept -> Result.bind kept (fun kept -> Result.map (fun item -> item :: kept) (parsed item)))
            items (Ok [])
      | Some _ -> misshaped field ("a list of " ^ expected)
    in
    let subject field = function
      | Some (`String text) ->
          Option.fold ~none:(misshaped field (String.concat ", " (List.map Chat_api.Subject.kind_to_string Chat_api.Subject.kinds))) ~some:Result.ok
            (Chat_api.Subject.kind_of_string text)
      | Some _ -> misshaped field "a subject such as file.changed"
      | None -> Error (`App (Missing field))
    in
    let optional field = function Some (`String text) -> Ok (Some text) | None -> Ok None | Some _ -> misshaped field "text" in
    let* top = fields "chat" [ "opens"; "previews"; "listens"; "reads"; "appears"; "acts" ] json in
    let member key = List.assoc_opt key top in
    let* opens =
      each "chat.opens" "{ \"subject\": ..., \"as\": ... }"
        (fun item ->
          let* opener = fields "chat.opens" [ "subject"; "as" ] item in
          let* subject = subject "chat.opens.subject" (List.assoc_opt "subject" opener) in
          let* view = optional "chat.opens.as" (List.assoc_opt "as" opener) in
          Ok { subject; view })
        (member "opens")
    in
    let* previews =
      each "chat.previews" "{ \"subject\": ..., \"match\": ..., \"height\": ... }"
        (fun item ->
          let* preview = fields "chat.previews" [ "subject"; "match"; "height" ] item in
          let* subject = subject "chat.previews.subject" (List.assoc_opt "subject" preview) in
          let* matching = optional "chat.previews.match" (List.assoc_opt "match" preview) in
          let* height =
            match List.assoc_opt "height" preview with
            | Some (`Int height) -> Option.fold ~none:(misshaped "chat.previews.height" "1 to 240 pixels") ~some:Result.ok (Chat_api.Height.of_int height)
            | Some _ -> misshaped "chat.previews.height" "1 to 240 pixels"
            | None -> Error (`App (Missing "chat.previews.height"))
          in
          Ok { subject; matching; height })
        (member "previews")
    in
    let heard = "chat.active, turn.started or turn.finished" in
    let* listens =
      each "chat.listens" heard
        (function
          | `String text -> Option.fold ~none:(misshaped "chat.listens" heard) ~some:Result.ok (Chat_api.Activity.listen_of_string text)
          | _ -> misshaped "chat.listens" heard)
        (member "listens")
    in
    let* listening =
      match (listens, member "reads") with
      | [], None -> Ok Deaf
      | [], Some _ -> misshaped "chat.reads" "left out: a widget reads the words only of the chats it listens to (chat.listens)"
      | first :: rest, (None | Some (`String "none")) -> Ok (Listening { events = (first, rest); reading = Blind })
      | first :: rest, Some (`String "words") -> Ok (Listening { events = (first, rest); reading = Words })
      | _ :: _, Some _ -> misshaped "chat.reads" "none or words"
    in
    let placed = "inline, banner or { \"cover\": { \"seconds\": 1 to 60 } }" in
    let* appears =
      each "chat.appears" placed
        (function
          | `String "inline" -> Ok Chat_api.Appearance.Inline
          | `String "banner" -> Ok Chat_api.Appearance.Banner
          | `Assoc [ ("cover", `Assoc [ ("seconds", `Int seconds) ]) ] ->
              Option.fold ~none:(misshaped "chat.appears.cover.seconds" "1 to 60 seconds") ~some:(fun seconds -> Ok (Chat_api.Appearance.Cover seconds)) (Chat_api.Seconds.of_int seconds)
          | _ -> misshaped "chat.appears" placed)
        (member "appears")
    in
    let* acts =
      each "chat.acts" "chat.say or changes.rule"
        (function `String "chat.say" -> Ok Say | `String "changes.rule" -> Ok Rule_changes | _ -> misshaped "chat.acts" "chat.say or changes.rule")
        (member "acts")
    in
    make ~opens ~previews ~listening ~appears ~acts

  let lines t =
    let subjects (kind : Protocol.subject_kind) =
      match kind with
      | Subject_file_changed -> "changed files"
      | Subject_file_read -> "files the agents read"
      | Subject_changes -> "a chat's changes"
      | Subject_link -> "links"
      | Subject_command_ran -> "commands the agents ran"
    in
    List.map (fun (opener : opener) -> "Open " ^ subjects opener.subject ^ " from a chat when you pick it") t.opens
    @ List.map (fun (preview : preview) -> "Preview " ^ subjects preview.subject ^ " in a chat's thread") t.previews
    @ (match t.listening with
      | Deaf -> []
      | Listening { reading = Blind; _ } -> [ "Know when I'm in a chat and for how long — not what I or the agents write" ]
      | Listening { reading = Words; _ } -> [ "Know when I'm in a chat and for how long"; "Read what I and the agents write in my chats" ])
    @ List.map
        (fun (place : Chat_api.Appearance.place) ->
          match place with
          | Inline -> "Appear in my chats as a card"
          | Banner -> "Appear in my chats as a banner over the composer"
          | Cover seconds -> Printf.sprintf "Cover the screen for up to %d seconds — always with Skip; the agents keep working" (Chat_api.Seconds.to_int seconds))
        t.appears
    @ List.map (function Say -> "Say in the chat it opened from" | Rule_changes -> "Accept or discard the changed files it opened") t.acts
end

module Bar = struct
  let to_json (t : Chat_api.Bar.t) =
    match t with
    | No_bar -> `Null
    | Bar { time; reach } ->
        `Assoc
          ((match time with No_time -> [] | Active_time -> [ ("knows", `List [ `String "time.active" ]) ])
          @ [ ("shows", `String (match reach with In_bar_only -> "bar" | Above_apps -> "above")) ])

  let of_json json : (Chat_api.Bar.t, _) result =
    let ( let* ) = Result.bind in
    let* members =
      match json with
      | `Assoc members ->
          let* () = once "bar" Fun.id (List.map fst members) in
          Option.fold ~none:(Ok members)
            ~some:(fun (key, _) -> Error (`App (Unknown ("bar." ^ key))))
            (List.find_opt (fun (key, _) -> not (List.mem key [ "knows"; "shows" ])) members)
      | _ -> misshaped "bar" "an object"
    in
    let* time =
      match List.assoc_opt "knows" members with
      | None | Some (`List []) -> Ok Chat_api.Bar.No_time
      | Some (`List [ `String "time.active" ]) -> Ok Chat_api.Bar.Active_time
      | Some _ -> misshaped "bar.knows" "[ \"time.active\" ], or left out"
    in
    let* reach =
      match List.assoc_opt "shows" members with
      | Some (`String "bar") -> Ok Chat_api.Bar.In_bar_only
      | Some (`String "above") -> Ok Chat_api.Bar.Above_apps
      | Some _ -> misshaped "bar.shows" "bar or above"
      | None -> Error (`App (Missing "bar.shows"))
    in
    Ok (Chat_api.Bar.Bar { time; reach })

  let lines (t : Chat_api.Bar.t) =
    match t with
    | No_bar -> []
    | Bar { time; reach } ->
        (match time with No_time -> [] | Active_time -> [ "Know how long I'm in TeaIDE — not which app I'm in, nor what I or the agents write" ])
        @ [
            (match reach with
            | In_bar_only -> "Sit in the app bar"
            | Above_apps -> "Show above any app — a card in the open chat, a banner over the rest; until then only its place in the bar");
          ]
end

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
type people = No_people | See_people | Invite_people
type devices = No_devices | See_devices | Pair_devices | Reach_devices
type account = No_account | See_account | Sign_in_account

type rights = {
  modules : (string * Handler.Ceiling.access) list;
  calls : string list;
  files : files;
  commands : commands;
  network : network;
  people : people;
  devices : devices;
  account : account;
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
  chat : Chat.t;
  bar : Chat_api.Bar.t;
  entries : string * string list;
}

let rights ~modules ~calls ~files ~commands ~network ~people ~devices ~account =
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
  let sections = [ "people"; "phone"; "cloud" ] in
  let* () =
    Option.fold ~none:(Ok ())
      ~some:(fun (name, _) -> misshaped ("rights.modules." ^ name) "left out: people, devices and the account have their own sections, rights.people, rights.devices and rights.account")
      (List.find_opt (fun (name, _) -> List.mem (List.hd (String.split_on_char '.' name)) sections) modules)
  in
  let* () =
    Option.fold ~none:(Ok ())
      ~some:(fun call -> misshaped ("rights.calls." ^ call) "left out: people, devices and the account have their own sections, rights.people, rights.devices and rights.account")
      (List.find_opt (fun call -> List.mem (List.hd (String.split_on_char '.' call)) sections) calls)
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
  Ok { modules = List.sort compare modules; calls = List.sort compare calls; files; commands; network; people; devices; account }

let make ~name ~title ~version ~author ~kinds ~scheme ~rights ~server ~chat ~bar ~entries =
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
  Ok { name; title; version; author; kinds; scheme; rights; server; chat; bar; entries }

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
          ([
            ("modules", `Assoc (List.map (fun (name, access) -> (name, `String (access_to_string access))) t.rights.modules));
            ("calls", strings t.rights.calls);
            ("files", `String (match t.rights.files with No_files -> "none" | Files access -> access_to_string access));
            ("commands", `String (match t.rights.commands with No_commands -> "none" | Commands -> "run"));
            ("network", match t.rights.network with No_network -> `String "none" | Hosts (first, rest) -> `Assoc [ ("hosts", strings (first :: rest)) ]);
          ]
          @ (match t.rights.people with No_people -> [] | See_people -> [ ("people", `String "see") ] | Invite_people -> [ ("people", `String "invite") ])
          @ (match t.rights.devices with No_devices -> [] | See_devices -> [ ("devices", `String "see") ] | Pair_devices -> [ ("devices", `String "pair") ] | Reach_devices -> [ ("devices", `String "reach") ])
          @ match t.rights.account with No_account -> [] | See_account -> [ ("account", `String "see") ] | Sign_in_account -> [ ("account", `String "sign-in") ]) );
    ]
    @ Option.fold ~none:[] ~some:(fun server -> [ ("server", Server.to_json server) ]) t.server
    @ (match t.chat = Chat.none with true -> [] | false -> [ ("chat", Chat.to_json t.chat) ])
    @ (match t.bar with No_bar -> [] | Bar _ -> [ ("bar", Bar.to_json t.bar) ])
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
  let* top = fields "" [ "name"; "title"; "version"; "author"; "kinds"; "scheme"; "rights"; "server"; "chat"; "bar"; "entries" ] json in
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
  let* given = fields "rights" [ "modules"; "calls"; "files"; "commands"; "network"; "people"; "devices"; "account" ] (Option.value ~default:(`Assoc []) (List.assoc_opt "rights" top)) in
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
  let* people =
    Option.fold ~none:(Ok No_people)
      ~some:(text "rights.people" "none, see or invite" (function "none" -> Some No_people | "see" -> Some See_people | "invite" -> Some Invite_people | _ -> None))
      (member "people")
  in
  let* devices =
    Option.fold ~none:(Ok No_devices)
      ~some:(text "rights.devices" "none, see, pair or reach" (function "none" -> Some No_devices | "see" -> Some See_devices | "pair" -> Some Pair_devices | "reach" -> Some Reach_devices | _ -> None))
      (member "devices")
  in
  let* account =
    Option.fold ~none:(Ok No_account)
      ~some:(text "rights.account" "none, see or sign-in" (function "none" -> Some No_account | "see" -> Some See_account | "sign-in" -> Some Sign_in_account | _ -> None))
      (member "account")
  in
  let* rights = rights ~modules ~calls ~files ~commands ~network ~people ~devices ~account in
  let* server = Option.fold ~none:(Ok None) ~some:(fun server -> Result.map Option.some (Server.of_json server)) (List.assoc_opt "server" top) in
  let* chat = Option.fold ~none:(Ok Chat.none) ~some:Chat.of_json (List.assoc_opt "chat" top) in
  let* bar = Option.fold ~none:(Ok Chat_api.Bar.No_bar) ~some:Bar.of_json (List.assoc_opt "bar" top) in
  make ~name ~title ~version ~author ~kinds ~scheme ~rights ~server ~chat ~bar ~entries

let parse text = match Yojson.Safe.from_string text with json -> of_json json | exception Yojson.Json_error report -> Error (`App (Not_json report))
let print t = Yojson.Safe.pretty_to_string (to_json t) ^ "\n"

let sectioned people devices account =
  List.map
    (fun call -> Handler.Ceiling.Call call)
    ((match people with
     | No_people -> []
     | See_people -> [ "listen.people.here"; "listen.people.agents"; "listen.people.project" ]
     | Invite_people -> [ "listen.people.here"; "listen.people.agents"; "listen.people.project"; "listen.people.invites"; "listen.people.secrets"; "people.invite"; "people.revoke" ])
    @ (match devices with
      | No_devices -> []
      | See_devices -> [ "listen.phone.paired"; "listen.phone.reach" ]
      | Pair_devices -> [ "listen.phone.paired"; "listen.phone.reach"; "phone.pair"; "phone.revoke"; "phone.test" ]
      | Reach_devices -> [ "listen.phone.paired"; "listen.phone.reach"; "phone.pair"; "phone.revoke"; "phone.test"; "phone.wifi" ])
    @ match account with
      | No_account -> []
      | See_account -> [ "listen.cloud.account"; "listen.cloud.devices"; "listen.cloud.waiting"; "listen.cloud.owner" ]
      | Sign_in_account -> [ "listen.cloud.account"; "listen.cloud.devices"; "listen.cloud.waiting"; "listen.cloud.owner"; "cloud.sign_in"; "cloud.sign_out"; "cloud.revoke" ])

let grants rights =
  sectioned rights.people rights.devices rights.account
  @ List.map (fun (name, access) -> Handler.Ceiling.Module { name; access }) rights.modules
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
  @ (let refused line = match (t.chat = Chat.none, t.bar) with true, No_bar -> [ line ] | _ -> [] in
     (match t.rights.files with No_files -> refused "Project files: none" | Files Reads -> [ "Project files: read" ] | Files Acts -> [ "Project files: read and write" ])
     @ (match t.rights.commands with No_commands -> refused "Commands: none" | Commands -> [ "Commands: run them" ])
     @ match t.rights.network with No_network -> refused "Network: none" | Hosts (first, rest) -> [ "Network: " ^ String.concat ", " (first :: rest) ])
  @ (match t.rights.people with
    | No_people -> []
    | See_people -> [ "See who is here in this project and where they are" ]
    | Invite_people ->
        [ "See who is here in this project and where they are"; "Make and revoke invite links to this project as you, never with a role above yours" ])
  @ (match t.rights.devices with
    | No_devices -> []
    | See_devices -> [ "See the phones and tablets paired with this computer" ]
    | Pair_devices -> [ "See the phones and tablets paired with this computer"; "Pair a phone or tablet with this computer and unpair one, when you are its owner" ]
    | Reach_devices ->
        [
          "See the phones and tablets paired with this computer";
          "Pair a phone or tablet with this computer and unpair one, when you are its owner";
          "Let phones on this Wi-Fi reach this computer and stop them, when you are its owner";
        ])
  @ (match t.rights.account with
    | No_account -> []
    | See_account -> [ "See the TeaIDE account this computer is signed in to, and its devices" ]
    | Sign_in_account ->
        [
          "See the TeaIDE account this computer is signed in to, and its devices";
          "Sign this computer in to your TeaIDE account and out of it, and remove one of its devices, when you are its owner";
        ])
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
  @ Bar.lines t.bar @ Chat.lines t.chat

let explained = function
  | Not_json report -> "app.json is not JSON: " ^ report
  | Missing field -> "app.json has no " ^ field ^ "."
  | Unknown field -> "app.json has a field it does not know: " ^ field ^ "."
  | Misshaped { field; expected } -> "app.json's " ^ field ^ " should be " ^ expected ^ "."
  | Repeated { field; value } -> "app.json's " ^ field ^ " names " ^ value ^ " twice."
