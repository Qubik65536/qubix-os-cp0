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
