open Jsonkit.Primitives

(** Who calls, as the core adds it to what the model sent. *)
type by = { agent : string [@default "Agent"] } [@@deriving json]

type opened = { url : string [@description "The address, such as http://127.0.0.1:3000/admin."] } [@@deriving json, jsonschema]

type clicked = {
  ref : string option; [@option] [@description "The element's ref from read, such as e12."]
  selector : string option; [@option] [@description "A CSS selector, when there is no ref."]
}
[@@deriving json, jsonschema]

type typed = {
  ref : string option; [@option] [@description "The element's ref from read, such as e12."]
  selector : string option; [@option] [@description "A CSS selector, when there is no ref."]
  text : string; [@description "What to type."]
  submit : bool; [@default false] [@description "Press Enter after typing."]
}
[@@deriving json, jsonschema]

type resolved = { pin : int [@description "The pin's number."] } [@@deriving json, jsonschema]
type image = { mime_type : string; [@key "mimeType"] data : string } [@@deriving json]
type answer = { step : string; url : string; output : string; images : image list option [@option] [@drop_default] } [@@deriving json]
type pinned = { pins : Protocol.page_pin list } [@@deriving json]

let host hub page =
  let agent given = Result.fold ~ok:(fun by -> by.agent) ~error:(fun (`Derived _) -> "Agent") (Derived.read by_of_json given) in
  let refused report = Integration.Refusal.answer "browser" report in
  let answered images ({ step; url; output } : Page.done_) = Lwt.return_ok (answer_to_json { step; url; output; images } :> Yojson.Safe.t) in
  let finished answer = Lwt.bind answer (Result.fold ~ok:(answered None) ~error:refused) in
  let aimed ref selector act =
    let numbered reference =
      Option.map
        (fun id -> Page.Ref id)
        (int_of_string_opt (match String.starts_with ~prefix:"e" reference with true -> String.sub reference 1 (String.length reference - 1) | false -> reference))
    in
    Option.fold
      ~none:(refused "name the element by ref (from read) or by selector")
      ~some:act
      (Option.fold ~none:(Option.map (fun selector -> Page.Selector selector) selector) ~some:numbered ref)
  in
  let reading name about answer = Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name ~about Reads Derived.nothing (fun () ~given -> answer (agent given)) in
  Integration.Hub.host hub ~name:"browser" ~title:"The shared browser" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      Integration.Hub.typed ~touches:(fun ({ url } : opened) -> Integration.Touch.Page url) ~name:"open"
        ~about:
          "Opens an address in the project's shared browser, where the people of this chat watch and can take over. Needs the browser \
           capability of the address's origin: call Capabilities.request with the capability browser and why = \"127.0.0.1:3000\" first; \
           another origin asks again. While a person drives the browser this waits until they hand it back."
        Changes
        { schema = opened_jsonschema; of_json = opened_of_json }
        (fun { url } ~given -> finished (Page.agent_open page ~agent:(agent given) url));
      reading "read"
        "Reads the page as its accessibility tree, one element a line with its role, its name and a ref to click or type into: \
         - button \"Publish\" [ref=e12]."
        (fun agent -> finished (Page.agent_read page ~agent));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"click" ~about:"Clicks an element of the page, by its ref from read or by a CSS selector." Changes
        { schema = clicked_jsonschema; of_json = clicked_of_json }
        (fun { ref; selector } ~given -> aimed ref selector (fun aim -> finished (Page.agent_click page ~agent:(agent given) aim)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"type" ~about:"Types text into an element of the page (a field), by ref or selector; submit presses Enter after it." Changes
        { schema = typed_jsonschema; of_json = typed_of_json }
        (fun { ref; selector; text; submit } ~given ->
          aimed ref selector (fun aim -> finished (Page.agent_type page ~agent:(agent given) aim ~text ~submit:(match submit with true -> `Submit | false -> `Stay))));
      reading "screenshot" "Looks at the page: a JPEG of what the people see." (fun agent ->
          Lwt.bind (Page.agent_screenshot page ~agent)
            (Result.fold ~ok:(fun (done_, data) -> answered (Some [ { mime_type = "image/jpeg"; data } ]) done_) ~error:refused));
      reading "console" "Reads the page's console: its errors, warnings and logs, newest last." (fun _ -> finished (Page.agent_console page));
      reading "network" "Reads the page's network requests: method, path, status and time, newest last." (fun _ -> finished (Page.agent_network page));
      reading "pins" "The pins people put on the page and not yet resolved: what each points at, with its selector and words." (fun _ ->
          Lwt.return_ok (pinned_to_json { pins = Page.pins page } :> Yojson.Safe.t));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"resolve" ~about:"Resolves a pin once its change is made, so it leaves the page." Changes
        { schema = resolved_jsonschema; of_json = resolved_of_json }
        (fun { pin } ~given ->
          Result.fold
            ~ok:(fun () -> answered None { step = Printf.sprintf "Resolved pin %d" pin; url = ""; output = "" })
            ~error:(fun problem -> refused (Yojson.Basic.to_string (Protocol.problem_to_json problem)))
            (Page.resolve page ~by:(Resolved_by_agent { agent = agent given }) pin));
    ]
