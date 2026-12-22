(* The count and its rules. It draws nothing and knows no keys, so its tests need no screen. *)

type t = int

let start = 7

(* One less, down to 0. *)
let less count = max 0 (count - 1)

(* One more, up to 65535. *)
let more count = min 65535 (count + 1)

let reset _ = 0
