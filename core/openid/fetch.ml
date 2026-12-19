type response = { status : Status.t; headers : (string * string) list; body : string }
type request = Get of { url : string; headers : string list } | Post of { url : string; headers : string list; form : (string * string) list }

let form pairs =
  let escaped text =
    String.concat ""
      (List.map
         (fun c -> match c with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' -> String.make 1 c | c -> Printf.sprintf "%%%02X" (Char.code c))
         (List.of_seq (String.to_seq text)))
  in
  String.concat "&" (List.map (fun (key, value) -> escaped key ^ "=" ^ escaped value) pairs)

let fetch request =
  Lwt_preemptive.detach
    (fun () ->
      let handle = Curl.init () and received = Buffer.create 4096 and lines = ref [] in
      Fun.protect
        ~finally:(fun () -> Curl.cleanup handle)
        (fun () ->
          match
            let url, headers = match request with Get { url; headers } | Post { url; headers; _ } -> (url, headers) in
            Curl.set_url handle url;
            Curl.set_protocols handle [ Curl.CURLPROTO_HTTP; Curl.CURLPROTO_HTTPS ];
            Curl.set_followlocation handle false;
            Curl.set_connecttimeout handle 10;
            Curl.set_timeout handle 20;
            Curl.set_httpheader handle headers;
            (match request with
            | Get _ -> ()
            | Post { form = pairs; _ } ->
                let body = form pairs in
                Curl.set_post handle true;
                Curl.set_postfields handle body;
                Curl.set_postfieldsize handle (String.length body));
            Curl.set_headerfunction handle (fun line ->
                Option.iter
                  (fun at ->
                    lines := (String.lowercase_ascii (String.trim (String.sub line 0 at)), String.trim (String.sub line (at + 1) (String.length line - at - 1))) :: !lines)
                  (String.index_opt line ':');
                String.length line);
            Curl.set_writefunction handle (fun chunk ->
                Buffer.add_string received chunk;
                String.length chunk);
            Curl.perform handle
          with
          | () -> Ok { status = Status.of_code (Curl.get_responsecode handle); headers = List.rev !lines; body = Buffer.contents received }
          | exception Curl.CurlException (_, _, reason) -> Error (`Fetch reason)))
    ()
