(* Tests of the count and its rules. *)

open Model

let check label condition = if not condition then failwith ("failed: " ^ label)

let test_steps () =
  check "a count starts at 7" (Count.start = 7);
  check "more adds one" (Count.more 7 = 8);
  check "less takes one away" (Count.less 7 = 6)

let test_limits () =
  check "0 is the least" (Count.less 0 = 0);
  check "65535 is the most" (Count.more 65535 = 65535)

let test_reset () = check "a reset sets the count to 0" (Count.reset 7 = 0)

let () =
  test_steps ();
  test_limits ();
  test_reset ();
  print_endline "count: all tests passed"
