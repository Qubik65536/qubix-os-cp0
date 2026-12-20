(* Hit test: which rectangle a point is in, as Rect.contains decides. *)

let targets = [ ("save", Qubix.rect 20 40 80 30); ("cancel", Qubix.rect 120 40 80 30); ("list", Qubix.rect 20 84 180 40) ]
let x = ref 60
let y = ref 55

(* The left and top edges are inside, the right and bottom ones outside. *)
let contains (rect : Qubix.rect) x y = x >= rect.x && y >= rect.y && x < rect.x + rect.w && y < rect.y + rect.h

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Left -> x := !x - 6
    | Some Ui.Right -> x := !x + 6
    | Some Ui.Up -> y := !y - 6
    | Some Ui.Down -> y := !y + 6
    | None -> ());
    x := max 0 (min (Qubix.width - 1) !x);
    y := max 20 (min 150 !y);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let hit = ref "nothing" in
  List.iter
    (fun (name, (rect : Qubix.rect)) ->
      let inside = contains rect !x !y in
      if inside then hit := name;
      Qubix.fill rect (if inside then theme.selected_tile else theme.tile);
      Qubix.stroke rect 1 theme.main;
      Qubix.text (rect.x + 6) (rect.y + 6) name theme.name)
    targets;
  Qubix.fill (Qubix.rect (!x - 5) !y 11 1) theme.highlight;
  Qubix.fill (Qubix.rect !x (!y - 5) 1 11) theme.highlight;
  Qubix.text 216 50 (Printf.sprintf "%d,%d" !x !y) theme.text;
  Qubix.text 216 70 !hit theme.highlight;
  Qubix.title_bar "hit test";
  Qubix.hint_bar [ ("fxzc", "move"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Hit test";
        category = Demo.Drawing;
        file = "hit_test";
        terms = [ "contains"; "Rect"; "pointer"; "mouse" ];
        use_case = "Find what lies under a point, for a pointer or a touch.";
        keys = "F/X/Z/C move the cross over the three areas.";
        result = "An edge pixel counts as inside on the left and top, outside on the right and bottom.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
