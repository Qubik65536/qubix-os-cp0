(* ./qubix mirror: shows the screen of the device live in a window on this computer, and records it. *)

let ( let* ) = Result.bind

(* Runs on the device, as the argument of python3, so no file of it is ever there. It sends one line about the screen and then
   frames: a changed one at once, and any one after a second. So it always finds out that nobody reads any more, also when
   the picture stands still: a write fails, or nobody takes it for 5 seconds, as after a pulled cable. It only reads the
   framebuffer. adb takes a command of 4 KB, so it is short. *)
let program =
  {|# qubix mirror
import os, select, struct, sys, time
from fcntl import ioctl
screen = "/dev/fb0"
def variable():
    return struct.unpack("21I", ioctl(fb, 0x4600, bytes(160))[:84])
def send(data):
    data = memoryview(data)
    while data:
        ready = poll.poll(5000)
        if not ready or ready[0][1] != select.POLLOUT:
            os._exit(0)
        try:
            data = data[os.write(1, data):]
        except BlockingIOError:
            pass
try:
    pause = 1 / int(sys.argv[1])
    fb = os.open(screen, os.O_RDONLY)
    v = variable()
    row = struct.unpack("16sLIIIIHHHI", ioctl(fb, 0x4602, bytes(80))[:52])[-1]
    os.set_blocking(1, False)
    poll = select.poll()
    poll.register(1, select.POLLOUT)
    line = (v[0], v[1], v[4], row, v[6], v[7], v[20]) + v[8:17]
    send(("qubix-mirror %s\n" % " ".join(map(str, line))).encode())
    size = row * v[1]
    last, sent = b"", 0
    while True:
        start = time.monotonic()
        frame, at = b"", variable()[5] * row
        while len(frame) < size:
            part = os.pread(fb, size - len(frame), at + len(frame))
            if not part:
                os._exit(1)
            frame += part
        if frame != last or start - sent >= 1:
            send(frame)
            last, sent = frame, start
        time.sleep(max(0, start + pause - time.monotonic()))
except OSError as error:
    sys.exit(str(error))
|}

(* The screen as the device describes it. A frame comes as [height] rows of [row] bytes. Its picture begins [left] bytes into
   each row, and what comes after the picture is padding. *)
type format = { width : int; height : int; left : int; row : int; bytes : int; pixels : string }

(* The layouts of Linux that this command knows: bits of a pixel, then the offset and length of red, green and blue, and the name
   that FFmpeg has for it. *)
let layouts = [ ((16, [ 11; 5; 5; 6; 0; 5 ]), "rgb565le"); ((32, [ 16; 8; 8; 8; 0; 8 ]), "bgr0") ]

let heading = "qubix-mirror "

let parse_format line =
  let numbers = List.map int_of_string_opt (String.split_on_char ' ' (String.trim line)) in
  match if List.mem None numbers then [] else List.map Option.get numbers with
  | [ width; height; x; row; bits; gray; other; red; red_length; red_mirrored; green; green_length; green_mirrored; blue; blue_length; blue_mirrored ] -> (
      let bytes = bits / 8 in
      let is_plain = List.for_all (( = ) 0) [ gray; other; red_mirrored; green_mirrored; blue_mirrored ] in
      let fits = width > 0 && height > 0 && width <= 4096 && height <= 4096 && x >= 0 && (x + width) * bytes <= row && row <= 65536 in
      match List.assoc_opt (bits, [ red; red_length; green; green_length; blue; blue_length ]) layouts with
      | Some pixels when is_plain && fits -> Ok { width; height; left = x * bytes; row; bytes; pixels }
      | _ ->
          Error
            (Printf.sprintf
               "The screen of the device has a layout that ./qubix mirror doesn't know: %d x %d pixels of %d bits in rows of %d bytes, with red at %d, green at %d and blue at %d."
               width height bits row red green blue))
  | _ -> Error (Printf.sprintf "The device described its screen in a way that ./qubix mirror doesn't know: \"%s\"." (String.trim line))

