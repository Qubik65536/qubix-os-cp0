(* The device commands: push a build to the CardputerZero over ADB, install and remove apps there, stop it, read its log, take a screenshot. *)

(* Runs on the device: as root over ADB, or as the user over SSH. It finds the user by the
   process that draws on the display, so no name is written here. The launcher is the
   user service of that process, the stock one or an installed Qubix OS; start saves its name, stops it, and starts it again when
   Qubix ends, even after a crash. QUBIX_HOME keeps every file Qubix writes in ~/qubix-dev/home,
   so one folder holds all that a test leaves on the device. What push sends is called the test
   copy. An app goes to it while it runs, or else to the installed Qubix OS if there is one. state, receive, add, remove and
   apps answer with words or with names, which the commands below read. *)
let script =
  {|# Qubix on the device. Usage: sh device.sh where | start [app] | run [app] | end | stop | state [app] | receive | add <app> <incoming> <apps folder> [test-copy] | remove <app> | apps | log
set -u
# ADB's shell lets everyone write to what it makes, and these files are programs.
umask 022
# The programs that draw on the display, each with its process ID and its user's ID. Users below 1000 are services, such
# as the one of the picture at the start.
display_programs() {
  ls -ld /proc/[0-9]*/fd/* 2>/dev/null | sed -n -E 's,.* /proc/([0-9]+)/fd/[0-9]+ -> /dev/fb(0|_lcd)$,\1,p' | sort -u |
    while read -r process; do echo "$process $(stat -c %u "/proc/$process" 2>/dev/null)"; done | awk '$2 >= 1000'
}
# Whose session is meant: that of the user who draws on the display, or else the only user with a session. More than one
# line is for the caller to refuse.
session_users() {
  users=$(display_programs | awk '{ print $2 }' | sort -u)
  if [ -z "$users" ]; then users=$(ls /run/user 2>/dev/null | awk '$1 >= 1000'); fi
  echo "$users"
}
uid=${QUBIX_DEVICE_UID:-$(session_users)}
if [ "$(echo "$uid" | wc -l)" -gt 1 ]; then echo "ambiguous" $(id -nu $(echo "$uid" | head -n 1)) $(id -nu $(echo "$uid" | tail -n 1)); exit 0; fi
uid=${uid:-1000}
pid=$(display_programs | awk -v uid="$uid" '$2 == uid { print $1; exit }')
user=$(id -nu "$uid") || { echo "There is no user with ID $uid." >&2; exit 1; }
home=$(getent passwd "$user" | cut -d: -f6)
shell=$(getent passwd "$user" | cut -d: -f7)
dir="$home/qubix-dev"
test_apps="$dir/home/.local/share/qubix/apps"
package=${QUBIX_DEVICE_PACKAGE:-/usr/lib/qubix}
as_user() {
  if [ "$(id -u)" = 0 ]; then runuser -u "$user" -- env XDG_RUNTIME_DIR="/run/user/$uid" "$@"; else "$@"; fi
}
# What went wrong, as a sentence for the user.
refuse() {
  echo "error: $1"
  exit 1
}
# Takes the status of pgrep or pkill: 0 is a match, and 1 is none. Any other one is no answer, such as 127 for a missing tool. Taken for
# none, a second launcher would start, or files would change under the one that runs. So the script ends there.
known() {
  if [ "$1" -gt 1 ]; then refuse "It can't be known whether Qubix OS runs on the device, as pgrep or pkill is missing there or fails, so the command stopped. Install the package procps on the device and try again."; fi
  return "$1"
}
runs() { pgrep -f "$1" >/dev/null 2>&1; known $?; }
# By its path: an installed Qubix OS has a program of the same name, and is a launcher like the stock one.
program="^$dir/bin/qubix-system"
qubix_running() { runs "$program"; }
# This script while it keeps a test copy: it stops the launcher before, and brings it back after.
keeper="^[^ ]*sh $dir/device\.sh run"
copy_running() { qubix_running || runs "$keeper"; }
installed_running() { runs "^$package/qubix-system"; }
# Before every command, also where only the stock launcher is: a test copy takes the screen from that one, and has to be found and ended later.
command -v pkill >/dev/null 2>&1 || known 127
copy_running
if [ "${1:-} ${5:-}" != "add test-copy" ] && [ -x "$package/qubix-system" ] && ! qubix_running; then
  target=installed programs=$package apps="$home/.local/share/qubix/apps"
else
  target=test-copy programs="$dir/bin" apps=$test_apps
fi
# Beside the apps, so on the same disk. An app that is replaced waits here, and Home doesn't look here.
work="${apps%/apps}/.qubix-install"
# Only one command at a time changes the apps. The lock ends with the script.
alone() {
  as_user mkdir -p "$apps" "$work" && as_user touch "$work/lock" || exit 1
  exec 9<"$work/lock"
  flock 9
}
# Whether the app.conf in the folder $1 is that of the app $2.
is_of() {
  [ -f "$1/app.conf" ] && [ ! -L "$1/app.conf" ] &&
    [ "$(sed -n 's/^[[:space:]]*name[[:space:]]*=[[:space:]]*//p' "$1/app.conf" | sed 's/[[:space:]]*$//;q')" = "$2" ]
}
# Whether Home can start it, as in installed.ml: an app.conf of up to 2,048 bytes, and a program that isn't empty and may be run.
is_complete() {
  [ "$(wc -c <"$1/app.conf")" -le 2048 ] && [ -n "$(find "$1/app" -prune -type f -size +0c -perm -100 2>/dev/null)" ]
}
# What is at the place of an app: free, link, app, damaged, or foreign for anything else. A link isn't followed.
place() {
  if [ -L "$apps/$1" ]; then echo link
  elif [ ! -e "$apps/$1" ]; then echo free
  elif ! is_of "$apps/$1" "$1"; then echo foreign
  elif is_complete "$apps/$1"; then echo app
  else echo damaged; fi
}
# The names that Qubix OS uses itself, as in system/apps.zig, also of programs that a build leaves out. Home shows no installed app with one.
taken=" settings files terminal network ssh tailscale keyboard gps messages listener nfc infrared music camera recorder \
scope tracker store calculator satellites aircraft radio editor python ocaml rust go trace bank-shot key-lab \
snake tank-battle road-fighter starwave brickfall apex gridlock overclock catalogue christmas-tree firework system pinyin "
# Whether Home has a place for the app $1, as in installed.ml: it shows 96. A complete version of the app has one already.
has_room() {
  if [ "$(place "$1")" = app ]; then return 0; fi
  others=0
  for other in "$apps"/*; do
    other=${other##*/}
    case "$taken" in *" $other "*) continue ;; esac
    if [ "$other" != "$1" ] && [ "$(place "$other")" = app ]; then others=$((others + 1)); fi
  done
  [ $others -lt 96 ]
}
# Finishes what an interrupted command left. A version that was being replaced comes back if its place is empty, and goes
# if the complete app is there. If something else or a damaged app has the place, it waits. Only one apps folder is beside this one here, so its
# versions can't be from another.
repair() {
  for old in "$work"/old-*; do
    name=${old##*/old-}
    if [ ! -e "$old" ] && [ ! -L "$old" ]; then continue; fi
    case "$(place "$name")" in
    free) mv "$old" "$apps/$name" && echo "The last change of $name was interrupted. The version from before is back." >&2 ;;
    app) rm -rf "$old" ;;
    damaged) echo "The last change of $name was interrupted, and the version from before waits in $old, as the one in $apps is damaged. ./qubix uninstall --device $name takes that one away and puts this one back." >&2 ;;
    *) echo "The last change of $name was interrupted, and the version from before waits in $old, as something else is at $apps/$name." >&2 ;;
    esac
  done
  rm -rf "$work"/gone-*
}
# Asks the test copy to end, and waits until its keeper has ended too. Otherwise that one would bring its launcher back over whatever
# starts next. Qubix OS gives its apps 5 seconds.
end_copy() {
  pkill -f "$program" 2>/dev/null
  if ! known $?; then
    pkill -f "$keeper" 2>/dev/null
    known $?
  fi
  tries=0
  while copy_running; do
    tries=$((tries + 1))
    if [ $tries -gt 40 ]; then return 1; fi
    sleep 0.5
  done
}
# Whether the test copy has the display open. One that is about to fail runs for a moment too.
copy_draws() {
  found=$(pgrep -f "$program" 2>/dev/null)
  known $? || return 1
  for one in $found; do
    if ls -l "/proc/$one/fd" 2>/dev/null | grep -Eq ' -> /dev/fb(0|_lcd)$'; then return 0; fi
  done
  return 1
}
# The program that draws, apart from services such as the picture at the start.
drawing() { display_programs | awk -v uid="$uid" '$2 == uid { print $1; exit }'; }
unit_active() { [ -n "$unit" ] && as_user systemctl --user is-active --quiet "$unit"; }
# Starts the launcher from before. systemd refuses one that has started too often in a short time, until it forgets the count.
bring_back() {
  if [ -z "$unit" ] || as_user systemctl --user start "$unit"; then return 0; fi
  as_user systemctl --user reset-failed "$unit"
  as_user systemctl --user start "$unit"
}
# Whether the launcher from before is back after the test copy. The keeper has done this, unless it was killed. The user may also have opened
# another launcher.
is_back() {
  unit=$(cat "$dir/stock-unit" 2>/dev/null)
  if [ -z "$unit" ] || unit_active || [ -n "$(drawing)" ]; then return 0; fi
  bring_back && unit_active
}
case "${1:-}" in
where) echo "$user $home" ;;
start)
  if copy_running; then
    end_copy || refuse "The test copy from before still runs after 20 seconds and keeps the screen, so the new one didn't start. If it doesn't answer, restart the device and try again."
  elif [ -n "$pid" ]; then
    unit=$(sed -n 's|.*/\([^/]*\.service\)$|\1|p' "/proc/$pid/cgroup")
    if [ -n "$unit" ]; then echo "$unit" > "$dir/stock-unit"; fi
  fi
  # In a unit of its own: the device restarts its ADB service when the cable is plugged in again,
  # and that ends everything that was started over ADB.
  if [ "$(id -u)" = 0 ]; then manager=--system; else manager=--user; fi
  rm -f "$dir/qubix.log"
  systemd-run "$manager" --quiet --collect --setenv=QUBIX_DEVICE_UID="$uid" sh "$dir/device.sh" run "${2:-}" 2>/dev/null || {
    setsid nohup sh "$dir/device.sh" run "${2:-}" >/dev/null 2>&1 </dev/null &
  }
  # It has started when it still has the display a second after it opened it.
  tries=0
  until copy_draws && sleep 1 && copy_draws; do
    tries=$((tries + 1))
    if [ $tries -gt 60 ] || { [ $tries -gt 6 ] && ! copy_running; }; then
      if copy_running && ! end_copy; then refuse "The test copy didn't open the display, and it doesn't end either. Restart the device and try again."; fi
      unit=$(cat "$dir/stock-unit" 2>/dev/null)
      back=
      if [ -n "$unit" ] && ! unit_active && [ -z "$(drawing)" ]; then back=" The launcher from before isn't there either: restart the device."; fi
      refuse "The test copy didn't start.$back Its log ends with:
