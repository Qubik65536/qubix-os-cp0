(* Time field: hours and minutes that wrap around midnight in both directions. *)

type state = Normal | Hours | Disabled

let control = Control.make [| (Normal, "Normal"); (Hours, "Hours"); (Disabled, "Disabled") |]
let day = 24 * 60
let minutes = ref ((23 * 60) + 58)

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let step = Control.step key in
      if step <> 0 && not (Control.refused control) then begin
        let next = !minutes + (step * if Control.state control = Hours then 60 else 1) in
        control.result <- (if next < 0 || next >= day then "Crossed Midnight" else "");
        minutes := (next + day) mod day
      end;
      Stay

let view () =
  let open Qubix.Ui in
  column () |> alignment Center |> gap Medium |> disabled (Control.disabled control)
  |> children [ text (Printf.sprintf "%02d:%02d" (!minutes / 60) (!minutes mod 60)) |> font Clock |> color Name; text "Alarm" ]
  |> Control.view control ~hints:[ ("Z/C", "-/+") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Time Field";
      category = Fields;
      kind = Recipe;
      file = "time_field";
      api = [];
      terms = [ "clock"; "alarm"; "hours"; "minutes" ];
      use_case = "Set a time of day, such as an alarm.";
      keys = "C passes 23:59 to 00:00.";
      result = "It wraps at midnight both ways and says so.";
    }
    ~handle_key view
