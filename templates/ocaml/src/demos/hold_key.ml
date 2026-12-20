(* Hold key: telling a tap from a hold, as Esc and Tab do on the device. *)

let hold_ms = 600
let down = ref false
let held_ms = ref 0
let verdict = ref "hold or tap Enter"

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.enter then begin
      if key.down && not !down then begin
        down := true;
        held_ms := 0;
        verdict := "down..."
      end
      else if (not key.down) && !down then begin
        down := false;
        if !held_ms < hold_ms then verdict := "tap"
      end
    end;
    Stay
  end

(* While the key is down, count time until it becomes a hold. *)
let tick_interval () = if !down && !held_ms < hold_ms then Some 20 else None

let tick elapsed_ms =
  held_ms := !held_ms + elapsed_ms;
  (* A hold acts while the key is still down, as Tab locks before it is released. *)
  if !held_ms >= hold_ms then verdict := "hold"

let render (context : Qubix.context) =
  let theme = context.theme in
  let bar = Qubix.rect Ui.left 50 300 12 in
  Qubix.stroke bar 1 theme.main;
  Qubix.fill (Qubix.rect (bar.x + 1) (bar.y + 1) (min !held_ms hold_ms * 298 / hold_ms) 10) theme.highlight;
  Qubix.text Ui.left 30 !verdict theme.name;
  Qubix.text Ui.left 74 (Printf.sprintf "%d ms of %d" (min !held_ms 9999) hold_ms) theme.text;
  ignore (Ui.paragraph 98 "The hold happens at 600 ms, before you let go." theme.text);
  Qubix.title_bar "hold key";
  Qubix.hint_bar [ ("ent", "tap or hold"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Hold key";
        category = Demo.Input;
        file = "hold_key";
        terms = [ "hold"; "tap"; "long press"; "key up" ];
        use_case = "One key, two actions: tap for one, hold for the other.";
        keys = "Tap Enter, then hold it for a second.";
        result = "A tap shows on release. A hold shows at 600 ms while the key is still down.";
      };
    handle_key;
    render;
    tick_interval;
    tick;
  }
