(* Pieces that the catalogue and the demos share: movement keys, page turning and rounding. *)

type direction = Up | Down | Left | Right

(* Only the arrows, for screens where plain letters type. *)
let arrow (key : Qubix.key) =
  if key.named = Qubix.Key.up then Some Up
  else if key.named = Qubix.Key.down then Some Down
  else if key.named = Qubix.Key.left then Some Left
  else if key.named = Qubix.Key.right then Some Right
  else None

(* The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows. With
   Ctrl or Alt a key is a shortcut, never a move: Ctrl+C leaves a slider alone. *)
let direction (key : Qubix.key) =
  if key.ctrl || key.alt then None
  else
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
