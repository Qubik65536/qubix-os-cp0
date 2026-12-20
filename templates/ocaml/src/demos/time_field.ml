(* Time field: hours and minutes that wrap around midnight in both directions. *)

let states = [| "Normal"; "Hours"; "Disabled" |]
let day = 24 * 60
let state = ref 0
let minutes = ref ((23 * 60) + 58)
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
    | None ->
        let next = !minutes + (Control.step key * (if !state = 1 then 60 else 1)) in
        result := if next < 0 || next >= day then "Crossed midnight" else "";
        (* OCaml's mod keeps the sign, so add a day before wrapping. *)
        minutes := (next + day) mod day);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let text = Printf.sprintf "%02d:%02d" (!minutes / 60) (!minutes mod 60) in
  Qubix.text_in Qubix.Clock (160 - (Qubix.measure Qubix.Clock text / 2)) 64 text (if !state = 2 then theme.wallpaper else theme.name);
  Qubix.text 108 100 "Alarm" theme.text;
  Control.frame context ~title:"Time field" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "-/+") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Time field";
        category = Demo.Fields;
        file = "time_field";
        terms = [ "clock"; "alarm"; "hours"; "minutes" ];
        use_case = "A time of day, such as an alarm.";
        keys = "C passes 23:59 to 00:00. F/X: Normal, Hours and Disabled.";
        result = "It wraps at midnight both ways and says so.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
