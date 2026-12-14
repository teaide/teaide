let marker = {|<script type="application/json" id="teaide-evidence">|}

let style =
  {|
:root { color-scheme: light; --ink: #161616; --soft: #525252; --rule: #c6c6c6; --faint: #f4f4f4; --bad: #a2191f; --good: #0e6027; }
* { box-sizing: border-box; }
html { font: 10pt/1.45 -apple-system, "Segoe UI", "Helvetica Neue", Arial, sans-serif; color: var(--ink); background: #fff; }
body { margin: 0 auto; padding: 24px; max-width: 210mm; }
h1 { font-size: 18pt; line-height: 1.2; margin: 0 0 4pt; font-weight: 600; }
h2 { font-size: 13pt; margin: 18pt 0 6pt; font-weight: 600; }
h3 { font-size: 10.5pt; margin: 12pt 0 4pt; font-weight: 600; }
p { margin: 0 0 6pt; }
.eyebrow { color: var(--soft); font-size: 8.5pt; letter-spacing: .02em; text-transform: uppercase; margin-bottom: 6pt; }
.muted { color: var(--soft); }
dl { display: grid; grid-template-columns: minmax(0, 34mm) minmax(0, 1fr); gap: 3pt 10pt; margin: 6pt 0 0; }
dt { color: var(--soft); }
dd { margin: 0; min-width: 0; overflow-wrap: anywhere; }
table { width: 100%; border-collapse: collapse; table-layout: fixed; margin: 4pt 0 8pt; }
th, td { text-align: left; vertical-align: top; padding: 3pt 6pt 3pt 0; border-bottom: 1px solid var(--rule); overflow-wrap: anywhere; word-break: break-word; }
th { font-weight: 600; color: var(--soft); font-size: 8.5pt; }
td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
code, .hash { font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace; font-size: 8.5pt; white-space: pre-wrap; overflow-wrap: anywhere; word-break: break-all; }
.tally { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8pt; margin: 10pt 0; }
.tally div { border: 1px solid var(--rule); padding: 6pt 8pt; }
.tally strong { display: block; font-size: 16pt; font-weight: 600; }
.flag { color: var(--bad); font-weight: 600; }
.pass { color: var(--good); font-weight: 600; }
a { color: inherit; }
.change { border-top: 2px solid var(--ink); margin-top: 24pt; padding-top: 10pt; }
.change h2 { margin-top: 0; }
.words { border-left: 3px solid var(--rule); padding-left: 8pt; white-space: pre-wrap; overflow-wrap: anywhere; }
footer { margin-top: 18pt; color: var(--soft); font-size: 8.5pt; }
@page { size: A4; margin: 16mm 14mm; }
@media print {
  html { font-size: 9.5pt; }
  body { padding: 0; max-width: none; }
  .change { break-before: page; border-top: 0; margin-top: 0; padding-top: 0; }
  tr, .tally div, dl { break-inside: avoid; }
  thead { display: table-header-group; }
  a { text-decoration: none; }
}
|}

let html (pack : Pack.t) =
  let escaped text =
    let buffer = Buffer.create (String.length text) in
    String.iter
      (function
        | '<' -> Buffer.add_string buffer "&lt;"
        | '>' -> Buffer.add_string buffer "&gt;"
        | '&' -> Buffer.add_string buffer "&amp;"
        | '"' -> Buffer.add_string buffer "&quot;"
        | c -> Buffer.add_char buffer c)
      text;
    Buffer.contents buffer
  in
  let day time =
    let at = Unix.gmtime time in
    Printf.sprintf "%04d-%02d-%02d %02d:%02d UTC" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min
  in
  let person (person : Person.t) = escaped person.name ^ {| <span class="muted">(|} ^ escaped person.handle ^ ")</span>" in
  let table widths headings rows =
    match rows with
    | [] -> {|<p class="muted">None.</p>|}
    | _ ->
        "<table><colgroup>"
        ^ String.concat "" (List.map (fun width -> Printf.sprintf {|<col style="width:%s">|} width) widths)
        ^ "</colgroup><thead><tr>"
        ^ String.concat "" (List.map (fun (heading, cls) -> Printf.sprintf {|<th%s>%s</th>|} cls heading) headings)
        ^ "</tr></thead><tbody>"
        ^ String.concat "" (List.map (fun cells -> "<tr>" ^ String.concat "" cells ^ "</tr>") rows)
        ^ "</tbody></table>"
  in
  let cell text = "<td>" ^ text ^ "</td>" in
  let number value = {|<td class="num">|} ^ value ^ "</td>" in
  let link change = Printf.sprintf {|<a href="#change-%s">%s</a>|} (escaped change) (escaped change) in
  let scope =
    match pack.scope with
    | Period period -> Day.to_string period.from ^ " to " ^ Day.to_string period.until
    | Change change -> "the change " ^ change
  in
  let independence (record : Record.t) =
    match record.independence with
    | Independent proof -> {|<span class="pass">Yes</span>, |} ^ person proof.approver ^ ", " ^ day proof.at
    | Absent absence -> (
        {|<span class="flag">No</span>: |}
        ^
        match absence with
        | Asker_unknown -> "the journal does not say who asked"
        | Written_by_a_person -> "a person the journal does not name wrote it"
        | Written_by_a_widget -> "a widget's command wrote it"
        | No_approval -> "no approval in force"
        | Only_insiders insiders -> "approved only by " ^ String.concat ", " (List.map person insiders) ^ ", who asked for it or steered its agents")
  in
  let outcome (record : Record.t) =
    match record.outcome with
    | Waiting -> "Waiting for review"
    | Accepted -> "Accepted, not merged"
    | Returned note -> "Changes asked: " ^ escaped note
    | Merged { commit; at; _ } -> "Merged as <code>" ^ escaped commit ^ "</code>, " ^ day at
  in
  let exceptions_of change = List.filter (fun (found : Exception.t) -> String.equal found.change change) pack.summary.exceptions in
  let writer (writer : Record.writer) =
    escaped writer.title ^ {| <span class="muted">(|} ^ escaped writer.agent ^ ")</span>"
    ^ String.concat ""
        (List.map
           (fun (turn : Record.turns) ->
             Printf.sprintf "<br>%s on <code>%s</code>, %d turn%s"
               (match turn.step with
               | None -> "Turns"
               | Some Planner_turn -> "Planning"
               | Some Part_turn -> "Working"
               | Some Maker_turn -> "Making"
               | Some Critic_turn -> "Critique"
               | Some Arranger_turn -> "Arranging"
               | Some Question_turn -> "Answering")
               (escaped turn.model) turn.turns
               (match turn.turns with 1 -> "" | _ -> "s"))
           writer.turns)
  in
  let page (entry : Pack.entry) =
    let record = entry.record in
    let origin =
      match record.origin with
      | Person_written -> [ ("Written by", "A person in the editor, not named by the journal") ]
      | Widget_written { widget } -> [ ("Written by", "The widget " ^ escaped widget ^ ", by a command it ran in a sealed copy of the project") ]
      | Agent_written { goal; ask; author; above; branch } ->
          [
            ("Asked by", Option.fold ~none:{|<span class="flag">Not recorded</span>|} ~some:person ask.by ^ ", " ^ day ask.at);
            ("Ask", {|<div class="words">|} ^ escaped ask.words ^ "</div>");
            ("Goal", escaped goal ^ Option.fold ~none:"" ~some:(fun branch -> ", branch <code>" ^ escaped branch ^ "</code>") branch);
            ("Written by", writer author);
          ]
          @ List.map (fun above -> ("Under", writer above)) above
    in
    let rollback =
      match record.outcome with
      | Merged { rollback = Available command; _ } -> [ ("Roll back", "<code>" ^ escaped command ^ "</code>, not used") ]
      | Merged { rollback = Used { command; change; commit; at }; _ } ->
          [ ("Roll back", "<code>" ^ escaped command ^ "</code>, used: " ^ link change ^ " merged as <code>" ^ escaped commit ^ "</code>, " ^ day at) ]
      | Waiting | Accepted | Returned _ -> []
    in
    let facts =
      origin
      @ [ ("Staged", day record.staged); ("Outcome", outcome record) ]
      @ rollback
      @ [
          ("Independent approval", independence record);
          ("Operators", match record.operators with [] -> {|<span class="muted">Nobody steered its agents</span>|} | operators -> String.concat ", " (List.map person operators));
        ]
    in
    let found = exceptions_of record.change in
    Printf.sprintf {|<section class="change" id="change-%s"><p class="eyebrow">Change %s</p><h2>%s</h2><dl>%s</dl>|} (escaped record.change) (escaped record.change)
      (escaped record.claim)
      (String.concat "" (List.map (fun (label, value) -> "<dt>" ^ label ^ "</dt><dd>" ^ value ^ "</dd>") facts))
    ^ "<h3>Exceptions</h3>"
    ^ (match found with
      | [] -> {|<p class="pass">None.</p>|}
      | found -> "<ul>" ^ String.concat "" (List.map (fun (found : Exception.t) -> {|<li class="flag">|} ^ escaped (Exception.explained found.kind) ^ "</li>") found) ^ "</ul>")
    ^ "<h3>Files</h3>"
    ^ table [ "70%"; "15%"; "15%" ]
        [ ("Path", ""); ("Added", {| class="num"|}); ("Removed", {| class="num"|}) ]
        (List.map
           (fun (file : Record.file) ->
             match file.lines with
             | Counted { added; removed } -> [ cell ("<code>" ^ escaped file.path ^ "</code>"); number (string_of_int added); number (string_of_int removed) ]
             | Not_shown -> [ cell ("<code>" ^ escaped file.path ^ "</code>"); number "binary"; number "" ])
           record.files)
    ^ "<h3>Checks run</h3>"
    ^ table [ "52%"; "12%"; "10%"; "26%" ]
        [ ("Command", ""); ("Kind", ""); ("Exit", {| class="num"|}); ("When", "") ]
        (List.map
           (fun (check : Record.check) ->
             [
               cell ("<code>" ^ escaped check.command ^ "</code>");
               cell (match check.kind with Test -> "Test" | Command -> "Command");
               (match check.code with 0 -> number "0" | code -> {|<td class="num flag">|} ^ string_of_int code ^ "</td>");
               cell (day check.at);
             ])
           record.checks)
    ^ "<h3>Consents</h3>"
    ^ table [ "38%"; "12%"; "18%"; "32%" ]
        [ ("Call", ""); ("Reach", ""); ("Steered by", ""); ("Answer", "") ]
        (List.map
           (fun (consent : Record.consent) ->
             [
               cell (escaped consent.what);
               cell (Option.fold ~none:"" ~some:(fun (reach : Protocol.call_reach) -> match reach with Call_reads -> "Reads" | Call_changes -> "Changes") consent.reach);
               cell (match consent.steering with Plain -> "" | Steered sources -> {|<span class="flag">|} ^ escaped (String.concat ", " sources) ^ "</span>");
               cell
                 (match consent.answer with
                 | Unanswered -> {|<span class="muted">Unanswered</span>|}
                 | Answered { grant; by; at } ->
                     (match grant with Once -> "Once" | Always -> {|<span class="flag">Always</span>|} | Deny -> "Denied" | Grant_revoked -> "Taken back")
                     ^ Option.fold ~none:"" ~some:(fun by -> ", " ^ person by) by
                     ^ ", " ^ day at);
             ])
           record.consents)
    ^ "<h3>Rulings</h3>"
    ^ table [ "40%"; "14%"; "20%"; "26%" ]
        [ ("By", ""); ("Role", ""); ("Verdict", ""); ("When", "") ]
        (List.map
           (fun (ruling : Ruling.t) ->
             [
               cell (person ruling.by);
               cell (match ruling.role with Role_guest -> "Guest" | Role_member -> "Member" | Role_builder -> "Builder" | Role_approver -> "Approver");
               cell (match ruling.verdict with Approves -> "Approved" | Asks_changes note -> "Asked for changes: " ^ escaped note);
               cell (day ruling.at);
             ])
           record.rulings)
    ^ Printf.sprintf {|<p class="muted">Cites %d journal events. Record chain <span class="hash">%s</span></p></section>|} (List.length entry.links) entry.chain
  in
  let summary = pack.summary in
  let percent = match summary.changes with 0 -> "–" | changes -> string_of_int (summary.independent * 100 / changes) ^ "%" in
  let json = Yojson.Safe.to_string (Pack.to_json pack) in
  let safe =
    let buffer = Buffer.create (String.length json) in
    String.iteri
      (fun at c ->
        match (c, at + 1 < String.length json && json.[at + 1] = '/') with
        | '<', true -> Buffer.add_string buffer "\\u003c"
        | c, _ -> Buffer.add_char buffer c)
      json;
    Buffer.contents buffer
  in
  let project = Filename.basename pack.folder in
  String.concat ""
    [
      {|<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">|};
      "<title>Change evidence: " ^ escaped project ^ ", " ^ escaped scope ^ "</title><style>" ^ style ^ "</style></head><body>";
      {|<header><p class="eyebrow">TeaIDE evidence pack · |} ^ Pack.schema ^ "</p>";
      "<h1>Change evidence: " ^ escaped project ^ "</h1>";
      "<dl><dt>Sample</dt><dd>" ^ escaped scope ^ "</dd>";
      "<dt>Kept</dt><dd>"
      ^ (match pack.filters.authors with Any_author -> "Changes by agents and people" | Agents_only -> "Changes agents wrote")
      ^ ", "
      ^ (match pack.filters.standing with Any_standing -> "in any state" | Merged_only -> "merged only")
      ^ "</dd>";
      "<dt>Project</dt><dd><code>" ^ escaped pack.folder ^ "</code></dd>";
      "<dt>Generated</dt><dd>" ^ day (float_of_int pack.generated) ^ " from journal events 1 to " ^ string_of_int pack.journal ^ "</dd>";
      {|<dt>Chain head</dt><dd><span class="hash">|} ^ pack.head ^ "</span></dd></dl></header>";
      "<h2>Summary</h2>";
      {|<div class="tally"><div>Changes<strong>|} ^ string_of_int summary.changes ^ "</strong></div>";
      "<div>With independent approval<strong>" ^ string_of_int summary.independent ^ " (" ^ percent ^ ")</strong></div>";
      "<div>Exceptions<strong>" ^ string_of_int (List.length summary.exceptions) ^ "</strong></div></div>";
      "<h2>Exceptions</h2>";
      table [ "16%"; "84%" ] [ ("Change", ""); ("What", "") ]
        (List.map (fun (found : Exception.t) -> [ cell (link found.change); cell (escaped (Exception.explained found.kind)) ]) summary.exceptions);
      "<h2>Changes</h2>";
      table [ "12%"; "38%"; "26%"; "24%" ]
        [ ("Change", ""); ("What", ""); ("Outcome", ""); ("Independent approval", "") ]
        (List.map
           (fun (entry : Pack.entry) ->
             [
               cell (link entry.record.change);
               cell (escaped entry.record.claim);
               cell (outcome entry.record);
               cell (match entry.record.independence with Independent proof -> person proof.approver | Absent _ -> {|<span class="flag">None</span>|});
             ])
           pack.entries);
      {|<footer><p>Every fact here is derived from the project's journal; nothing is typed by hand. Each change cites the journal events it comes from by their SHA-256, and the chain head covers them all. Check it with <code>teaide evidence verify</code> and this file or its JSON. This pack supports a change-management review (for example SOC 2 CC8.1, ISO/IEC 27001 A.8.32, PCI DSS 6.2.3.1); it is not a certification.</p></footer>|};
      String.concat "" (List.map page pack.entries);
      marker ^ safe ^ "</script></body></html>";
    ]

let embedded text =
  let rec find from =
    match from + String.length marker <= String.length text with
    | false -> None
    | true -> (
        match String.equal (String.sub text from (String.length marker)) marker with
        | true -> Some (from + String.length marker)
        | false -> find (from + 1))
  in
  Option.bind (find 0) (fun start ->
      let rec close at =
        match at + 9 <= String.length text with
        | false -> None
        | true -> ( match String.equal (String.sub text at 9) "</script>" with true -> Some at | false -> close (at + 1))
      in
      Option.bind (close start) (fun stop ->
          match Yojson.Safe.from_string (String.sub text start (stop - start)) with exception Yojson.Json_error _ -> None | json -> Some json))
