open Jsonkit.Primitives
open Lwt.Syntax

type paired = { device : string; name : string; credential : string }

type refusal =
  | Version [@name "version"]
  | Unpaired [@name "unpaired"]
  | Opening [@name "opening"]
  | Code [@name "code"]
  | Used [@name "used"]
  | Expired [@name "expired"]
  | Locked [@name "locked"]
  | Name [@name "name"]
  | Socket [@name "socket"]
  | Busy [@name "busy"]
  | Ended [@name "ended"]
  | Company [@name "company"]
  | Unchecked [@name "unchecked"]
[@@deriving json] [@@compact_variants]

type bond = { phone : Cloud_wire.Device.Id.t; box : Cloud_wire.Public_key.Box.t; key : Cloud_seal.Channel.Proof.t }

type kept = For_anyone | For_company of Cloud_wire.Domain.t
type visited = { invite : Cloud_seal.Invited.t; kept : kept; serve : Lwt_unix.file_descr -> unit Lwt.t }

type 'device host = {
  asked : name:string -> (unit, refusal) result;
  codes : unit -> string list;
  missed : unit -> refusal;
  pair : code:string -> name:string -> peer:Cloud_wire.Device.t -> (paired, refusal) result;
  proven : string -> ('device * bond) option;
  serve : 'device -> Lwt_unix.file_descr -> unit Lwt.t;
  invited : Cloud_wire.Door.Id.t -> visited option;
  passed : Cloud_wire.Pass.t -> (Cloud_wire.Pass.held, refusal) result Lwt.t;
  version : string;
  origin : string;
}

type t = Host : 'device host -> t

(** What opened a stream: a request for a code, a code, or a proof that lets it reach the core. *)
type held = Asks | Coded of string | Bridged of (Lwt_unix.file_descr -> unit Lwt.t)

let stretching = Atomic.make 0

module Target = struct
  type t = string

  let root = "/"

  let of_string path =
    match path with
    | target when String.starts_with ~prefix:root target && String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f) target -> Some target
    | _ -> None
end

