(* The device commands: push a build to the CardputerZero over ADB, stop it, read its log, take a screenshot. *)

(* Runs on the device: as root over ADB, or as the user over SSH. It finds the user by the
   process that draws on the display, so no name is written here. The stock launcher is the
   user service of that process; start saves its name, stops it, and starts it again when
   Qubix ends, even after a crash. QUBIX_HOME keeps every file Qubix writes in ~/qubix-dev/home,
   so one folder holds all that a test leaves on the device. *)
let script =
  {|# Qubix on the device. Usage: sh device.sh where | start [app] | run [app] | stop
set -u
display_owner() {
  for p in /proc/[0-9]*; do
    if ls -l "$p/fd" 2>/dev/null | grep -q -E '/dev/fb(0|_lcd)$'; then echo "${p#/proc/}"; return 0; fi
  done
  return 1
}
pid=$(display_owner) || pid=""
if [ -n "$pid" ]; then uid=$(stat -c %u "/proc/$pid"); else uid=${QUBIX_DEVICE_UID:-1000}; fi
user=$(id -nu "$uid") || { echo "no user with ID $uid" >&2; exit 1; }
home=$(getent passwd "$user" | cut -d: -f6)
dir="$home/qubix-dev"
as_user() {
  if [ "$(id -u)" = 0 ]; then runuser -u "$user" -- env XDG_RUNTIME_DIR="/run/user/$uid" "$@"; else "$@"; fi
}
qubix_running() { pgrep -x qubix-system >/dev/null; }
case "${1:-}" in
where) echo "$user $home" ;;
start)
  if qubix_running; then
    pkill -x qubix-system
    for _ in 1 2 3 4 5 6 7 8 9 10; do qubix_running || break; sleep 0.5; done
  elif [ -n "$pid" ]; then
    unit=$(sed -n 's|.*/\([^/]*\.service\)$|\1|p' "/proc/$pid/cgroup")
    if [ -n "$unit" ]; then echo "$unit" > "$dir/stock-unit"; fi
  fi
  setsid nohup sh "$dir/device.sh" run "${2:-}" >/dev/null 2>&1 </dev/null &
  ;;
run)
  app=${2:-}
  unit=$(cat "$dir/stock-unit" 2>/dev/null || true)
  restore() { if [ -n "$unit" ]; then as_user systemctl --user start "$unit"; fi; }
  trap restore EXIT
  trap 'exit 1' INT TERM HUP
  if [ -n "$unit" ]; then as_user systemctl --user stop "$unit"; fi
  cd "$home"
  status=0
  mkdir -p "$dir/home"
  # With an app to open, the greeting and the tour's offer would come first: skip them.
  setup="$dir/home/.config/qubix/setup.conf"
  if [ -n "$app" ]; then setup="$dir/setup-done.conf"; printf 'greeted yes\ntour-offered yes\n' >"$setup"; fi
  as_user env HOME="$home" QUBIX_HOME="$dir/home" QUBIX_APPS="$dir/home/.local/share/qubix/apps" QUBIX_SETUP="$setup" ${app:+QUBIX_OPEN=$app} "$dir/bin/qubix-system" </dev/null >"$dir/qubix.log" 2>&1 || status=$?
  echo "qubix-system ended with status $status" >>"$dir/qubix.log"
  ;;
stop)
  if qubix_running; then pkill -x qubix-system; echo "Stopped Qubix. The stock launcher comes back."; else echo "Qubix isn't running."; fi
  ;;
*) echo "usage: sh device.sh where | start [app] | run [app] | stop" >&2; exit 2 ;;
esac
|}

let width = 320
let height = 170

(* The display is RGB565, 640 bytes per row, without padding. Its device file is longer, rounded
   up to whole 4 KB pages, so a screenshot reads only the frame. *)
let frame_size = width * height * 2

let ( let* ) = Result.bind

