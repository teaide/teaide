(** The phone app at the app's origin (docs/cloud.md, "The phone's browser through the cloud"): it signs in to the
    cloud, enrols as a phone, keeps its keys in IndexedDB, links to the cloud, and carries the shell's fetches and
    sockets to the chosen Mac through sealed streams. Served by the Mac's own core it does nothing: [fetch] and [socket]
    are the browser's own. Bundled as [www/phone.js], the global [TeaidePhone]. *)

type json = Js.Json.t
type response
type store
type db
type idb_request
type transaction
type link
type message = { data : string }
type location

type request_init = { verb : string; [@mel.as "method"] headers : string Js.Dict.t; body : string option; cache : string } [@@warning "-69"]
type response_init = { status : int; headers : string Js.Dict.t } [@@warning "-69"]

external fetched : string -> request_init -> response Js.Promise.t = "fetch"
external native_fetch : string -> json -> response Js.Promise.t = "fetch"
external answered_status : response -> int = "status" [@@mel.get]
external answered_text : response -> string Js.Promise.t = "text" [@@mel.send]
external answered_ok : response -> bool = "ok" [@@mel.get]
external made : Phone_seal.octets -> response_init -> response = "Response" [@@mel.new]
external later : (unit -> unit) -> int -> unit = "setTimeout"
external indexed : db Js.Nullable.t = "indexedDB"
external opened_db : db -> string -> int -> idb_request = "open" [@@mel.send]
external outcome : idb_request -> 'a Js.Nullable.t = "result" [@@mel.get]
external on_success : idb_request -> (unit -> unit) -> unit = "onsuccess" [@@mel.set]
external on_error : idb_request -> (unit -> unit) -> unit = "onerror" [@@mel.set]
external on_upgrade : idb_request -> (unit -> unit) -> unit = "onupgradeneeded" [@@mel.set]
external create_store : db -> string -> store = "createObjectStore" [@@mel.send]
external transaction : db -> string -> string -> transaction = "transaction" [@@mel.send]
external object_store : transaction -> string -> store = "objectStore" [@@mel.send]
external stored : store -> string -> idb_request = "get" [@@mel.send]
external kept : store -> 'a -> string -> idb_request = "put" [@@mel.send]
external dropped : store -> string -> idb_request = "delete" [@@mel.send]
external session_get : string -> string Js.Nullable.t = "getItem" [@@mel.scope "sessionStorage"]
external session_set : string -> string -> unit = "setItem" [@@mel.scope "sessionStorage"]
external session_remove : string -> unit = "removeItem" [@@mel.scope "sessionStorage"]
external meta : string -> json Js.Nullable.t = "querySelector" [@@mel.scope "document"]
external content : json -> string = "content" [@@mel.get]
external location : location = "location"
external assign : location -> string -> unit = "assign" [@@mel.send]
external reload : location -> unit = "reload" [@@mel.send]
external now : unit -> float = "now" [@@mel.scope "Date"]
external user_agent : string = "userAgent" [@@mel.scope "navigator"]
external fragment : location -> string = "hash" [@@mel.get]
external pathname : location -> string = "pathname" [@@mel.get]
external query : location -> string = "search" [@@mel.get]
external replaced : json -> string -> string -> unit = "replaceState" [@@mel.scope "history"]

type params

external params : string -> params = "URLSearchParams" [@@mel.new]
external param : params -> string -> string Js.Nullable.t = "get" [@@mel.send]
external linked : string -> string array -> link = "WebSocket" [@@mel.new]
external link_send : link -> string -> unit = "send" [@@mel.send]
external link_close : link -> unit = "close" [@@mel.send]
external on_link_open : link -> (unit -> unit) -> unit = "onopen" [@@mel.set]
external on_link_message : link -> (message -> unit) -> unit = "onmessage" [@@mel.set]
external on_link_close : link -> (unit -> unit) -> unit = "onclose" [@@mel.set]
type event
type detail = { detail : json } [@@warning "-69"]

external custom_event : string -> detail -> event = "CustomEvent" [@@mel.new]
external dispatch : event -> bool = "dispatchEvent" [@@mel.scope "window"]
external random_hex : unit -> string = "randomUUID" [@@mel.scope "crypto"]

(** A socket the shell holds, in the shape of a WebSocket: its own over a sealed stream. *)
type socket = {
  mutable readyState : int;
  mutable onopen : (unit -> unit[@u]) Js.Nullable.t;
  mutable onmessage : (message -> unit[@u]) Js.Nullable.t;
  mutable onclose : (unit -> unit[@u]) Js.Nullable.t;
  send : (string -> unit[@u]);
  close : (unit -> unit[@u]);
}
[@@warning "-69"]

(** The browser's own WebSocket, or the stream's. *)
type opened

external native_socket : string -> opened = "WebSocket" [@@mel.new]
external shimmed : socket -> opened = "%identity"

(** A computer of the account that is online, by its device id. *)
type mac = { device : string; name : string; box : string }

(** What this phone holds from pairing with one Mac. *)
type paired = { device : string; credential : string }

(** This page as a device of the cloud, with the keys it enrolled. *)
type enrolled = { id : string; named : string; account : string; via : string; held : Phone_seal.held }

(** What the cloud said to this device's proof: a session, a refusal, or nothing. *)
type proven = Proven of string | Refused | Unreached

(** Why a pairing did not take. *)
type refused = Wrong | Expired | Locked | Unknown

(** How a sign-in began: with a provider, by the cloud's word for it, or a company's, by a work email. *)
type way = With of string | At_work of string

(** Whether the cloud offers a company's sign-in by work email. *)
type sso = Sso_offered | No_sso

(** The ways the cloud offers to sign in. *)
type ways = { providers : string list; sso : sso }

(** What the sign-in page knows of the cloud's ways: none until it answers. *)
type offer = Unanswered | Answered of ways

(** Why the cloud did not start a company's sign-in: no company for the email's domain, or no email. *)
type turned = No_company of string | Not_an_email

(** The company whose people alone a link lets in, by its name and the domain their work accounts are at. *)
type company = { called : string; domain : string }

(** What a link opens: one chat, or a project. *)
type opens = A_chat | A_project

(** A guest's invite through the cloud, from its link's fragment: the code the Mac admits, its id and secret, the host's
    Mac, who invited, what it opens, and the company it is kept to, if any. *)
type guest = { code : string; invite : string; secret : string; mac : mac; by : string option; opens : opens; kept : company option }

(** Why a guest of a company's link is not signed in yet: an address elsewhere, a company with no sign-in here, or a sign-in that did not finish. *)
type unsigned = Elsewhere | No_sign_in | Unfinished

(** What the cloud says of a guest to the link's company: let in, with what each opening shows for it; to sign in first; signed in as someone outside; or nothing. *)
type admitted = Admitted of (string * json) list | Sign_in_first | Outside of string option | Unheard

(** Where the phone app is: each state is a screen of board L's "Your phone from anywhere" or of its guest's way in. *)
type state =
  | Direct  (** Served by the Mac's own core: nothing to do. *)
  | Starting
  | Signed_out of offer
  | Turned_away of { ways : ways; email : string; turned : turned }
  | Signing of way
  | Sign_in_failed of way option  (** With how it began, when this page began it. *)
  | Choosing of { who : enrolled; macs : mac list }
  | Asking of mac
  | Pairing of { mac : mac; refused : refused option }
  | Connecting of mac
  | Ready of mac
  | Offline of mac
  | Older of { mac : mac; core : string }
  | Newer of { mac : mac; core : string }
  | Stale of { mac : mac; core : string }  (** Newer still after a reload: the app's host serves this same release. *)
  | Visiting of guest  (** A guest's link opens the invite's door. *)
  | Unvisited of guest  (** The cloud opened no door: the Mac is away, or the invite ended. *)
  | Colleagues of { visit : guest; company : company; unsigned : unsigned option }  (** A company's link asks for a work account. *)
  | Outsider of { visit : guest; company : company; email : string option }  (** The account signed in is not the company's. *)
  | Ended of guest  (** The Mac or the cloud said the invite was revoked or ran out. *)

(** An answer to a stream's opening, as the Mac sent it. *)
type answer = { said : json; channel : Phone_seal.channel; stream : string }

let state = ref Starting
let cloud = Js.Nullable.toOption (meta "meta[name=teaide-cloud]") |> Option.map content
let shell = Phone_release.version

let guest =
  Option.bind cloud (fun _ ->
      (match String.starts_with ~prefix:"#invite=" (fragment location) with
      | true -> session_set "teaide-guest" (String.sub (fragment location) 1 (String.length (fragment location) - 1))
      | false -> ());
      Option.bind (Js.Nullable.toOption (session_get "teaide-guest")) (fun words ->
          let found = params words in
          let given name = Js.Nullable.toOption (param found name) in
          let named name = Option.map Phone_seal.words (Option.bind (given name) Phone_seal.decoded) in
          match (given "invite", given "mac", given "box") with
          | Some code, Some device, Some box ->
              Option.map
                (fun dot ->
                  {
                    code;
                    invite = String.sub code 0 dot;
                    secret = String.sub code (dot + 1) (String.length code - dot - 1);
                    mac = { device; box; name = Option.value (named "name") ~default:"Mac" };
                    by = named "by";
                    opens = (match given "opens" with Some "chat" -> A_chat | Some _ | None -> A_project);
                    kept = Option.map (fun domain -> { domain; called = Option.value (named "company") ~default:domain }) (given "domain");
                  })
                (String.index_opt code '.')
          | _ -> None))

let visitor = Option.map (fun _ -> Phone_seal.fresh ()) guest
let token () = Js.Nullable.fromOption (Option.map (fun (guest : guest) -> guest.code) guest)
let field name json = Option.bind (Js.Json.decodeObject json) (fun fields -> Js.Dict.get fields name)
let text name json = Option.bind (field name json) Js.Json.decodeString
let parsed words = match Js.Json.parseExn words with json -> Some json | exception _ -> None
let ( let* ) promise next = Js.Promise.then_ next promise
let resolved value = Js.Promise.resolve value
let obj pairs = Js.Json.object_ (Js.Dict.fromList pairs)
let str value = Js.Json.string value

let device_name () =
  let holds pattern = Js.Re.test ~str:user_agent (Js.Re.fromString pattern) in
  Option.value ~default:"Browser"
    (List.find_map
       (fun (pattern, name) -> match holds pattern with true -> Some name | false -> None)
       [ ("iPhone", "iPhone"); ("iPad", "iPad"); ("Android.*Mobile", "Android phone"); ("Android", "Android tablet"); ("Macintosh", "Mac") ])

let way_field = function With provider -> ("provider", str provider) | At_work email -> ("email", str email)

let way_of json =
  match (text "provider" json, text "email" json) with
  | Some provider, _ -> Some (With provider)
  | None, Some email -> Some (At_work email)
  | None, None -> None

let bytes text = Option.value (Phone_seal.decoded text) ~default:(Phone_seal.text "")

let told () =
  let mac (mac : mac) = [ ("device", str mac.device); ("name", str mac.name) ] in
  let inviter (visit : guest) = Option.fold visit.by ~none:[] ~some:(fun by -> [ ("by", str by) ]) in
  let ways { providers; sso } =
    [ ("providers", Js.Json.array (Array.of_list (List.map str providers))); ("sso", str (match sso with Sso_offered -> "offered" | No_sso -> "none")) ]
  in
  let words =
    match !state with
    | Direct -> [ ("state", str "direct") ]
    | Starting -> [ ("state", str "starting") ]
    | Signed_out Unanswered -> [ ("state", str "signed-out") ]
    | Signed_out (Answered offered) -> ("state", str "signed-out") :: ways offered
    | Turned_away { ways = offered; email; turned } ->
        ("state", str "at-work") :: ("email", str email)
        :: (match turned with No_company domain -> [ ("refused", str "no-sso"); ("domain", str domain) ] | Not_an_email -> [ ("refused", str "not-an-email") ])
        @ ways offered
    | Signing begun -> [ ("state", str "signing"); way_field begun ]
    | Sign_in_failed begun -> ("state", str "sign-in-failed") :: Option.fold begun ~none:[] ~some:(fun begun -> [ way_field begun ])
    | Choosing { who; macs } ->
        [ ("state", str "choosing"); ("account", str who.account); ("via", str who.via); ("phone", str who.named); ("macs", Js.Json.array (Array.of_list (List.map (fun found -> obj (mac found)) macs))) ]
    | Asking found -> ("state", str "asking") :: ("phone", str (device_name ())) :: mac found
    | Pairing { mac = found; refused } ->
        ("state", str "pairing")
        :: ("phone", str (device_name ()))
        :: ("refused", str (match refused with None -> "" | Some Wrong -> "wrong" | Some Expired -> "expired" | Some Locked -> "locked" | Some Unknown -> "unknown"))
        :: mac found
    | Connecting found -> ("state", str "connecting") :: mac found
    | Ready found -> ("state", str "ready") :: mac found
    | Offline found -> ("state", str "offline") :: mac found
    | Older { mac = found; core } -> ("state", str "older") :: ("core", str core) :: ("shell", str shell) :: mac found
    | Newer { mac = found; core } -> ("state", str "newer") :: ("core", str core) :: ("shell", str shell) :: mac found
    | Stale { mac = found; core } -> ("state", str "stale") :: ("core", str core) :: ("shell", str shell) :: mac found
    | Visiting visit -> (("state", str "visiting") :: mac visit.mac) @ inviter visit
    | Unvisited visit -> (("state", str "unvisited") :: mac visit.mac) @ inviter visit
    | Colleagues { visit; company; unsigned } ->
        ("state", str "colleagues")
        :: ("company", str company.called) :: ("domain", str company.domain)
        :: ("opens", str (match visit.opens with A_chat -> "chat" | A_project -> "project"))
        :: ("refused", str (match unsigned with None -> "" | Some Elsewhere -> "elsewhere" | Some No_sign_in -> "no-sign-in" | Some Unfinished -> "unfinished"))
        :: (mac visit.mac @ inviter visit)
    | Outsider { visit; company; email } ->
        (("state", str "outsider") :: ("company", str company.called) :: ("domain", str company.domain) :: mac visit.mac)
        @ Option.fold email ~none:[] ~some:(fun email -> [ ("email", str email) ])
        @ inviter visit
    | Ended visit -> (("state", str "ended") :: mac visit.mac) @ inviter visit
  in
  ignore (dispatch (custom_event "teaide-cloud" { detail = obj words }))

let moved next =
  state := next;
  told ()

let ended visit =
  session_remove "teaide-guest";
  session_remove "teaide-guest-session";
  replaced Js.Json.null "" (pathname location ^ query location);
  moved (Ended visit)

let database () =
  Js.Promise.make (fun ~resolve ~reject:_ ->
      Option.iter
        (fun idb ->
          let request = opened_db idb "teaide-phone" 1 in
          on_upgrade request (fun () -> Option.iter (fun db -> ignore (create_store db "kv")) (Js.Nullable.toOption (outcome request)));
          on_success request (fun () -> Option.iter (fun db -> resolve db [@u]) (Js.Nullable.toOption (outcome request)));
          on_error request (fun () -> ()))
        (Js.Nullable.toOption indexed))

let kv mode act =
  let* db = database () in
  Js.Promise.make (fun ~resolve ~reject:_ ->
      let request = act (object_store (transaction db "kv" mode) "kv") in
      on_success request (fun () -> resolve (Js.Nullable.toOption (outcome request)) [@u]);
      on_error request (fun () -> resolve None [@u]))

let read key = kv "readonly" (fun store -> stored store key)
let write key value = Js.Promise.then_ (fun _ -> resolved ()) (kv "readwrite" (fun store -> kept store value key))
let forget key = Js.Promise.then_ (fun _ -> resolved ()) (kv "readwrite" (fun store -> dropped store key))

let call ?session verb path body =
  let headers = Js.Dict.fromList (("Content-Type", "application/json") :: Option.fold session ~none:[] ~some:(fun session -> [ ("Authorization", "Bearer " ^ session) ])) in
  let base = Option.value cloud ~default:"" in
  Js.Promise.catch
    (fun _ -> resolved (0, None))
    (let* answer = fetched (base ^ path) { verb; headers; body = Option.map Js.Json.stringify body; cache = "no-store" } in
     let* words = answered_text answer in
     resolved (answered_status answer, parsed words))

let shown : (string * float) option ref = ref None

let admitted (visit : guest) =
  match (visit.kept, !shown, Js.Nullable.toOption (session_get "teaide-guest-session"), visitor) with
  | None, _, _, _ -> resolved (Admitted [])
  | Some _, Some (pass, until), _, _ when now () < until -> resolved (Admitted [ ("pass", str pass) ])
  | Some _, _, None, _ | Some _, _, _, None -> resolved Sign_in_first
  | Some company, _, Some session, Some visitor ->
      let fresh = 50. *. 60. *. 1000. in
      let* keys = visitor in
      let* box = Phone_seal.raw keys.box.publicKey in
      let* status, said = call ~session "POST" "/pass" (Some (obj [ ("domain", str company.domain); ("door", str visit.invite); ("box", str (Phone_seal.encoded box)) ])) in
      resolved
        (match (status, Option.bind said (text "pass"), Option.bind said (text "code")) with
        | 200, Some pass, _ ->
            shown := Some (pass, now () +. fresh);
            Admitted [ ("pass", str pass) ]
        | _, _, Some "outside_company" -> Outside (Option.bind said (text "signed"))
        | _, _, Some ("unauthenticated" | "sign_in_stale") ->
            session_remove "teaide-guest-session";
            Sign_in_first
        | _ -> Unheard)

let unadmitted (visit : guest) outcome =
  match (outcome, visit.kept) with
  | Sign_in_first, Some company -> moved (Colleagues { visit; company; unsigned = None })
  | Outside email, Some company -> moved (Outsider { visit; company; email })
  | (Admitted _ | Unheard), _ | (Sign_in_first | Outside _), None -> moved (Unvisited visit)

let enrolled () : enrolled option Js.Promise.t = read "enrolment"

let enrol ~session ~account ~via =
  let* held = Phone_seal.held () in
  let* keys = Phone_seal.holding held in
  let* sign = Phone_seal.raw keys.sign.publicKey in
  let* box = Phone_seal.raw keys.box.publicKey in
  let rec attempt tries =
    let name = match tries with 0 -> device_name () | more -> device_name () ^ " " ^ string_of_int (more + 1) in
    let* status, said =
      call ~session "POST" "/devices" (Some (obj [ ("name", str name); ("sign", str (Phone_seal.encoded sign)); ("box", str (Phone_seal.encoded box)); ("kind", str "phone") ]))
    in
    match (Option.bind said (text "id"), status) with
    | Some id, _ ->
        let device = { id; named = name; account; via; held } in
        let* () = write "enrolment" device in
        resolved (Some device)
    | None, 409 when tries < 8 -> attempt (tries + 1)
    | None, _ -> resolved None
  in
  attempt 0

let device_session (device : enrolled) =
  let* keys = Phone_seal.holding device.held in
  let* status, issued = call "POST" "/challenge" (Some (obj [ ("device", str device.id) ])) in
  match (Option.bind (Option.bind issued (text "challenge")) Phone_seal.decoded, status) with
  | None, 0 -> resolved Unreached
  | None, _ -> resolved Refused
  | Some challenge, _ -> (
      let* signature = Phone_seal.sign keys (Phone_seal.joined [ Phone_seal.text ("teaide cloud v0 device session\n" ^ device.id ^ "\n"); challenge ]) in
      let* status, answered =
        call "POST" "/session" (Some (obj [ ("device", str device.id); ("challenge", str (Phone_seal.encoded challenge)); ("signature", str (Phone_seal.encoded signature)) ]))
      in
      match (Option.bind answered (text "session"), status) with
      | Some session, _ -> resolved (Proven session)
      | None, 0 -> resolved Unreached
      | None, _ -> resolved Refused)

(** One stream's inbox on the link. *)
type inbox = { mutable frames : Phone_seal.octets list; mutable waiting : (Phone_seal.octets option -> unit) option; mutable ended : bool }

(** The link to the cloud: presence, and the streams this page opened. *)
type wire = {
  link : link;
  mutable peers : mac list;
  mutable queue : json list;
  mutable flight : bool;
  inboxes : inbox Js.Dict.t;
  mutable heard : (mac list -> unit) list;
}

let current : wire option ref = ref None

let flush wire =
  match (wire.flight, wire.queue) with
  | true, _ | false, [] -> ()
  | false, queue ->
      wire.flight <- true;
      wire.queue <- [];
      link_send wire.link (Js.Json.stringify (obj [ ("batch", Js.Json.array (Array.of_list (List.rev queue))) ]))

let up wire message =
  wire.queue <- message :: wire.queue;
  flush wire

let delivered inbox frame =
  match (inbox.waiting, frame) with
  | Some taker, _ ->
      inbox.waiting <- None;
      taker frame
  | None, Some octets -> inbox.frames <- inbox.frames @ [ octets ]
  | None, None -> inbox.ended <- true

let heard wire words =
  Option.iter
    (fun said ->
      match text "kind" said with
      | Some "taken" ->
          wire.flight <- false;
          flush wire
      | Some "presence" ->
          let peers =
            List.filter_map
              (fun peer ->
                Option.bind (field "device" peer) (fun device ->
                    match (text "id" device, text "name" device, text "box" device, text "kind" device) with
                    | Some id, Some name, Some box, (None | Some "computer") -> Some { device = id; name; box }
                    | _ -> None))
              (Array.to_list (Option.value ~default:[||] (Option.bind (field "peers" said) Js.Json.decodeArray)))
          in
          wire.peers <- peers;
          let waiting = wire.heard in
          wire.heard <- [];
          List.iter (fun hear -> hear peers) waiting
      | Some "frame" ->
          Option.iter
            (fun (stream, data) -> Option.iter (fun inbox -> delivered inbox (Phone_seal.decoded data)) (Js.Dict.get wire.inboxes stream))
            (Option.bind (text "stream" said) (fun stream -> Option.map (fun data -> (stream, data)) (text "data" said)))
      | Some "closed" -> Option.iter (fun stream -> Option.iter (fun inbox -> delivered inbox None) (Js.Dict.get wire.inboxes stream)) (text "stream" said)
      | Some "refused" -> (
          match (Option.bind (field "problem" said) (text "code"), guest) with
          | Some "door_closed", Some visit -> ended visit
          | _ -> ())
      | Some _ | None -> ())
    (parsed words)

let receive wire stream =
  Js.Promise.make (fun ~resolve ~reject:_ ->
      match Js.Dict.get wire.inboxes stream with
      | None -> resolve None [@u]
      | Some { frames = first :: rest; _ } ->
          Option.iter (fun inbox -> inbox.frames <- rest) (Js.Dict.get wire.inboxes stream);
          resolve (Some first) [@u]
      | Some ({ ended = true; _ }) -> resolve None [@u]
      | Some inbox -> inbox.waiting <- Some (fun frame -> resolve frame [@u]))

let opened_link ~closed shown =
  match cloud with
  | None -> resolved None
  | Some base ->
      let address = (match String.starts_with ~prefix:"https:" base with true -> "wss:" ^ String.sub base 6 (String.length base - 6) | false -> "ws:" ^ String.sub base 5 (String.length base - 5)) ^ "/link" in
      Js.Promise.make (fun ~resolve ~reject:_ ->
          let link = linked address [| "teaide.link.v0"; shown |] in
          let wire = { link; peers = []; queue = []; flight = false; inboxes = Js.Dict.empty (); heard = [] } in
          let rec beat () = later (fun () -> match !current with Some live when live == wire -> up wire (obj []) |> fun () -> beat () | Some _ | None -> ()) 20000 in
          on_link_open link (fun () ->
              current := Some wire;
              beat ();
              resolve (Some wire) [@u]);
          on_link_message link (fun message -> heard wire message.data);
          on_link_close link (fun () ->
              (match !current with Some live when live == wire -> current := None | Some _ | None -> ());
              List.iter (fun (_, inbox) -> delivered inbox None) (Js.Dict.entries wire.inboxes |> Array.to_list);
              closed ();
              resolve None [@u]))

let linking (device : enrolled) =
  let* proven = device_session device in
  match proven with
  | Proven session -> opened_link ~closed:ignore session
  | Refused ->
      let* () = forget "enrolment" in
      resolved None
  | Unreached -> resolved None

let stream wire (mac : mac) ~claim ~paired ~proof opening =
  let id = "s_" ^ String.concat "" (String.split_on_char '-' (random_hex ())) in
  Js.Dict.set wire.inboxes id { frames = []; waiting = None; ended = false };
  let frame octets = up wire (obj [ ("kind", str "frame"); ("stream", str id); ("data", str (Phone_seal.encoded octets)) ]) in
  up wire (obj [ ("kind", str "open"); ("stream", str id); ("peer", str mac.device) ]);
  let* device = match guest with Some _ -> resolved None | None -> enrolled () in
  let* keys = match (visitor, device) with Some pending, _ -> pending | None, Some device -> Phone_seal.holding device.held | None, None -> Phone_seal.fresh () in
  let* hello = Phone_seal.hello () in
  let* mine = Phone_seal.raw hello.publicKey in
  let* boxed = Phone_seal.raw keys.box.publicKey in
  frame
    (Phone_seal.text
       (Js.Json.stringify
          (obj
             (("device", str (Option.fold device ~none:"" ~some:(fun (device : enrolled) -> device.id)))
             :: ("hello", str (Phone_seal.encoded mine))
             :: ("claim", str claim)
             :: (Option.fold paired ~none:[] ~some:(fun paired -> [ ("paired", str paired) ])
                @ Option.fold guest ~none:[] ~some:(fun _ -> [ ("box", str (Phone_seal.encoded boxed)) ]))))));
  let* greeting = receive wire id in
  let answer_key = Option.bind (Option.bind greeting (fun octets -> parsed (Phone_seal.words octets))) (fun said -> Option.bind (text "hello" said) Phone_seal.decoded) in
  match (answer_key, Phone_seal.decoded mac.box) with
  | None, _ | _, None -> resolved None
  | Some answer, Some peer ->
      let* channel = Phone_seal.vouched keys ~hello ~peer ~answer ~proof in
      match Phone_seal.seal channel (Phone_seal.text (Js.Json.stringify opening)) with
      | Error _ -> resolved None
      | Ok (channel, sealed) ->
          frame sealed;
          let* first = receive wire id in
          resolved
            (Option.map
               (fun octets ->
                 match Phone_seal.unseal channel octets with
                 | Ok (channel, plain) -> Ok { said = Option.value (parsed (Phone_seal.words plain)) ~default:Js.Json.null; channel; stream = id }
                 | Error _ -> Error (Option.value (parsed (Phone_seal.words octets)) ~default:Js.Json.null))
               first)

let opening kind extra = obj (("v", Js.Json.number (float_of_int Skew.protocol)) :: ("shell", str shell) :: ("open", str kind) :: extra)
let refusal said = Option.value (text "refusal" said) ~default:(Option.value (text "refused" said) ~default:"")

let versioned (mac : mac) said =
  match (refusal said, text "core" said) with
  | "version", Some core -> (
      let protocol = Option.fold (Option.bind (field "v" said) Js.Json.decodeNumber) ~none:Skew.protocol ~some:Float.to_int in
      match Skew.between ~mac:{ release = core; protocol } ~app:{ release = shell; protocol = Skew.protocol } with
      | Mac_older | Speaks Mac_behind -> Some (Older { mac; core })
      | App_older | Speaks (App_behind | Same) ->
          Some (Option.fold (Js.Nullable.toOption (session_get "teaide-reloaded")) ~none:(Newer { mac; core }) ~some:(fun reloaded ->
                    match String.equal reloaded shell with true -> Stale { mac; core } | false -> Newer { mac; core })))
  | _ -> None

let pair_record (mac : mac) : paired option Js.Promise.t = read ("paired:" ^ mac.device)

let rec wired () =
  match !current with
  | Some wire -> resolved (Some wire)
  | None -> (
      match guest with
      | Some invited ->
          let* key = Phone_seal.door invited.secret in
          let lost () =
            match !state with
            | Ready _ ->
                moved (Unvisited invited);
                later (fun () -> match !state with Unvisited still when still == invited -> ignore (visit invited) | _ -> ()) 3000
            | _ -> ()
          in
          opened_link ~closed:lost (String.concat "." [ "door"; invited.mac.device; invited.invite; Phone_seal.encoded key ])
      | None ->
          let* device = enrolled () in
          Option.fold device ~none:(resolved None) ~some:linking)

and chosen () : mac option Js.Promise.t = read "mac"

and connect (mac : mac) =
  moved (Connecting mac);
  let* wire = wired () in
  let* paired = pair_record mac in
  match (wire, paired) with
  | None, _ -> resolved (moved (Offline mac))
  | Some _, None -> ask mac
  | Some wire, Some paired ->
      let* proof = Phone_seal.paired paired.credential in
      let* answered = stream wire mac ~claim:"paired" ~paired:(Some paired.device) ~proof (opening "fetch" [ ("path", str "/device"); ("method", str "GET") ]) in
      (match answered with
      | Some (Ok { said; _ }) -> (
          match (text "answer" said, versioned mac said) with
          | _, Some screen -> moved screen
          | Some "fetched", None -> ready mac
          | _ -> moved (Offline mac))
      | Some (Error said) when refusal said = "unpaired" -> moved (Pairing { mac; refused = Some Unknown })
      | Some (Error _) | None -> moved (Offline mac));
      resolved ()

and ask (mac : mac) =
  moved (Asking mac);
  let* wire = wired () in
  match wire with
  | None -> resolved (moved (Offline mac))
  | Some wire ->
      let* proof = Phone_seal.asking () in
      let* answered = stream wire mac ~claim:"asking" ~paired:None ~proof (opening "ask" [ ("name", str (device_name ())) ]) in
      resolved
        (match answered with
        | Some (Ok { said; _ }) -> Option.fold (versioned mac said) ~none:(moved (Pairing { mac; refused = None })) ~some:moved
        | Some (Error _) | None -> moved (Offline mac))

and visit (visit : guest) =
  moved (Visiting visit);
  later (fun () -> match !state with Visiting still when still == visit -> moved (Unvisited visit) | _ -> ()) 4000;
  let* outcome = admitted visit in
  let* wire = match outcome with Admitted _ -> wired () | Sign_in_first | Outside _ | Unheard -> resolved None in
  match (outcome, wire) with
  | (Sign_in_first | Outside _ | Unheard), _ | Admitted _, None -> resolved (unadmitted visit outcome)
  | Admitted shows, Some wire ->
      let* proof = Phone_seal.invited visit.secret in
      let* answered = stream wire visit.mac ~claim:"invited" ~paired:None ~proof (opening "fetch" (("path", str "/") :: ("method", str "GET") :: shows)) in
      resolved
        (match answered with
        | Some (Ok { said; _ }) -> (
            match (text "answer" said, versioned visit.mac said, refusal said) with
            | _, Some screen, _ -> moved screen
            | Some "fetched", None, _ -> ready visit.mac
            | _, None, "company" -> turned_back visit
            | _, None, _ -> moved (Unvisited visit))
        | Some (Error said) when refusal said = "ended" -> ended visit
        | Some (Error _) | None -> moved (Unvisited visit))

and turned_back visit =
  shown := None;
  session_remove "teaide-guest-session";
  unadmitted visit Sign_in_first

and ready mac =
  moved (Ready mac);
  List.iter (fun wake -> wake mac) !waiting_ready;
  waiting_ready := []

and waiting_ready : (mac -> unit) list ref = ref []

let pair typed name =
  match (!state, Phone_seal.canonical typed) with
  | Pairing { mac; _ }, None -> resolved (moved (Pairing { mac; refused = Some Wrong }))
  | Pairing { mac; _ }, Some code -> (
      let* wire = wired () in
      match wire with
      | None -> resolved (moved (Offline mac))
      | Some wire -> (
          let* proof = Phone_seal.pairing code in
          let* answered = stream wire mac ~claim:"pairing" ~paired:None ~proof (opening "pair" [ ("name", str (match name with "" -> device_name () | given -> given)) ]) in
          match answered with
          | Some (Ok { said; _ }) -> (
              match (text "answer" said, text "device" said, text "credential" said, text "name" said) with
              | Some "paired", Some device, Some credential, Some _ ->
                  let* () = write ("paired:" ^ mac.device) { device; credential } in
                  connect mac
              | _ -> resolved (moved (Option.value (versioned mac said) ~default:(Pairing { mac; refused = Some (match refusal said with "expired" | "used" -> Expired | "locked" -> Locked | _ -> Unknown) }))))
          | Some (Error said) -> resolved (moved (Pairing { mac; refused = Some (match refusal said with "locked" -> Locked | "busy" -> Unknown | _ -> Wrong) }))
          | None -> resolved (moved (Offline mac))))
  | (Direct | Starting | Signed_out _ | Turned_away _ | Signing _ | Sign_in_failed _ | Choosing _ | Asking _ | Connecting _ | Ready _ | Offline _ | Older _ | Newer _ | Stale _ | Visiting _ | Unvisited _ | Colleagues _ | Outsider _ | Ended _), _ -> resolved ()

let choosing begun (device : enrolled) =
  let* wire = wired () in
  match wire with
  | None -> resolved (moved (Sign_in_failed begun))
  | Some wire ->
      let* known = chosen () in
      let show peers =
        match (Option.bind known (fun (known : mac) -> List.find_opt (fun (peer : mac) -> peer.device = known.device) peers), peers) with
        | Some mac, _ -> ignore (connect mac)
        | None, macs -> moved (Choosing { who = device; macs })
      in
      (match wire.peers with [] -> wire.heard <- [ show ] | peers -> show peers);
      later (fun () -> match !state with Starting -> show wire.peers | _ -> ()) 4000;
      resolved ()

let rec polled poll ~signed ~failed tries =
  let* status, said = call "POST" "/sign-in/poll" (Some (obj [ ("poll", str poll) ])) in
  let failed () =
    session_remove "teaide-sign-in";
    resolved (failed ())
  in
  match (status, Option.bind said (text "state")) with
  | 200, Some "signed" -> (
      session_remove "teaide-sign-in";
      let answered = Option.bind said (field "signed") in
      match (Option.bind answered (text "session"), Option.bind answered (field "account")) with
      | Some session, Some account ->
          signed ~session ~account:(Option.value (text "name" account) ~default:"") ~via:(Option.value (Option.bind answered (text "via")) ~default:"")
      | _ -> failed ())
  | 200, Some "waiting" when tries < 30 -> Js.Promise.make (fun ~resolve ~reject:_ -> later (fun () -> resolve (polled poll ~signed ~failed:(fun () -> ignore (failed ())) (tries + 1)) [@u]) 2000) |> Js.Promise.then_ (fun next -> next)
  | _ -> failed ()

let offered () =
  let* status, said = call "GET" "/sign-in/providers" None in
  resolved
    (match (status, said) with
    | 200, Some json ->
        Some
          {
            providers = Option.fold (Option.bind (field "providers" json) Js.Json.decodeArray) ~none:[] ~some:(fun words -> List.filter_map Js.Json.decodeString (Array.to_list words));
            sso = (match text "sso" json with Some "offered" -> Sso_offered | Some _ | None -> No_sso);
          }
    | _ -> None)

let rec signed_out () =
  let* found = offered () in
  match found with
  | Some ways -> resolved (moved (Signed_out (Answered ways)))
  | None ->
      moved (Signed_out Unanswered);
      later (fun () -> match !state with Signed_out Unanswered -> ignore (signed_out ()) | _ -> ()) 4000;
      resolved ()

let start () =
  match (cloud, guest) with
  | None, _ -> moved Direct
  | Some _, Some visiting -> (
      told ();
      let pending = Option.bind (Js.Nullable.toOption (session_get "teaide-sign-in")) parsed in
      match (visiting.kept, Option.bind pending (text "poll"), Option.bind pending way_of) with
      | Some company, Some poll, Some begun ->
          moved (Signing begun);
          ignore
            (polled poll 0
               ~signed:(fun ~session ~account:_ ~via:_ ->
                 session_set "teaide-guest-session" session;
                 visit visiting)
               ~failed:(fun () -> moved (Colleagues { visit = visiting; company; unsigned = Some Unfinished })))
      | _ -> ignore (visit visiting))
  | Some _, None ->
      told ();
      ignore
        (let* device = enrolled () in
         let pending = Option.bind (Js.Nullable.toOption (session_get "teaide-sign-in")) parsed in
         match (device, Option.bind pending (text "poll"), Option.bind pending way_of) with
         | _, Some poll, Some begun ->
             let failed () = moved (Sign_in_failed (Some begun)) in
             moved (Signing begun);
             polled poll 0 ~failed ~signed:(fun ~session ~account ~via ->
                 let* device = enrol ~session ~account ~via in
                 match device with Some device -> choosing (Some begun) device | None -> resolved (failed ()))
         | Some device, _, _ -> choosing None device
         | None, (Some _ | None), (Some _ | None) -> signed_out ())

let sign_in begun ~refused =
  let* status, said = call "POST" "/sign-in/start" (Some (obj [ way_field begun; ("back", str "app") ])) in
  match (status, Option.bind said (text "page"), Option.bind said (text "poll")) with
  | 200, Some page, Some poll ->
      session_set "teaide-sign-in" (Js.Json.stringify (obj [ ("poll", str poll); way_field begun ]));
      resolved (assign location (page ^ "/continue"))
  | _ -> refused said

let act order =
  let given name = Option.value (text name order) ~default:"" in
  match (text "do" order, cloud) with
  | Some "sign-in", Some _ ->
      Option.iter
        (fun begun ->
          match (!state, begun) with
          | Colleagues wanted, At_work email ->
              let still unsigned = moved (Colleagues { wanted with unsigned = Some unsigned }) in
              (match String.ends_with ~suffix:("@" ^ wanted.company.domain) (String.lowercase_ascii email) with
              | false -> still Elsewhere
              | true -> ignore (sign_in begun ~refused:(fun said -> resolved (still (match Option.bind said (text "code") with Some "no_sso" -> No_sign_in | Some _ | None -> Unfinished)))))
          | _ ->
          ignore
            (sign_in begun ~refused:(fun said ->
                 let turned =
                   match (begun, Option.bind said (text "code")) with
                   | At_work email, Some "no_sso" -> Some (email, No_company (Option.value (Option.bind said (text "domain")) ~default:""))
                   | At_work email, Some "malformed" -> Some (email, Not_an_email)
                   | (With _ | At_work _), _ -> None
                 in
                 match turned with
                 | None -> resolved (moved (Sign_in_failed (Some begun)))
                 | Some (email, turned) ->
                     let* found = offered () in
                     resolved (moved (Option.fold found ~none:(Sign_in_failed (Some begun)) ~some:(fun ways -> Turned_away { ways; email; turned }))))))
        (way_of order)
  | Some "other-account", Some _ -> (match !state with Outsider { visit; _ } -> turned_back visit | _ -> ())
  | Some "back", Some _ -> (
      match !state with
      | Turned_away { ways; _ } | Signed_out (Answered ways) -> moved (Signed_out (Answered ways))
      | _ -> ignore (signed_out ()))
  | Some "choose", Some _ -> (
      match !state with
      | Choosing { macs; _ } ->
          Option.iter
            (fun mac ->
              ignore (write "mac" mac);
              ignore (connect mac))
            (List.find_opt (fun (mac : mac) -> mac.device = given "device") macs)
      | _ -> ())
  | Some "pair", Some _ -> ignore (pair (given "code") (given "name"))
  | Some "ask", Some _ -> (match !state with Pairing { mac; _ } | Offline mac | Older { mac; _ } | Newer { mac; _ } | Stale { mac; _ } -> ignore (ask mac) | _ -> ())
  | Some "retry", Some _ -> (
      match !state with
      | Offline mac | Older { mac; _ } | Connecting mac -> ignore (connect mac)
      | Unvisited visiting -> ignore (visit visiting)
      | _ -> ())
  | Some "macs", Some _ ->
      ignore
        (let* () = forget "mac" in
         let* device = enrolled () in
         Option.fold device ~none:(resolved ()) ~some:(fun device ->
             let* wire = wired () in
             resolved (moved (Choosing { who = device; macs = Option.fold wire ~none:[] ~some:(fun wire -> wire.peers) }))))
  | Some "reload", Some _ ->
      session_set "teaide-reloaded" shell;
      reload location
  | Some "sign-out", Some _ ->
      ignore
        (let* () = forget "enrolment" in
         let* () = forget "mac" in
         Option.iter (fun wire -> link_close wire.link) !current;
         signed_out ())
  | _ -> ()

let ready_mac () =
  match !state with
  | Ready mac -> resolved mac
  | _ -> Js.Promise.make (fun ~resolve ~reject:_ -> waiting_ready := (fun mac -> resolve mac [@u]) :: !waiting_ready)

let relayed_stream kind extra =
  let* mac = ready_mac () in
  let* outcome = Option.fold guest ~none:(resolved (Admitted [])) ~some:admitted in
  let* wire = match outcome with Admitted _ -> wired () | Sign_in_first | Outside _ | Unheard -> resolved None in
  let* paired = pair_record mac in
  let* proven =
    match (guest, paired) with
    | Some visiting, _ -> Js.Promise.then_ (fun proof -> resolved (Some ("invited", None, proof))) (Phone_seal.invited visiting.secret)
    | None, Some paired -> Js.Promise.then_ (fun proof -> resolved (Some ("paired", Some paired.device, proof))) (Phone_seal.paired paired.credential)
    | None, None -> resolved None
  in
  match (wire, proven, outcome, guest) with
  | Some wire, Some (claim, paired, proof), Admitted shows, _ ->
      Js.Promise.then_
        (fun answered ->
          (match (answered, guest) with
          | Some (Error said), Some visiting when refusal said = "ended" -> ended visiting
          | Some (Ok { said; _ }), Some visiting when refusal said = "company" -> turned_back visiting
          | _ -> ());
          resolved (Option.map (fun answered -> (wire, answered)) answered))
        (stream wire mac ~claim ~paired ~proof (opening kind (extra @ shows)))
  | _, _, (Sign_in_first | Outside _), Some visiting ->
      unadmitted visiting outcome;
      resolved None
  | _ -> resolved None

let request path (init : json) =
  match cloud with
  | None -> native_fetch path init
  | Some _ ->
      let verb = Option.value (text "method" init) ~default:"GET" in
      let body = Option.fold (text "body" init) ~none:[] ~some:(fun body -> [ ("body", str body) ]) in
      let* got = relayed_stream "fetch" (("path", str path) :: ("method", str verb) :: body) in
      resolved
        (match got with
        | Some (_, Ok { said; _ }) ->
            made
              (Option.value (Option.bind (text "body" said) Phone_seal.decoded) ~default:(Phone_seal.text ""))
              {
                status = Option.fold (Option.bind (field "status" said) Js.Json.decodeNumber) ~none:502 ~some:int_of_float;
                headers = Js.Dict.fromList [ ("Content-Type", Option.value (text "type" said) ~default:"application/json") ];
              }
        | Some (_, Error _) | None -> made (Phone_seal.text "{\"problem\":\"device_unpaired\"}") { status = 401; headers = Js.Dict.fromList [ ("Content-Type", "application/json") ] })

let media address =
  match cloud with
  | None -> resolved Js.Nullable.null
  | Some _ -> (
      let* answer = request ("/" ^ address) (obj []) in
      match answered_ok answer with
      | true -> Js.Promise.then_ (fun url -> resolved (Js.Nullable.return url)) (answered_text answer)
      | false -> resolved Js.Nullable.null)

let socket address =
  match cloud with
  | None -> native_socket address
  | Some _ ->
      let host = match Js.String.indexOf ~search:"://" address with -1 -> 0 | at -> at + 3 in
      let path = Option.fold (String.index_from_opt address host '/') ~none:"/" ~some:(fun at -> String.sub address at (String.length address - at)) in
      let sending = ref (fun (_ : string) -> ()) and closing = ref (fun () -> ()) in
      let shim =
        {
          readyState = 0;
          onopen = Js.Nullable.null;
          onmessage = Js.Nullable.null;
          onclose = Js.Nullable.null;
          send = (fun [@u] words -> !sending words);
          close = (fun [@u] () -> !closing ());
        }
      in
      let ended () =
        match shim.readyState with
        | 3 -> ()
        | _ ->
            shim.readyState <- 3;
            Option.iter (fun handler -> handler () [@u]) (Js.Nullable.toOption shim.onclose)
      in
      ignore
        (let* got = relayed_stream "socket" [ ("path", str path) ] in
         match got with
         | Some (wire, Ok { said; channel; stream }) when text "answer" said = Some "opened" ->
             let outgoing = ref channel and incoming = ref channel in
             let frame octets = up wire (obj [ ("kind", str "frame"); ("stream", str stream); ("data", str (Phone_seal.encoded octets)) ]) in
             (sending :=
                fun words ->
                  match Phone_seal.seal !outgoing (Phone_seal.text words) with
                  | Ok (next, sealed) ->
                      outgoing := next;
                      frame sealed
                  | Error _ -> ());
             (closing :=
                fun () ->
                  (match Phone_seal.seal !outgoing (Phone_seal.text "") with Ok (_, sealed) -> frame sealed | Error _ -> ());
                  up wire (obj [ ("kind", str "close"); ("stream", str stream) ]);
                  ended ());
             shim.readyState <- 1;
             Option.iter (fun handler -> handler () [@u]) (Js.Nullable.toOption shim.onopen);
             let rec listen () =
               let* frame = receive wire stream in
               match Option.map (Phone_seal.unseal !incoming) frame with
               | Some (Ok (next, plain)) when Phone_seal.length plain > 0 ->
                   incoming := next;
                   Option.iter (fun handler -> handler { data = Phone_seal.words plain } [@u]) (Js.Nullable.toOption shim.onmessage);
                   listen ()
               | Some (Ok _ | Error _) | None -> resolved (ended ())
             in
             listen ()
         | Some _ | None -> resolved (ended ()));
      shimmed shim
