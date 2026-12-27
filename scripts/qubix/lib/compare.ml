(* Runs the same events in several builds of the demo catalogue and reports frames that differ.
   It checks that the C++, Rust and OCaml templates draw exactly what the Zig one draws. *)

(* Whether `part` occurs in `text`. *)
let contains text part =
  let length = String.length part in
  let rec from at = at + length <= String.length text && (String.sub text at length = part || from (at + 1)) in
  from 0

let width = 320
let height = 170

(* The scale of a frame in RGB565, or None when its size is that of no whole picture: a frame is the display enlarged 1 to
   4 times. *)
let scale_of frame = List.find_opt (fun scale -> String.length frame = width * height * 2 * scale * scale) [ 1; 2; 3; 4 ]

(* A frame to keep. Rows from `mask` are skipped, such as the source path in a guide, whose file
   extension differs between languages. *)
type step = Send of string | Frame of { label : string; mask : (int * int) option }

let key name = [ Send ("key down " ^ name); Send ("key up " ^ name) ]

let typed text =
  List.concat_map (fun c -> key (if c = ' ' then "space" else String.make 1 c)) (List.of_seq (String.to_seq text))

let frame label = Frame { label; mask = None }

let state ~theme ~scale =
  List.map
    (fun line -> Send line)
    [ "battery 82"; "charging off"; "wifi 3"; "cap none"; "clock 14:07"; "date 2026-12-19"; "uptime 192";
      "theme " ^ theme; "scale " ^ string_of_int scale ]

(* The keys every demo gets, each followed by a frame. Esc comes last: it leaves. *)
let tried =
  [ "c"; "c"; "z"; "x"; "x"; "f"; "m"; "m"; "l"; "pgdn"; "pgup"; "enter"; "space"; "a"; "1"; "backspace"; "ctrl+c"; "ctrl+v"; "tab"; "enter" ]

(* Opens a demo by searching for its name, tries its keys, time, a held key, the guide and a
   state picked there, and the device state, and leaves. With `full` false it only opens the
   demo. *)
