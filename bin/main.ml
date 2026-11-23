open Caravan

let ( let* ) = Result.bind
let error_msg msg = Error (`Msg msg)
let error_msgf fmt = Fmt.kstr error_msg fmt
let inhibit fn = try fn () with _exn -> ()

let read_file path =
  try
    let ic = open_in_bin path in
    Fun.protect ~finally:(fun () -> close_in ic) @@ fun () ->
    let len = in_channel_length ic in
    let buf = Bytes.create len in
    really_input ic buf 0 len; Ok buf
  with Sys_error msg -> error_msg msg

let write_file ?(perm = 0o644) path contents =
  let dir = Filename.dirname path in
  let tmp = ref None in
  try
    let name, oc =
      Filename.open_temp_file ~mode:[ Open_binary ] ~temp_dir:dir
        ("." ^ Filename.basename path)
        ".tmp"
    in
    tmp := Some name;
    Fun.protect
      ~finally:(fun () -> close_out_noerr oc)
      (fun () -> output_bytes oc contents);
    Unix.chmod name perm;
    Sys.rename name path;
    Ok ()
  with
  | Sys_error msg ->
      let fn n = inhibit @@ fun () -> Sys.remove n in
      Option.iter fn !tmp; error_msg msg
  | Unix.Unix_error (err, func, arg) ->
      let fn n = inhibit @@ fun () -> Sys.remove n in
      Option.iter fn !tmp;
      error_msgf "%s(%s): %s" func arg (Unix.error_message err)

let perm_of path =
  match Unix.stat path with
  | { Unix.st_perm; _ } -> Some st_perm
  | exception Unix.Unix_error _ -> None

let load path = read_file (Fpath.to_string path)

let save ~src ?dst buf =
  let src = Fpath.to_string src in
  let dst = Option.fold ~none:src ~some:Fpath.to_string dst in
  let perm = Option.value ~default:0o755 (perm_of src) in
  write_file ~perm dst buf

let find_slot slots name =
  match List.filter (fun s -> s.Slot.name = name) slots with
  | [ slot ] -> Ok slot
  | [] -> error_msgf "slot %S not found" name
  | _ -> error_msgf "slot %S is ambiguous (multiple occurrences)" name

let show path =
  let* buf = load path in
  List.iter
    (fun s ->
      Fmt.pr "0x%x: %s (%d bytes) (%s)\n" s.Slot.offset s.Slot.name
        s.Slot.capacity
        (if s.Slot.filled then "filled" else "empty"))
    (Slot.scan buf);
  Ok 0

let hash algorithm path =
  let* buf = load path in
  Fmt.pr "%s\n" (Slot.hash ~algorithm buf);
  Ok 0

let compare a b =
  let* ba = load a in
  let* bb = load b in
  if Slot.equal ba bb then Ok 0
  else begin
    Fmt.epr "%a and %a differ\n%!" Fpath.pp a Fpath.pp b;
    Ok 1
  end

let set path name value file output =
  let* value =
    match (value, file) with
    | Some v, None -> Ok v
    | None, Some f ->
        let* b = load f in
        Ok (Bytes.to_string b)
    | None, None -> error_msgf "a value or --file is required"
    | Some _, Some _ -> error_msgf "a value and --file are mutually exclusive"
  in
  let* buf = load path in
  let slots = Slot.scan buf in
  let* slot = find_slot slots name in
  let* () = Slot.fill buf slot value in
  let* () = save ~src:path ?dst:output buf in
  Ok 0

let reset path name output =
  let* buf = load path in
  let slots = Slot.scan buf in
  let* slots =
    match name with
    | None -> Ok (Slot.scan buf)
    | Some name ->
        let* slot = find_slot slots name in
        Ok [ slot ]
  in
  List.iter (Slot.clear buf) slots;
  let* () = save ~src:path ?dst:output buf in
  Ok 0

let generate name capacity output =
  let* () =
    if Slot.is_valid_name name then Ok ()
    else
      error_msgf
        "invalid slot name %S (a C identifier of at most %d bytes is expected)"
        name Slot.max_name_len
  in
  let* () =
    if capacity > 0 && capacity <= 0xffff_ffff then Ok ()
    else error_msgf "invalid size %d" capacity
  in
  let base = Option.value ~default:(Fpath.v name) output in
  let write ext contents =
    let path = Fpath.to_string (Fpath.add_ext ext base) in
    write_file path (Bytes.unsafe_of_string contents)
  in
  let* () = write "c" (Gen.c_source ~name ~capacity) in
  let* () = write "ml" (Gen.ml_source ~name ~capacity) in
  Ok 0

let transmit input output =
  let* buf_in = load input in
  let* buf_out = load output in
  let slots_in = Slot.scan buf_in in
  let slots_out = Slot.scan buf_out in
  let fn slot_out =
    if not slot_out.Slot.filled then
      match find_slot slots_in slot_out.Slot.name with
      | Ok ({ Slot.filled= true; _ } as slot_in) ->
          let value = Slot.value buf_in slot_in in
          let fn value =
            match Slot.fill buf_out slot_out value with
            | Ok () -> ()
            | Error (`Msg msg) ->
                Logs.warn (fun m ->
                    m "Impossible to fill %s into %a: %s" slot_out.Slot.name
                      Fpath.pp output msg)
          in
          Option.iter fn value
      | _ -> ()
  in
  List.iter fn slots_out;
  let* () = save ~src:output ~dst:output buf_out in
  Ok 0

