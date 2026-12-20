(* Event log: a scrolling record of what happened, newest at the bottom. *)

let kinds = [| "door opened"; "door closed"; "motion" |]
let max_entries = 20
let rows = 6

(* Each entry is the second it happened and its kind, oldest first. *)
let log = ref [||]
let scroll = ref 0
let seconds_ms = ref 0
let count () = Array.length !log
let last_view () = max 0 (count () - rows)

let add kind =
  let kept = if count () = max_entries then Array.sub !log 1 (max_entries - 1) else !log in
  log := Array.append kept [| (!seconds_ms / 1000, kind) |];
  scroll := last_view ()

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.backspace then begin
      log := [||];
      scroll := 0
    end;
    (match Qubix.character key with Some ('1' .. '3' as character) -> add (Char.code character - Char.code '1') | _ -> ());
    (match Ui.direction key with
    | Some Ui.Up -> scroll := max 0 (!scroll - 1)
    | Some Ui.Down -> scroll := min (!scroll + 1) (last_view ())
    | _ -> ());
    Stay
  end

(* A clock for the timestamps, while the log is open. *)
let tick_interval () = Some 1000

let tick ms = seconds_ms := min (!seconds_ms + ms) 0xFFFF_FFFF

let render (context : Qubix.context) =
  let theme = context.theme in
  if count () = 0 then ignore (Ui.paragraph 30 "Press 1, 2 or 3 to log an event." theme.text);
  for row = 0 to min rows (count () - !scroll) - 1 do
    let second, kind = !log.(!scroll + row) in
    Qubix.text Ui.left
      (26 + (row * 20))
      (Printf.sprintf "%4d s  %s" second kinds.(kind))
      (if !scroll + row + 1 = count () then theme.highlight else theme.name)
  done;
  Qubix.title_bar "event log";
  Qubix.hint_bar [ ("1-3", "log"); ("f/x", "scroll"); ("bksp", "clear") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Event log";
        category = Demo.Recipes;
        file = "event_log";
        terms = [ "log"; "history"; "scroll"; "timestamps" ];
        use_case = "Keep the last twenty events and scroll through them.";
        keys = "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.";
        result = "The newest line is highlighted. After twenty, the oldest goes.";
      };
    handle_key;
    render;
    tick_interval;
    tick;
  }
