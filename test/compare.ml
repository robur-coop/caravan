let load filename =
  let ic = open_in_bin filename in
  let len = in_channel_length ic in
  let buf = Bytes.create len in
  really_input ic buf 0 len; Bytes.unsafe_to_string buf

let () =
  match Sys.argv with
  | [| _; a; b |]
    when Sys.file_exists a
         && Sys.is_regular_file a
         && Sys.file_exists b
         && Sys.is_regular_file b ->
      let a = load a in
      let b = load b in
      if a <> b then exit 1 else exit 0
  | _ -> Format.eprintf "%s <file> <file>\n%!" Sys.executable_name
