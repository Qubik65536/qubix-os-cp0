// Three feedback sketches for the same short typing breaks in the launcher tour.
const flows = [
  [
    'Light the cube',
    'Correct letters light up the Qubix cube, one face at a time.',
    'Each exercise lights a new face. The cube echoes the lock screen and needs no sound. The changing faces give less detail about individual keys.',
  ],
  [
    'Pocket tune',
    'Turn the greeting into a melody. Play it back when you finish.',
    'Each key adds a note to a tiny step sequencer. You can follow the notes silently. Sound needs audio support and starts only when you enable it.',
  ],
  [
    'Robot mail',
    'Send a greeting to a tiny robot and get a reply.',
    'A local robot reads your first greeting, learns its initial and answers your last message. The character needs several poses. Nothing is sent or saved.',
  ],
]
const moments = [
  ['Opening · hi', 'hi', 'welcome', 'Say hi to Qubix'],
  ['Halfway · Q', 'Q', 'halfway', 'A capital Q'],
  ['Finale · Hi Qubix!', 'Hi Qubix!', 'finale', 'One last hello'],
]
const replies = [
  ['First face lit!', 'Two faces lit!', 'Cube complete!'],
  ['Two notes!', 'A high note!', 'Song complete!'],
  ['hi, human!', 'Call me Q.', 'Hi, friend!'],
]
function openTyping(d, beat) {
  d.browsing = false
  d.beat = beat
  d.letters = ''
  d.layer = ''
  visit(d, 'typing')
}
function afterTyping(d) {
  if (d.beat === 2) visit(d, 'end')
  else openStop(d, d.beat === 0 ? 0 : allStops.length / 2)
}
const nextLetter = (d) => moments[d.beat][1][d.letters.length]
function nextPress(d) {
  const c = nextLetter(d)
  if (!c) return 'Enter'
  if (c === ' ') return 'Space'
  if (c === '!') return d.layer === 'Sym' ? '1' : 'Sym'
  if (/[A-Z]/.test(c)) return d.layer === 'Shift' ? c.toLowerCase() : 'Shift'
  return c
}
const notes = [0, 2, 4, 7, 9, 7, 4, 2, 12]
let audio
function playNote(index, delay = 0) {
  if (!window.AudioContext) return
  audio ??= new AudioContext()
  if (audio.state === 'suspended') audio.resume()
  const oscillator = audio.createOscillator(),
    gain = audio.createGain()
  const at = audio.currentTime + delay
  oscillator.type = 'triangle'
  oscillator.frequency.value = 330 * Math.pow(2, notes[index] / 12)
  gain.gain.setValueAtTime(0, at)
  gain.gain.linearRampToValueAtTime(0.08, at + 0.008)
  gain.gain.exponentialRampToValueAtTime(0.0001, at + 0.16)
  oscillator.connect(gain).connect(audio.destination)
  oscillator.start(at)
  oscillator.stop(at + 0.17)
}
function noteIndex(d, index) {
  return d.beat === 1 ? 8 : index
}
function typingKey(d, k) {
  if (k === 'Escape') {
    visit(d, 'end')
    return
  }
  if (k === 'Tab') return afterTyping(d)
  if (k === 'Backspace') {
    if (!d.layer) d.letters = d.letters.slice(0, -1)
    d.layer = ''
    return
  }
  const target = nextLetter(d)
  if (!target) {
    if (k === 'Enter') afterTyping(d)
    return
  }
  if (k === 'Shift' || k === 'Sym') {
    d.layer = d.layer === k ? '' : k
    return
  }
  if (k === 'Enter') {
    d.error = 'Type the lit key first'
    return
  }
  if (k === 'Space') k = ' '
  if (k.length !== 1) return
  if (d.layer === 'Shift') k = k.toUpperCase()
  if (d.layer === 'Sym') k = k === '1' ? '!' : ''
  d.layer = ''
  if (k !== target) {
    d.error = 'Try ' + nextPress(d) + ' again'
    return
  }
  if (d.flow === 1 && d.music && d.sounds) playNote(noteIndex(d, d.letters.length))
  d.letters += k
}
function spark(x, y, size, c) {
  rect(x - size, y, size * 2 + 1, 1, c)
  rect(x, y - size, 1, size * 2 + 1, c)
}
function cube(d, progress) {
  // Each face has nine stickers, one per character of the final greeting.
  const faces = [
    [
      [250, 32],
      [15, 8],
      [-15, 8],
    ],
    [
      [205, 56],
      [15, 8],
      [0, 17],
    ],
    [
      [250, 80],
      [15, -8],
      [0, 17],
    ],
  ]
  faces.forEach(([[x, y], [ax, ay], [bx, by]], face) => {
    for (let j = 0; j < 3; j++)
      for (let i = 0; i < 3; i++) {
        const lit = face < d.beat || (face === d.beat && 3 * j + i < Math.floor(progress * 9))
        const color = lit ? [name, accent, icon][face] : face === d.beat ? main : tile
        ctx.beginPath()
        for (const [u, v] of [
          [0, 0],
          [1, 0],
          [1, 1],
          [0, 1],
        ]) {
          const a = i + 0.07 + u * 0.86,
            b = j + 0.07 + v * 0.86
          ctx.lineTo(x + ax * a + bx * b, y + ay * a + by * b)
        }
        ctx.closePath()
        ctx.fillStyle = color
        ctx.fill()
      }
  })
  spark(211, 36, 3, accent)
  spark(288, 119, progress === 1 ? 5 : 2, icon)
  if (progress === 1) {
    spark(290, 34, 4, accent)
    spark(211, 121, 3, name)
  }
}
function sequencer(d) {
  for (let i = 0; i < 9; i++) {
    const x = 193 + 13 * i
    const used = i < d.letters.length
    const pitch = d.beat === 1 && i === 0 ? 12 : notes[i]
    for (let j = 0; j < 7; j++) rect(x, 37 + 10 * j, 10, 8, tile)
    rect(x, 97 - 10 * Math.round(pitch / 2), 10, 8, used ? accent : main)
    rect(x, 110, 10, 16, used ? name : icon)
    if ([0, 1, 3, 4, 5, 7].includes(i)) rect(x + 9, 110, 5, 9, bg)
  }
}
function robot(d, progress) {
  const happy = progress === 1
  const lift = happy ? -5 : 0
  ctx.save()
  ctx.translate(246, 75 + lift)
  rect(-2, -38, 4, 15, icon)
  rect(-6, -42, 12, 10, happy ? accent : main)
  rect(-45, -10, 90, 22, main)
  rect(-37, -25, 74, 52, name)
  rect(-31, -19, 62, 39, bg)
  for (const x of [-16, 16]) {
    if (happy) {
      rect(x - 7, -4, 14, 4, accent)
      rect(x - 7, 0, 4, 4, accent)
      rect(x + 3, 0, 4, 4, accent)
    } else rect(x - 6 + Math.round(progress * 5), -9, 8, 12, accent)
  }
  rect(-5, 9, 10, 3, icon)
  if (happy) {
    rect(-8, 6, 3, 3, icon)
    rect(5, 6, 3, 3, icon)
  }
  rect(-23, 30, 46, 20, main)
  rect(-37, 35, 11, 10, icon)
  rect(26, 35, 11, 10, icon)
  rect(-17, 32, 34, 20, name)
  for (let j = 0; j < 8; j++) {
    rect(-17 + j * 2, 32 + j, 3, 2, main)
    rect(14 - j * 2, 32 + j, 3, 2, main)
  }
  if (happy) {
    spark(49, -23, 5, accent)
    spark(-50, 23, 3, name)
  }
  ctx.restore()
}
function typingScreen(d) {
  const [, target, title, hint] = moments[d.beat]
  const goal = nextLetter(d),
    progress = d.letters.length / target.length
  bars('qubix / ' + title, goal ? 'bksp|undo|tab|skip|esc|end' : 'ent|next|bksp|undo|esc|end')
  meter(22, d.beat + Number(!goal), 3)
  text(10, 36, goal ? hint : replies[d.flow][d.beat], accent)
  const prompt = target
  for (let i = 0; i < prompt.length; i++) {
    const x = 10 + 18 * i,
      focus = i === d.letters.length
    const fg = box(x, 60, 16, 26, focus)
    const ink = i < d.letters.length ? accent : focus ? fg : txt
    if (prompt[i] === ' ') {
      rect(x + 3, 75, 10, 1, ink)
      rect(x + 3, 72, 1, 3, ink)
      rect(x + 12, 72, 1, 3, ink)
    } else text(x + 4, 67, prompt[i], ink)
  }
  let help = 'Next   ' + nextPress(d)
  if (d.layer) help = d.layer + ' + ' + nextPress(d)
  else if (goal === '!') help = 'Sym then 1'
  else if (goal && /[A-Z]/.test(goal)) help = 'Shift + ' + goal
  text(10, 99, d.error || (!goal ? 'Enter to continue' : help), d.error ? accent : name)
  text(10, 130, ['01   Welcome', '02   Halfway', '03   Finale'][d.beat], txt)
  ;[cube, sequencer, robot][d.flow](d, progress)
}
function typingControls(d, press, info) {
  const goal = nextPress(d)
  const instructions = [
    'Type hi to say hello. Both the keyboard and the buttons below work.',
    'Hold Shift and press Q, or tap Shift and then Q on the preview.',
    'Type Hi Qubix! Use Shift for H and Q, Space for the gap and Sym then 1 for the exclamation mark.',
  ]
  info(
    nextLetter(d)
      ? instructions[d.beat]
      : 'Press Enter to ' +
          ['start the walkthrough.', 'continue the walkthrough.', 'see the tour summary.'][d.beat],
  )
  const keys = ['Shift', 'Sym', '1', 'Space', 'Backspace']
  for (const k of new Set([goal, ...keys])) button('pad', k, () => act(d, k), k === goal)
  if (d.flow === 1 && d.sounds && window.AudioContext) {
    button('actions', d.music ? 'Mute notes' : 'Enable notes', () => {
      d.music = !d.music
      if (d.music) playNote(0)
    })
    if (d.music && d.letters.length)
      button('actions', 'Replay', () =>
        Array.from(d.letters).forEach((_, i) => playNote(noteIndex(d, i), 0.19 * i)),
      )
  }
  button('actions', 'Try again', () => openTyping(d, d.beat))
  press('Skip exercise', 'Tab')
  press('All topics', 'explore')
  press('End tour', 'Escape')
}
