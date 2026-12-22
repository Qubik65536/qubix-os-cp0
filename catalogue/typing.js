// Three typing breaks light the faces of the Qubix cube.
const moments = [
  ['Opening · hi', 'hi', 'Welcome', 'Say hi to Qubix.'],
  ['Halfway · Q', 'Q', 'Halfway', 'Type a capital Q.'],
  ['Finale · Hi Qubix!', 'Hi Qubix!', 'Finale', 'Say one last hello.'],
]
const replies = ['The first face is lit!', 'Two faces are lit!', 'The cube is complete!']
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
    d.error = 'Type the lit key first.'
    return
  }
  if (k === 'Space') k = ' '
  if (k.length !== 1) return
  if (d.layer === 'Shift') k = k.toUpperCase()
  if (d.layer === 'Sym') k = k === '1' ? '!' : ''
  d.layer = ''
  if (k !== target) {
    d.error = 'Try ' + nextPress(d) + ' again.'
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
// Letters twice the size of the system font, as the large font of the kit draws them.
function big(x, y, s, c) {
  ctx.save()
  ctx.translate(x, y)
  ctx.scale(2, 2)
  text(0, 0, s, c)
  ctx.restore()
}
function corners(x, y, w, h, arm, c) {
  for (const i of [0, 1])
    for (const j of [0, 1]) {
      rect(x + i * (w - arm), y + j * (h - 1), arm, 1, c)
      rect(x + i * (w - 1), y + j * (h - arm), 1, arm, c)
    }
}
// A colour between two theme colours, such as the dimmed letters still to come.
function mix(under, over, amount) {
  const channel = (c, i) => parseInt(c.slice(1 + 2 * i, 3 + 2 * i), 16)
  const parts = [0, 1, 2].map((i) => Math.round(channel(under, i) + (channel(over, i) - channel(under, i)) * amount))
  return 'rgb(' + parts.join(',') + ')'
}
// The prompt of the guide, centred on cx: "$ " and the line, typed letters in the name colour,
// the next under a block cursor and the rest dimmed. A long line scrolls to keep the cursor.
function promptField(cx, y, line, typed, cursor, maxWidth = 312) {
  const cap = font[7] / 4,
    span = Math.max(cursor, 1),
    cells = Math.max(line.length, typed + span),
    w = Math.min(maxWidth, 52 + 16 * cells),
    x = Math.round(cx - w / 2),
    top = y + 8,
    left = x + 42
  corners(x, y, w, 2 * cap + 16, 6, main)
  big(x + 10, top, '$ ', accent)
  const columns = Math.floor((x + w - 10 - left) / 16),
    first = Math.max(0, typed + span - columns)
  for (let i = first; i < Math.min(cells, first + columns); i++) {
    const at = left + 16 * (i - first),
      under = i >= typed && i < typed + span
    if (under) rect(at + 1, top - 3, 15, 2 * cap + 6, accent)
    if (i < line.length) big(at, top, line[i], under ? bg : i < typed ? name : mix(bg, txt, 0.38))
  }
}
function typingScreen(d) {
  const [, target, title, hint] = moments[d.beat]
  const goal = nextLetter(d),
    progress = d.letters.length / target.length
  const leave = d.beat ? 'End' : personal(d) ? 'Home' : 'Setup'
  bars('Qubix / ' + title, goal ? 'Bksp|Undo|Tab|Skip|Esc|' + leave : 'Ent|Next|Bksp|Undo|Esc|' + leave)
  meter(22, d.beat + Number(!goal), 3)
  // The left part of the content, beside the cube.
  const middle = 110,
    heading = goal ? hint : replies[d.beat]
  text(middle - heading.length * 4, 47, heading, accent)
  promptField(middle, 62, target, d.letters.length, goal ? 1 : 0, 212)
  let help = 'Next: ' + nextPress(d)
  if (d.layer) help = d.layer + ' + ' + nextPress(d)
  else if (goal === '!') help = 'Press Sym, then 1.'
  else if (goal && /[A-Z]/.test(goal)) help = 'Shift + ' + goal
  centered(
    113,
    d.error || (!goal ? (d.beat === 0 ? 'Enter opens the keyboard guide.' : 'Press Enter to continue.') : help),
    d.error ? accent : name,
  )
  centered(129, ['01 Welcome', '02 Halfway', '03 Finale'][d.beat], txt)
  // Smaller and further right, so that the prompt and the lines under it have room.
  ctx.save()
  ctx.translate(262, 70)
  ctx.scale(0.8, 0.8)
  ctx.translate(-250, -82)
  cube(d, progress)
  ctx.restore()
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
  button('actions', 'Try Again', () => openTyping(d, d.beat))
  press('Skip Exercise', 'Tab')
  press('All Topics', 'explore')
  press(d.beat ? 'End Tour' : 'Skip to ' + (personal(d) ? 'Home' : 'OS Setup'), 'Escape')
}
