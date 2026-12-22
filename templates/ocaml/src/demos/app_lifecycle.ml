(* App lifecycle: what the runtime calls, and when. Events and frames are counted apart, because
   the runtime draws one frame for the keys that arrive together. *)

let labels = [| "Events"; "Frames"; "Ticks" |]

(* Key presses, each one an event. *)
let events = ref 0

(* Frames drawn since the catalogue started: counting is the one thing this view changes, to show
   when frames happen. *)
let frames = ref 0

let ticks = ref 0
let running = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    incr events;
    if Qubix.is key Qubix.Key.space then running := not !running;
    Stay
  end

(* Asks for a tick each second, only while running. *)
let tick_interval () = if !running then Some 1000 else None

let tick (_ : int) = incr ticks

let view () =
  let open Qubix.Ui in
  incr frames;
  hints [ ("Spc", if !running then "Pause" else "Run"); ("Esc", "Back") ];
  let values = [| string_of_int !events; string_of_int !frames; Printf.sprintf "%d s%s" !ticks (if !running then "" else ", Paused") |] in
  column () |> padding Small |> gap Large
  |> children
       [ description_list labels values; text "Keys that come together make one frame. Paused, no tick comes and the app sleeps." |> wrap ]
  |> add

let demo =
  Demo.of_view ~tick_interval ~tick
    {
      name = "App Lifecycle";
      category = Runtime;
      kind = Helper;
      file = "app_lifecycle";
      api = [ "run"; "handleKey"; "view"; "tickInterval"; "tick" ];
      terms = [ "render"; "quit" ];
      use_case = "An app handles keys and draws frames. Ticks add time.";
      keys = "Press keys fast, then Space runs or pauses the seconds.";
      result = "Events can outnumber frames. Paused, nothing ticks.";
    }
    ~handle_key view
