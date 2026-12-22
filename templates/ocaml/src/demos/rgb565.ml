(* RGB565: the display has 32 steps of red and blue and 64 of green. *)

let names = [| "Red"; "Green"; "Blue" |]
let step = 4

(* A swatch, large enough to compare two close colours. *)
let swatch_side = 50

let channels = [| 0x56; 0x72; 0x8B |]
let channel = ref 0

(* What the display shows: each channel cut to 5, 6 and 5 bits, then widened again. *)
let shown red green blue =
  ((((red lsr 3) lsl 3) lor (red lsr 5)) lsl 16) lor ((((green lsr 2) lsl 2) lor (green lsr 6)) lsl 8) lor ((blue lsr 3) lsl 3) lor (blue lsr 5)

(* A colour picked by the user, which need not be one of the theme's. *)
let swatch picked = Qubix.Ui.(paint (fun rect _ -> Qubix.fill rect picked) |> size swatch_side swatch_side)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let index = !channel in
    (match Qubix.nav key with
    | Some Up -> channel := (index + 2) mod 3
    | Some Down -> channel := (index + 1) mod 3
    | Some Left -> channels.(index) <- max 0 (channels.(index) - step)
    | Some Right -> channels.(index) <- min 255 (channels.(index) + step)
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("F/X", "Channel"); ("Z/C", "Value"); ("Esc", "Back") ];
  let red = channels.(0) and green = channels.(1) and blue = channels.(2) in
  let value = ((red lsr 3) lsl 11) lor ((green lsr 2) lsl 5) lor (blue lsr 3) in
  let line index name = text (Printf.sprintf "%-6s %3d" name channels.(index)) |> color (if index = !channel then Highlight else Name) in
  column () |> grow |> padding Small |> gap Large
  |> children
       [
         row ()
         |> children
              [
                column () |> grow |> gap Large
                |> children
                     [
                       column () |> gap Small |> children (Array.to_list (Array.mapi line names));
                       text (Printf.sprintf "#%02X%02X%02X -> 0x%04X" red green blue value) |> color Name;
                     ];
                column () |> gap Small
                |> children
                     [
                       row () |> gap Small |> children [ swatch ((red lsl 16) lor (green lsl 8) lor blue); swatch (shown red green blue) ];
                       text "24-Bit   Display" |> font Small;
                     ];
              ];
         text "Dark shades between steps turn green." |> wrap;
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "RGB565";
      category = Drawing;
      kind = Helper;
      file = "rgb565";
      api = [ "Color"; "Canvas.fill"; "ui.paint" ];
      terms = [ "encodeRgb565"; "framebuffer"; "colour depth"; "pixel format" ];
      use_case = "The framebuffer stores each pixel in 16 bits. Pick colours it can show.";
      keys = "F/X picks red, green or blue. Z/C changes it by 4.";
      result = "Small changes often show no difference: they fall within one step.";
    }
    ~handle_key view
