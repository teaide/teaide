type chat = Not_in_chats | In_chats of { section : Apps.App.Chat.t; bar : Chat_api.Bar.t }
type t = { grants : Handler.Ceiling.grant list; chat : chat; people : Apps.App.people; devices : Apps.App.devices; account : Apps.App.account }
type standing = Granted | Withheld
type missing = { imported : string; right : string }

let needed devices sources =
  let imported =
    List.concat_map
      (fun source ->
        List.filter_map
          (fun line -> match String.split_on_char ' ' (String.trim line) with "import" :: module_name :: _ -> Some module_name | _ -> None)
          (String.split_on_char '\n' source))
      sources
  in
  List.filter_map
    (function
      | Device.Hosted hosted when List.mem hosted.name imported ->
          let reaching = List.find_map (function _, Value.Egress _ -> Some (Handler.Ceiling.Hosts []) | _ -> None) hosted.calls in
          Some (hosted.name, List.map (fun (call, _) -> Handler.Ceiling.Call call) hosted.calls @ Option.to_list reaching)
      | Device.Api api when List.mem (Api.name api) imported -> Some (Api.name api, [ Handler.Ceiling.Module { name = "api." ^ Api.name api; access = Acts } ])
      | Device.Fetch when List.mem "Fetch" imported -> Some ("Fetch", [ Handler.Ceiling.Hosts [] ])
      | Device.Hosted _ | Api _ | Fetch | Model | Held_model | Person | Held_person | Held_fetch | Catalog -> None)
    devices

let declared devices sources =
  let sectioned = Apps.App.sectioned Invite_people Reach_devices Sign_in_account in
  {
    grants =
      Handler.Ceiling.Module { name = "listen"; access = Reads }
      :: List.filter (fun grant -> not (List.mem grant sectioned)) (List.concat_map snd (needed devices sources));
    chat = Not_in_chats;
    people = No_people;
    devices = No_devices;
    account = No_account;
  }