(* The picture of a frame, without what is before and after it in each row. *)
let picture format frame =
  let length = format.width * format.bytes in
  if format.left = 0 && format.row = length then frame
  else Bytes.concat Bytes.empty (List.init format.height (fun y -> Bytes.sub frame ((y * format.row) + format.left) length))

(* Each picture has the same size, and is enlarged by a whole number, so that every pixel stays a sharp square. *)
let input format = [ "-f"; "rawvideo"; "-pixel_format"; format.pixels; "-video_size"; Printf.sprintf "%dx%d" format.width format.height ]
let enlarge scale = Printf.sprintf "scale=iw*%d:ih*%d:flags=neighbor" scale scale

(* A picture shows until the next one is there. The rate is higher than that of the device, so nothing piles up while the
   window opens. *)
let window format ~scale ~fps =
  [ "ffplay"; "-hide_banner"; "-loglevel"; "error"; "-autoexit"; "-window_title"; "CardputerZero" ]
  @ input format
  @ [ "-framerate"; string_of_int (4 * fps); "-vf"; enlarge scale; "-i"; "pipe:0" ]

(* Each picture has the time at which it comes, as none comes while the screen stands still. Without eof_action a recording that ends
   before its second picture has none at all. ffmpeg says on its standard output how many pictures are in the video. -y, as this
   command has made the file. *)
let recorder format ~scale ~fps path =
  [ "ffmpeg"; "-hide_banner"; "-loglevel"; "error"; "-nostdin"; "-y"; "-progress"; "pipe:1"; "-use_wallclock_as_timestamps"; "1" ]
  @ input format
  @ [ "-i"; "pipe:0"; "-vf"; Printf.sprintf "fps=%d:eof_action=pass,%s" fps (enlarge scale); "-pix_fmt"; "yuv420p"; "file:" ^ path ]

let is_on_path name =
  let is_program path = match Unix.access path [ Unix.X_OK ] with () -> not (Sys.is_directory path) | exception Unix.Unix_error _ -> false in
  let folders = String.split_on_char (if Sys.win32 then ';' else ':') (Option.value (Sys.getenv_opt "PATH") ~default:"") in
  List.exists (fun folder -> folder <> "" && is_program (Filename.concat folder (if Sys.win32 then name ^ ".exe" else name))) folders

(* What to do about a program that is missing, or nothing. Someone who records needs no window. *)
let missing ~records ~has =
  let get = "It is a part of FFmpeg: brew install ffmpeg installs it on macOS, and sudo apt install ffmpeg on Debian and Ubuntu." in
  if records && not (has "ffmpeg") then Some ("ffmpeg isn't on this computer's PATH, and it makes the recording. " ^ get)
  else if (not records) && not (has "ffplay") then Some ("ffplay isn't on this computer's PATH, and it shows the window. " ^ get)
  else None

(* Where the recording goes. A file that is there stays. *)
let recording ~cwd name =
  let path = if Filename.is_relative name then Filename.concat cwd name else name in
  if String.lowercase_ascii (Filename.extension path) <> ".mp4" then Error "--record needs the name of a file that ends in .mp4, such as --record home.mp4."
  else if Files.kind path <> Files.Nothing then Error (path ^ " is there already, and ./qubix mirror replaces no file. Choose another name, or delete it first.")
  else if Files.kind (Filename.dirname path) = Files.Nothing then Error (Printf.sprintf "There is no folder %s for the recording." (Filename.dirname path))
  else Ok path

(* A new file beside the recording. ffmpeg writes this one, so that a file that somebody else puts at the place of the recording is
   never written to or deleted. *)
let new_beside path =
  let folder = Filename.dirname path in
  match Filename.open_temp_file ~temp_dir:folder ~perms:0o666 "recording-" ".mp4" with
  | made, channel ->
      close_out channel;
      Ok made
  | exception Sys_error message -> Error (Printf.sprintf "No file can be made in %s for the recording: %s." folder message)

