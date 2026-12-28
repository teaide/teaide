(* The tests TeaIDE lists in a JavaScript test file are the ones the file declares, under their groups and on their
   lines, whatever code, comments, strings and expressions stand between them. *)
open QCheck2

type item = Group of string * item list | Case of string * string | Between of string

let filler =
  Gen.oneof_list
    [
      "// it('no', () => {})"; "/* describe('no', () => {\n it('no') */"; "const s = 'it(\\'no\\')';"; "const t = `it('no') ${ [1].map((x) => `{${x}}`) } }`;";
      "const long = 'one \\\ntwo';"; "const t2 = `a \\\n b`;"; "const r = /['\"`{]+/g;"; "const c = /[/'\"]/.test(x);"; "const d = 4 / 2;"; "const o = { it: 1, a: { b: 2 } };"; "o.it('no');"; "";
      "beforeEach(() => { x = 1; });"; "for (const a of [1]) { f(a); }"; "const f = (x) => { return /'/.test(x); };"; "submit('no', () => {});";
    ]

let title = Gen.(map (String.concat " ") (list_size (int_range 1 3) (oneof_list [ "adds"; "a user's"; "{"; "\"x\""; "é"; "//"; "/*"; "it("; "`" ])))

let items =
  Gen.(
    sized_size (int_range 0 12) @@ fix (fun self size ->
        let leaf = oneof_weighted [ (3, map (fun text -> Between text) filler); (4, map2 (fun call title -> Case (call, title)) (oneof_list [ "it"; "test"; "it.skip"; "test.only"; "it.concurrent" ]) title) ] in
        list_size (int_range 0 5) (match size with 0 -> leaf | _ -> oneof_weighted [ (3, leaf); (1, map2 (fun title items -> Group (title, items)) title (self (size / 4))) ])))

let quoted title = "'" ^ String.concat "\\'" (String.split_on_char '\'' title) ^ "'"

let rec written indent items =
  List.concat_map
    (function
      | Between text -> [ text ]
      | Case (call, title) -> [ Printf.sprintf "%s%s(%s, async () => {" indent call (quoted title); "  expect(f({ a: 1 })).toBe(2);"; indent ^ "});" ]
      | Group (title, items) -> ((Printf.sprintf "%sdescribe(%s, () => {" indent (quoted title)) :: written (indent ^ "  ") items) @ [ indent ^ "});" ])
    items

let height text = List.length (String.split_on_char '\n' text)

let rec declared groups line items =
  List.fold_left
    (fun (found, line) item ->
      match item with
      | Between text -> (found, line + height text)
      | Case (_, title) -> (found @ [ (groups, title, line) ], line + 3)
      | Group (title, items) ->
          let inner, next = declared (groups @ [ title ]) (line + 1) items in
          (found @ inner, next + 1))
    ([], line) items

let () =
  Pbt.run
    [
      Test.make ~name:"a JavaScript file's tests are listed under their groups, on their lines, whatever stands between them" ~count:(Pbt.count 1500)
        ~print:(fun items -> String.concat "\n" (written "" items))
        items
        (fun items ->
          let print = List.map (fun (groups, title, line) -> Printf.sprintf "%d:%s" line (String.concat " > " (groups @ [ title ]))) in
          let got = Tests_node.scan (String.concat "\n" (written "" items)) and expected = fst (declared [] 1 items) in
          got = expected || Test.fail_reportf "got\n%s\nnot\n%s" (String.concat "\n" (print got)) (String.concat "\n" (print expected)));
    ]
