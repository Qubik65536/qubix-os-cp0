(* Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon. *)

(* Kept in single precision, as the kit's polygon corners are. *)
let angle = ref 0.0
let size = ref 30.0
let tau = Ui.single (2.0 *. Float.pi)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Left -> angle := Ui.single (!angle -. Ui.single 0.2)
    | Some Ui.Right -> angle := Ui.single (!angle +. Ui.single 0.2)
    | Some Ui.Up -> size := Float.min (!size +. 4.0) 50.0
    | Some Ui.Down -> size := Float.max (!size -. 4.0) 10.0
    | None -> ());
    Stay
  end

(* A triangle turned by the angle, around the centre of the right half. *)
let triangle () =
  let corners = Array.make 6 0.0 in
  for index = 0 to 2 do
    let turn = Ui.single (!angle +. Ui.single (Ui.single (float_of_int index *. tau) /. 3.0)) in
    corners.(2 * index) <- Ui.single (230.0 +. Ui.single (!size *. Ui.single (cos turn)));
    corners.((2 * index) + 1) <- Ui.single (76.0 +. Ui.single (!size *. Ui.single (sin turn)))
  done;
  corners

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.fill (Qubix.rect 12 30 60 40) theme.main;
  Qubix.stroke (Qubix.rect 12 80 60 40) 2 theme.main;
  Qubix.corners (Qubix.rect 84 30 60 90) 6 theme.highlight;
  Qubix.polygon (triangle ()) theme.highlight;
  Qubix.text 12 132 "fill  stroke  corners  polygon" theme.text;
  Qubix.title_bar "shapes";
  Qubix.hint_bar [ ("z/c", "turn"); ("f/x", "size"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Shapes";
        category = Demo.Drawing;
        file = "shapes";
        terms = [ "fill"; "stroke"; "strokeCorners"; "fillPolygon"; "Rect" ];
        use_case = "The canvas draws rectangles, outlines, corners and convex polygons.";
        keys = "Z/C turns the triangle. F/X makes it bigger or smaller.";
        result = "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
