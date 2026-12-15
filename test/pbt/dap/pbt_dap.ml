open QCheck2

let word = Gen.oneof_list [ ""; "x"; "Cannot evaluate"; "é😀"; "a\nb"; "{bad}" ]
let text = Gen.map (fun word -> `String word) word
let field key value = Gen.option (Gen.map (fun value -> (key, value)) value)
let fields generators = Gen.map (List.filter_map Fun.id) (Gen.flatten_list generators)

let body =
  Gen.oneof
    [
      Gen.pure `Null;
      Gen.map (fun fields -> `Assoc fields) (fields [ field "result" text; field "variablesReference" (Gen.map (fun n -> `Int n) Gen.nat_small) ]);
      Gen.map (fun format -> `Assoc [ ("error", `Assoc (List.filter_map Fun.id [ format ])) ]) (field "format" (Gen.oneof [ text; Gen.pure `Null ]));
    ]

let response seq =
  Gen.map
    (fun fields -> `Assoc ([ ("seq", `Int (100 + seq)); ("type", `String "response"); ("request_seq", `Int seq); ("command", `String "evaluate") ] @ fields))
    (fields [ field "success" (Gen.map (fun ok -> `Bool ok) Gen.bool); field "body" body; field "message" text ])

let event = Gen.map2 (fun name body -> `Assoc ([ ("seq", `Int 1); ("type", `String "event"); ("event", `String name) ] @ body)) word (fields [ field "body" body ])

let session =
  Gen.(
    int_range 1 6 >>= fun count ->
    pair (flatten_list (List.init count (fun index -> response (index + 1)))) (list_size (int_range 0 3) event))

let member key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let said json = match json with `String text -> text | _ -> ""

let before response =
  match member "success" response with
  | `Bool true -> Ok (member "body" response)
  | _ -> Error (match member "format" (member "error" (member "body" response)) with `Null -> said (member "message" response) | format -> said format)

let framed json =
  let body = Yojson.Basic.to_string json in
  Printf.sprintf "Content-Length: %d\r\n\r\n%s" (String.length body) body

let printed (responses, events) = String.concat "\n" (List.map Yojson.Basic.to_string (responses @ events))

let read_as_before =
  Test.make ~name:"DAP answers and events are read from the frames as the hand reader read them" ~count:(Pbt.count 100) ~print:printed session
    (fun (responses, events) ->
      let input, feed = Unix.pipe ~cloexec:true () in
      let sink = Unix.openfile "/dev/null" [ Unix.O_WRONLY; Unix.O_CLOEXEC ] 0 in
      let wire = Debug_wire.make ~input ~output:sink in
      let pending = List.map (fun _ -> Debug_wire.send wire "evaluate" `Null) responses in
      let heard = ref [] and lock = Mutex.create () in
      Debug_wire.listen wire (function
        | Event { event; body } -> Mutex.protect lock (fun () -> heard := (event, Derived.Foreign.to_json body) :: !heard)
        | Reverse _ | Hangup -> ());
      let frames = String.concat "" (List.map framed (events @ [ `String "not an object" ]) @ [ "Content-Length: 3\r\n\r\n{x}" ] @ List.map framed responses) in
      ignore (Unix.write_substring feed frames 0 (String.length frames));
      Unix.close feed;
      let answers =
        List.map
          (fun pending ->
            match Debug_wire.await wire pending ~seconds:5. with
            | Ok body -> Ok (Derived.Foreign.to_json body)
            | Error (`Wire (Debug_wire.Refused { message; _ })) -> Error message
            | Error (`Wire (Closed | Silent _)) -> Error "<none>")
          pending
      in
      answers = List.map before responses
      && Mutex.protect lock (fun () -> List.rev !heard) = List.map (fun event -> (said (member "event" event), member "body" event)) events)

let () = Pbt.run [ read_as_before ]
