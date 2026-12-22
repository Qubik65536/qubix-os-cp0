(* Hold key: telling a tap from a hold, as Esc and Tab do on the device. *)

let hold_ms = 600
let down = ref false
let held_ms = ref 0
let verdict = ref "Hold or tap Enter."

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.enter then
      if key.down && not !down then begin
        down := true;
        held_ms := 0;
        verdict := "Down..."
      end
      else if (not key.down) && !down then begin
        down := false;
        if !held_ms < hold_ms then verdict := "Tap"
      end;
    Stay
  end

(* While the key is down, count time until it becomes a hold. *)
let tick_interval () = if !down && !held_ms < hold_ms then Some 20 else None

let tick elapsed_ms =
  held_ms := !held_ms + elapsed_ms;
  (* A hold acts while the key is still down, as Tab locks before it is released. *)
  if !held_ms >= hold_ms then verdict := "Hold"

let view () =
  let open Qubix.Ui in
  hints [ ("Ent", "Tap or Hold"); ("Esc", "Back") ];
  let held = min !held_ms hold_ms in
  column () |> padding Small |> gap Large
  |> children
       [
         text !verdict |> color Name;
         progress (held * 100 / hold_ms) ~caption:(Printf.sprintf "%d ms of %d" (min !held_ms 9999) hold_ms);
         text "The hold happens at 600 ms, before you let go." |> wrap;
       ]
  |> add

let demo =
  Demo.of_view ~tick_interval ~tick
    {
      name = "Hold Key";
      category = Input;
      kind = Recipe;
      file = "hold_key";
      api = [ "KeyEvent.phase"; "tickInterval"; "ui.progress" ];
      terms = [ "hold"; "tap"; "long press"; "key up" ];
      use_case = "One key, two actions: tap for one, hold for the other.";
      keys = "Tap Enter, then hold it for a second.";
      result = "A tap shows on release. A hold shows at 600 ms while the key is still down.";
    }
    ~handle_key view