module Wire = struct
  (** The one header the bridge reads from the core's answers. *)
  type header = Content_type [@name "content-type"] [@@deriving json] [@@compact_variants]

  type claim = Asking [@name "asking"] | Pairing [@name "pairing"] | Holding [@name "paired"] | Visiting [@name "invited"] [@@deriving json] [@@compact_variants]

  type greeting = {
    device : string;
    hello : string;
    claim : claim;
    paired : string option; [@option] [@drop_default]
    box : string option; [@option] [@drop_default]  (** A guest's own box key, which it has no cloud device for. *)
  }
  [@@deriving json]

  type opens = Socket [@name "socket"] | Fetch [@name "fetch"] | Pair [@name "pair"] | Ask [@name "ask"] [@@deriving json] [@@compact_variants]
  type verb = Get [@name "GET"] | Post [@name "POST"] [@@deriving json] [@@compact_variants]

  type opening = {
    v : int;
    shell : string;
    opens : opens; [@key "open"]
    path : string option; [@option] [@drop_default]
    verb : verb option; [@key "method"] [@option] [@drop_default]
    body : string option; [@option] [@drop_default]
    name : string option; [@option] [@drop_default]
    pass : string option; [@option] [@drop_default]  (** What a guest of a company's link shows: the cloud gave it for this door and this box key. *)
  }
  [@@deriving json]

  type answers = Opened [@name "opened"] | Fetched [@name "fetched"] | Paired [@name "paired"] | Asked [@name "asked"] | Refused [@name "refused"]
  [@@deriving json] [@@compact_variants]

  type answer = {
    answer : answers;
    status : int option; [@option] [@drop_default]
    media : string option; [@key "type"] [@option] [@drop_default]
    body : string option; [@option] [@drop_default]
    device : string option; [@option] [@drop_default]
    name : string option; [@option] [@drop_default]
    credential : string option; [@option] [@drop_default]
    refusal : refusal option; [@option] [@drop_default]
    core : string option; [@option] [@drop_default]
    v : int option; [@option] [@drop_default]
  }
  [@@deriving json]

  type turned = { refused : refusal } [@@deriving json]

  let answer answer = { answer; status = None; media = None; body = None; device = None; name = None; credential = None; refusal = None; core = None; v = None }
end

let request (opening : Wire.opening) ~(target : Target.t) ~origin =
  let path = target in
  let head lines = String.concat "" (List.map (fun line -> line ^ "\r\n") lines) ^ "\r\n" in
  match (opening.opens, opening.verb) with
  | Socket, _ ->
      head
        [
          "GET " ^ path ^ " HTTP/1.1";
          "Host: 127.0.0.1";
          "Origin: " ^ origin;
          "Upgrade: websocket";
          "Connection: Upgrade";
          "Sec-WebSocket-Key: " ^ Base64.encode_string (Cloud_seal.Entropy.octets 16);
          "Sec-WebSocket-Version: 13";
        ]
  | (Fetch | Pair | Ask), (None | Some Get) -> head [ "GET " ^ path ^ " HTTP/1.1"; "Host: 127.0.0.1"; "Origin: " ^ origin ]
  | (Fetch | Pair | Ask), Some Post ->
      let body = Option.value opening.body ~default:"" in
      head [ "POST " ^ path ^ " HTTP/1.1"; "Host: 127.0.0.1"; "Origin: " ^ origin; "Content-Type: application/json"; Printf.sprintf "Content-Length: %d" (String.length body) ]
      ^ body

let head input =
  let rec lines acc count =
    match count with
    | many when many > 64 -> Lwt.return_none
    | _ -> (
        let* line = Lwt_io.read_line_opt input in
        match Option.map String.trim line with
        | None -> Lwt.return_none
        | Some line -> ( match String.length line with 0 -> Lwt.return_some (List.rev acc) | _ -> lines (line :: acc) (count + 1)))
  in
  lines [] 0

let media lines =
  List.find_map
    (fun line ->
      Option.bind (String.index_opt line ':') (fun at ->
          Option.map
            (fun Wire.Content_type -> String.trim (String.sub line (at + 1) (String.length line - at - 1)))
            (Derived.Word.read Wire.header_of_json (String.lowercase_ascii (String.trim (String.sub line 0 at))))))
    lines

let masked payload =
  let length = String.length payload and mask = Cloud_seal.Entropy.octets 4 in
  let size =
    match length with
    | short when short < 126 -> String.make 1 (Char.chr (0x80 lor short))
    | middle when middle < 65536 ->
        let bytes = Bytes.create 3 in
        Bytes.set bytes 0 (Char.chr (0x80 lor 126));
        Bytes.set_uint16_be bytes 1 middle;
        Bytes.to_string bytes
    | long ->
        let bytes = Bytes.create 9 in
        Bytes.set bytes 0 (Char.chr (0x80 lor 127));
        Bytes.set_int64_be bytes 1 (Int64.of_int long);
        Bytes.to_string bytes
  in
  "\x81" ^ size ^ mask ^ String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) payload

type incoming = Text of string | Ended

let frame input =
  let bytes length =
    let buffer = Bytes.create length in
    let+ () = Lwt_io.read_into_exactly input buffer 0 length in
    buffer
  in
  let rec next parts =
    let* top = bytes 2 in
    let opcode = Char.code (Bytes.get top 0) land 0x0f and final = Char.code (Bytes.get top 0) land 0x80 in
    let* length =
      match Char.code (Bytes.get top 1) land 0x7f with
      | 126 -> Lwt.map (fun b -> Bytes.get_uint16_be b 0) (bytes 2)
      | 127 -> Lwt.map (fun b -> Int64.to_int (Bytes.get_int64_be b 0)) (bytes 8)
      | short -> Lwt.return short
    in
    let* payload = Lwt.map Bytes.to_string (bytes length) in
    match (opcode, final) with
    | 0x8, _ -> Lwt.return Ended
    | (0x1 | 0x0 | 0x2), 0 -> next (payload :: parts)
    | (0x1 | 0x0 | 0x2), _ -> Lwt.return (Text (String.concat "" (List.rev (payload :: parts))))
    | _, _ -> next parts
  in
  Lwt.catch (fun () -> next []) (fun _ -> Lwt.return Ended)

let answered (host : _ host) (carrier : Tunnel.carrier) ~pair ~admit channel plain held =
  let channel = ref channel in
  let sent message =
    match Cloud_seal.Channel.seal !channel message with
    | Ok (next, sealed) ->
        channel := next;
        carrier.send sealed
    | Error (`Seal _) -> Lwt.return_unit
  in
  let replied answer = sent (Yojson.Safe.to_string (Wire.answer_to_json answer :> Yojson.Safe.t)) in
  let refused refusal = Lwt.bind (replied { (Wire.answer Refused) with refusal = Some refusal; core = Some host.version; v = Some Skew.protocol }) carrier.close in
  let read =
    Option.bind (Result.to_option (Derived.parsed Wire.opening_of_json plain)) (fun (opening : Wire.opening) ->
        Option.map (fun target -> (opening, target)) (Option.fold opening.path ~none:(Some Target.root) ~some:Target.of_string))
  in
  let skew (opening : Wire.opening) = Skew.between ~mac:{ release = host.version; protocol = Skew.protocol } ~app:{ release = opening.shell; protocol = opening.v } in
  match (Option.map (fun ((opening, _) as read) -> (skew opening, read)) read, held) with
  | None, _ -> refused Opening
  | Some ((Mac_older | App_older), _), _ -> refused Version
  | Some (Speaks _, ({ opens = Ask; name; _ }, _)), Asks ->
      Result.fold (host.asked ~name:(Option.value name ~default:"Phone")) ~ok:(fun () -> Lwt.bind (replied (Wire.answer Asked)) carrier.close) ~error:refused
  | Some (Speaks _, ({ opens = Pair; name; _ }, _)), Coded code -> (
      match pair ~code ~name:(Option.value name ~default:"Phone") with
      | Ok { device; name; credential } ->
          Lwt.bind (replied { (Wire.answer Paired) with device = Some device; name = Some name; credential = Some credential }) carrier.close
      | Error refusal -> refused refusal)
  | Some (Speaks _, (({ opens = Socket | Fetch; _ } as opening), target)), Bridged serve ->
      let* admitted = admit opening.pass in
      Result.fold admitted ~error:refused ~ok:(fun () ->
      let ours, theirs = Lwt_unix.socketpair Unix.PF_UNIX Unix.SOCK_STREAM 0 in
      Lwt.async (fun () -> Lwt.catch (fun () -> serve theirs) (fun _ -> Lwt.return_unit));
      let input = Lwt_io.of_fd ~mode:Lwt_io.input ours and output = Lwt_io.of_fd ~mode:Lwt_io.output ours in
      let closed () =
        let* () = Lwt.catch (fun () -> Lwt_unix.close ours) (fun _ -> Lwt.return_unit) in
        carrier.close ()
      in
      let* () = Lwt_io.write output (request opening ~target ~origin:host.origin) in
      let* () = Lwt_io.flush output in
      let* lines = head input in
      let status = Option.bind lines (fun lines -> Option.bind (List.nth_opt lines 0) Status.of_line) in
      match (opening.opens, status, lines) with
      | Socket, Some status, Some _ when Status.code status = Status.code (Status.of_named Switching_protocols) ->
          let* () = replied (Wire.answer Opened) in
          let receiving = ref !channel in
          let rec up () =
            let* frame = carrier.receive () in
            match Option.map (fun sealed -> Cloud_seal.Channel.unseal !receiving sealed) frame with
            | None | Some (Error (`Seal _)) -> Lwt.return_unit
            | Some (Ok (_, ended)) when String.length ended = 0 -> Lwt.return_unit
            | Some (Ok (next, text)) ->
                receiving := next;
                let* () = Lwt_io.write output (masked text) in
                let* () = Lwt_io.flush output in
                up ()
          in
          let rec down () =
            let* incoming = frame input in
            match incoming with
            | Ended -> sent ""
            | Text text ->
                let* () = sent text in
                down ()
          in
          Lwt.finalize (fun () -> Lwt.pick [ Lwt.catch up (fun _ -> Lwt.return_unit); down () ]) closed
      | Socket, _, _ -> Lwt.finalize (fun () -> refused Socket) closed
      | (Fetch | Pair | Ask), _, Some lines ->
          let* body = Lwt.catch (fun () -> Lwt_io.read input) (fun _ -> Lwt.return "") in
          Lwt.finalize
            (fun () ->
              replied
                {
                  (Wire.answer Fetched) with
                  status = Option.map Status.code status;
                  media = media lines;
                  body = Some (Cloud_wire.Decode.base64url body);
                })
            closed
      | (Fetch | Pair | Ask), _, None -> Lwt.finalize (fun () -> refused Socket) closed)
  | Some (Speaks _, ({ opens = Ask | Pair | Socket | Fetch; _ }, _)), (Asks | Coded _ | Bridged _) -> refused Opening

