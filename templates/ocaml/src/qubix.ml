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
external text_width : string -> int = "qubix_ml_text_width"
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
external theme : unit -> theme = "qubix_ml_theme"
external status : unit -> status = "qubix_ml_status"

let text x y s color = text_in Mono x y s color
let text_right right y s color = text (right - text_width s) y s color
let rect x y w h = { x; y; w; h }
