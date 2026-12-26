(* Device status: everything the host reports, in one readout. *)

let labels = [| "Clock"; "Date"; "Battery"; "Wi-Fi"; "Up" |]
let handle_key (key : Qubix.key) : Demo.reply = if key.down && Qubix.is key Qubix.Key.esc then Leave else Stay

let view () =
  let open Qubix.Ui in
  hint "Esc" "Back";
  let status = Qubix.status () in
  let values =
    [|
      Printf.sprintf "%02d:%02d" status.hour status.minute;
      Qubix.date_print { year = status.year; month = status.month; day = status.day };
      (* While the battery doesn't answer, battery is an old charge. *)
      (if status.battery_unknown then "Unknown"
       else Printf.sprintf "%d%%%s" status.battery (if status.charging then " Charging" else if status.plugged then " Plugged In" else ""));
      Printf.sprintf "%d of 4" status.wifi;
      Printf.sprintf "%d h %d min" (status.uptime / 60) (status.uptime mod 60);
    |]
  in
  column () |> padding Small |> gap Large |> children [ text "The Device Status" |> color Highlight; description_list labels values ] |> add

let demo =
  Demo.of_view
    {
      name = "Device Status";
      category = Runtime;
      kind = Helper;
      file = "device_status";
      api = [ "Context.status"; "ui.descriptionList" ];
      terms = [ "DeviceStatus"; "context"; "clock"; "uptime"; "wifi" ];
      use_case = "Every render gets the device status in its context. No polling needed.";
      keys = "Change values in the emulator panel and watch the readout.";
      result = "Each change arrives as an event and shows in the next frame.";
    }
    ~handle_key view
