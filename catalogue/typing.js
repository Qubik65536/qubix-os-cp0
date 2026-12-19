// Three typing breaks light the faces of the Qubix cube.
const moments = [
  ['Opening · hi', 'hi', 'welcome', 'Say hi to Qubix'],
  ['Halfway · Q', 'Q', 'halfway', 'A capital Q'],
  ['Finale · Hi Qubix!', 'Hi Qubix!', 'finale', 'One last hello'],
]
const replies = ['First face lit!', 'Two faces lit!', 'Cube complete!']
function openTyping(d, beat) {
  d.browsing = false
  d.beat = beat
  d.letters = ''
  d.layer = ''
  visit(d, 'typing')
}
function afterTyping(d) {
  if (d.beat === 2) return visit(d, 'end')
  if (d.beat === 1) return openStop(d, allStops.length / 2)
  // Teach only what setup needs now. Home offers the tour afterwards.
  d.offer = true
  openGuide(d, [0, essentials], 'setup')
}
function skipWelcome(d) {
  d.offer = true
  d.returnTo = 'setup'
  returnFromExtra(d)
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
function typingKey(d, k) {
  if (k === 'Escape') {
    if (d.beat === 0) return skipWelcome(d)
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
function typingScreen(d) {
  const [, target, title, hint] = moments[d.beat]
  const goal = nextLetter(d),
    progress = d.letters.length / target.length
  const leave = d.beat ? 'end' : personal(d) ? 'home' : 'setup'
  bars('qubix / ' + title, goal ? 'bksp|undo|tab|skip|esc|' + leave : 'ent|next|bksp|undo|esc|' + leave)
  meter(22, d.beat + Number(!goal), 3)
  text(10, 36, goal ? hint : replies[d.beat], accent)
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
  text(
    10,
    99,
    d.error || (!goal ? (d.beat === 0 ? 'Enter for keyboard guide' : 'Enter to continue') : help),
    d.error ? accent : name,
  )
  text(10, 130, ['01   Welcome', '02   Halfway', '03   Finale'][d.beat], txt)
  cube(d, progress)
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
          ['open the keyboard guide.', 'continue the walkthrough.', 'see the tour summary.'][d.beat],
  )
  const keys = ['Shift', 'Sym', '1', 'Space', 'Backspace']
  for (const k of new Set([goal, ...keys])) button('pad', k, () => act(d, k), k === goal)
  button('actions', 'Try again', () => openTyping(d, d.beat))
  press('Skip exercise', 'Tab')
  press('All topics', 'explore')
  press(d.beat ? 'End tour' : 'Skip to ' + (personal(d) ? 'Home' : 'OS setup'), 'Escape')
}
