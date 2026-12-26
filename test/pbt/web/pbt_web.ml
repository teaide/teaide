open QCheck2

let words = Gen.(string_size ~gen:(oneof_list [ 'a'; 'b'; 'z'; ' '; '9'; 'y' ]) (int_range 0 12))

let request =
  Test.make ~name:"a capability request reads its capability and why, and nothing else is one" ~count:(Pbt.count 500)
    Gen.(
      quad
        (oneof_list [ "capabilities"; "web"; "node"; "files" ])
        (oneof_list [ "request"; "search"; "fetch"; "find_project" ])
        (oneof [ map (fun name -> `Named name) (oneof_list [ "web"; "WEB"; "Web"; "camera"; "" ]); pure `Absent ])
        (oneof [ map (fun why -> `Why why) words; pure `Absent ]))
    ~print:(fun (integration, tool, _, _) -> integration ^ "." ^ tool)
    (fun (integration, tool, named, why) ->
      let arguments =
        `Assoc
          (List.filter_map Fun.id
             [
               (match named with `Named name -> Some ("capability", `String name) | `Absent -> None);
               (match why with `Why why -> Some ("why", `String why) | `Absent -> None);
             ])
      in
      match (integration, tool, Capability.read ~integration ~tool arguments) with
      | "capabilities", "request", Ok (Request { capability = Web; why = read }) ->
          named = `Named "web" && (match why with `Why why -> String.trim why = read && read <> "" | `Absent -> false)
      | "capabilities", "request", Error (Malformed _) -> named <> `Named "web" || (match why with `Why why -> String.trim why = "" | `Absent -> true)
      | "capabilities", "request", (Ok (Use _) | Error _) -> false
      | "web", ("search" | "fetch"), Error (Malformed _) -> true
      | "web", ("search" | "fetch"), (Ok _ | Error _) -> false
      | _, _, Error Not_a_capability_call -> true
      | _, _, (Ok _ | Error _) -> false)

let written =
  Test.make ~name:"a request written from its type reads back as the same capability, words and origin" ~count:(Pbt.count 300)
    Gen.(pair (oneof_list Capability.Arguments.[ Web; Browser ]) (map (fun port -> Printf.sprintf "localhost:%d" port) (int_range 1 65535)))
    ~print:snd
    (fun (capability, why) ->
      let request = { Capability.Arguments.capability; why = Option.get (Derived.Words.of_string why) } in
      match (capability, Capability.read ~integration:"capabilities" ~tool:"request" (Capability.Arguments.request_to_json request :> Yojson.Safe.t)) with
      | Web, Ok (Request { capability = Web; why = read }) -> read = why
      | Browser, Ok (Request { capability = Browser origin; why = read }) -> read = why && Capability.Origin.to_string origin = why
      | (Web | Browser), (Ok _ | Error _) -> false)

let url =
  Test.make ~name:"a page address is http or https with a host, shown without its scheme" ~count:(Pbt.count 500)
    Gen.(
      triple
        (oneof_list [ "https://"; "http://"; "HTTPS://"; "ftp://"; "file:///"; ""; "https://" ])
        (oneof_list [ "example.com"; ""; "a.b.example.org"; "localhost:8080" ])
        (oneof_list [ ""; "/"; "/eggs"; "/a b"; "?q=1"; "/x/y#z" ]))
    ~print:(fun (scheme, host, rest) -> scheme ^ host ^ rest)
    (fun (scheme, host, rest) ->
      let text = scheme ^ host ^ rest in
      let fit = List.mem (String.lowercase_ascii scheme) [ "https://"; "http://" ] && host <> "" && not (String.contains rest ' ') in
      match Capability.Url.of_string text with
      | Some url ->
          fit && Capability.Url.to_string url = text
          && Capability.Url.shown url = (match rest with "/" -> host | rest -> host ^ rest)
      | None -> not fit)

type step = Answer of Capability.reply | Try of Capability.tool

let step =
  Gen.(
    oneof
      [
        map (fun reply -> Answer reply) (oneof_list Capability.[ Once; Always_here; Refused ]);
        map (fun query -> Try (Capability.Search query)) words;
        pure (Try (Fetch (Option.get (Capability.Url.of_string "https://example.com/eggs"))));
      ])

let gate =
  Test.make ~name:"a tool is refused until the turn is granted its capability, runs after, and Not now keeps it off"
    ~count:(Pbt.count 1000)
    Gen.(pair (oneof_list [ []; [ Capability.Web ] ]) (list_size (int_range 0 12) step))
    ~print:(fun (remembered, steps) ->
      Printf.sprintf "remembered %d, %s" (List.length remembered)
        (String.concat " "
           (List.map
              (function Answer Once -> "once" | Answer Always_here -> "always" | Answer Refused -> "no" | Try (Search _) -> "search" | Try (Fetch _) -> "fetch" | Try (Browse _) -> "browse")
              steps)))
    (fun (remembered, steps) ->
      let rec walk standing last = function
        | [] -> true
        | Answer reply :: rest -> walk (Capability.answered standing Web reply) (Some reply) rest
        | Try tool :: rest ->
            let expected =
              match (remembered, last) with
              | [ _ ], _ | [], Some (Once | Always_here) -> `Runs
              | [], Some Refused -> `Put_off
              | [], None -> `Ask
              | _ :: _ :: _, _ -> `Runs
            in
            let held =
              match (Capability.reach standing tool, Capability.requested standing Web) with
              | Ok allowed, Granted_already -> `Runs = expected && Capability.allowed allowed = tool
              | Error (Put_off Web), Refused_already -> `Put_off = expected
              | Error (Not_requested Web), Ask -> `Ask = expected
              | (Ok _ | Error _), _ -> false
            in
            held && walk standing last rest
      in
      walk (Capability.standing ~remembered) None steps)

let remembered =
  let notes = Capability.Server { server = "notes"; tool = "send" } in
  let fresh =
    let count = ref 0 in
    fun () ->
      incr count;
      let dir = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-pbt-web-%d-%d" (Unix.getpid ()) !count) in
      Unix.mkdir dir 0o700;
      dir
  in
  Test.make ~name:"Always is remembered for its place only, and survives other places' answers" ~count:(Pbt.count 200)
    Gen.(list_size (int_range 0 8) (oneof_list [ "/w/sqlgg/.git"; "/home/t/launcher"; "/w/puppetx/.git" ]))
    ~print:(String.concat ", ")
    (fun kept ->
      let config = fresh () in
      Unix.putenv "TEAIDE_CONFIG" config;
      Fun.protect
        ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote config)))
        (fun () ->
          List.for_all (fun place -> Capability.Remembered.keep ~place Web = Ok () && Capability.Remembered.keep ~place notes = Ok ()) kept
          && List.for_all
               (fun place -> Capability.Remembered.read ~place = match List.mem place kept with true -> [ Capability.Web; notes ] | false -> [])
               [ "/w/sqlgg/.git"; "/home/t/launcher"; "/w/puppetx/.git"; "/elsewhere" ]
          && (kept = [] || (Unix.stat (Filename.concat config "capabilities.json")).st_perm = 0o600)))

