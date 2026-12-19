open QCheck2

let () =
  Pbt.run
    [
      Test.make ~name:"a status reads back as the number it came as, by the class of its hundred" ~count:(Pbt.count 500) ~print:string_of_int
        Gen.(int_range (-10) 1000)
        (fun number ->
          let status = Status.of_code number in
          Status.code status = number
          && Status.kind status
             = List.nth [ Status.Nonstandard; Informational; Successful; Redirection; Client_error; Server_error ] (match number >= 100 && number < 600 with true -> number / 100 | false -> 0));
      Test.make ~name:"a named status's line starts with its number and a space, and its number reads back as the name" ~count:(Pbt.count 500)
        ~print:string_of_int
        Gen.(int_range 100 599)
        (fun number ->
          match Status.of_code number with
          | Named named -> String.starts_with ~prefix:(string_of_int number ^ " ") (Status.line named) && String.length (Status.line named) > 4
          | Unnamed _ -> true);
    ]
