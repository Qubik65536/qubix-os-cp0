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

(* After the part of a text that starts at from. *)
let from_byte text from = String.sub text from (String.length text - from)

let samples =
  [|
    ("Complete", complete);
    ("No Highlight", String.sub complete 0 38 ^ from_byte complete 58);
    ("Main Twice", complete ^ "\nmain = #000000");
    ("Not a Colour", "main = blue\n" ^ from_byte complete 15);
  |]

(* The file shows in two columns of six lines. *)
let per_column = 6

let chosen = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Array.length samples in
    (match Qubix.nav key with
    | Some (Left | Up) -> chosen := (!chosen + count - 1) mod count
    | Some (Right | Down) -> chosen := (!chosen + 1) mod count
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Sample"); ("Esc", "Back") ];
  let name, source = samples.(!chosen) in
  (* The file's lines in two columns, then the result of parsing it. *)
  let lines = List.filteri (fun index _ -> index < 2 * per_column) (List.filter (( <> ) "") (String.split_on_char '\n' source)) in
  let column_of first =
    column () |> grow |> font Small |> children (List.map text (List.filteri (fun index _ -> index / per_column = first) lines))
  in
  let columns = row () |> gap Large |> children (List.init ((List.length lines + per_column - 1) / per_column) column_of) in
  let result = match Qubix.theme_parse source with Ok _ -> "Parse: OK" | Error mistake -> "Parse: " ^ mistake in
  column () |> grow |> padding Small |> gap Medium
  |> children [ text name |> color Highlight; columns; spacer (); text result |> color Name ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Theme Files";
      category = Style;
      kind = Helper;
      file = "theme_files";
      api = [ "Theme.parse" ];
      terms = [ "theme"; ".theme"; "MissingRole"; "DuplicateRole" ];
      use_case = "A theme is a text file, so a new look needs no code. Errors show early.";
      keys = "Z/C shows a complete file, a missing role, a repeated role and a bad colour.";
      result = "Only the complete file parses. The others name what is wrong.";
    }
    ~handle_key view
