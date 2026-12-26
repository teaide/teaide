open Jsonkit.Primitives

module Id = Ident.Make (struct
  let prefix = "co_"
end)

type rule = Unless_chosen [@name "unless_chosen"] | Only_company [@name "only_company"] [@@deriving json] [@@compact_variants]
type t = { id : Id.t; name : Name.t; domain : Domain.t; since : float; rule : rule }
type admin = You of Name.t | Person of Name.t | Awaited of Email.t
type seat = Admin of admin list | Colleague
type looked = Not_yet [@name "not_yet"] | Missing [@name "missing"] [@@deriving json] [@@compact_variants]

type standing =
  | Outside
  | Proving of { name : Name.t; email : Email.t; record : string; looked : looked }
  | Inside of { company : t; seat : seat }

type founding = { name : Name.t; email : Email.t }

let rule_to_string rule = Derived.Word.said rule_to_json rule
let rule_of_string word = Derived.Word.read rule_of_json word

(** What a listed admin is. *)
type admin_kind = You_kind [@name "you"] | Person_kind [@name "person"] | Awaited_kind [@name "awaited"] [@@deriving json] [@@compact_variants]

type admin_wire = { admin : admin_kind; called : string } [@@deriving json]

type company_wire = {
  id : string;
  name : string;
  domain : string;
  since : float;
  rule : rule;
  admins : admin_wire list option; [@option] [@drop_default]
}
[@@deriving json]

type proving_wire = { name : string; email : string; record : string; looked : looked } [@@deriving json]

(** Which standing a message carries. *)
type standing_kind = Outside_kind [@name "outside"] | Proving_kind [@name "proving"] | Inside_kind [@name "inside"] [@@deriving json] [@@compact_variants]

type standing_wire = {
  standing : standing_kind;
  proving : proving_wire option; [@option] [@drop_default]
  company : company_wire option; [@option] [@drop_default]
}
[@@deriving json]

type founding_wire = { name : string; email : string } [@@deriving to_json]
type ruled = { rule : rule } [@@deriving json]
type awaited = { email : string } [@@deriving to_json]

let refused at expected = `Cloud_wire { Decode.at; expected }
let read reader ~at ~expected json = Result.map_error (fun (`Derived _) -> refused at expected) (Derived.read reader json)
let named at text = Option.to_result ~none:(refused at "a name") (Name.of_string text)
let mailed at text = Option.to_result ~none:(refused at "an email address") (Email.of_string text)

let standing_to_json standing =
  (standing_wire_to_json
     (match standing with
     | Outside -> { standing = Outside_kind; proving = None; company = None }
     | Proving { name; email; record; looked } ->
         { standing = Proving_kind; proving = Some { name = Name.to_string name; email = Email.to_string email; record; looked }; company = None }
     | Inside { company; seat } ->
         let admins =
           match seat with
           | Colleague -> None
           | Admin admins ->
               Some
                 (List.map
                    (function
                      | You name -> { admin = You_kind; called = Name.to_string name }
                      | Person name -> { admin = Person_kind; called = Name.to_string name }
                      | Awaited email -> { admin = Awaited_kind; called = Email.to_string email })
                    admins)
         in
         {
           standing = Inside_kind;
           proving = None;
           company =
             Some
               {
                 id = Id.to_string company.id;
                 name = Name.to_string company.name;
                 domain = Domain.to_string company.domain;
                 since = company.since;
                 rule = company.rule;
                 admins;
               };
         })
    :> Yojson.Safe.t)

let standing_of_json json =
  let open Result.Syntax in
  let* wire = read standing_wire_of_json ~at:"standing" ~expected:"how an account stands with companies" json in
  match wire with
  | { standing = Outside_kind; _ } -> Ok Outside
  | { standing = Proving_kind; proving = Some { name; email; record; looked }; _ } ->
      let* name = named "name" name in
      let* email = mailed "email" email in
      Ok (Proving { name; email; record; looked })
  | { standing = Inside_kind; company = Some { id; name; domain; since; rule; admins }; _ } ->
      let* id = Option.to_result ~none:(refused "id" "a company's id") (Id.of_string id) in
      let* name = named "name" name in
      let* domain = Option.to_result ~none:(refused "domain" "a domain") (Domain.of_string domain) in
      let* seat =
        Option.fold admins ~none:(Ok Colleague) ~some:(fun admins ->
            Result.map
              (fun admins -> Admin admins)
              (List.fold_right
                 (fun { admin; called } rest ->
                   let* rest = rest in
                   Result.map
                     (fun admin -> admin :: rest)
                     (match admin with
                     | You_kind -> Result.map (fun name -> You name) (named "admins" called)
                     | Person_kind -> Result.map (fun name -> Person name) (named "admins" called)
                     | Awaited_kind -> Result.map (fun email -> Awaited email) (mailed "admins" called)))
                 admins (Ok [])))
      in
      Ok (Inside { company = { id; name; domain; since; rule }; seat })
  | { standing = Proving_kind; proving = None; _ } | { standing = Inside_kind; company = None; _ } -> Error (refused "standing" "a standing with what it carries")

let founding_to_json ({ name; email } : founding) = (founding_wire_to_json { name = Name.to_string name; email = Email.to_string email } :> Yojson.Safe.t)

let founding_of_json json =
  Result.bind (Name.of_json "name" json) (fun name -> Result.map (fun email -> ({ name; email } : founding)) (Email.of_json "email" json))

let rule_to_json rule = (ruled_to_json { rule } :> Yojson.Safe.t)
let rule_of_json json = Result.map (fun { rule } -> rule) (read ruled_of_json ~at:"rule" ~expected:"unless_chosen or only_company" json)
let admin_to_json email = (awaited_to_json { email = Email.to_string email } :> Yojson.Safe.t)
let admin_of_json json = Email.of_json "email" json
