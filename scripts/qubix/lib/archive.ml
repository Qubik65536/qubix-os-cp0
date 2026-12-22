(* The archives that ./qubix writes: tar for the Store and ar for a Debian package, and SHA-256 checksums. *)

(* SHA-256, which OCaml's own library doesn't have. *)
let sha256 text =
  let mask = 0xffffffff in
  let constants =
    [|
      0x428a2f98; 0x71374491; 0xb5c0fbcf; 0xe9b5dba5; 0x3956c25b; 0x59f111f1; 0x923f82a4; 0xab1c5ed5;
      0xd807aa98; 0x12835b01; 0x243185be; 0x550c7dc3; 0x72be5d74; 0x80deb1fe; 0x9bdc06a7; 0xc19bf174;
      0xe49b69c1; 0xefbe4786; 0x0fc19dc6; 0x240ca1cc; 0x2de92c6f; 0x4a7484aa; 0x5cb0a9dc; 0x76f988da;
      0x983e5152; 0xa831c66d; 0xb00327c8; 0xbf597fc7; 0xc6e00bf3; 0xd5a79147; 0x06ca6351; 0x14292967;
      0x27b70a85; 0x2e1b2138; 0x4d2c6dfc; 0x53380d13; 0x650a7354; 0x766a0abb; 0x81c2c92e; 0x92722c85;
      0xa2bfe8a1; 0xa81a664b; 0xc24b8b70; 0xc76c51a3; 0xd192e819; 0xd6990624; 0xf40e3585; 0x106aa070;
      0x19a4c116; 0x1e376c08; 0x2748774c; 0x34b0bcb5; 0x391c0cb3; 0x4ed8aa4a; 0x5b9cca4f; 0x682e6ff3;
      0x748f82ee; 0x78a5636f; 0x84c87814; 0x8cc70208; 0x90befffa; 0xa4506ceb; 0xbef9a3f7; 0xc67178f2;
    |]
  in
  let state = [| 0x6a09e667; 0xbb67ae85; 0x3c6ef372; 0xa54ff53a; 0x510e527f; 0x9b05688c; 0x1f83d9ab; 0x5be0cd19 |] in
  let length = String.length text in
  let padded = Bytes.make ((length + 9 + 63) / 64 * 64) '\000' in
  Bytes.blit_string text 0 padded 0 length;
  Bytes.set padded length '\x80';
  Bytes.set_int64_be padded (Bytes.length padded - 8) (Int64.of_int (length * 8));
  let rotated value by = ((value lsr by) lor (value lsl (32 - by))) land mask in
  for block = 0 to (Bytes.length padded / 64) - 1 do
    let words = Array.make 64 0 in
    for i = 0 to 63 do
      words.(i) <-
        (if i < 16 then Int32.to_int (Bytes.get_int32_be padded ((block * 64) + (i * 4))) land mask
         else
           let a = words.(i - 15) and b = words.(i - 2) in
           let low = rotated a 7 lxor rotated a 18 lxor (a lsr 3) and high = rotated b 17 lxor rotated b 19 lxor (b lsr 10) in
           (words.(i - 16) + low + words.(i - 7) + high) land mask)
    done;
    let now = Array.copy state in
    for i = 0 to 63 do
      let a = now.(0) and e = now.(4) in
      let choice = (e land now.(5)) lxor (lnot e land mask land now.(6)) in
      let first = now.(7) + (rotated e 6 lxor rotated e 11 lxor rotated e 25) + choice + constants.(i) + words.(i) in
      let majority = (a land now.(1)) lxor (a land now.(2)) lxor (now.(1) land now.(2)) in
      let second = (rotated a 2 lxor rotated a 13 lxor rotated a 22) + majority in
      Array.blit now 0 now 1 7;
      now.(4) <- (now.(4) + first) land mask;
      now.(0) <- (first + second) land mask
    done;
    Array.iteri (fun i value -> state.(i) <- (state.(i) + value) land mask) now
  done;
  String.concat "" (Array.to_list (Array.map (Printf.sprintf "%08x") state))

type entry = Folder of string | File of string * string * int | Link of string * string

(* One entry of a tar archive (ustar). It belongs to root and has no time, so that the same files give the same
   archive. *)
let tar_entry entry =
  let name, data, mode, kind, target =
    match entry with
    | Folder name -> (name ^ "/", "", 0o755, "5", "")
    | File (name, data, mode) -> (name, data, mode, "0", "")
    | Link (name, target) -> (name, "", 0o777, "2", target)
  in
  let header = Bytes.make 512 '\000' in
  let put at text = Bytes.blit_string text 0 header at (String.length text) in
  let size = String.length data in
  put 0 name;
  put 100 (Printf.sprintf "%07o" mode);
  put 108 "0000000";
  put 116 "0000000";
  put 124 (Printf.sprintf "%011o" size);
  put 136 "00000000000";
  put 148 "        ";
  put 156 kind;
  put 157 target;
  put 257 "ustar";
  put 263 "00";
  let sum = Bytes.fold_left (fun sum character -> sum + Char.code character) 0 header in
  put 148 (Printf.sprintf "%06o\000 " sum);
  Bytes.to_string header ^ data ^ String.make (-size land 511) '\000'

let tar entries = String.concat "" (List.map tar_entry entries) ^ String.make 1024 '\000'

(* An ar archive of (name, data), as a Debian package is one. *)
let ar members =
  let member (name, data) =
    let size = String.length data in
    Printf.sprintf "%-16s%-12d%-6d%-6d%-8s%-10d`\n" name 0 0 0 "100644" size ^ data ^ if size land 1 = 1 then "\n" else ""
  in
  "!<arch>\n" ^ String.concat "" (List.map member members)
