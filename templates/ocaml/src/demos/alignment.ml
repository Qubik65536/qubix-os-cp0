(* Alignment: text from the left, centred, or from the right. *)

type alignment = Start | Centre | End

let alignment = ref Start
let sample = "Battery 82%"

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Left -> alignment := if !alignment = End then Centre else Start
    | Some Ui.Right -> alignment := if !alignment = Start then Centre else End
    | _ -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let box = Qubix.rect 20 40 280 30 in
  Qubix.stroke box 1 theme.main;
  let y = box.y + 10 in
  (match !alignment with
  | Start -> Qubix.text (box.x + 8) y sample theme.name
  | Centre -> Qubix.text (box.x + ((box.w - Qubix.text_width sample) / 2)) y sample theme.name
  | End -> Qubix.text_right (box.x + box.w - 8) y sample theme.name);
  let code =
    match !alignment with
    | Start -> "starts at x"
    | Centre -> "x + (width - text width) / 2"
    | End -> "ends at the right edge"
  in
  Qubix.text 20 90 code theme.highlight;
  Qubix.title_bar "alignment";
  Qubix.hint_bar [ ("z/c", "align"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Alignment";
        category = Demo.Style;
        file = "alignment";
        terms = [ "drawRightAligned"; "measure"; "centre"; "center" ];
        use_case = "Numbers line up on the right, titles on the left, single words in the middle.";
        keys = "Z/C moves the text left, centre and right.";
        result = "measure gives the width, so centring is plain arithmetic.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
