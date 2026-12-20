(* Fonts: the three sizes of the kit's monospaced font. *)

let fonts = [| ("kit.small", Qubix.Small); ("kit.mono", Qubix.Mono); ("kit.clock", Qubix.Clock) |]
let chosen = ref 1

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Array.length fonts in
    (match Ui.direction key with
    | Some (Ui.Left | Ui.Up) -> chosen := (!chosen + count - 1) mod count
    | Some (Ui.Right | Ui.Down) -> chosen := (!chosen + 1) mod count
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let name, font = fonts.(!chosen) in
  Qubix.text_in font Ui.left 36 "14:07 Qubix" theme.name;
  Qubix.text Ui.left 84 name theme.highlight;
  Qubix.text Ui.left 102 (Printf.sprintf "advance %d  cap height %d" (Qubix.advance font) (Qubix.cap_height font)) theme.text;
  Qubix.text Ui.left 120 (Printf.sprintf "%d characters a line" (Qubix.width / Qubix.advance font)) theme.text;
  Qubix.title_bar "fonts";
  Qubix.hint_bar [ ("z/c", "font"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Fonts";
        category = Demo.Style;
        file = "fonts";
        terms = [ "mono"; "small"; "clock"; "Font"; "measure"; "text" ];
        use_case = "One typeface in three sizes: small labels, body text and the big clock.";
        keys = "Z/C switches between small, mono and clock.";
        result = "Mono fits 40 characters on a line. Measures stay the same at every scale.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
