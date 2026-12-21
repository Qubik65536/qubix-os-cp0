(* Tests of Counter: each gives it keys and checks the model it gives back. *)

open Qubix
open Screens

let check label condition = if not condition then failwith ("failed: " ^ label)

(* A fresh press of a named key, such as Key.enter, or of a letter. *)
let key named = { named; character = '\000'; down = true; ctrl = false; alt = false; shift = false; fn = false; repeat = false; sym = false }
let typed character = { (key Key.character) with character }

(* Gives the keys to the counter in turn: the model after them, and the last action. *)
let press model keys = List.fold_left (fun (model, _) key -> Counter.update model key) (model, Action.Stay) keys

let test_count () =
  let more, _ = press (Counter.init ()) [ typed 'c' ] in
  check "C adds one" (more.value = 8);
  let less, _ = press more [ typed 'z' ] in
  check "Z takes one away" (less.value = 7)

let test_limits () =
  let lowest, _ = press { (Counter.init ()) with value = 0 } [ key Key.left ] in
  check "0 is the least" (lowest.value = 0);
  let one, _ = press lowest [ key Key.right ] in
  check "Right adds one" (one.value = 1);
  let highest, _ = press { (Counter.init ()) with value = 65535 } [ key Key.right ] in
  check "65535 is the most" (highest.value = 65535)

let test_reset () =
  let kept, _ = press (Counter.init ()) [ key Key.enter; key Key.enter ] in
  check "Keep keeps the count" (kept.question = None && kept.value = 7);
  let reset, _ = press kept [ key Key.enter; typed 'c'; key Key.enter ] in
  check "Reset sets it to 0" (reset.value = 0)

let test_leave () =
  let closed, action = press (Counter.init ()) [ key Key.enter; key Key.esc ] in
  check "Esc closes the question" (closed.question = None && action = Action.Stay);
  check "Esc goes back" (snd (press closed [ key Key.esc ]) = Action.Back)

let () =
  test_count ();
  test_limits ();
  test_reset ();
  test_leave ();
  print_endline "counter: all tests passed"
