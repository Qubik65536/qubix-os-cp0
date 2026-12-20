(* Battery: the charge and charging state, as the host reports them. *)

let handle_key (key : Qubix.key) : Demo.reply = if key.down && Qubix.is key Qubix.Key.esc then Leave else Stay

let render (context : Qubix.context) =
  let theme = context.theme and status = context.status in
  Qubix.stroke (Qubix.rect 20 40 120 50) 2 theme.main;
  Qubix.fill (Qubix.rect 140 55 6 20) theme.main;
  Qubix.fill (Qubix.rect 24 44 (status.battery * 112 / 100) 42) (if status.battery <= 20 then theme.highlight else theme.main);
  Qubix.text_in Qubix.Clock 166 50 (Printf.sprintf "%d%%" status.battery) theme.name;
  Qubix.text 20 104 (if status.charging then "charging" else "on battery") theme.text;
  ignore (Ui.paragraph 122 "Change both in the emulator panel." theme.text);
  Qubix.title_bar "battery";
  Qubix.hint_bar [ ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Battery";
        category = Demo.Runtime;
        file = "battery";
        terms = [ "battery"; "charging"; "DeviceStatus"; "status" ];
        use_case = "Show the real charge. The host sends battery and charging events.";
        keys = "Change the battery and charging in the emulator panel.";
        result = "The next frame shows the new level. At 20% or less the bar turns orange.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
