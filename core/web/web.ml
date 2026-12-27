open Lwt.Syntax
open Jsonkit.Primitives

type hit = { title : string; url : string; snippet : string } [@@deriving to_json]
type readable = { title : string; text : string }
type backend = Stubbed of string option | Endpoint of string | Claude_code of string | Unavailable
type error = No_search | Unrecorded of string | Unreached of string | Answered of int | Unreadable of string | Not_text of string

(** Why a call of the web's tools was refused, as a program reads it. *)
module Code = struct
  type t =
    | No_search_backend [@name "no_search_backend"]
    | Scratch_web [@name "scratch_web"]
    | Unreachable [@name "unreachable"]
    | Http_status [@name "http_status"]
    | Unreadable_results [@name "unreadable_results"]
    | Not_text [@name "not_text"]
    | Unknown_tool [@name "unknown_tool"]
    | Malformed_arguments [@name "malformed_arguments"]
    | Not_a_url [@name "not_a_url"]
    | Asked_in_a_turn [@name "asked_in_a_turn"]
  [@@deriving to_json] [@@compact_variants]
end

(** A named character reference of HTML that pages use, by the character it stands for. *)
module Entity = struct
  type t =
    | Amp [@name "amp"]
    | Lt [@name "lt"]
    | Gt [@name "gt"]
    | Quot [@name "quot"]
    | Apos [@name "apos"]
    | Nbsp [@name "nbsp"]
    | Mdash [@name "mdash"]
    | Ndash [@name "ndash"]
    | Hellip [@name "hellip"]
    | Rsquo [@name "rsquo"]
    | Lsquo [@name "lsquo"]
    | Rdquo [@name "rdquo"]
    | Ldquo [@name "ldquo"]
  [@@deriving of_json] [@@compact_variants]
end

(** A page's media type that TeaIDE reads: markup it takes the text of, or text it takes as it came. *)
module Media = struct
  type t =
    | Html [@name "text/html"]
    | Xhtml [@name "application/xhtml+xml"]
    | Json [@name "application/json"]
    | Plain [@name "text/plain"]
    | Markdown [@name "text/markdown"]
    | Csv [@name "text/csv"]
    | Text_xml [@name "text/xml"]
    | Xml [@name "application/xml"]
  [@@deriving of_json] [@@compact_variants]
end

(** A refusal as a program reads it: its code, and what that code carries. *)
type refusal = {
  code : Code.t;
  asked : string option; [@option] [@drop_default]
  url : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
  status : int option; [@option] [@drop_default]
  media : string option; [@option] [@drop_default]
  fix : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type found = { query : string; results : hit list } [@@deriving to_json]
type read = { url : string; title : string; words : int; text : string } [@@deriving to_json]

let backend () =
  let set name = Option.bind (Sys.getenv_opt name) (fun value -> Option.map (fun _ -> value) (Derived.Words.of_string value)) in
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
                match Derived.Word.read Entity.of_json entity with
                | Some Amp -> Some 38
                | Some Lt -> Some 60
                | Some Gt -> Some 62
                | Some Quot -> Some 34
                | Some Apos -> Some 39
                | Some Nbsp -> Some 32
                | Some Mdash -> Some 0x2014
                | Some Ndash -> Some 0x2013
                | Some Hellip -> Some 0x2026
                | Some Rsquo -> Some 0x2019
                | Some Lsquo -> Some 0x2018
                | Some Rdquo -> Some 0x201D
                | Some Ldquo -> Some 0x201C
                | None when String.length entity > 2 && entity.[0] = '#' && (entity.[1] = 'x' || entity.[1] = 'X') ->
                    int_of_string_opt ("0x" ^ String.sub entity 2 (String.length entity - 2))
                | None when String.length entity > 1 && entity.[0] = '#' -> int_of_string_opt (String.sub entity 1 (String.length entity - 1))
                | None -> None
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
           let line = String.concat " " (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\t' | '\r' | '\012' -> ' ' | c -> c) line))) in
           Option.map (fun _ -> line) (Derived.Words.of_string line))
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

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type hit = {
    title : string option; [@option]
    url : string option; [@option]
    snippet : string option; [@option]
    content : string option; [@option]
    description : string option; [@option]
  }
  [@@deriving of_json]

  type hits = { results : hit list option [@option] } [@@deriving of_json]
  type saved_search = { query : string option; [@option] results : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type page = { url : string option; [@option] html : string option [@option] } [@@deriving of_json]
  type recording = { searches : saved_search list option; [@option] pages : page list option [@option] } [@@deriving of_json]
end

let stubbed file value project pick =
  match Option.map Yojson.Safe.from_file file with
  | exception (Sys_error _ | Yojson.Json_error _) -> None
  | None -> None
  | Some json -> (
      match Derived.read Wire.recording_of_json json with
      | Error _ -> None
      | Ok recorded ->
          List.find_opt
            (fun row ->
              Option.fold ~none:false
                ~some:(fun known -> String.lowercase_ascii (String.trim known) = String.lowercase_ascii value)
                (pick row))
            (Option.value ~default:[] (project recorded)))

let search backend query =
  let to_hits rows =
    List.filter_map
      (fun (row : Wire.hit) ->
        Option.bind row.url (fun url ->
            Option.map
              (fun _ ->
                { title = Option.value ~default:url row.title; url;
                  snippet = Option.value ~default:"" (List.find_map Fun.id [ row.snippet; row.content; row.description ]) })
              (Capability.Url.of_string url)))
      rows
  in
  let hits json =
    let rows =
      match json with
      | `List _ -> Result.value ~default:[] (Derived.read (Derived.Lenient.list_of_json Wire.hit_of_json) json)
      | _ -> (
          match Derived.read Wire.hits_of_json json with Ok { results = Some rows } -> rows | Ok _ | Error _ -> [])
    in
    to_hits rows
  in
  match backend with
  | Unavailable -> Lwt.return_error (`Web No_search)
  | Stubbed file ->
      Lwt.return
        (Option.to_result ~none:(`Web (Unrecorded query))
           (Option.map
              (fun (row : Wire.saved_search) -> Option.fold ~none:[] ~some:(fun rows -> hits (Derived.Foreign.given rows)) row.results)
              (stubbed file query (fun recorded -> recorded.Wire.searches) (fun (row : Wire.saved_search) -> row.query))))
  | Endpoint endpoint ->
      let address = endpoint ^ (match String.contains endpoint '?' with true -> "&" | false -> "?") ^ Integration.Http.form [ ("q", query); ("format", "json") ] in
      let+ answered = Integration.Http.request ~headers:[ "Accept: application/json"; "User-Agent: TeaIDE" ] Api.Get address in
      Result.bind
        (Result.map_error (fun (`Http (Integration.Http.Unreachable report)) -> `Web (Unreached report)) answered)
        (fun (response : Integration.Http.response) ->
          match (Status.kind response.status, Yojson.Safe.from_string response.body) with
          | Successful, json -> Ok (hits json)
          | (Informational | Redirection | Client_error | Server_error | Nonstandard), _ -> Error (`Web (Answered (Status.code response.status)))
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
          Children.within ~limit:(Duration.of_seconds 120.) ~cwd:(Filename.get_temp_dir_name ()) ~env:environment (program, argv) (fun process ->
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
              (fun (row : Wire.page) -> readable (Option.value ~default:"" row.html))
              (stubbed file address (fun recorded -> recorded.Wire.pages) (fun (row : Wire.page) -> row.url))))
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
          match (Status.kind response.status, Derived.Word.read Media.of_json media) with
          | Successful, Some (Html | Xhtml) -> Ok (readable body)
          | Successful, Some (Json | Plain | Markdown | Csv | Text_xml | Xml) -> Ok { title = Capability.Url.shown url; text = body }
          | Successful, None -> Error (`Web (Not_text media))
          | (Informational | Redirection | Client_error | Server_error | Nonstandard), _ -> Error (`Web (Answered (Status.code response.status))))

let refused (code : Code.t) = { code; asked = None; url = None; report = None; status = None; media = None; fix = None }

let json_of_error error =
  (refusal_to_json
     (match error with
     | No_search ->
         {
           (refused No_search_backend) with
           fix = Some "TeaIDE searches with Claude Code when it is on the path, or with a SearXNG-compatible endpoint set in TEAIDE_WEB_SEARCH";
         }
     | Unrecorded what ->
         { (refused Scratch_web) with asked = Some what; fix = Some "a scratch run answers only the searches and pages its TEAIDE_WEB_STUB file names" }
     | Unreached report -> { (refused Unreachable) with report = Some report }
     | Answered status -> { (refused Http_status) with status = Some status }
     | Unreadable report -> { (refused Unreadable_results) with report = Some report }
     | Not_text media -> { (refused Not_text) with media = Some media })
    :> Yojson.Safe.t)

let host hub backend =
  let refusing refusal = Lwt.return_error (refusal_to_json refusal :> Yojson.Safe.t) in
  let answered (to_json : _ -> Yojson.Basic.t) = Lwt.map (Result.fold ~ok:(fun found -> Ok (to_json found :> Yojson.Safe.t)) ~error:(fun (`Web error) -> Error (json_of_error error))) in
  let used tool _ ~given =
    match Capability.read ~integration:"web" ~tool given with
    | Ok (Use (Search query)) -> answered (fun results -> found_to_json { query; results }) (search backend query)
    | Ok (Use (Fetch url)) ->
        answered
          (fun (page : readable) ->
            read_to_json
              {
                url = Capability.Url.to_string url;
                title = page.title;
                words = List.length (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\n' -> ' ' | c -> c) page.text)));
                text = String.sub page.text 0 (min (String.length page.text) 24_000);
              })
          (fetch backend url)
    | Ok (Request _ | Use (Browse _)) | Error (Not_a_capability_call | No_origin) -> refusing (refused Unknown_tool)
    | Error (Malformed report) -> refusing { (refused Malformed_arguments) with report = Some report }
    | Error (Not_a_url url) -> refusing { (refused Not_a_url) with url = Some url; fix = Some "an http or https address" }
  in
  let never () = fst (Lwt.wait ()) in
  Result.bind
    (Integration.Hub.host hub ~name:"web" ~title:"The web" ~category:"TeaIDE" ~changed:never
       [
         Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"search"
           ~about:
             "Searches the web; answers each result's title, address and snippet. Needs the web capability: until the person allows it, \
              this answers that you must call Capabilities.request first."
           Reads Capability.Arguments.search (used "search");
         Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"fetch"
           ~about:
             "Reads one http or https page as text: its title, its number of words and its text without markup (the first 24 000 \
              characters). Needs the web capability, as Web.search does."
           Reads Capability.Arguments.page (used "fetch");
       ])
    (fun () ->
      Integration.Hub.host hub ~name:"capabilities" ~title:"Capabilities on request" ~category:"TeaIDE" ~changed:never
        [
          Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"request"
            ~about:
              "Asks the person, in this chat, for a capability this turn does not have, and waits for their answer. The catalogue: web, to \
               search the web (Web.search) and read pages (Web.fetch); browser, to drive the project's shared browser on one origin \
               (BrowserTools.open, read, click, type, screenshot, console, network), with why = the origin, such as 127.0.0.1:3000. Ask only when you need it to answer well; once allowed, its tools \
               work in this same turn. If the person says not now, answer from what you know and say you did not check."
            Reads Capability.Arguments.request
            (fun _ ~given:_ -> refusing { (refused Asked_in_a_turn) with fix = Some "only an agent's or a question's call asks the person" });
        ])
