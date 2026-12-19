(* Slider: a value between two ends. Z and C step it, Fine steps by one. *)

let states = [| "Normal"; "Fine"; "Disabled" |]
let state = ref 0
let value = ref 70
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
        value := Control.adjust !value (if !state = 1 then 1 else 10) 0 100 key;
        result := if !value = 0 || !value = 100 then "At the end" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let muted = !state = 2 in
  Qubix.text 40 60 "Volume" (if muted then theme.wallpaper else theme.name);
  Qubix.fill (Qubix.rect 40 82 200 4) theme.tile;
  Qubix.fill (Qubix.rect 40 82 (!value * 2) 4) (if muted then theme.wallpaper else theme.main);
  Qubix.fill (Qubix.rect (36 + (!value * 2)) 76 8 16) (if muted then theme.wallpaper else theme.highlight);
  Qubix.text 256 79 (Printf.sprintf "%d%%" !value) theme.name;
  Control.frame context ~title:"Slider" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "-/+") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Slider";
        category = Demo.Fields;
        file = "slider";
        terms = [ "range"; "volume"; "value" ];
        use_case = "A value between two ends, such as volume.";
        keys = "C raises it from 70% to 80%. F/X: Normal, Fine and Disabled.";
        result = "The same key adds one point in Fine and nothing in Disabled.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
