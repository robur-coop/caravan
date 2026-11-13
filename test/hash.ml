type 'ctx feed = 'ctx -> ?off:int -> ?len:int -> bytes -> 'ctx

let rec go ~(feed : 'ctx feed) buf ic ctx =
  match input ic buf 0 (Bytes.length buf) with
  | 0 | (exception End_of_file) -> ctx
  | len -> go ~feed buf ic (feed ctx ~off:0 ~len buf)

let run (module Hash : Digestif.S) =
  match Sys.argv with
  | [| _; filename |]
    when Sys.file_exists filename && Sys.is_regular_file filename ->
      let ic = open_in_bin filename in
      let finally () = close_in ic in
      Fun.protect ~finally @@ fun () ->
      let buf = Bytes.create 0x1000 in
      let ctx = go ~feed:Hash.feed_bytes buf ic Hash.empty in
      Format.printf "%a\n%!" Hash.pp (Hash.get ctx)
  | [| _ |] ->
      let buf = Bytes.create 0x1000 in
      let ctx = go ~feed:Hash.feed_bytes buf stdin Hash.empty in
      Format.printf "%a\n%!" Hash.pp (Hash.get ctx)
  | _ -> Format.eprintf "%s [<file>]\n%!" Sys.executable_name
