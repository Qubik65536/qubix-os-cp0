(* Wallpaper: the Qubix cube, or a plain background, behind the content. *)

let cube = ref true

(* Behind the content: the wallpaper over the whole space between the bars, or the background
   alone. *)
let draw_behind cube _ (theme : Qubix.theme) =
  if cube then Qubix.wallpaper Qubix.content
  else Qubix.clear theme.background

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
  |> child (text (if !cube then "the wallpaper" else "the plain background") |> color Highlight)
  |> add

let demo =
  Demo.of_view
    {
      name = "Wallpaper";
      category = Style;
      kind = Helper;
      file = "wallpaper";
      api = [ "wallpaper.draw"; "ui.paint" ];
      terms = [ "wallpaper"; "background"; "cube" ];
      use_case = "Fill space that has no content, such as the end of a short page.";
      keys = "Z/C switches between the cube and a plain background.";
      result = "Both use roles of the theme, so they change with it.";
    }
    ~handle_key view
