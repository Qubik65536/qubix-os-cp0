(* Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked. *)

let states = [| "Normal"; "Compact"; "Disabled" |]
let tools = [| "Bold"; "Italic"; "Code" |]
let state = ref 0
let focus = ref 0
let active = Array.make (Array.length tools) false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Control.acts key) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        focus := Control.cycle !focus (Array.length tools) key;
        if Qubix.is key Qubix.Key.enter then begin
          active.(!focus) <- not active.(!focus);
          result := if active.(!focus) then "Style applied" else "Style removed"
        end);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index tool ->
      let label = if !state = 1 then String.sub tool 0 1 else tool in
      let width = if !state = 1 then 30 else 80 in
      let rect = Qubix.rect (160 - (((width * 3) + 8) / 2) + (index * (width + 4))) 66 width 24 in
      Qubix.fill rect (if active.(index) && !state <> 2 then theme.main else theme.tile);
      if index = !focus && !state <> 2 then Qubix.stroke rect 1 theme.highlight;
      Qubix.text
        (rect.x + ((width - Qubix.text_width label) / 2))
        74 label
        (if !state = 2 then theme.wallpaper else if active.(index) then theme.text_on_main else theme.name))
    tools;
  Control.frame context ~title:"Toolbar" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "move"); ("ent", "apply") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Toolbar";
        category = Demo.Actions;
        file = "toolbar";
        terms = [ "formatting"; "tools"; "bold" ];
        use_case = "Several actions side by side, such as text styles in Editor.";
        keys = "Z/C moves, Enter applies or removes. F/X: Normal, Compact and Disabled.";
        result = "Applied styles stay filled while the focus moves on.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
