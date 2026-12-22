(* Virtual list: a thousand rows, of which only those in view are made, with list_window. *)

type state = Normal | Jump_100 | Disabled

let control = Control.make [| (Normal, "Normal"); (Jump_100, "Jump 100"); (Disabled, "Disabled") |]
let total = 1000

(* The rows in view, as compact rows under the states and above the result. *)
let rows = 4

let selection = Qubix.List_state.make ~rows ()

(* F/X move a row and Z/C a page, or 100 rows in Jump 100; Enter jumps to the other end. *)
let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let page = if Control.state control = Jump_100 then 100 else rows in
      let steps = Control.row_step key + (Control.step key * page) in
      let enter = Qubix.is key Qubix.Key.enter in
      if (steps <> 0 || enter) && not (Control.refused control) then begin
        if enter then selection.selected <- (if selection.selected = total - 1 then 0 else total - 1) else ignore (Qubix.List_state.move_by selection steps total);
        Qubix.List_state.clamp selection total
      end;
      Stay

let view () =
  let open Qubix.Ui in
  (* Only the rows in view are made; the others never exist. *)
  let first = Qubix.List_state.first selection total in
  let labels = Array.init rows (fun offset -> Printf.sprintf "Event %04d" (first + offset + 1)) in
  column () |> fill_width
  |> children
       [
         list_window selection labels ~total ~compact:true ~scroll_bar:true ~disabled:(Control.disabled control);
         text (Printf.sprintf "Rows %d to %d of %d" (first + 1) (first + rows) total) |> font Small;
       ]
  |> Control.view control ~hints:[ ("F/X", "Row"); ("Z/C", "Page"); ("Ent", "End") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Virtual List";
      category = Data;
      kind = Component;
      file = "virtual_list";
      api = [ "ui.listWindow"; "ListState"; "ListState.moveBy" ];
      terms = [ "long list"; "lazy"; "thousand rows"; "performance" ];
      use_case = "Make a long list only where it shows.";
      keys = "F/X move a row, Z/C a page. Enter jumps to the end.";
      result = "Four rows are made at any place. The bar shows where.";
    }
    ~handle_key view
