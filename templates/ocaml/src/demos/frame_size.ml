(* Frame size: the bytes of one frame at each render scale. *)

let chosen = ref 1

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some (Ui.Left | Ui.Up) -> chosen := max (!chosen - 1) 1
    | Some (Ui.Right | Ui.Down) -> chosen := min (!chosen + 1) 4
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  for scale = 1 to 4 do
    let bytes = Qubix.width * Qubix.height * scale * scale * 2 in
    Qubix.text Ui.left
      (28 + ((scale - 1) * 18))
      (Printf.sprintf "%dx  %4d by %3d  %7d bytes" scale (Qubix.width * scale) (Qubix.height * scale) bytes)
      (if scale = !chosen then theme.highlight else theme.name)
  done;
  Qubix.text Ui.left 110 (Printf.sprintf "this frame: %dx, %d bytes" (Qubix.scale ()) (Qubix.frame_size ())) theme.text;
  ignore (Ui.paragraph 126 "The emulator's zoom changes the scale." theme.text);
  Qubix.title_bar "frame size";
  Qubix.hint_bar [ ("z/c", "scale"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Frame size";
        category = Demo.Drawing;
        file = "frame_size";
        terms = [ "frameSize"; "scale"; "setScale"; "resolution" ];
        use_case = "Apps draw in 320 by 170 logical pixels. The host may ask for more.";
        keys = "Z/C picks a scale. Change the zoom in the emulator panel too.";
        result = "Twice the scale means four times the bytes.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
