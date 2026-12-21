(* Motion: a ball you push around, with live physics numbers. It animates with ticks. *)

let size = 10

(* Where the ball moves, in screen pixels: the top of the content box, the full width. *)
let area = Qubix.rect 4 22 312 106

(* Pixels per second, per key press, and the share of speed lost per second. *)
let push = 60.0

let friction = 1.5

(* Kept in single precision, as the kit's numbers are, so every language moves the ball alike. *)
let x = ref 150.0

let y = ref 70.0
let speed_x = ref 0.0
let speed_y = ref 0.0
let paused = ref false
let moving () = Ui.single (Float.abs !speed_x +. Float.abs !speed_y) > 1.0

(* The frame of the area and the ball in it. *)
let draw_area ball_x ball_y rect (theme : Qubix.theme) =
  Qubix.stroke rect 1 theme.main;
  Qubix.fill (Qubix.rect (int_of_float ball_x) (int_of_float ball_y) size size) theme.highlight

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.space then paused := not !paused;
    if Qubix.is key Qubix.Key.enter then begin
      speed_x := 0.0;
      speed_y := 0.0
    end;
    (match Qubix.nav key with
    | Some Left -> speed_x := Ui.single (!speed_x -. push)
    | Some Right -> speed_x := Ui.single (!speed_x +. push)
    | Some Up -> speed_y := Ui.single (!speed_y -. push)
    | Some Down -> speed_y := Ui.single (!speed_y +. push)
    | Some (Enter | Back) | None -> ());
    Stay
  end

(* 50 ticks a second while the ball moves; none while it rests or is paused. *)
let tick_interval () = if (not !paused) && moving () then Some 20 else None

(* Moves the ball, bounces it off the walls and slows it down. *)
let tick elapsed_ms =
  let seconds = Ui.single (float_of_int (min elapsed_ms 100) /. 1000.0) in
  x := Ui.single (!x +. Ui.single (!speed_x *. seconds));
  y := Ui.single (!y +. Ui.single (!speed_y *. seconds));
  let left = float_of_int area.x and top = float_of_int area.y in
  let right = float_of_int (area.x + area.w - size) and bottom = float_of_int (area.y + area.h - size) in
  if !x < left || !x > right then speed_x := -. !speed_x;
  if !y < top || !y > bottom then speed_y := -. !speed_y;
  x := Float.min right (Float.max left !x);
  y := Float.min bottom (Float.max top !y);
  let keep = Float.max 0.0 (Ui.single (1.0 -. Ui.single (friction *. seconds))) in
  speed_x := Ui.single (!speed_x *. keep);
  speed_y := Ui.single (!speed_y *. keep);
  if not (moving ()) then begin
    speed_x := 0.0;
    speed_y := 0.0
  end

let view () =
  let open Qubix.Ui in
  hints [ ("fxzc", "push"); ("spc", "pause"); ("ent", "stop") ];
  let speed = Ui.single (Float.sqrt (Ui.single (Ui.single (!speed_x *. !speed_x) +. Ui.single (!speed_y *. !speed_y)))) in
  let whole value = int_of_float (Float.max 0.0 value) in
  (* The area is the top of the content box, so the ball's numbers are screen pixels. *)
  add (paint (draw_area !x !y) |> height area.h);
  text (Printf.sprintf "x %3d  y %3d  %3d px/s%s" (whole !x) (whole !y) (whole speed) (if !paused then "  paused" else ""))
  |> padding_x Small |> add

let demo =
  Demo.of_view ~tick_interval ~tick
    {
      name = "Motion";
      category = Runtime;
      kind = Helper;
      file = "motion";
      api = [ "tickInterval"; "tick"; "ui.paint" ];
      terms = [ "animation"; "physics" ];
      use_case = "Animation with ticks. The app sleeps when nothing moves.";
      keys = "F/X/Z/C push the ball. Space pauses, Enter stops it.";
      result = "It slows down and stops asking for ticks. Paused, it asks for none.";
    }
    ~handle_key view