let answer (credentials : Credentials.t) (Host host) ~(peer : Cloud_wire.Device.t) (carrier : Tunnel.carrier) =
  let said message = carrier.send (Yojson.Safe.to_string message) in
  let turned refused = Lwt.bind (said (Wire.turned_to_json { refused } :> Yojson.Safe.t)) carrier.close in
  let* first = carrier.receive () in
  let greeting =
    Option.bind first (fun text ->
        Option.bind (Result.to_option (Derived.parsed Wire.greeting_of_json text)) (fun (greeting : Wire.greeting) ->
            Option.bind (Cloud_wire.Device.Id.of_string greeting.device) (fun device ->
                Option.bind (Result.to_option (Cloud_wire.Decode.of_base64url greeting.hello)) (fun octets ->
                    Option.bind (Cloud_seal.Channel.Hello.of_octets octets) (fun hello ->
                        match device with same when Cloud_wire.Device.Id.equal same peer.id -> Some (greeting, hello) | _ -> None)))))
  in
  match greeting with
  | None -> carrier.close ()
  | Some (greeting, theirs) -> (
      let pending, hello = Cloud_seal.Channel.start () in
      let* () = Tunnel.say credentials carrier hello in
      let* sealed = carrier.receive () in
      let candidates =
        match (greeting.claim, greeting.paired) with
        | Asking, _ -> [ (Cloud_seal.Channel.Proof.asking, Asks) ]
        | Pairing, _ -> List.map (fun code -> (Cloud_seal.Channel.Proof.pairing code, Coded code)) (host.codes ())
        | Holding, None | Visiting, _ -> []
        | Holding, Some id ->
            Option.to_list
              (Option.bind (host.proven id) (fun (device, bond) ->
                   match bond with
                   | { phone; box; key } when Cloud_wire.Device.Id.equal phone peer.id && Eqaf.equal (Cloud_wire.Public_key.Box.to_octets box) (Cloud_wire.Public_key.Box.to_octets peer.box) ->
                       Some (key, Bridged (host.serve device))
                   | _ -> None))
      in
      let tried () =
        Option.bind sealed (fun sealed ->
            List.find_map
              (fun (proof, held) ->
                Option.bind (Result.to_option (Cloud_seal.Channel.vouched credentials.keys pending Answerer ~peer:peer.box ~proof theirs)) (fun channel ->
                    Option.map (fun (channel, plain) -> (channel, plain, held)) (Result.to_option (Cloud_seal.Channel.unseal channel sealed))))
              candidates)
      in
      let at_once = 2 in
      let* opened =
        match greeting.claim with
        | Pairing when Atomic.fetch_and_add stretching 1 >= at_once ->
            Atomic.decr stretching;
            Lwt.return_error Busy
        | Pairing -> Lwt.map Result.ok (Lwt.finalize (fun () -> Lwt_preemptive.detach tried ()) (fun () -> Lwt.return (Atomic.decr stretching)))
        | Asking | Holding | Visiting -> Lwt.return_ok (tried ())
      in
      match (opened, greeting.claim) with
      | Error refusal, _ -> turned refusal
      | Ok None, Pairing -> turned (host.missed ())
      | Ok None, (Holding | Asking | Visiting) -> turned Unpaired
      | Ok (Some (channel, plain, held)), _ -> answered host carrier ~pair:(host.pair ~peer) ~admit:(fun _ -> Lwt.return_ok ()) channel plain held)

