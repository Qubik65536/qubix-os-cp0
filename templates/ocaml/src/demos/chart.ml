(* Chart: values over time, with a cursor that reads one exactly. Dense shows 30
   samples with a small gap, labelled guide lines and a threshold. *)

type state = Normal | Line | Dense | Disabled

let control = Control.make [| (Normal, "Normal"); (Line, "Line"); (Dense, "Dense"); (Disabled, "Disabled") |]

(* Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top. *)
let samples = [| -62; -58; -71; -55; -49; -60; -52; -47 |]

(* One sample a day for the Dense state, where those from -50 up stand out. *)
let month =
  [| -68; -66; -71; -64; -62; -67; -73; -70; -65; -58; -54; -57; -63; -69; -74;
     -72; -66; -61; -55; -49; -46; -51; -59; -65; -68; -62; -56; -52; -48; -53 |]

let guides = [| (-50, "-50"); (-70, "-70") |]
let shown () = if Control.state control = Dense then month else samples
let cursor = ref (Array.length samples - 1)
let state_changed () = cursor := Array.length (shown ()) - 1

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then cursor := Control.cycle !cursor (Array.length (shown ())) key;
      Stay

let view () =
  let dense = Control.state control = Dense in
  let open Qubix.Ui in
  row () |> fill_width |> fill_height |> gap Large
  |> children
       [
         chart (shown ()) ~low:(-80) ~high:(-40) ~cursor:!cursor
           ?threshold:(if dense then Some (-50) else None)
           ~style:(if Control.state control = Line then Points else Bars)
           ~gap:(if dense then Tiny else Medium)
           ~guides:(if dense then guides else [||])
           ~unlit:(if dense then Icon else Main)
           ~disabled:(Control.disabled control);
         column () |> justify Center |> gap Small
         |> children [ text (Printf.sprintf "%d dBm" (shown ()).(!cursor)) |> color Name; text "Signal" |> font Small ];
       ]
  |> Control.view control ~hints:[ ("Z/C", "Sample") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Chart";
      category = Data;
      kind = Component;
      file = "chart";
      api = [ "ui.chart" ];
      terms = [ "graph"; "bars"; "line"; "history"; "signal" ];
      use_case = "Show a history of values, such as Wi-Fi signal.";
      keys = "Z/C moves the cursor.";
      result = "The selected sample gives its exact value beside the chart.";
    }
    ~handle_key view