$(tail -n 5 "$dir/qubix.log" 2>/dev/null || echo "Nothing. The device couldn't start its script.")"
    fi
    sleep 0.5
  done
  echo started
  ;;
run)
  app=${2:-}
  # Two of these would both draw. The lock ends with this script, and Qubix OS doesn't get it.
  exec 8<"$dir"
  flock -n 8 || exit 1
  unit=$(cat "$dir/stock-unit" 2>/dev/null || true)
  # Sets a light to a share of its brightest value. 0 is off, also where there are only a few steps. One that doesn't say its brightest
  # value stays as it is: a light is no reason to leave the screen without a launcher.
  set_light() {
    max=$(cat "$1/max_brightness" 2>/dev/null) || return 0
    case $max in '' | 0* | *[!0-9]*) return 0 ;; esac
    level=$(((max * $2 + 50) / 100))
    if [ "$level" = 0 ]; then level=1; fi
    echo "$level" >"$1/brightness" || true
  }
  # Whoever stopped Qubix may have done so in the dark.
  light_up() {
    for light in /sys/class/backlight/*; do
      if [ "$(cat "$light/brightness" 2>/dev/null)" = 0 ]; then set_light "$light" 50; fi
    done
  }
  # Nothing may interrupt this, as the screen would stay empty.
  restore() {
    trap '' INT TERM HUP
    light_up
    bring_back || echo "The launcher from before, $unit, couldn't be started." >>"$dir/qubix.log"
  }
  trap restore EXIT
  trap 'exit 1' INT TERM HUP
  was_active=no
  if unit_active; then was_active=yes; fi
  if [ -n "$unit" ]; then as_user systemctl --user stop "$unit"; fi
  # What counts is whether the screen is free. A launcher that isn't there can't be stopped, and that is no error.
  tries=0
  while unit_active || [ -n "$(drawing)" ]; do
    tries=$((tries + 1))
    if [ $tries -gt 10 ]; then
      echo "Another program keeps the screen: $(cat "/proc/$(drawing)/comm" 2>/dev/null || echo "$unit"). End it, or restart the device." >"$dir/qubix.log"
      # A launcher that didn't run before would be the second one.
      if [ $was_active = no ]; then unit=; fi
      exit 1
    fi
    sleep 0.5
  done
  cd "$home"
  status=0
  # Root makes it over ADB, and Qubix has to write there as the user.
  mkdir -p "$dir/home" && chown "$user:" "$dir/home"
  # With an app to open, the greeting and the tour's offer would come first: skip them.
  setup="$dir/home/.config/qubix/setup.conf"
  if [ -n "$app" ]; then setup="$dir/setup-done.conf"; printf 'greeted yes\ntour-offered yes\n' >"$setup"; fi
  # ADB's shell has a temporary folder that isn't there on this device, and rustc would use it.
  as_user env -u TMPDIR HOME="$home" SHELL="$shell" USER="$user" LOGNAME="$user" QUBIX_HOME="$dir/home" QUBIX_APPS="$test_apps" QUBIX_SETUP="$setup" ${app:+QUBIX_OPEN=$app} "$dir/bin/qubix-system" </dev/null >"$dir/qubix.log" 2>&1 8<&- || status=$?
  echo "qubix-system ended with status $status" >>"$dir/qubix.log"
  ;;
end)
  # A push asks for this before it writes anything: a test copy that goes on would open programs of two builds, and its script would
  # change while it runs. If the transfer fails, the launcher from before has the screen.
  if copy_running; then
    end_copy || refuse "The test copy from before still runs after 20 seconds and keeps the screen, so nothing was sent. If it doesn't answer, restart the device and try again."
    is_back || echo "The launcher from before, $unit, didn't come back." >&2
    # Whose session is meant is asked again, and with two users only the launcher on the screen tells. It takes a moment to open the display.
    tries=0
    while unit_active && [ -z "$(drawing)" ] && [ $tries -lt 20 ]; do
      tries=$((tries + 1))
      sleep 0.5
    done
  fi
  echo ended
  ;;
stop)
  if ! copy_running; then
    echo "Qubix isn't running."
    exit 0
  fi
  end_copy || refuse "The test copy still runs after 20 seconds and keeps the screen. If it doesn't answer, restart the device."
  is_back || refuse "The test copy has ended, but the launcher from before, $unit, didn't come back. Restart the device."
  echo "Stopped Qubix. The launcher from before comes back."
  ;;
state)
  if [ ! -x "$programs/qubix-system" ]; then answer=missing
  elif [ -n "${2:-}" ] && [ -e "$programs/qubix-$2" ]; then answer=built-in
  elif [ -n "${2:-}" ] && ! has_room "$2"; then answer=full
  else answer=ready; fi
  echo "$answer $target $apps"
  ;;
receive)
  # A folder for one sending, so that two at once don't mix. What an interrupted one left goes after an hour.
  mkdir -p "$dir" || exit 1
  find "$dir" -maxdepth 1 -name 'incoming*' -mmin +60 -exec rm -rf {} +
  mktemp -d "$dir/incoming.XXXXXX"
  ;;
add)
  incoming=$3
  # Without a push the folder was only there for the way.
  discard() { rm -rf "$incoming"; rmdir "$dir" 2>/dev/null; }
  # The place was chosen before the app was built, and may be another by now.
  if [ "$apps" != "$4" ]; then discard; echo changed; exit 0; fi
  # Asked before anything moves, as there may be no answer.
  state=stopped
  if qubix_running || { [ $target = installed ] && installed_running; }; then state=running; fi
  if [ $target = test-copy ]; then mkdir -p "$dir/home" && chown "$user:" "$dir/home" || exit 1; fi
  alone
  repair
  before=$(place "$2")
  if [ "$before" = foreign ]; then discard; echo "foreign $apps/$2"; exit 0; fi
  if ! has_room "$2"; then discard; echo full; exit 0; fi
  # The new version is whole before the old one moves, and the old one comes back if the new one can't move in.
  there="$apps/$2" old="$work/old-$2"
  aside=$old
  # Another version that waits must not be lost, nor take this one into itself. If it waits because this place has a damaged
  # one, it stays until the new one is there.
  if [ -e "$old" ] || [ -L "$old" ]; then
    if [ "$before" != damaged ]; then discard; echo "waiting $old"; exit 0; fi
    aside="$work/gone-$2"
  fi
  if [ -f "$incoming/app" ] && [ -f "$incoming/app.conf" ] &&
    chown -R "$user:" "$incoming" && chmod -R go-w "$incoming" && chmod 755 "$incoming" "$incoming/app" &&
    is_of "$incoming" "$2" && is_complete "$incoming" && [ "$(place "$2")" = "$before" ] &&
    { [ "$before" = free ] || mv "$there" "$aside"; } && mv "$incoming" "$there"; then
    rm -rf "$old" "$aside"
  else
    if [ "$aside" != "$old" ] && [ -e "$aside" ] && [ ! -e "$there" ]; then mv "$aside" "$there"; fi
    repair
    discard
    echo failed
    exit 0
  fi
  discard
  echo "$target $state $before"
  ;;
remove)
  if [ ! -e "$apps/$2" ] && [ ! -L "$apps/$2" ] && [ ! -d "$work" ]; then echo missing; exit 0; fi
  alone
  repair
  case "$(place "$2")" in
  free) echo missing ;;
  link) rm "$apps/$2" && echo "link $target" ;;
  app) mv "$apps/$2" "$work/gone-$2" && rm -rf "$work/gone-$2" && echo "removed $target" ;;
  damaged) mv "$apps/$2" "$work/gone-$2" && rm -rf "$work/gone-$2" && repair && echo "removed $target" ;;
  *) echo "foreign $apps/$2" ;;
  esac
  ;;
apps)
  if [ -d "$work" ]; then alone; repair; fi
  echo "$target $apps"
  for app in "$apps"/*; do
    name=${app##*/}
    case "$(place "$name")" in
    app) echo "$name" ;;
    damaged) echo "$name is damaged, so Home leaves it out. Install it again, or take it away with ./qubix uninstall --device $name." >&2 ;;
    esac
  done
  ;;
