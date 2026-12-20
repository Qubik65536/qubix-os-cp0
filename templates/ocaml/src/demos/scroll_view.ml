(* Scroll view: text longer than the screen, with a bar that shows where you are. *)

let states = [| "Normal"; "Page"; "Disabled" |]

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
let state = ref 0
let first = ref 0
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let last = Array.length lines - visible in
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        let amount = if !state = 1 then visible else 1 in
        (* Stop at the last complete view. *)
        first := max 0 (min last (!first + (Control.step key * amount)));
        result := if !first = last then "The end" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  for index = 0 to visible - 1 do
    Qubix.text Ui.left (48 + (index * 16)) lines.(!first + index) (if !state = 2 then theme.wallpaper else theme.name)
  done;
  let track = Qubix.rect 310 46 4 80 in
  Qubix.fill track theme.tile;
  let total = Array.length lines in
  let thumb_height = track.h * visible / total in
  let thumb_top = track.y + ((track.h - thumb_height) * !first / (total - visible)) in
  Qubix.fill (Qubix.rect track.x thumb_top 4 thumb_height) theme.main;
  Control.frame context ~title:"Scroll view" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "scroll") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Scroll view";
        category = Demo.Navigation;
        file = "scroll_view";
        terms = [ "scroll"; "scrollbar"; "long text"; "pager" ];
        use_case = "Read text longer than the screen, such as help.";
        keys = "Z/C scrolls. F/X: Normal, Page and Disabled.";
        result = "It stops at the last full view. The bar shows the position.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
