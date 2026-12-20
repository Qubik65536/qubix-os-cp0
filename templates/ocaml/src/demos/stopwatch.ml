(* Stopwatch: start, stop, laps and reset, driven by ticks. *)

let running = ref false
let elapsed_ms = ref 0

(* The newest lap goes first; three are kept, and the count numbers them. *)
let laps = ref []
let lap_count = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.space then running := not !running;
    if Qubix.is key Qubix.Key.enter && !running then begin
      laps := List.filteri (fun index _ -> index < 3) (!elapsed_ms :: !laps);
      lap_count := min (!lap_count + 1) 3
    end;
    if Qubix.is key Qubix.Key.backspace && not !running then begin
      elapsed_ms := 0;
      laps := [];
      lap_count := 0
    end;
    Stay
  end

let tick_interval () = if !running then Some 100 else None

(* The time stops at the largest 32-bit count instead of wrapping. *)
let tick ms = elapsed_ms := min (!elapsed_ms + ms) 0xFFFF_FFFF

let format ms = Printf.sprintf "%02d:%02d.%d" (ms / 60000) (ms / 1000 mod 60) (ms / 100 mod 10)

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text_in Qubix.Clock Ui.left 32 (format !elapsed_ms) (if !running then theme.highlight else theme.name);
  List.iteri
    (fun index lap -> Qubix.text Ui.left (76 + (index * 18)) (Printf.sprintf "lap %d  %s" (!lap_count - index) (format lap)) theme.text)
    !laps;
  Qubix.title_bar "stopwatch";
  Qubix.hint_bar [ ("spc", if !running then "stop" else "start"); ("ent", "lap"); ("bksp", "reset") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Stopwatch";
        category = Demo.Recipes;
        file = "stopwatch";
        terms = [ "timer"; "tick"; "lap"; "time" ];
        use_case = "Time with ticks: ten a second while running, none while stopped.";
        keys = "Space starts and stops. Enter takes a lap. Backspace resets when stopped.";
        result = "Stopped, the time holds still. Reset only works when stopped.";
      };
    handle_key;
    render;
    tick_interval;
    tick;
  }
