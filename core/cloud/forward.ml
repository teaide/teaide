open Lwt.Syntax

type t = { port : int; peer : Cloud_wire.Peer.t }
type error = Unseen of Cloud_wire.Name.t

let start (credentials : Credentials.t) ~peer:name ~route ~say =
  let link = Link.start credentials Dialing ~say in
  let named () = List.find_opt (fun (peer : Cloud_wire.Peer.t) -> Cloud_wire.Name.equal peer.device.name name) (Link.peers link) in
  let within seconds promise = Lwt.pick [ Lwt.map Option.some promise; Lwt.map (fun () -> None) (Lwt_unix.sleep seconds) ] in
  let rec seen deadline =
    match (named (), deadline -. Unix.gettimeofday ()) with
    | Some peer, _ -> Lwt.return_some peer
    | None, left when left <= 0. -> Lwt.return_none
    | None, left ->
        let* _ = within left (Link.presence link) in
        seen deadline
  in
  let* found = seen (Unix.gettimeofday () +. 15.) in
  match found with
  | None -> Lwt.return_error (`Forward (Unseen name))
  | Some first ->
      let current () = Option.value (named ()) ~default:first in
      let opened (peer : Cloud_wire.Peer.t) carrier =
        let+ agreed = within 15. (Tunnel.open_ credentials ~peer:peer.device carrier) in
        match agreed with
        | Some (Ok channel) -> Some (carrier, channel)
        | Some (Error (`Tunnel failure)) ->
            say ("cloud: " ^ Tunnel.describe failure);
            None
        | None -> None
      in
      let relayed (peer : Cloud_wire.Peer.t) =
        match Link.stream link peer.device.id with
        | Error (`Link Link.Offline) -> Lwt.return_none
        | Ok carrier -> Lwt.map (Option.map (fun (carrier, channel) -> (carrier, channel, "through the relay"))) (opened peer carrier)
      in
      let rec direct (peer : Cloud_wire.Peer.t) = function
        | [] -> Lwt.return_none
        | (candidate : Cloud_wire.Candidate.t) :: rest -> (
            let socket = Lwt_unix.socket (Unix.domain_of_sockaddr (Unix.ADDR_INET (candidate.host, candidate.port))) Unix.SOCK_STREAM 0 in
            let* connected = within 2. (Lwt.catch (fun () -> Lwt.map Result.ok (Lwt_unix.connect socket (Unix.ADDR_INET (candidate.host, candidate.port)))) (fun _ -> Lwt.return_error ())) in
            let* way =
              match connected with
              | Some (Ok ()) -> opened peer (Tunnel.direct socket)
              | Some (Error ()) | None -> Lwt.return_none
            in
            match way with
            | Some (carrier, channel) ->
                Lwt.return_some (carrier, channel, Printf.sprintf "direct to %s:%d" (Unix.string_of_inet_addr candidate.host) candidate.port)
            | None ->
                let* () = Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit) in
                direct peer rest)
      in
      let+ proxy =
        Node.Proxy.start
          ~remote:(fun () -> Cloud_wire.Origin.to_string (current ()).origin)
          ~upstream:(fun () ->
            let peer = current () in
            let* way =
              match route with
              | Node.Cli.Relay_only -> relayed peer
              | Direct_first -> (
                  let* direct = direct peer peer.candidates in
                  match direct with Some way -> Lwt.return_some way | None -> relayed peer)
            in
            match way with
            | None -> Lwt.return_error "no path to the core"
            | Some (carrier, channel, path) ->
                say (Printf.sprintf "cloud: a connection to %s goes %s" (Cloud_wire.Name.to_string peer.device.name) path);
                let ours, theirs = Lwt_unix.socketpair Unix.PF_UNIX Unix.SOCK_STREAM 0 in
                Lwt.async (fun () -> Tunnel.pump channel carrier theirs);
                Lwt.return_ok ours)
      in
      Ok { port = proxy.port; peer = first }
