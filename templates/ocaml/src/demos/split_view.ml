(* Split view: two panes side by side, with a divider you can move. *)

type state = Normal | Stacked | Disabled

let control = Control.make [| (Normal, "Normal"); (Stacked, "Stacked"); (Disabled, "Disabled") |]

(* The left pane's share, in tenths. Neither pane gets less than three. *)
let smallest = 3

let largest = 10 - smallest
let share = ref 5

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        share := Control.adjust !share 1 smallest largest key;
        control.result <- (if !share = smallest || !share = largest then "Smallest Pane Reached" else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  split_view (text "Files" |> color Name) (text "Preview" |> color Name) ~share:(!share * 10)
    ~stacked:(Control.state control = Stacked) ~disabled:(Control.disabled control)
  |> Control.view control ~hints:[ ("Z/C", "Resize") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Split View";
      category = Views;
      kind = Component;
      file = "split_view";
      api = [ "ui.splitView" ];
      terms = [ "panes"; "divider"; "preview"; "columns" ];
      use_case = "Show two things side by side, such as files and a preview.";
      keys = "Z/C moves the divider.";
      result = "Neither pane gets smaller than three tenths.";
    }
    ~handle_key view
