open Lwt.Syntax

type hit = { title : string; url : string; snippet : string }
type readable = { title : string; text : string }
type backend = Stubbed of string option | Endpoint of string | Claude_code of string | Unavailable
type error = No_search | Unrecorded of string | Unreached of string | Answered of int | Unreadable of string | Not_text of string

let backend () =
  let set name = Option.bind (Sys.getenv_opt name) (function "" -> None | value -> Some value) in
  let file text = match String.starts_with ~prefix:"file://" text with true -> String.sub text 7 (String.length text - 7) | false -> text in
  match (set "TEAIDE_WEB_STUB", set "TEAIDE_PROJECT_SEARCH_ROOTS", set "TEAIDE_WEB_SEARCH") with
  | Some stub, _, _ -> Stubbed (Some (file stub))
  | None, Some _, _ -> Stubbed None
  | None, None, Some endpoint -> Endpoint endpoint
  | None, None, None ->
      Option.fold ~none:Unavailable
        ~some:(fun program -> Claude_code program)
        (List.find_map
           (fun folder ->
             let path = Filename.concat folder "claude" in
             match folder <> "" && Sys.file_exists path with true -> Some path | false -> None)
           (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))))

let readable html =
  let decoded text =
    let n = String.length text in
    let out = Buffer.create n in
    let rec walk i =
      match i < n with
      | false -> ()
      | true -> (
          match (text.[i], String.index_from_opt text i ';') with
          | '&', Some stop when stop - i <= 10 -> (
              let entity = String.sub text (i + 1) (stop - i - 1) in
              let code =
                match entity with
                | "amp" -> Some 38
                | "lt" -> Some 60
                | "gt" -> Some 62
                | "quot" -> Some 34
                | "apos" -> Some 39
                | "nbsp" -> Some 32
                | "mdash" -> Some 0x2014
                | "ndash" -> Some 0x2013
                | "hellip" -> Some 0x2026
                | "rsquo" -> Some 0x2019
                | "lsquo" -> Some 0x2018
                | "rdquo" -> Some 0x201D
                | "ldquo" -> Some 0x201C
                | _ when String.length entity > 2 && entity.[0] = '#' && (entity.[1] = 'x' || entity.[1] = 'X') ->
                    int_of_string_opt ("0x" ^ String.sub entity 2 (String.length entity - 2))
                | _ when String.length entity > 1 && entity.[0] = '#' -> int_of_string_opt (String.sub entity 1 (String.length entity - 1))
                | _ -> None
              in
              match Option.bind code (fun code -> match Uchar.is_valid code with true -> Some (Uchar.of_int code) | false -> None) with
              | Some uchar ->
                  Buffer.add_utf_8_uchar out uchar;
                  walk (stop + 1)
              | None ->
                  Buffer.add_char out '&';
                  walk (i + 1))
          | c, _ ->
              Buffer.add_char out c;
              walk (i + 1))
    in
    walk 0;
    Buffer.contents out in

  let folded text =
    String.concat "\n"
      (List.filter_map
         (fun line ->
           match String.concat " " (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\t' | '\r' | '\012' -> ' ' | c -> c) line))) with
           | "" -> None
           | line -> Some line)
         (String.split_on_char '\n' text)) in
  let lower = String.lowercase_ascii html and n = String.length html in
  let rec found at needle =
    match at + String.length needle <= n with
    | false -> None
    | true -> ( match String.sub lower at (String.length needle) = needle with true -> Some at | false -> found (at + 1) needle)
  in
  let after at = Option.fold ~none:n ~some:(fun stop -> stop + 1) (String.index_from_opt html (min at (n - 1)) '>') in
  let hidden = [ "script"; "style"; "noscript"; "svg"; "template"; "head"; "iframe"; "object" ] in
  let blocks = [ "p"; "div"; "br"; "li"; "tr"; "h1"; "h2"; "h3"; "h4"; "h5"; "h6"; "section"; "article"; "header"; "footer"; "ul"; "ol"; "table"; "blockquote"; "pre"; "hr"; "dt"; "dd" ] in
  let title =
    Option.fold ~none:""
      ~some:(fun start ->
        let opened = after start in
        Option.fold ~none:"" ~some:(fun close -> folded (decoded (String.sub html opened (close - opened)))) (found opened "</title"))
      (found 0 "<title")
  in
  let out = Buffer.create n in
  let rec walk i =
    match (i < n, i < n && html.[i] = '<') with
    | false, _ -> ()
    | true, false ->
        Buffer.add_char out html.[i];
        walk (i + 1)
    | true, true -> (
        match found i "<!--" = Some i with
        | true -> walk (Option.fold ~none:n ~some:(fun stop -> stop + 3) (found i "-->"))
        | false -> (
            let closing = i + 1 < n && html.[i + 1] = '/' in
            let start = match closing with true -> i + 2 | false -> i + 1 in
            let rec named j = match j < n && (match html.[j] with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false) with true -> named (j + 1) | false -> j in
            let tag = String.sub lower start (named start - start) in
            match (tag, closing, List.mem tag hidden) with
            | "", _, _ ->
                Buffer.add_char out '<';
                walk (i + 1)
            | _, false, true -> walk (Option.fold ~none:n ~some:after (found (after i) ("</" ^ tag)))
            | _, (true | false), _ ->
                Buffer.add_char out (match List.mem tag blocks with true -> '\n' | false -> ' ');
                walk (after i)))
  in
  walk 0;
  { title; text = folded (decoded (Buffer.contents out)) }

let stubbed file key value =
  match Option.map Yojson.Safe.from_file file with
  | exception (Sys_error _ | Yojson.Json_error _) -> None
  | None -> None
  | Some json ->
      List.find_opt
        (fun row -> match Yojson.Safe.Util.member key row with `String recorded -> String.lowercase_ascii (String.trim recorded) = String.lowercase_ascii value | _ -> false)
        (match Yojson.Safe.Util.member (match key with "query" -> "searches" | _ -> "pages") json with `List rows -> rows | _ -> [])

let search backend query =
  let hits json =
    let text key row = match Yojson.Safe.Util.member key row with `String text -> Some text | _ -> None | exception Yojson.Safe.Util.Type_error _ -> None in
    List.filter_map
      (fun row ->
        Option.bind (text "url" row) (fun url ->
            Option.map
              (fun _ -> { title = Option.value ~default:url (text "title" row); url; snippet = Option.value ~default:"" (List.find_map (fun key -> text key row) [ "snippet"; "content"; "description" ]) })
              (Capability.Url.of_string url)))
      (match json with `List rows -> rows | `Assoc _ -> (match Yojson.Safe.Util.member "results" json with `List rows -> rows | _ -> []) | _ -> []) in
  match backend with
  | Unavailable -> Lwt.return_error (`Web No_search)
  | Stubbed file ->
      Lwt.return
        (Option.to_result ~none:(`Web (Unrecorded query)) (Option.map (fun row -> hits (Yojson.Safe.Util.member "results" row)) (stubbed file "query" query)))
  | Endpoint endpoint ->
      let address = endpoint ^ (match String.contains endpoint '?' with true -> "&" | false -> "?") ^ Integration.Http.form [ ("q", query); ("format", "json") ] in
      let+ answered = Integration.Http.request ~headers:[ "Accept: application/json"; "User-Agent: TeaIDE" ] Api.Get address in
      Result.bind
        (Result.map_error (fun (`Http (Integration.Http.Unreachable report)) -> `Web (Unreached report)) answered)
        (fun (response : Integration.Http.response) ->
          match (response.status / 100, Yojson.Safe.from_string response.body) with
          | 2, json -> Ok (hits json)
          | _, _ -> Error (`Web (Answered response.status))
          | exception Yojson.Json_error report -> Error (`Web (Unreadable report)))
  | Claude_code program ->
      let argv =
        [|
          program; "-p"; "--safe-mode"; "--setting-sources"; ""; "--strict-mcp-config"; "--disable-slash-commands"; "--tools"; "WebSearch"; "--allowedTools";
          "WebSearch"; "--no-session-persistence"; "--output-format"; "text";
        |]
      in
      let prompt =
        "Search the web for: " ^ query
        ^ "\n\nAnswer with only a JSON array of at most 8 results, each {\"title\": ..., \"url\": ..., \"snippet\": ...}, in the order the search gave them, and nothing else."
      in
      let environment = Array.append [| "CLAUDE_CODE_DISABLE_CLAUDE_MDS=1"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY=1" |] (Unix.environment ()) in
      Lwt.catch
        (fun () ->
          Lwt_process.with_process_full ~timeout:120. ~cwd:(Filename.get_temp_dir_name ()) ~env:environment (program, argv) (fun process ->
              let* () = Lwt_io.write process#stdin prompt in
              let* () = Lwt_io.close process#stdin in
              let* out = Lwt_io.read process#stdout and* err = Lwt_io.read process#stderr in
              let+ status = process#status in
              match (status, String.index_opt out '[', String.rindex_opt out ']') with
              | Unix.WEXITED 0, Some first, Some last when last > first -> (
                  match Yojson.Safe.from_string (String.sub out first (last - first + 1)) with
                  | json -> Ok (hits json)
                  | exception Yojson.Json_error report -> Error (`Web (Unreadable report)))
              | Unix.WEXITED 0, _, _ -> Error (`Web (Unreadable out))
              | (Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _), _, _ -> Error (`Web (Unreached (String.trim (err ^ out))))))
        (fun failure -> Lwt.return_error (`Web (Unreached (Printexc.to_string failure))))

let fetch backend url =
  let address = Capability.Url.to_string url in
  match backend with
  | Stubbed file ->
      Lwt.return
        (Option.to_result ~none:(`Web (Unrecorded address))
           (Option.map
              (fun row -> readable (match Yojson.Safe.Util.member "html" row with `String html -> html | _ -> ""))
              (stubbed file "url" address)))
  | Endpoint _ | Claude_code _ | Unavailable ->
      let+ answered =
        Integration.Http.request
          ~headers:[ "Accept: text/html, application/xhtml+xml, text/plain;q=0.9, application/json;q=0.8"; "User-Agent: Mozilla/5.0 (compatible; TeaIDE)" ]
          Api.Get address
      in
      Result.bind
        (Result.map_error (fun (`Http (Integration.Http.Unreachable report)) -> `Web (Unreached report)) answered)
        (fun (response : Integration.Http.response) ->
          let media = String.lowercase_ascii (List.hd (String.split_on_char ';' (Option.value ~default:"text/html" (Integration.Http.header response "content-type")))) in
          let body = String.sub response.body 0 (min (String.length response.body) 4_000_000) in
          match (response.status / 100, media) with
          | 2, ("text/html" | "application/xhtml+xml") -> Ok (readable body)
          | 2, ("application/json" | "text/plain" | "text/markdown" | "text/csv" | "text/xml" | "application/xml") -> Ok { title = Capability.Url.shown url; text = body }
          | 2, other -> Error (`Web (Not_text other))
          | _, _ -> Error (`Web (Answered response.status)))

let json_of_error error =
  let failure code fields = `Assoc (("code", `String code) :: fields) in
  match error with
  | No_search ->
      failure "no_search_backend"
        [ ("fix", `String "TeaIDE searches with Claude Code when it is on the path, or with a SearXNG-compatible endpoint set in TEAIDE_WEB_SEARCH") ]
  | Unrecorded what -> failure "scratch_web" [ ("asked", `String what); ("fix", `String "a scratch run answers only the searches and pages its TEAIDE_WEB_STUB file names") ]
  | Unreached report -> failure "unreachable" [ ("report", `String report) ]
  | Answered status -> failure "http_status" [ ("status", `Int status) ]
  | Unreadable report -> failure "unreadable_results" [ ("report", `String report) ]
  | Not_text media -> failure "not_text" [ ("media", `String media) ]

let host hub backend =
  let schema properties =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc (List.map (fun (key, about) -> (key, `Assoc [ ("type", `String "string"); ("description", `String about) ])) properties));
        ("required", `List (List.map (fun (key, _) -> `String key) properties));
      ]
  in
  let served name about properties serve : Integration.Hub.served = { tool = { name; about; access = Reads; schema = schema properties; answer = None }; serve } in
  let answered = Lwt.map (Result.map_error (fun (`Web error) -> json_of_error error)) in
  let misread = function
    | Capability.Missing key -> `Assoc [ ("code", `String "missing_argument"); ("argument", `String key) ]
    | Not_a_url url -> `Assoc [ ("code", `String "not_a_url"); ("url", `String url); ("fix", `String "an http or https address") ]
    | Unknown_capability named -> `Assoc [ ("code", `String "unknown_capability"); ("capability", `String named) ]
    | Not_a_capability_call -> `Assoc [ ("code", `String "unknown_tool") ]
  in
  let used tool arguments =
    match Capability.read ~integration:"web" ~tool arguments with
    | Ok (Use (Search query)) ->
        answered
          (Lwt.map
             (Result.map (fun found ->
                  `Assoc
                    [
                      ("query", `String query);
                      ("results", `List (List.map (fun (hit : hit) -> `Assoc [ ("title", `String hit.title); ("url", `String hit.url); ("snippet", `String hit.snippet) ]) found));
                    ]))
             (search backend query))
    | Ok (Use (Fetch url)) ->
        answered
          (Lwt.map
             (Result.map (fun (page : readable) ->
                  let words = List.length (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\n' -> ' ' | c -> c) page.text))) in
                  `Assoc
                    [
                      ("url", `String (Capability.Url.to_string url));
                      ("title", `String page.title);
                      ("words", `Int words);
                      ("text", `String (String.sub page.text 0 (min (String.length page.text) 24_000)));
                    ]))
             (fetch backend url))
    | Ok (Request _ | Use (Browse _)) -> Lwt.return_error (misread Not_a_capability_call)
    | Error error -> Lwt.return_error (misread error)
  in
  let never () = fst (Lwt.wait ()) in
  Result.bind
    (Integration.Hub.host hub ~name:"web" ~title:"The web" ~category:"TeaIDE" ~changed:never
       [
         served "search"
           "Searches the web; answers each result's title, address and snippet. Needs the web capability: until the person allows it, \
            this answers that you must call Capabilities.request first."
           [ ("query", "What to search for, in the words a search engine wants.") ]
           (used "search");
         served "fetch"
           "Reads one http or https page as text: its title, its number of words and its text without markup (the first 24 000 \
            characters). Needs the web capability, as Web.search does."
           [ ("url", "The page's address.") ]
           (used "fetch");
       ])
    (fun () ->
      Integration.Hub.host hub ~name:"capabilities" ~title:"Capabilities on request" ~category:"TeaIDE" ~changed:never
        [
          served "request"
            "Asks the person, in this chat, for a capability this turn does not have, and waits for their answer. The catalogue: web, to \
             search the web (Web.search) and read pages (Web.fetch); browser, to drive the project's shared browser on one origin \
             (BrowserTools.open, read, click, type, screenshot, console, network), with why = the origin, such as 127.0.0.1:3000. Ask only when you need it to answer well; once allowed, its tools \
             work in this same turn. If the person says not now, answer from what you know and say you did not check."
            [ ("capability", "The capability: web or browser."); ("why", "For web, what you want to look up, as the search words, in the person's language; the person reads it in \"search the web for …\". For browser, the page's origin, such as 127.0.0.1:3000.") ]
            (fun _ -> Lwt.return_error (`Assoc [ ("code", `String "asked_in_a_turn"); ("fix", `String "only an agent's or a question's call asks the person") ]));
        ])
