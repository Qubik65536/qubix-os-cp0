(* Blending: a colour laid over another at a chosen opacity. *)

let alpha = ref 128

(* Blends a rectangle, in logical coordinates, pixel by pixel. *)
let blend_rect (rect : Qubix.rect) color opacity =
  let scale = Qubix.scale () in
  for y = rect.y * scale to ((rect.y + rect.h) * scale) - 1 do
    for x = rect.x * scale to ((rect.x + rect.w) * scale) - 1 do
      Qubix.blend_pixel x y color opacity
    done
  done

(* Two squares, the second blended over the first at the opacity. *)
let draw_squares opacity (rect : Qubix.rect) (theme : Qubix.theme) =
  Qubix.fill (Qubix.rect (rect.x + 36) (rect.y + 12) 120 80) theme.main;
  blend_rect (Qubix.rect (rect.x + 106) (rect.y + 32) 120 80) theme.highlight opacity

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Qubix.nav key with
    | Some (Left | Down) -> alpha := max 0 (!alpha - 32)
    | Some (Right | Up) -> alpha := min 255 (!alpha + 32)
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Opacity"); ("Esc", "Back") ];
  row () |> grow
  |> children [ paint (draw_squares !alpha) |> grow; text (Printf.sprintf "%d/255" !alpha) |> color Name |> padding Large ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Blending";
      category = Drawing;
      kind = Helper;
      file = "blending";
      api = [ "Canvas.blendPixel"; "ui.paint" ];
      terms = [ "alpha"; "opacity"; "transparency" ];
      use_case = "Mix a colour over what is already drawn, for shadows and highlights.";
      keys = "Z/C lowers or raises the opacity in steps of 32.";
      result = "At 0 the orange square vanishes; at 255 it covers the blue one.";
    }
    ~handle_key view
