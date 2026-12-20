(* Pieces that the catalogue and the demos share: movement keys, page turning and text layout. *)

type direction = Up | Down | Left | Right

(* Only the arrows, for screens where plain letters type. *)
let arrow (key : Qubix.key) =
  if key.named = Qubix.Key.up then Some Up
  else if key.named = Qubix.Key.down then Some Down
  else if key.named = Qubix.Key.left then Some Left
  else if key.named = Qubix.Key.right then Some Right
  else None

(* The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows. *)
let direction key =
  match Qubix.character key with
  | Some 'f' -> Some Up
  | Some 'x' -> Some Down
  | Some 'z' -> Some Left
  | Some 'c' -> Some Right
  | Some _ -> None
  | None -> arrow key

let columns = 3
let per_page = 6

(* Moves on pages of six tiles as Home does: stop at the top and bottom, turn at the sides. *)
let turn_page index towards count =
  let page = index / per_page * per_page and column = index mod columns and row = index mod per_page / columns in
  let target =
    match towards with
    | Up -> page + column
    | Down -> page + columns + column
    | Left when column > 0 -> index - 1
    | Left when page > 0 -> page - per_page + (row * columns) + columns - 1
    | Right when column < columns - 1 -> index + 1
    | Right when page + per_page < count -> page + per_page + (row * columns)
    | Left | Right -> index
  in
  (* A row or page that is shorter than the others ends at its last tile. *)
  if target < count then target else if target / per_page = index / per_page then index else count - 1

(* Rounds to single precision. The kit's angles and corners are 32-bit floats, and rounding each
   step as they do lands shapes on the same pixels. *)
let single x = Int32.float_of_bits (Int32.bits_of_float x)

let tile_rect slot = Qubix.rect (4 + (slot mod columns * 105)) (22 + (slot / columns * 66)) 102 62
let left = 10
let line_height = 13
let line_length = 37

(* Where the first line of a text ends: at the last space that fits, or at the edge. *)
let line_end text =
  if String.length text <= line_length then String.length text
  else
    match String.rindex_from_opt text line_length ' ' with
    | Some space when space > 0 -> space
    | _ -> line_length

(* The lines that paragraph draws, in order. *)
let rec lines text =
  if text = "" then []
  else
    let stop = line_end text in
    let rest = String.sub text stop (String.length text - stop) in
    let rec skip_spaces s = if String.length s > 0 && s.[0] = ' ' then skip_spaces (String.sub s 1 (String.length s - 1)) else s in
    String.sub text 0 stop :: lines (skip_spaces rest)

let line_count text = List.length (lines text)

(* Draws text in lines of whole words. Returns the y below the last line. *)
let paragraph y text color =
  List.fold_left
    (fun top line ->
      Qubix.text left top line color;
      top + line_height)
    y (lines text)

(* A label and its value on one line of a readout. *)
let readout (theme : Qubix.theme) index label value =
  let y = 50 + (index * 18) in
  Qubix.text left y label theme.text;
  Qubix.text (left + (13 * 8)) y value theme.name
