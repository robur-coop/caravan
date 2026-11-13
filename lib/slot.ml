(* Layout of a slot (all integers are little-endian u32):

   offset  size  field
   0       8     magic "\x7fCARAVAN"
   8       32    name, NUL-padded C identifier
   40      4     capacity
   44      4     state "NONE" | "FULL"
   48      4     length of the value
   52      N     payload (capacity bytes) *)

let error_msgf fmt = Fmt.kstr (fun msg -> Error (`Msg msg)) fmt

(* Built at runtime so that the magic never appears verbatim in the caravan
   executable itself. *)
let magic =
  let b = Bytes.of_string "_CARAVAN" in
  Bytes.set b 0 '\x7f'; Bytes.to_string b

let magic_len = 8
let name_off = 8
let name_len = 32
let capacity_off = 40
let state_off = 44
let length_off = 48
let header_len = 52
let max_name_len = name_len - 1
let state_none = "NONE"
let state_full = "FULL"

type t = { offset: int; name: string; capacity: int; filled: bool; length: int }

let is_ident_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true
  | _ -> false

let is_valid_name s =
  let len = String.length s in
  len > 0
  && len <= max_name_len
  && (match s.[0] with '0' .. '9' -> false | _ -> true)
  && String.for_all is_ident_char s

let u32 buf off = Int32.to_int (Bytes.get_int32_le buf off) land 0xffff_ffff

let matches_magic buf off =
  let rec go idx =
    idx >= magic_len
    || (Bytes.get buf (off + idx) = magic.[idx] && go (succ idx))
  in
  go 0

let parse buf off =
  let total = Bytes.length buf in
  if off + header_len > total then None
  else
    let name_bytes = Bytes.sub_string buf (off + name_off) name_len in
    match String.index_opt name_bytes '\000' with
    | None -> None
    | Some n ->
        let name = String.sub name_bytes 0 n in
        let fn = ( = ) '\000' in
        let sub = String.sub name_bytes n (name_len - n) in
        let padding_ok = String.for_all fn sub in
        let capacity = u32 buf (off + capacity_off) in
        let state = Bytes.sub_string buf (off + state_off) 4 in
        let length = u32 buf (off + length_off) in
        if
          padding_ok
          && is_valid_name name
          && capacity > 0
          && off + header_len + capacity <= total
          && (state = state_none || state = state_full)
          && length <= capacity
        then
          Some
            { offset= off; name; capacity; filled= state = state_full; length }
        else None

let scan buf =
  let total = Bytes.length buf in
  let rec go acc off =
    if off + header_len > total then List.rev acc
    else if Bytes.get buf off = '\x7f' && matches_magic buf off then
      match parse buf off with
      | Some slot -> go (slot :: acc) (off + header_len + slot.capacity)
      | None -> go acc (succ off)
    else go acc (succ off)
  in
  go [] 0

let clear buf slot =
  Bytes.blit_string state_none 0 buf (slot.offset + state_off) 4;
  Bytes.set_int32_le buf (slot.offset + length_off) 0l;
  Bytes.fill buf (slot.offset + header_len) slot.capacity '\000'

let fill buf slot value =
  let len = String.length value in
  if len > slot.capacity then
    error_msgf "value too large for slot %s (%d bytes > %d bytes)" slot.name len
      slot.capacity
  else begin
    clear buf slot;
    Bytes.blit_string state_full 0 buf (slot.offset + state_off) 4;
    Bytes.set_int32_le buf (slot.offset + length_off) (Int32.of_int len);
    Bytes.blit_string value 0 buf (slot.offset + header_len) len;
    Ok ()
  end

let value buf slot =
  if slot.filled then
    Some (Bytes.sub_string buf (slot.offset + header_len) slot.length)
  else None

let normalize buf =
  let buf = Bytes.copy buf in
  List.iter (clear buf) (scan buf);
  buf

type algorithm = SHA256 | SHA512 | MD5

let algorithms = [ ("sha256", SHA256); ("sha512", SHA512); ("md5", MD5) ]

let hash ?(algorithm = SHA256) buf =
  let buf = normalize buf in
  match algorithm with
  | SHA256 -> Digestif.SHA256.(to_hex (digest_bytes buf))
  | SHA512 -> Digestif.SHA512.(to_hex (digest_bytes buf))
  | MD5 -> Digestif.MD5.(to_hex (digest_bytes buf))

let equal a b = Bytes.equal (normalize a) (normalize b)
