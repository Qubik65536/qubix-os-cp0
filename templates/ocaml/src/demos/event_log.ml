(* Event log: a scrolling record of what happened, newest at the bottom. *)

let kinds = [| "door opened"; "door closed"; "motion" |]
let most = 20
let rows = 6

(* Each entry: the second it happened, and its kind. The oldest first. *)
let log = ref [||]

let scroll = ref 0
let clock_ms = ref 0

(* Logs an event, dropping the oldest when the log is full, and scrolls to it. *)
let add kind =
  let kept = if Array.length !log = most then Array.sub !log 1 (most - 1) else !log in
  log := Array.append kept [| (!clock_ms / 1000, kind) |];
  scroll := max 0 (Array.length !log - rows)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.backspace then begin
      log := [||];
      scroll := 0
    end;
    (match Qubix.character key with Some ('1' .. '3' as character) -> add (Char.code character - Char.code '1') | _ -> ());
    (match Qubix.nav key with
    | Some Up -> scroll := max 0 (!scroll - 1)
    | Some Down -> scroll := min (!scroll + 1) (max 0 (Array.length !log - rows))
    | _ -> ());
    Stay
  end

(* A clock for the timestamps, while the log is open. *)
let tick_interval () = Some 1000

let tick elapsed_ms = clock_ms := !clock_ms + elapsed_ms

let view () =
  let open Qubix.Ui in
  hints [ ("1-3", "log"); ("f/x", "scroll"); ("bksp", "clear") ];
  let count = Array.length !log in
  let empty = if count = 0 then [ text "Press 1, 2 or 3 to log an event." |> wrap ] else [] in
  let shown = Array.sub !log !scroll (min (!scroll + rows) count - !scroll) in
  let entry offset (second, kind) =
    let newest = !scroll + offset + 1 = count in
    text (Printf.sprintf "%4d s  %s" second kinds.(kind)) |> color (if newest then Highlight else Name)
  in
  column () |> padding Small |> gap Medium |> children (empty @ Array.to_list (Array.mapi entry shown)) |> add

let demo =
  Demo.of_view ~tick_interval ~tick
    {
      name = "Event log";
      category = Recipes;
      kind = Recipe;
      file = "event_log";
      api = [ "tickInterval"; "tick" ];
      terms = [ "log"; "history"; "scroll"; "timestamps" ];
      use_case = "Keep the last twenty events and scroll through them.";
      keys = "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.";
      result = "The newest line is highlighted. After twenty, the oldest goes.";
    }
    ~handle_key view
