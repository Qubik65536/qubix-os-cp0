(* Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked. *)

type state = Normal | Compact | Disabled

let control = Control.make [| (Normal, "Normal"); (Compact, "Compact"); (Disabled, "Disabled") |]
let tools = [| "Bold"; "Italic"; "Code" |]
let focus = Qubix.Tabs_state.make ()
let active = Array.make (Array.length tools) false

(* A tool: filled while its style applies, framed while it has the focus, so both show at once.
   Disabled, it is filled as none applies, as a disabled switch is. *)
let tool label ~active ~focused ~muted =
  let open Qubix.Ui in
  let box =
    row () |> height row_height |> alignment Center |> padding_x Large |> disabled muted
    |> background (if active && not muted then Main else Tile)
    |> color (if active then Text_on_main else Name)
    |> child (text label)
  in
  if focused then border Highlight box else box

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.acts key && not (Control.refused control) then begin
        ignore (Qubix.Tabs_state.handle_key focus key (Array.length tools));
        if Qubix.is key Qubix.Key.enter then begin
          let index = focus.selected in
          active.(index) <- not active.(index);
          control.result <- (if active.(index) then "Style Applied" else "Style Removed")
        end
      end;
      Stay

let view () =
  let compact = Control.state control = Compact in
  let shown index name =
    let label = if compact then String.sub name 0 1 else name in
    tool label ~active:active.(index) ~focused:(index = focus.selected) ~muted:(Control.disabled control)
  in
  Qubix.Ui.row () |> Qubix.Ui.gap Small
  |> Qubix.Ui.children (Array.to_list (Array.mapi shown tools))
  |> Control.view control ~hints:[ ("Z/C", "Move"); ("Ent", "Apply") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Toolbar";
      category = Actions;
      kind = Recipe;
      file = "toolbar";
      api = [ "TabsState" ];
      terms = [ "formatting"; "tools"; "bold" ];
      use_case = "Offer several actions side by side, such as text styles in Editor.";
      keys = "Z/C moves, Enter applies or removes.";
      result = "Applied styles stay filled while the focus moves on.";
    }
    ~handle_key view
