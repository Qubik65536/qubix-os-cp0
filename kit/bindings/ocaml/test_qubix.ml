(* Tests of what the OCaml binding gives an app above the C interface: bindings and their hints,
   a question, controls, a form, a menu of two counters and the screen they return. An app's
   dune test runs them with the kit's stand-ins. *)

open Qubix

(* What the stand-ins noted since the last read, one call to a line. *)
external notes : unit -> string = "stand_in_notes"

let check label condition = if not condition then failwith ("failed: " ^ label)
let key ?(character = '\000') named = { named; character; down = true; ctrl = false; alt = false; shift = false; fn = false; repeat = false; sym = false }
let typed character = key ~character Key.character
let held key = { key with repeat = true }
let badges hints = List.map (fun hint -> Hint.badge hint ^ " " ^ hint.Hint.action) hints

(* Counter, as an app writes it: a model, update and view. *)
module Counter = struct
  type row = { label : string; value : int }
  type model = { parts : row; question : Confirmation.t option }
  type command = Less | More | Reset | Leave

  let init () = { parts = { label = "Parts"; value = 7 }; question = None }

  let keys =
    Bindings.make
      [
        Binding.repeatable Less Left "-";
        Binding.repeatable More Right "+";
        Binding.press Reset Enter "Reset";
        Binding.press Leave Back "Back";
      ]

  let update model key =
    let set value = ({ model with parts = { model.parts with value } }, Action.Stay) in
    match model.question with
    | Some question -> (
        match Confirmation.update question key with
        | Pending next -> ({ model with question = Some next }, Action.Stay)
        | Cancelled -> ({ model with question = None }, Action.Stay)
        | Confirmed -> ({ parts = { model.parts with value = 0 }; question = None }, Action.Stay))
    | None -> (
        match Bindings.match_key keys key with
        | Some Less -> set (max 0 (model.parts.value - 1))
        | Some More -> set (min 65535 (model.parts.value + 1))
        | Some Reset ->
            let question = Confirmation.make ~message:"Reset the count?" ~cancel:"Keep" ~confirm:"Reset" ~default:Cancel () in
            ({ model with question = Some question }, Action.Stay)
        | Some Leave -> (model, Action.Back)
        | None -> (model, Action.Stay))

  let view b model =
    Screen.make ~title:"Parts"
      ~body:(Builder.list_row b model.parts.label ~value:(string_of_int model.parts.value))
      ~hints:(Bindings.hints keys)
      ?modal:(Option.map (Builder.dialog b) model.question)
      ()
end

let test_bindings () =
  check "enter resets" (Bindings.match_key Counter.keys (key Key.enter) = Some Counter.Reset);
  check "a held enter does nothing" (Bindings.match_key Counter.keys (held (key Key.enter)) = None);
  check "a held c counts" (Bindings.match_key Counter.keys (held (typed 'c')) = Some Counter.More);
  check "ctrl+c is not c" (Bindings.match_key Counter.keys { (typed 'c') with ctrl = true } = None);
  check "the hints name the keys" (badges (Bindings.hints Counter.keys) = [ "Z -"; "C +"; "Ent Reset"; "Esc Back" ]);
  let moved = Bindings.group (Bindings.remap Counter.keys Counter.Reset Trigger.Space) Counter.Less Counter.More "Count" in
  check "a remap and a group move the hints" (badges (Bindings.hints moved) = [ "Z/C Count"; "Spc Reset"; "Esc Back" ]);
  let pages = Bindings.group (Bindings.make [ Binding.press 0 (Trigger.Named Key.pgup) ""; Binding.press 1 (Trigger.Named Key.pgdn) "" ]) 0 1 "Page" in
  check "two keys share a badge" (badges (Bindings.hints pages) = [ "Fn+L/M Page" ])

let test_pages () =
  let pages = Tabs_state.make ~pages:true () in
  let turn key = Tabs_state.handle_key pages key 3 in
  check "l goes round to the last page" (turn (typed 'l') = Some (Select 2));
  check "a held m stops there" (turn (held (typed 'm')) = None);
  check "a new press goes on to the first page" (turn (typed 'm') = Some (Select 0));
  pages.typing <- true;
  check "a field has the letters" (turn (typed 'm') = None && turn (typed 'c') = None);
  check "page down turns, page up goes back" (turn (key Key.pgdn) = Some (Select 1) && turn (key Key.pgup) = Some (Select 0));
  check "tabs that aren't pages leave m" (Tabs_state.handle_key (Tabs_state.make ()) (typed 'm') 3 = None)

let test_counter () =
  let before = Counter.init () in
  let after, action = Counter.update before (typed 'c') in
  check "the model before stays" (before.parts.value = 7);
  check "C Counts" (after.parts.value = 8 && action = Action.Stay);
  let asking, _ = Counter.update after (key Key.enter) in
  let asking, _ = Counter.update asking (held (key Key.enter)) in
  let kept, _ = Counter.update asking (key Key.enter) in
  check "keep leaves the count" (kept.parts.value = 8 && kept.question = None);
  let asking, _ = Counter.update kept (key Key.enter) in
  let moved, _ = Counter.update asking (typed 'c') in
  let reset, _ = Counter.update moved (key Key.enter) in
  check "reset sets it to zero" (reset.parts.value = 0);
  check "Esc Leaves" (snd (Counter.update reset (key Key.esc)) = Action.Back)

let test_question () =
  let apply = Confirmation.make ~confirm_disabled:true ~message:"Apply?" ~cancel:"Review" ~confirm:"Apply" ~default:Confirm () in
  (match Confirmation.update apply (key Key.enter) with
  | Pending next -> check "a disabled answer offers no enter" (badges (Confirmation.hints next) = [ "Z/C Move"; "Esc Review" ])
  | _ -> failwith "failed: a disabled answer can't be given");
  check "Esc Cancels" (Confirmation.update apply (key Key.esc) = Cancelled)

let test_controls () =
  let volume = Range.make ~step:10 95 in
  let volume, outcome = Range.update volume (typed 'c') in
  check "a slider stops at its limit" (volume.value = 100 && outcome = Changed);
  check "at the limit nothing changes" (snd (Range.update volume (typed 'c')) = Used);
  check "esc is for the screen" (snd (Range.update volume (key Key.esc)) = Ignored);
  let wifi, _ = Toggle.update (Toggle.make false) (key Key.enter) in
  check "a switch turns over" (wifi.on && snd (Toggle.update wifi (held (key Key.enter))) = Ignored);
  let mode, _ = Choice.update (Choice.make [| "Type"; "Mouse"; "Media" |]) (typed 'z') in
  check "a choice goes round" (Choice.label mode = "Media" && badges (Choice.hints mode) = [ "Z/C Choose" ])

let test_fewer_options () =
  let all = [| "A"; "B"; "C"; "D"; "E" |] in
  List.iter
    (fun wrap ->
      let choice count = Choice.make ~chosen:4 ~wrap (Array.sub all 0 count) in
      check "the last option shows when there are fewer" (Choice.label (choice 2) = "B" && Choice.label (choice 0) = "" && Choice.label (choice 5) = "E");
      let back, outcome = Choice.update (choice 2) (typed 'z') in
      check "z goes on from the option that shows" (Choice.label back = "A" && outcome = Changed);
      let on, outcome = Choice.update (choice 2) (typed 'c') in
      check "so does c" ((Choice.label on, on.chosen, outcome) = if wrap then ("A", 0, Changed) else ("B", 1, Used));
      List.iter (fun count -> check "with one option or none nothing changes" (snd (Choice.update (choice count) (typed 'c')) = Used)) [ 1; 0 ];
      let still, outcome = Choice.update { (choice 2) with disabled = true } (typed 'z') in
      check "nor while disabled" (Choice.label still = "B" && outcome = Used))
    [ true; false ]

type setting = Volume | Brightness

let test_form () =
  let form = Form.make [ Form.field Volume "Volume" (Slider (Range.make ~step:10 70)); Form.field Brightness "Brightness" (Slider (Range.make ~step:5 40)) ] in
  let form, first = Form.update form (typed 'c') in
  let form, moved = Form.update form (typed 'x') in
  let form, second = Form.update form (typed 'c') in
  check "the form names the field that changed" (first = `Changed Volume && moved = `Used && second = `Changed Brightness);
  check "each field keeps its value" (Form.number form Volume = 80 && Form.number form Brightness = 45);
  let form, _ = Form.update form (key Key.tab) in
  check "tab goes round" (Form.focus form = Volume);
  check "the hints are the form's, then the control's" (badges (Form.hints form) = [ "F/X Field"; "Z -"; "C +" ])

let test_menu () =
  let page () = Page.make ~init:Counter.init ~update:Counter.update ~view:Counter.view () in
  let tools = Menu_app.make ~title:"Tools" [ ("Counter", page ()); ("Counter 2", page ()) ] in
  let press tools key = snd (Menu_app.update tools key) in
  List.iter (fun key -> check "the menu stays" (press tools key = Action.Stay)) [ key Key.enter; typed 'c'; held (typed 'c'); key Key.esc ];
  List.iter (fun key -> ignore (press tools key)) [ typed 'x'; key Key.enter; typed 'z' ];
  ignore (notes ());
  Ui.frame (fun () -> show (Menu_app.view { Builder.theme = theme (); status = status () } tools));
  check "the open counter has the screen" (List.mem "title Parts" (String.split_on_char '\n' (notes ())));
  ignore (press tools (key Key.esc));
  check "esc on the menu leaves the app" (press tools (key Key.esc) = Action.Back);
  check "the root ends at back and quit" (App.quits Action.Back && App.quits Action.Quit && not (App.quits Action.Stay))

let test_menu_focus () =
  let heard = ref [] in
  let hear word = heard := word :: !heard in
  let tone =
    Page.make
      ~init:(fun () -> ())
      ~update:(fun () (key : key) ->
        if key.named = Key.space then hear (if key.down then "on" else "off");
        ((), Action.Stay))
      ~focused:(fun () on -> hear (if on then "front" else "left"))
      ~view:(fun b () -> Screen.make ~title:"Tone" ~body:(Builder.text b "Hold Space.") ())
      ()
  in
  let tools = Menu_app.make ~title:"Tools" [ ("Tone", tone) ] in
  let focus on = ignore (Menu_app.focused tools on) in
  focus false;
  focus true;
  List.iter (fun key -> ignore (Menu_app.update tools key)) [ key Key.enter; key Key.space ];
  focus false;
  focus true;
  check "a menu tells its open page that the app left the front" (List.rev !heard = [ "on"; "off"; "left"; "front" ])

let test_page_over_page () =
  (* The other page, and the open one again. *)
  List.iter
    (fun next ->
      let heard = [| []; [] |] in
      let tone index =
        Page.make
          ~init:(fun () -> ())
          ~update:(fun () (key : key) ->
            heard.(index) <- (if key.down then "on" else "off") :: heard.(index);
            ((), Action.Stay))
          ~view:(fun b () -> Screen.make ~title:"Tone" ~body:(Builder.text b "Hold Space.") ())
          ()
      in
      let pages = Navigation.make [ ("Tone", tone 0); ("Tone 2", tone 1) ] in
      let press key = ignore (Navigation.update pages key) in
      Navigation.open_page pages 0;
      press (key Key.space);
      Navigation.open_page pages next;
      check "a page opened over another gives it its releases" (pages.current = Some next && heard.(0) = [ "off"; "on" ]);
      List.iter press [ held (key Key.space); { (key Key.space) with down = false } ];
      Navigation.close pages;
      check "once, and gets no key that is down" (heard = [| [ "off"; "on" ]; [] |]);
      Navigation.open_page pages next;
      press (key Key.space);
      check "a new press is the open page's" (List.hd heard.(next) = "on"))
    [ 1; 0 ]

let test_screen () =
  let model, _ = Counter.update (Counter.init ()) (key Key.enter) in
  ignore (notes ());
  Ui.frame (fun () -> show (Counter.view { Builder.theme = theme (); status = status () } model));
  let shown = notes () in
  let has line = List.mem line (String.split_on_char '\n' shown) in
  check "the screen has its title" (has "title Parts");
  check "a question's hints replace the screen's" (has "hint Esc Keep" && not (has "hint Ent Reset"))

let test_limits () =
  ignore (notes ());
  Ui.frame (fun () ->
      for _ = 0 to 256 do
        ignore (Ui.paint (fun _ _ -> ()))
      done);
  check "a frame with too many drawings says so" (List.mem "paint room full 256" (String.split_on_char '\n' (notes ())))

external press_root : key -> bool = "stand_in_press"
external root_tick_interval : unit -> int = "stand_in_tick_interval"
external render_root : unit -> unit = "stand_in_render"
external tick_root : int -> bool = "stand_in_tick"
external focus_root : bool -> unit = "stand_in_focused"

let test_mount () =
  (* The registration of a root, as an app's app.ml has it. *)
  Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ();
  check "the root keeps its model" (not (press_root (typed 'c')) && not (press_root (typed 'c')));
  check "no ticks" (root_tick_interval () = -1);
  ignore (notes ());
  render_root ();
  check "the root's screen shows its count" (List.exists (fun line -> line = "hint Z -") (String.split_on_char '\n' (notes ())));
  check "esc ends the app" (press_root (key Key.esc))

(* Counter with a timer that Space starts and that ends the app when it runs out. It waits while
   the app is out of the front. *)
module Timed = struct
  type model = { counter : Counter.model; left_ms : int; away : bool }

  let init () = { counter = Counter.init (); left_ms = 0; away = false }

  let update model key =
    if key.down && is key Key.space then ({ model with left_ms = 300 }, Action.Stay)
    else
      let counter, action = Counter.update model.counter key in
      ({ model with counter }, action)

  let view b model = Counter.view b model.counter
  let tick_interval model = if model.left_ms > 0 && not model.away then Some 100 else None

  let tick model elapsed_ms =
    let left_ms = max 0 (model.left_ms - elapsed_ms) in
    ({ model with left_ms }, if left_ms = 0 then Action.Quit else Action.Stay)

  let focused model on = { model with away = not on }
end

let test_time_and_focus () =
  Qubix.App.mount ~tick_interval:Timed.tick_interval ~tick:Timed.tick ~focused:Timed.focused ~init:Timed.init ~update:Timed.update
    ~view:Timed.view ();
  check "space starts the timer" ((not (press_root (key Key.space))) && root_tick_interval () = 100);
  focus_root false;
  check "out of the front it waits" (root_tick_interval () = -1);
  focus_root true;
  check "time is left" (not (tick_root 100));
  check "the end of the time ends the app" (tick_root 200)

let test_move_by () =
  let list = List_state.make ~rows:4 () in
  check "a page down" (List_state.move_by list 4 10 = Some (List_state.Select 4));
  check "past the end stops at the last row" (List_state.move_by list 100 10 = Some (List_state.Select 9));
  check "at the end it stays" (List_state.move_by list 1 10 = None);
  check "an empty list stays" (List_state.move_by list 1 0 = None)

let test_shorter_list () =
  let list = List_state.make ~rows:3 ~scroll:As_needed () in
  list.selected <- 14;
  list.top <- 12;
  List_state.clamp list 5;
  List_state.clamp list 18;
  check "a shorter list keeps as many rows in view as it can" (list.selected = 4 && list.top = 2);
  check "it goes on from the last row there is" (List_state.move_by list (-1) 2 = Some (List_state.Select 0));
  List.iter
    (fun (wrap, moved, selected) ->
      let tabs = Tabs_state.make ~wrap () in
      tabs.selected <- 4;
      check "so do tabs" (Tabs_state.next tabs 2 = moved && tabs.selected = selected))
    [ (true, Some (Tabs_state.Select 0), 0); (false, None, 1) ]

let () =
  test_bindings ();
  test_mount ();
  test_time_and_focus ();
  test_move_by ();
  test_shorter_list ();
  test_limits ();
  test_pages ();
  test_counter ();
  test_question ();
  test_controls ();
  test_fewer_options ();
  test_form ();
  test_menu ();
  test_menu_focus ();
  test_page_over_page ();
  test_screen ();
  print_endline "qubix: all tests passed"