(* The answer of where: the user's name and home folder. *)
let parse_where text =
  match String.split_on_char ' ' (String.trim text) with
  | [ user; home ] when user <> "" && String.length home > 1 && home.[0] = '/' -> Ok (user, home)
  | _ -> Error ("unexpected answer from the device: " ^ String.trim text)

(* A screenshot as a PNG, or why the frame can't be one. *)
let screenshot_png frame =
  if String.length frame = frame_size then Ok (Png.of_rgb565 ~width ~height frame)
  else Error (Printf.sprintf "the display gave %d bytes, not the %d of a %d x %d frame" (String.length frame) frame_size width height)

(* Runs adb and returns its standard output; stdin, when given, goes to the command. *)
let adb ?input arguments =
  let output, into = Unix.open_process_args "adb" (Array.of_list ("adb" :: arguments)) in
  set_binary_mode_in output true;
  Option.iter (Out_channel.output_string into) input;
  close_out into;
  let text = In_channel.input_all output in
  match Unix.close_process (output, into) with
  | Unix.WEXITED 0 -> Ok text
  | _ -> Error ("adb " ^ String.concat " " arguments ^ " failed" ^ if text = "" then "" else ":\n" ^ String.trim text)

let connected () =
  match adb [ "get-state" ] with
  | Ok state when String.trim state = "device" -> Ok ()
  | _ -> Error "No device on ADB. Connect it with USB-C, switch ADB on in the stock Settings, and check adb devices."

let where () =
  let* () = connected () in
  let* answer = adb ~input:script [ "shell"; "sh"; "-s"; "--"; "where" ] in
  parse_where answer

let folder home = home ^ "/qubix-dev"

(* Builds Qubix for the device into zig-out/device: arm64 Linux, scale 1 only. *)
let build ~root =
  let prefix = List.fold_left Filename.concat root [ "zig-out"; "device" ] in
  let command = [ "zig"; "build"; "-Dtarget=aarch64-linux"; "-Dmax-scale=1"; "--prefix"; prefix ] in
  let here = Sys.getcwd () in
  Sys.chdir root;
  let status = Sys.command (Filename.quote_command (List.hd command) (List.tl command)) in
  Sys.chdir here;
  if status = 0 then Ok prefix else Error (String.concat " " command ^ " failed")

(* Builds an app of one's own for the device and puts it in the apps folder of ~/qubix-dev/home,
   where Qubix finds it. Returns the name Home knows it by. *)
let install_app ~root ~cwd ~dir argument =
  let* folder, conf, language = Commands.open_app ~root ~cwd argument in
  let* () = if conf.language = "ocaml" then Error "OCaml apps have no build for the device yet." else Ok () in
  (* Each template's build has a device step, which writes the program to zig-out/device. *)
  let* () = Commands.run_in folder [ "zig"; "build"; "device" ] in
  let program = Filename.concat (Filename.concat folder "zig-out/device") (Filename.basename (language.program (Unix.realpath folder))) in
  let into = dir ^ "/home/.local/share/qubix/apps/" ^ conf.name in
  let* _ = adb [ "shell"; "rm"; "-rf"; into; "&&"; "mkdir"; "-p"; into ] in
  let* _ = adb [ "push"; program; into ^ "/app" ] in
  let* _ = adb [ "push"; Filename.concat folder "app.conf"; into ^ "/app.conf" ] in
  let icon = Filename.concat folder conf.icon in
  let* _ = if Sys.file_exists icon then adb [ "push"; icon; into ^ "/icon.txt" ] else Ok "" in
  let* _ = adb [ "shell"; "chmod"; "755"; into ^ "/app" ] in
  Ok conf.name

(* Builds, sends and opens Qubix. [app] is opened at start when given: a built-in app by its
   name, or an app of one's own, as for ./qubix run. *)
let push ~root ~cwd app =
  let* user, home = where () in
  let* prefix = build ~root in
  let dir = folder home in
  let* _ = adb [ "shell"; "mkdir"; "-p"; dir ] in
  let* app =
    match app with
    | Some name when Sys.file_exists (List.fold_left Filename.concat prefix [ "bin"; "qubix-" ^ name ]) -> Ok (Some name)
    | Some argument -> install_app ~root ~cwd ~dir argument |> Result.map Option.some
    | None -> Ok None
  in
  let local = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-device-%d.sh" (Unix.getpid ())) in
  Files.write local script;
  let sent = adb [ "push"; local; dir ^ "/device.sh" ] in
  Sys.remove local;
  let* _ = sent in
  let* _ = adb [ "push"; "--sync"; Filename.concat prefix "bin"; dir ] in
  let* _ = adb [ "shell"; "chown"; "-R"; user ^ ":"; dir ] in
  let* _ = adb [ "shell"; "sh"; dir ^ "/device.sh"; "start"; Option.value app ~default:"" ] in
  Ok "Qubix runs on the device from ~/qubix-dev. ./qubix log shows its log, ./qubix screenshot takes a picture, ./qubix stop brings the stock launcher back."

(* The keyboard's event file. Writing input events into it, as root, reaches every program that
   reads the keyboard, as if the keys were pressed. *)
let keyboard = "/dev/input/by-path/platform-3f804000.i2c-event"

(* Linux's key codes for the names the kit uses. Fn and Sym are the keyboard's own, and so are the
   symbols: the device sends each character of its Sym layer with a code of its own, the table
   in kit/keyboard.zig, not the code of a PC keyboard. *)
let codes =
  let row first keys = List.mapi (fun i key -> (String.make 1 key, first + i)) (List.of_seq (String.to_seq keys)) in
  row 16 "qwertyuiop" @ row 30 "asdfghjkl" @ row 44 "zxcvbnm" @ row 2 "1234567890"
  @ [ ("!", 26); ("@", 27); ("#", 39); ("$", 40); ("%", 41); ("^", 43); ("&", 51); ("*", 52); ("(", 53); (")", 94) ]
  @ [ ("~", 55); ("`", 69); ("_", 70); ("-", 71); ("+", 72); ("=", 73); ("[", 74); ("]", 75); ("{", 76); ("}", 77); (";", 79) ]
  @ [ (":", 80); ("'", 81); ("\"", 82); ("<", 83); (">", 85); ("\\", 86); ("|", 89); (",", 90); (".", 91); ("/", 92); ("?", 93) ]
  @ [ ("esc", 1); ("backspace", 14); ("tab", 15); ("enter", 28); ("space", 57); ("ctrl", 29); ("shift", 42); ("alt", 56) ]
  @ [ ("home", 102); ("up", 103); ("pgup", 104); ("left", 105); ("right", 106); ("end", 107); ("down", 108); ("pgdn", 109) ]
  @ [ ("delete", 111); ("help", 138); ("sym", 383); ("fn", 389) ]
  @ List.init 10 (fun i -> (Printf.sprintf "f%d" (i + 1), 59 + i))

(* What the keyboard's driver sends in place of a key while Fn is down, as in kit/keyboard.zig:
   Fn+F is Up. The other keys, such as Tab, keep their own code. *)
let fn_codes =
  [ ("q", 164); ("w", 165); ("e", 163); ("u", 224); ("i", 225); ("o", 87); ("p", 88); ("a", 113); ("s", 114); ("d", 115); ("f", 103) ]
  @ [ ("h", 138); ("j", 99); ("k", 102); ("l", 104); ("z", 105); ("x", 108); ("c", 106); ("b", 110); ("n", 107); ("m", 109); ("backspace", 111) ]
  @ List.init 10 (fun i -> (string_of_int ((i + 1) mod 10), 59 + i))

(* A key as the user writes it: modifiers joined with +, and :ms to hold it, as ctrl+c or esc:3200. *)
type press = { keys : int list; hold_ms : int }

let parse_press text =
  let name, hold_ms =
    (* The last colon starts the hold time; one at the front is the colon key. *)
    match String.rindex_opt text ':' with
    | Some i when i > 0 -> (String.sub text 0 i, Option.value (int_of_string_opt (String.sub text (i + 1) (String.length text - i - 1))) ~default:(-1))
    | _ -> (text, 30)
  in
  let names = if name = "+" then [ "+" ] else String.split_on_char '+' name in
  (* A capital letter is its key with Shift, as the device sends it. *)
  let names =
    List.concat_map
      (fun key -> if String.length key = 1 && key.[0] >= 'A' && key.[0] <= 'Z' then [ "shift"; key ] else [ key ])
      names
  in
  let table = if List.mem "fn" names then fn_codes @ codes else codes in
  let keys = List.map (fun key -> List.assoc_opt (String.lowercase_ascii key) table) names in
  if hold_ms < 0 then Error ("bad hold time in " ^ text)
  else if List.mem None keys || names = [] then Error ("unknown key in " ^ text ^ ". Keys are letters, digits, esc, tab, enter, space, backspace, up, down, left, right, f1 to f10, ctrl, shift, alt, sym and fn.")
  else Ok { keys = List.filter_map Fun.id keys; hold_ms }

(* One input event as Linux reads it on a 64-bit system: a zero time, the type, the code, the value. *)
let event kind code value =
  let bytes = Bytes.make 24 '\000' in
  Bytes.set_uint16_le bytes 16 kind;
  Bytes.set_uint16_le bytes 18 code;
  Bytes.set_int32_le bytes 20 (Int32.of_int value);
  Bytes.to_string bytes

let key_event code value = event 1 code value ^ event 0 0 0

(* A shell script that writes the presses one after another, with a pause after each. *)
let key_script presses =
  let write data = "printf '" ^ String.concat "" (List.map (fun c -> Printf.sprintf "\\%03o" (Char.code c)) (List.of_seq (String.to_seq data))) ^ "' >&3\n" in
  let sleep ms = Printf.sprintf "sleep %d.%03d\n" (ms / 1000) (ms mod 1000) in
  "exec 3>" ^ keyboard ^ "\n"
  ^ String.concat ""
      (List.map
         (fun { keys; hold_ms } ->
           String.concat "" (List.map (fun code -> write (key_event code 1)) keys)
           ^ sleep hold_ms
           ^ String.concat "" (List.map (fun code -> write (key_event code 0)) (List.rev keys))
           ^ sleep 150)
         presses)

let key ?(any = false) arguments =
  let* presses =
    List.fold_left
      (fun result text ->
        let* presses = result in
        let* press = parse_press text in
        Ok (presses @ [ press ]))
      (Ok []) arguments
  in
  if presses = [] then Error "key needs keys, such as ./qubix key h i enter"
  else
    let* () = connected () in
    (* Keys reach whatever reads the keyboard. Without Qubix in front they would drive the stock
       launcher, so they go only to Qubix unless --any says otherwise. *)
    let* running = adb [ "shell"; "pgrep -x qubix-system >/dev/null && echo yes || echo no" ] in
    if String.trim running <> "yes" && not any then Error "Qubix isn't running on the device, so the keys would go to the stock launcher. Run ./qubix push first, or add --any."
    else adb ~input:(key_script presses) [ "shell"; "sh"; "-s" ] |> Result.map ignore

let stop () =
  let* _, home = where () in
  adb [ "shell"; "sh"; folder home ^ "/device.sh"; "stop" ] |> Result.map String.trim

let log () =
  let* _, home = where () in
  adb [ "shell"; "cat"; folder home ^ "/qubix.log" ]

(* Saves what the display shows. Without a path it goes into the temporary folder, so a picture
   that may show private details never lands in the repository by accident. *)
let screenshot path =
  let* () = connected () in
  let* frame = adb [ "exec-out"; "head"; "-c"; string_of_int frame_size; "/dev/fb_lcd" ] in
  let* png = screenshot_png frame in
  let path =
    match path with
    | Some path -> path
    | None -> Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-screenshot-%d.png" (int_of_float (Unix.time ())))
  in
  Files.write path png;
  Ok path