(* Gives the finished recording its name, unless something has that name by now. *)
let publish made path =
  match Unix.link made path with
  | () -> Files.remove made; Ok ()
  | exception Unix.Unix_error (Unix.EEXIST, _, _) -> Error "something else has this name by now"
  | exception Unix.Unix_error _ -> (
      (* Some memory cards and network folders have no links. There an empty file of our own takes the name first. *)
      match Unix.close (Unix.openfile path [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_EXCL; Unix.O_CLOEXEC ] 0o666) with
      | exception Unix.Unix_error (Unix.EEXIST, _, _) -> Error "something else has this name by now"
      | exception Unix.Unix_error (code, _, _) -> Error (Unix.error_message code)
      | () -> (
          match Unix.rename made path with
          | () -> Ok ()
          | exception Unix.Unix_error (code, _, _) ->
              Files.remove path;
              Error (Unix.error_message code)))

(* How many pictures ffmpeg has written, from the last report of -progress. *)
let pictures_in progress =
  let count line = if String.starts_with ~prefix:"frame=" line then int_of_string_opt (String.trim (String.sub line 6 (String.length line - 6))) else None in
  List.fold_left (fun last line -> Option.value (count line) ~default:last) 0 (String.split_on_char '\n' progress)

(* A program that was started, until it is known to have ended. *)
type child = { name : string; pid : int; mutable status : Unix.process_status option }

let start arguments ~input ~output =
  let name = List.hd arguments in
  let spawn () = Unix.create_process name (Array.of_list arguments) input output Unix.stderr in
  (* A closed terminal ends its programs, and ffmpeg would leave a file without its end. What ignores this signal passes it on. *)
  let pid =
    if Sys.win32 then spawn ()
    else
      let before = Sys.signal Sys.sighup Sys.Signal_ignore in
      Fun.protect ~finally:(fun () -> Sys.set_signal Sys.sighup before) spawn
  in
  { name; pid; status = None }

let has_ended child =
  if child.status = None then begin
    match Unix.waitpid [ Unix.WNOHANG ] child.pid with
    | 0, _ -> ()
    | _, status -> child.status <- Some status
    | exception Unix.Unix_error (Unix.EINTR, _, _) -> ()
  end;
  child.status <> None

(* Waits for the end of a program, and ends it when that takes too long. *)
let finish child ~patience =
  let deadline = Unix.gettimeofday () +. patience in
  while (not (has_ended child)) && Unix.gettimeofday () < deadline do
    try Unix.sleepf 0.01 with Unix.Unix_error (Unix.EINTR, _, _) -> ()
  done;
  if not (has_ended child) then begin
    (try Unix.kill child.pid Sys.sigkill with Unix.Unix_error _ -> ());
    while not (has_ended child) do Unix.sleepf 0.01 done
  end

(* Why the mirror ends. *)
type ending =
  | Asked  (** The window was closed, or Ctrl+C was pressed. *)
  | Gone  (** The device sends no more. *)
  | Failed of string

exception End of ending

(* The device sends at least one frame each second. *)
let longest_silence = 10.

(* Reads what is there within a moment into [buffer], and gives the number of bytes. *)
let read_some ~stopped ~check source buffer at length =
  let deadline = Unix.gettimeofday () +. longest_silence in
  let rec go () =
    if !stopped then raise (End Asked);
    check ();
    if Unix.gettimeofday () > deadline then raise (End Gone);
    match Unix.select [ source ] [] [] 0.1 with
    | [], _, _ -> go ()
    | _ -> (
        match Unix.read source buffer at length with
        | 0 ->
            (* Ctrl+C ends adb too, and maybe a moment earlier. *)
            (try Unix.sleepf 0.1 with Unix.Unix_error (Unix.EINTR, _, _) -> ());
            raise (End (if !stopped then Asked else Gone))
        | count -> count)
    | exception Unix.Unix_error (Unix.EINTR, _, _) -> go ()
  in
  go ()

(* A frame may come in many parts. *)
let read_whole ~stopped ~check source buffer =
  let rec go at = if at < Bytes.length buffer then go (at + read_some ~stopped ~check source buffer at (Bytes.length buffer - at)) in
  go 0

