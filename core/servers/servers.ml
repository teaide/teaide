module Turn = struct
  type said = Said of Llm.message [@@unboxed]

  let person text = Said { Llm.role = User; text }
  let model text = Said { Llm.role = Assistant; text }

  type usage = Usage of Llm.usage [@@unboxed]

  let none = Usage Llm.unused
  let plus (Usage one) (Usage other) = Usage (Llm.added one other)

  type reply = { text : string; usage : usage }

  let asked model ~cue ?stable ~system history =
    Lwt.map
      (Result.map (fun (reply : Llm.reply) -> { text = reply.text; usage = Usage reply.usage }))
      (Model.turn model ~cue ?stable ~system (List.map (fun (Said message) -> message) history))

  let authored { text; usage = Usage usage } = { Llm.text; usage }
end

module Root = struct
  let granted folder =
    let rec made folder =
      match Sys.is_directory folder with
      | true -> Ok ()
      | false -> Error (`Root (folder ^ " is not a folder"))
      | exception Sys_error _ ->
          Result.bind (made (Filename.dirname folder)) (fun () ->
              match Sys.mkdir folder 0o755 with
              | () -> Ok ()
              | exception Sys_error report -> (
                  match Sys.is_directory folder with true -> Ok () | false | (exception Sys_error _) -> Error (`Root report)))
    in
    Result.map (fun () -> Os.only [ Os.Read; Write ] (Os.granted folder ~net:[])) (made folder)
end
