(* Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals. *)

let last : Qubix.key option ref = ref None

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    last := Some key;
    Stay
  end

let lamp (theme : Qubix.theme) x label on =
  let rect = Qubix.rect x 40 90 40 in
  if on then Qubix.fill rect theme.main else Qubix.stroke rect 1 theme.main;
  Qubix.text (x + 45 - (Qubix.text_width label / 2)) 55 label (if on then theme.text_on_main else theme.text)

let render (context : Qubix.context) =
  let theme = context.theme in
  let ctrl, alt, capital, name =
    match !last with
    | None -> (false, false, false, "press a key")
    | Some key -> (
        match Qubix.character key with
        | Some character -> (key.ctrl, key.alt, character >= 'A' && character <= 'Z', "key: " ^ String.make 1 character)
        | None -> (key.ctrl, key.alt, false, "key: " ^ Qubix.Key.name key.named))
  in
  lamp theme 10 "ctrl" ctrl;
  lamp theme 115 "alt" alt;
  lamp theme 220 "capital" capital;
  Qubix.text Ui.left 98 name theme.name;
  ignore (Ui.paragraph 118 "Try Ctrl+C, Alt+X and Shift+A." theme.text);
  Qubix.title_bar "modifiers";
  Qubix.hint_bar [ ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Modifiers";
        category = Demo.Input;
        file = "modifiers";
        terms = [ "ctrl"; "alt"; "shift"; "KeyEvent" ];
        use_case = "Shortcuts such as Ctrl+S check the modifier flags of a key event.";
        keys = "Press Ctrl+C, then Alt+X, then Shift+A.";
        result = "Ctrl and Alt light up. Shift has no flag: the character is a capital.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
