(* Chart: values over time, with a cursor that reads one exactly. *)

type state = Normal | Line | Disabled

let control = Control.make [| (Normal, "Normal"); (Line, "Line"); (Disabled, "Disabled") |]

(* Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top. *)
let samples = [| -62; -58; -71; -55; -49; -60; -52; -47 |]

let cursor = ref (Array.length samples - 1)

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then cursor := Control.cycle !cursor (Array.length samples) key;
      Stay

let view () =
  let open Qubix.Ui in
  row () |> fill_width |> fill_height |> gap Large
  |> children
       [
         chart samples ~low:(-80) ~high:(-40) ~cursor:!cursor
           ~style:(if Control.state control = Line then Points else Bars)
           ~disabled:(Control.disabled control);
         column () |> justify Center |> gap Small
         |> children [ text (Printf.sprintf "%d dBm" samples.(!cursor)) |> color Name; text "signal" |> font Small ];
       ]
  |> Control.view control ~hints:[ ("z/c", "sample") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Chart";
      category = Data;
      kind = Component;
      file = "chart";
      api = [ "ui.chart" ];
      terms = [ "graph"; "bars"; "line"; "history"; "signal" ];
      use_case = "A history of values, such as Wi-Fi signal.";
      keys = "Z/C moves the cursor.";
      result = "The selected sample gives its exact value beside the chart.";
    }
    ~handle_key view
