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
  hint "esc" "back";
  let status = Qubix.status () in
  (* The charge sits a frame's width inside the frame. *)
  let charge = box () |> width_percent status.battery |> fill_height |> background (if status.battery <= low then Highlight else Main) in
  let body = box () |> size body_width body_height |> border Main |> border_width frame_width |> padding Small |> child charge in
  column () |> padding Medium |> gap Large
  |> children
       [
         row () |> alignment Center
         |> children
              [
                body;
                box () |> size terminal_width terminal_height |> background Main;
                (* The clock font has digits and the colon only, so the sign is in the system font. *)
                row () |> alignment End |> padding_left Large
                |> children [ text (string_of_int status.battery) |> font Clock |> color Name; text "%" |> color Name ];
              ];
         text (if status.charging then "charging" else "on battery");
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
