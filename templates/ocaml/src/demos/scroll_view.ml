(* Scroll view: text longer than the screen, with a bar that shows where you are. *)

type state = Normal | Page | Disabled

let control = Control.make [| (Normal, "Normal"); (Page, "Page"); (Disabled, "Disabled") |]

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

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let step = Control.step key in
      if step <> 0 && not (Control.refused control) then begin
        let amount = if Control.state control = Page then visible else 1 in
        first := max 0 (min last (!first + (step * amount)));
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
  |> Control.view control ~hints:[ ("z/c", "scroll") ]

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
      keys = "Z/C scrolls.";
      result = "It stops at the last full view. The bar shows the position.";
    }
    ~handle_key view
