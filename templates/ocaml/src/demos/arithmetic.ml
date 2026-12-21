(* Arithmetic: a tiny calculator. Type an expression, Enter evaluates it. *)

exception Invalid

(* A recursive descent parser: sums of products of factors. *)
let evaluate text =
  let at = ref 0 in
  let rec peek () =
    if !at < String.length text && text.[!at] = ' ' then begin
      incr at;
      peek ()
    end
    else if !at < String.length text then Some text.[!at]
    else None
  in
  let rec sum () =
    let value = ref (product ()) in
    let rec more () =
      match peek () with
      | Some ('+' as sign) | Some ('-' as sign) ->
          incr at;
          let right = product () in
          value := if sign = '+' then !value +. right else !value -. right;
          more ()
      | _ -> ()
    in
    more ();
    !value
  and product () =
    let value = ref (factor ()) in
    let rec more () =
      match peek () with
      | Some ('*' as sign) | Some ('/' as sign) ->
          incr at;
          let right = factor () in
          if sign = '/' && right = 0.0 then raise Invalid;
          value := if sign = '*' then !value *. right else !value /. right;
          more ()
      | _ -> ()
    in
    more ();
    !value
  and factor () =
    match peek () with
    | Some '-' ->
        incr at;
        -.factor ()
    | Some '(' ->
        incr at;
        let value = sum () in
        if peek () <> Some ')' then raise Invalid;
        incr at;
        value
    | _ ->
        let start = !at in
        while !at < String.length text && (match text.[!at] with '0' .. '9' | '.' -> true | _ -> false) do
          incr at
        done;
        if start = !at then raise Invalid;
        (match float_of_string_opt (String.sub text start (!at - start)) with Some value -> value | None -> raise Invalid)
  in
  match sum () with value -> if peek () = None then Some value else None | exception Invalid -> None

(* A number as the shortest decimal that reads back the same, without an exponent: 2.25, 3, 0.1. *)
let decimal value =
  let rec shortest digits =
    let printed = Printf.sprintf "%.*g" digits value in
    if digits >= 17 || float_of_string printed = value then (digits, printed) else shortest (digits + 1)
  in
  let digits, printed = shortest 1 in
  if not (String.contains printed 'e') then printed
  else
    let exponent = int_of_float (Float.floor (Float.log10 (Float.abs value))) in
    Printf.sprintf "%.*f" (max 0 (digits - 1 - exponent)) value

let line = Qubix.field_open 28 false
let answer = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else if Qubix.is key Qubix.Key.enter then begin
    answer :=
      (match evaluate (Qubix.field_text line) with Some value -> "= " ^ decimal value | None -> "? not an expression");
    Stay
  end
  else begin
    (* The line takes characters, even with Alt, Space and Backspace, and nothing else. *)
    if (Qubix.character key <> None && not key.ctrl) || Qubix.is key Qubix.Key.space || Qubix.is key Qubix.Key.backspace then
      ignore (Qubix.field_key line { key with alt = false });
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("ent", "evaluate"); ("bksp", "delete"); ("esc", "back") ];
  add (input line ">");
  column () |> padding Small |> gap Large
  |> children [ text !answer |> color Highlight; text "Try (1 + 2) * 3 / 4, then 1 / 0." |> wrap ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Arithmetic";
      category = Recipes;
      kind = Recipe;
      file = "arithmetic";
      api = [ "TextField"; "ui.input" ];
      terms = [ "calculator"; "parser"; "expression"; "repl" ];
      use_case = "A line editor and a small parser: a starting point for a calculator.";
      keys = "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.";
      result = "Precedence and brackets work. Invalid input is refused, not guessed.";
    }
    ~handle_key view
