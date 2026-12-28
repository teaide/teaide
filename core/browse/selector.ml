type node = { tag : string; id : string option; classes : string list; children : node list }
type path = int list

let rec find node = function [] -> Some node | index :: rest -> Option.bind (List.nth_opt node.children index) (fun child -> find child rest)

let tag_of node = String.lowercase_ascii node.tag
let nth parent index =
  Option.fold ~none:1
    ~some:(fun child -> 1 + List.length (List.filteri (fun at sibling -> at < index && tag_of sibling = tag_of child) parent.children))
    (List.nth_opt parent.children index)

let every root =
  let rec walk path position node = (path, position, node) :: List.concat (List.mapi (fun index child -> walk (path @ [ index ]) (nth node index, index + 1) child) node.children) in
  walk [] (1, 1) root

(** Which element children a step takes: all of its tag, or the one at a place among the siblings of its tag or of any. *)
type place = Anywhere | Of_type of int | Child of int

(** One step of a selector: [:root], or an optional tag with an optional id, classes and place. *)
type step = Root | Step of { tag : string option; id : string option; classes : string list; place : place }

let matches root text =
  let parse text =
    let step word =
      let n = String.length word in
      let rec stop at = if at < n && not (String.contains "#.:" word.[at]) then stop (at + 1) else at in
      let rec parts at tag id classes place =
        match at >= n with
        | true -> Some (Step { tag; id; classes = List.rev classes; place })
        | false -> (
            let finish = stop (at + 1) in
            let name = String.sub word (at + 1) (finish - at - 1) in
            match word.[at] with
            | '#' -> parts finish tag (Some name) classes place
            | '.' -> parts finish tag id (name :: classes) place
            | ':' ->
                let numbered (prefix, place) =
                  match String.starts_with ~prefix name && String.ends_with ~suffix:")" name with
                  | true -> Option.map place (int_of_string_opt (String.sub name (String.length prefix) (String.length name - String.length prefix - 1)))
                  | false -> None
                in
                Option.bind
                  (List.find_map numbered [ ("nth-of-type(", fun k -> Of_type k); ("nth-child(", fun k -> Child k) ])
                  (fun place -> parts finish tag id classes place)
            | _ -> None)
      in
      match word with
      | ":root" -> Some Root
      | _ -> ( match stop 0 with 0 -> parts 0 None None [] Anywhere | first -> parts first (Some (String.lowercase_ascii (String.sub word 0 first))) None [] Anywhere)
    in
    List.fold_right
      (fun word steps -> Option.bind steps (fun steps -> Option.map (fun one -> one :: steps) (step word)))
      (List.filter (fun word -> word <> "" && word <> ">") (String.split_on_char ' ' text))
      (Some []) in
  let fits step node (of_type, child) =
    match step with
    | Root -> false
    | Step { tag; id; classes; place } ->
        List.for_all (String.equal (tag_of node)) (Option.to_list tag)
        && Option.fold ~none:true ~some:(fun id -> Some id = node.id) id
        && List.for_all (fun cls -> List.mem cls node.classes) classes
        && (match place with Anywhere -> true | Of_type wanted -> wanted = of_type | Child wanted -> wanted = child)
  in
  let rec below steps node path =
    match steps with
    | [] -> [ path ]
    | step :: rest -> List.concat (List.mapi (fun index child -> if fits step child (nth node index, index + 1) then below rest child (path @ [ index ]) else []) node.children)
  in
  List.sort_uniq compare
    (match parse text with
    | None | Some [] -> []
    | Some (Root :: rest) -> below rest root []
    | Some (first :: rest) -> List.concat_map (fun (path, position, node) -> if fits first node position then below rest node path else []) (every root))

let make root target =
  let ident text =
    String.length text > 0
    && (match text.[0] with
       | 'a' .. 'z' | 'A' .. 'Z' | '_' -> true
       | '-' -> String.length text > 1 && (match text.[1] with '0' .. '9' -> false | _ -> true)
       | _ -> false)
    && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' -> true | _ -> false) text in
  let usable_id node = Option.bind node.id (fun id -> if ident id then Some id else None) in
  let usable_classes node =
    List.sort_uniq compare
      (List.filter
         (fun cls ->
           ident cls
           && (not (List.exists (fun prefix -> String.starts_with ~prefix cls) [ "css-"; "sc-"; "jsx-"; "svelte-"; "emotion-" ]))
           && String.fold_left (fun digits c -> match c with '0' .. '9' -> digits + 1 | _ -> digits) 0 cls < 3)
         node.classes) in
  Option.map
    (fun node ->
      let all = every root in
      let unique_id node =
        Option.bind (usable_id node) (fun id -> match List.filter (fun (_, _, other) -> other.id = Some id) all with [ _ ] -> Some id | _ -> None)
      in
      let spelled node = if ident (tag_of node) then Some (tag_of node) else None in
      let named node id = Option.value ~default:"" (spelled node) ^ "#" ^ id in
      let classed = match usable_classes node with [] -> None | classes -> Some (Option.value ~default:"" (spelled node) ^ String.concat "" (List.map (fun cls -> "." ^ cls) classes)) in
      let prefix length = List.filteri (fun at _ -> at < length) target in
      let chain () =
        let anchor =
          List.fold_left
            (fun found length ->
              Option.fold ~none:found
                ~some:(fun ancestor -> Option.fold ~none:found ~some:(fun id -> Some (length, named ancestor id)) (unique_id ancestor))
                (find root (prefix length)))
            None
            (List.init (List.length target) Fun.id)
        in
        let start, first = Option.value ~default:(0, ":root") anchor in
        let steps =
          List.init
            (List.length target - start)
            (fun depth ->
              let index = List.nth target (start + depth) in
              Option.fold ~none:""
                ~some:(fun parent ->
                  Option.fold ~none:""
                    ~some:(fun child ->
                      match (spelled child, List.length (List.filter (fun sibling -> tag_of sibling = tag_of child) parent.children)) with
                      | None, _ -> Printf.sprintf ":nth-child(%d)" (index + 1)
                      | Some tag, 1 -> tag
                      | Some tag, _ -> Printf.sprintf "%s:nth-of-type(%d)" tag (nth parent index))
                    (List.nth_opt parent.children index))
                (find root (prefix (start + depth))))
        in
        String.concat " > " (first :: steps)
      in
      Option.fold ~none:(chain ()) ~some:Fun.id
        (List.find_opt (fun selector -> matches root selector = [ target ]) (List.filter_map Fun.id [ Option.map (named node) (unique_id node); classed ])))
    (find root target)

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type node = {
    tag : string option; [@key "t"] [@option]
    id : string option; [@key "i"] [@option]
    classes : string list option; [@key "c"] [@option]
    children : Derived.Foreign.t list option; [@key "k"] [@option]
  }
  [@@deriving of_json]
end

let rec of_json json =
  match Derived.read Wire.node_of_json json with
  | Ok { tag = Some tag; id; classes; children } when tag <> "" ->
      Some
        {
          tag = String.lowercase_ascii tag;
          id = Option.bind id (function "" -> None | id -> Some id);
          classes = Option.value ~default:[] classes;
          children = List.filter_map (fun child -> of_json (Derived.Foreign.given child)) (Option.value ~default:[] children);
        }
  | Ok _ | Error _ -> None
