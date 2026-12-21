(* Scroll view: text longer than the screen, with a bar that shows where you are. *)

type state = Normal | Disabled

let control = Control.make [| (Normal, "Normal"); (Disabled, "Disabled") |]

let lines =
  [|
    "Qubix keeps every key in reach.";
    "Home shows six tiles a page.";
    "F X Z C move the selection.";
    "Enter opens, Space searches.";
    "Hold Tab to lock the device.";
    "Hold Esc to go Home.";
    "Fn+H shows help anywhere.";
    "Themes give colours to roles.";
    "Apps draw into a framebuffer.";
    "Events arrive on standard input.";
    "The kit does the rest for you.";
    "That is all for now.";
  |]

let visible = 5

(* The first line of the last complete view, where scrolling stops. *)
let last = Array.length lines - visible

let first = ref 0

(* F/X scroll a line and Z/C a page, as in a list. *)
let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let amount = Control.row_step key + (Control.step key * visible) in
      if amount <> 0 && not (Control.refused control) then begin
        first := max 0 (min last (!first + amount));
        control.result <- (if !first = last then "The end" else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let shown = Array.to_list (Array.sub lines !first visible) in
  row () |> fill_width |> gap Medium |> disabled (Control.disabled control)
  |> children
       [
         column () |> grow |> gap Tiny |> children (List.map (fun line -> text line |> color Name) shown);
         scroll_bar ~first:!first ~visible ~total:(Array.length lines) |> background Tile;
       ]
  |> Control.view control ~hints:[ ("f/x", "line"); ("z/c", "page") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Scroll view";
      category = Navigation;
      kind = Recipe;
      file = "scroll_view";
      api = [ "ui.scrollBar" ];
      terms = [ "scroll"; "long text"; "pager" ];
      use_case = "Read text longer than the screen, such as help.";
      keys = "F/X scroll a line, Z/C a page.";
      result = "It stops at the last full view. The bar shows the position.";
    }
    ~handle_key view
