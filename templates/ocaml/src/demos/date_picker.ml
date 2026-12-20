(* Date picker: a day that Z and C move, across months and years. *)

let states = [| "Normal"; "Week"; "Disabled" |]
let state = ref 0

(* Dec 18, 2026, as days since 1970. *)
let days = ref 20805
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
        let before = Qubix.date_from_days !days in
        days := max 0 (!days + (Control.step key * (if !state = 1 then 7 else 1)));
        result := if (Qubix.date_from_days !days).month <> before.month then "A new month" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let date = Qubix.date_from_days !days in
  let text = Qubix.date_print date and weekday = Qubix.date_weekday date in
  (* The clock font has digits only; a date has letters. *)
  Qubix.text_in Qubix.Mono (160 - (Qubix.measure Qubix.Mono text / 2)) 70 text (if !state = 2 then theme.wallpaper else theme.name);
  Qubix.text (160 - (Qubix.text_width weekday / 2)) 96 weekday theme.text;
  Control.frame context ~title:"Date picker" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "day") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Date picker";
        category = Demo.Fields;
        file = "date_picker";
        terms = [ "calendar"; "day"; "Date" ];
        use_case = "A day, such as for an event.";
        keys = "Z/C moves a day. F/X: Normal, Week and Disabled.";
        result = "Crossing the end of a month says so. Dec 31 leads to Jan 1.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
