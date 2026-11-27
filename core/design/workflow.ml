type evidence = Words of string list | Files of string list

let evidence ~task ~touching =
  let words =
    List.filter (fun word -> word <> "")
      (String.split_on_char ' ' (String.map (function 'a' .. 'z' | '0' .. '9' | '-' as c -> c | _ -> ' ') (String.lowercase_ascii task)))
  in
  let visual =
    [ "ui"; "ux"; "design"; "redesign"; "page"; "screen"; "widget"; "widgets"; "layout"; "css"; "theme"; "component"; "components";
      "button"; "buttons"; "dashboard"; "landing"; "visual"; "colour"; "color"; "colours"; "colors"; "typography"; "font";
      "fonts"; "icon"; "icons"; "tile"; "tiles"; "frontend"; "front-end"; "responsive"; "mobile"; "dark-mode"; "navigation"; "menu";
      "modal"; "dialog"; "sidebar"; "chart"; "charts"; "onboarding"; "empty-state"; "pretty"; "beautiful"; "polish" ]
  in
  let shown = List.sort_uniq compare (List.filter (fun word -> List.mem word visual) words) in
  let drawn =
    List.filter
      (fun path ->
        List.exists (fun suffix -> Filename.check_suffix path suffix) [ ".css"; ".scss"; ".sass"; ".less"; ".html"; ".htm"; ".jsx"; ".tsx"; ".vue"; ".svelte"; ".astro"; ".elm" ]
        || Filename.basename path = "DESIGN.md")
      touching
  in
  match (shown, drawn) with
  | [], [] -> None
  | _ :: _, _ -> Some (Words shown)
  | [], files -> Some (Files files)
