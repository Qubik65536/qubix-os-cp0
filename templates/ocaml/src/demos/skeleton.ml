(* Skeleton: grey bars in the shape of the content, while it loads. *)

type state = Normal | No_results | Disabled

let control = Control.make [| (Normal, "Normal"); (No_results, "No Results"); (Disabled, "Disabled") |]
let files = [| "notes.txt"; "photo.jpg"; "track.mp3" |]
let file_size = "2 KB"

(* How long the bars guess the names are, in characters, so that they look like names. *)
let guesses = [| 15; 12; 10 |]

let loaded = ref false

(* The guide picked another state. *)
let state_changed () = loaded := false

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        loaded := not !loaded;
        control.result <- (if !loaded then "Loaded" else "Loading")
      end;
      Stay

(* The same rows loading and loaded, so nothing jumps when the content arrives. *)
let rows () =
  let open Qubix.Ui in
  let row_of name guess =
    row ()
    |> children
         [
           (if !loaded then text name |> color Name else skeleton guess);
           spacer ();
           (if !loaded then text file_size else skeleton (String.length file_size));
         ]
  in
  column () |> fill_width |> gap Medium |> children (Array.to_list (Array.map2 row_of files guesses))

let view () =
  let empty = !loaded && Control.state control = No_results in
  let content = if empty then Qubix.Ui.empty_state "This folder is empty." else rows () in
  content |> Qubix.Ui.disabled (Control.disabled control) |> Control.view control ~hints:[ ("Ent", "Load") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Skeleton";
      category = Feedback;
      kind = Component;
      file = "skeleton";
      api = [ "ui.skeleton"; "ui.emptyState" ];
      terms = [ "loading"; "placeholder"; "shimmer"; "empty" ];
      use_case = "Show rows that are on their way, such as a folder being read.";
      keys = "Enter loads or unloads.";
      result = "Rows keep their places when content arrives. Empty says so.";
    }
    ~handle_key view
