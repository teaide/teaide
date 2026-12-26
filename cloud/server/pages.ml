let escape text =
  String.concat ""
    (List.map (function '<' -> "&lt;" | '>' -> "&gt;" | '&' -> "&amp;" | '"' -> "&quot;" | '\'' -> "&#39;" | c -> String.make 1 c) (List.of_seq (String.to_seq text)))

let page ~title body =
  Printf.sprintf
    {|<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="referrer" content="no-referrer"><title>%s · TeaIDE</title>
<style>
:root{color-scheme:dark}
body{margin:0;min-height:100vh;display:grid;place-items:center;background:#161616;color:#f4f4f4;font:400 14px/20px "IBM Plex Sans",system-ui,-apple-system,"Segoe UI",sans-serif;letter-spacing:.16px}
main{box-sizing:border-box;width:min(400px,100vw);padding:32px 24px;background:#262626;display:grid;gap:16px}
h1{margin:0;font-size:20px;line-height:28px;font-weight:400}
p{margin:0;color:#c6c6c6}
.code{font:600 28px/36px "IBM Plex Mono",ui-monospace,Menlo,monospace;letter-spacing:.08em;color:#f4f4f4}
a.go{display:flex;align-items:center;min-height:48px;padding:0 16px;background:#0f62fe;color:#fff;text-decoration:none}
a.go:hover{background:#0050e6}
a.go:focus{outline:2px solid #fff;outline-offset:-4px}
small{color:#a8a8a8;font-size:12px;line-height:16px}
</style></head><body><main>%s</main></body></html>|}
    (escape title) body

let waiting ~code ~way ~continue =
  let label =
    match way with Cloud_wire.Pending.With provider -> "Continue with " ^ Cloud_wire.Provider.label provider | At_work email -> "Continue to " ^ Cloud_wire.Domain.to_string (Cloud_wire.Email.domain email) ^ "’s sign-in"
  in
  page ~title:"Sign in"
    (Printf.sprintf
       {|<h1>Sign in to TeaIDE</h1><p>Check this code matches TeaIDE.</p><span class="code" data-code>%s</span><a class="go" href="%s">%s</a><small>If TeaIDE shows another code, or you did not start this, close this page.</small>|}
       (escape (Cloud_wire.User_code.to_string code))
       (escape continue) (escape label))

let signed = page ~title:"Signed in" {|<h1>You’re signed in.</h1><p>Return to TeaIDE.</p>|}
let failed report = page ~title:"Not signed in" (Printf.sprintf {|<h1>That sign-in did not finish.</h1><p>%s</p><p>Start again in TeaIDE.</p>|} (escape report))
let expired = page ~title:"Expired" {|<h1>This sign-in has expired.</h1><p>Start again in TeaIDE.</p>|}
let unknown = page ~title:"Not found" {|<h1>There is no such sign-in.</h1><p>It finished already, or it was cancelled. Start again in TeaIDE.</p>|}
