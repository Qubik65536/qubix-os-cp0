(* Switch: turns a setting on or off at once, with the value in words too. *)

let states = [| "Normal"; "Compact"; "Disabled" |]
let state = ref 0
let on = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        on := not !on;
        result := if !on then "Sound muted" else "Sound on");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let muted = !state = 2 in
  let track = Qubix.rect 200 72 36 16 in
  Qubix.fill track (if !on && not muted then theme.main else theme.tile);
  Qubix.stroke track 1 (if muted then theme.wallpaper else theme.main);
  Qubix.fill (Qubix.rect (if !on then 222 else 202) 74 12 12) (if muted then theme.wallpaper else theme.highlight);
  if !state <> 1 then Qubix.text 70 76 "Mute sound" (if muted then theme.wallpaper else theme.name);
  Qubix.text 246 76 (if !on then "on" else "off") theme.text;
  Control.frame context ~title:"Switch" ~states ~state:!state ~result:!result ~hints:[ ("ent", "switch") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Switch";
        category = Demo.Actions;
        file = "switch";
        terms = [ "toggle switch"; "on off"; "setting" ];
        use_case = "A setting that applies at once, such as Mute in Quick Controls.";
        keys = "Enter switches. F/X: Normal, Compact and Disabled.";
        result = "The word on or off repeats the position, even in Compact.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
