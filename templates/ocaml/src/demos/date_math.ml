(* Date math: days since 1970 to a date and its weekday. *)

(* Dec 18, 2026, as days since Jan 1, 1970. *)
let days = ref 20805

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Left -> days := max 0 (!days - 1)
    | Some Ui.Right -> days := !days + 1
    | Some Ui.Up -> days := !days + 365
    | Some Ui.Down -> days := max 0 (!days - 365)
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let date = Qubix.date_from_days !days in
  (* The clock font has digits only; a date has letters. *)
  Qubix.text_in Qubix.Mono Ui.left 40 (Qubix.date_print date) theme.name;
  Qubix.text Ui.left 70 (Qubix.date_weekday date) theme.highlight;
  Qubix.text Ui.left 92 (Printf.sprintf "day %d since Jan 1, 1970" !days) theme.text;
  Qubix.text Ui.left 110 (Printf.sprintf "%04d-%02d-%02d" date.year date.month date.day) theme.text;
  Qubix.title_bar "date math";
  Qubix.hint_bar [ ("z/c", "day"); ("f/x", "year"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Date math";
        category = Demo.Runtime;
        file = "date_math";
        terms = [ "Date"; "fromDays"; "weekday"; "print"; "calendar" ];
        use_case = "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.";
        keys = "Z/C moves a day. F/X moves 365 days.";
        result = "Feb 29 appears in leap years only. The weekday follows.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
