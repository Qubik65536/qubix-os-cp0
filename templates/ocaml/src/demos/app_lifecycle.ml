(* App lifecycle: what the runtime calls, and when. *)

let labels = [| "Keys"; "Ticks" |]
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

let view () =
  let open Qubix.Ui in
  hints [ ("spc", if !running then "pause" else "run"); ("esc", "back") ];
  let values = [| Printf.sprintf "%d keys" !keys; Printf.sprintf "%d s%s" !ticks (if !running then "" else ", paused") |] in
  column () |> padding Small |> gap Large
  |> children [ description_list labels values; text "A frame follows every event. With no tick asked for, the app sleeps." |> wrap ]
  |> add

let demo =
  Demo.of_view ~tick_interval ~tick
    {
      name = "App lifecycle";
      category = Runtime;
      kind = Helper;
      file = "app_lifecycle";
      api = [ "run"; "handleKey"; "view"; "tickInterval"; "tick" ];
      terms = [ "render"; "quit" ];
      use_case = "An app handles keys and draws frames. Ticks add time.";
      keys = "Space runs or pauses the seconds. Any key counts.";
      result = "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.";
    }
    ~handle_key view