let walk ~name ~full =
  let opened = key "space" @ typed name @ [ frame "search" ] @ key "enter" @ [ frame "open" ] in
  if not full then opened
  else
    opened
    @ List.concat (List.mapi (fun index name -> key name @ [ frame (Printf.sprintf "key %d %s" index name) ]) tried)
    @ List.init 5 (fun _ -> Send "tick 100")
    @ [ frame "after 500 ms" ]
    @ [ Send "key down enter"; Send "tick 300"; Send "tick 300"; Send "tick 300"; frame "enter held"; Send "key up enter" ]
    @ [ frame "enter released" ]
    (* Pages stop at the last one while a key is held, and go round with a new press. *)
    @ [ Send "key down m"; Send "key repeat m"; Send "key repeat m"; Send "key repeat m"; frame "m held"; Send "key up m" ]
    @ key "m" @ [ frame "m again" ]
    @ key "help"
    @ [ Frame { label = "guide"; mask = Some (130, 152) } ]
    (* In a control demo's guide C picks the next state, which the demo then shows. *)
    @ key "c"
    @ [ Frame { label = "guide c"; mask = Some (130, 152) } ]
    @ key "esc"
    @ [ frame "guide closed"; Send "battery 15"; Send "charging on"; Send "wifi 0"; Send "cap lora"; frame "device state" ]
    (* On the charger without current, and a battery that stops answering and comes back. *)
    @ [ Send "charging off"; Send "plugged on"; Send "battery 97"; frame "plugged in"; Send "battery unknown"; frame "battery unknown" ]
    @ [ Send "plugged off"; Send "battery 50"; frame "battery back" ]
    (* Lines that are no events change nothing. *)
    @ [ Send "key sideways x"; Send "battery full"; Send "hello"; frame "after bad lines" ]
    @ List.concat (List.init 3 (fun index -> key "esc" @ [ frame (Printf.sprintf "esc %d" index) ]))

(* Every category and the first rows of its list, from the grid, then a search that finds nothing. *)
let browse =
  let category index =
    (if index = 0 then [] else key "c")
    @ key "enter"
    @ [ frame (Printf.sprintf "category %d" index) ]
    @ List.concat (List.init 7 (fun row -> key "x" @ [ frame (Printf.sprintf "category %d row %d" index (row + 1)) ]))
    @ key "esc"
  in
  List.concat (List.init 12 category)
  @ [ frame "last page" ]
  @ key "space" @ typed "qqq" @ [ frame "nothing found" ] @ key "enter" @ [ frame "enter finds nothing" ] @ key "esc"
  @ [ frame "back from search" ]

(* Random input from a seed, so that a failure can be run again. Mostly the keys the catalogue
   uses, sometimes any key with modifiers, time, device state, a theme or scale, or a line that
   is no event. Esc is rare, because Esc on the grid quits. *)
let fuzz ~seed ~events =
  let random = Random.State.make [| seed |] in
  let pick list = List.nth list (Random.State.int random (List.length list)) in
  let named =
    [ "enter"; "space"; "backspace"; "tab"; "up"; "down"; "left"; "right"; "help"; "home"; "end"; "pgup"; "pgdn";
      "delete"; "f1"; "f5" ]
  in
  let event () =
    match Random.State.int random 100 with
    | n when n < 45 -> key (pick [ "f"; "x"; "z"; "c"; "up"; "down"; "left"; "right"; "enter"; "space"; "backspace"; "help" ])
    | n when n < 60 -> key (String.make 1 (Char.chr (33 + Random.State.int random 94)))
    | n when n < 68 -> key (pick named)
    | n when n < 72 -> key (pick [ "ctrl+"; "alt+"; "ctrl+alt+" ] ^ String.make 1 (pick [ 'a'; 'c'; 'v'; 'x'; 'z' ]))
    | n when n < 76 -> [ Send ("key down " ^ pick [ "enter"; "space"; "c" ]) ] (* held, released later or never *)
    | n when n < 86 -> [ Send (Printf.sprintf "tick %d" (1 + Random.State.int random 400)) ]
    | n when n < 90 ->
        [ Send
            (pick
               [ Printf.sprintf "battery %d" (Random.State.int random 101); "battery unknown"; "charging on"; "charging off"; "plugged on"; "plugged off";
                 Printf.sprintf "wifi %d" (Random.State.int random 5); "cap lora"; "cap none";
                 Printf.sprintf "clock %02d:%02d" (Random.State.int random 24) (Random.State.int random 60) ]) ]
    | n when n < 93 -> [ Send ("theme " ^ pick [ "default"; "orange" ]) ]
    | n when n < 95 -> [ Send (Printf.sprintf "scale %d" (1 + Random.State.int random 4)) ]
    | n when n < 99 -> [ Send (pick [ "key sideways a"; "battery lots"; "wifi"; ""; "theme plaid"; "scale x" ]) ]
    | _ -> key "esc"
  in
  List.concat
    (List.init events (fun index ->
         (* A guide may be open, and its source path differs between languages. *)
         event ()
         @ if index mod 8 = 7 then [ Frame { label = Printf.sprintf "seed %d, event %d" seed (index + 1); mask = Some (132, 152) } ]
           else []))

(* The walk of the Counter starter: counting both ways, by letter and by arrow, a held key, a
   shortcut that is no step, the reset question with both answers and Esc, time, the device state
   and lines that are no events. The last Esc ends the app at its root. *)
let counter_walk =
  let tried =
    [ "c"; "c"; "z"; "left"; "right"; "ctrl+c"; "x"; "enter"; "c"; "z"; "enter"; "enter"; "c"; "enter"; "z"; "enter"; "esc" ]
  in
  [ frame "start" ]
  @ List.concat (List.mapi (fun index name -> key name @ [ frame (Printf.sprintf "key %d %s" index name) ]) tried)
  @ [ Send "key down c"; Send "key repeat c"; Send "key repeat c"; frame "c held"; Send "key up c"; frame "c released" ]
  @ List.init 5 (fun _ -> Send "tick 100")
  @ [ frame "after 500 ms"; Send "battery 15"; Send "charging on"; Send "wifi 0"; frame "device state" ]
  @ [ Send "key sideways x"; Send "battery full"; Send "hello"; frame "after bad lines" ]
  @ key "esc" @ [ frame "esc" ]

(* Random input for a starter from a seed: mostly its own keys, with repeats, held keys, time,
   device state and lines that are no events. Esc is rare, because Esc at the root ends the app. *)
let counter_fuzz ~seed ~events =
  let random = Random.State.make [| seed |] in
  let pick list = List.nth list (Random.State.int random (List.length list)) in
  let event () =
    match Random.State.int random 100 with
    | n when n < 55 -> key (pick [ "c"; "z"; "left"; "right"; "enter"; "x"; "f"; "space"; "backspace" ])
    | n when n < 65 -> [ Send ("key repeat " ^ pick [ "c"; "z"; "enter" ]) ]
    | n when n < 72 -> key (pick [ "ctrl+"; "alt+" ] ^ pick [ "c"; "z" ])
    | n when n < 77 -> [ Send ("key down " ^ pick [ "enter"; "c" ]) ] (* held, released later or never *)
    | n when n < 85 -> [ Send (Printf.sprintf "tick %d" (1 + Random.State.int random 400)) ]
    | n when n < 90 -> [ Send (pick [ "battery 15"; "charging on"; "wifi 0"; "theme orange"; "theme default" ]) ]
    | n when n < 93 -> [ Send (Printf.sprintf "scale %d" (1 + Random.State.int random 4)) ]
    | n when n < 98 -> [ Send (pick [ "key sideways a"; "battery lots"; ""; "theme plaid" ]) ]
    | _ -> key "esc"
  in
  List.concat
    (List.init events (fun index ->
         event () @ if index mod 8 = 7 then [ frame (Printf.sprintf "seed %d, event %d" seed (index + 1)) ] else []))

(* Whether there is something to read before the deadline, or the end of it all. *)
let rec readable descriptor ~deadline =
  let left = deadline -. Unix.gettimeofday () in
  left > 0.
  &&
  match Unix.select [ descriptor ] [] [] left with
  | ready, _, _ -> ready <> []
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> readable descriptor ~deadline

(* The lines of a program. [rest] is what came after the last one that was taken: a program may send several at once. *)
type lines = { descriptor : Unix.file_descr; chunk : Bytes.t; mutable rest : string }

exception Too_late

(* The next line, or None at the end. What comes after the last newline is no whole line, and doesn't count. *)
let rec next_line lines ~deadline =
  match String.index_opt lines.rest '\n' with
  | Some at ->
      let line = String.sub lines.rest 0 at in
      lines.rest <- String.sub lines.rest (at + 1) (String.length lines.rest - at - 1);
      Some line
  | None when not (readable lines.descriptor ~deadline) -> raise Too_late
  | None -> (
      match Unix.read lines.descriptor lines.chunk 0 (Bytes.length lines.chunk) with
      | 0 -> None
      | count ->
          lines.rest <- lines.rest ^ Bytes.sub_string lines.chunk 0 count;
          next_line lines ~deadline)

(* Waits until the program has ended, and takes what it still says, or it might wait for that. One that goes on past the
   deadline is ended. *)
let rec reap pid lines ~deadline =
  match Unix.waitpid [ Unix.WNOHANG ] pid with
  | 0, _ when Unix.gettimeofday () >= deadline ->
      (try Unix.kill pid Sys.sigkill with Unix.Unix_error _ -> ());
      ignore (Unix.waitpid [] pid);
      None
  | 0, _ ->
      let soon = Float.min deadline (Unix.gettimeofday () +. 0.02) in
      (* At the end of its output there is nothing to wait for but the program. *)
      if readable lines.descriptor ~deadline:soon && Unix.read lines.descriptor lines.chunk 0 (Bytes.length lines.chunk) = 0 then Unix.sleepf 0.002;
      reap pid lines ~deadline
  | _, status -> Some status
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> reap pid lines ~deadline

(* What the program has drawn. It answers after it has drawn, so a frame that isn't there or is no whole one is a mistake of the
   program. [asked] is the scale that it was told last. *)
let read_frame ~program ~framebuffer ~asked =
  let wrong what = failwith (Printf.sprintf "%s answered, but %s." program what) in
  match Files.read framebuffer with
  | exception Sys_error _ -> wrong "it drew no picture"
  | frame -> (
      match (scale_of frame, asked) with
      | None, _ -> wrong (Printf.sprintf "its frame has %d bytes, which is no whole picture of %d x %d" (String.length frame) width height)
      | Some scale, Some asked when scale <> asked -> wrong (Printf.sprintf "it drew at scale %d after \"scale %d\"" scale asked)
      | Some _, _ -> frame)

(* The scale that a line asks for, if it does. *)
let scale_in line =
  match String.split_on_char ' ' line with
  | [ "scale"; scale ] -> Option.bind (int_of_string_opt scale) (fun scale -> if scale >= 1 && scale <= 4 then Some scale else None)
  | _ -> None

(* What came back for each frame: the tick interval the app asked for ("none" or milliseconds)
   and its bytes, or None when the app had quit. Then how the app ended: None when it quit
   cleanly, or what went wrong. The app has [patience] seconds for each answer, and for ending. [framebuffer] isn't there yet:
   what another run drew would pass for the picture of this one. *)
let run_program ?(patience = 10.) ~program ~framebuffer ~log steps =
  let environment = Array.append (Unix.environment ()) [| "QUBIX_FRAMEBUFFER=" ^ framebuffer; "QUBIX_CLOCK=manual" |] in
  (* The walk sends lines that are no events on purpose; their warnings go to a log. *)
  let errors = Unix.openfile log [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_APPEND; Unix.O_CLOEXEC ] 0o600 in
  let into_read, into_write = Unix.pipe ~cloexec:true () in
  let from_read, from_write = Unix.pipe ~cloexec:true () in
  let pid =
    Fun.protect
      ~finally:(fun () -> List.iter Unix.close [ into_read; from_write; errors ])
      (fun () ->
        try Unix.create_process_env program [| program |] environment into_read from_write errors
        with failure ->
          List.iter Unix.close [ into_write; from_read ];
          raise failure)
  in
  let into = Unix.out_channel_of_descr into_write in
  let lines = { descriptor = from_read; chunk = Bytes.create 4096; rest = "" } in
  let quit = ref false and is_reaped = ref false and asked = ref None in
  let send line = if not !quit then try output_string into (line ^ "\n") with Sys_error _ -> quit := true in
  (* The answer is "sync" and the tick interval. Other lines, such as an app's own output, are
     skipped, and give no more time. *)
  let rec answered ~deadline =
    match next_line lines ~deadline with
    | exception Too_late -> failwith (Printf.sprintf "%s didn't answer within %g seconds." program patience)
    | None -> None
    | Some line -> (
        match String.split_on_char ' ' line with
        | [ "sync"; interval ] -> Some interval
        | [ "sync" ] -> Some "?"
        | _ -> answered ~deadline)
  in
  let exchange () =
    let frames =
      List.filter_map
        (function
          | Send line ->
              send line;
              if scale_in line <> None then asked := scale_in line;
              None
          | Frame { label; mask } ->
              let deadline = Unix.gettimeofday () +. patience in
              send "sync";
              (try flush into with Sys_error _ -> quit := true);
              let interval = if !quit then None else answered ~deadline in
              if interval = None then quit := true;
              Some (label, mask, Option.map (fun interval -> (interval, read_frame ~program ~framebuffer ~asked:!asked)) interval))
        steps
    in
    (try close_out into with Sys_error _ -> ());
    let status = reap pid lines ~deadline:(Unix.gettimeofday () +. patience) in
    is_reaped := true;
    let ended =
      match status with
      | Some (Unix.WEXITED 0) -> None
      | Some (Unix.WEXITED code) -> Some (Printf.sprintf "exited with %d" code)
      | Some (Unix.WSIGNALED signal | Unix.WSTOPPED signal) -> Some (Printf.sprintf "was ended by signal %d" signal)
      | None -> Some (Printf.sprintf "didn't end within %g seconds" patience)
    in
    (frames, ended)
  in
  Fun.protect exchange ~finally:(fun () ->
      if not !is_reaped then ignore (reap pid lines ~deadline:0.);
      close_out_noerr into;
      Unix.close from_read)

(* Pixels that differ, outside the masked rows. *)
let differences ~mask a b =
  match scale_of a with
  | None -> max_int
  | Some _ when String.length a <> String.length b -> max_int
  | Some scale ->
      let row_bytes = width * scale * 2 in
      let skipped row = match mask with Some (top, bottom) -> row >= top * scale && row < bottom * scale | None -> false in
      let count = ref 0 in
      for at = 0 to (String.length a / 2) - 1 do
        if (not (skipped (at * 2 / row_bytes))) && (a.[at * 2] <> b.[at * 2] || a.[(at * 2) + 1] <> b.[(at * 2) + 1]) then
          incr count
      done;
      !count

let save path frame =
  Option.iter (fun scale -> Files.write path (Png.of_rgb565 ~width:(width * scale) ~height:(height * scale) frame)) (scale_of frame)

let slug text =
  String.map (function ('a' .. 'z' | '0' .. '9') as c -> c | 'A' .. 'Z' as c -> Char.lowercase_ascii c | _ -> '-') text

(* Where the description of a demo starts in each language. A file may name other things before it or after it, such as
   the screens of Key Hints. *)
let descriptions = [ (".zig", ".info = .{"); (".cpp", ".info = {"); (".rs", ": Info = Info {"); (".ml", "let demo =") ]

(* The name in a line such as `.name = "Slider",`, `name: "Slider",` or `name = "Slider";`. *)
let name_in line =
  match String.split_on_char '"' (String.trim line) with
  | key :: name :: _ when List.mem key [ ".name = "; "name: "; "name = " ] -> Some name
  | _ -> None

(* The demo names of a catalogue in any of the languages, from the sources of its demos. *)
let demo_names folder =
  let demos = Filename.concat folder "src/demos" in
  let rec first_name = function
    | [] -> None
    | line :: rest -> ( match name_in line with Some name -> Some name | None -> first_name rest)
  in
  let rec from start = function [] -> [] | line :: rest -> if contains line start then rest else from start rest in
  Sys.readdir demos |> Array.to_list |> List.sort compare
  |> List.filter_map (fun file ->
         Option.bind (List.assoc_opt (Filename.extension file) descriptions) (fun start ->
             first_name (from start (String.split_on_char '\n' (Files.read (Filename.concat demos file))))))

(* One run: what it is, its theme and scale for the report, and the steps it sends. *)
type run = { name : string; theme : string; scale : int; steps : step list }

(* Every demo in each theme at 1x and each opened at 4x, then browsing every category; with
   `fuzz_runs`, that many random walks instead. *)
let catalogue_runs ?(fuzz_runs = 0) names =
  if fuzz_runs > 0 then
    List.init fuzz_runs (fun seed ->
        { name = "Random input"; theme = string_of_int (seed + 1); scale = 0;
          steps = state ~theme:"default" ~scale:1 @ [ frame "start" ] @ fuzz ~seed:(seed + 1) ~events:240 })
  else
    List.concat_map
      (fun name ->
        List.concat_map
          (fun scale ->
            List.map
              (fun theme -> { name; theme; scale; steps = state ~theme ~scale @ walk ~name ~full:(scale = 1) })
              [ "default"; "orange" ])
          [ 1; 4 ])
      names
    @ List.map (fun theme -> { name = "Browsing"; theme; scale = 1; steps = state ~theme ~scale:1 @ browse }) [ "default"; "orange" ]

(* The starter's walk in each theme at 1x and 4x; with `fuzz_runs`, that many random walks. *)
let counter_runs ?(fuzz_runs = 0) () =
  if fuzz_runs > 0 then
    List.init fuzz_runs (fun seed ->
        { name = "Random input"; theme = string_of_int (seed + 1); scale = 0;
          steps = state ~theme:"default" ~scale:1 @ [ frame "start" ] @ counter_fuzz ~seed:(seed + 1) ~events:120 })
  else
    List.concat_map
      (fun scale -> List.map (fun theme -> { name = "Counter"; theme; scale; steps = state ~theme ~scale @ counter_walk }) [ "default"; "orange" ])
      [ 1; 4 ]

(* differing: the first frame that differs, for each run and app. *)
type report = { frames : int; differing : string list }

(* Sends each run to the reference and to the others, and compares what they drew. *)
let programs ~runs ~reference ~others ~output () =
  Files.make_folder output;
  let log = Filename.concat output "apps.log" in
  let frames = ref 0 and differing = ref [] and started = ref 0 in
  let run program steps =
    incr started;
    let framebuffer = Filename.concat output (Printf.sprintf "framebuffer-%d" !started) in
    Fun.protect
      ~finally:(fun () -> Files.remove framebuffer)
      (fun () ->
        match run_program ~program ~framebuffer ~log steps with
        (* The first frame comes before any key that may end the app. Later on, all of them may end at the same key. *)
        | (_, _, None) :: _, None -> failwith (program ^ " ended before it drew its first picture.")
        | result -> result)
  in
  List.iter
    (fun { name; theme; scale; steps } ->
      let crashed program = function
        | Some how -> differing := Printf.sprintf "%s, %s, %dx: %s %s. The log is %s." name theme scale program how log :: !differing
        | None -> ()
      in
      let expected, ended = run reference steps in
      crashed reference ended;
      List.iter
        (fun other ->
          let actual, ended = run other steps in
          crashed other ended;
          (* The first frame that differs tells most; the count says how far it goes. *)
          let first = ref None and count = ref 0 in
          List.iter2
            (fun (label, mask, want) (_, _, got) ->
              incr frames;
              let where = Printf.sprintf "%s, %s, %dx, frame \"%s\"" name theme scale label in
              (* Nothing is open, or only a guide: the catalogue must not ask for time. *)
              let idle = List.mem label [ "search"; "guide"; "nothing found" ] || String.starts_with ~prefix:"category" label in
              let resting = function Some (interval, _) -> (not idle) || interval = "none" | None -> true in
              match (want, got) with
              | None, None -> ()
              | Some (wanted, want), Some (asked, got)
                when differences ~mask want got = 0 && wanted = asked && resting (Some (asked, got)) -> ()
              | _ when !first <> None -> incr count
              | _ ->
                  incr count;
                  let base = Filename.concat output (slug (Printf.sprintf "%s-%s-%d-%s" name theme scale label)) in
                  Option.iter (fun (_, frame) -> save (base ^ "-expected.png") frame) want;
                  Option.iter (fun (_, frame) -> save (base ^ "-actual.png") frame) got;
                  let detail =
                    match (want, got) with
                    | Some (wanted, want), Some (asked, got) ->
                        let count = differences ~mask want got in
                        if count = max_int then "Its frame has another size."
                        else if count > 0 then Printf.sprintf "%d pixels differ." count
                        else if wanted <> asked then Printf.sprintf "It asks for ticks: %s. The reference asks for: %s." asked wanted
                        else Printf.sprintf "It asks for ticks every %s ms with nothing open." asked
                    | None, _ -> "Only the reference had quit."
                    | _, None -> "The app had quit."
                  in
                  first := Some (Printf.sprintf "%s: %s The app is %s, and the names of the pictures start with %s." where detail other base))
            expected actual;
          Option.iter
            (fun line ->
              differing := (if !count > 1 then Printf.sprintf "%s After it, %d more differ." line (!count - 1) else line) :: !differing)
            !first)
        others)
    runs;
  { frames = !frames; differing = List.rev !differing }
