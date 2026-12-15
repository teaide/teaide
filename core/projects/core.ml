type t = { port : int; token : string }
type route = Here | There of t

module Wire = struct
  open Jsonkit.Primitives

  type project = { port : int; token : string } [@@deriving of_json]
  type opened = { project : project } [@@deriving of_json]
end

let of_daemon answer =
  match Derived.read Wire.opened_of_json answer with
  | Ok { project = { port; token } } when port > 0 && token <> "" -> Some { port; token }
  | Ok _ | Error _ -> None
