(* Motion: a ball you push around, with live physics numbers. It animates with ticks. *)

let size = 10
let area = Qubix.rect 4 22 312 106

(* Pixels per second, per key press, and the share of speed lost per second. *)
let push = 60.0
let friction = 1.5
let x = ref 150.0
let y = ref 70.0
let speed_x = ref 0.0
let speed_y = ref 0.0
let paused = ref false
let moving () = Float.abs !speed_x +. Float.abs !speed_y > 1.0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.space then paused := not !paused;
    if Qubix.is key Qubix.Key.enter then begin
      speed_x := 0.0;
      speed_y := 0.0
    end;
    (match Ui.direction key with
    | Some Ui.Left -> speed_x := !speed_x -. push
    | Some Ui.Right -> speed_x := !speed_x +. push
    | Some Ui.Up -> speed_y := !speed_y -. push
    | Some Ui.Down -> speed_y := !speed_y +. push
    | None -> ());
    Stay
  end

(* 50 ticks a second while the ball moves; none while it rests or is paused. *)
let tick_interval () = if (not !paused) && moving () then Some 20 else None

(* Moves the ball, bounces it off the walls and slows it down. *)
let tick elapsed_ms =
  let seconds = float_of_int (min elapsed_ms 100) /. 1000.0 in
  x := !x +. (!speed_x *. seconds);
  y := !y +. (!speed_y *. seconds);
  let left = float_of_int area.x and top = float_of_int area.y in
  let right = float_of_int (area.x + area.w - size) and bottom = float_of_int (area.y + area.h - size) in
  if !x < left || !x > right then speed_x := -. !speed_x;
  if !y < top || !y > bottom then speed_y := -. !speed_y;
  x := Float.min right (Float.max left !x);
  y := Float.min bottom (Float.max top !y);
  let keep = Float.max 0.0 (1.0 -. (friction *. seconds)) in
  speed_x := !speed_x *. keep;
  speed_y := !speed_y *. keep;
  if not (moving ()) then begin
    speed_x := 0.0;
    speed_y := 0.0
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.stroke area 1 theme.main;
  Qubix.fill (Qubix.rect (int_of_float !x) (int_of_float !y) size size) theme.highlight;
  let speed = Float.sqrt ((!speed_x *. !speed_x) +. (!speed_y *. !speed_y)) in
  Qubix.text Ui.left 136
    (Printf.sprintf "x %3d  y %3d  %3d px/s%s" (int_of_float !x) (int_of_float !y) (int_of_float speed) (if !paused then "  paused" else ""))
    theme.text;
  Qubix.title_bar "motion";
  Qubix.hint_bar [ ("fxzc", "push"); ("spc", "pause"); ("ent", "stop") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Motion";
        category = Demo.Runtime;
        file = "motion";
        terms = [ "tick"; "tick_interval"; "animation"; "physics" ];
        use_case = "Animation with tick_interval and tick. The app sleeps when nothing moves.";
        keys = "F/X/Z/C push the ball. Space pauses, Enter stops it.";
        result = "It slows down and stops asking for ticks. Paused, it asks for none.";
      };
    handle_key;
    render;
    tick_interval = tick_interval;
    tick = tick;
  }
