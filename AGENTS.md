# Rules for AI Agents

1. Read the [Design Principles](docs/3-changing-qubix-os/2-design-principles.md) and the [Plan](docs/3-changing-qubix-os/7-plan.md) first, and the page of the part that
   you change. [Changing Qubix OS](docs/3-changing-qubix-os/README.md) lists all pages. They are the memory of the project, not the chat.
2. **"continue"** means that you do the step under "Now" in the plan.
3. Build only what is decided. Use the [Design Round](#design-round) for open choices.
4. A step is done when the tests pass and the documents match. Say what was tested and what
   wasn't, and name **everything** that the user should try. Tests that need the device turned off, ADB
   disconnected or extra hardware go into the [Hardware Tests](docs/3-changing-qubix-os/6-hardware-tests.md) instead.
   Then move the plan on and stop.

## Design Round

The agent proposes options. The user chooses or gives feedback. Take one decision at a time.

- Explain what each option does, how someone would use it, its benefits, its drawbacks
  and what it would take to build. Use the same example to compare the options.
  Link relevant references in the chat. Recommend one option and explain why.
  Keep project names and comparisons in chat. Record the chosen Qubix behaviour in
  the docs. Keep technical sources and licence credits where they belong.
- Preview every option before asking. For screens and interactions, provide a working
  interactive comparison and show a picture. Label unbuilt designs as sketches.
  For other choices, show a concrete example such as a command and its output.
- Put the previews and explanations together in the main reply so they remain visible.
  Use the CLI selector when available and allow free-form feedback.
- Wait for the user's choice. Revise the previews in response to feedback and ask again
  if the choice is still open. Record agreed decisions in the design and plan.
  During a design-only session, present the next topic in the same reply after
  recording a choice. Pause for the next decision. Keep implementation separate.

## Writing

- Write short, clear sentences. Use the standard technical terms, and explain one briefly where it
  first appears. Never invent a word for something that has a name. The parts of Qubix OS have
  their names in the [Glossary](docs/glossary.md). [Writing Documents](docs/3-changing-qubix-os/8-writing-documents.md) says how a page is written.
- **Every text is either a full sentence, with a capital and a period, or a name in Title Case.** This holds for
  documents, headings, tables, lists, commit reports, and the texts on the screen.
- Each source file starts with a line saying what it is for. Comments say why, not
  what.
- Order code by need: helpers first, the things that use them after, `main` last.
- Keep it small. Add no new document, tool or dependency without a reason.
- Lead with what it is and what works today. Keep built and planned apart, and say where
  something was tested.
- Show it. Images of screens come from `zig build snapshots`, and those of the emulator from
  `cargo run --example documentation_images`. An image of something that
  isn't built says that it is a sketch.
- When a step changes how something works, update its pages in `docs/1-using-qubix-os` and `docs/3-changing-qubix-os`, and in `docs/2-making-apps` if apps see it.

## Code

- The system is Zig, the emulator is Rust, and scripts are OCaml (then Python, then sh).
- Before you commit, run `zig fmt`, `zig build test`, `zig build`, and in `emulator/`
  `cargo fmt`, `cargo clippy --all-targets -- -D warnings` and `cargo test`. Also run
  `zig build test` in each folder of `templates/` and of `templates/starter/`, and `dune test`
  in `scripts/qubix`.
- Never use a literal colour in an app. Use a colour role of the theme.
- Copy code, fonts or art only if the licence allows it, and list it in the README.
- A fact about the hardware goes into [Hardware](docs/3-changing-qubix-os/5-hardware.md), marked as
  official, checked or to check.

## Git

- Work on `main`. Commit and push each finished step.
- Messages look like `feat(home): add pages`. The types are feat, fix, docs, test, build and
  refactor.
- Stage files by name, never everything at once.
- This repo is public. Put no passwords, addresses, hosts or private names in files or in
  pictures.
