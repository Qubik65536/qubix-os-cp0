(* Radio: exactly one of a few choices. A new choice clears the old one. *)

let states = [| "Normal"; "Two choices"; "Disabled" |]
let units = [| "Degrees"; "Radians"; "Gradians" |]
let state = ref 0
let chosen = ref 0
let result = ref ""
let count () = if !state = 1 then 2 else 3

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        chosen := min !chosen (count () - 1);
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        chosen := Control.cycle !chosen (count ()) key;
        result := units.(!chosen));
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let muted = !state = 2 in
  for index = 0 to count () - 1 do
    let y = 54 + (index * 22) in
    Qubix.stroke (Qubix.rect 80 y 14 14) 1 (if muted then theme.wallpaper else theme.main);
    if index = !chosen then Qubix.fill (Qubix.rect 84 (y + 4) 6 6) (if muted then theme.wallpaper else theme.highlight);
    Qubix.text 104 (y + 3) units.(index) (if muted then theme.wallpaper else theme.name)
  done;
  Control.frame context ~title:"Radio" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "choose") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Radio";
        category = Demo.Fields;
        file = "radio";
        terms = [ "Choices"; "option"; "single choice"; "radio button" ];
        use_case = "One of a few choices, all visible, such as the angle unit.";
        keys = "Z/C picks the previous or next. F/X: Normal, Two choices and Disabled.";
        result = "Exactly one is chosen. Fewer choices keep a valid one.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
