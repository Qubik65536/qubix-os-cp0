(* Page dots: which page of several is showing, at the right of the hint bar. The pages turn with L
   and M and go round, as on Home. *)

let labels = [| "Page  L/M"; "Pages  F/X" |]
let most = 6
let count = ref 3
let shown = Qubix.Tabs_state.make ~pages:true ()

let handle_key (key : Qubix.key) : Demo.reply =
  match Qubix.Tabs_state.handle_key shown key !count with
  | Some _ -> Stay
  | None -> (
      match Qubix.nav key with
      | Some Back when key.down -> Leave
      | Some Up when key.down ->
          count := min (!count + 1) most;
          Stay
      | Some Down when key.down ->
          count := max (!count - 1) 1;
          shown.selected <- min shown.selected (!count - 1);
          Stay
      | _ -> Stay)

let view () =
  let open Qubix.Ui in
  hints [ ("L/M", "Page"); ("F/X", "Pages") ];
  pages !count shown.selected;
  let values = [| Printf.sprintf "%d of %d" (shown.selected + 1) !count; string_of_int !count |] in
  column () |> padding Small |> gap Large
  |> children [ text "Pages: a Count and the Current One" |> color Highlight; description_list labels values ]
  |> add;
  add (spacer ());
  (* Over the dots, at the right end of the hint bar. *)
  add (row () |> justify End |> padding Small |> child (text "Live Demo  v" |> color Highlight))

let demo =
  Demo.of_view
    {
      name = "Page Dots";
      category = Widgets;
      kind = Component;
      file = "page_dots";
      api = [ "ui.pages"; "PageIndicator"; "TabsState.pages" ];
      terms = [ "drawHintBar" ];
      use_case = "Shows that a screen has more pages, and which one you are on.";
      keys = "L/M or Z/C turns the pages, which go round. F/X adds or removes one, up to six.";
      result = "The highlighted dot follows the page. A held key stops at the last one.";
    }
    ~handle_key view
