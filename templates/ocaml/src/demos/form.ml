(* Form: two fields and a save, with validation that keeps the last good value. *)

type focus = Part | Quantity | Save

let filled limit text =
  let field = Qubix.field_open limit false in
  Qubix.field_set_text field text;
  field

let name = filled 16 "Washers"
let quantity = filled 5 "12"
let focus = ref Part
let saved = ref 12
let message = ref ""
let next = function Part -> Quantity | Quantity -> Save | Save -> Part
let previous = function Part -> Save | Quantity -> Part | Save -> Quantity

(* A whole number as the kit reads one: an optional sign, digits, and underscores between them.
   Minus is allowed only for zero, since the count cannot be negative. *)
let whole_number text =
  let sign, digits =
    if text <> "" && (text.[0] = '+' || text.[0] = '-') then (text.[0], String.sub text 1 (String.length text - 1)) else ('+', text)
  in
  let length = String.length digits in
  let valid =
    length > 0
    && digits.[0] <> '_'
    && digits.[length - 1] <> '_'
    && String.for_all (fun character -> character = '_' || (character >= '0' && character <= '9')) digits
  in
  if not valid then None
  else
    let value = String.fold_left (fun value character -> if character = '_' then value else (value * 10) + Char.code character - 48) 0 digits in
    if sign = '-' && value <> 0 then None else Some value

let save () =
  match whole_number (Qubix.field_text quantity) with
  | None -> message := "Quantity must be a whole number. The last one is kept."
  | Some _ when Qubix.field_text name = "" -> message := "A part needs a name."
  | Some value ->
      saved := value;
      message := "Saved."

(* A label and its field: a text field with the focus, its text without. *)
let line label label_width field ~focused =
  let open Qubix.Ui in
  row () |> height field_height |> alignment Center |> gap Large |> padding_left Small
  |> children
       [
         text label |> width label_width |> color (if focused then Highlight else Text);
         (if focused then input field ">" else text (Qubix.field_text field) |> color Name |> padding_left Medium);
       ]

(* The text field with the focus, if the focus is on one. *)
let field () = match !focus with Part -> Some name | Quantity -> Some quantity | Save -> None

(* A field that loses the focus drops a word being spelled, so it can't reach the next. *)
let move_focus towards =
  Option.iter Qubix.field_leave (field ());
  focus := towards !focus

(* The focused field gets every key first, releases too, as in the catalogue's search: it types
   Space, and Ctrl+Space switches it to Pinyin. Moving the focus repeats while a key is held;
   Enter and Esc act once for each press. *)
let handle_key (key : Qubix.key) : Demo.reply =
  match Option.map (fun typing -> Qubix.field_key typing key) (field ()) with
  | Some Changed ->
      message := "";
      Stay
  | Some Used -> Stay
  | Some Ignored | None ->
      if not key.down then Stay
      else if Qubix.is key Qubix.Key.tab || Qubix.is key Qubix.Key.down then (
        move_focus next;
        Stay)
      else if Qubix.is key Qubix.Key.up then (
        move_focus previous;
        Stay)
      else if key.repeat then Stay
      else if Qubix.is key Qubix.Key.esc then Leave
      else begin
        if Qubix.is key Qubix.Key.enter then (if !focus = Save then save () else move_focus next);
        Stay
      end

let view () =
  let open Qubix.Ui in
  hints [ ("Tab", "Field"); ("Ent", "Next or Save"); ("Esc", "Back") ];
  let label_width = Qubix.text_width "Quantity" in
  add (line "Part" label_width name ~focused:(!focus = Part));
  add (line "Quantity" label_width quantity ~focused:(!focus = Quantity));
  add (list_row (item "Save") ~selected:(!focus = Save));
  column () |> padding_x Small |> gap Small
  |> children [ text (Printf.sprintf "Stored: %d" !saved); text !message |> wrap |> color Name ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Form";
      category = Recipes;
      kind = Recipe;
      file = "form";
      api = [ "TextField"; "ui.input"; "ui.listRow" ];
      terms = [ "validation"; "fields"; "tab"; "save" ];
      use_case = "Fill several fields, with Tab between them and checks before saving.";
      keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again. Ctrl+Space types Pinyin.";
      result = "An invalid quantity is refused and the stored value stays.";
    }
    ~handle_key view
