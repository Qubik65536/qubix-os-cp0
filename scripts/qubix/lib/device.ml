(* The device commands: push a build to the CardputerZero over ADB, install and remove apps there, stop it, read its log, take a screenshot. *)

(* Runs on the device: as root over ADB, or as the user over SSH. It finds the user by the
   process that draws on the display, so no name is written here. The launcher is the
   user service of that process, the stock one or an installed Qubix OS; start saves its name, stops it, and starts it again when
   Qubix ends, even after a crash. QUBIX_HOME keeps every file Qubix writes in ~/qubix-dev/home,
   so one folder holds all that a test leaves on the device. What push sends is called the test
   copy. An app goes to it while it runs, or else to the installed Qubix OS if there is one. state, add, remove and apps answer
   with a word or with names, which the commands below read. *)
let script =
  {|# Qubix on the device. Usage: sh device.sh where | start [app] | run [app] | stop | state [app] | add <app> [test-copy] | remove <app> | apps | log
set -u
# ADB's shell lets everyone write to what it makes, and these files are programs.
umask 022
display_owner() {
  for p in /proc/[0-9]*; do
    if ls -l "$p/fd" 2>/dev/null | grep -q -E '/dev/fb(0|_lcd)$'; then echo "${p#/proc/}"; return 0; fi
  done
  return 1
}
pid=$(display_owner) || pid=""
if [ -n "$pid" ]; then uid=$(stat -c %u "/proc/$pid"); else uid=${QUBIX_DEVICE_UID:-1000}; fi
user=$(id -nu "$uid") || { echo "There is no user with ID $uid." >&2; exit 1; }
home=$(getent passwd "$user" | cut -d: -f6)
shell=$(getent passwd "$user" | cut -d: -f7)
dir="$home/qubix-dev"
test_apps="$dir/home/.local/share/qubix/apps"
package=${QUBIX_DEVICE_PACKAGE:-/usr/lib/qubix}
as_user() {
  if [ "$(id -u)" = 0 ]; then runuser -u "$user" -- env XDG_RUNTIME_DIR="/run/user/$uid" "$@"; else "$@"; fi
}
# By its path: an installed Qubix OS has a program of the same name, and is a launcher like the stock one.
program="^$dir/bin/qubix-system"
qubix_running() { pgrep -f "$program" >/dev/null; }
installed_running() { pgrep -f "^$package/qubix-system" >/dev/null; }
if [ "${1:-} ${3:-}" != "add test-copy" ] && [ -x "$package/qubix-system" ] && ! qubix_running; then
  target=installed programs=$package apps="$home/.local/share/qubix/apps"
else
  target=test-copy programs="$dir/bin" apps=$test_apps
fi
case "${1:-}" in
where) echo "$user $home" ;;
start)
  if qubix_running; then
    pkill -f "$program"
    for _ in 1 2 3 4 5 6 7 8 9 10; do qubix_running || break; sleep 0.5; done
  elif [ -n "$pid" ]; then
    unit=$(sed -n 's|.*/\([^/]*\.service\)$|\1|p' "/proc/$pid/cgroup")
    if [ -n "$unit" ]; then echo "$unit" > "$dir/stock-unit"; fi
  fi
  # In a unit of its own: the device restarts its ADB service when the cable is plugged in again,
  # and that ends everything that was started over ADB.
  if [ "$(id -u)" = 0 ]; then manager=--system; else manager=--user; fi
  systemd-run "$manager" --quiet --collect --setenv=QUBIX_DEVICE_UID="$uid" sh "$dir/device.sh" run "${2:-}" 2>/dev/null ||
    setsid nohup sh "$dir/device.sh" run "${2:-}" >/dev/null 2>&1 </dev/null &
  ;;
