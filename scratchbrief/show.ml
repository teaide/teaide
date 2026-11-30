let () =
  let dir = Sys.argv.(1) in
  let files = List.sort compare (Array.to_list (Sys.readdir dir)) in
  let read f = In_channel.with_open_bin (Filename.concat dir f) In_channel.input_all in
  let modules =
    List.filter_map
      (fun f -> if List.exists (fun p -> String.ends_with ~suffix:p f) [ "_Widget.elm"; "_Feed.elm"; "_Auto.elm" ] then None else Some (read f))
      files
  in
  let catalogue =
    Brief.Catalogue.make ~primitives:[ Widgets.Library.widget; Widgets.Library.action; Widgets.Library.feed; Widgets.Library.auto ] ~modules
  in
  let ask = Sys.argv.(2) in
  let choice = Brief.Choice.asked catalogue ask in
  let b = Brief.made catalogue choice in
  Printf.printf "stable %d asked %d\n" (String.length b.stable) (String.length b.asked);
  List.iter (fun (t : Brief.Tool.t) -> Printf.printf "  %s.%s\n" t.module_name t.name) (choice :> Brief.Tool.t list);
  if Array.length Sys.argv > 3 then (
    print_string b.stable;
    print_string "\n=====\n";
    print_string b.asked)
