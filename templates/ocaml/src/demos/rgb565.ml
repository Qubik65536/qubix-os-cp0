(* RGB565: the display has 32 steps of red and blue and 64 of green. *)

let channels = [| 0x56; 0x72; 0x8B |]
let channel = ref 0
let names = [| "red"; "green"; "blue" |]

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Up -> channel := (!channel + 2) mod 3
    | Some Ui.Down -> channel := (!channel + 1) mod 3
    | Some Ui.Left -> channels.(!channel) <- max 0 (channels.(!channel) - 4)
    | Some Ui.Right -> channels.(!channel) <- min 255 (channels.(!channel) + 4)
    | None -> ());
    Stay
  end

(* What the display shows: each channel cut to 5, 6 and 5 bits, then widened again. *)
let shown red green blue =
  let red = ((red lsr 3) lsl 3) lor (red lsr 5)
  and green = ((green lsr 2) lsl 2) lor (green lsr 6)
  and blue = ((blue lsr 3) lsl 3) lor (blue lsr 5) in
  (red lsl 16) lor (green lsl 8) lor blue

let render (context : Qubix.context) =
  let theme = context.theme in
  let red = channels.(0) and green = channels.(1) and blue = channels.(2) in
  (* The colour being studied is the point of this demo, so it cannot come from the theme. *)
  Qubix.fill (Qubix.rect 200 30 50 50) ((red lsl 16) lor (green lsl 8) lor blue);
  Qubix.fill (Qubix.rect 255 30 50 50) (shown red green blue);
  Qubix.text_in Qubix.Small 200 86 "24-bit   display" theme.text;
  Array.iteri
    (fun index name ->
      Qubix.text Ui.left (34 + (index * 18))
        (Printf.sprintf "%-6s %3d" name channels.(index))
        (if index = !channel then theme.highlight else theme.name))
    names;
  let value = ((red lsr 3) lsl 11) lor ((green lsr 2) lsl 5) lor (blue lsr 3) in
  Qubix.text Ui.left 100 (Printf.sprintf "#%02X%02X%02X -> 0x%04X" red green blue value) theme.name;
  ignore (Ui.paragraph 120 "Dark shades between steps turn green." theme.text);
  Qubix.title_bar "rgb565";
  Qubix.hint_bar [ ("f/x", "channel"); ("z/c", "value"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "RGB565";
        category = Demo.Drawing;
        file = "rgb565";
        terms = [ "encodeRgb565"; "framebuffer"; "colour depth"; "pixel format" ];
        use_case = "The framebuffer stores each pixel in 16 bits. Pick colours it can show.";
        keys = "F/X picks red, green or blue. Z/C changes it by 4.";
        result = "Small changes often show no difference: they fall within one step.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
