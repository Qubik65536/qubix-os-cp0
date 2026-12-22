(* Spinner: work of unknown length. It turns only while the job runs. *)

type state = Normal | Retry | Disabled

let control = Control.make [| (Normal, "Normal"); (Retry, "Retry"); (Disabled, "Disabled") |]

(* Milliseconds between frames while it turns: 20 a second. *)
let frame_ms = 50

(* Milliseconds for the ring to turn one radian. *)
let ms_per_radian = 150.0

let running = ref false

(* Kept in single precision, as the kit's angles are. *)
let angle = ref 0.0

(* The guide picked another state. *)
let state_changed () =
  running := false;
  if Control.state control = Retry then control.result <- "The refresh failed. Enter retries."

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        running := not !running;
        control.result <- (if !running then "Refreshing" else "Stopped")
      end;
      Stay

(* Idle, it asks for no ticks, so the app sleeps. *)
let tick_interval () = if !running then Some frame_ms else None

let tick elapsed_ms = angle := Ui.single (!angle +. Ui.single (float_of_int elapsed_ms /. ms_per_radian))

let view () =
  Qubix.Ui.spinner !angle ~running:!running |> Control.view control ~hints:[ ("Ent", if !running then "Stop" else "Start") ]

let demo =
  Demo.of_view ~tick_interval ~tick ~states:(Control.states control ~state_changed)
    {
      name = "Spinner";
      category = Feedback;
      kind = Component;
      file = "spinner";
      api = [ "ui.spinner" ];
      terms = [ "loading"; "busy"; "activity"; "refresh" ];
      use_case = "Show work of unknown length, such as refreshing the Store.";
      keys = "Enter starts or stops.";
      result = "Stopped, it asks for no ticks, so the app sleeps.";
    }
    ~handle_key view