let readable =
  Test.make ~name:"a page reads as its visible text: no script, style or tag, entities decoded" ~count:(Pbt.count 500)
    Gen.(
      triple
        (list_size (int_range 1 6) (oneof_list [ "eggs"; "boil"; "six"; "minutes"; "yolk" ]))
        (oneof_list [ "script"; "style"; "SCRIPT"; "noscript"; "svg" ])
        (oneof_list [ "p"; "div"; "span"; "li"; "h2" ]))
    ~print:(fun (seen, hidden, tag) -> String.concat " " seen ^ " / " ^ hidden ^ " / " ^ tag)
    (fun (seen, hidden, tag) ->
      let html =
        Printf.sprintf "<html><head><title>Eggs &amp; time</title></head><body><%s>secretmarker</%s><!-- note --><%s class=\"x\">%s &lt;ok&gt;</%s></body></html>"
          hidden hidden tag (String.concat " " seen) tag
      in
      let page = Web.readable html in
      let has part = List.exists (fun at -> String.sub page.text at (String.length part) = part) (List.init (max 0 (String.length page.text - String.length part + 1)) Fun.id) in
      page.title = "Eggs & time" && (not (has "secretmarker")) && (not (has "note")) && has (String.concat " " seen) && has "<ok>" && not (has "class"))

