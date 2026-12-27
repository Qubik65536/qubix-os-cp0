(* Tests of qubix_stubs.c, which turns OCaml's integers into the smaller ones of the C interface. A
   number that doesn't fit must not arrive as another one that does. adapter_stand_ins.c takes the
   place of the kit and writes down what arrives. *)

open Qubix

external notes : unit -> string = "adapter_notes"

let same label expected got = if expected <> got then failwith (Printf.sprintf "failed: %s: %S, not %S" label got expected)
let check label condition = if not condition then failwith ("failed: " ^ label)

let test_spi () =
  let path = "/dev/spidev0.1" in
  List.iter
    (fun (mode, speed_hz) ->
      check "a mode or a speed that there isn't opens nothing" (spi_open path ~mode ~speed_hz = None);
      same "and the kit isn't asked" "" (notes ()))
    [ (4, 1); (-1, 1); (255, 1); (256, 1); (-256, 1); (0x1_0000_0000, 1); (min_int, 1); (max_int, 1); (0, -1); (0, 0x1_0000_0000); (0, min_int); (0, max_int) ];
  for mode = 0 to 3 do
    check "every mode opens" (spi_open path ~mode ~speed_hz:2_000_000 = Some 2);
    same "as it is" (Printf.sprintf "open /dev/spidev0.1 %d 2000000" mode) (notes ())
  done;
  check "the fastest speed" (spi_open path ~mode:0 ~speed_hz:0xffff_ffff <> None);
  same "is given on" "open /dev/spidev0.1 0 4294967295" (notes ())

let test_dates () =
  let days number = ignore (date_from_days number); notes () in
  same "the first day" "days 0" (days 0);
  same "the day before it" "days 0" (days (-1));
  same "a day" "days 20805" (days 20805);
  same "more than C can count" "days 4294967295" (days 0x1_0000_0005);
  let date year month day = ignore (date_print { year; month; day }); notes () in
  same "a date" "date 2026 12 18" (date 2026 12 18);
  same "no number wraps to another date" "date 65535 255 0" (date (65536 + 2026) 257 (-1));
  ignore (date_weekday { year = -1; month = 0; day = 256 });
  same "nor for its weekday" "date 0 0 255" (notes ())

let test_list () =
  let list = List_state.make ~rows:3 ~scroll:As_needed () in
  list.selected <- 14;
  list.top <- 12;
  List_state.clamp list 5;
  same "the kit gets the whole state" "clamp 14 12 to 5" (notes ());
  check "the list takes the selection and the first row in view" (list.selected = 4 && list.top = 2)

let test_drawings () =
  let missing = Ui.missing_sample in
  ignore (Ui.chart ~low:0 ~high:64_000_000 [| 1000; 64_000_000; missing |]);
  same "a chart gets its values" (Printf.sprintf "chart 0 to 64000000 at %d: 1000 64000000 %d" missing missing) (notes ());
  ignore (Ui.chart ~low:(-3_000_000_000) ~high:5_000_000_000 ~threshold:4_000_000_000 [| 5_000_000_000; -5_000_000_000 |]);
  same "a value past the end is at the end" "chart -2147483647 to 2147483647 at 2147483647: 2147483647 -2147483647" (notes ());
  ignore (Ui.scroll_bar ~first:(-1) ~visible:6 ~total:25_000_000);
  same "a scroll bar starts at the top" "scroll bar 0 6 25000000" (notes ())

let () =
  test_spi ();
  test_dates ();
  test_list ();
  test_drawings ();
  print_endline "qubix_stubs: all tests passed"
