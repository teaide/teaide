open Jsonkit.Primitives
open Derived.Lenient

type t = { server : string; tool : string; arguments : Derived.Foreign.t option }
type answer = Allowed | Declined
type folder = Trusted | Untrusted | Strangers
type reach = Kept_off | Theirs of { folder : folder; asked : t -> answer Lwt.t }

let ours = "teaide"

let wire_name { server; tool; arguments = _ } =
  let plain = Re.replace_string (Re.compile (Re.Perl.re "[^A-Za-z0-9_-]")) ~by:"_" in
  Printf.sprintf "mcp__%s__%s" (plain server) (plain tool)

let of_wire_name ~arguments name =
  Option.map
    (fun found -> { server = Re.Group.get found 1; tool = Re.Group.get found 2; arguments })
    (Re.exec_opt (Re.compile (Re.Perl.re "^mcp__(.+?)__(.+)$")) name)

let given t =
  Option.bind t.arguments (fun (Derived.Foreign.Foreign given) ->
      match Derived.Object.fields given with Some [] -> None | Some (_ :: _) | None -> Some (Yojson.Basic.to_string given))

type words = { text : string option [@option] } [@@deriving of_json]

let said content =
  match Derived.Foreign.read string_of_json content with
  | Ok text -> text
  | Error _ ->
      Result.fold
        ~error:(fun _ -> "")
        ~ok:(fun pieces -> String.concat "\n" (List.filter_map (fun piece -> piece.text) pieces))
        (Derived.Foreign.read (list_of_json words_of_json) content)
