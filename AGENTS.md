# Rules for AI agents

1. Read [docs/design.md](docs/design.md) and [docs/plan.md](docs/plan.md) first. They
   are the memory of the project, not the chat.
2. **"continue"** means: do the step under "Now" in the plan.
3. Build only what is decided. If something is open, explain the options in plain
   words, recommend one, and ask. One question at a time. Show a picture when it is
   about looks.
4. When a step is done: tests pass, documents match, say what was tested and what
   wasn't, and name three things to try. Then move the plan on and stop.

## Writing

- Short, clear sentences. Use the standard technical terms, and explain one briefly where it
  first appears. Never invent a word for something that has a name.
- Each source file starts with a line saying what it is for. Comments say why, not
  what.
- Order code by need: helpers first, the things that use them after, `main` last.
- Keep it small. No new document, tool or dependency without a reason.
- Lead with what it is and what works today. Keep built and planned apart, and say where
  something was tested.
- Show it. Images of screens come from `zig build snapshots`, those of the emulator from
  `cargo run --example documentation_images`; an image of something that
  isn't built says that it is a sketch.
- When a step changes how things work, update [docs/how-it-works.md](docs/how-it-works.md).

## Code

- The system is Zig, the emulator is Rust, scripts are OCaml (then Python, then sh).
- Before you commit: `zig fmt`, `zig build test`, `zig build`, and in `emulator/`
  `cargo fmt`, `cargo clippy --all-targets -- -D warnings` and `cargo test`.
- Never use a literal colour in an app. Use a colour role of the theme.
- Copy code, fonts or art only if the licence allows it, and list it in the README.
- A fact about the hardware goes into [docs/device.md](docs/device.md), marked as
  official, checked or to check.

## Git

- Work on `main`. Commit and push each finished step.
- Messages look like `feat(home): add pages`. Types: feat, fix, docs, test, build,
  refactor.
- Stage files by name, never everything at once.
- This repo is public. No passwords, addresses, hosts or private names, in files or in
  pictures.
