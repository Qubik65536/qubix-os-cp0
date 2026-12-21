(* Number input: a whole number within limits, changed with Z and C. *)

type state = Normal | Step_5 | Disabled

let control = Control.make [| (Normal, "Normal"); (Step_5, "Step 5"); (Disabled, "Disabled") |]
let lowest = 1
let highest = 99
let value = ref 1

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        let before = !value in
        value := Control.adjust !value (if Control.state control = Step_5 then 5 else 1) lowest highest key;
        control.result <- (if !value = before then "Stays within 1 to 99" else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  row () |> gap Large |> alignment Center |> disabled off
  |> children [ text "Copies" |> color Name; button (Printf.sprintf "- %d +" !value) ~disabled:off ]
  |> Control.view control ~hints:[ ("z/c", "-/+") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Number input";
      category = Fields;
      kind = Recipe;
      file = "number_input";
      api = [ "ui.button" ];
      terms = [ "stepper"; "quantity"; "spin box"; "count" ];
      use_case = "A small quantity, such as the number of copies.";
      keys = "Z/C changes it.";
      result = "It never leaves 1 to 99, and says so at either end.";
    }
    ~handle_key view