open Cmdliner

let fpath = Arg.conv ~docv:"PATH" (Fpath.of_string, Fpath.pp)

let binary n =
  let doc = "The ELF binary." in
  Arg.(required & pos n (some fpath) None & info [] ~doc ~docv:"BINARY")

let output =
  let doc =
    "Write the result to $(docv) instead of modifying the binary in place."
  in
  let open Arg in
  value & opt (some fpath) None & info [ "o"; "output" ] ~doc ~docv:"OUTPUT"

let slot_name_info = Arg.info [] ~doc:"The slot name." ~docv:"NAME"
let slot_name n = Arg.(required & pos n (some string) None & slot_name_info)
let opt_slot_name n = Arg.(value & pos n (some string) None & slot_name_info)

(* Commands. *)

let show_cmd =
  let doc = "List the slots available in a binary." in
  Cmd.v (Cmd.info "show" ~doc) Term.(const show $ binary 0 |> term_result)

let hash_cmd =
  let doc = "Compute the hash of a binary, ignoring the injected values." in
  let algorithm =
    let doc =
      Fmt.str "The hash algorithm, $(docv) must be %s."
        (Arg.doc_alts_enum Slot.algorithms)
    in
    let open Arg in
    value
    & opt (enum Slot.algorithms) Slot.SHA256
    & info [ "a"; "algorithm" ] ~doc ~docv:"ALGORITHM"
  in
  Cmd.v (Cmd.info "hash" ~doc)
    Term.(const hash $ algorithm $ binary 0 |> term_result)

let compare_cmd =
  let doc = "Compare two binaries, ignoring the injected values." in
  let exits =
    Cmd.Exit.info 0 ~doc:"when the binaries are equal."
    :: Cmd.Exit.info 1 ~doc:"when the binaries differ."
    :: List.tl Cmd.Exit.defaults
  in
  Cmd.v
    (Cmd.info "compare" ~doc ~exits)
    Term.(const compare $ binary 0 $ binary 1 |> term_result)

let set_cmd =
  let doc = "Inject a value into a slot." in
  let value =
    let doc = "The value to inject." in
    Arg.(value & pos 2 (some string) None & info [] ~doc ~docv:"VALUE")
  in
  let file =
    let doc = "Read the value to inject from $(docv)." in
    Arg.(value & opt (some fpath) None & info [ "f"; "file" ] ~doc ~docv:"FILE")
  in
  let term =
    let open Term in
    const set $ binary 0 $ slot_name 1 $ value $ file $ output |> term_result
  in
  Cmd.v (Cmd.info "set" ~doc) term

let reset_cmd =
  let doc =
    "Reset slots (all of them, or only $(i,NAME)) to their empty form."
  in
  Cmd.v (Cmd.info "reset" ~doc)
    Term.(const reset $ binary 0 $ opt_slot_name 1 $ output |> term_result)

let generate_cmd =
  let doc = "Generate the C and OCaml sources of a new slot." in
  let name =
    let doc = "The slot name (a C identifier)." in
    Arg.(required & pos 0 (some string) None & info [] ~doc ~docv:"NAME")
  in
  let size =
    let doc = "The capacity of the slot, in bytes." in
    Arg.(required & pos 1 (some int) None & info [] ~doc ~docv:"SIZE")
  in
  let output =
    let doc =
      "Basename of the generated files ($(docv).c and $(docv).ml). Defaults to \
       $(i,NAME)."
    in
    let open Arg in
    value & opt (some fpath) None & info [ "o"; "output" ] ~doc ~docv:"BASENAME"
  in
  Cmd.v (Cmd.info "generate" ~doc)
    Term.(const generate $ name $ size $ output |> term_result)

let transmit_cmd =
  let doc =
    "Transmit values from the $(i,input) binary to the $(i,output) binary."
  in
  let info = Cmd.info "transmit" ~doc in
  let term = Term.(const transmit $ binary 0 $ binary 1 |> term_result) in
  Cmd.v info term

let () =
  let doc = "Inject values into compiled binaries." in
  let info = Cmd.info "caravan" ~doc in
  let cmd =
    Cmd.group info
      [
        show_cmd; hash_cmd; compare_cmd; set_cmd; reset_cmd; generate_cmd
      ; transmit_cmd
      ]
  in
  exit (Cmd.eval' cmd)