let within rights standing devices sources =
  let pure call = Handler.class_of devices (Value.Call { name = call; argument = V_unit }) = Value.Pure in
  let under prefix name = String.equal prefix name || String.starts_with ~prefix:(prefix ^ ".") name in
  let least (a : Handler.Ceiling.access) (b : Handler.Ceiling.access) : Handler.Ceiling.access = match (a, b) with Acts, Acts -> Acts | _ -> Reads in
  let meet (a : Handler.Ceiling.grant) (b : Handler.Ceiling.grant) : Handler.Ceiling.grant option =
    match (a, b) with
    | Call x, Call y when String.equal x y -> Some (Call x)
    | Call call, Module { name; access } | Module { name; access }, Call call ->
        if String.starts_with ~prefix:(name ^ ".") call && (access = Acts || pure call) then Some (Call call) else None
    | Module m, Module n when under m.name n.name -> Some (Module { name = n.name; access = least m.access n.access })
    | Module m, Module n when under n.name m.name -> Some (Module { name = m.name; access = least m.access n.access })
    | Files x, Files y -> Some (Files (least x y))
    | Commands, Commands -> Some Commands
    | Hosts _, Hosts granted -> Some (Hosts granted)
    | (Call _ | Module _ | Files _ | Commands | Hosts _), _ -> None
  in
  let asked = Apps.App.grants rights in
  let held =
    match standing with
    | Granted -> asked
    | Withheld ->
        List.filter_map
          (fun (grant : Handler.Ceiling.grant) ->
            match grant with
            | Module { name; _ } -> Some (Handler.Ceiling.Module { name; access = Reads })
            | Call call when pure call -> Some grant
            | Call _ | Commands | Hosts _ -> None
            | Files _ -> Some (Files Reads))
          asked
  in
  let met wanted granted = List.concat_map (fun want -> List.filter_map (meet want) granted) wanted in
  let imports = needed devices sources in
  let people : Apps.App.people =
    match (standing, rights.people) with Withheld, Invite_people -> See_people | (Granted | Withheld), people -> people
  in
  let devices : Apps.App.devices =
    match (standing, rights.devices) with Withheld, (Pair_devices | Reach_devices) -> See_devices | (Granted | Withheld), devices -> devices
  in
  let account : Apps.App.account =
    match (standing, rights.account) with Withheld, Sign_in_account -> See_account | (Granted | Withheld), account -> account
  in
  let sectioned module_name =
    match (module_name, people, devices, account) with
    | "People", (See_people | Invite_people), _, _ | "Phone", _, (See_devices | Pair_devices | Reach_devices), _ | "Cloud", _, _, (See_account | Sign_in_account) -> `Granted
    | _ -> `Ungranted
  in
  Option.fold
    ~none:
      (Ok
         {
           grants =
             Handler.Ceiling.Call "listen.chat" :: Handler.Ceiling.Call "listen.chat.opened" :: Handler.Ceiling.Module { name = "listen.bar"; access = Reads }
             :: Handler.Ceiling.Module { name = "listen.audio"; access = Reads } :: Handler.Ceiling.Call "listen.clip.changed"
             :: List.filter (fun grant -> List.mem grant held) (Apps.App.sectioned people devices account)
             @ met (Handler.Ceiling.Module { name = "listen"; access = Reads } :: List.concat_map snd imports) held;
           chat = Not_in_chats;
           people;
           devices;
           account;
         })
    ~some:(fun (imported, wanted) ->
      Error
        (`Manifest
          {
            imported;
            right =
              (match wanted with
              | _ when imported = "People" -> "\"people\": \"see\" (or \"invite\") in rights"
              | _ when imported = "Phone" -> "\"devices\": \"see\" (or \"pair\") in rights"
              | _ when imported = "Cloud" -> "\"account\": \"see\" (or \"sign-in\") in rights"
              | Handler.Ceiling.Call call :: _ -> Printf.sprintf "\"%s\": \"reads\" (or \"acts\") in rights.modules" (List.hd (String.split_on_char '.' call))
              | Module { name; _ } :: _ -> Printf.sprintf "\"%s\": \"acts\" in rights.modules" name
              | Hosts _ :: _ -> "\"network\": { \"hosts\": [ ... ] } in rights"
              | (Files _ | Commands) :: _ | [] -> "rights.modules");
          }))
    (List.find_opt (fun (imported, wanted) -> wanted <> [] && met wanted asked = [] && sectioned imported = `Ungranted) imports)

let into_chats chat t = { t with chat }
let chat t = t.chat
let people t = t.people
let devices t = t.devices
let account t = t.account

type feeds = Follows_feeds | No_feeds

let feeds t =
  match List.exists (function Handler.Ceiling.Module { name = "listen"; _ } -> true | Module _ | Call _ | Files _ | Commands | Hosts _ -> false) t.grants with
  | true -> Follows_feeds
  | false -> No_feeds
type audio = Records | No_audio

let audio t =
  match List.mem (Handler.Ceiling.Call "audio.record") t.grants with
  | true -> Records
  | false -> No_audio

let requesting_host t url =
  let open Capability.Network.Host in
  match List.mem (Handler.Ceiling.Hosts []) t.grants, Tools.aimed ~hosts:[] url with
  | true, Error (`Not_granted requested) ->
      Option.bind (of_string requested) (fun host ->
          let named = to_string host in
          Option.map
            (fun _ -> (host, { t with grants = Handler.Ceiling.Hosts [ named ] :: t.grants }))
            (Result.to_option (Tools.aimed ~hosts:[ named ] url)))
  | _ -> None

let ceiled t devices handler = Handler.ceiled t.grants ~class_of:(Handler.class_of devices) handler
let hosts t = List.concat_map (function Handler.Ceiling.Hosts hosts -> hosts | Module _ | Call _ | Files _ | Commands -> []) t.grants
