(* What stands after a command: its options and the arguments themselves. Each mistake gets one sentence. *)

type t = { flags : string list; values : (string * string) list; rest : string list }

(* Takes the options out of what stands after [command]: [flags] stand alone, such as --device, and [valued] have a value
   after them. A single - is a key of ./qubix key, not an option. *)
let parse ~command ?(flags = []) ?(valued = []) arguments =
  let is_option text = String.length text > 2 && String.starts_with ~prefix:"--" text in
  let rec go found = function
    | [] -> Ok { flags = found.flags; values = found.values; rest = List.rev found.rest }
    | option :: rest when List.mem option flags -> go { found with flags = option :: found.flags } rest
    | option :: value :: rest when List.mem option valued && not (is_option value) ->
        go { found with values = (option, value) :: found.values } rest
    | option :: _ when List.mem option valued -> Error (Printf.sprintf "%s needs a value after it." option)
    | option :: _ when is_option option -> Error (Printf.sprintf "./qubix %s has no option %s." command option)
    | argument :: rest -> go { found with rest = argument :: found.rest } rest
  in
  go { flags = []; values = []; rest = [] } arguments

(* The whole number after [option], from 1 to [most], or [default] without one. *)
let number found option ~default ~most ~example =
  match List.assoc_opt option found.values with
  | None -> Ok default
  | Some text -> (
      let is_digits = text <> "" && String.for_all (fun digit -> digit >= '0' && digit <= '9') text in
      match if is_digits then int_of_string_opt text else None with
      | Some number when number >= 1 && number <= most -> Ok number
      | _ -> Error (Printf.sprintf "%s needs a whole number from 1 to %d, such as %s %d." option most option example))

(* The value of --fuzz, or 0 without one. *)
let fuzz found = number found "--fuzz" ~default:0 ~most:10_000 ~example:100

(* The demos of --only, or none without it. *)
let only found =
  match List.assoc_opt "--only" found.values with
  | None -> Ok []
  | Some text ->
      let names = List.map String.trim (String.split_on_char ',' text) in
      if List.mem "" names then Error "--only needs the names of demos, such as --only Slider,Tabs." else Ok names
