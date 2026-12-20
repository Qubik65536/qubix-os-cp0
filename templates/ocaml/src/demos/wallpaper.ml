(* Wallpaper: the Qubix cube, or the plain grid of dots, behind the content. *)

let cube = ref true

(* The area between the title bar and the hint bar. *)
let content = Qubix.rect 0 19 Qubix.width 134

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Ui.direction key <> None || Qubix.is key Qubix.Key.enter then cube := not !cube;
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  if !cube then Qubix.wallpaper content
  else begin
    Qubix.clear theme.background;
    Qubix.dots ()
  end;
  Qubix.text Ui.left 30 (if !cube then "the wallpaper" else "the dots alone") theme.highlight;
  Qubix.title_bar "wallpaper";
  Qubix.hint_bar [ ("z/c", "switch"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Wallpaper";
        category = Demo.Style;
        file = "wallpaper";
        terms = [ "wallpaper"; "drawDots"; "background"; "cube" ];
        use_case = "Fill space that has no content, such as the end of a short page.";
        keys = "Z/C switches between the cube and the dots.";
        result = "Both use the wallpaper role, so they change with the theme.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
