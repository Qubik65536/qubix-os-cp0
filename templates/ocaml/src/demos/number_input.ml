(* Number input: a whole number within limits, changed with Z and C. *)

type state = Normal | Step_5 | Disabled

let control = Control.make [| (Normal, "Normal"); (Step_5, "Step 5"); (Disabled, "Disabled") |]
(* The kit's state steps it, stays within its limits and gives the hint. *)
let copies = ref { (Qubix.Range.make ~min:1 ~max:99 1) with keys = Qubix.Bindings.group Qubix.Range.default_keys Less More "-/+" }

(* The guide picked another state. *)
let state_changed () = copies := { !copies with step = (if Control.state control = Step_5 then 5 else 1); disabled = Control.disabled control }

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let next, outcome = Qubix.Range.update !copies key in
      copies := next;
      (match outcome with
      | Qubix.Ignored -> ()
      | Used -> control.result <- (if next.disabled then Control.disabled_result else "It stays within 1 to 99.")
      | Changed -> control.result <- "");
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  Qubix.Hint.add (Qubix.Range.hints !copies);
  row () |> gap Large |> alignment Center |> disabled off
  |> children [ text "Copies" |> color Name; button (Printf.sprintf "- %d +" !copies.value) ~disabled:off ]
  |> Control.view control ~hints:[]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Number Input";
      category = Fields;
      kind = Helper;
      file = "number_input";
      api = [ "StepperState"; "ui.button" ];
      terms = [ "stepper"; "quantity"; "spin box"; "count" ];
      use_case = "Set a small quantity, such as the number of copies.";
      keys = "Z/C changes it.";
      result = "It never leaves 1 to 99, and says so at either end.";
    }
    ~handle_key view
