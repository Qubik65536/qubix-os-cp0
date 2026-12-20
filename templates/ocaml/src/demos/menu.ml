(* Menu: the actions for one item. Z/C moves, Enter picks. *)

let states = [| "Normal"; "Compact"; "Disabled" |]
let long = [| "Open file"; "Edit label"; "Move file" |]
let short = [| "View"; "Edit"; "Move" |]
let state = ref 0
let focus = ref 0
let result = ref ""
let actions () = if !state = 1 then short else long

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
        focus := Control.cycle !focus (Array.length long) key;
        result := if Qubix.is key Qubix.Key.enter then "Picked " ^ (actions ()).(!focus) else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text 20 52 "notes.txt" theme.name;
  Array.iteri
    (fun index action -> Qubix.list_item (Qubix.rect 120 (48 + (index * 24)) 180 24) Qubix.Icon.none action (index = !focus && !state <> 2))
    (actions ());
  Control.frame context ~title:"Menu" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "move"); ("ent", "pick") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Menu";
        category = Demo.Navigation;
        file = "menu";
        terms = [ "actions"; "context menu"; "app menu" ];
        use_case = "The actions for one item, such as a file.";
        keys = "Z/C moves, Enter picks. F/X: Normal, Compact and Disabled.";
        result = "The action applies to the item named beside the menu.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
