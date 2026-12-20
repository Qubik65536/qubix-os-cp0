(* App lifecycle: what the runtime calls, and when. *)

let keys = ref 0
let ticks = ref 0
let running = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    incr keys;
    if Qubix.is key Qubix.Key.space then running := not !running;
    Stay
  end

(* Asks for a tick each second, only while running. *)
let tick_interval () = if !running then Some 1000 else None

let tick (_ : int) = incr ticks

let render (context : Qubix.context) =
  let theme = context.theme in
  Ui.readout theme 0 "Keys" (Printf.sprintf "%d keys" !keys);
  Ui.readout theme 1 "Ticks" (Printf.sprintf "%d s%s" !ticks (if !running then "" else ", paused"));
  ignore (Ui.paragraph 92 "A frame follows every event. With no tick asked for, the app sleeps." theme.text);
  Qubix.title_bar "app lifecycle";
  Qubix.hint_bar [ ("spc", if !running then "pause" else "run"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "App lifecycle";
        category = Demo.Runtime;
        file = "app_lifecycle";
        terms = [ "handleKey"; "render"; "tick"; "tickInterval"; "run"; "quit" ];
        use_case = "An app handles keys and draws frames. Ticks add time.";
        keys = "Space runs or pauses the seconds. Any key counts.";
        result = "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.";
      };
    handle_key;
    render;
    tick_interval;
    tick;
  }
