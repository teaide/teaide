type client = Four of Ipaddr.V4.t | Six of Ipaddr.V6.Prefix.t | Unaddressed [@@deriving ord]
type kind = Starting | Asking [@@deriving ord]

(** A bucket's owner: one client, or every client the table has no room for. *)
type whom = Own of client | Crowd [@@deriving ord]

module Buckets = Map.Make (struct
  type t = kind * whom [@@deriving ord]
end)

type limits = { starting : Limit.budget; asking : Limit.budget; clients : int }
type verdict = Admitted | Refused of { retry_after : Duration.t }
type t = { limits : limits; buckets : Limit.t Buckets.t }

let empty limits = { limits; buckets = Buckets.empty }

let client ~peer ~forwarded =
  let address text =
    Option.fold ~none:Unaddressed
      ~some:(fun address ->
        Option.fold ~none:(Six (Ipaddr.V6.Prefix.prefix (Ipaddr.V6.Prefix.make 64 (Ipaddr.to_v6 address)))) ~some:(fun four -> Four four) (Ipaddr.to_v4 address))
      (Result.to_option (Ipaddr.of_string (String.trim text)))
  in
  let host = Option.fold ~none:peer ~some:(fun colon -> String.sub peer 0 colon) (String.rindex_opt peer ':') in
  match (address host, forwarded) with
  | Four four, Some header when Ipaddr.V4.compare four Ipaddr.V4.localhost = 0 ->
      address (List.fold_left (fun _ hop -> hop) header (String.split_on_char ',' header))
  | peer, (Some _ | None) -> peer

let tracked t = Buckets.fold (fun (_, whom) _ count -> match whom with Own _ -> count + 1 | Crowd -> count) t.buckets 0

let take t ~now client kind =
  let budget kind = match kind with Starting -> t.limits.starting | Asking -> t.limits.asking in
  let spend t key bucket =
    match Limit.take (budget kind) bucket ~now ~cost:1. with
    | Taken bucket -> ({ t with buckets = Buckets.add key bucket t.buckets }, Admitted)
    | Short { retry_after } -> (t, Refused { retry_after })
  in
  let fresh = Limit.full (budget kind) ~now in
  match Buckets.find_opt (kind, Own client) t.buckets with
  | Some bucket -> spend t (kind, Own client) bucket
  | None -> (
      let t =
        match tracked t < t.limits.clients with
        | true -> t
        | false -> { t with buckets = Buckets.filter_map (fun (kind, _) bucket -> Limit.drawn (budget kind) bucket ~now) t.buckets }
      in
      match tracked t < t.limits.clients with
      | true -> spend t (kind, Own client) fresh
      | false -> spend t (kind, Crowd) (Option.value (Buckets.find_opt (kind, Crowd) t.buckets) ~default:fresh))
