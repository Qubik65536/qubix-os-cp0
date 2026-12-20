(* Title bar: the title on the left; signal, clock and battery on the right. *)

(* A simulated device, so that the demo works without hardware. *)
let wifi = ref 3
let charging = ref false
let full = ref false
let late = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.enter then late := not !late;
    (match Ui.direction key with
    | Some Ui.Left -> wifi := max 0 (!wifi - 1)
    | Some Ui.Right -> wifi := min 4 (!wifi + 1)
    | Some Ui.Up -> full := not !full
    | Some Ui.Down -> charging := not !charging
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let status =
    {
      context.status with
      wifi = !wifi;
      charging = !charging;
      battery = (if !full then 100 else 82);
      hour = (if !late then 23 else 14);
      minute = (if !late then 59 else 7);
    }
  in
  Qubix.title_bar_status "qubix@cp0:~$" status;
  Qubix.text Ui.left 26 "^ live demo: title bar" theme.highlight;
  Ui.readout theme 0 "Wi-Fi  z/c" (Printf.sprintf "%d of 4 bars" !wifi);
  Ui.readout theme 1 "Battery  f" (if !full then "100%" else "82%");
  Ui.readout theme 2 "Charging  x" (if !charging then "on" else "off");
  Ui.readout theme 3 "Clock  ent" (if !late then "23:59" else "14:07");
  Qubix.hint_bar [ ("z/c", "wifi"); ("x", "charge"); ("f", "full"); ("ent", "clock") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Title bar";
        category = Demo.Widgets;
        file = "title_bar";
        terms = [ "drawTitleBar"; "status"; "battery"; "clock" ];
        use_case = "The title names the screen. The right side shows the device.";
        keys = "Z/C: Wi-Fi bars. F: full battery. X: charging. Enter: a later clock.";
        result = "The clock stays put whatever the battery shows. No bars: Wi-Fi off.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
