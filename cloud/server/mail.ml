type voucher = Workspace | Tenant of string | Own_sign_in | Nobody
type t = { email : Cloud_wire.Email.t; voucher : voucher }

(** The word a voucher is kept as. *)
type word = Workspace_word [@name "workspace"] | Tenant_word [@name "tenant"] | Own_sign_in_word [@name "sso"] | Nobody_word [@name "nobody"]
[@@deriving json] [@@compact_variants]

let voucher_to_parts voucher =
  let word, tenant =
    match voucher with Workspace -> (Workspace_word, None) | Tenant tenant -> (Tenant_word, Some tenant) | Own_sign_in -> (Own_sign_in_word, None) | Nobody -> (Nobody_word, None)
  in
  (Derived.Word.said word_to_json word, tenant)

let voucher_of_parts (word, tenant) =
  Option.bind (Derived.Word.read word_of_json word) (function
    | Workspace_word -> Some Workspace
    | Tenant_word -> Option.map (fun tenant -> Tenant tenant) tenant
    | Own_sign_in_word -> Some Own_sign_in
    | Nobody_word -> Some Nobody)

module Work = struct
  type t = Cloud_wire.Email.t

  let at domain ~tenant mail =
    match (Cloud_wire.Domain.equal domain (Cloud_wire.Email.domain mail.email), mail.voucher) with
    | true, (Workspace | Own_sign_in) -> Some mail.email
    | true, Tenant theirs when Option.equal String.equal (Some theirs) tenant -> Some mail.email
    | true, (Tenant _ | Nobody) | false, _ -> None

  let email t = t
end
