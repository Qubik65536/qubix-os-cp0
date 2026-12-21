(* Virtual list: a thousand rows, of which only those in view are made, with list_window. *)

type state = Normal | Jump_100 | Disabled

let control = Control.make [| (Normal, "Normal"); (Jump_100, "Jump 100"); (Disabled, "Disabled") |]
let total = 1000

(* The rows in view, as compact rows under the states and above the result. *)
let rows = 4

let selection = Qubix.List_state.make ~rows ()

(* Moves the selection by a number of rows, such as a page, stopping at the first and the last,
   as ListState.moveBy does in Zig. *)
let move_by steps =
  let target = max 0 (min (total - 1) (selection.selected + steps)) in
  if target <> selection.selected then begin
    selection.selected <- target;
    selection.top <- Qubix.List_state.first selection total
  end

(* F/X move a row and Z/C a page, or 100 rows in Jump 100; Enter jumps to the other end. *)
let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let page = if Control.state control = Jump_100 then 100 else rows in
      let steps = Control.row_step key + (Control.step key * page) in
      let enter = Qubix.is key Qubix.Key.enter in
      if (steps <> 0 || enter) && not (Control.refused control) then begin
        if enter then selection.selected <- (if selection.selected = total - 1 then 0 else total - 1) else move_by steps;
        Qubix.List_state.clamp selection total
      end;
      Stay

let view () =
  let open Qubix.Ui in
  (* Only the rows in view are made; the others never exist. *)
  let first = Qubix.List_state.first selection total in
  let labels = Array.init rows (fun offset -> Printf.sprintf "event %04d" (first + offset + 1)) in
  column () |> fill_width
  |> children
       [
         list_window selection labels ~total ~compact:true ~scroll_bar:true ~disabled:(Control.disabled control);
         text (Printf.sprintf "rows %d to %d of %d" (first + 1) (first + rows) total) |> font Small;
       ]
  |> Control.view control ~hints:[ ("f/x", "row"); ("z/c", "page"); ("ent", "end") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Virtual list";
      category = Data;
      kind = Component;
      file = "virtual_list";
      api = [ "ui.listWindow"; "ListState"; "ListState.moveBy" ];
      terms = [ "long list"; "lazy"; "thousand rows"; "performance" ];
      use_case = "A long list, made only where shown.";
      keys = "F/X move a row, Z/C a page. Enter jumps to the end.";
      result = "Four rows are made at any place. The bar shows where.";
    }
    ~handle_key view
