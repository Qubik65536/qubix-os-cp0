(* Palette: the colour roles of a theme. Apps ask for a role, never for a colour. *)

let themes = [| "default"; "orange" |]

(* The roles in two columns. *)
let per_column = 5

(* The roles: every colour field of a theme, by its name in code. *)
let roles : (string * (Qubix.theme -> Qubix.color)) array =
  [|
    ("main", fun theme -> theme.main);
    ("text_on_main", fun theme -> theme.text_on_main);
    ("highlight", fun theme -> theme.highlight);
    ("background", fun theme -> theme.background);
    ("tile", fun theme -> theme.tile);
    ("selected_tile", fun theme -> theme.selected_tile);
    ("icon", fun theme -> theme.icon);
    ("name", fun theme -> theme.name);
    ("text", fun theme -> theme.text);
    ("wallpaper", fun theme -> theme.wallpaper);
  |]

let theme_index = ref 0
let role = ref 0

(* A theme that comes with the system, found by its name. *)
let built_in name =
  let rec find index =
    if index >= Qubix.theme_count () then None
    else if Qubix.theme_name index = name then Qubix.theme_builtin index
    else find (index + 1)
  in
  find 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Array.length roles in
    (match Qubix.nav key with
    | Some (Left | Right) -> theme_index := (!theme_index + 1) mod Array.length themes
    | Some Up -> role := (!role + count - 1) mod count
    | Some Down -> role := (!role + 1) mod count
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("F/X", "Role"); ("Z/C", "Theme"); ("Esc", "Back") ];
  match built_in themes.(!theme_index) with
  | None -> ()
  | Some shown ->
      let entry index (name, color_of) =
        let chosen = index = !role in
        (* A swatch as high as a compact control, framed in the colour of the screen. It shows a
           colour of the theme on show, which need not be the theme of the screen. *)
        let swatch =
          box () |> size compact_height compact_height
          |> border (if chosen then Highlight else Main)
          |> padding (Px 1)
          |> child (paint (fun rect _ -> Qubix.fill rect (color_of shown)) |> grow)
        in
        row () |> alignment Center |> gap Small |> children [ swatch; text name |> color (if chosen then Highlight else Name) ]
      in
      let entries = Array.mapi entry roles in
      let column_of first = column () |> grow |> gap Small |> children (Array.to_list (Array.sub entries first per_column)) in
      let name, color_of = roles.(!role) in
      let value = color_of shown in
      column () |> grow |> padding_x Tiny
      |> children
           [
             row () |> gap Large |> children [ column_of 0; column_of per_column ];
             spacer ();
             text
               (Printf.sprintf "%s  %s = #%02X%02X%02X" themes.(!theme_index) name (value lsr 16) ((value lsr 8) land 0xFF) (value land 0xFF))
             |> padding_x Small;
           ]
      |> add

let demo =
  Demo.of_view
    {
      name = "Palette";
      category = Style;
      kind = Helper;
      file = "palette";
      api = [ "Theme"; "BuiltInTheme"; "Role" ];
      terms = [ "colour role"; "color"; "theme.main"; "highlight" ];
      use_case = "Ask for a role such as main or highlight. The theme picks the colour.";
      keys = "F/X selects a role. Z/C switches the Default and Orange themes.";
      result = "The same role has another colour in each theme. The code stays.";
    }
    ~handle_key view
