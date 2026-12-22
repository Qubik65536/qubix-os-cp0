(* PNG files of frames, for the compare command to show what differs. *)

let be32 n =
  String.init 4 (fun i -> Char.chr ((n lsr (8 * (3 - i))) land 0xFF))

let chunk kind data = be32 (String.length data) ^ kind ^ data ^ be32 (Zig.crc32 (kind ^ data))

let adler32 data =
  let a = ref 1 and b = ref 0 in
  String.iter
    (fun c ->
      a := (!a + Char.code c) mod 65521;
      b := (!b + !a) mod 65521)
    data;
  (!b lsl 16) lor !a

(* zlib without compression: stored blocks of at most 65535 bytes. *)
let stored data =
  let buffer = Buffer.create (String.length data + 1024) in
  Buffer.add_string buffer "\x78\x01";
  let length = String.length data in
  let rec blocks offset =
    let size = min 65535 (length - offset) in
    let last = offset + size >= length in
    Buffer.add_char buffer (if last then '\001' else '\000');
    Buffer.add_char buffer (Char.chr (size land 0xFF));
    Buffer.add_char buffer (Char.chr (size lsr 8));
    Buffer.add_char buffer (Char.chr (lnot size land 0xFF));
    Buffer.add_char buffer (Char.chr ((lnot size lsr 8) land 0xFF));
    Buffer.add_string buffer (String.sub data offset size);
    if not last then blocks (offset + size)
  in
  blocks 0;
  Buffer.add_string buffer (be32 (adler32 data));
  Buffer.contents buffer

(* A PNG of [rows], each after a zero for "no filter". [kind] is 2 for RGB and 6 for RGBA. *)
let of_rows ~width ~height ~kind rows =
  let header = be32 width ^ be32 height ^ Printf.sprintf "\008%c\000\000\000" (Char.chr kind) in
  "\x89PNG\r\n\x1a\n" ^ chunk "IHDR" header ^ chunk "IDAT" (stored rows) ^ chunk "IEND" ""

(* A frame in RGB565, two bytes per pixel, as a PNG. *)
let of_rgb565 ~width ~height frame =
  let rows = Buffer.create ((width * 3 + 1) * height) in
  for y = 0 to height - 1 do
    Buffer.add_char rows '\000';
    for x = 0 to width - 1 do
      let at = ((y * width) + x) * 2 in
      let value = Char.code frame.[at] lor (Char.code frame.[at + 1] lsl 8) in
      Buffer.add_char rows (Char.chr ((value lsr 11) lsl 3));
      Buffer.add_char rows (Char.chr (((value lsr 5) land 63) lsl 2));
      Buffer.add_char rows (Char.chr ((value land 31) lsl 3))
    done
  done;
  of_rows ~width ~height ~kind:2 (Buffer.contents rows)

(* A picture as a PNG: [pixel x y] is its red, green, blue and alpha, each up to 255. *)
let of_pixels ~width ~height pixel =
  let rows = Buffer.create ((width * 4 + 1) * height) in
  for y = 0 to height - 1 do
    Buffer.add_char rows '\000';
    for x = 0 to width - 1 do
      List.iter (fun value -> Buffer.add_char rows (Char.chr value)) (pixel x y)
    done
  done;
  of_rows ~width ~height ~kind:6 (Buffer.contents rows)
