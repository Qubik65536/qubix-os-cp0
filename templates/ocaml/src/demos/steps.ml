(* Steps: where you are in a sequence, and what blocks the next step. *)

type state = Normal | Error | Disabled

let control = Control.make [| (Normal, "Normal"); (Error, "Error"); (Disabled, "Disabled") |]
let names = [| "Account"; "Network"; "Done" |]

(* The step that fails in the Error state. *)
let network = 1

let current = ref 0

let handle_key key : Demo.reply =
  match Control.handle_key control key with
  | Some reply ->
      if control.changed then current := min !current network;
      reply
  | None ->
      let step = Control.step key in
      if step <> 0 && not (Control.refused control) then
        if step > 0 && Control.state control = Error && !current = network then control.result <- "Fix Network first"
        else begin
          current := max 0 (min (Array.length names - 1) (!current + step));
          control.result <- ""
        end;
      Stay

let view () =
  let failed = if Control.state control = Error then Some network else None in
  Qubix.Ui.steps names !current ?failed ~disabled:(Control.disabled control) |> Control.view control ~hints:[ ("z/c", "step") ]

let demo =
  Demo.of_view
    {
      name = "Steps";
      category = Navigation;
      file = "steps";
      terms = [ "progress"; "wizard"; "setup"; "stepper" ];
      use_case = "A sequence such as setup: done, current and still to come.";
      keys = "Z/C moves between steps. F/X: Normal, Error and Disabled.";
      result = "An error stops you moving past it until it is fixed.";
    }
    ~handle_key view