(* The first line, or what the device says instead of it, such as that it has no python3. *)
let read_heading ~stopped source =
  let byte = Bytes.create 1 and line = Buffer.create 80 in
  let rec go () =
    match read_some ~stopped ~check:ignore source byte 0 1 with
    | _ when Buffer.length line < 1000 && Bytes.get byte 0 <> '\n' ->
        Buffer.add_bytes line byte;
        go ()
    | _ -> ()
    | exception End Gone -> ()
  in
  go ();
  let text = String.trim (Buffer.contents line) in
  if String.starts_with ~prefix:heading text then parse_format (String.sub text (String.length heading) (String.length text - String.length heading))
  else if text = "" then Error "The device didn't send its screen. Check adb devices, and run the command again."
  else Error (Printf.sprintf "The device can't send its screen: %s" text)

(* Writes a picture to a program. One that has ended takes no more, and [check] says what that means. *)
let write_whole ~stopped into picture =
  let rec go at =
    if at < Bytes.length picture then
      (* Unix.write forgets how far it got when a signal comes. *)
      match Unix.single_write into picture at (Bytes.length picture - at) with
      | count -> go (at + count)
      | exception Unix.Unix_error (Unix.EINTR, _, _) -> if !stopped then raise (End Asked) else go at
      | exception Unix.Unix_error (Unix.EPIPE, _, _) -> ()
  in
  go 0

(* What the end of one of the programs means. A closed window has the status 0, and Ctrl+C reaches the programs too: ffplay
   ends with 123 then, and ffmpeg with 255 after it has saved the file. *)
let check sinks () =
  let look (child, into) =
    (not (has_ended child))
    ||
    match (child.name, child.status) with
    | "ffplay", Some (Unix.WEXITED (0 | 123)) | "ffmpeg", Some (Unix.WEXITED 255) -> raise (End Asked)
    | "ffplay", _ when List.length !sinks > 1 ->
        (* As without a screen, over SSH. *)
        Unix.close into;
        print_endline "ffplay can't show a window. The recording goes on. Press Ctrl+C to end.";
        false
    | name, _ -> raise (End (Failed (name ^ " ended with an error.")))
  in
  sinks := List.filter look !sinks

(* Closes what this command holds, and waits for the programs, so that none of them stays. The one on the device ends when nobody
   reads from it. *)
let clean_up ~adb ~source ~sinks ~stopped =
  Unix.close source;
  (try Unix.kill adb.pid Sys.sigterm with Unix.Unix_error _ -> ());
  finish adb ~patience:2.;
  List.iter
    (fun (child, into) ->
      Unix.close into;
      (* ffmpeg writes the end of the file. A window has nothing to save, and may be still opening. *)
      if child.name = "ffplay" && !stopped then (try Unix.kill child.pid Sys.sigterm with Unix.Unix_error _ -> ());
      finish child ~patience:(if child.name = "ffmpeg" then 20. else 3.))
    sinks

