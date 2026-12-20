(* Split view: two panes side by side, with a divider you can move. *)

let states = [| "Normal"; "Stacked"; "Disabled" |]
let state = ref 0

(* The left pane's share, in tenths. *)
let share = ref 5
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        (* Keep room for the smaller pane. *)
        share := Control.adjust !share 1 3 7 key;
        result := if !share = 3 || !share = 7 then "Smallest pane reached" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let area = Qubix.rect 4 46 312 80 in
  if !state = 1 then begin
    let top_height = area.h * !share / 10 in
    Qubix.stroke (Qubix.rect area.x area.y area.w top_height) 1 theme.main;
    Qubix.stroke (Qubix.rect area.x (area.y + top_height) area.w (area.h - top_height)) 1 theme.main;
    Qubix.text 12 (area.y + 6) "Files" theme.name;
    Qubix.text 12 (area.y + top_height + 6) "Preview" theme.name
  end
  else begin
    let left_width = area.w * !share / 10 and muted = !state = 2 in
    Qubix.stroke (Qubix.rect area.x area.y left_width area.h) 1 theme.main;
    Qubix.stroke (Qubix.rect (area.x + left_width) area.y (area.w - left_width) area.h) 1 (if muted then theme.wallpaper else theme.main);
    Qubix.fill (Qubix.rect (area.x + left_width - 1) (area.y + 30) 3 20) (if muted then theme.wallpaper else theme.highlight);
    Qubix.text 12 (area.y + 6) "Files" theme.name;
    Qubix.text (area.x + left_width + 8) (area.y + 6) "Preview" theme.name
  end;
  Control.frame context ~title:"Split view" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "resize") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Split view";
        category = Demo.Views;
        file = "split_view";
        terms = [ "panes"; "divider"; "preview"; "columns" ];
        use_case = "Two things side by side, such as files and a preview.";
        keys = "Z/C moves the divider. F/X: Normal, Stacked and Disabled.";
        result = "Neither pane gets smaller than three tenths.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
