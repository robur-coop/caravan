let pr name = function
  | Some v -> Printf.printf "%s: %S\n" name v
  | None -> Printf.printf "%s: <none>\n" name

let () =
  pr Foo.name (Foo.get ());
  pr Bar.name (Bar.get ())
