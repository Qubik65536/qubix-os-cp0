(* Diff: what changed, with old and new values together. *)

type state = Normal | Inline | Disabled

let control = Control.make [| (Normal, "Normal"); (Inline, "Inline"); (Disabled, "Disabled") |]

(* Each change: the setting, its old value and its new one. *)
let changes = [| ("timeout", "2 min", "5 min"); ("theme", "default", "orange"); ("sounds", "on", "off") |]

let selected = ref 0

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.row_step key <> 0 && not (Control.refused control) then selected := Control.cycle_rows !selected (Array.length changes) key;
      Stay

let view () =
  let open Qubix.Ui in
  (* Inline puts both values in one column, the old one first. *)
  let together = Control.state control = Inline in
  let row (setting, old, next) = if together then [| setting; old ^ " -> " ^ next |] else [| setting; old; next |] in
  let columns =
    if together then [| table_column (); table_column ~color:Name () |]
    else [| table_column (); table_column ~color:Muted (); table_column ~color:Highlight () |]
  in
  let off = Control.disabled control in
  table columns (Array.map row changes) ?selected:(if off then None else Some !selected) ~disabled:off
  |> fill_width
  |> Control.view control ~hints:[ ("f/x", "line") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Diff";
      category = Data;
      kind = Recipe;
      file = "diff";
      api = [ "ui.table"; "TableColumn" ];
      terms = [ "changes"; "compare"; "before after"; "review" ];
      use_case = "Review changes before applying them, such as settings.";
      keys = "F/X selects a change.";
      result = "Old and new values stay on the same line in both layouts.";
    }
    ~handle_key view
