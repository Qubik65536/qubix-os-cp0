(* Spinner: work of unknown length. It turns only while the job runs. *)

let states = [| "Normal"; "Retry"; "Disabled" |]
let state = ref 0
let running = ref false

(* Kept in single precision, as the kit's polygon corners are. *)
let angle = ref 0.0
let tau = Ui.single (2.0 *. Float.pi)
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        running := false;
        result := if next = 1 then "Refresh failed. Enter retries." else ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        running := not !running;
        result := if !running then "Refreshing" else "Stopped");
    Stay
  end

(* Turns 20 times a second while running. Idle, it asks for nothing. *)
let tick_interval () = if !running then Some 50 else None

let tick elapsed_ms = angle := Ui.single (!angle +. Ui.single (Ui.single (float_of_int elapsed_ms) /. 150.0))

let render (context : Qubix.context) =
  let theme = context.theme in
  for index = 0 to 7 do
    let turn = Ui.single (!angle +. Ui.single (Ui.single (float_of_int index *. tau) /. 8.0)) in
    let x = Ui.single (160.0 +. Ui.single (18.0 *. Ui.single (cos turn))) in
    let y = Ui.single (80.0 +. Ui.single (18.0 *. Ui.single (sin turn))) in
    let color = if !running && index = 0 then theme.highlight else if !running then theme.main else theme.wallpaper in
    Qubix.polygon [| Ui.single (x -. 3.0); y; x; Ui.single (y -. 3.0); Ui.single (x +. 3.0); y; x; Ui.single (y +. 3.0) |] color
  done;
  Control.frame context ~title:"Spinner" ~states ~state:!state ~result:!result ~hints:[ ("ent", if !running then "stop" else "start") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Spinner";
        category = Demo.Feedback;
        file = "spinner";
        terms = [ "loading"; "busy"; "activity"; "refresh" ];
        use_case = "Work of unknown length, such as refreshing the Store.";
        keys = "Enter starts or stops. F/X: Normal, Retry and Disabled.";
        result = "Stopped, it asks for no ticks, so the app sleeps.";
      };
    handle_key;
    render;
    tick_interval = tick_interval;
    tick = tick;
  }
