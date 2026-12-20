(* Page dots: which page of several is showing, at the right of the hint bar. *)

let count = ref 3
let current = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Ui.direction key with
    | Some Ui.Left -> current := max 0 (!current - 1)
    | Some Ui.Right -> current := min (!count - 1) (!current + 1)
    | Some Ui.Up -> count := min 6 (!count + 1)
    | Some Ui.Down ->
        count := max 1 (!count - 1);
        current := min !current (!count - 1)
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.title_bar "page dots";
  Ui.readout theme 0 "Page  z/c" (Printf.sprintf "%d of %d" (!current + 1) !count);
  Ui.readout theme 1 "Pages  f/x" (string_of_int !count);
  Qubix.text Ui.left 26 "pages: a count and the current one" theme.highlight;
  Qubix.text 220 138 "live demo  v" theme.highlight;
  Qubix.hint_bar [ ("z/c", "page"); ("f/x", "pages") ] !count !current

let demo : Demo.t =
  {
    info =
      {
        name = "Page dots";
        category = Demo.Widgets;
        file = "page_dots";
        terms = [ "PageIndicator"; "pages"; "drawHintBar" ];
        use_case = "Shows that a screen has more pages, and which one you are on.";
        keys = "Z/C changes the page. F/X adds or removes pages, from one to six.";
        result = "The highlighted dot follows the page. One page still shows one dot.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
