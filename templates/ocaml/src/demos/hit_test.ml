(* Hit test: which rectangle a point is in, with Rect.contains. *)

(* Areas on the screen, in screen pixels, as a pointer would see them. *)
let targets = [| ("Save", Qubix.rect 20 40 80 30); ("Cancel", Qubix.rect 120 40 80 30); ("List", Qubix.rect 20 84 180 40) |]

let step = 6

(* The arms of the cross reach this far from the point. *)
let arm = 5

let x = ref 60
let y = ref 55

(* The areas, the one under the point filled, and the cross on the point. *)
let draw_targets x y _ (theme : Qubix.theme) =
  Array.iter
    (fun (name, (rect : Qubix.rect)) ->
      Qubix.fill rect (if Qubix.rect_contains rect x y then theme.selected_tile else theme.tile);
      Qubix.stroke rect 1 theme.main;
      Qubix.text (rect.x + 6) (rect.y + 6) name theme.name)
    targets;
  Qubix.fill (Qubix.rect (x - arm) y ((2 * arm) + 1) 1) theme.highlight;
  Qubix.fill (Qubix.rect x (y - arm) 1 ((2 * arm) + 1)) theme.highlight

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
    x := max 0 (min (Qubix.width - 1) !x);
    y := max 20 (min 150 !y);
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("FXZC", "Move"); ("Esc", "Back") ];
  let hit = match List.find_opt (fun (_, rect) -> Qubix.rect_contains rect !x !y) (Array.to_list targets) with Some (name, _) -> name | None -> "Nothing" in
  (* The readout sits right of the areas, which keep their screen places. *)
  row () |> grow
  |> children
       [
         paint (draw_targets !x !y) |> grow;
         column () |> padding Large |> gap Medium |> children [ text (Printf.sprintf "%d,%d" !x !y); text hit |> color Highlight ];
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Hit Test";
      category = Drawing;
      kind = Recipe;
      file = "hit_test";
      api = [ "Rect.contains"; "Canvas.fill"; "ui.paint" ];
      terms = [ "Rect"; "pointer"; "mouse" ];
      use_case = "Find what lies under a point, for a pointer or a touch.";
      keys = "F/X/Z/C move the cross over the three areas.";
      result = "An edge pixel counts as inside on the left and top, outside on the right and bottom.";
    }
    ~handle_key view
