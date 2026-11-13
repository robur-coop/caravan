val c_source : name:string -> capacity:int -> string
(** C source declaring the slot [name] of [capacity] bytes and its stubs. *)

val ml_source : name:string -> capacity:int -> string
(** OCaml source exposing [get : unit -> string option] for the slot. *)
