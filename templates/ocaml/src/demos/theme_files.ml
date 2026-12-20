(* Theme files: one line per colour role. A missing or repeated role is an error. *)

let complete =
  String.concat "\n"
    [
      "main = #56728B";
      "text-on-main = #FFFFFF";
      "highlight = #FF7E30";
      "background = #081018";
      "tile = #182029";
      "selected-tile = #56728B";
      "icon = #7490A9";
      "name = #CFDAE2";
      "text = #94A9BA";
      "wallpaper = #2F4252";
      "selected = fill";
    ]

let after start = String.sub complete start (String.length complete - start)

(* Byte ranges of the complete file: 38 to 58 is the highlight line. *)
let samples =
  [|
    ("complete", complete);
    ("no highlight", String.sub complete 0 38 ^ after 58);
    ("main twice", complete ^ "\nmain = #000000");
    ("not a colour", "main = blue\n" ^ after 15);
  |]

let chosen = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Array.length samples in
    (match Ui.direction key with
    | Some (Ui.Left | Ui.Up) -> chosen := (!chosen + count - 1) mod count
    | Some (Ui.Right | Ui.Down) -> chosen := (!chosen + 1) mod count
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let name, source = samples.(!chosen) in
  Qubix.text Ui.left 28 name theme.highlight;
  (* Two columns of the file's lines, then the result of parsing it. *)
  let lines = List.filter (fun line -> line <> "") (String.split_on_char '\n' source) in
  List.iteri
    (fun index line -> if index < 12 then Qubix.text_in Qubix.Small (Ui.left + (index / 6 * 164)) (44 + (index mod 6 * 13)) line theme.text)
    lines;
  let result = match Qubix.theme_parse source with Ok _ -> "parse: ok" | Error error -> "parse: " ^ error in
  Qubix.text Ui.left 130 result theme.name;
  Qubix.title_bar "theme files";
  Qubix.hint_bar [ ("z/c", "sample"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Theme files";
        category = Demo.Style;
        file = "theme_files";
        terms = [ "Theme.parse"; "theme"; ".theme"; "MissingRole"; "DuplicateRole" ];
        use_case = "A theme is a text file, so a new look needs no code. Errors show early.";
        keys = "Z/C shows a complete file, a missing role, a repeated role and a bad colour.";
        result = "Only the complete file parses. The others name what is wrong.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
