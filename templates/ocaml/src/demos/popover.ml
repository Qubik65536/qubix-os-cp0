(* Popover: a short explanation next to what has the focus. *)

type state = Normal | Extended | Disabled

let control = Control.make [| (Normal, "Normal"); (Extended, "Extended"); (Disabled, "Disabled") |]
let rows = [| "Screen timeout"; "Key sounds"; "Theme" |]

(* Short enough for the popover: 16 characters of the small font. *)
let explanations = [| "Dims the screen"; "Click per key"; "Screen colours" |]

let focus = ref 0
let opened = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then
    (* Close the hint before leaving the page. *)
    if not !opened then Leave
    else begin
      opened := false;
      Stay
    end
  else
    match Control.handle_key key with
    | Some reply -> reply
    | None ->
        if Control.acts_on_rows key && not (Control.refused control) then begin
          focus := Control.cycle_rows !focus (Array.length rows) key;
          if Qubix.is key Qubix.Key.enter then opened := not !opened
        end;
        Stay

let view () =
  let open Qubix.Ui in
  let shown = Array.mapi (fun index label -> list_row (item label) ~selected:(index = !focus)) rows in
  let list = column () |> grow |> disabled (Control.disabled control) |> children (Array.to_list shown) in
  (* The rows take half the width, so the popover has room beside them. *)
  row () |> fill_width |> children [ list; spacer () ] |> Control.view control ~hints:[ ("f/x", "move"); ("ent", "explain") ];
  if !opened then
    column () |> font Small
    |> children (text explanations.(!focus) :: (if Control.state control = Extended then [ text "Fn+H for more" |> color Text ] else []))
    |> popover shown.(!focus)

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Popover";
      category = Views;
      kind = Component;
      file = "popover";
      api = [ "ui.popover"; "ui.listRow" ];
      terms = [ "tooltip"; "hint"; "explain"; "help" ];
      use_case = "A short explanation of one setting, next to it.";
      keys = "F/X moves, Enter shows or hides the hint.";
      result = "Esc closes the hint, then leaves.";
    }
    ~handle_key view
