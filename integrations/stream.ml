type t = { port : int; key : string }

let start ~find =
  match
    let socket = Unix.socket ~cloexec:true Unix.PF_INET Unix.SOCK_STREAM 0 in
    Unix.setsockopt socket Unix.SO_REUSEADDR true;
    Unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
    Unix.listen socket 16;
    socket
  with
  | exception Unix.Unix_error (error, _, _) -> Error (`Stream error)
  | socket ->
      let port = match Unix.getsockname socket with Unix.ADDR_INET (_, port) -> port | Unix.ADDR_UNIX _ -> 0 in
      let key =
        In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel 32))
        |> String.to_seq
        |> Seq.map (fun c -> Printf.sprintf "%02x" (Char.code c))
        |> List.of_seq |> String.concat ""
      in
      let frame kind payload =
        let head = Bytes.create 5 in
        Bytes.set head 0 kind;
        Bytes.set_int32_be head 1 (Int32.of_int (String.length payload));
        Bytes.to_string head ^ payload
      in
      let sent client bytes =
        let rec from at =
          if at >= String.length bytes then Ok ()
          else
            match Unix.write_substring client bytes at (String.length bytes - at) with
            | exception Unix.Unix_error (Unix.EINTR, _, _) -> from at
            | exception Unix.Unix_error (error, _, _) -> Error error
            | written -> from (at + written)
        in
        from 0
      in
      let attached client input session =
        let lock = Mutex.create () and ready = Condition.create () and queue = Queue.create () and queued = ref 0 in
        let push item =
          Mutex.protect lock (fun () ->
              (match item with `Frame bytes -> queued := !queued + String.length bytes | `Ended | `Quit -> ());
              Queue.push item queue;
              Condition.signal ready)
        in
        let watcher =
          Session.watch session (function
            | Session.Output text -> push (`Frame (frame 'o' text))
            | Session.Exit code ->
                push (`Frame (frame 'x' (string_of_int code)));
                push `Ended)
        in
        let rec deliver health =
          let item =
            Mutex.protect lock (fun () ->
                while Queue.is_empty queue do
                  Condition.wait ready lock
                done;
                let item = Queue.pop queue in
                (match item with `Frame bytes -> queued := !queued - String.length bytes | `Ended | `Quit -> ());
                (item, !queued))
          in
          let cut side = try Unix.shutdown client side with Unix.Unix_error _ -> () in
          match (item, health) with
          | (`Frame _, backlog), `Healthy when backlog > 32 * 1024 * 1024 ->
              cut Unix.SHUTDOWN_ALL;
              deliver `Broken
          | (`Frame bytes, _), `Healthy ->
              deliver
                (match sent client bytes with
                | Ok () -> `Healthy
                | Error _ ->
                    cut Unix.SHUTDOWN_ALL;
                    `Broken)
          | (`Frame _, _), `Broken -> deliver `Broken
          | (`Ended, _), _ ->
              cut Unix.SHUTDOWN_SEND;
              deliver `Broken
          | (`Quit, _), _ -> Unix.close client
        in
        let writer = Thread.create deliver `Healthy in
        let rec listen () =
          match
            let head = really_input_string input 5 in
            let length = Int32.to_int (String.get_int32_be head 1) in
            if length < 0 || length > 16 * 1024 * 1024 then None else Some (head.[0], really_input_string input length)
          with
          | exception (End_of_file | Sys_error _) -> ()
          | None -> ()
          | Some ('i', data) ->
              ignore (Session.write session data);
              listen ()
          | Some ('s', text) ->
              Option.iter (Session.resize session)
                (match List.filter_map int_of_string_opt (String.split_on_char ' ' text) with
                | [ cols; rows ] -> Size.make ~cols ~rows
                | _ -> None);
              listen ()
          | Some _ -> listen ()
        in
        listen ();
        Session.unwatch session watcher;
        push `Quit;
        Thread.join writer
      in
      let serve client =
        (try Unix.setsockopt client Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
        let input = Unix.in_channel_of_descr client in
        let matches given =
          String.length given = String.length key
          && fst (String.fold_left (fun (differs, at) c -> (differs lor (Char.code c lxor Char.code key.[at]), at + 1)) (0, 0) given) = 0
        in
        match String.split_on_char ' ' (String.trim (input_line input)) with
        | exception (End_of_file | Sys_error _) -> Unix.close client
        | [ given; id ] when matches given -> (
            match find id with
            | Some session -> (
                match sent client (frame 'a' (Session.view session).title) with
                | Ok () -> attached client input session
                | Error _ -> Unix.close client)
            | None ->
                ignore (sent client (frame 'u' id));
                Unix.close client)
        | _ -> Unix.close client
      in
      let rec accept () =
        match Unix.accept ~cloexec:true socket with
        | exception Unix.Unix_error (Unix.EINTR, _, _) -> accept ()
        | exception Unix.Unix_error _ -> ()
        | client, _ ->
            ignore (Thread.create serve client);
            accept ()
      in
      ignore (Thread.create accept ());
      Ok { port; key }
