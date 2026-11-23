# Caravan, store secrets into a binary in OCaml

Caravan is a small program capable of generating a piece of code in OCaml and C
that can be linked to an executable or a [unikernel][uniker.nl], providing a
static location where an operator can insert a value (such as a private key)
rather than passing it via the command line.

It is indeed possible for other users to inspect how our executables or
unikernels were launched and their options, which amounts to an (unintentional)
information leak. The idea here is to be able to generate executables or
unikernels that the user can modify (using our `caravan` tool) and insert
sensitive information into them.

Then, when the executable/unikernel is run, it can retrieve the stored value
_"by reading itself"_. Here is a short example that clearly illustrates the
usefulness of `caravan`:

```shell
$ caravan generate pk 32
$ mv pk.c pk_stubs.c
$ cat >main.ml<<EOF
let run secret =
  Fmt.pr "Your little secret is: %s\n%!"
    (Base64.encode_string secret)

let private_key_of = function
  | Some secret -> Ok secret
  | None ->
    begin match Pk.get () with
    | Some secret -> Ok secret
    | None -> Error (`Msg "A private key is required") end

open Cmdliner

let key =
  let parser str = match Base64.decode str with
    | Ok key when String.length key = 32 -> Ok key
    | Ok _ -> Error (`Msg "A private key must be 32 bytes")
    | Error _ as err -> err in
  let pp ppf key = Fmt.string ppf (Base64.encode_string key) in
  Arg.conv (parser, pp)

let private_key =
  let doc = "Your little secret!" in
  let open Arg in
  value
  & opt (some key) None
  & info [ "private-key" ] ~doc ~docv:"KEY"

let setup secret = private_key_of secret
let setup = Term.(const setup $ private_key |> term_result ~usage:false)
let term = Term.(const run $ setup)

let cmd =
  let doc = "Your program with a little secret!" in
  let info = Cmd.info "foo" ~doc in
  Cmd.v info term

let () = Cmd.(exit @@ eval cmd)
EOF
$ ocamlfind opt -linkpkg -package fmt,base64,cmdliner -o foo \
  pk_stubs.c pk.ml main.ml
```

This short example allows you to enter a private key in two ways: using Caravan
or via the command line. Here’s how to use this programme and enter your secret
using Caravan.

```shell
$ ./foo
foo: A private key is required
$ dd if=/dev/urandom of=secret.txt bs=32 count=1
$ ./foo --private-key=$(base64 secret.txt)
Your little secret is: 0bQdvzshaaWLGifeN8p5mOp1FkEBuhmColKXGnbHR44=
$ caravan set --file=secret.txt foo pk
$ ./foo
Your little secret is: 0bQdvzshaaWLGifeN8p5mOp1FkEBuhmColKXGnbHR44=
```

In this example, it is clear that the executable has been modified using
`caravan set` and that it now contains our secret within itself. It can
therefore _read its own contents_ and retrieve the secret.

[uniker.nl]: https://uniker.nl
