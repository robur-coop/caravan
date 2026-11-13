let () =
  let rec go () =
    match input_line stdin with
    | exception End_of_file -> ()
    | line ->
        let[@warning "-8"] (_ :: rem) = String.split_on_char ':' line in
        Format.printf "address:%s\n%!" (String.concat ":" rem);
        go ()
  in
  go ()
