(* Palette: the colour roles of a theme. Apps ask for a role, never for a colour. *)

let themes = [| "default"; "orange" |]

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
    (match Ui.direction key with
    | Some (Ui.Left | Ui.Right) -> theme_index := (!theme_index + 1) mod Array.length themes
    | Some Ui.Up -> role := (!role + count - 1) mod count
    | Some Ui.Down -> role := (!role + 1) mod count
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  (match built_in themes.(!theme_index) with
  | None -> ()
  | Some shown ->
      Array.iteri
        (fun index (name, color_of) ->
          let x = 6 + (index / 5 * 158) and y = 24 + (index mod 5 * 22) in
          let swatch = Qubix.rect x y 18 18 in
          Qubix.fill swatch (color_of shown);
          Qubix.stroke swatch 1 (if index = !role then theme.highlight else theme.main);
          Qubix.text (x + 24) (y + 5) name (if index = !role then theme.highlight else theme.name))
        roles;
      let name, color_of = roles.(!role) in
      let color = color_of shown in
      Qubix.text Ui.left 138
        (Printf.sprintf "%s  %s = #%02X%02X%02X" themes.(!theme_index) name (color lsr 16) ((color lsr 8) land 0xFF) (color land 0xFF))
        theme.text);
  Qubix.title_bar "palette";
  Qubix.hint_bar [ ("f/x", "role"); ("z/c", "theme"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Palette";
        category = Demo.Style;
        file = "palette";
        terms = [ "Theme"; "colour role"; "color"; "theme.main"; "highlight" ];
        use_case = "Ask for a role such as main or highlight. The theme picks the colour.";
        keys = "F/X selects a role. Z/C switches the default and orange themes.";
        result = "The same role has another colour in each theme. The code stays.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
