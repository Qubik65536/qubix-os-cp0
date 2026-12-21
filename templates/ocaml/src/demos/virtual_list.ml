(* Virtual list: a thousand rows, of which only the visible ones are drawn. *)

type state = Normal | Jump_100 | Disabled

let control = Control.make [| (Normal, "Normal"); (Jump_100, "Jump 100"); (Disabled, "Disabled") |]
let total = 1000
(* Four rows show. *)
let rows = Qubix.List_state.make ~rows:4 ()

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        let amount = if Control.state control = Jump_100 then 100 else 1 in
        rows.selected <- Control.adjust rows.selected amount 0 (total - 1) key
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  (* Only the rows in view are made; the others never exist. *)
  let first = Qubix.List_state.first rows total in
  let row offset =
    let index = first + offset in
    list_row (item (Printf.sprintf "event %04d" (index + 1))) ~selected:(index = rows.selected && not off) |> height compact_height
  in
  column () |> fill_width |> disabled off
  |> children
       [ column () |> children (List.init rows.rows row); text (Printf.sprintf "drew %d of %d rows" rows.rows total) |> font Small ]
  |> Control.view control ~hints:[ ("z/c", "row") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Virtual list";
      category = Data;
      kind = Recipe;
      file = "virtual_list";
      api = [ "ListState"; "ui.listRow" ];
      terms = [ "long list"; "lazy"; "thousand rows"; "performance" ];
      use_case = "A very long list, such as a log, drawn only where it shows.";
      keys = "Z/C moves a row.";
      result = "Four rows are drawn at any position, from the first to 1000.";
    }
    ~handle_key view
