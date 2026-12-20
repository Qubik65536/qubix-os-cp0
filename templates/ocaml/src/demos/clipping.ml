(* Clipping: drawing past the edge of the screen is safe. The canvas cuts it off. *)

let x = ref 130
let y = ref 60

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Left -> x := !x - 10
    | Some Ui.Right -> x := !x + 10
    | Some Ui.Up -> y := !y - 10
    | Some Ui.Down -> y := !y + 10
    | None -> ());
    x := max (-80) (min Qubix.width !x);
    y := max (-60) (min Qubix.height !y);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.fill (Qubix.rect !x !y 60 40) theme.highlight;
  Qubix.stroke (Qubix.rect !x !y 60 40) 2 theme.main;
  Qubix.text Ui.left 136 (Printf.sprintf "x %d  y %d  60 by 40" !x !y) theme.text;
  Qubix.title_bar "clipping";
  Qubix.hint_bar [ ("fxzc", "move"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Clipping";
        category = Demo.Drawing;
        file = "clipping";
        terms = [ "clip"; "bounds"; "edge"; "offscreen" ];
        use_case = "Shapes can start or end outside the screen, as when scrolling.";
        keys = "F/X/Z/C move the rectangle past each edge.";
        result = "Only the part on screen shows. Negative coordinates are fine.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
