(* Clipboard: copies the selection. An empty selection copies nothing. *)

type state = Normal | No_text | Disabled

let control = Control.make [| (Normal, "Normal"); (No_text, "No Text"); (Disabled, "Disabled") |]
let sample = "Hello Qubix"
let copied = ref false

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then
        if Control.state control = No_text then control.result <- "Nothing is selected to copy."
        else begin
          copied := true;
          control.result <- Printf.sprintf "%d characters are copied." (String.length sample)
        end;
      Stay

let view () =
  let open Qubix.Ui in
  (* The sample is the selection, unless the state has none. It keeps its height either way. *)
  let selection = text sample |> padding_y Tiny in
  if Control.state control <> No_text then selection |> background Main |> color Text_on_main |> ignore;
  column () |> gap Medium |> disabled (Control.disabled control)
  |> children
       [
         row () |> alignment Center |> children [ text "Say "; selection; text " to your friends." ];
         text ("Clipboard: " ^ if !copied then sample else "Empty") |> color Name;
       ]
  |> Control.view control ~hints:[ ("Ent", "Copy") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Clipboard";
      category = Actions;
      kind = Simulation;
      file = "clipboard";
      api = [];
      terms = [ "copy"; "paste"; "selection" ];
      use_case = "Copy what is selected, for pasting elsewhere.";
      keys = "Enter copies.";
      result = "It pretends: the copy stays in the demo.";
    }
    ~handle_key view
