(* Substring search for the tests. *)

(* Where part first occurs in text at or after from, if it does. *)
let index_from text from part =
  let n = String.length text and m = String.length part in
  let rec at i = if i + m > n then None else if String.sub text i m = part then Some i else at (i + 1) in
  at from

let contains text part = Option.is_some (index_from text 0 part)
