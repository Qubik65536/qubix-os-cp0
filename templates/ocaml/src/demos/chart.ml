(* Chart: values over time, with a cursor that reads one exactly. *)

let states = [| "Normal"; "Line"; "Disabled" |]
let samples = [| -62; -58; -71; -55; -49; -60; -52; -47 |]
let state = ref 0
let cursor = ref (Array.length samples - 1)
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None -> cursor := Control.cycle !cursor (Array.length samples) key);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let bottom = 118 in
  Array.iteri
    (fun index sample ->
      (* -80 dBm at the bottom, -40 dBm at the top. *)
      let height = (sample + 80) * 64 / 40 and x = 20 + (index * 26) in
      let color = if index = !cursor && !state <> 2 then theme.highlight else theme.main in
      if !state = 1 then Qubix.fill (Qubix.rect (x + 6) (bottom - height - 2) 5 5) color
      else Qubix.fill (Qubix.rect x (bottom - height) 18 height) color)
    samples;
  Qubix.fill (Qubix.rect 16 bottom 214 1) theme.wallpaper;
  Qubix.text 238 60 (Printf.sprintf "%d dBm" samples.(!cursor)) theme.name;
  Qubix.text_in Qubix.Small 238 78 "signal" theme.text;
  Control.frame context ~title:"Chart" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "sample") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Chart";
        category = Demo.Data;
        file = "chart";
        terms = [ "graph"; "bars"; "line"; "history"; "signal" ];
        use_case = "A history of values, such as Wi-Fi signal.";
        keys = "Z/C moves the cursor. F/X: Normal, Line and Disabled.";
        result = "The selected sample gives its exact value beside the chart.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
