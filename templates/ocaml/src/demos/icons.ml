(* Icons: the kit's 24 by 24 icons, one at a time at its real size. *)

let shown = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Qubix.icon_count () in
    (match Ui.direction key with
    | Some (Ui.Left | Ui.Up) -> shown := (!shown + count - 1) mod count
    | Some (Ui.Right | Ui.Down) -> shown := (!shown + 1) mod count
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  (* Centred on the screen, not scaled: icons are drawn pixel for pixel. *)
  Qubix.icon !shown 148 73 theme.icon;
  let name = Qubix.icon_name !shown in
  Qubix.text (160 - (Qubix.text_width name / 2)) 108 name theme.name;
  let position = Printf.sprintf "%d of %d" (!shown + 1) (Qubix.icon_count ()) in
  Qubix.text (160 - (Qubix.text_width position / 2)) 126 position theme.text;
  Qubix.title_bar "icons";
  Qubix.hint_bar [ ("z/c", "browse"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Icons";
        category = Demo.Style;
        file = "icons";
        terms = [ "Icon"; "icon.draw"; "kit/assets/icons"; "icon.txt" ];
        use_case = "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.";
        keys = "Z/C browses every icon.";
        result = "Each icon is centred at 24 by 24 and drawn in the icon role.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
