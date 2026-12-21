(* Page dots: which page of several is showing, at the right of the hint bar. *)

let labels = [| "Page  z/c"; "Pages  f/x" |]
let most = 6
let count = ref 3
let current = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  match Qubix.nav key with
  | Some Back when key.down -> Leave
  | Some towards when key.down ->
      (match towards with
      | Left -> current := max 0 (!current - 1)
      | Right -> current := min (!current + 1) (!count - 1)
      | Up -> count := min (!count + 1) most
      | Down ->
          count := max (!count - 1) 1;
          current := min !current (!count - 1)
      | Enter | Back -> ());
      Stay
  | _ -> Stay

let view () =
  let open Qubix.Ui in
  hints [ ("z/c", "page"); ("f/x", "pages") ];
  pages !count !current;
  let values = [| Printf.sprintf "%d of %d" (!current + 1) !count; string_of_int !count |] in
  column () |> padding Small |> gap Large
  |> children [ text "pages: a count and the current one" |> color Highlight; description_list labels values ]
  |> add;
  add (spacer ());
  (* Over the dots, at the right end of the hint bar. *)
  add (row () |> justify End |> padding Small |> child (text "live demo  v" |> color Highlight))

let demo =
  Demo.of_view
    {
      name = "Page dots";
      category = Widgets;
      kind = Component;
      file = "page_dots";
      api = [ "ui.pages"; "PageIndicator" ];
      terms = [ "drawHintBar" ];
      use_case = "Shows that a screen has more pages, and which one you are on.";
      keys = "Z/C changes the page. F/X adds or removes pages, from one to six.";
      result = "The highlighted dot follows the page. One page still shows one dot.";
    }
    ~handle_key view