(* What became of the recording. *)
type recorded =
  | Saved
  | Nothing  (** No picture was written, and no file is left. *)
  | Left of string * string  (** Where what was written stays, and why it isn't at its place. *)

(* Shows and records until something ends it. Returns why, and what became of the recording. *)
let stream ~serial ~program ~path ~shows ~scale ~fps ~stopped =
  let from_adb, adb_out = Unix.pipe ~cloexec:true () in
  let command = Printf.sprintf "exec python3 -c %s %d" (Filename.quote program) fps in
  let adb =
    Fun.protect
      ~finally:(fun () -> Unix.close adb_out)
      (fun () ->
        let nothing = Unix.openfile Filename.null [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
        Fun.protect ~finally:(fun () -> Unix.close nothing) (fun () -> start [ "adb"; "-s"; serial; "exec-out"; command ] ~input:nothing ~output:adb_out))
  in
  let sinks = ref [] and made = ref None in
  let progress = Filename.temp_file "qubix-mirror-" ".txt" in
  Fun.protect ~finally:(fun () -> Files.remove progress) @@ fun () ->
  let ending =
    Fun.protect
      ~finally:(fun () -> clean_up ~adb ~source:from_adb ~sinks:!sinks ~stopped)
      (fun () ->
        try
          let format = match read_heading ~stopped from_adb with Ok format -> format | Error message -> raise (End (Failed message)) in
          let open_sink arguments ~output =
            let read, into = Unix.pipe ~cloexec:true () in
            let child = Fun.protect ~finally:(fun () -> Unix.close read) (fun () -> start arguments ~input:read ~output) in
            sinks := (child, into) :: !sinks
          in
          let record path =
            let file = match new_beside path with Ok file -> file | Error message -> raise (End (Failed message)) in
            made := Some file;
            let output = Unix.openfile progress [ Unix.O_WRONLY; Unix.O_CLOEXEC ] 0 in
            Fun.protect ~finally:(fun () -> Unix.close output) (fun () -> open_sink (recorder format ~scale ~fps file) ~output)
          in
          if shows then open_sink (window format ~scale ~fps) ~output:Unix.stderr;
          Option.iter record path;
          let recorded = match path with Some path -> Printf.sprintf " It is recorded to %s." path | None -> "" in
          if shows then Printf.printf "The screen of the device opens in a window.%s Close it or press Ctrl+C to end.\n%!" recorded
          else Printf.printf "Without ffplay there is no window.%s Press Ctrl+C to end.\n%!" recorded;
          let frame = Bytes.create (format.row * format.height) in
          while true do
            read_whole ~stopped ~check:(check sinks) from_adb frame;
            let picture = picture format frame in
            List.iter (fun (_, into) -> write_whole ~stopped into picture) !sinks
          done;
          Asked
        with End ending -> ending)
  in
  let recorded =
    match (path, !made) with
    | Some path, Some file -> (
        (* A file without a picture has a beginning and an end all the same, so its size says nothing. *)
        if pictures_in (Files.read progress) = 0 then begin
          Files.remove file;
          Nothing
        end
        else
          match List.find_map (fun (child, _) -> if child.name = "ffmpeg" then child.status else None) !sinks with
          | Some (Unix.WEXITED (0 | 255)) -> ( match publish file path with Ok () -> Saved | Error why -> Left (file, why))
          | _ -> Left (file, "ffmpeg didn't finish it"))
    | _ -> Nothing
  in
  (ending, recorded)

(* The signals that end the command. They only leave a note, so that the recording gets its end and no program stays. *)
let until_stopped act =
  let stopped = ref false in
  let signals = Sys.sigint :: Sys.sigterm :: (if Sys.win32 then [] else [ Sys.sighup ]) in
  let before = List.map (fun signal -> (signal, Sys.signal signal (Sys.Signal_handle (fun _ -> stopped := true)))) signals in
  Fun.protect ~finally:(fun () -> List.iter (fun (signal, behaviour) -> Sys.set_signal signal behaviour) before) (fun () -> act stopped)

let run ?(program = program) ~cwd ~record ~scale ~fps () =
  let* path = match record with None -> Ok None | Some name -> Result.map Option.some (recording ~cwd name) in
  let* () = match missing ~records:(path <> None) ~has:is_on_path with Some message -> Error message | None -> Ok () in
  let* serial = Device.connected () in
  let shows = is_on_path "ffplay" in
  let ending, recorded = until_stopped (fun stopped -> stream ~serial ~program ~path ~shows ~scale ~fps ~stopped) in
  let about_file =
    match (path, recorded) with
    | Some path, Saved -> Some (Printf.sprintf "Saved %s." path)
    | Some path, Left (file, why) -> Some (Printf.sprintf "The recording isn't in %s, as %s. What was recorded is in %s." path why file)
    | Some _, Nothing -> Some "Nothing was recorded: it ended before the first picture was in the video."
    | None, _ -> None
  in
  let said sentences = String.concat " " (List.filter_map Fun.id sentences) in
  match ending with
  | Asked when recorded <> Saved && path <> None -> Error (said [ about_file ])
  | Asked -> Ok (said [ Some "The mirror has ended."; about_file ])
  | Gone -> Error (said [ Some "The device sends nothing any more. Check the cable and adb devices."; about_file ])
  | Failed message -> Error (said [ Some message; about_file ])
