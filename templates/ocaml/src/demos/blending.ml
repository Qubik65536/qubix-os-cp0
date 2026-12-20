(* Blending: a colour laid over another at a chosen opacity. *)

let alpha = ref 128

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some (Ui.Left | Ui.Down) -> alpha := max 0 (!alpha - 32)
    | Some (Ui.Right | Ui.Up) -> alpha := min 255 (!alpha + 32)
    | None -> ());
    Stay
  end

(* Blends a rectangle, in logical coordinates, pixel by pixel. *)
let blend_rect (rect : Qubix.rect) color opacity =
  let scale = Qubix.scale () in
  for y = rect.y * scale to ((rect.y + rect.h) * scale) - 1 do
    for x = rect.x * scale to ((rect.x + rect.w) * scale) - 1 do
      Qubix.blend_pixel x y color opacity
    done
  done

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.fill (Qubix.rect 40 34 120 80) theme.main;
  blend_rect (Qubix.rect 110 54 120 80) theme.highlight !alpha;
  Qubix.text 244 60 (Printf.sprintf "%d/255" !alpha) theme.name;
  Qubix.title_bar "blending";
  Qubix.hint_bar [ ("z/c", "opacity"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Blending";
        category = Demo.Drawing;
        file = "blending";
        terms = [ "blendPixel"; "alpha"; "opacity"; "transparency" ];
        use_case = "Mix a colour over what is already drawn, for shadows and highlights.";
        keys = "Z/C lowers or raises the opacity in steps of 32.";
        result = "At 0 the orange square vanishes; at 255 it covers the blue one.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
