module Page = Cloud_wire.Ident.Make (struct
  let prefix = "in_"
end)

module Pages = Map.Make (String)

type sent = { state : string; nonce : string; pkce : Openid.Pkce.t }
type step = Shown | Sent of sent | Signed of Cloud_wire.Sign_in.answer | Failed of string
type pending = { page : Page.t; code : Cloud_wire.User_code.t; way : Cloud_wire.Pending.way; hint : Cloud_wire.Email.t option; back : Cloud_wire.Pending.back; step : step; until : float }
type entry = { pending : pending; poll : string }
type t = { pages : entry Pages.t; most : int }

let empty ~most = { pages = Pages.empty; most = max 1 most }
let digest secret = Digestif.SHA256.(to_raw_string (digest_string secret))

let start t ~now ~random ?(back = Cloud_wire.Pending.Core) ?hint way =
  let alive = Pages.filter (fun _ entry -> entry.pending.until > now) t.pages in
  match Pages.cardinal alive < t.most with
  | false ->
      let oldest = Pages.fold (fun _ entry soonest -> Float.min entry.pending.until soonest) alive (now +. Cloud_wire.Pending.lifetime) in
      Error (`Problem (Cloud_wire.Problem.Sign_ins_full { retry_after = oldest -. now }))
  | true ->
      let page = Page.fresh random and poll = Cloud_wire.Pending.Poll.fresh random in
      let pending = { page; code = Cloud_wire.User_code.fresh random; way; hint; back; step = Shown; until = now +. Cloud_wire.Pending.lifetime } in
      Ok ({ t with pages = Pages.add (Page.to_string page) { pending; poll = digest (Cloud_wire.Pending.Poll.secret poll) } alive }, pending, poll)

let held t = List.map (fun (_, entry) -> entry.pending) (Pages.bindings t.pages)

let found t ~now page =
  match Pages.find_opt (Page.to_string page) t.pages with
  | None -> Error (`Problem Cloud_wire.Problem.Sign_in_unknown)
  | Some entry when entry.pending.until <= now -> Error (`Problem Cloud_wire.Problem.Sign_in_expired)
  | Some entry -> Ok entry

let shown t ~now page = Result.map (fun entry -> entry.pending) (found t ~now page)

let send t ~now ~random page =
  Result.bind (found t ~now page) (fun entry ->
      match entry.pending.step with
      | Signed _ | Failed _ -> Error (`Problem Cloud_wire.Problem.Sign_in_unknown)
      | Shown | Sent _ ->
          let fresh () = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq (random 16)))) in
          let sent = { state = fresh (); nonce = fresh (); pkce = Openid.Pkce.fresh random } in
          let pending = { entry.pending with step = Sent sent } in
          Ok ({ t with pages = Pages.add (Page.to_string page) { entry with pending } t.pages }, pending, sent))

let returned t ~now ~state =
  match Pages.to_seq t.pages |> Seq.find_map (fun (_, entry) -> match entry.pending.step with Sent sent when Eqaf.equal sent.state state -> Some (entry, sent) | _ -> None) with
  | None -> Error (`Problem Cloud_wire.Problem.Sign_in_unknown)
  | Some (entry, _) when entry.pending.until <= now -> Error (`Problem Cloud_wire.Problem.Sign_in_expired)
  | Some (entry, sent) ->
      let pending = { entry.pending with step = Shown } in
      Ok ({ t with pages = Pages.add (Page.to_string entry.pending.page) { entry with pending } t.pages }, entry.pending, sent)

let settle t page step = { t with pages = Pages.update (Page.to_string page) (Option.map (fun entry -> { entry with pending = { entry.pending with step } })) t.pages }

let poll t ~now poll =
  let wanted = digest (Cloud_wire.Pending.Poll.secret poll) in
  match Pages.to_seq t.pages |> Seq.find_map (fun (key, entry) -> match Eqaf.equal entry.poll wanted with true -> Some (key, entry) | false -> None) with
  | None -> (t, Error (`Problem Cloud_wire.Problem.Sign_in_unknown))
  | Some (key, entry) when entry.pending.until <= now -> ({ t with pages = Pages.remove key t.pages }, Error (`Problem Cloud_wire.Problem.Sign_in_expired))
  | Some (key, { pending = { step = Signed answer; _ }; _ }) -> ({ t with pages = Pages.remove key t.pages }, Ok (Cloud_wire.Pending.Signed answer))
  | Some (key, { pending = { step = Failed report; _ }; _ }) -> ({ t with pages = Pages.remove key t.pages }, Error (`Problem (Cloud_wire.Problem.Sign_in_failed report)))
  | Some (_, { pending = { step = Shown | Sent _; _ }; _ }) -> (t, Ok Cloud_wire.Pending.Waiting)

let cancel t poll =
  let wanted = digest (Cloud_wire.Pending.Poll.secret poll) in
  { t with pages = Pages.filter (fun _ entry -> not (Eqaf.equal entry.poll wanted)) t.pages }