let host_name =
  Gen.(map (String.concat ".") (list_size (int_range 1 3) (oneof_list [ "registry"; "npmjs"; "org"; "cdn"; "x"; "localhost"; "a-b"; "9" ])))

let host text = Option.get (Capability.Network.Host.of_string text)

let network =
  Test.make ~name:"a network grant per host never matches another host, in our report or in teagent's own matcher" ~count:(Pbt.count 1000)
    ~print:(fun (one, other, how) -> Printf.sprintf "%s / %s / %d" one other how)
    Gen.(triple host_name host_name (int_range 0 3))
    (fun (one, other, how) ->
      let other = match how with 0 -> other | 1 -> "x." ^ one | 2 -> one ^ ".x" | _ -> "x" ^ one in
      let granted = Capability.Network.allowing [ host one ] in
      let net = Capability.Network.net granted in
      let report = Printf.sprintf "npm error\nteagent: blocked connections to %s:443, %s:80, which the profile's net does not list\n" other one in
      let wanted = List.map Capability.Network.Host.to_string (Capability.Network.blocked granted report) in
      let aimed name = Result.is_ok (Tools.aimed ~hosts:net ("https://" ^ name ^ "/pkg.tgz")) in
      List.for_all (fun entry -> not (String.contains entry '*')) net
      && aimed one
      && (other = one || ((not (aimed other)) && wanted = [ other ]))
      && (other <> one || wanted = [])
      && Option.is_none (Capability.Network.Host.of_string ("*." ^ one))
      && Option.is_none (Capability.Network.Host.of_string (one ^ ":443"))
      && Capability.Network.Host.of_string (String.uppercase_ascii one ^ ".") = Some (host one))

let served =
  let noise = Gen.(list_size (int_range 0 4) (oneof_list [ "[SUCCESS]"; "Docusaurus"; "website"; "is"; "running"; "at:"; "➜"; "ready"; "in"; "312ms"; "db"; "VITE" ])) in
  let local = [ ("localhost", "localhost"); ("127.0.0.1", "127.0.0.1"); ("0.0.0.0", "localhost"); ("[::]", "localhost"); ("[::1]", "localhost") ] in
  Test.make ~name:"a dev server's line yields its local address, and only a local one" ~count:(Pbt.count 1000)
    ~print:(fun (before, after, (scheme, (host, _)), port, path, wrap, how) ->
      Printf.sprintf "%s | %s | %s://%s:%d%s | %d | %d" (String.concat " " before) (String.concat " " after) scheme host port path wrap how)
    Gen.(
      tup7 noise noise
        (pair (oneof_list [ "http"; "https" ]) (oneof_list local))
        (int_range 1 65535)
        (oneof_list [ ""; "/"; "/sqlgg/"; "/docs/intro"; "/a?b=1"; "#top" ])
        (int_range 0 2) (int_range 0 3))
    (fun (before, after, (scheme, (host, shown)), port, path, wrap, how) ->
      let wrapped token = match wrap with 0 -> token | 1 -> "(" ^ token ^ ")." | _ -> "\"" ^ token ^ "\"," in
      let line words = String.concat " " (before @ words @ after) in
      let expected scheme = Some (Printf.sprintf "%s://%s:%d%s" scheme shown port (match path with "" -> "/" | path when path.[0] = '/' -> path | path -> path)) in
      match how with
      | 0 -> Served.address (line [ wrapped (Printf.sprintf "%s://%s:%d%s" scheme host port path) ]) = expected scheme
      | 1 -> Served.address (line [ "Local:"; Printf.sprintf "%s:%d%s" host port path ]) = expected "http"
      | 2 -> Served.address (line [ Printf.sprintf "%s:%d%s" host port path ]) = None
      | _ -> Served.address (line [ Printf.sprintf "%s://example.com:%d%s" scheme port path; Printf.sprintf "%s://%s:%s" scheme host "x" ]) = None)

let () = Pbt.run [ request; written; url; gate; remembered; readable; network; served ]
