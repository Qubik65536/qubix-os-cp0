(* Clipping: drawing past the edge of the screen is safe. The canvas cuts it off. *)

let step = 10
let shape_width = 60
let shape_height = 40
let x = ref 130
let y = ref 60

(* The rectangle at its place on the screen, wherever that is: the canvas cuts it at the edge. *)
let draw_shape x y _ (theme : Qubix.theme) =
  let rect = Qubix.rect x y shape_width shape_height in
  Qubix.fill rect theme.highlight;
  Qubix.stroke rect 2 theme.main

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Qubix.nav key with
    | Some Left -> x := !x - step
    | Some Right -> x := !x + step
    | Some Up -> y := !y - step
    | Some Down -> y := !y + step
    | Some (Enter | Back) | None -> ());
    x := max (-80) (min Qubix.width !x);
    y := max (-60) (min Qubix.height !y);
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("FXZC", "Move"); ("Esc", "Back") ];
  add (paint (draw_shape !x !y) |> grow);
  add (text (Printf.sprintf "x %d  y %d  %d by %d" !x !y shape_width shape_height) |> padding_x Small)

let demo =
  Demo.of_view
    {
      name = "Clipping";
      category = Drawing;
      kind = Helper;
      file = "clipping";
      api = [ "Canvas.fill"; "Canvas.stroke"; "ui.paint" ];
      terms = [ "clip"; "bounds"; "edge"; "offscreen" ];
      use_case = "Shapes can start or end outside the screen, as when scrolling.";
      keys = "F/X/Z/C move the rectangle past each edge.";
      result = "Only the part on screen shows. Negative coordinates are fine.";
    }
    ~handle_key view
