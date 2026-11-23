  $ caravan generate foo 12
  $ caravan generate bar 12 -o bar
  $ ocamlopt -c foo.c -o foo_stubs.o
  $ ocamlopt -c bar.c -o bar_stubs.o
  $ ocamlopt foo_stubs.o bar_stubs.o foo.ml bar.ml main.ml -o binary
  $ ./binary
  foo: <none>
  bar: <none>

  $ cp binary binary.elf
  $ caravan hash binary.elf > hash0
  $ ocaml sha256sum.ml binary | diff - hash0
  $ caravan show binary.elf | ocaml addr.ml
  address: foo (12 bytes) (empty)
  address: bar (12 bytes) (empty)

  $ caravan set binary.elf foo "Hello World"
  $ caravan hash binary.elf | diff - hash0
  $ caravan show binary.elf | ocaml addr.ml
  address: foo (12 bytes) (filled)
  address: bar (12 bytes) (empty)
  $ ./binary.elf
  foo: "Hello World"
  bar: <none>
  $ ocaml compare.ml binary binary.elf
  [1]

  $ caravan hash -a sha512 binary.elf > h512
  $ ocaml sha512sum.ml binary | diff - h512
  $ caravan hash -a md5 binary.elf > hmd5
  $ ocaml md5sum.ml binary | diff - hmd5

  $ caravan set binary.elf bar "Hello World" -o binary2.elf
  $ ./binary2.elf
  foo: "Hello World"
  bar: "Hello World"
  $ caravan compare binary.elf binary2.elf
  $ caravan compare binary binary2.elf

  $ caravan reset binary2.elf
  $ caravan show binary2.elf | ocaml addr.ml
  address: foo (12 bytes) (empty)
  address: bar (12 bytes) (empty)
  $ ./binary2.elf
  foo: <none>
  bar: <none>
  $ ocaml compare.ml binary binary2.elf

  $ echo -n 'secret' > secret
  $ caravan set binary2.elf bar --file secret
  $ caravan set binary2.elf foo xyz
  $ caravan reset binary2.elf foo
  $ ./binary2.elf
  foo: <none>
  bar: "secret"

  $ caravan set binary.elf foo "Hello World!!"
  caravan: value too large for slot foo (13 bytes > 12 bytes)
  [124]
  $ caravan set binary.elf baz x
  caravan: slot "baz" not found
  [124]
  $ caravan generate 1foo 12
  caravan: invalid slot name "1foo" (a C identifier of at most 31 bytes is
           expected)
  [124]
  $ caravan generate foo 0
  caravan: invalid size 0
  [124]
  $ echo garbage >> binary2.elf
  $ caravan compare binary binary2.elf
  binary and binary2.elf differ
  [1]

  $ caravan show $(which caravan)

  $ caravan reset binary.elf
  $ cp binary.elf binary2.elf
  $ caravan set binary.elf foo "Hello"
  $ caravan set binary.elf bar "World"
  $ caravan transmit binary.elf binary2.elf
  $ caravan show binary2.elf
  0xc01e0: foo (12 bytes) (filled)
  0xc0220: bar (12 bytes) (filled)
