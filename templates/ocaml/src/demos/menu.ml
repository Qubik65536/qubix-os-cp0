(* Menu: the actions for one item. F/X moves, Enter picks. *)

type state = Normal | Compact | Disabled

let control = Control.make [| (Normal, "Normal"); (Compact, "Compact"); (Disabled, "Disabled") |]
let long = [| "Open File"; "Edit Label"; "Move File" |]
let short = [| "View"; "Edit"; "Move" |]
let focus = Qubix.Tabs_state.make ~vertical:true ()
let actions () = if Control.state control = Compact then short else long

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.acts_on_rows key && not (Control.refused control) then begin
        ignore (Qubix.Tabs_state.handle_key focus key (Array.length long));
        control.result <- (if Qubix.is key Qubix.Key.enter then "Picked " ^ (actions ()).(focus.selected) else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  row () |> fill_width |> gap Large |> alignment Start
  |> children
       [
         (* The item the actions apply to, level with the first of them. *)
         row () |> height compact_height |> alignment Center |> child (text "notes.txt" |> color Name);
         menu focus (actions ()) |> grow |> disabled (Control.disabled control);
       ]
  |> Control.view control ~hints:[ ("F/X", "Move"); ("Ent", "Pick") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Menu";
      category = Navigation;
      kind = Component;
      file = "menu";
      api = [ "ui.menu"; "TabsState" ];
      terms = [ "actions"; "context menu"; "app menu" ];
      use_case = "Show the actions for one item, such as a file.";
      keys = "F/X moves, Enter picks.";
      result = "The action applies to the item named beside the menu.";
    }
    ~handle_key view
