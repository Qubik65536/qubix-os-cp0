(* Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon. *)

(* Kept in single precision, as the kit's polygon corners are. *)
let angle = ref 0.0

let side = ref 30.0
let tau = Ui.single (2.0 *. Float.pi)

(* A filled and an outlined rectangle, corners, and a triangle turned by the angle around the
   centre of the right half. *)
let draw_shapes angle size (rect : Qubix.rect) (theme : Qubix.theme) =
  Qubix.fill (Qubix.rect (rect.x + 8) (rect.y + 8) 60 40) theme.main;
  Qubix.stroke (Qubix.rect (rect.x + 8) (rect.y + 58) 60 40) 2 theme.main;
  Qubix.corners (Qubix.rect (rect.x + 80) (rect.y + 8) 60 90) 6 theme.highlight;
  let centre_x = float_of_int (rect.x + 226) and centre_y = float_of_int (rect.y + 54) in
  let corners = Array.make 6 0.0 in
  for index = 0 to 2 do
    let turn = Ui.single (angle +. Ui.single (Ui.single (float_of_int index *. tau) /. 3.0)) in
    corners.(2 * index) <- Ui.single (centre_x +. Ui.single (size *. Ui.single (cos turn)));
    corners.((2 * index) + 1) <- Ui.single (centre_y +. Ui.single (size *. Ui.single (sin turn)))
  done;
  Qubix.polygon corners theme.highlight

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Qubix.nav key with
    | Some Left -> angle := Ui.single (!angle -. Ui.single 0.2)
    | Some Right -> angle := Ui.single (!angle +. Ui.single 0.2)
    | Some Up -> side := Float.min (!side +. 4.0) 50.0
    | Some Down -> side := Float.max (!side -. 4.0) 10.0
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Turn"); ("F/X", "Size"); ("Esc", "Back") ];
  add (paint (draw_shapes !angle !side) |> grow);
  add (text "Fill  Stroke  Corners  Polygon" |> padding Small)

let demo =
  Demo.of_view
    {
      name = "Shapes";
      category = Drawing;
      kind = Helper;
      file = "shapes";
      api = [ "Canvas.fill"; "Canvas.stroke"; "Canvas.strokeCorners"; "Canvas.fillPolygon"; "ui.paint" ];
      terms = [ "Rect" ];
      use_case = "The canvas draws rectangles, outlines, corners and convex polygons.";
      keys = "Z/C turns the triangle. F/X makes it bigger or smaller.";
      result = "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.";
    }
    ~handle_key view