run)
  app=${2:-}
  unit=$(cat "$dir/stock-unit" 2>/dev/null || true)
  # Stopped after the screen timeout, Qubix leaves the backlight off, and so might the launcher.
  light_up() {
    for light in /sys/class/backlight/*; do
      if [ "$(cat "$light/brightness" 2>/dev/null)" = 0 ]; then echo $(($(cat "$light/max_brightness") / 2)) >"$light/brightness" || true; fi
    done
  }
  restore() { light_up; if [ -n "$unit" ]; then as_user systemctl --user start "$unit"; fi; }
  trap restore EXIT
  trap 'exit 1' INT TERM HUP
  if [ -n "$unit" ]; then as_user systemctl --user stop "$unit"; fi
  cd "$home"
  status=0
  # Root makes it over ADB, and Qubix has to write there as the user.
  mkdir -p "$dir/home" && chown "$user:" "$dir/home"
  # With an app to open, the greeting and the tour's offer would come first: skip them.
  setup="$dir/home/.config/qubix/setup.conf"
  if [ -n "$app" ]; then setup="$dir/setup-done.conf"; printf 'greeted yes\ntour-offered yes\n' >"$setup"; fi
  # ADB's shell has a temporary folder that isn't there on this device, and rustc would use it.
  as_user env -u TMPDIR HOME="$home" SHELL="$shell" USER="$user" LOGNAME="$user" QUBIX_HOME="$dir/home" QUBIX_APPS="$test_apps" QUBIX_SETUP="$setup" ${app:+QUBIX_OPEN=$app} "$dir/bin/qubix-system" </dev/null >"$dir/qubix.log" 2>&1 || status=$?
  echo "qubix-system ended with status $status" >>"$dir/qubix.log"
  ;;
stop)
  if qubix_running; then pkill -f "$program"; echo "Stopped Qubix. The launcher from before comes back."; else echo "Qubix isn't running."; fi
  ;;
state)
  if [ ! -x "$programs/qubix-system" ]; then echo missing
  elif [ -n "${2:-}" ] && [ -e "$programs/qubix-$2" ]; then echo built-in
  else echo ready; fi
  ;;
add)
  # The app is whole in incoming before it moves, so Home never finds half of one.
  if [ $target = test-copy ]; then mkdir -p "$dir/home" && chown "$user:" "$dir/home" || exit 1; fi
  as_user mkdir -p "$apps" || exit 1
  chown -R "$user:" "$dir/incoming" && chmod -R go-w "$dir/incoming" && chmod 755 "$dir/incoming/app" || exit 1
  rm -rf "${apps:?}/$2" && mv "$dir/incoming" "$apps/$2" || exit 1
  # Without a push the folder was only there for the way.
  rmdir "$dir" 2>/dev/null
  if qubix_running || { [ $target = installed ] && installed_running; }; then echo running; else echo "$target"; fi
  ;;
remove)
  if [ -d "$apps/$2" ]; then rm -rf "${apps:?}/$2" && echo removed; else echo missing; fi
  ;;
apps)
  echo "$apps"
  for app in "$apps"/*/; do
    if [ -f "$app/app.conf" ] && [ -f "$app/app" ]; then basename "$app"; fi
  done
  ;;
log)
  if installed_running; then as_user journalctl --user -u qubix.service -n 200 --no-pager -o cat
  elif [ -e "$dir/qubix.log" ]; then cat "$dir/qubix.log"
  else echo missing; fi
  ;;
*) echo "Usage: sh device.sh where | start [app] | run [app] | stop | state [app] | add <app> [test-copy] | remove <app> | apps | log" >&2; exit 2 ;;
esac
|}

let width = 320
let height = 170

(* The display is RGB565, 640 bytes per row, without padding. Its device file is longer, rounded
   up to whole 4 KB pages, so a screenshot reads only the frame. *)
let frame_size = width * height * 2

let ( let* ) = Result.bind

let unexpected answer = Error (Printf.sprintf "The device gave an unexpected answer: \"%s\"." answer)

