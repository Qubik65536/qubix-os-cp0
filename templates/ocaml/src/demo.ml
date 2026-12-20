(* What a demo gives the catalogue: a description for its list and guide, and its behaviour. *)

(* Where a demo is listed. The kit's examples fill the first page, the proposed controls the second. *)
type category = Widgets | Input | Drawing | Style | Runtime | Recipes | Actions | Fields | Navigation | Feedback | Views | Data

let categories = [| Widgets; Input; Drawing; Style; Runtime; Recipes; Actions; Fields; Navigation; Feedback; Views; Data |]

let title = function
  | Widgets -> "Widgets"
  | Input -> "Input"
  | Drawing -> "Drawing"
  | Style -> "Style"
  | Runtime -> "Runtime"
  | Recipes -> "Recipes"
  | Actions -> "Actions"
  | Fields -> "Fields"
  | Navigation -> "Navigation"
  | Feedback -> "Feedback"
  | Views -> "Views"
  | Data -> "Data"

let icon =
  let open Qubix.Icon in
  function
  | Widgets -> widgets
  | Input -> keyboard
  | Drawing -> drawing
  | Style -> style
  | Runtime -> runtime
  | Recipes -> recipes
  | Actions -> actions
  | Fields -> fields
  | Navigation -> navigation
  | Feedback -> feedback
  | Views -> views
  | Data -> data

(* What the guide shows. Keep each part to a sentence or two: the screen has eight lines. *)
type info = {
  name : string;
  category : category;
  (* The source, without folder and extension: "title_bar" is src/demos/title_bar.ml. *)
  file : string;
  (* Other words that find this demo in search, such as kit functions or other names. *)
  terms : string list;
  use_case : string;
  keys : string;
  result : string;
}

(* After a key: keep the demo open, or go back to the list. *)
type reply = Stay | Leave

type t = {
  info : info;
  (* Gets every key event, including releases. *)
  handle_key : Qubix.key -> reply;
  (* Says what is on the screen with the Ui, under the demo's title. *)
  view : unit -> unit;
  (* For animations: milliseconds until the next tick, or none while the demo rests. *)
  tick_interval : unit -> int option;
  tick : int -> unit;
}

(* For demos that never animate. *)
let resting () = None
let no_tick (_ : int) = ()

(* A demo that builds its screen with the kit's Ui instead of drawing it: view adds elements, and
   the kit lays them out and paints them over the background. The title bar shows the demo's name
   in lowercase, as titles are, unless view sets another. *)
let of_view ?(tick_interval = resting) ?(tick = no_tick) info ~handle_key view =
  let title = String.lowercase_ascii info.name in
  let with_title () =
    Qubix.Ui.title title;
    view ()
  in
  { info; handle_key; view = with_title; tick_interval; tick }
