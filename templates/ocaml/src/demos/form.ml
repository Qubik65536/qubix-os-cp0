(* Form: two fields and a save, with validation that keeps the last good value. *)

type field = Part | Quantity | Save

let name = ref "Washers"
let quantity = ref "12"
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
  match whole_number !quantity with
  | None -> message := "Quantity must be a whole number. Kept the last one."
  | Some _ when !name = "" -> message := "A part needs a name."
  | Some value ->
      saved := value;
      message := "Saved."

let edit text capacity (key : Qubix.key) =
  match Qubix.character key with
  | Some character -> if String.length !text < capacity && not key.ctrl then text := !text ^ String.make 1 character
  | None -> if Qubix.is key Qubix.Key.backspace && !text <> "" then text := String.sub !text 0 (String.length !text - 1)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.tab || Qubix.is key Qubix.Key.down then focus := next !focus
    else if Qubix.is key Qubix.Key.up then focus := previous !focus
    else if Qubix.is key Qubix.Key.enter then (if !focus = Save then save () else focus := next !focus)
    else begin
      (match !focus with Part -> edit name 16 key | Quantity -> edit quantity 5 key | Save -> ());
      message := ""
    end;
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text Ui.left 26 "Part" (if !focus = Part then theme.highlight else theme.text);
  if !focus = Part then Qubix.text_field (Qubix.rect 70 21 246 20) ">" !name else Qubix.text 86 26 !name theme.name;
  Qubix.text Ui.left 52 "Quantity" (if !focus = Quantity then theme.highlight else theme.text);
  if !focus = Quantity then Qubix.text_field (Qubix.rect 86 47 230 20) ">" !quantity else Qubix.text 102 52 !quantity theme.name;
  Qubix.list_item (Qubix.rect 4 74 312 24) Qubix.Icon.none "Save" (!focus = Save);
  Qubix.text Ui.left 106 (Printf.sprintf "stored: %d" !saved) theme.text;
  ignore (Ui.paragraph 122 !message theme.name);
  Qubix.title_bar "form";
  Qubix.hint_bar [ ("tab", "field"); ("ent", "next or save"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Form";
        category = Demo.Recipes;
        file = "form";
        terms = [ "validation"; "fields"; "tab"; "save" ];
        use_case = "Several fields, Tab between them, and checks before saving.";
        keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again.";
        result = "An invalid quantity is refused and the stored value stays.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
