(* What a new Zig app changes in its build.zig.zon. *)

(* CRC-32, as Zig checks the fingerprint of a package against its name. *)
let crc32 text =
  let table =
    Array.init 256 (fun n ->
        let c = ref n in
        for _ = 1 to 8 do
          c := if !c land 1 = 1 then 0xEDB88320 lxor (!c lsr 1) else !c lsr 1
        done;
        !c)
  in
  let c = ref 0xFFFFFFFF in
  String.iter (fun ch -> c := table.((!c lxor Char.code ch) land 0xFF) lxor (!c lsr 8)) text;
  !c lxor 0xFFFFFFFF

(* A random id in the low half and the checksum of the name in the high half. *)
let fingerprint name =
  let id = 1 + Random.full_int 0xFFFFFFFE in
  Printf.sprintf "0x%08x%08x" (crc32 name) id

(* The number of spaces at the start of a line. *)
let leading text =
  let n = ref 0 in
  while !n < String.length text && text.[!n] = ' ' do incr n done;
  !n

(* Rewrites the name, the fingerprint and the path to the kit. Fails if the template changed. *)
let manifest ~name ~kit text =
  let changed = ref [] in
  let line text =
    let trimmed = String.trim text in
    let indent = String.sub text 0 (leading text) in
    let starts prefix = String.starts_with ~prefix trimmed in
    let replace key value =
      changed := key :: !changed;
      indent ^ value
    in
    if starts ".name = ." then replace "name" (Printf.sprintf ".name = .%s," name)
    else if starts ".fingerprint = " then
      replace "fingerprint" (Printf.sprintf ".fingerprint = %s, // made from the name above, as Zig expects" (fingerprint name))
    else if starts ".kit = .{ .path = " then replace "kit" (Printf.sprintf ".kit = .{ .path = %S }," kit)
    else text
  in
  let result = String.split_on_char '\n' text |> List.map line |> String.concat "\n" in
  if List.sort compare !changed = [ "fingerprint"; "kit"; "name" ] then Ok result
  else Error "the template's build.zig.zon has changed: update scripts/qubix/lib/zig.ml"