log)
  if installed_running; then as_user journalctl --user -u qubix.service -n 200 --no-pager -o cat
  elif [ -e "$dir/qubix.log" ]; then cat "$dir/qubix.log"
  else echo missing; fi
  ;;
*) echo "Usage: sh device.sh where | start [app] | run [app] | end | stop | state [app] | receive | add <app> <incoming> <apps folder> [test-copy] | remove <app> | apps | log" >&2; exit 2 ;;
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

(* Runs adb and returns its standard output, and whether it ended well; stdin, when given, goes to the command. *)
let run_adb ?input arguments =
  match Unix.open_process_args "adb" (Array.of_list ("adb" :: arguments)) with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Error no_adb
  | output, into -> (
      set_binary_mode_in output true;
      (* One that ends before it has read all, as without its device, says why itself. *)
      (try Option.iter (Out_channel.output_string into) input with Sys_error _ -> ());
      close_out_noerr into;
      let text = In_channel.input_all output in
      match Unix.close_process (output, into) with
      | Unix.WEXITED 0 -> Ok (text, true)
      | Unix.WEXITED 127 when text = "" -> Error no_adb
      | _ -> Ok (text, false))

let failure arguments text = Error ("adb " ^ String.concat " " arguments ^ " failed" ^ if text = "" then "." else ":\n" ^ String.trim text)

