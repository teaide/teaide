let host hub page =
  let schema properties required =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc (List.map (fun (key, kind, about) -> (key, `Assoc [ ("type", `String kind); ("description", `String about) ])) properties));
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let served name about access properties required serve : Integration.Hub.served =
    { tool = { name; about; access; schema = schema properties required; answer = None }; serve }
  in
  let field key json = match json with `Assoc fields -> List.assoc_opt key fields | _ -> None in
  let said key json = match field key json with Some (`String text) -> Some text | _ -> None in
  let agent json = Option.value ~default:"Agent" (said "agent" json) in
  let refused report = Lwt.return_error (`Assoc [ ("code", `String "browser"); ("report", `String report) ]) in
  let answered extra (done_ : Page.done_) = `Assoc ([ ("step", `String done_.step); ("url", `String done_.url); ("output", `String done_.output) ] @ extra) in
  let finished answer = Lwt.bind answer (function Ok done_ -> Lwt.return_ok (answered [] done_) | Error report -> refused report) in
  let aim json =
    Option.fold
      ~none:(Option.map (fun selector -> Page.Selector selector) (said "selector" json))
      ~some:(fun reference ->
        Option.map (fun id -> Page.Ref id) (int_of_string_opt (if String.starts_with ~prefix:"e" reference then String.sub reference 1 (String.length reference - 1) else reference)))
      (said "ref" json)
  in
  let aimed json act = Option.fold ~none:(refused "name the element by ref (from read) or by selector") ~some:act (aim json) in
  let target = [ ("ref", "string", "The element's ref from read, such as e12."); ("selector", "string", "A CSS selector, when there is no ref.") ] in
  Integration.Hub.host hub ~name:"browser" ~title:"The shared browser" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      served "open"
        "Opens an address in the project's shared browser, where the people of this chat watch and can take over. Needs the browser \
         capability of the address's origin: call Capabilities.request { capability = \"browser\", why = \"127.0.0.1:3000\" } first; \
         another origin asks again. While a person drives the browser this waits until they hand it back."
        Changes [ ("url", "string", "The address, such as http://127.0.0.1:3000/admin.") ] [ "url" ]
        (fun json -> Option.fold ~none:(refused "the call needs its url") ~some:(fun url -> finished (Page.agent_open page ~agent:(agent json) url)) (said "url" json));
      served "read"
        "Reads the page as its accessibility tree, one element a line with its role, its name and a ref to click or type into: \
         - button \"Publish\" [ref=e12]."
        Reads [] []
        (fun json -> finished (Page.agent_read page ~agent:(agent json)));
      served "click" "Clicks an element of the page, by its ref from read or by a CSS selector." Changes target []
        (fun json -> aimed json (fun aim -> finished (Page.agent_click page ~agent:(agent json) aim)));
      served "type" "Types text into an element of the page (a field), by ref or selector; submit presses Enter after it." Changes
        (target @ [ ("text", "string", "What to type."); ("submit", "boolean", "Press Enter after typing.") ])
        [ "text" ]
        (fun json ->
          aimed json (fun aim ->
              finished
                (Page.agent_type page ~agent:(agent json) aim ~text:(Option.value ~default:"" (said "text" json))
                   ~submit:(match field "submit" json with Some (`Bool true) -> `Submit | _ -> `Stay))));
      served "screenshot" "Looks at the page: a JPEG of what the people see." Reads [] []
        (fun json ->
          Lwt.bind (Page.agent_screenshot page ~agent:(agent json)) (function
            | Ok (done_, jpeg) -> Lwt.return_ok (answered [ ("images", `List [ `Assoc [ ("mimeType", `String "image/jpeg"); ("data", `String jpeg) ] ]) ] done_)
            | Error report -> refused report));
      served "console" "Reads the page's console: its errors, warnings and logs, newest last." Reads [] [] (fun _ -> finished (Page.agent_console page));
      served "network" "Reads the page's network requests: method, path, status and time, newest last." Reads [] [] (fun _ -> finished (Page.agent_network page));
      served "pins" "The pins people put on the page and not yet resolved: what each points at, with its selector and words." Reads [] []
        (fun _ -> Lwt.return_ok (`Assoc [ ("pins", `List (List.map Protocol.page_pin_to_json (Page.pins page))) ]));
      served "resolve" "Resolves a pin once its change is made, so it leaves the page." Changes [ ("pin", "integer", "The pin's number.") ] [ "pin" ]
        (fun json ->
          match field "pin" json with
          | Some (`Int pin) ->
              Result.fold
                ~ok:(fun () -> Lwt.return_ok (answered [] { step = Printf.sprintf "Resolved pin %d" pin; url = ""; output = "" }))
                ~error:(fun problem -> refused (Yojson.Safe.to_string (Protocol.problem_to_json problem)))
                (Page.resolve page ~by:(Resolved_by_agent { agent = agent json }) pin)
          | _ -> refused "the call needs the pin's number");
    ]
