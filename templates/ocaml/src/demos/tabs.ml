(* Tabs: several documents in one place. Ctrl+Tab moves to the next. *)

type state = Normal | Modified | Disabled

let control = Control.make [| (Normal, "Normal"); (Modified, "Modified"); (Disabled, "Disabled") |]
let documents = [| "Main"; "Notes"; "Log" |]
let shown = Qubix.Tabs_state.make ()

(* The guide picked another state. *)
let state_changed () = shown.disabled <- Control.disabled control

let handle_key (key : Qubix.key) : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let count = Array.length documents in
      let moved =
        if Qubix.is key Qubix.Key.tab && key.ctrl then Qubix.Tabs_state.next shown count
        else Qubix.Tabs_state.handle_key shown key count
      in
      if moved = Some Disabled then ignore (Control.refused control);
      Stay

let view () =
  let open Qubix.Ui in
  (* An asterisk marks the modified document. *)
  let labels = [| "Main"; (if Control.state control = Modified then "Notes*" else "Notes"); "Log" |] in
  column () |> fill_width
  |> children [ tabs shown labels; column () |> border Main |> padding Large |> child (text documents.(shown.selected)) ]
  |> Control.view control ~hints:[ ("Ctrl+Tab", "Next"); ("Z/C", "Move") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Tabs";
      category = Navigation;
      kind = Component;
      file = "tabs";
      api = [ "ui.tabs"; "TabsState"; "TabsState.next" ];
      terms = [ "documents"; "ctrl+tab"; "pages" ];
      use_case = "Keep several documents or views in one place, as in Editor.";
      keys = "Ctrl+Tab or Z/C switches.";
      result = "An asterisk marks a modified document.";
    }
    ~handle_key view
