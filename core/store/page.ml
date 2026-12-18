open Jsonkit.Primitives

module Tone = struct
  type t = Green [@name "green"] | Red [@name "red"] | Blue [@name "blue"] | Purple [@name "purple"] | Gray [@name "gray"]
  [@@deriving json] [@@compact_variants]
end

(** The page as store.json and the index write it: every choice a key that may be left out. *)
module Wire = struct
  type row = {
    tone : Tone.t;
    title : string;
    under : string option; [@option] [@drop_default]
    pill : string option; [@option] [@drop_default]
    note : string option; [@option] [@drop_default]
  }
  [@@deriving json] [@@disallow_extra_fields]

  type screen = { caption : string; rows : row list } [@@deriving json] [@@disallow_extra_fields]
  type reach = Reads [@name "reads"] | Writes [@name "writes"] [@@deriving json] [@@compact_variants]

  type ask = { ask : string; reach : reach; from : string option [@option] [@drop_default] }
  [@@deriving json] [@@disallow_extra_fields]

  type fact = { title : string; says : string } [@@deriving json] [@@disallow_extra_fields]
  type field = { secret : string; label : string; placeholder : string } [@@deriving json] [@@disallow_extra_fields]
  type token = { site : string; link : string; placeholder : string } [@@deriving json] [@@disallow_extra_fields]

  type connect = {
    token : token option; [@option] [@drop_default]
    fields : field list option; [@option] [@drop_default]
    own : string option; [@option] [@drop_default]
  }
  [@@deriving json] [@@disallow_extra_fields]

  type t = {
    promise : string;
    by : string;
    screens : screen list;
    asks : ask list;
    facts : fact list;
    reach : string list;
    feeds : string option; [@option] [@drop_default]
    connect : connect option; [@option] [@drop_default]
  }
  [@@deriving json] [@@disallow_extra_fields]
end

module Row = struct
  type right = Pill of string | Note of string | Bare
  type t = { tone : Tone.t; title : string; under : string option; right : right }

  let wire (row : t) : Wire.row =
    {
      tone = row.tone;
      title = row.title;
      under = row.under;
      pill = (match row.right with Pill pill -> Some pill | Note _ | Bare -> None);
      note = (match row.right with Note note -> Some note | Pill _ | Bare -> None);
    }

  let of_wire (row : Wire.row) =
    match (row.pill, row.note) with
    | Some _, Some _ -> Error (`Page ("the row " ^ row.title ^ " has both a pill and a note"))
    | pill, note ->
        Ok
          {
            tone = row.tone;
            title = row.title;
            under = row.under;
            right = Option.fold ~none:(Option.fold ~none:Bare ~some:(fun note -> Note note) note) ~some:(fun pill -> Pill pill) pill;
          }

  let of_json json = Result.fold ~ok:Fun.id ~error:(fun (`Page why) -> Jsonkit.of_json_error ~json why) (of_wire (Wire.row_of_json json))
  let to_json row = Wire.row_to_json (wire row)
end

type screen = { caption : string; rows : Row.t list }
type reach = Reads | Reads_from of string | Writes
type ask = { ask : string; reach : reach }
type fact = { title : string; says : string }
type field = { secret : string; label : string; placeholder : string }
type connect = Token of { site : string; link : string; placeholder : string } | Fields of field * field list | Own_sign_in of string
type 'a three = 'a * 'a * 'a

type t = {
  promise : string;
  by : string;
  screens : screen list;
  asks : ask three;
  facts : fact three;
  reach : string list;
  feeds : string option;
  connect : connect option;
}

let ( let* ) = Result.bind

