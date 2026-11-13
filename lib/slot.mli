type t = private {
    offset: int  (** Offset of the slot in the file. *)
  ; name: string
  ; capacity: int  (** Maximum size of the value, in bytes. *)
  ; filled: bool
  ; length: int  (** Size of the current value (0 when empty). *)
}

val magic : string
val header_len : int
val max_name_len : int

(* / *)

val is_valid_name : string -> bool
val scan : bytes -> t list
val clear : bytes -> t -> unit
val fill : bytes -> t -> string -> (unit, [> `Msg of string ]) result
val value : bytes -> t -> string option
val normalize : bytes -> bytes

type algorithm = SHA256 | SHA512 | MD5

val algorithms : (string * algorithm) list
val hash : ?algorithm:algorithm -> bytes -> string
val equal : bytes -> bytes -> bool
