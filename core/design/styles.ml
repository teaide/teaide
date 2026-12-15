type element = { key : string; where : string; text : string; box : box; styles : (string * string) list }
and box = { x : float; y : float; width : float; height : float }

type t = element list
type changed = { element : element; moved : box option; restyled : (string * (string * string)) list }
type diff = { changed : changed list; added : element list; removed : element list }

let make elements = List.fold_left (fun kept element -> if List.exists (fun (seen : element) -> seen.key = element.key) kept then kept else kept @ [ element ]) [] elements
let elements t = t

(** What the styles script answers and what a diff of two captures says, as JSON. *)
module Wire = struct
  open Jsonkit.Primitives

  (** Each field read only when it has its type. *)
  module Read = struct
    open Derived.Lenient

    type box = { x : float option; [@option] y : float option; [@option] width : float option; [@option] height : float option [@option] } [@@deriving of_json]

    type element = {
      key : string option; [@option]
      where : string option; [@option]
      text : string option; [@option]
      box : box option; [@option]
      styles : Derived.Foreign.t Derived.Keyed.t option; [@option]
    }
    [@@deriving of_json]

    type t = { elements : element list option [@option] } [@@deriving of_json]
  end

  type moved = { x : float; y : float; width : float; height : float } [@@deriving to_json]
  type named = { where : string; text : string } [@@deriving to_json]
  type change = { where : string; text : string; moved : moved option; [@option] [@drop_default] styles : string list Derived.Keyed.t } [@@deriving to_json]
  type counts = { changed : int; added : int; removed : int } [@@deriving to_json]
  type t = { changed : change list; added : named list; removed : named list; counts : counts } [@@deriving to_json]
end

let of_json json =
  let read = Result.value ~default:{ Wire.Read.elements = None } (Derived.read Wire.Read.of_json json) in
  let number value = Option.value ~default:0. value in
  make
    (List.filter_map
       (fun (item : Wire.Read.element) ->
         match Option.value ~default:"" item.key with
         | "" -> None
         | key ->
             let box = Option.value ~default:{ Wire.Read.x = None; y = None; width = None; height = None } item.box in
             Some
               {
                 key;
                 where = Option.value ~default:"" item.where;
                 text = Option.value ~default:"" item.text;
                 box = { x = number box.x; y = number box.y; width = number box.width; height = number box.height };
                 styles =
                   Option.fold ~none:[]
                     ~some:(fun (Derived.Keyed.Keyed pairs) ->
                       List.filter_map
                         (fun (name, value) -> Option.map (fun value -> (name, value)) (Result.to_option (Derived.Foreign.read Jsonkit.Primitives.string_of_json value)))
                         pairs)
                     item.styles;
               })
       (Option.value ~default:[] read.elements))

let diff ~before ~after =
  let found key = List.find_opt (fun (element : element) -> element.key = key) in
  let changed =
    List.filter_map
      (fun (now : element) ->
        Option.bind (found now.key before) (fun (was : element) ->
            let delta = { x = now.box.x -. was.box.x; y = now.box.y -. was.box.y; width = now.box.width -. was.box.width; height = now.box.height -. was.box.height } in
            let moved = if List.exists (fun d -> Float.abs d > 0.5) [ delta.x; delta.y; delta.width; delta.height ] then Some delta else None in
            let names = List.sort_uniq compare (List.map fst was.styles @ List.map fst now.styles) in
            let value styles name = Option.value ~default:"" (List.assoc_opt name styles) in
            let restyled =
              List.filter_map
                (fun name -> match (value was.styles name, value now.styles name) with old, fresh when old = fresh -> None | old, fresh -> Some (name, (old, fresh)))
                names
            in
            match (moved, restyled) with None, [] -> None | _ -> Some { element = now; moved; restyled }))
      after
  in
  {
    changed;
    added = List.filter (fun (element : element) -> Option.is_none (found element.key before)) after;
    removed = List.filter (fun (element : element) -> Option.is_none (found element.key after)) before;
  }

let diff_json diff =
  let rounded value = Float.round (value *. 10.) /. 10. in
  let first n items = List.filteri (fun at _ -> at < n) items in
  let named (element : element) : Wire.named = { where = element.where; text = element.text } in
  (Wire.to_json
     {
       changed =
         List.map
           (fun change : Wire.change ->
             {
               where = change.element.where;
               text = change.element.text;
               moved = Option.map (fun (moved : box) : Wire.moved -> { x = rounded moved.x; y = rounded moved.y; width = rounded moved.width; height = rounded moved.height }) change.moved;
               styles = Keyed (List.map (fun (name, (old, fresh)) -> (name, [ old; fresh ])) change.restyled);
             })
           (first 40 diff.changed);
       added = List.map named (first 20 diff.added);
       removed = List.map named (first 20 diff.removed);
       counts = { changed = List.length diff.changed; added = List.length diff.added; removed = List.length diff.removed };
     }
    :> Yojson.Safe.t)

let at t ~x ~y =
  let depth (element : element) = List.length (String.split_on_char '/' element.key) in
  let inside (element : element) = x >= element.box.x && x <= element.box.x +. element.box.width && y >= element.box.y && y <= element.box.y +. element.box.height in
  Option.map
    (fun (deepest : element) ->
      let ancestors =
        List.filter (fun (element : element) -> element.key = deepest.key || String.starts_with ~prefix:(element.key ^ "/") deepest.key) t
        |> List.sort (fun a b -> compare (depth b) (depth a))
      in
      { Critic.where = deepest.where; chain = List.filteri (fun index _ -> index < 6) (List.map (fun (element : element) -> element.where) ancestors) })
    (List.fold_left
       (fun found (element : element) ->
         match (inside element, found) with
         | false, _ -> found
         | true, Some (kept : element) when depth kept >= depth element -> found
         | true, (Some _ | None) -> Some element)
       None t)