let refined (wire : Wire.t) =
  let three what = function [ a; b; c ] -> Ok (a, b, c) | items -> Error (`Page (what ^ " must be three, not " ^ string_of_int (List.length items))) in
  let every read items = List.fold_right (fun item rest -> let* rest = rest in Result.map (fun item -> item :: rest) (read item)) items (Ok []) in
  let words what text = if String.trim text = "" then Error (`Page (what ^ " is empty")) else Ok text in
  let ask (ask : Wire.ask) =
    let* words = words "an ask" ask.ask in
    match (ask.reach, ask.from) with
    | Reads, None -> Ok { ask = words; reach = Reads }
    | Reads, Some from -> Ok { ask = words; reach = Reads_from from }
    | Writes, None -> Ok { ask = words; reach = Writes }
    | Writes, Some _ -> Error (`Page ("the ask " ^ words ^ " writes, so it reads from nothing in particular"))
  in
  let fact (fact : Wire.fact) = Result.map (fun says -> { title = fact.title; says }) (words "a fact" fact.says) in
  let field (field : Wire.field) = { secret = field.secret; label = field.label; placeholder = field.placeholder } in
  let connect (connect : Wire.connect) =
    match (connect.token, connect.fields, connect.own) with
    | Some { site; link; placeholder }, None, None ->
        if String.starts_with ~prefix:"https://" link then Ok (Token { site; link; placeholder }) else Error (`Page "a token's link must be an https address")
    | None, Some (first :: rest), None -> Ok (Fields (field first, List.map field rest))
    | None, None, Some how -> Result.map (fun how -> Own_sign_in how) (words "connect.own" how)
    | _ -> Error (`Page "connect names exactly one of token, fields (at least one) or own")
  in
  let* promise = words "the promise" wire.promise in
  let* by = words "by" wire.by in
  let* screens =
    every (fun (screen : Wire.screen) -> Result.map (fun rows -> { caption = screen.caption; rows }) (every Row.of_wire screen.rows)) wire.screens
  in
  let* asks = Result.bind (every ask wire.asks) (three "asks") in
  let* facts = Result.bind (every fact wire.facts) (three "facts") in
  let* connect = Option.fold ~none:(Ok None) ~some:(fun given -> Result.map Option.some (connect given)) wire.connect in
  let* feeds = Option.fold ~none:(Ok None) ~some:(fun feeds -> Result.map Option.some (words "feeds" feeds)) wire.feeds in
  Ok { promise; by; screens; asks; facts; reach = wire.reach; feeds; connect }

let wire t : Wire.t =
  let a, b, c = t.asks and d, e, f = t.facts in
  let ask { ask; reach } : Wire.ask =
    match reach with
    | Reads -> { ask; reach = Reads; from = None }
    | Reads_from from -> { ask; reach = Reads; from = Some from }
    | Writes -> { ask; reach = Writes; from = None }
  in
  let fact ({ title; says } : fact) : Wire.fact = { title; says } in
  let field ({ secret; label; placeholder } : field) : Wire.field = { secret; label; placeholder } in
  {
    promise = t.promise;
    by = t.by;
    screens = List.map (fun screen : Wire.screen -> { caption = screen.caption; rows = List.map Row.wire screen.rows }) t.screens;
    asks = List.map ask [ a; b; c ];
    facts = List.map fact [ d; e; f ];
    reach = t.reach;
    feeds = t.feeds;
    connect =
      Option.map
        (function
          | Token { site; link; placeholder } -> ({ token = Some { site; link; placeholder }; fields = None; own = None } : Wire.connect)
          | Fields (first, rest) -> { token = None; fields = Some (List.map field (first :: rest)); own = None }
          | Own_sign_in how -> { token = None; fields = None; own = Some how })
        t.connect;
  }

let read json =
  match Derived.read Wire.of_json json with
  | Error (`Derived _) -> Error (`Page "it is not a page: promise, by, screens, asks, facts and reach, with nothing else")
  | Ok wire -> refined wire

let of_json json = Result.fold ~ok:Fun.id ~error:(fun (`Page why) -> Jsonkit.of_json_error ~json why) (read (json :> Yojson.Safe.t))
let to_json t = Wire.to_json (wire t)
