(* Stopwatch: start, stop, laps and reset, driven by ticks. *)

let running = ref false
let elapsed = ref 0

(* The newest lap first. *)
let laps = ref []

(* A time as minutes, seconds and tenths. *)
let time ms = Printf.sprintf "%02d:%02d.%d" (ms / 60000) (ms / 1000 mod 60) (ms / 100 mod 10)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.space then running := not !running;
    if Qubix.is key Qubix.Key.enter && !running then laps := List.filteri (fun index _ -> index < 3) (!elapsed :: !laps);
    if Qubix.is key Qubix.Key.backspace && not !running then begin
      elapsed := 0;
      laps := []
    end;
    Stay
  end

let tick_interval () = if !running then Some 100 else None
let tick elapsed_ms = elapsed := !elapsed + elapsed_ms

let view () =
  let open Qubix.Ui in
  hints [ ("Spc", if !running then "Stop" else "Start"); ("Ent", "Lap"); ("Bksp", "Reset") ];
  let count = List.length !laps in
  let lap index ms = text (Printf.sprintf "Lap %d  %s" (count - index) (time ms)) in
  column () |> padding Small |> gap Large
  |> children
       [
         (* The clock font has digits and the colon only, so the tenths are in the system font. *)
         row () |> alignment End
         |> color (if !running then Highlight else Name)
         |> children
              [
                text (Printf.sprintf "%02d:%02d" (!elapsed / 60000) (!elapsed / 1000 mod 60)) |> font Clock;
                text (Printf.sprintf ".%d" (!elapsed / 100 mod 10));
              ];
         column () |> gap Small |> children (List.mapi lap !laps);
       ]
  |> add

let demo =
  Demo.of_view ~tick_interval ~tick
    {
      name = "Stopwatch";
      category = Recipes;
      kind = Recipe;
      file = "stopwatch";
      api = [ "tickInterval"; "tick" ];
      terms = [ "timer"; "lap"; "time" ];
      use_case = "Measure time with ticks: ten a second while running, none while stopped.";
      keys = "Space starts and stops. Enter takes a lap. Backspace resets when stopped.";
      result = "Stopped, the time holds still. Reset only works when stopped.";
    }
    ~handle_key view