(* The serial numbers of adb devices, each with its state. *)
let listed_devices text =
  List.filter_map
    (fun line -> match String.split_on_char '\t' (String.trim line) with [ serial; state ] -> Some (serial, state) | _ -> None)
    (String.split_on_char '\n' text)

(* The serial number of the one device to use, or what to do about it. *)
let parse_devices ~serial text =
  let listed = listed_devices text in
  let listed = match serial with Some serial -> List.filter (fun (name, _) -> name = serial) listed | None -> listed in
  match (listed, serial) with
  | [ (name, "device") ], _ -> Ok name
  | [ (_, state) ], _ -> Error (Printf.sprintf "The device is on ADB, but adb calls it %s. Unplug it, plug it in again and check adb devices." state)
  | [], Some serial -> Error (Printf.sprintf "ANDROID_SERIAL names %s, which isn't on ADB. Check adb devices." serial)
  | [], None -> Error "There is no device on ADB. Set the side switch to Slave, connect the right USB-C port, switch ADB on in the Settings of the device, and check adb devices."
  | _ ->
      Error
        (Printf.sprintf "More than one device is on ADB: %s. Name the CardputerZero, such as ANDROID_SERIAL=%s ./qubix push."
           (String.concat ", " (List.map fst listed))
           (fst (List.hd listed)))

