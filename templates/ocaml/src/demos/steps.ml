(* Steps: where you are in a sequence, and what blocks the next step. *)

let states = [| "Normal"; "Error"; "Disabled" |]
let names = [| "Account"; "Network"; "Done" |]
let state = ref 0
let current = ref 0
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let step = Control.step key in
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        current := min !current 1;
        result := ""
    | None when step = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None when step > 0 && !state = 1 && !current = 1 -> result := "Fix Network first"
    | None ->
        current := max 0 (min (Array.length names - 1) (!current + step));
        result := "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index name ->
      let x = 30 + (index * 96) in
      let failed = !state = 1 && index = 1 and reached = index <= !current in
      Qubix.fill (Qubix.rect x 60 16 16) (if failed then theme.highlight else if reached && !state <> 2 then theme.main else theme.tile);
      if index + 1 < Array.length names then Qubix.fill (Qubix.rect (x + 20) 67 72 2) (if index < !current then theme.main else theme.tile);
      Qubix.text (x - 4) 86 name (if index = !current then theme.name else theme.text))
    names;
  Control.frame context ~title:"Steps" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "step") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Steps";
        category = Demo.Navigation;
        file = "steps";
        terms = [ "progress"; "wizard"; "setup"; "stepper" ];
        use_case = "A sequence such as setup: done, current and still to come.";
        keys = "Z/C moves between steps. F/X: Normal, Error and Disabled.";
        result = "An error stops you moving past it until it is fixed.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
