open Jsonkit.Primitives

module Poll = struct
  type t = string

  let prefix = "poll."
  let fresh random = random 32
  let secret t = t
  let to_string t = prefix ^ Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet t

  let of_string text =
    match String.starts_with ~prefix text with
    | false -> None
    | true ->
        Option.bind
          (Result.to_option
             (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet (String.sub text (String.length prefix) (String.length text - String.length prefix))))
          (fun secret -> match String.length secret with 32 -> Some secret | _ -> None)
end

type way = With of Provider.t | At_work of Email.t
type started = { code : User_code.t; page : string; poll : Poll.t; left : int }
type polled = Waiting | Signed of Sign_in.answer
type at_work = Sso_offered | No_sso
type local = Local_offered | No_local
type offer = { providers : Provider.t list; at_work : at_work; local : local }

let lifetime = 900.

(** Where the browser goes once a sign-in is done: the page that says to return to TeaIDE, or the phone app. *)
type back = Core [@name "core"] | App [@name "app"] [@@deriving json] [@@compact_variants]

type way_wire = {
  provider : string option; [@option] [@drop_default]
  email : string option; [@option] [@drop_default]
  back : back option; [@option] [@drop_default]
}
[@@deriving json]
type started_wire = { code : string; page : string; poll : string; left : int } [@@deriving json]
type poll_wire = { poll : string } [@@deriving json]
(** Where a polled sign-in stands. *)
type state = Waiting_state [@name "waiting"] | Signed_state [@name "signed"] [@@deriving json] [@@compact_variants]

type polled_wire = { state : state; signed : Derived.Foreign.t option [@option] [@drop_default] } [@@deriving json]

(** Whether a server offers a way of signing in. *)
type offered = Offered [@name "offered"] | Not_offered [@name "none"] [@@deriving json] [@@compact_variants]

type offer_wire = { providers : string list; sso : offered; local : offered } [@@deriving json]

let read reader ~at ~expected json = Result.map_error (fun (`Derived _) -> `Cloud_wire { Decode.at; expected }) (Derived.read reader json)
let refused ~at ~expected = Error (`Cloud_wire { Decode.at; expected })

let way_wire way back =
  (way_wire_to_json
     (match way with
     | With provider -> { provider = Some (Provider.to_string provider); email = None; back }
     | At_work email -> { provider = None; email = Some (Email.to_string email); back })
    :> Yojson.Safe.t)

let way_to_json way = way_wire way None
let started_way_to_json (way, back) = way_wire way (Some back)

let started_way_of_json json =
  Result.bind (read way_wire_of_json ~at:"way" ~expected:"a provider or an email" json) (fun (wire : way_wire) ->
      let back = Option.value wire.back ~default:Core in
      match wire with
      | { provider = Some word; email = None; _ } ->
          Option.fold ~none:(refused ~at:"provider" ~expected:"github, google, microsoft or apple") ~some:(fun provider -> Ok (With provider, back)) (Provider.of_string word)
      | { provider = None; email = Some text; _ } ->
          Option.fold ~none:(refused ~at:"email" ~expected:"an email address") ~some:(fun email -> Ok (At_work email, back)) (Email.of_string text)
      | { provider = Some _; email = Some _; _ } | { provider = None; email = None; _ } -> refused ~at:"way" ~expected:"a provider or an email, one of them")

let way_of_json json = Result.map fst (started_way_of_json json)

let started_to_json ({ code; page; poll; left } : started) = (started_wire_to_json { code = User_code.to_string code; page; poll = Poll.to_string poll; left } :> Yojson.Safe.t)

let started_of_json json =
  Result.bind (read started_wire_of_json ~at:"started" ~expected:"a started sign-in" json) (fun (wire : started_wire) ->
      match (User_code.of_string wire.code, Poll.of_string wire.poll) with
      | Some code, Some poll -> Ok ({ code; page = wire.page; poll; left = wire.left } : started)
      | None, _ -> refused ~at:"code" ~expected:"XXXX-XXXX in Crockford's base32"
      | _, None -> refused ~at:"poll" ~expected:"a poll secret")

let poll_to_json poll = (poll_wire_to_json { poll = Poll.to_string poll } :> Yojson.Safe.t)

let poll_of_json json =
  Result.bind (read poll_wire_of_json ~at:"poll" ~expected:"a poll secret" json) (fun (wire : poll_wire) ->
      Option.fold ~none:(refused ~at:"poll" ~expected:"a poll secret") ~some:Result.ok (Poll.of_string wire.poll))

let polled_to_json polled =
  (polled_wire_to_json
     (match polled with
     | Waiting -> { state = Waiting_state; signed = None }
     | Signed answer -> { state = Signed_state; signed = Some (Derived.Foreign.taken (Sign_in.answer_to_json answer)) })
    :> Yojson.Safe.t)

let polled_of_json json =
  Result.bind (read polled_wire_of_json ~at:"state" ~expected:"waiting or signed" json) (function
    | { state = Waiting_state; signed = None } -> Ok Waiting
    | { state = Signed_state; signed = Some answer } -> Result.map (fun answer -> Signed answer) (Sign_in.answer_of_json (Derived.Foreign.given answer))
    | { state = Waiting_state; signed = Some _ } | { state = Signed_state; signed = None } -> refused ~at:"state" ~expected:"waiting, or signed with its answer")

let offer_to_json ({ providers; at_work; local } : offer) =
  (offer_wire_to_json
     {
       providers = List.map Provider.to_string providers;
       sso = (match at_work with Sso_offered -> Offered | No_sso -> Not_offered);
       local = (match local with Local_offered -> Offered | No_local -> Not_offered);
     }
    :> Yojson.Safe.t)

let offer_of_json json =
  Result.bind (read offer_wire_of_json ~at:"providers" ~expected:"the ways a server offers" json) (fun (wire : offer_wire) ->
      let providers = List.filter_map Provider.of_string wire.providers in
      Ok
        {
          providers = List.filter (fun provider -> List.mem provider providers) Provider.all;
          at_work = (match wire.sso with Offered -> Sso_offered | Not_offered -> No_sso);
          local = (match wire.local with Offered -> Local_offered | Not_offered -> No_local);
        })
