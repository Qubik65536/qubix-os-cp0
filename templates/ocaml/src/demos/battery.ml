(* Battery: the charge and charging state, as the host reports them. *)

(* The drawing of a battery: its body, the frame around the charge, and the terminal. *)
let body_width = 120

let body_height = 50
let frame_width = 2
let terminal_width = 6
let terminal_height = 20

(* At this charge or less, the charge shows in the highlight colour. *)
let low = 20

let handle_key (key : Qubix.key) : Demo.reply = if key.down && Qubix.is key Qubix.Key.esc then Leave else Stay

let view () =
  let open Qubix.Ui in
  hint "Esc" "Back";
  let status = Qubix.status () in
  (* The charge sits a frame's width inside the frame. While the battery doesn't answer, battery is an old charge. *)
  let charge = box () |> width_percent (if status.battery_unknown then 0 else status.battery) |> fill_height |> background (if status.battery <= low then Highlight else Main) in
  let body = box () |> size body_width body_height |> border Main |> border_width frame_width |> padding Small |> child charge in
  (* The clock font has digits and the colon only, so the sign is in the system font. *)
  let number =
    if status.battery_unknown then text "--%" |> color Name
    else row () |> alignment End |> children [ text (string_of_int status.battery) |> font Clock |> color Name; text "%" |> color Name ]
  in
  (* A full battery takes no current on the charger. *)
  let state =
    if status.battery_unknown then "No Answer" else if status.charging then "Charging" else if status.plugged then "Plugged In" else "On Battery"
  in
  column () |> padding Medium |> gap Large
  |> children
       [
         row () |> alignment Center
         |> children
              [
                body;
                box () |> size terminal_width terminal_height |> background Main;
                row () |> padding_left Large |> children [ number ];
              ];
         text state;
         text "Change both in the emulator panel." |> wrap;
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Battery";
      category = Runtime;
      kind = Helper;
      file = "battery";
      api = [ "Context.status" ];
      terms = [ "battery"; "charging"; "DeviceStatus" ];
      use_case = "Show the real charge. The host sends battery and charging events.";
      keys = "Change the battery and charging in the emulator panel.";
      result = "The next frame shows the new level. At 20% or less the bar turns orange.";
    }
    ~handle_key view
