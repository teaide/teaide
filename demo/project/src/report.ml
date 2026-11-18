let export rows =
  List.iter print_row rows

let print_row row =
  print_endline (Row.to_string row)
