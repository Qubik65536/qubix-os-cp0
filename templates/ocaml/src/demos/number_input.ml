(* Number input: a whole number within limits, changed with Z and C. *)

let states = [| "Normal"; "Step 5"; "Disabled" |]
let state = ref 0
let value = ref 1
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
        let before = !value in
        value := Control.adjust !value (if !state = 1 then 5 else 1) 1 99 key;
        result := if !value = before then "Stays within 1 to 99" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text 60 76 "Copies" theme.name;
  Control.box theme 70 60 (Printf.sprintf "- %d +" !value) ~filled:false ~muted:(!state = 2);
  Control.frame context ~title:"Number input" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "-/+") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Number input";
        category = Demo.Fields;
        file = "number_input";
        terms = [ "stepper"; "quantity"; "spin box"; "count" ];
        use_case = "A small quantity, such as the number of copies.";
        keys = "Z/C changes it. F/X: Normal, Step 5 and Disabled.";
        result = "It never leaves 1 to 99, and says so at either end.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
