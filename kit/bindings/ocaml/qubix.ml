(* The OCaml binding of the Qubix kit, which every OCaml app takes from its kit: the C interface
   of kit/include/qubix.h through the stubs in qubix_stubs.c, and at the end what an app is made
   of above it, from key bindings to App.mount. Drawing works only while the kit renders a
   frame. *)

(* A colour, as 0xRRGGBB. Apps take colours from the theme, never literals. *)
type color = int

type rect = { x : int; y : int; w : int; h : int }

(* Colour roles, in the order of the C struct. *)
type theme = {
  main : color;
  text_on_main : color;
  highlight : color;
  background : color;
  tile : color;
  selected_tile : color;
  icon : color;
  name : color;
  text : color;
  wallpaper : color;
  disabled : color;
  selected_fill : bool;
}

type status = {
  (* In percent. While battery_unknown is true, this number says nothing. *)
  battery : int;
  charging : bool;
  wifi : int;
  hour : int;
  minute : int;
  year : int;
  month : int;
  day : int;
  uptime : int;
  cap : int;
  plugged : bool;
  (* The battery doesn't answer. Look at this first: battery is an old number then, or 100 when none has come yet. *)
  battery_unknown : bool;
}

(* A key that goes down, repeats while held, or comes up. A letter typed with Shift is its
   capital, with shift set. A repeat has down and repeat set. fn is set only for a key that
   has nothing of its own on the Fn layer, such as Fn+Tab. sym is set for a key typed with
   Sym, which arrives as its layer gives it, such as '!'. *)
type key = {
  named : int;
  character : char;
  down : bool;
  ctrl : bool;
  alt : bool;
  shift : bool;
  fn : bool;
  repeat : bool;
  sym : bool;
}

(* A date and a time of day, as local time gives them. Before date, so that a record of a
   year, a month and a day is a date. *)
type date_time = { year : int; month : int; day : int; hour : int; minute : int; second : int }

(* A day of the calendar, as the kit's dates give it. *)
type date = { year : int; month : int; day : int }
type context = { theme : theme; status : status }
type font = Small | Mono | Clock

(* Keys without a character, in the order of kit/event.zig. *)
module Key = struct
  let character = 0
  let enter = 1
  let esc = 2
  let tab = 3
  let space = 4
  let backspace = 5
  let delete = 6
  let insert = 7
  let up = 8
  let down = 9
  let left = 10
  let right = 11
  let home = 12
  let end_ = 13
  let pgup = 14
  let pgdn = 15
  let help = 16
  let mute = 17
  let quieter = 18
  let louder = 19
  let darker = 20
  let brighter = 21
  let screenshot = 22
  let play = 23
  let previous = 24
  let next = 25
  let f1 = 26
  let f2 = 27
  let f3 = 28
  let f4 = 29
  let f5 = 30
  let f6 = 31
  let f7 = 32
  let f8 = 33
  let f9 = 34
  let f10 = 35
  let f11 = 36
  let f12 = 37

  (* How the kit names each key, in the same order. *)
  let names =
    [| "enter"; "esc"; "tab"; "space"; "backspace"; "delete"; "insert"; "up"; "down"; "left"; "right"; "home"; "end"; "pgup";
       "pgdn"; "help"; "mute"; "quieter"; "louder"; "darker"; "brighter"; "screenshot"; "play"; "previous"; "next"; "f1";
       "f2"; "f3"; "f4"; "f5"; "f6"; "f7"; "f8"; "f9"; "f10"; "f11"; "f12" |]

  let name named = if named >= 1 && named <= Array.length names then names.(named - 1) else ""
end

(* The kit's icons, in the order of kit/icon.zig. *)
module Icon = struct
  let settings = 0
  let files = 1
  let terminal = 2
  let network = 3
  let ssh = 4
  let keyboard = 5
  let gps = 6
  let messages = 7
  let listener = 8
  let nfc = 9
  let widgets = 10
  let drawing = 11
  let style = 12
  let runtime = 13
  let recipes = 14
  let actions = 15
  let fields = 16
  let navigation = 17
  let feedback = 18
  let views = 19
  let data = 20
  let home = 21
  let apps = 22
  let share = 23
  let sensors = 24
  let tools = 25
  let none = -1
end

(* The measures of the screen and of the kit's components, as qubix.h gives them. *)
type measures = {
  screen_width : int;
  screen_height : int;
  content_y : int;
  content_height : int;
  row_height : int;
  compact_height : int;
  dense_height : int;
  field_height : int;
  screen_gap : int;
  title_room : int;
  body_height : int;
}

external measures : unit -> measures = "qubix_ml_measures"

let measures = measures ()
let width = measures.screen_width
let height = measures.screen_height

(* The area between the title bar and the hint bar, the full width of the screen. *)
let content = { x = 0; y = measures.content_y; w = width; h = measures.content_height }

(* Whether a point is inside: the left and top edges are, the right and bottom ones are not. *)
external rect_contains : rect -> int -> int -> bool = "qubix_ml_rect_contains"

let is key named = key.named = named
let character key = if key.named = Key.character then Some key.character else None

(* Who a held key belongs to, as kit.HeldKeys: the screen that saw a key go down gets its
   repeats and its release. hand_over at a change of screen drops them, and returns their
   releases for the screen that had them. A fresh press always goes through. *)
module Held_keys = struct
  (* handed_over: it went down on a screen that has gone, so its repeats and release are dropped. *)
  type held = { press : key; mutable handed_over : bool; order : int }
  type t = { slots : held option array; mutable presses : int }

  let capacity = 8
  let create () = { slots = Array.make capacity None; presses = 0 }

  (* A letter may go down with Shift and come up without it. *)
  let same (a : key) (b : key) =
    a.named = b.named && (a.named <> Key.character || Char.lowercase_ascii a.character = Char.lowercase_ascii b.character)

  let find held key =
    let rec look index =
      if index = capacity then None
      else match held.slots.(index) with Some slot when same slot.press key -> Some index | _ -> look (index + 1)
    in
    look 0

  (* When every key seems down, releases went missing: the oldest key that was handed over makes
     room, or else the oldest key. *)
  let free held =
    let rank index = match held.slots.(index) with None -> (-1, 0) | Some slot -> ((if slot.handed_over then 0 else 1), slot.order) in
    List.fold_left (fun best index -> if compare (rank index) (rank best) < 0 then index else best) 0 (List.init capacity Fun.id)

  (* The key, or None when it is a repeat or a release that doesn't belong here. *)
  let filter held (key : key) =
    if key.down && not key.repeat then begin
      let index = match find held key with Some index -> index | None -> free held in
      held.presses <- held.presses + 1;
      held.slots.(index) <- Some { press = key; handed_over = false; order = held.presses };
      Some key
    end
    else
      match find held key with
      | None -> None
      | Some index ->
          let handed_over = match held.slots.(index) with Some slot -> slot.handed_over | None -> true in
          if not key.down then held.slots.(index) <- None;
          if handed_over then None else Some key

  (* Hands the keys that are down to the next screen, and returns their releases. *)
  let hand_over held =
    Array.fold_right
      (fun slot releases ->
        match slot with
        | Some slot when not slot.handed_over ->
            slot.handed_over <- true;
            { slot.press with down = false } :: releases
        | _ -> releases)
      held.slots []

  (* Forgets every key: what comes up later went down somewhere else. *)
  let forget held = Array.fill held.slots 0 capacity None
end

external fill : rect -> color -> unit = "qubix_ml_fill"
external stroke : rect -> int -> color -> unit = "qubix_ml_stroke"
external corners : rect -> int -> color -> unit = "qubix_ml_corners"

(* A convex polygon, given as x and y pairs. *)
external polygon : float array -> color -> unit = "qubix_ml_polygon"

external text_in : font -> int -> int -> string -> color -> unit = "qubix_ml_text"

(* The width of text: a cell for each character, and two for a Chinese one. *)
external text_width : string -> int = "qubix_ml_text_width"
external measure : font -> string -> int = "qubix_ml_measure"

(* The width of one character, and the height of a capital, in a font. *)
external advance : font -> int = "qubix_ml_advance"
external cap_height : font -> int = "qubix_ml_cap_height"

(* A line of text in the Ui: a capital with 2 pixels of room above and below, as kit/font.zig has
   it. *)
external line_height : font -> int = "qubix_ml_line_height"

(* Real pixels per logical pixel, and the bytes of one frame in RGB565. *)
external scale : unit -> int = "qubix_ml_scale"
external frame_size : unit -> int = "qubix_ml_frame_size"
external clear : color -> unit = "qubix_ml_clear"

(* Mixes a colour into one real pixel: alpha 0 leaves it, 255 replaces it. *)
external blend_pixel : int -> int -> color -> int -> unit = "qubix_ml_blend_pixel"

(* RGB triples, one for each logical pixel of the rectangle, row by row. *)
external image : rect -> bytes -> unit = "qubix_ml_image"
external icon : int -> int -> int -> color -> unit = "qubix_ml_icon"
external background : unit -> unit = "qubix_ml_background"
external wallpaper : rect -> unit = "qubix_ml_wallpaper"

external title_bar : string -> unit = "qubix_ml_title_bar"
external title_bar_status : string -> status -> unit = "qubix_ml_title_bar_status"

(* Keys and their actions, then the number of pages and the current one; 0 pages for none. *)
external hint_bar : (string * string) list -> int -> int -> unit = "qubix_ml_hint_bar"

external tile : rect -> int -> string -> bool -> unit = "qubix_ml_tile"
external list_item : rect -> int -> string -> bool -> unit = "qubix_ml_list_item"
external text_field : rect -> string -> string -> unit = "qubix_ml_text_field"
(* Text fields with English and Pinyin input, kept by the kit by number: Ctrl+Space switches.
   Pass every key, releases too, and act on those the field ignores. Up to max_fields are open;
   field_open gives -1 after that, and field_close frees a number. Draw a field after what its candidates may cover. *)
type field = int
type field_outcome = Ignored | Used | Changed

external field_open : int -> bool -> field = "qubix_ml_field_open"
external field_close : field -> unit = "qubix_ml_field_close"
external field_key : field -> key -> field_outcome = "qubix_ml_field_key"
external field_text : field -> string = "qubix_ml_field_text"
external field_set_text : field -> string -> unit = "qubix_ml_field_set_text"

(* Whether a word is being spelled in Pinyin; field_leave drops it, and lets go of a key the input
   method holds, when focus moves on. *)
external field_composing : field -> bool = "qubix_ml_field_composing"
external field_leave : field -> unit = "qubix_ml_field_leave"

(* "EN" or "CN", for the title, and the hints while a word is spelled. *)
external field_label : field -> string = "qubix_ml_field_label"
external field_hints : field -> (string * string) list = "qubix_ml_field_hints"
external field : field -> rect -> string -> unit = "qubix_ml_field_draw"
external theme : unit -> theme = "qubix_ml_theme"
external status : unit -> status = "qubix_ml_status"
external icon_count : unit -> int = "qubix_ml_icon_count"
external icon_name : int -> string = "qubix_ml_icon_name"

(* The themes that come with the system, by number, and theme files. *)
external theme_count : unit -> int = "qubix_ml_theme_count"
external theme_name : int -> string = "qubix_ml_theme_name"
external theme_builtin : int -> theme option = "qubix_ml_theme_builtin"

(* A theme file, or the name of its first mistake, such as "MissingRole". *)
external theme_parse : string -> (theme, string) result = "qubix_ml_theme_parse"

(* The kit's limits, as qubix.h names them: elements and bytes of text a frame keeps, rows in
   view of a list, labels of tabs and the like, hints, and text fields open at once. *)
let max_elements = 256
let max_frame_text = 8192
let max_list_items = 512
let max_labels = 32
let max_hints = 8
let max_fields = 16

(* An icon read at run time, such as that of an installed app: 24 rows, where bit n of a row is
   the pixel n from the left. bitmap_parse reads 24 lines of 24 characters, # for a pixel. *)
type bitmap = int array

external bitmap_parse : string -> bitmap option = "qubix_ml_bitmap_parse"

(* Days after Jan 1, 1970, as a date. Dates go up to Dec 31, 9999. Anything outside counts as the
   nearest date, and so do numbers that are no day. *)
external date_from_days : int -> date = "qubix_ml_date_from_days"
external date_weekday : date -> string = "qubix_ml_date_weekday"

(* As the kit writes dates: "Dec 18, 2026". *)
external date_print : date -> string = "qubix_ml_date_print"

(* The local date and time of a moment, in seconds since 1970 in UTC, in the device's time zone. *)
external local_time : int -> date_time = "qubix_ml_local_time"

(* Where the app keeps a file of settings, such as "tree.conf" in ~/.config/qubix, or state it
   could rebuild, in ~/.local/state/qubix. None without a home folder. The folder may not exist
   yet. *)
external config_path : string -> string option = "qubix_ml_config_path"
external state_path : string -> string option = "qubix_ml_state_path"

(* The clipboard that all apps share: UTF-8 text of at most 256 KiB. Writing gives false, and the
   last text stays, when the new one is too long, isn't UTF-8 or can't be saved. Reading gives ""
   when there is none. *)
external write_clipboard : string -> bool = "qubix_ml_clipboard_write"
external read_clipboard : unit -> string = "qubix_ml_clipboard_read"

(* The example of the system's tour that the app was opened for, such as "camera-zoom".
   example_done reports that the app shows the result the example asks for, so the system
   counts the example done. A second report, or one without an example, does nothing. *)
external example_name : unit -> string option = "qubix_ml_example_name"
external example_done : unit -> unit = "qubix_ml_example_done"

(* Opens the help of the screen, for an app with another way to it than Fn+H. Call it for a key. A
   screen with a help of its own may call it too. *)
external open_help : unit -> unit = "qubix_ml_help_open"

(* An SPI device of a cap, such as /dev/spidev0.1, by number: None when it can't be opened (not
   Linux, the emulator without QUBIX_HARDWARE=real, no such device, another app has it, a mode
   other than 0 to 3, or a speed that 32 bits can't hold). A transfer sends the bytes and puts what
   came back in their place, with chip select held. *)
external spi_open : string -> mode:int -> speed_hz:int -> int option = "qubix_ml_spi_open"
external spi_transfer : int -> bytes -> bool = "qubix_ml_spi_transfer"
external spi_close : int -> unit = "qubix_ml_spi_close"

let text x y s color = text_in Mono x y s color
let rect x y w h = { x; y; w; h }

(* Movement keys, as the kit reads them: F, X, Z and C or the arrows, Enter and Esc, pressed or
   released. Modifiers are not looked at, so check a shortcut such as Ctrl+C first. *)
type nav = Up | Down | Left | Right | Enter | Back

external nav_number : key -> int = "qubix_ml_nav" [@@noalloc]

let nav key =
  match nav_number key with
  | 1 -> Some Up
  | 2 -> Some Down
  | 3 -> Some Left
  | 4 -> Some Right
  | 5 -> Some Enter
  | 6 -> Some Back
  | _ -> None

(* The selection of a list and the rows in view. The app keeps one, handle_key moves it, and the
   list component only draws it. *)
module List_state = struct
  type scroll =
    | Last_row  (* once the list scrolls, the selection is on its last row, as on Home *)
    | As_needed  (* the view moves only as far as it must *)

  (* The fields are in the order of qubix_list_state, which the stubs read. *)
  type t = {
    mutable selected : int;
    mutable rows : int;  (* rows in view; 0 shows them all *)
    mutable top : int;  (* the first row in view, kept for As_needed *)
    mutable scroll : scroll;
    mutable wrap : bool;  (* past the last row comes the first *)
    mutable typing : bool;  (* a text field has the letters: only the arrows move *)
  }

  (* What a key did: moved the selection to a row, Enter on a row, or Esc. *)
  type event = Select of int | Confirm of int | Cancel

  let make ?(rows = 0) ?(scroll = Last_row) ?(wrap = false) ?(typing = false) () =
    { selected = 0; rows; top = 0; scroll; wrap; typing }

  external key_number : t -> key -> int -> int = "qubix_ml_list_key"

  (* The first row in view, in a list of this many rows. *)
  external first : t -> int -> int = "qubix_ml_list_first" [@@noalloc]

  (* Keeps the selection on a list of this many rows, such as one that a filter made shorter. *)
  external clamp : t -> int -> unit = "qubix_ml_list_clamp" [@@noalloc]

  external move_number : t -> int -> int -> int = "qubix_ml_list_move_by"

  (* Moves the selection on a list of count rows. The kit numbers what happened; the row is
     the selection it leaves. *)
  let handle_key state key count =
    match key_number state key count with
    | 1 -> Some (Select state.selected)
    | 2 -> Some (Confirm state.selected)
    | 3 -> Some Cancel
    | _ -> None

  (* Moves the selection by a number of rows, such as a page of them, stopping at the first and
     the last row. None when it was there already. *)
  let move_by state steps count = if move_number state steps count = 1 then Some (Select state.selected) else None
end

(* The chosen one of a few options side by side, such as tabs, the pages of a screen or the states
   of a demo. *)
module Tabs_state = struct
  (* The first four are in the order of qubix_tabs_state. The stubs read all by their place. *)
  type t = {
    mutable selected : int;
    mutable wrap : bool;  (* past the last comes the first *)
    mutable vertical : bool;  (* F/X move instead of Z/C *)
    mutable disabled : bool;  (* shown muted; a key that would move says Disabled *)
    (* The options are pages, which turn as on Home: L and M turn them too, with Fn or without. A
       held key stops at the first and the last page, and a new press goes round. *)
    mutable pages : bool;
    mutable typing : bool;  (* a text field has the letters: only the arrows, Page Up and Page Down move *)
  }

  type event = Select of int | Disabled

  let make ?(wrap = true) ?(vertical = false) ?(disabled = false) ?(pages = false) ?(typing = false) () =
    { selected = 0; wrap; vertical; disabled; pages; typing }

  external key_number : t -> key -> int -> int = "qubix_ml_tabs_key"
  external next_number : t -> int -> int = "qubix_ml_tabs_next"

  let event_of state = function 1 -> Some (Select state.selected) | 2 -> Some Disabled | _ -> None
  let handle_key state key count = event_of state (key_number state key count)

  (* The next tab, as Ctrl+Tab gives in Editor. *)
  let next state count = event_of state (next_number state count)
end

(* The Ui: screens built from elements, as kit/ui/ui.zig builds them. Inside frame, the app makes
   elements, styles and nests them, and adds them to the screen; the kit lays them out, paints
   them and draws the bars, dialogs and notifications on top. Builders take the element last,
   so they chain with |>:

     row () |> gap Small |> child (text "Hello") |> add

   An element lives until the frame ends. Text is copied into the frame, so any string will do. *)
module Ui = struct
  (* A number that the kit gives for an element of the frame being built. *)
  type element [@@immediate]

  (* Colour roles, in the order of qubix_theme. Muted is the role of disabled parts: their text,
     icons and lines. *)
  type role = Main | Text_on_main | Highlight | Background | Tile | Selected_tile | Icon | Name | Text | Wallpaper | Muted

  (* The spacing scale: Tiny 2 pixels, Screen 3 between the parts of a screen, Small 4, Medium 8,
     Large 12, or any other distance. *)
  type space = Tiny | Small | Screen | Medium | Large | Px of int

  (* Where children sit across their parent's direction, and how they share the room along it. *)
  type align = Stretch | Start | Center | End
  type justify = Start | Center | End | Between
  type corner = Top_left | Top_right | Bottom_left | Bottom_right

  (* Plain tabs are as wide as their names; segmented ones share the width, the chosen one filled. *)
  type tab_style = Plain | Segmented

  (* A row of a list: a name, and maybe an icon before it and a value at its right end. The value
     may have a role of its own, such as a status, and a bitmap read at run time may stand in
     for the icon. *)
  type item = { label : string; value : string option; icon : int option; value_color : role option; bitmap : bitmap option }

  (* How a list shows its rows, in the order the stubs read. *)
  type list_options = { scroll_bar : bool; compact : bool; dense : bool; disabled : bool }

  (* A column of a table: the header shows when any column has a title. Numbers sit at the End;
     color gives the cells a role of their own, or none for the row's. *)
  type table_column = { title : string; alignment : justify; color : role option }

  (* A chart draws a bar for each value, or a point. *)
  type chart_style = Bars | Points

  (* Heights of the kit's components and the gap between parts of a screen, as qubix.h gives them:
     a row of a list, a compact control, a row of a dense list, a text field. *)
  let row_height = measures.row_height
  let compact_height = measures.compact_height
  let dense_height = measures.dense_height
  let field_height = measures.field_height
  let screen_gap = measures.screen_gap

  (* Characters of a title that fit before the device status. The title bar cuts a longer one,
     ending in ~; an app that cuts its own, such as a path from the left, cuts to this. *)
  let title_room = measures.title_room

  (* A sample of a chart that wasn't taken: its slot stays empty, so the chart shows a gap. *)
  let missing_sample = Int32.to_int Int32.min_int

  let pixels = function Tiny -> 2 | Small -> 4 | Screen -> measures.screen_gap | Medium -> 8 | Large -> 12 | Px amount -> amount

  external begin_frame : unit -> unit = "qubix_ml_ui_begin"
  external end_frame : unit -> unit = "qubix_ml_ui_end"

  (* Drawings of the app's own, by number, until the frame ends: the kit calls them back while
     it paints. *)
  let painters = Array.make 256 (fun (_ : rect) (_ : theme) -> ())

  let painted = ref 0
  let () = Callback.register "qubix_paint" (fun index area theme -> painters.(index) area theme)

  (* Builds one frame: build makes the elements, then the kit lays them out and paints them over
     what the screen has. *)
  let frame build =
    painted := 0;
    begin_frame ();
    build ();
    end_frame ()

  external use_view_stub : unit -> unit = "qubix_ml_use_view"

  (* Builds every frame with view instead of render: the kit clears the screen, and view adds
     what is on it. Qubix.theme and Qubix.status give the frame's. *)
  let use_view view =
    Callback.register "qubix_view" (fun () ->
        painted := 0;
        view ());
    use_view_stub ()

  (* What every screen shares. The kit places it. *)
  external root : unit -> element = "qubix_ml_ui_root" [@@noalloc]
  external add : element -> unit = "qubix_ml_ui_add" [@@noalloc]
  external title : string -> unit = "qubix_ml_ui_title" [@@noalloc]

  (* What the title bar shows, all of it kept. *)
  external status : status -> unit = "qubix_ml_ui_status" [@@noalloc]

  external hint : string -> string -> unit = "qubix_ml_ui_hint" [@@noalloc]
  external pages : int -> int -> unit = "qubix_ml_ui_pages" [@@noalloc]
  external notification : string -> unit = "qubix_ml_ui_notification" [@@noalloc]

  (* A question over the screen, with a button for each answer; focus says which is focused. *)
  external dialog : string -> string array -> Tabs_state.t -> unit = "qubix_ml_ui_dialog" [@@noalloc]

  let hints all = List.iter (fun (key, action) -> hint key action) all

  external help_key : string -> string -> unit = "qubix_ml_ui_help" [@@noalloc]

  (* Keys that work here beside those of the hint bar, for the help that Fn+H opens, such as
     ("Ctrl+S", "Save"). The hints are in it already. *)
  let help others = List.iter (fun (key, action) -> help_key key action) others

  (* This screen handles Fn+H itself, Key.help, such as to show a guide of its own. *)
  external own_help : unit -> unit = "qubix_ml_ui_own_help" [@@noalloc]

  (* Elements. *)
  external column : unit -> element = "qubix_ml_ui_column" [@@noalloc]
  external row : unit -> element = "qubix_ml_ui_row" [@@noalloc]
  external box : unit -> element = "qubix_ml_ui_box" [@@noalloc]

  (* Grows, and pushes what follows it to the end. *)
  external spacer : unit -> element = "qubix_ml_ui_spacer" [@@noalloc]

  external text : string -> element = "qubix_ml_ui_text" [@@noalloc]
  external icon : int -> element = "qubix_ml_ui_icon" [@@noalloc]

  (* A bitmap of bitmap_parse; the frame keeps a copy. *)
  external bitmap : bitmap -> element = "qubix_ml_ui_bitmap" [@@noalloc]
  external paint_number : int -> element = "qubix_ml_ui_paint" [@@noalloc]

  (* A drawing of the app's own, in the rectangle that layout gives it. Give it a size, or let it
     grow: on its own it has none. *)
  (* Tells the kit that a frame's room for drawings is full. *)
  external paint_room_full : int -> unit = "qubix_ml_paint_room_full"

  let paint draw =
    if !painted = Array.length painters then begin
      paint_room_full (Array.length painters);
      box ()
    end
    else begin
      painters.(!painted) <- draw;
      incr painted;
      paint_number (!painted - 1)
    end

  (* Builders: each changes the element it is given last and returns it. *)
  external child : element -> element -> element = "qubix_ml_ui_child" [@@noalloc]

  let children all parent = List.fold_left (fun parent each -> child each parent) parent all

  external gap_pixels : int -> element -> element = "qubix_ml_ui_gap" [@@noalloc]
  external padding_pixels : int -> int -> int -> int -> element -> element = "qubix_ml_ui_padding" [@@noalloc]

  let gap space element = gap_pixels (pixels space) element
  let padding space element = padding_pixels (pixels space) (pixels space) (pixels space) (pixels space) element

  (* Padding on some sides. It sets all four: a side not given has none. *)
  let padding_sides ?(top = Px 0) ?(right = Px 0) ?(bottom = Px 0) ?(left = Px 0) element =
    padding_pixels (pixels top) (pixels right) (pixels bottom) (pixels left) element

  external padding_x_pixels : int -> element -> element = "qubix_ml_ui_padding_x" [@@noalloc]
  external padding_y_pixels : int -> element -> element = "qubix_ml_ui_padding_y" [@@noalloc]
  external padding_top_pixels : int -> element -> element = "qubix_ml_ui_padding_top" [@@noalloc]
  external padding_right_pixels : int -> element -> element = "qubix_ml_ui_padding_right" [@@noalloc]
  external padding_bottom_pixels : int -> element -> element = "qubix_ml_ui_padding_bottom" [@@noalloc]
  external padding_left_pixels : int -> element -> element = "qubix_ml_ui_padding_left" [@@noalloc]

  (* Padding on left and right, top and bottom, or one side; the other sides keep theirs. *)
  let padding_x space element = padding_x_pixels (pixels space) element
  let padding_y space element = padding_y_pixels (pixels space) element
  let padding_top space element = padding_top_pixels (pixels space) element
  let padding_right space element = padding_right_pixels (pixels space) element
  let padding_bottom space element = padding_bottom_pixels (pixels space) element
  let padding_left space element = padding_left_pixels (pixels space) element

  external width : int -> element -> element = "qubix_ml_ui_width" [@@noalloc]
  external height : int -> element -> element = "qubix_ml_ui_height" [@@noalloc]

  let size w h element = height h (width w element)

  external fill_width : element -> element = "qubix_ml_ui_fill_width" [@@noalloc]
  external fill_height : element -> element = "qubix_ml_ui_fill_height" [@@noalloc]
  external width_percent : int -> element -> element = "qubix_ml_ui_width_percent" [@@noalloc]

  (* Takes the free room along the parent's direction, shared with other growing children. *)
  external grow : element -> element = "qubix_ml_ui_grow" [@@noalloc]

  external alignment : align -> element -> element = "qubix_ml_ui_alignment" [@@noalloc]
  external justify : justify -> element -> element = "qubix_ml_ui_justify" [@@noalloc]

  (* Puts the children in the middle, both ways. *)
  external center : element -> element = "qubix_ml_ui_center" [@@noalloc]

  external background : role -> element -> element = "qubix_ml_ui_background" [@@noalloc]
  external border : role -> element -> element = "qubix_ml_ui_border" [@@noalloc]
  external border_width : int -> element -> element = "qubix_ml_ui_border_width" [@@noalloc]

  (* A line of one pixel along one edge only, such as under a header. *)
  external border_top : role -> element -> element = "qubix_ml_ui_border_top" [@@noalloc]
  external border_bottom : role -> element -> element = "qubix_ml_ui_border_bottom" [@@noalloc]

  (* The four short corner lines that tiles and fields have. *)
  external corners : role -> element -> element = "qubix_ml_ui_corners" [@@noalloc]

  (* The colour of text and icons, here and in children that don't set their own. *)
  external color : role -> element -> element = "qubix_ml_ui_color" [@@noalloc]

  external font : font -> element -> element = "qubix_ml_ui_font" [@@noalloc]

  (* Text, icons, borders and corners in the muted role, here and in every child. *)
  external disabled : bool -> element -> element = "qubix_ml_ui_disabled" [@@noalloc]

  (* Cuts what the children draw at this element's edge. *)
  external clip : element -> element = "qubix_ml_ui_clip" [@@noalloc]

  external at_pixels : corner -> int -> int -> element -> element = "qubix_ml_ui_at" [@@noalloc]

  (* Takes the element out of the flow and puts it in a corner of its parent, this far in. *)
  let at corner x y element = at_pixels corner (pixels x) (pixels y) element

  (* Text: breaks lines at spaces to fit the width, or ends a line that is too long in "...". *)
  external wrap : element -> element = "qubix_ml_ui_wrap" [@@noalloc]
  external ellipsis : element -> element = "qubix_ml_ui_ellipsis" [@@noalloc]

  (* The selected look of the theme on a box of the app's own, as list rows and tabs have it:
     filled in a theme that fills, framed in one that frames. Text and icons inside follow. The
     tile's look, as on Home, has short corners, and a frame of 2 pixels in a theme that frames. *)
  external selectable : bool -> element -> element = "qubix_ml_ui_selectable" [@@noalloc]
  external selectable_tile : bool -> element -> element = "qubix_ml_ui_selectable_tile" [@@noalloc]
  external selected_role_number : bool -> role -> int = "qubix_ml_ui_selected_role" [@@noalloc]

  (* The role of a part with a colour of its own, such as an icon, inside a selectable box:
     Text_on_main where the selection is filled, so that it can be read, and role elsewhere. *)
  let selected_role selected role = if selected_role_number selected role = 1 then Text_on_main else role

  (* Components. They only draw: List_state and Tabs_state handle the keys. *)
  module Stub = struct
    external list : List_state.t -> string array -> list_options -> element = "qubix_ml_ui_list" [@@noalloc]
    external list_items : List_state.t -> item array -> list_options -> element = "qubix_ml_ui_list_items" [@@noalloc]
    external list_window : List_state.t -> string array -> int -> list_options -> element = "qubix_ml_ui_list_window" [@@noalloc]
    external list_row : item -> bool -> role option -> bitmap option -> element = "qubix_ml_ui_list_row" [@@noalloc]
    external tabs : Tabs_state.t -> string array -> int array -> tab_style -> element = "qubix_ml_ui_tabs" [@@noalloc]
    external button : string -> bool -> bool -> element = "qubix_ml_ui_button" [@@noalloc]
    external checkbox : string -> bool -> bool -> bool -> element = "qubix_ml_ui_checkbox" [@@noalloc]
    external radio : string -> bool -> bool -> element = "qubix_ml_ui_radio" [@@noalloc]
    external toggle_switch : bool -> string -> bool -> element = "qubix_ml_ui_toggle_switch" [@@noalloc]
    external slider : int -> bool -> element = "qubix_ml_ui_slider" [@@noalloc]
    external progress : int -> string -> bool -> element = "qubix_ml_ui_progress" [@@noalloc]
    external badge : int -> bool -> bool -> element = "qubix_ml_ui_badge" [@@noalloc]
    external empty_state : string -> string -> element = "qubix_ml_ui_empty_state" [@@noalloc]
    external spinner : float -> bool -> element = "qubix_ml_ui_spinner" [@@noalloc]
    external scroll_bar : int -> int -> int -> element = "qubix_ml_ui_scroll_bar" [@@noalloc]
    external tile : int -> string -> bool -> element = "qubix_ml_ui_tile" [@@noalloc]
    external pair : string -> string -> int -> bool -> element = "qubix_ml_ui_pair" [@@noalloc]
    external description_list : string array -> string array -> int -> element = "qubix_ml_ui_description_list" [@@noalloc]
    external accordion : string -> bool -> element -> bool -> bool -> element = "qubix_ml_ui_accordion" [@@noalloc]
    external alert : string -> string -> bool -> element = "qubix_ml_ui_alert" [@@noalloc]
    external rating : int -> int -> bool -> element = "qubix_ml_ui_rating" [@@noalloc]
    external select : string array -> int -> Tabs_state.t option -> bool -> element = "qubix_ml_ui_select" [@@noalloc]
    external steps : string array -> int -> int -> bool -> element = "qubix_ml_ui_steps" [@@noalloc]
    external table : table_column array -> string array array -> int -> bool -> bool -> element = "qubix_ml_ui_table" [@@noalloc]
    external chart : int array -> int * int -> int * int -> chart_style * int * role * bool -> (int * string) array -> element
      = "qubix_ml_ui_chart" [@@noalloc]
    external split_view : element -> element -> int -> bool -> bool -> element = "qubix_ml_ui_split_view" [@@noalloc]
  end

  let item ?value ?icon ?value_color ?bitmap label = { label; value; icon; value_color; bitmap }

  (* The rows in view of a list of names. Compact rows are as high as a compact control, and dense
     ones 16 pixels, for a short fixed list that must show every row; a disabled list is muted,
     with no row marked. *)
  let list ?(scroll_bar = false) ?(compact = false) ?(dense = false) ?(disabled = false) state names =
    Stub.list state names { scroll_bar; compact; dense; disabled }

  (* The rows in view of a list too long to pass whole, such as a log: shown has the names from
     List_state.first state total on, and total counts every row. Only those rows are made. *)
  let list_window ?(scroll_bar = false) ?(compact = false) ?(dense = false) ?(disabled = false) state shown ~total =
    Stub.list_window state shown total { scroll_bar; compact; dense; disabled }

  (* The rows in view of a list of items, with values, icons, coloured values and bitmaps. *)
  let list_items ?(scroll_bar = false) ?(compact = false) ?(dense = false) ?(disabled = false) state items =
    Stub.list_items state items { scroll_bar; compact; dense; disabled }

  (* A row of a list on its own. value_color gives the value a role of its own, such as a status;
     bitmap shows an icon read at run time in place of the item's. Either may come with the item. *)
  let list_row ?(selected = false) ?value_color ?bitmap item =
    let or_item given own = match given with Some _ -> given | None -> own in
    Stub.list_row item selected (or_item value_color item.value_color) (or_item bitmap item.bitmap)

  (* Tabs, maybe with a count for each, such as the updates that wait: a badge after the name when
     it is above 0. *)
  let tabs ?(style = Plain) ?(counts = [||]) state labels = Stub.tabs state labels counts style

  (* The primary button is filled; a disabled one is muted. *)
  let button ?(primary = false) ?(disabled = false) label = Stub.button label primary disabled

  (* Marks an item for inclusion. Mixed: only some of a group are on. *)
  let checkbox ?(checked = false) ?(mixed = false) ?(disabled = false) label = Stub.checkbox label checked mixed disabled

  let radio ?(chosen = false) ?(disabled = false) label = Stub.radio label chosen disabled

  (* A setting that applies at once. The word after it repeats the position. *)
  let toggle_switch ?(label = "") ?(disabled = false) on = Stub.toggle_switch on label disabled

  let slider ?(disabled = false) percent = Stub.slider percent disabled

  (* How much of a known amount of work is done, with a caption under the bar. *)
  let progress ?(caption = "") ?(muted = false) percent = Stub.progress percent caption muted

  (* A count that waits, such as unread messages: 99+ above 99, a dot when compact, nothing at 0. *)
  let badge ?(dot = false) ?(disabled = false) count = Stub.badge count dot disabled

  (* A key as the hint bar shows it. *)
  external key_badge : string -> element = "qubix_ml_ui_key_badge" [@@noalloc]

  (* What a list says when nothing is in it, and how to get out of it. *)
  let empty_state ?(detail = "") message = Stub.empty_state message detail

  (* Eight diamonds in a ring; the lit one turns while work of unknown length runs. *)
  let spinner ~running angle = Stub.spinner angle running

  (* A text field of field_open. It has the keys, so its hints replace the app's while a word is
     spelled. *)
  external input : field -> string -> element = "qubix_ml_ui_input" [@@noalloc]

  (* Which part of a long list is in view. Nothing when all of it is. *)
  let scroll_bar ~first ~visible ~total = Stub.scroll_bar first visible total

  (* A tile of Home: an icon and a name. *)
  let tile ?(selected = false) icon name = Stub.tile icon name selected

  (* A label and its value on one line; a value that doesn't fit ends in "...". label_width
     lines up the values of several. *)
  let pair ?(label_width = 0) ?(selected = false) label value = Stub.pair label value label_width selected

  (* Labels and values in two columns, the values lined up; selected marks a label. *)
  let description_list ?selected labels values =
    Stub.description_list labels values (Option.value selected ~default:(-1))

  (* The components of the catalogue's controls. *)

  (* A header row, marked v when expanded and > when not, with the body indented under it. *)
  let accordion ?(selected = false) ?(disabled = false) title ~expanded body = Stub.accordion title expanded body selected disabled

  (* A notice with a bar down its left side, in the highlight when something failed. *)
  let alert ?(failed = false) title message = Stub.alert title message failed

  (* Actions one under the other; the state's selected one has the focus. *)
  external menu : Tabs_state.t -> string array -> element = "qubix_ml_ui_menu" [@@noalloc]

  (* A rating of value stars out of most. *)
  let rating ?(disabled = false) value most = Stub.rating value most disabled

  (* A field with the saved choice. menu is the state of its open menu; without it, it is closed. *)
  let select ?menu ?(disabled = false) labels saved = Stub.select labels saved menu disabled

  (* A bar in place of text that is still loading, as wide as this many characters. *)
  external skeleton : int -> element = "qubix_ml_ui_skeleton" [@@noalloc]

  (* Steps of a task, the current one marked; failed marks the step that failed. *)
  let steps ?failed ?(disabled = false) names current = Stub.steps names current (Option.value failed ~default:(-1)) disabled

  (* The views and data of the catalogue. *)

  let table_column ?(title = "") ?(alignment : justify = Start) ?color () = { title; alignment; color }

  (* Rows of cells under the columns. The first column takes the room the others leave; they are
     as wide as their widest cell. selected marks a row. *)
  let table ?selected ?(compact = false) ?(disabled = false) columns rows =
    Stub.table columns rows (Option.value selected ~default:(-1)) compact disabled

  (* Values between low and high; cursor shows one in the highlight, and so do values at or above
     threshold, such as levels that reach a trigger; the others are in the unlit role. A
     missing_sample leaves a gap. gap is between bars: Tiny lets 30 or more fit. guides are up to
     four quiet dotted lines, each a value and a short label at its left; the widest label takes
     its room from the plot. It grows to the room it has. *)
  let chart ?cursor ?threshold ?(style = Bars) ?(gap = Medium) ?(guides = [||]) ?(unlit = Main) ?(disabled = false) ~low ~high values =
    let marks = (Option.value cursor ~default:(-1), Option.value threshold ~default:missing_sample) in
    (* 0 is the standard gap in C. *)
    let gap = match pixels gap with 0 -> -1 | amount -> amount in
    Stub.chart values (low, high) marks (style, gap, unlit, disabled) guides

  (* Layers that the kit places once the screen is laid out: a sheet over the bottom of an element,
     leaving its first row in view, and a popover beside an element. *)
  external sheet : element -> element -> unit = "qubix_ml_ui_sheet" [@@noalloc]
  external popover : element -> element -> unit = "qubix_ml_ui_popover" [@@noalloc]

  (* Two framed panes that share the room: share is the first one's part, from 0 to 100. Beside
     each other a handle marks the divider. It fills its parent. *)
  let split_view ?(share = 50) ?(stacked = false) ?(disabled = false) first second =
    Stub.split_view first second share stacked disabled
end

(* What an app is made of above the C interface, as the kit has it in Zig: the action a key asks
   for, key bindings and the hints they give, the screen a view returns, controls, forms, a
   question with named answers, screens that open from a menu, and App.mount, which registers
   the root. The model is a value: update gives the next one and an action, so a test can keep
   the model from before a key. *)

(* What a key asks for. Screens and apps return the same actions: a parent handles Back by
   returning to its previous screen, and at the root Back and Quit end the app. Zig calls Stay
   .none. *)
module Action = struct
  type t = Stay | Back | Quit
end

(* The key of a binding. A direction is its letter, F, X, Z or C, or the arrow that Fn gives with
   it; Enter and Back are those keys, as in Qubix.nav. Where letters type, as in a text field,
   use the arrow alone: Named Key.up. *)
module Trigger = struct
  type t = Up | Down | Left | Right | Enter | Back | Tab | Space | Named of int | Character of char

  let letter = function Up -> Some 'f' | Down -> Some 'x' | Left -> Some 'z' | Right -> Some 'c' | _ -> None

  (* The key's number, as qubix_key names it. *)
  let named = function
    | Up -> Key.up
    | Down -> Key.down
    | Left -> Key.left
    | Right -> Key.right
    | Enter -> Key.enter
    | Back -> Key.esc
    | Tab -> Key.tab
    | Space -> Key.space
    | Named number -> number
    | Character _ -> Key.character

  (* The arrow of a direction; other keys stay. *)
  let arrow trigger = match letter trigger with Some _ -> Named (named trigger) | None -> trigger

  let matches trigger (key : key) =
    match (trigger, letter trigger) with
    | _, Some letter -> (key.named = Key.character && key.character = letter) || key.named = named trigger
    | Character character, None -> key.named = Key.character && key.character = character
    | _, None -> key.named = named trigger

  (* The key as the hint bar names it, such as "Ent" or "Fn+L". *)
  let badge trigger =
    match (trigger, letter trigger) with
    | _, Some letter -> String.make 1 (Char.uppercase_ascii letter)
    | Character character, None -> String.make 1 (Char.uppercase_ascii character)
    | _, None -> (
        match named trigger with
        | n when n = Key.enter -> "Ent"
        | n when n = Key.space -> "Spc"
        | n when n = Key.backspace -> "Bksp"
        | n when n = Key.delete -> "Del"
        | n when n = Key.insert -> "Ins"
        | n when n = Key.up -> "Fn+F"
        | n when n = Key.down -> "Fn+X"
        | n when n = Key.left -> "Fn+Z"
        | n when n = Key.right -> "Fn+C"
        | n when n = Key.pgup -> "Fn+L"
        | n when n = Key.pgdn -> "Fn+M"
        | n -> String.capitalize_ascii (Key.name n))
end

(* A hint of the bar: text of the app's own, or the keys of a binding, one or two in a badge such
   as "F/X", and what they do. *)
module Hint = struct
  type keys = Text of string | One of Trigger.t | Two of Trigger.t * Trigger.t
  type t = { keys : keys; action : string }

  (* Two keys share what their names start with, so Page Up and Page Down give "Fn+L/M". *)
  let badge hint =
    match hint.keys with
    | Text text -> text
    | One key -> Trigger.badge key
    | Two (first, second) ->
        let first = Trigger.badge first and second = Trigger.badge second in
        let rec common at =
          if at < String.length first && at < String.length second && first.[at] = second.[at] then common (at + 1) else at
        in
        let shared = match String.rindex_from_opt first (common 0 - 1) '+' with Some plus -> plus + 1 | None -> 0 in
        first ^ "/" ^ String.sub second shared (String.length second - shared)

  let written key action = { keys = Text key; action }

  (* Puts hints from bindings, such as a control's, on the hint bar of the frame being built, as
     Ui.addHints does in Zig. *)
  let add hints = List.iter (fun hint -> Ui.hint (badge hint) hint.action) hints
end

(* A key, the action it stands for and the hint that names it, in one place. *)
module Binding = struct
  type 'a t = { action : 'a; key : Trigger.t; label : string; repeats : bool }

  (* A key that acts once for each press, such as Enter to open or Esc to go back. *)
  let press action key label = { action; key; label; repeats = false }

  (* A key that acts again while it is held, such as a direction. *)
  let repeatable action key label = { action; key; label; repeats = true }

  (* Going down without Ctrl, Alt, Shift, Sym or Fn, and a repeat only for a key that repeats. *)
  let matches binding (key : key) =
    key.down && ((not key.repeat) || binding.repeats)
    && (not (key.ctrl || key.alt || key.shift || key.sym || key.fn))
    && Trigger.matches binding.key key
end

(* The bindings of a screen, in order: match_key gives the action of the first one a key acts
   on, and hints names them for the hint bar, so a hint can't name a key that does something
   else. A remap changes the key and its hint together; a new label or a group, such as
   "F/X Select" for two directions, changes only what the bar shows. *)
module Bindings = struct
  type 'a t = { table : 'a Binding.t list; partners : ('a * 'a) list }

  let make table = { table; partners = [] }

  let get bindings action = List.find_opt (fun (binding : _ Binding.t) -> binding.action = action) bindings.table

  let match_key bindings key =
    List.find_map (fun (binding : _ Binding.t) -> if Binding.matches binding key then Some binding.action else None) bindings.table

  let change bindings action f =
    { bindings with table = List.map (fun (binding : _ Binding.t) -> if binding.action = action then f binding else binding) bindings.table }

  (* The same bindings, with another key for one action. Its hint names the new key. *)
  let remap bindings action key = change bindings action (fun binding -> { binding with key })

  (* The same bindings, with another hint for one action; an empty label hides it. *)
  let relabel bindings action label = change bindings action (fun binding -> { binding with label })

  (* The same bindings, each direction on its arrow alone, for where the letters type. *)
  let arrows_only bindings =
    { bindings with table = List.map (fun (binding : _ Binding.t) -> { binding with key = Trigger.arrow binding.key }) bindings.table }

  (* The same bindings, with one hint for two actions, such as "F/X Select". *)
  let group bindings first second label = { (relabel bindings first label) with partners = (first, second) :: bindings.partners }

  (* A hint for each binding with a label, in order. A group gives one hint. *)
  let hints bindings =
    List.filter_map
      (fun (binding : _ Binding.t) ->
        let partnered = List.exists (fun (_, second) -> second = binding.action) bindings.partners in
        if binding.label = "" || partnered then None
        else
          match List.assoc_opt binding.action bindings.partners with
          | Some other -> (
              match get bindings other with
              | Some partner -> Some { Hint.keys = Hint.Two (binding.key, partner.key); action = binding.label }
              | None -> Some { Hint.keys = Hint.One binding.key; action = binding.label })
          | None -> Some { Hint.keys = Hint.One binding.key; action = binding.label })
      bindings.table
end

(* A question with two answers, such as "Reset the count?" with Keep and Reset. While it is open
   it takes every key, so nothing reaches the screen behind it, and it says which answer was
   given by name, so the meaning stays when the buttons change places. Z and C move, Enter gives
   the selected answer and Esc cancels. Only a key pressed while it is open counts: the question
   follows the keys held meanwhile. *)
module Confirmation = struct
  type choice = Confirm | Cancel
  type command = Previous | Next | Choose | Leave

  type t = {
    message : string;
    confirm : string;
    cancel : string;
    selected : choice;
    confirm_first : bool;
    confirm_disabled : bool;
    keys : command Bindings.t;
    held : Held_keys.t;
  }

  type outcome = Pending of t | Cancelled | Confirmed

  (* Z/C move, Enter chooses and Esc cancels; Esc's hint names the cancel answer, such as
     "Esc Keep". *)
  let default_keys =
    Bindings.group
      (Bindings.make
         [
           Binding.repeatable Previous Trigger.Left "";
           Binding.repeatable Next Trigger.Right "";
           Binding.press Choose Trigger.Enter "Choose";
           Binding.press Leave Trigger.Back "";
         ])
      Previous Next "Move"

  (* ~default names the answer that starts selected, and so what a fresh Enter gives: every caller
     says which. *)
  let make ?(confirm_first = false) ?(confirm_disabled = false) ?(keys = default_keys) ~message ~cancel ~confirm ~default () =
    { message; confirm; cancel; selected = default; confirm_first; confirm_disabled; keys; held = Held_keys.create () }

  (* The answers in the order they show, left to right. *)
  let answers question = if question.confirm_first then (Confirm, Cancel) else (Cancel, Confirm)
  let label question = function Confirm -> question.confirm | Cancel -> question.cancel
  let selected_index question = if fst (answers question) = question.selected then 0 else 1

  (* Takes every key while the question is open. A key it doesn't use, or one held from before,
     keeps the question open and reaches nothing else. *)
  let update question key =
    match Held_keys.filter question.held key with
    | None -> Pending question
    | Some own -> (
        match Bindings.match_key question.keys own with
        | Some Previous -> Pending { question with selected = fst (answers question) }
        | Some Next -> Pending { question with selected = snd (answers question) }
        | Some Choose when question.selected = Cancel -> Cancelled
        | Some Choose when question.confirm_disabled -> Pending question
        | Some Choose -> Confirmed
        | Some Leave -> Cancelled
        | None -> Pending question)

  (* The hints while the question is open. *)
  let hints question =
    let shown = if question.confirm_disabled && question.selected = Confirm then Bindings.relabel question.keys Choose "" else question.keys in
    let shown =
      match Bindings.get shown Leave with
      | Some leave when leave.label = "" ->
          Bindings.relabel shown Leave (String.sub question.cancel 0 (min 16 (String.length question.cancel)))
      | _ -> shown
    in
    Bindings.hints shown
end

(* A number between two limits that Z and C move by a step, and that stays at a limit, as
   kit.SliderState and kit.StepperState in Zig. *)
module Range = struct
  type command = Less | More
  type t = { value : int; min : int; max : int; step : int; disabled : bool; keys : command Bindings.t }

  (* Z or the left arrow for less, C or the right arrow for more. Both repeat while held. *)
  let default_keys = Bindings.make [ Binding.repeatable Less Trigger.Left "-"; Binding.repeatable More Trigger.Right "+" ]

  (* A value outside the limits starts at the nearest one. *)
  let make ?(min = 0) ?(max = 100) ?(step = 1) ?(disabled = false) value =
    { value = Stdlib.max min (Stdlib.min max value); min; max; step = Stdlib.max 1 step; disabled; keys = default_keys }

  let update range key =
    match Bindings.match_key range.keys key with
    | None -> (range, Ignored)
    | Some _ when range.disabled -> (range, Used)
    | Some action ->
        let next = match action with Less -> Stdlib.max range.min (range.value - range.step) | More -> Stdlib.min range.max (range.value + range.step) in
        if next = range.value then (range, Used) else ({ range with value = next }, Changed)

  let hints range = if range.disabled then [] else Bindings.hints range.keys
end

(* A setting that is on or off. Enter turns it over, once for each press. *)
module Toggle = struct
  type t = { on : bool; disabled : bool; keys : unit Bindings.t }

  let default_keys = Bindings.make [ Binding.press () Trigger.Enter "Toggle" ]
  let make ?(disabled = false) on = { on; disabled; keys = default_keys }

  let update toggle key =
    match Bindings.match_key toggle.keys key with
    | None -> (toggle, Ignored)
    | Some () when toggle.disabled -> (toggle, Used)
    | Some () -> ({ toggle with on = not toggle.on }, Changed)

  let hints toggle = if toggle.disabled then [] else Bindings.hints toggle.keys
end

(* One of a few options side by side, such as a mode. Z and C choose; past the last comes the
   first again. *)
module Choice = struct
  type command = Previous | Next
  type t = { labels : string array; chosen : int; wrap : bool; disabled : bool; keys : command Bindings.t }

  let default_keys =
    Bindings.group (Bindings.make [ Binding.repeatable Previous Trigger.Left ""; Binding.repeatable Next Trigger.Right "" ]) Previous Next "Choose"
  let make ?(chosen = 0) ?(wrap = true) ?(disabled = false) labels = { labels; chosen; wrap; disabled; keys = default_keys }

  (* The option that shows: the last one when there are fewer now. *)
  let shown choice = max 0 (min choice.chosen (Array.length choice.labels - 1))

  let update choice key =
    let count = Array.length choice.labels in
    match Bindings.match_key choice.keys key with
    | None -> (choice, Ignored)
    | Some _ when choice.disabled || count < 2 -> (choice, Used)
    | Some action ->
        let before = shown choice in
        let next =
          match action with
          | Previous -> if before > 0 then before - 1 else if choice.wrap then count - 1 else 0
          | Next -> if before + 1 < count then before + 1 else if choice.wrap then 0 else before
        in
        ({ choice with chosen = next }, if next = before then Used else Changed)

  let hints choice = if choice.disabled || Array.length choice.labels < 2 then [] else Bindings.hints choice.keys
  let label choice = if Array.length choice.labels = 0 then "" else choice.labels.(shown choice)
end

(* Fields declared once, each with a name, a label and a control. The form keeps the focus, gives
   each key to the focused control first, and moves the focus with F/X, or with the arrows where
   a text field has the letters, and with Tab. A change says which field by name. *)
module Form = struct
  type control = Slider of Range.t | Stepper of Range.t | Switch of Toggle.t | Checkbox of Toggle.t | Choice of Choice.t | Text of field
  type 'name entry = { name : 'name; label : string; control : control; invalid : bool }
  type command = Previous | Next | Tab_on
  type 'name t = { fields : 'name entry array; focus : int; keys : command Bindings.t }
  type 'name event = [ `Ignored | `Used | `Changed of 'name ]

  (* F/X or the arrows move to the field above or below and stop at the ends; Tab goes to the next
     one, and from the last to the first. *)
  let default_keys =
    Bindings.group
      (Bindings.make [ Binding.repeatable Previous Trigger.Up ""; Binding.repeatable Next Trigger.Down ""; Binding.press Tab_on Trigger.Tab "" ])
      Previous Next "Field"

  let field name label control = { name; label; control; invalid = false }
  let make fields = { fields = Array.of_list fields; focus = 0; keys = default_keys }

  let at form name =
    let rec find index = if index >= Array.length form.fields then 0 else if form.fields.(index).name = name then index else find (index + 1) in
    find 0

  let control form name = form.fields.(at form name).control
  let focus form = form.fields.(form.focus).name

  (* The value of a field: a number of a slider or a stepper, the chosen option, 1 for on. *)
  let number form name =
    match control form name with
    | Slider range | Stepper range -> range.value
    | Switch toggle | Checkbox toggle -> if toggle.on then 1 else 0
    | Choice choice -> choice.chosen
    | Text _ -> 0

  let text_focus form = match form.fields.(form.focus).control with Text field -> Some field | _ -> None

  (* Moves the focus. A text field that loses it drops a word half spelled. *)
  let set_focus form name =
    let to_ = at form name in
    if to_ <> form.focus then Option.iter field_leave (text_focus form);
    { form with focus = to_ }

  (* Marks a field wrong and gives it the focus, as when a check before saving fails. *)
  let reject form name =
    let fields = Array.copy form.fields in
    let index = at form name in
    fields.(index) <- { (fields.(index)) with invalid = true };
    set_focus { form with fields } name

  let active_keys form = if text_focus form <> None then Bindings.arrows_only form.keys else form.keys

  let control_update control key =
    match control with
    | Slider range -> let range, outcome = Range.update range key in (Slider range, outcome)
    | Stepper range -> let range, outcome = Range.update range key in (Stepper range, outcome)
    | Switch toggle -> let toggle, outcome = Toggle.update toggle key in (Switch toggle, outcome)
    | Checkbox toggle -> let toggle, outcome = Toggle.update toggle key in (Checkbox toggle, outcome)
    | Choice choice -> let choice, outcome = Choice.update choice key in (Choice choice, outcome)
    | Text field -> (Text field, field_key field key)

  (* Gives the key to the focused control, then moves the focus. Every key goes to the control,
     releases too, as a text field's input method needs. *)
  let update form key =
    let entry = form.fields.(form.focus) in
    match control_update entry.control key with
    | control, Changed ->
        let fields = Array.copy form.fields in
        fields.(form.focus) <- { entry with control; invalid = false };
        ({ form with fields }, `Changed entry.name)
    | control, Used ->
        let fields = Array.copy form.fields in
        fields.(form.focus) <- { entry with control };
        ({ form with fields }, `Used)
    | _, Ignored -> (
        let last = Array.length form.fields - 1 in
        if last < 1 then (form, `Ignored)
        else
          match Bindings.match_key (active_keys form) key with
          | Some Previous -> (set_focus form form.fields.(max 0 (form.focus - 1)).name, `Used)
          | Some Next -> (set_focus form form.fields.(min last (form.focus + 1)).name, `Used)
          | Some Tab_on -> (set_focus form form.fields.(if form.focus = last then 0 else form.focus + 1).name, `Used)
          | None -> (form, `Ignored))

  let control_hints = function
    | Slider range | Stepper range -> Range.hints range
    | Switch toggle | Checkbox toggle -> Toggle.hints toggle
    | Choice choice -> Choice.hints choice
    (* A text field has the letters, and its word's hints come with the screen's focus. *)
    | Text _ -> []

  (* The hints of the form's keys, then those of the focused control. *)
  let hints form =
    (if Array.length form.fields > 1 then Bindings.hints (active_keys form) else []) @ control_hints form.fields.(form.focus).control
end

(* A question over the screen, which takes the keys while it is open, and its hints, which replace
   the screen's. *)
module Modal = struct
  type t = { content : Ui.element; hints : Hint.t list }
end

(* What a view returns: everything on the screen for this frame. The kit lays it out and paints
   it once the view returns. *)
module Screen = struct
  type t = {
    title : string option;
    title_end : bool;
    title_suffix : string;
    body : Ui.element option;
    hints : Hint.t list;
    pages : (int * int) option;
    focus : field option;
    modal : Modal.t option;
    notification : string option;
    sheet : (Ui.element * Ui.element) option;
    popover : (Ui.element * Ui.element) option;
    edge_to_edge : bool;
    status : status option;
  }

  (* ~title_end keeps the end of a long title, as for a path; ~title_suffix stays whole, such as
     the input language. *)
  let make ?title ?(title_end = false) ?(title_suffix = "") ?(hints = []) ?pages ?focus ?modal ?notification ?sheet ?popover
      ?(edge_to_edge = false) ?status ~body () =
    { title; title_end; title_suffix; body = Some body; hints; pages; focus; modal; notification; sheet; popover; edge_to_edge; status }
end

(* What the C interface takes of a screen, in the order the stubs read. *)
type raw_screen = {
  raw_title : string option;
  raw_title_end : bool;
  raw_title_suffix : string;
  raw_body : int;
  raw_edge_to_edge : bool;
  raw_hints : (string * string) list;
  raw_pages : int;
  raw_page : int;
  raw_focus : int;
  raw_modal : int;
  raw_modal_hints : (string * string) list;
  raw_notification : string option;
  raw_sheet_over : int;
  raw_sheet_content : int;
  raw_popover_beside : int;
  raw_popover_content : int;
}

external element_number : Ui.element -> int = "%identity"
external show_screen : raw_screen -> unit = "qubix_ml_ui_screen"
external dialog_box : string -> string array -> Tabs_state.t -> int -> Ui.element = "qubix_ml_ui_dialog_box"
external slider_value : int -> int -> int -> bool -> Ui.element = "qubix_ml_ui_slider_value"
external stepper : int -> int -> int -> bool -> Ui.element = "qubix_ml_ui_stepper"
external choice_element : string array -> int -> bool -> Ui.element = "qubix_ml_ui_choice"
external input_with : field -> string -> bool -> bool -> bool -> Ui.element = "qubix_ml_ui_input_with"
external form_field : string -> int -> Ui.element -> bool -> bool -> Ui.element = "qubix_ml_ui_form_field"

(* What a view builds a screen with: the elements of the frame being built. Elements are made
   with Qubix.Ui as well; these take a model's controls and questions. *)
module Builder = struct
  type t = { theme : theme; status : status }

  let theme b = b.theme
  let status b = b.status
  let help (_ : t) others = Ui.help others
  let own_help (_ : t) = Ui.own_help ()
  let text (_ : t) value = Ui.text value
  let list_row (_ : t) ?value ?(selected = false) label = Ui.list_row ~selected (Ui.item ?value label)

  (* A question for the screen's modal: its box, with the selected answer filled, and the hints of
     the keys that answer it. *)
  let dialog (_ : t) (question : Confirmation.t) =
    let first, second = Confirmation.answers question in
    let labels = [| Confirmation.label question first; Confirmation.label question second |] in
    let focus = Tabs_state.make () in
    focus.selected <- Confirmation.selected_index question;
    let disabled = if not question.confirm_disabled then -1 else if first = Confirmation.Confirm then 0 else 1 in
    { Modal.content = dialog_box question.message labels focus disabled; hints = Confirmation.hints question }

  let slider_value (_ : t) (range : Range.t) = slider_value range.value range.min range.max range.disabled
  let stepper (_ : t) (range : Range.t) = stepper range.value range.min range.max range.disabled
  let choice (_ : t) (choice : Choice.t) = choice_element choice.labels choice.chosen choice.disabled
  let input_with (_ : t) ?(active = true) ?(invalid = false) ?(read_only = false) field prompt = input_with field prompt active invalid read_only

  (* The rows of a form: each field's label, marked where the focus is, and its control. *)
  let form b (form : _ Form.t) =
    let label_width = Array.fold_left (fun widest (entry : _ Form.entry) -> max widest (text_width entry.label)) 0 form.fields in
    let rows = Ui.gap (Ui.Px measures.screen_gap) (Ui.column ()) in
    Array.iteri
      (fun index (entry : _ Form.entry) ->
        let focused = index = form.focus in
        let control =
          match entry.control with
          | Form.Slider range -> slider_value b range
          | Form.Stepper range -> stepper b range
          | Form.Switch toggle -> Ui.toggle_switch ~disabled:toggle.disabled toggle.on
          | Form.Checkbox toggle -> Ui.checkbox ~checked:toggle.on ~disabled:toggle.disabled ""
          | Form.Choice shown -> choice b shown
          | Form.Text field -> input_with b ~active:focused ~invalid:entry.invalid field ""
        in
        ignore (Ui.child (form_field entry.label label_width control focused entry.invalid) rows))
      form.fields;
    rows
end

let raw_hints hints = List.map (fun hint -> (Hint.badge hint, hint.Hint.action)) hints

(* Puts what a view returned on the screen. *)
let show (screen : Screen.t) =
  Option.iter Ui.status screen.status;
  let number = Option.fold ~none:(-1) ~some:element_number in
  let pair = Option.fold ~none:(-1, -1) ~some:(fun (one, other) -> (element_number one, element_number other)) in
  let sheet_over, sheet_content = pair screen.sheet and popover_beside, popover_content = pair screen.popover in
  let pages, page = Option.value screen.pages ~default:(0, 0) in
  show_screen
    {
      raw_title = screen.title;
      raw_title_end = screen.title_end;
      raw_title_suffix = screen.title_suffix;
      raw_body = number screen.body;
      raw_edge_to_edge = screen.edge_to_edge;
      raw_hints = raw_hints screen.hints;
      raw_pages = pages;
      raw_page = page;
      raw_focus = Option.value screen.focus ~default:(-1);
      raw_modal = number (Option.map (fun (modal : Modal.t) -> modal.content) screen.modal);
      raw_modal_hints = (match screen.modal with Some modal -> raw_hints modal.hints | None -> []);
      raw_notification = screen.notification;
      raw_sheet_over = sheet_over;
      raw_sheet_content = sheet_content;
      raw_popover_beside = popover_beside;
      raw_popover_content = popover_content;
    }

(* A screen of an app that opens from a menu: its own model behind the functions of its module,
   so that pages of different types share a menu, and two of the same type keep apart. *)
module Page = struct
  type t = {
    update : key -> Action.t;
    view : Builder.t -> Screen.t;
    tick_interval : unit -> int option;
    tick : int -> Action.t;
    focused : bool -> unit;
  }

  (* tick gives the next model and an action, as update does, so that the time can end the
     screen or the app, as when the work it waited for has ended. focused hears when the app
     leaves the front and comes back. *)
  let make ?(tick_interval = fun _ -> None) ?(tick = fun model _ -> (model, Action.Stay)) ?(focused = fun model _ -> model) ~init ~update ~view () =
    let model = ref (init ()) in
    {
      update =
        (fun key ->
          let next, action = update !model key in
          model := next;
          action);
      view = (fun b -> view b !model);
      tick_interval = (fun () -> tick_interval !model);
      tick =
        (fun elapsed_ms ->
          let next, action = tick !model elapsed_ms in
          model := next;
          action);
      focused = (fun on -> model := focused !model on);
    }
end

(* The screens of an app that open from one place, such as a menu, each with its own state for as
   long as the app runs. One is open at a time: it gets the keys, the frames and the time, and
   its Back returns to where it was opened from. *)
module Navigation = struct
  type t = { pages : (string * Page.t) array; mutable current : int option; held : Held_keys.t }

  let make pages = { pages = Array.of_list pages; current = None; held = Held_keys.create () }
  let labels navigation = Array.map fst navigation.pages

  (* Closes the open page. It gets the releases of the keys still down, and keeps its state. *)
  let close navigation =
    match navigation.current with
    | None -> ()
    | Some index ->
        navigation.current <- None;
        List.iter (fun release -> ignore ((snd navigation.pages.(index)).update release)) (Held_keys.hand_over navigation.held)

  (* Opens a page, and closes the one that is open first, also when it is the same one. A key that
     is down now, such as the Enter that opened it, gives it nothing until it is pressed again. *)
  let open_page navigation index =
    if index >= 0 && index < Array.length navigation.pages then begin
      close navigation;
      (* Without an open page the keys that are down are the home's. *)
      ignore (Held_keys.hand_over navigation.held);
      navigation.current <- Some index
    end

  (* Back from the open page closes it; any other action goes on. *)
  let after navigation = function
    | Action.Back ->
        close navigation;
        Action.Stay
    | action -> action

  (* Gives a key to the open page and returns what is left of its action: Back closes the page.
     None when no page is open: the key is the home's. *)
  let update navigation key =
    match Held_keys.filter navigation.held key with
    | None -> Some Action.Stay
    | Some own -> (
        match navigation.current with
        | None -> None
        | Some index -> Some (after navigation ((snd navigation.pages.(index)).update own)))

  let view navigation b = Option.map (fun index -> (snd navigation.pages.(index)).view b) navigation.current
  let tick_interval navigation = Option.bind navigation.current (fun index -> (snd navigation.pages.(index)).tick_interval ())
  (* Gives the time to the open page. Its Back closes it, as a key's does. *)
  let tick navigation elapsed_ms =
    match navigation.current with
    | None -> Action.Stay
    | Some index -> after navigation ((snd navigation.pages.(index)).tick elapsed_ms)

  (* The app has left the front, or is back. The open page first gets the releases of the keys
     still down, as those come up elsewhere, and then hears it. *)
  let focused navigation on =
    let releases = Held_keys.hand_over navigation.held in
    Held_keys.forget navigation.held;
    match navigation.current with
    | None -> ()
    | Some index ->
        let page = snd navigation.pages.(index) in
        List.iter (fun release -> ignore (page.update release)) releases;
        page.focused on
end

(* An app that is a menu of pages: F/X choose one, Enter opens it, and its Back returns to the
   same row. Esc on the menu goes back, which at the root ends the app. *)
module Menu_app = struct
  type t = { title : string; navigation : Navigation.t; menu : List_state.t }

  let make ~title pages =
    { title; navigation = Navigation.make pages; menu = List_state.make ~rows:(measures.body_height / measures.row_height) () }

  let update app key =
    match Navigation.update app.navigation key with
    | Some action -> (app, action)
    | None -> (
        match List_state.handle_key app.menu key (Array.length app.navigation.pages) with
        | Some (List_state.Confirm index) ->
            Navigation.open_page app.navigation index;
            (app, Action.Stay)
        | Some List_state.Cancel -> (app, Action.Back)
        | _ -> (app, Action.Stay))

  let tick_interval app = Navigation.tick_interval app.navigation

  let tick app elapsed_ms = (app, Navigation.tick app.navigation elapsed_ms)

  (* App.mount takes it as ~focused. *)
  let focused app on =
    Navigation.focused app.navigation on;
    app

  let view b app =
    match Navigation.view app.navigation b with
    | Some screen -> screen
    | None ->
        let labels = Navigation.labels app.navigation in
        let count = Array.length labels in
        let hints =
          (if count > 1 then [ { Hint.keys = Hint.Two (Trigger.Up, Trigger.Down); action = "select" } ] else [])
          @ (if count > 0 then [ { Hint.keys = Hint.One Trigger.Enter; action = "open" } ] else [])
          @ [ { Hint.keys = Hint.One Trigger.Back; action = "quit" } ]
        in
        Screen.make ~title:app.title ~hints ~body:(Ui.list ~scroll_bar:true app.menu labels) ()
end

(* Registers the root of the app with the kit: the stubs call it for keys, frames and time. It
   keeps the latest model, and Back or Quit at the root end the app. Call it once, at the app's
   entry point, never in a screen another app may open. *)
module App = struct
  let quits = function Action.Stay -> false | Action.Back | Action.Quit -> true

  let register ~init ~update ~draw ~tick_interval ~tick ~focused =
    let model = ref None in
    let current () =
      match !model with
      | Some value -> value
      | None ->
          let value = init () in
          model := Some value;
          value
    in
    Callback.register "qubix_handle_key" (fun key ->
        let next, action = update (current ()) key in
        model := Some next;
        quits action);
    Callback.register "qubix_render" (fun () -> draw (current ()));
    Callback.register "qubix_tick_interval" (fun () -> Option.value (tick_interval (current ())) ~default:(-1));
    Callback.register "qubix_tick" (fun elapsed_ms ->
        let next, action = tick (current ()) elapsed_ms in
        model := Some next;
        quits action);
    Callback.register "qubix_focused" (fun on -> model := Some (focused (current ()) on))

  (* The frame of a view: the kit's plain background, then the screen the view returns. *)
  let draw_view view model =
    let theme = theme () in
    clear theme.background;
    Ui.frame (fun () -> show (view { Builder.theme; status = status () } model))

  (* tick gives the next model and an action, as update does. focused hears when the app leaves
     the front and comes back: out of the front it draws nothing and gets no keys, but ticks go
     on, and the release of a key held then goes elsewhere, so end there what it started. *)
  let mount ?(tick_interval = fun _ -> None) ?(tick = fun model _ -> (model, Action.Stay)) ?(focused = fun model _ -> model) ~init ~update ~view
      () =
    register ~init ~update ~draw:(draw_view view) ~tick_interval ~tick ~focused

  (* A root that draws its frames itself, with the canvas and frames of the Ui it opens. *)
  let mount_render ?(tick_interval = fun _ -> None) ?(tick = fun model _ -> (model, Action.Stay)) ?(focused = fun model _ -> model) ~init
      ~update ~render () =
    register ~init ~update ~draw:(fun model -> render model { theme = theme (); status = status () }) ~tick_interval ~tick ~focused
end
