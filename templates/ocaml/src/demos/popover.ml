(* Popover: a short explanation next to what has the focus. *)

let states = [| "Normal"; "Extended"; "Disabled" |]
let rows = [| "Screen timeout"; "Key sounds"; "Theme" |]
let help = [| "Dims the screen"; "Click per key"; "Screen colours" |]
let state = ref 0
let focus = ref 0
let opened = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then
    (* Close the hint before leaving the page. *)
    if not !opened then Leave
    else begin
      opened := false;
      Stay
    end
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Control.acts key) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        focus := Control.cycle !focus (Array.length rows) key;
        if Qubix.is key Qubix.Key.enter then opened := not !opened);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri (fun index row -> Qubix.list_item (Qubix.rect 4 (46 + (index * 24)) 180 24) Qubix.Icon.none row (index = !focus)) rows;
  if !opened then begin
    let y = 46 + (!focus * 24) in
    let rect = Qubix.rect 190 y 126 (if !state = 1 then 38 else 24) in
    Qubix.fill rect theme.tile;
    Qubix.stroke rect 1 theme.highlight;
    Qubix.text_in Qubix.Small 196 (y + 8) help.(!focus) theme.name;
    if !state = 1 then Qubix.text_in Qubix.Small 196 (y + 22) "Fn+H for more" theme.text
  end;
  Control.frame context ~title:"Popover" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "move"); ("ent", "explain") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Popover";
        category = Demo.Views;
        file = "popover";
        terms = [ "tooltip"; "hint"; "explain"; "help" ];
        use_case = "A short explanation of one setting, next to it.";
        keys = "Z/C moves, Enter shows or hides the hint. F/X: Normal, Extended, Disabled.";
        result = "Esc closes the hint first, then leaves.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
