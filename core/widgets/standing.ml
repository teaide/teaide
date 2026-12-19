type place = { config : string option; path : string option; source : string option; dropped : string list }
type hosting = Hosted_here | Not_hosted
type presence = Present | Absent
type recovery = Recoverable [@name "recoverable"] | Unrecoverable [@name "unrecoverable"] [@@deriving to_json] [@@compact_variants]
type here = { config : Config_folder.t; project : string; present : string -> presence }

type t =
  | Here
  | Gone of { path : string; recovery : recovery }
  | Elsewhere of { path : string; recovery : recovery }
  | Dropped

let of_place (here : here) ~name hosting (place : place) =
  let mine = Config_folder.id here.config in
  let path = Option.value place.path ~default:(List.fold_left Filename.concat here.project [ "widgets"; name ^ ".elm" ]) in
  let kept = Option.fold ~none:Unrecoverable ~some:(fun _ -> Recoverable) place.source in
  let elsewhere () = Elsewhere { path; recovery = (match (kept, here.present path) with Recoverable, _ | Unrecoverable, Present -> Recoverable | Unrecoverable, Absent -> Unrecoverable) } in
  match (List.find_opt (String.equal mine) place.dropped, hosting, place.config) with
  | Some _, _, _ -> Dropped
  | None, Hosted_here, _ -> Here
  | None, Not_hosted, Some config when config <> mine -> elsewhere ()
  | None, Not_hosted, Some _ -> Gone { path; recovery = kept }
  | None, Not_hosted, None when String.starts_with ~prefix:(here.project ^ "/") path -> Gone { path; recovery = kept }
  | None, Not_hosted, None -> elsewhere ()
