(* Wallpaper: the Qubix cube, or the plain grid of dots, behind the content. *)

let cube = ref true

(* Behind the content: the wallpaper over the whole space between the bars, or the dots alone. *)
let draw_behind cube _ (theme : Qubix.theme) =
  if cube then Qubix.wallpaper Qubix.content
  else begin
    Qubix.clear theme.background;
    Qubix.dots ()
  end

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.nav key <> None then cube := not !cube;
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("z/c", "switch"); ("esc", "back") ];
  paint (draw_behind !cube) |> grow |> padding Small
  |> child (text (if !cube then "the wallpaper" else "the dots alone") |> color Highlight)
  |> add

let demo =
  Demo.of_view
    {
      name = "Wallpaper";
      category = Style;
      file = "wallpaper";
      terms = [ "wallpaper"; "drawDots"; "background"; "cube" ];
      use_case = "Fill space that has no content, such as the end of a short page.";
      keys = "Z/C switches between the cube and the dots.";
      result = "Both use the wallpaper role, so they change with the theme.";
    }
    ~handle_key view
