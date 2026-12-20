(* Bindings to the kit's C interface (kit/include/qubix.h), through the stubs in
   qubix_stubs.c. Drawing works only while the kit renders a frame. *)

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
  selected_fill : bool;
}

type status = {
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
}

type key = { named : int; character : char; down : bool; ctrl : bool; alt : bool }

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

let width = 320
let height = 170

let is key named = key.named = named
let character key = if key.named = Key.character then Some key.character else None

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

(* The background's dots without the background colour. *)
external dots : unit -> unit = "qubix_ml_dots"
external title_bar : string -> unit = "qubix_ml_title_bar"
external title_bar_status : string -> status -> unit = "qubix_ml_title_bar_status"

(* Keys and their actions, then the number of pages and the current one; 0 pages for none. *)
external hint_bar : (string * string) list -> int -> int -> unit = "qubix_ml_hint_bar"

external tile : rect -> int -> string -> bool -> unit = "qubix_ml_tile"
external list_item : rect -> int -> string -> bool -> unit = "qubix_ml_list_item"
external text_field : rect -> string -> string -> unit = "qubix_ml_text_field"
(* Text fields with English and Pinyin input, kept by the kit by number: Ctrl+Space switches.
   Pass every key, releases too, and act on those the field ignores. Up to eight are open;
   field_open gives -1 after that. Draw a field after what its candidates may cover. *)
type field = int
type field_outcome = Ignored | Used | Changed

external field_open : int -> bool -> field = "qubix_ml_field_open"
external field_close : field -> unit = "qubix_ml_field_close"
external field_key : field -> key -> field_outcome = "qubix_ml_field_key"
external field_text : field -> string = "qubix_ml_field_text"
external field_set_text : field -> string -> unit = "qubix_ml_field_set_text"

(* Whether a word is being spelled in Pinyin; field_leave drops it when focus moves on. *)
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

(* Days after Jan 1, 1970, as a date. *)
external date_from_days : int -> date = "qubix_ml_date_from_days"
external date_weekday : date -> string = "qubix_ml_date_weekday"

(* As the kit writes dates: "Dec 18, 2026". *)
external date_print : date -> string = "qubix_ml_date_print"

let text x y s color = text_in Mono x y s color
let text_right right y s color = text (right - text_width s) y s color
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

  (* Moves the selection on a list of count rows. The kit numbers what happened; the row is
     the selection it leaves. *)
  let handle_key state key count =
    match key_number state key count with
    | 1 -> Some (Select state.selected)
    | 2 -> Some (Confirm state.selected)
    | 3 -> Some Cancel
    | _ -> None
end

(* The chosen one of a few options side by side, such as tabs or the states of a demo. *)
module Tabs_state = struct
  (* The fields are in the order of qubix_tabs_state, which the stubs read. *)
  type t = {
    mutable selected : int;
    mutable wrap : bool;  (* past the last comes the first *)
    mutable vertical : bool;  (* F/X move instead of Z/C *)
    mutable disabled : bool;  (* shown muted; a key that would move says Disabled *)
  }

  type event = Select of int | Disabled

  let make ?(wrap = true) ?(vertical = false) ?(disabled = false) () = { selected = 0; wrap; vertical; disabled }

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

  (* Colour roles, in the order of qubix_theme. Muted is the role of disabled parts, the
     wallpaper's colour. *)
  type role = Main | Text_on_main | Highlight | Background | Tile | Selected_tile | Icon | Name | Text | Wallpaper | Muted

  (* The spacing scale: Tiny 2 pixels, Small 4, Medium 8, Large 12, or any other distance. *)
  type space = Tiny | Small | Medium | Large | Px of int

  (* Where children sit across their parent's direction, and how they share the room along it. *)
  type align = Stretch | Start | Center | End
  type justify = Start | Center | End | Between
  type corner = Top_left | Top_right | Bottom_left | Bottom_right

  (* Plain tabs are as wide as their names; segmented ones share the width, the chosen one filled. *)
  type tab_style = Plain | Segmented

  (* A row of a list: a name, and maybe an icon before it and a value at its right end. *)
  type item = { label : string; value : string option; icon : int option }

  let pixels = function Tiny -> 2 | Small -> 4 | Medium -> 8 | Large -> 12 | Px amount -> amount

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

  (* What every screen shares. The kit places it. *)
  external root : unit -> element = "qubix_ml_ui_root" [@@noalloc]
  external add : element -> unit = "qubix_ml_ui_add" [@@noalloc]
  external title : string -> unit = "qubix_ml_ui_title" [@@noalloc]

  (* What the title bar shows: battery, charging, Wi-Fi and the clock come from this. *)
  external status : status -> unit = "qubix_ml_ui_status" [@@noalloc]

  external hint : string -> string -> unit = "qubix_ml_ui_hint" [@@noalloc]
  external pages : int -> int -> unit = "qubix_ml_ui_pages" [@@noalloc]
  external notification : string -> unit = "qubix_ml_ui_notification" [@@noalloc]

  (* A question over the screen, with a button for each answer; focus says which is focused. *)
  external dialog : string -> string array -> Tabs_state.t -> unit = "qubix_ml_ui_dialog" [@@noalloc]

  let hints all = List.iter (fun (key, action) -> hint key action) all

  (* Elements. *)
  external column : unit -> element = "qubix_ml_ui_column" [@@noalloc]
  external row : unit -> element = "qubix_ml_ui_row" [@@noalloc]
  external box : unit -> element = "qubix_ml_ui_box" [@@noalloc]

  (* Grows, and pushes what follows it to the end. *)
  external spacer : unit -> element = "qubix_ml_ui_spacer" [@@noalloc]

  external text : string -> element = "qubix_ml_ui_text" [@@noalloc]
  external icon : int -> element = "qubix_ml_ui_icon" [@@noalloc]
  external paint_number : int -> element = "qubix_ml_ui_paint" [@@noalloc]

  (* A drawing of the app's own, in the rectangle that layout gives it. Give it a size, or let it
     grow: on its own it has none. *)
  let paint draw =
    if !painted = Array.length painters then box ()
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

  (* Components. They only draw: List_state and Tabs_state handle the keys. *)
  module Stub = struct
    external list : List_state.t -> string array -> bool -> element = "qubix_ml_ui_list" [@@noalloc]
    external list_items : List_state.t -> item array -> bool -> element = "qubix_ml_ui_list_items" [@@noalloc]
    external list_row : item -> bool -> element = "qubix_ml_ui_list_row" [@@noalloc]
    external tabs : Tabs_state.t -> string array -> tab_style -> element = "qubix_ml_ui_tabs" [@@noalloc]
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
    external description_list : string array -> string array -> int -> element = "qubix_ml_ui_description_list" [@@noalloc]
  end

  let item ?value ?icon label = { label; value; icon }

  (* The rows in view of a list of names. *)
  let list ?(scroll_bar = false) state names = Stub.list state names scroll_bar

  (* The rows in view of a list of items, with values and icons. *)
  let list_items ?(scroll_bar = false) state items = Stub.list_items state items scroll_bar

  let list_row ?(selected = false) item = Stub.list_row item selected
  let tabs ?(style = Plain) state labels = Stub.tabs state labels style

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

  (* Labels and values in two columns, the values lined up; selected marks a label. *)
  let description_list ?selected labels values =
    Stub.description_list labels values (Option.value selected ~default:(-1))
end
