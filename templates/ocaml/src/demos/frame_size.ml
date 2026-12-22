(* Frame size: the bytes of one frame at each render scale. *)

(* Bytes of a pixel in RGB565. *)
let pixel_bytes = 2

(* The scales the emulator may ask for. The device stays at 1. *)
let largest_scale = 4

let chosen = ref 1

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Qubix.nav key with
    | Some (Left | Up) -> chosen := max 1 (!chosen - 1)
    | Some (Right | Down) -> chosen := min largest_scale (!chosen + 1)
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Scale"); ("Esc", "Back") ];
  let line index =
    let scale = index + 1 in
    let bytes = Qubix.width * Qubix.height * scale * scale * pixel_bytes in
    text (Printf.sprintf "%dx  %4d by %3d  %7d bytes" scale (Qubix.width * scale) (Qubix.height * scale) bytes)
    |> color (if scale = !chosen then Highlight else Name)
  in
  column () |> padding Small |> gap Large
  |> children
       [
         column () |> gap Small |> children (List.init largest_scale line);
         column () |> gap Small
         |> children
              [
                text (Printf.sprintf "This Frame: %dx, %d bytes" (Qubix.scale ()) (Qubix.frame_size ()));
                text "The emulator's zoom changes the scale." |> wrap;
              ];
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Frame Size";
      category = Drawing;
      kind = Helper;
      file = "frame_size";
      api = [ "Canvas.frameSize"; "width"; "height" ];
      terms = [ "scale"; "setScale"; "resolution" ];
      use_case = "Apps draw in 320 by 170 logical pixels. The host may ask for more.";
      keys = "Z/C picks a scale. Change the zoom in the emulator panel too.";
      result = "Twice the scale means four times the bytes.";
    }
    ~handle_key view
