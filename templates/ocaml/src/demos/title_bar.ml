(* Title bar: the title on the left; signal, clock and battery on the right. *)

let labels = [| "Wi-Fi  z/c"; "Battery  f"; "Charging  x"; "Clock  ent" |]

(* A simulated device, so that the demo works without hardware. *)
let wifi = ref 3
let charging = ref false
let full = ref false
let late = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  match Qubix.nav key with
  | Some Back when key.down -> Leave
  | Some towards when key.down ->
      (match towards with
      | Left -> wifi := max 0 (!wifi - 1)
      | Right -> wifi := min 4 (!wifi + 1)
      | Up -> full := not !full
      | Down -> charging := not !charging
      | Enter -> late := not !late
      | Back -> ());
      Stay
  | _ -> Stay

let view () =
  let open Qubix.Ui in
  title "qubix@cp0:~$";
  status
    {
      (Qubix.status ()) with
      wifi = !wifi;
      charging = !charging;
      battery = (if !full then 100 else 82);
      hour = (if !late then 23 else 14);
      minute = (if !late then 59 else 7);
    };
  hints [ ("z/c", "wifi"); ("x", "charge"); ("f", "full"); ("ent", "clock") ];
  let values =
    [|
      Printf.sprintf "%d of 4 bars" !wifi;
      (if !full then "100%" else "82%");
      (if !charging then "on" else "off");
      (if !late then "23:59" else "14:07");
    |]
  in
  column () |> padding Small |> gap Large
  |> children [ text "^ live demo: title bar" |> color Highlight; description_list labels values ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Title bar";
      category = Widgets;
      kind = Component;
      file = "title_bar";
      api = [ "ui.title"; "drawTitleBar"; "Context.status" ];
      terms = [ "battery"; "clock" ];
      use_case = "The title names the screen. The right side shows the device.";
      keys = "Z/C: Wi-Fi bars. F: full battery. X: charging. Enter: a later clock.";
      result = "The clock stays put whatever the battery shows. No bars: Wi-Fi off.";
    }
    ~handle_key view
