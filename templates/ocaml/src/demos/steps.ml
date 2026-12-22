(* Steps: where you are in a sequence, and what blocks the next step. *)

type state = Normal | Error | Disabled

let control = Control.make [| (Normal, "Normal"); (Error, "Error"); (Disabled, "Disabled") |]
let names = [| "Account"; "Network"; "Done" |]

(* The step that fails in the Error state. *)
let network = 1

let current = ref 0

(* The guide picked another state. *)
let state_changed () = current := min !current network

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let step = Control.step key in
      if step <> 0 && not (Control.refused control) then
        if step > 0 && Control.state control = Error && !current = network then control.result <- "Fix Network first."
        else begin
          current := max 0 (min (Array.length names - 1) (!current + step));
          control.result <- ""
        end;
      Stay

let view () =
  let failed = if Control.state control = Error then Some network else None in
  Qubix.Ui.steps names !current ?failed ~disabled:(Control.disabled control) |> Control.view control ~hints:[ ("Z/C", "Step") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Steps";
      category = Navigation;
      kind = Component;
      file = "steps";
      api = [ "ui.steps" ];
      terms = [ "progress"; "wizard"; "setup"; "stepper" ];
      use_case = "Show a sequence, such as setup: done, current and still to come.";
      keys = "Z/C moves between steps.";
      result = "An error stops you moving past it until it is fixed.";
    }
    ~handle_key view