(* The answer of where: the user's name and home folder. *)
let parse_where text =
  match String.split_on_char ' ' (String.trim text) with
  | [ user; home ] when user <> "" && String.length home > 1 && home.[0] = '/' -> Ok (user, home)
  | _ -> unexpected (String.trim text)

(* A screenshot as a PNG, or why the frame can't be one. *)
let screenshot_png frame =
  if String.length frame = frame_size then Ok (Png.of_rgb565 ~width ~height frame)
  else Error (Printf.sprintf "The display gave %d bytes, not the %d of a %d x %d frame." (String.length frame) frame_size width height)

let no_adb = "adb isn't on this computer's PATH. It is part of Android's SDK Platform-Tools; on macOS, brew install --cask android-platform-tools installs it."

(* Runs adb and returns its standard output; stdin, when given, goes to the command. *)
let adb ?input arguments =
  match Unix.open_process_args "adb" (Array.of_list ("adb" :: arguments)) with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Error no_adb
  | output, into -> (
      set_binary_mode_in output true;
      Option.iter (Out_channel.output_string into) input;
      close_out into;
      let text = In_channel.input_all output in
      match Unix.close_process (output, into) with
      | Unix.WEXITED 0 -> Ok text
      | Unix.WEXITED 127 when text = "" -> Error no_adb
      | _ -> Error ("adb " ^ String.concat " " arguments ^ " failed" ^ if text = "" then "." else ":\n" ^ String.trim text))

(* Whether adb devices lists one device to use, or what to do about it. adb itself uses the one
   that ANDROID_SERIAL names. *)
let parse_devices ~serial text =
  let listed =
    List.filter_map
      (fun line -> match String.split_on_char '\t' (String.trim line) with [ serial; state ] -> Some (serial, state) | _ -> None)
      (String.split_on_char '\n' text)
  in
  let listed = match serial with Some serial -> List.filter (fun (name, _) -> name = serial) listed | None -> listed in
  match (listed, serial) with
  | [ (_, "device") ], _ -> Ok ()
  | [ (_, state) ], _ -> Error (Printf.sprintf "The device is on ADB, but adb calls it %s. Unplug it, plug it in again and check adb devices." state)
  | [], Some serial -> Error (Printf.sprintf "ANDROID_SERIAL names %s, which isn't on ADB. Check adb devices." serial)
  | [], None -> Error "There is no device on ADB. Set the side switch to Slave, connect the right USB-C port, switch ADB on in the Settings of the device, and check adb devices."
  | _ ->
      Error
        (Printf.sprintf "More than one device is on ADB: %s. Name the CardputerZero, such as ANDROID_SERIAL=%s ./qubix push."
           (String.concat ", " (List.map fst listed))
           (fst (List.hd listed)))

let connected () =
  let* listed = adb [ "devices" ] in
  let serial = match Sys.getenv_opt "ANDROID_SERIAL" with Some "" -> None | serial -> serial in
  parse_devices ~serial listed

(* Runs a command of the script on the device, also when the script there is of an older push. *)
let on_device arguments = adb ~input:script ([ "shell"; "sh"; "-s"; "--" ] @ arguments) |> Result.map String.trim

let where () =
  let* () = connected () in
  let* answer = on_device [ "where" ] in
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
  if status = 0 then Ok prefix else Error (String.concat " " command ^ " failed.")

let for_the_device ((_, conf, _) as app) =
  if conf.App.language = "ocaml" then Error "OCaml apps have no build for the device yet." else Ok app

(* An app of one's own that has a build for the device. *)
let open_app ~root ~cwd argument =
  let* app = Commands.open_app ~root ~cwd argument in
  for_the_device app

(* Builds an app of one's own for the device. Returns the files to send, each with its name there. *)
let build_app (folder, (conf : App.conf), (language : Commands.language)) =
  (* Each template's build has a device step, which writes the program to zig-out/device. *)
  let* () = Commands.run_in folder [ "zig"; "build"; "device" ] in
  let program = Filename.concat (Filename.concat folder "zig-out/device") (Filename.basename (language.program (Unix.realpath folder))) in
  let icon = Filename.concat folder conf.icon in
  Ok ([ (program, "app"); (Filename.concat folder "app.conf", "app.conf") ] @ if Sys.file_exists icon then [ (icon, "icon.txt") ] else [])

type home = Running | Test_copy | Installed

(* Sends a built app to ~/qubix-dev/incoming and moves it into the apps folder of the Qubix OS that
   the user sees. Returns whether that runs now, or which one it is. [test_copy]: push
   opens the app there next. *)
let send_app ?(test_copy = false) ~dir name files =
  let incoming = dir ^ "/incoming" in
  let* _ = adb [ "shell"; "rm"; "-rf"; incoming; "&&"; "mkdir"; "-p"; incoming ] in
  let* () =
    List.fold_left
      (fun result (file, there) ->
        let* () = result in
        adb [ "push"; file; incoming ^ "/" ^ there ] |> Result.map ignore)
      (Ok ()) files
  in
  let* answer = on_device ([ "add"; name ] @ if test_copy then [ "test-copy" ] else []) in
  match answer with
  | "running" -> Ok Running
  | "test-copy" -> Ok Test_copy
  | "installed" -> Ok Installed
  | _ -> unexpected answer

let no_qubix = "Qubix isn't on the device yet. Install the package, or send a test copy with ./qubix push."

(* Builds one app for the device and puts it on Home there, without sending Qubix again. The
   device is asked first, as a build takes longer than finding that nothing is connected. *)
let install ~root ~cwd argument =
  let* ((_, conf, _) as app) = open_app ~root ~cwd argument in
  let* _, home = where () in
  let* state = on_device [ "state"; conf.App.name ] in
  let* () =
    match state with
    | "ready" -> Ok ()
    | "missing" -> Error no_qubix
    | "built-in" -> Error (Printf.sprintf "%s comes with Qubix OS, so Home has it already. ./qubix push %s sends your changes and opens it." conf.name conf.name)
    | _ -> unexpected state
  in
  let* files = build_app app in
  let* place = send_app ~dir:(folder home) conf.name files in
  Ok
    (Printf.sprintf "Installed %s on the device. " conf.name
    ^
    match place with
    | Running -> "Qubix is running there: open any app and leave it, and Home shows the new one after the built-in pages."
    | Test_copy -> "Home shows it after the built-in pages when Qubix starts: ./qubix push."
    | Installed -> "Home shows it after the built-in pages when Qubix OS starts: choose the Qubix tile in the stock launcher.")

let uninstall name =
  if not (App.valid_name name) then Error (name ^ " isn't an app name.")
  else
    let* _ = where () in
    let* answer = on_device [ "remove"; name ] in
    match answer with
    | "removed" -> Ok (Printf.sprintf "Uninstalled %s from the device. A running Home drops it when you open any app and leave it." name)
    | "missing" -> Error (name ^ " isn't installed on the device. ./qubix apps --device lists what is.")
    | _ -> unexpected answer

(* The names of the apps installed on the device, and the folder they are in. *)
let apps () =
  let* _ = where () in
  let* answer = on_device [ "apps" ] in
  match String.split_on_char '\n' answer with
  | folder :: names -> Ok (folder, List.filter (( <> ) "") names)
  | [] -> unexpected answer

(* Builds, sends and opens Qubix. [app] is opened at start when given: a built-in app by its
   name, or an app of one's own, as for ./qubix run. *)
let push ~root ~cwd app =
  let* user, home = where () in
  let* prefix = build ~root in
  let dir = folder home in
  let* app, files =
    match app with
    | Some name when Sys.file_exists (List.fold_left Filename.concat prefix [ "bin"; "qubix-" ^ name ]) -> Ok (name, [])
    | Some argument ->
        let* ((_, conf, _) as app) = open_app ~root ~cwd argument in
        build_app app |> Result.map (fun files -> (conf.App.name, files))
    | None -> Ok ("", [])
  in
  let* _ = adb [ "shell"; "mkdir"; "-p"; dir; "&&"; "chmod"; "go-w"; dir ] in
  let local = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-device-%d.sh" (Unix.getpid ())) in
  Files.write local script;
  let sent = adb [ "push"; local; dir ^ "/device.sh" ] in
  Sys.remove local;
  let* _ = sent in
  let* _ = adb [ "push"; "--sync"; Filename.concat prefix "bin"; dir ] in
  let* _ = adb [ "shell"; "chown"; "-R"; user ^ ":"; dir ] in
  let* _ = if files = [] then Ok Test_copy else send_app ~test_copy:true ~dir app files in
  let* _ = adb [ "shell"; "sh"; dir ^ "/device.sh"; "start"; app ] in
  Ok "A test copy of Qubix OS runs on the device, from ~/qubix-dev. ./qubix log shows its log, ./qubix screenshot takes a picture, ./qubix stop ends it, and the launcher from before comes back."

(* Copies the package to the device and installs it there. apt skips a package whose version is
   installed already, also when its content is new, unless it is told to reinstall. *)
let install_package path =
  let there = "/tmp/" ^ Filename.basename path in
  let* _ = adb [ "push"; path; there ] in
  (* ADB names a folder for temporary files that the device may not have. *)
  let installed = adb [ "shell"; "TMPDIR=/tmp"; "DEBIAN_FRONTEND=noninteractive"; "apt-get"; "install"; "-y"; "--reinstall"; "--allow-downgrades"; there; "2>&1" ] in
  let _ = adb [ "shell"; "rm"; "-f"; there ] in
  let* said = installed in
  let notes = List.filter (String.starts_with ~prefix:"Restart the device once") (String.split_on_char '\n' said) in
  Ok
    (String.concat "\n"
       ("Installed Qubix OS on the device. Open it with the Qubix tile in the stock launcher. If it was open, it changes to this version when it starts next." :: List.map String.trim notes))

(* Makes the package and installs it. The device is asked first, as the build takes minutes. *)
let package ~root =
  let* () = connected () in
  let* path = Package.make ~root in
  install_package path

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
  if hold_ms < 0 then Error (Printf.sprintf "The hold time in %s isn't a number of milliseconds, as in esc:3200." text)
  else if List.mem None keys || names = [] then Error ("A key in " ^ text ^ " is unknown. Keys are letters, digits, esc, tab, enter, space, backspace, up, down, left, right, f1 to f10, ctrl, shift, alt, sym and fn.")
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
  if presses = [] then Error "./qubix key needs keys, such as h i enter."
  else
    let* () = connected () in
    (* Keys reach whatever reads the keyboard. Without Qubix in front they would drive the stock
       launcher, so they go only to Qubix unless --any says otherwise. *)
    let* running = adb [ "shell"; "pgrep -x qubix-system >/dev/null && echo yes || echo no" ] in
    if String.trim running <> "yes" && not any then Error "Qubix isn't running on the device, so the keys would go to the stock launcher. Run ./qubix push first, or add --any."
    else adb ~input:(key_script presses) [ "shell"; "sh"; "-s" ] |> Result.map ignore

let stop () =
  let* _ = where () in
  on_device [ "stop" ]

(* Of the installed Qubix OS while that runs, or else of the test copy. *)
let log () =
  let* _ = where () in
  let* text = on_device [ "log" ] in
  if text = "missing" then Error no_qubix else Ok (text ^ "\n")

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
