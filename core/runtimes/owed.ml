type lack = Turn_over | Broke of exn

let answered ~over ~send ~otherwise work =
  let given () =
    match Lwt.state over with
    | Return () | Fail _ -> Lwt.return (otherwise Turn_over)
    | Sleep -> Lwt.pick [ work (); Lwt.map (fun () -> otherwise Turn_over) (Lwt.protected over) ]
  in
  Lwt.async (fun () ->
      Lwt.bind
        (Lwt.catch given (fun problem -> Lwt.return (otherwise (Broke problem))))
        (fun answer -> Lwt.catch (fun () -> send answer) (fun _ -> Lwt.return_unit)))

let explained = function
  | Turn_over -> "Nobody works in this chat now. Ask again in its next turn."
  | Broke problem -> "TeaIDE could not answer: " ^ Printexc.to_string problem
