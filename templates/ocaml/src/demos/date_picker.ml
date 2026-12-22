(* Date picker: a day that Z and C move, across months and years. *)

type state = Normal | Week | Disabled

let control = Control.make [| (Normal, "Normal"); (Week, "Week"); (Disabled, "Disabled") |]

(* Dec 18, 2026, as days since Jan 1, 1970, where dates start. *)
let days = ref 20805

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let step = Control.step key in
      if step <> 0 && not (Control.refused control) then begin
        let before = Qubix.date_from_days !days in
        days := max 0 (!days + (step * if Control.state control = Week then 7 else 1));
        control.result <- (if (Qubix.date_from_days !days).month <> before.month then "A New Month" else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let date = Qubix.date_from_days !days in
  (* In the system font: the clock font has digits only, and a date has letters. *)
  column () |> alignment Center |> gap Medium |> disabled (Control.disabled control)
  |> children [ text (Qubix.date_print date) |> color Name; text (Qubix.date_weekday date) ]
  |> Control.view control ~hints:[ ("Z/C", "Day") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Date Picker";
      category = Fields;
      kind = Recipe;
      file = "date_picker";
      api = [ "Date.fromDays" ];
      terms = [ "calendar"; "day"; "Date" ];
      use_case = "Pick a day, such as for an event.";
      keys = "Z/C moves a day.";
      result = "Crossing the end of a month says so. Dec 31 leads to Jan 1.";
    }
    ~handle_key view
