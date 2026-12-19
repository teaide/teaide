open Jsonkit.Primitives

type response = { status : Status.t; headers : (string * string) list; body : string }
type error = Unreachable of string [@name "unreachable"] [@@deriving to_json] [@@compact_variants]

(** Whether the reader of a stream still wants it. *)
type flow = Flowing | Stopping

type stream = { finished : (response, [ `Http of error ]) result Lwt.t; flow : flow Atomic.t }

let exchange ~headers ?body meth url receive configure =
  let handle = Curl.init () and lines = ref [] in
  Fun.protect
    ~finally:(fun () -> Curl.cleanup handle)
    (fun () ->
      match
        Curl.set_url handle url;
        Curl.set_protocols handle [ Curl.CURLPROTO_HTTP; Curl.CURLPROTO_HTTPS ];
        Curl.set_redirprotocols handle [ Curl.CURLPROTO_HTTP; Curl.CURLPROTO_HTTPS ];
        Curl.set_followlocation handle true;
        Curl.set_maxredirs handle 5;
        Curl.set_connecttimeout handle 20;
        Curl.set_encoding handle Curl.CURL_ENCODING_ANY;
        Curl.set_httpheader handle headers;
        Curl.set_customrequest handle (Api.method_name meth);
        (match meth with Api.Head -> Curl.set_nobody handle true | Get | Post | Put | Patch | Delete -> ());
        Option.iter
          (fun body ->
            Curl.set_postfields handle body;
            Curl.set_postfieldsize handle (String.length body))
          body;
        Curl.set_headerfunction handle (fun line ->
            if String.starts_with ~prefix:"HTTP/" line then lines := []
            else
              Option.iter
                (fun at ->
                  lines :=
                    ( String.lowercase_ascii (String.trim (String.sub line 0 at)),
                      String.trim (String.sub line (at + 1) (String.length line - at - 1)) )
                    :: !lines)
                (String.index_opt line ':');
            String.length line);
        Curl.set_writefunction handle (fun chunk ->
            receive handle chunk;
            String.length chunk);
        configure handle;
        Curl.perform handle
      with
      | () -> Ok (Status.of_code (Curl.get_responsecode handle), List.rev !lines)
      | exception Curl.CurlException (_, _, reason) -> Error (`Http (Unreachable reason)))

type redirects = Follow | Stay

let request ?(headers = []) ?body ?(redirects = Follow) meth url =
  Lwt_preemptive.detach
    (fun () ->
      let received = Buffer.create 4096 in
      Result.map
        (fun (status, headers) -> { status; headers; body = Buffer.contents received })
        (exchange ~headers ?body meth url
           (fun _ chunk -> Buffer.add_string received chunk)
           (fun handle ->
             Curl.set_timeout handle 120;
             match redirects with Stay -> Curl.set_followlocation handle false | Follow -> ())))
    ()

let header response name = List.assoc_opt (String.lowercase_ascii name) response.headers

let stream ~headers url deliver =
  let finished, resolver = Lwt.wait () and flow = Atomic.make Flowing and refused = Buffer.create 256 in
  ignore
    (Thread.create
       (fun () ->
         let result =
           Result.map
             (fun (status, headers) -> { status; headers; body = Buffer.contents refused })
             (exchange ~headers Api.Get url
                (fun handle chunk ->
                  match Status.of_code (Curl.get_responsecode handle) with
                  | Named Success ->
                      Lwt_preemptive.run_in_main (fun () ->
                          deliver chunk;
                          Lwt.return_unit)
                  | _ -> Buffer.add_string refused chunk)
                (fun handle ->
                  Curl.set_noprogress handle false;
                  Curl.set_xferinfofunction handle (fun _ _ _ _ ->
                      match Atomic.get flow with Stopping -> true | Flowing -> false)))
         in
         Lwt_preemptive.run_in_main (fun () ->
             Lwt.wakeup_later resolver result;
             Lwt.return_unit))
       ());
  { finished; flow }

let finished stream = Lwt.map (Result.map_error (fun (`Http error) -> `Http error)) stream.finished
let stop stream = Atomic.set stream.flow Stopping

let form pairs =
  let encoded text =
    String.concat ""
      (List.map
         (function
           | ('A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' | '.' | '~') as kept -> String.make 1 kept
           | other -> Printf.sprintf "%%%02X" (Char.code other))
         (List.of_seq (String.to_seq text)))
  in
  String.concat "&" (List.map (fun (key, value) -> encoded key ^ "=" ^ encoded value) pairs)