let visit (credentials : Credentials.t) (Host host) ~door (carrier : Tunnel.carrier) =
  let turned refused = Lwt.bind (carrier.send (Yojson.Safe.to_string (Wire.turned_to_json { refused } :> Yojson.Safe.t))) carrier.close in
  let received () = Duration.timeout (Duration.of_seconds 10.) ~late:None (carrier.receive ()) in
  let* first = received () in
  let greeting =
    Option.bind first (fun text ->
        Option.bind (Result.to_option (Derived.parsed Wire.greeting_of_json text)) (fun (greeting : Wire.greeting) ->
            match greeting.claim with
            | Visiting ->
                Option.bind (Option.bind greeting.box (fun box -> Result.to_option (Cloud_wire.Decode.of_base64url box))) (fun box ->
                    Option.bind (Cloud_wire.Public_key.Box.of_octets box) (fun box ->
                        Option.bind (Result.to_option (Cloud_wire.Decode.of_base64url greeting.hello)) (fun octets ->
                            Option.map (fun hello -> (box, hello)) (Cloud_seal.Channel.Hello.of_octets octets))))
            | Asking | Pairing | Holding -> None))
  in
  match (greeting, host.invited door) with
  | None, _ -> carrier.close ()
  | Some _, None -> turned Ended
  | Some (box, theirs), Some { invite; kept; serve } -> (
      let pending, hello = Cloud_seal.Channel.start () in
      let* () = Tunnel.say credentials carrier hello in
      let* sealed = received () in
      let opened =
        Option.bind sealed (fun sealed ->
            Option.bind
              (Result.to_option (Cloud_seal.Channel.vouched credentials.keys pending Answerer ~peer:box ~proof:(Cloud_seal.Channel.Proof.invited invite) theirs))
              (fun channel -> Result.to_option (Cloud_seal.Channel.unseal channel sealed)))
      in
      match opened with
      | None -> turned Ended
      | Some (channel, plain) ->
          let admit pass =
            match (kept, Option.bind pass Cloud_wire.Pass.of_string) with
            | For_anyone, _ -> Lwt.return_ok ()
            | For_company _, None -> Lwt.return_error Company
            | For_company domain, Some pass ->
                let+ held = host.passed pass in
                Result.bind held (fun held ->
                    Option.fold ~none:(Error Company) ~some:(fun _ -> Ok ()) (Cloud_wire.Pass.fits ~now:(Unix.gettimeofday ()) { domain; door; box } held))
          in
          answered host carrier ~pair:(fun ~code:_ ~name:_ -> Error Opening) ~admit channel plain (Bridged serve))