(* The serial number of the device that a command is for. A command asks once and names it in every call of adb, as another
   device may be connected during a build. *)
let connected () =
  let arguments = [ "devices" ] in
  let* listed, ended_well = run_adb arguments in
  let serial = match Sys.getenv_opt "ANDROID_SERIAL" with Some "" -> None | serial -> serial in
  if ended_well then parse_devices ~serial listed else failure arguments listed

(* Why adb failed: the device went away, or what adb says. *)
let failure_on ~serial arguments text =
  match run_adb [ "devices" ] with
  | Ok (listed, true) when List.assoc_opt serial (listed_devices listed) <> Some "device" ->
      Error
        (Printf.sprintf
           "The device %s isn't on ADB any more, so the command stopped there. Nothing went to another device. Connect it, check adb devices, and run the command again."
           serial)
  | _ -> failure arguments text

(* Runs adb for one device and returns its standard output. *)
let adb ?input ~serial arguments =
  let* text, ended_well = run_adb ?input ("-s" :: serial :: arguments) in
  if ended_well then Ok text else failure_on ~serial arguments text

(* The script says so when it can't tell whose session is meant, or when something went wrong. *)
let understood answer =
  match String.split_on_char ' ' answer with
  | "error:" :: sentence -> Error (String.concat " " sentence)
  | "ambiguous" :: users ->
      Error
        (Printf.sprintf "More than one user has a session on the device, such as %s, so it isn't clear whose Qubix OS is meant. Log the others out and try again."
           (String.concat " and " users))
  | _ -> Ok answer

(* What a command of the script answers. *)
let answer ?input ~serial arguments =
  let* text, ended_well = run_adb ?input ("-s" :: serial :: arguments) in
  let* understood = understood (String.trim text) in
  if ended_well then Ok understood else failure_on ~serial arguments text

(* Runs a command of the script on the device, also when the script there is of an older push. The device's shell reads
   the arguments, so each is quoted. *)
let on_device ~serial arguments = answer ~input:script ~serial ([ "shell"; "sh"; "-s"; "--" ] @ List.map Filename.quote arguments)

let where ~serial =
  let* answer = on_device ~serial [ "where" ] in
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

(* The Qubix OS on the device that gets an app: the test copy while it runs or is the only one, or else the installed one. *)
type target = Test_copy | Installed

let target_of = function "test-copy" -> Some Test_copy | "installed" -> Some Installed | _ -> None
let target_name = function Test_copy -> "the test copy" | Installed -> "the installed Qubix OS"

let foreign_there name path =
  Error
    (Printf.sprintf
       "%s on the device isn't the app %s: it is no folder with an app.conf of that name. Nothing has changed. Move it to another place there, or delete it yourself, and try again."
       path name)

(* Words, and then a path that may have spaces. *)
let first_words count text =
  let rec go count words = function
    | rest when count = 0 -> List.rev (String.concat " " rest :: words)
    | word :: rest -> go (count - 1) (word :: words) rest
    | [] -> List.rev words
  in
  go count [] (String.split_on_char ' ' text)

type sent = { target : target; running : bool; over_link : bool }

(* Sends a built app into a folder of its own in ~/qubix-dev, and moves it into [apps], the apps folder of the Qubix OS
   that was chosen before. The device chooses again just before that, and refuses if it comes to another one.
   [test_copy]: push opens the app there next. *)
let send_app ?(test_copy = false) ~serial ~apps name files =
  let* incoming = on_device ~serial [ "receive" ] in
  let sent =
    List.fold_left
      (fun result (file, there) ->
        let* () = result in
        adb ~serial [ "push"; file; incoming ^ "/" ^ there ] |> Result.map ignore)
      (Ok ()) files
  in
  match sent with
  | Error message ->
      let _ = adb ~serial [ "shell"; "rm"; "-rf"; Filename.quote incoming ] in
      Error message
  | Ok () -> (
      let* answer = on_device ~serial ([ "add"; name; incoming; apps ] @ if test_copy then [ "test-copy" ] else []) in
      match String.split_on_char ' ' answer with
      | [ "changed" ] ->
          Error
            (Printf.sprintf
               "The device would put %s into another Qubix OS now than before the build: the test copy started or ended, or another user has the screen. Nothing was installed. Run the command again."
               name)
      | [ "failed" ] -> Error (Printf.sprintf "The device couldn't put %s in its place, for example because its disk is full. If there was a version before, it is still there." name)
      | "foreign" :: path -> foreign_there name (String.concat " " path)
      | [ "full" ] -> Error (Installed.home_full ~flag:" --device" name)
      | "waiting" :: path ->
          Error
            (Printf.sprintf "%s wasn't installed, as an older version of it still waits in %s on the device. Move that away there, or delete it, and try again." name
               (String.concat " " path))
      | [ target; state; before ] when target_of target <> None ->
          Ok { target = Option.get (target_of target); running = state = "running"; over_link = before = "link" }
      | _ -> unexpected answer)

let no_qubix = "Qubix isn't on the device yet. Install the package, or send a test copy with ./qubix push."

(* Builds one app for the device and puts it on Home there, without sending Qubix again. The
   device is asked first, as a build takes longer than finding that nothing is connected. *)
let install ~root ~cwd argument =
  let* ((folder, conf, _) as app) = open_app ~root ~cwd argument in
  let* () = Commands.check_name ~root folder conf in
  let built_in argument = Commands.built_in conf.name (Printf.sprintf "./qubix push %s sends your changes and opens it." argument) in
  let* () = if Commands.is_built_in ~root folder conf then built_in (Commands.shell argument) else Ok () in
  let* serial = connected () in
  let* state = on_device ~serial [ "state"; conf.App.name ] in
  let* apps =
    match first_words 2 state with
    | [ "ready"; _; apps ] -> Ok apps
    | "missing" :: _ -> Error no_qubix
    (* The Qubix OS there may be newer than this repository, and have an app that isn't here. *)
    | "built-in" :: _ -> built_in conf.name
    | "full" :: _ -> Error (Installed.home_full ~flag:" --device" conf.name)
    | _ -> unexpected state
  in
  let* files = build_app app in
  let* sent = send_app ~serial ~apps conf.name files in
  Ok
    (Printf.sprintf "Installed %s on the device, in %s. " conf.name (target_name sent.target)
    ^ (match sent with
      | { running = true; _ } -> "It is running: open any app and leave it, and Home shows the new one after the built-in pages."
      | { target = Test_copy; _ } -> "Home shows it after the built-in pages when the test copy starts: ./qubix push."
      | { target = Installed; _ } -> "Home shows it after the built-in pages when Qubix OS starts: choose the Qubix tile in the stock launcher.")
    ^ if sent.over_link then " It takes the place of a link. What the link led to is as it was." else "")

let uninstall name =
  if not (App.valid_name name) then Error (name ^ " isn't an app name.")
  else
    let* serial = connected () in
    let* answer = on_device ~serial [ "remove"; name ] in
    match String.split_on_char ' ' answer with
    | [ ("removed" | "link") as what; target ] when target_of target <> None ->
        Ok
          (Printf.sprintf "Uninstalled %s from the device, from %s.%s A running Home drops it when you open any app and leave it." name
             (target_name (Option.get (target_of target)))
             (if what = "link" then " It was a link. What the link led to is as it was." else ""))
    | [ "missing" ] -> Error (name ^ " isn't installed on the device. ./qubix apps --device lists what is.")
    | "foreign" :: path -> foreign_there name (String.concat " " path)
    | _ -> unexpected answer

(* The apps installed on the device: in which Qubix OS, in which folder, and their names. *)
let apps () =
  let* serial = connected () in
  let* answer = on_device ~serial [ "apps" ] in
  match String.split_on_char '\n' answer with
  | first :: names -> (
      match first_words 1 first with
      | [ target; folder ] when target_of target <> None -> Ok (Option.get (target_of target), folder, List.filter (( <> ) "") names)
      | _ -> unexpected first)
  | [] -> unexpected answer

(* The app that a push opens: a built-in one by its name, as it is sent with the others, or one of one's own. Some built-in apps have no
   folder of their name in apps/, such as catalogue and go. A folder that is there is looked at, so that nobody's own app is passed over. *)
let app_to_open ~root ~cwd argument =
  if List.mem argument (App.built_in_names ~root) && Files.kind (App.folder ~root ~cwd argument) = Files.Nothing then Ok (`Built_in argument)
  else
    let* ((folder, conf, _) as app) = open_app ~root ~cwd argument in
    let* () = Commands.check_name ~root folder conf in
    Ok (if Commands.is_built_in ~root folder conf then `Built_in conf.App.name else `Own (conf.App.name, app))

(* Builds, sends and opens Qubix. [app] is opened at start when given, by its name or its folder, as for ./qubix run. *)
let push ~root ~cwd app =
  (* Known before the build, which takes minutes. *)
  let* app = match app with None -> Ok `None | Some argument -> app_to_open ~root ~cwd argument in
  let* serial = connected () in
  let* user, home = where ~serial in
  let* prefix = build ~root in
  let dir = folder home in
  let* app, files =
    match app with
    | `None -> Ok ("", [])
    | `Built_in name when Sys.file_exists (List.fold_left Filename.concat prefix [ "bin"; "qubix-" ^ name ]) -> Ok (name, [])
    | `Built_in name ->
        Error
          (Printf.sprintf "This build has no %s, so nothing was sent. The apps in Rust need Rust on this computer, and once: rustup target add aarch64-unknown-linux-gnu." name)
    | `Own (name, app) -> build_app app |> Result.map (fun files -> (name, files))
  in
  (* The builds take minutes, in which another user may have got the screen. *)
  let* now = where ~serial in
  let* () =
    if now = (user, home) then Ok ()
    else Error (Printf.sprintf "The screen of the device was %s's before the build, and is %s's now. Nothing was sent. Run the command again." user (fst now))
  in
  (* From here on the files of the test copy change, so the one from before has to be over. *)
  let* ended = on_device ~serial [ "end" ] in
  let* () = if ended = "ended" then Ok () else unexpected ended in
  let* _ = adb ~serial [ "shell"; "mkdir"; "-p"; dir; "&&"; "chmod"; "go-w"; dir ] in
  let local = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-device-%d.sh" (Unix.getpid ())) in
  Files.write local script;
  let sent = adb ~serial [ "push"; local; dir ^ "/device.sh" ] in
  Sys.remove local;
  let* _ = sent in
  let* _ = adb ~serial [ "push"; "--sync"; Filename.concat prefix "bin"; dir ] in
  (* A build without Rust leaves out some apps. ADB deletes nothing, so those of the last push would still be there. *)
  let left_out = List.filter (fun name -> not (Sys.file_exists (List.fold_left Filename.concat prefix [ "bin"; "qubix-" ^ name ]))) (App.names_of_system ~root) in
  let* _ = if left_out = [] then Ok "" else adb ~serial ([ "shell"; "rm"; "-f" ] @ List.map (fun name -> Filename.quote (dir ^ "/bin/qubix-" ^ name)) left_out) in
  let* _ = adb ~serial [ "shell"; "chown"; "-R"; user ^ ":"; dir ] in
  let* () = if files = [] then Ok () else send_app ~test_copy:true ~serial ~apps:(dir ^ "/home/.local/share/qubix/apps") app files |> Result.map ignore in
  let* said = answer ~serial [ "shell"; "sh"; dir ^ "/device.sh"; "start"; app ] in
  let* () = if said = "started" then Ok () else unexpected said in
  Ok "A test copy of Qubix OS runs on the device, from ~/qubix-dev. ./qubix log shows its log, ./qubix screenshot takes a picture, ./qubix stop ends it, and the launcher from before comes back."

(* Installs the package file $1 on the device, in the way of run_apt in packaging/qubix-update: apt says what else it needs and installs that, and
   dpkg unpacks exactly this file. From a repository apt would take another build with the same version and size in its place. The device may not
   have qubix-update yet, or an older one, so this can't call it. *)
let install_script =
  {|set -u
# ADB names a folder for temporary files that the device may not have.
export TMPDIR=/tmp DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
# Without --reinstall apt has no plan for a version that is installed already.
look_for_needed() {
  plan=$(apt-get install -y --reinstall --allow-downgrades --no-remove --simulate "$1") || { echo "$plan"; return 100; }
  needed=$(echo "$plan" | sed -n 's/^Inst \([^ ]*\) .*/\1/p' | grep -vx qubix-os || true)
}
install() {
  # What an installation from before left half done is finished first, as apt doesn't name it.
  dpkg --force-confdef --force-confold --configure -a || true
  look_for_needed "$1" || return
  if [ -n "$needed" ]; then
    # A settings file that the user changed stays. Nobody can answer the question about it here.
    apt-get install -y --mark-auto --no-remove -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold $needed || return
    look_for_needed "$1" || return
    if [ -n "$needed" ]; then echo "These are still missing:" $needed; return 100; fi
  fi
  dpkg --force-confdef --force-confold --install "$1"
}
# This text comes over the standard input, so the programs get another one.
install "$1" </dev/null 2>&1
exit
|}

(* Copies the package to the device and installs it there, also over the same version. *)
let install_package ~serial path =
  (* A folder of its own, so that two installations at once don't mix. apt reads the package as a user of its own. /var/tmp is on the
     card, and /tmp of the device is in its small memory. *)
  let* folder = adb ~serial [ "shell"; "mktemp"; "-d"; "/var/tmp/qubix-package.XXXXXX" ] |> Result.map String.trim in
  let* _ = adb ~serial [ "shell"; "chmod"; "755"; folder ] in
  let there = folder ^ "/" ^ Filename.basename path in
  let sent = adb ~serial [ "push"; path; there ] in
  let installed =
    let* _ = sent in
    adb ~input:install_script ~serial [ "shell"; "sh"; "-s"; "--"; Filename.quote there ]
  in
  let _ = adb ~serial [ "shell"; "rm"; "-rf"; folder ] in
  let* said = installed in
  let notes = List.filter (String.starts_with ~prefix:"Restart the device once") (String.split_on_char '\n' said) in
  Ok
    (String.concat "\n"
       ("Installed Qubix OS on the device. Open it with the Qubix tile in the stock launcher. If it was open, it changes to this version when it starts next." :: List.map String.trim notes))

(* Makes the package and installs it. The device is asked first, as the build takes minutes. *)
let package ~root =
  let* serial = connected () in
  let* path = Package.make ~root in
  install_package ~serial path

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
    let* serial = connected () in
    (* Keys reach whatever reads the keyboard. Without Qubix in front they would drive the stock
       launcher, so they go only to Qubix unless --any says otherwise. *)
    let* status = adb ~serial [ "shell"; "pgrep -x qubix-system >/dev/null 2>&1; echo $?" ] in
    match String.trim status with
    | "1" when not any -> Error "Qubix isn't running on the device, so the keys would go to the stock launcher. Run ./qubix push first, or add --any."
    | status when status <> "0" && not any ->
        Error "It can't be known whether Qubix OS runs on the device, as pgrep is missing there or fails, so no keys were sent. Install the package procps on the device, or add --any."
    | _ -> adb ~input:(key_script presses) ~serial [ "shell"; "sh"; "-s" ] |> Result.map ignore

let stop () =
  let* serial = connected () in
  let* _ = where ~serial in
  on_device ~serial [ "stop" ]

(* Of the installed Qubix OS while that runs, or else of the test copy. *)
let log () =
  let* serial = connected () in
  let* _ = where ~serial in
  let* text = on_device ~serial [ "log" ] in
  if text = "missing" then Error no_qubix else Ok (text ^ "\n")

(* Saves what the display shows. Without a path it goes into the temporary folder, so a picture
   that may show private details never lands in the repository by accident. *)
let screenshot path =
  let* serial = connected () in
  let* frame = adb ~serial [ "exec-out"; "head"; "-c"; string_of_int frame_size; "/dev/fb_lcd" ] in
  let* png = screenshot_png frame in
  let path =
    match path with
    | Some path -> path
    (* It is new, and nobody else may read it. *)
    | None -> Filename.temp_file "qubix-screenshot-" ".png"
  in
  Files.write path png;
  Ok path
