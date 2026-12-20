# Hand-rolled code that libraries already cover (audit, 2026-12-20)

To do after 0.1.2, biggest first. Licences: MIT, ISC, BSD or Apache only.

1. `core/listener/listener.ml`: a hand-written HTTP/1.1 server, WebSocket and SSE → Dream (already a dependency). Also fixes a query string that is never percent-decoded (:203).
2. Four WebSocket framers (`listener.ml`, `collab/socket.ml`, `cloud/socket.ml`, `node/wire.ml`) → Dream's websocket on servers, httpun-ws (BSD-3) on clients.
3. `core/integration/yaml.ml` (454 lines) → yaml + ppx_deriving_yaml (ISC). Check `<<` merge keys first.
4. Front matter parsed three more times (`work/doc.ml`, `assist/rules.ml`, `skills/skill.ml`) → one splitter + typed records via ppx_deriving_yaml.
5. Markdown by line scanning; the first-fence extractor is copied six times (`design/critic.ml`, `plan/plan.ml`, `layout/arranging.ml`, `maker/maker.ml`, `agents/agents.ml`, `design/scale.ml`) → cmarkit (ISC).
6. `integrations/tests_junit.ml`: an XML tokenizer → xmlm (ISC) or markup.ml (MIT).
7. `core/web/web.ml` `readable`: HTML to text → lambdasoup (MIT).
8. `integrations/lsp_json.ml`, `lsp_session.ml` → lsp + jsonrpc (ISC); keep a thin lenient layer.
9. `integrations/debug_wire.ml` → dap (MIT).
10. `core/cloud/http.ml`, `line.ml`, `tls_stubs.c` → ocurl easy API; tls-lwt + ca-certs for the socket.
11. Percent-decoding written 8 times, encoding 4 times → `Uri.pct_decode`/`pct_encode` (add uri to the opam file).
12. URLs split by hand on `://` (5 places) → `Uri.of_string`, `Uri.resolve`.
13. RFC 3339 and civil dates by hand, and 12 `gmtime` printers → ptime (ISC).
14. 13 hex encoders → ohex.
15. `/dev/urandom` read in 10 places → `cloud/seal/entropy.ml`.
16. Temp names → `Filename.temp_file` / `temp_dir`.
17. ~12 recursive mkdirs, ~42 atomic writes, `rm -rf` and `tar` via `Sys.command` → `core/store/disk.ml`, or bos and tar (ISC).
18. `integrations/http.ml` shells out to curl → ocurl.
19. `core/assist/glob.ml` → `Re.Glob.glob ~expand_braces:true ~double_asterisk:true`.
20. SSE parsed in 4 places → one module.
21. 88 uses of `Str` (global state, not thread-safe) → Re.
22. `List.filteri (fun at _ -> at < n)` ×91 → `List.take`.
23. 24 substring-search loops → `Re.execp (Re.str needle)`.
24. `cloud/wire/origin.ml` IPv4 by hand → ipaddr.
25. `core/openid/p8.ml` DER by hand → x509.
26. Five HTML escapers → `Dream.html_escape` / one helper.
27. Four MIME tables → magic-mime.
28. Cyrillic lowercasing by bytes, two inconsistent copies → uucp.
29. `core/json_rpc` → jsonrpc (optional).
30. `core/push/base64url.ml` → `Base64.decode ~pad:false ~alphabet:uri_safe_alphabet`.

Also: `uri`, `cmdliner` and `logs` are used but missing from `teaide.opam`'s `depends`.

Stays hand-written (no permissive library): Web Push, the Yjs decoder, the terminal emulator, ssh_config/known_hosts/CODEOWNERS parsing, CSV (the `csv` library is LGPL), the protocol IDL, the MCP client and server, JWT, ULID, Damerau-Levenshtein.
