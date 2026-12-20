(* Device status: everything the host reports, in one readout. *)

let handle_key (key : Qubix.key) : Demo.reply = if key.down && Qubix.is key Qubix.Key.esc then Leave else Stay

let render (context : Qubix.context) =
  let theme = context.theme and status = context.status in
  let date = { Qubix.year = status.year; month = status.month; day = status.day } in
  Ui.readout theme 0 "Clock" (Printf.sprintf "%02d:%02d" status.hour status.minute);
  Ui.readout theme 1 "Date" (Qubix.date_print date);
  Ui.readout theme 2 "Battery" (Printf.sprintf "%d%%%s" status.battery (if status.charging then " +" else ""));
  Ui.readout theme 3 "Wi-Fi" (Printf.sprintf "%d of 4" status.wifi);
  Ui.readout theme 4 "Up" (Printf.sprintf "%d h %d min" (status.uptime / 60) (status.uptime mod 60));
  Qubix.text Ui.left 28 "the device status" theme.highlight;
  Qubix.title_bar "device status";
  Qubix.hint_bar [ ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Device status";
        category = Demo.Runtime;
        file = "device_status";
        terms = [ "DeviceStatus"; "context"; "clock"; "uptime"; "wifi" ];
        use_case = "Every render gets the device status in its context. No polling needed.";
        keys = "Change values in the emulator panel and watch the readout.";
        result = "Each change arrives as an event and shows in the next frame.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
