// Keyboard-first component sketches. Labels and example paths describe proposals.
const families = ['Actions', 'Fields', 'Navigation', 'Feedback', 'Views', 'Data']
const examples = [
  [
    'Button',
    'Save draft',
    'Enter saves or toggles Pin.',
    'Toggle',
    'Busy ignores Enter. Pin stays pressed.',
    'Editor / save a file',
  ],
  [
    'Toggle',
    'Pin track',
    'Enter changes the pressed state.',
    'Compact',
    'Keep the pressed state visible.',
    'Player / pin a track',
  ],
  [
    'Checkbox',
    'Include labels',
    'Enter checks or clears the box.',
    'Mixed',
    'Mixed means only some rows are on.',
    'Files / select several rows',
  ],
  [
    'Switch',
    'Mute sound',
    'Enter switches sound on or off.',
    'Compact',
    'Show the current value in text too.',
    'Quick Controls / mute',
  ],
  [
    'Slider',
    'Volume',
    'Z/C adjusts by 10 percent.',
    'Fine',
    'Stop at 0 and 100. Fine steps use 1.',
    'Quick Controls / volume',
  ],
  [
    'Number input',
    'Copies',
    'Z/C changes the quantity.',
    'Step 5',
    'Keep the number within 1 to 99.',
    'Editor / copies',
  ],
  [
    'Radio',
    'Angle unit',
    'Z/C selects exactly one choice.',
    'Two choices',
    'A new choice clears the old one.',
    'Calculator / angle unit',
  ],
  [
    'Select',
    'Theme',
    'Enter opens. Z/C moves. Enter saves.',
    'Short names',
    'Esc cancels an uncommitted change.',
    'Settings / theme',
  ],
  [
    'Tabs',
    'Documents',
    'Ctrl+Tab switches documents.',
    'Modified',
    'An asterisk marks a modified tab.',
    'Editor / switch documents',
  ],
  [
    'Menu',
    'File actions',
    'Z/C moves. Enter picks an action.',
    'Compact',
    'The action applies to this item.',
    'Files / entry actions',
  ],
  [
    'Accordion',
    'Audio settings',
    'Enter expands the section.',
    'Details',
    'Collapse without losing the summary.',
    'Settings / show more',
  ],
  [
    'Command',
    'Find a command',
    'Z/C moves. Enter runs a sample.',
    'No matches',
    'Show a recovery hint for no results.',
    'Home / quick action',
  ],
  [
    'Alert',
    'Storage',
    'Enter dismisses the alert.',
    'Error',
    'Describe the action needed to retry.',
    'Editor / write failure',
  ],
  [
    'Progress',
    'Copy file',
    'C advances. Z goes back.',
    'Paused',
    'Keep the known value during a pause.',
    'Files / copy progress',
  ],
  [
    'Spinner',
    'Loading',
    'Enter starts or stops the job.',
    'Retry',
    'Stop the animation when idle.',
    'Store / refreshing',
  ],
  [
    'Notification',
    'Incoming message',
    'Enter dismisses the notice.',
    'Long text',
    'Preserve focus and shorten long text.',
    'Radio / incoming text',
  ],
  [
    'Dialog',
    'Discard edits?',
    'Z/C stays inside. Enter confirms.',
    'Three keys',
    'Cancel keeps edits. Focus stays here.',
    'Editor / unsaved changes',
  ],
  [
    'Sheet',
    'Track details',
    'Enter opens or closes details.',
    'Expanded',
    'Keep a strip of the parent visible.',
    'Player / track details',
  ],
  [
    'Popover',
    'Key help',
    'Enter shows help for the focus.',
    'Extended',
    'Close the hint before leaving the page.',
    'Settings / explain a key',
  ],
  [
    'Focus trap',
    'Confirm change',
    'Z/C cycles within the prompt.',
    'Three actions',
    'Esc returns focus to the opener.',
    'Settings / confirm a change',
  ],
  [
    'Table',
    'Track levels',
    'Z/C selects a row.',
    'By peak',
    'Keep the columns aligned when sorted.',
    'Tracker / audio levels',
  ],
  [
    'Tree',
    'Project',
    'Enter expands the folder.',
    'Empty folder',
    'Show an empty folder explicitly.',
    'Files / browse a folder',
  ],
  [
    'Chart',
    'Signal history',
    'Z/C moves the sample cursor.',
    'Line',
    'Give the value for the selected point.',
    'Network / signal level',
  ],
  [
    'Virtual list',
    'Event log',
    'Z/C selects a row.',
    'Jump 100',
    'Draw only the visible rows.',
    'Runtime / event list',
  ],
]
const shortName = (i) => examples[i][0].toLowerCase().replaceAll(' ', '_')
const initWidget = (i) => ({
  i,
  level: 0,
  value: [0, 0, 0, 0, 70, 1, 0, 0, 0, 0, 0, 0, 1, 60, 0, 1, 0, 0, 0, 0, 0, 0, 2, 0][i] ?? more[i - 24][6],
  opened: false,
  choice: 0,
  help: false,
  result: '',
  events: 0,
})
function widgetAct(w, k) {
  if (w.help) {
    if (k === 'guide' || k === 'escape') w.help = false
    return
  }
  if (k === 'escape') {
    if (w.opened) {
      w.opened = false
      w.result = 'Cancelled'
      return
    }
    return 'back'
  }
  if (k === 'guide') {
    w.help = true
    return
  }
  if (['up', 'down'].includes(k)) {
    w.level = mod(w.level + (k === 'down' ? 1 : -1), w.i === 0 ? 4 : 3)
    w.result = ''
    w.opened = false
    if (w.i === 6 && w.level === 1) w.value = Math.min(1, w.value)
    if (w.i === 26 && w.level === 1) w.value = Math.min(w.value, 3)
    if (w.i === 31 && w.level === 1) w.value = Math.min(w.value, 1)
    if (w.i === 16 && w.level !== 1) w.value = Math.min(1, w.value)
    return
  }
  const i = w.i,
    a = w.level === 1,
    d = i === 8 ? Number(k === 'ctrl+tab') : k === 'right' ? 1 : k === 'left' ? -1 : 0,
    enter = k === 'enter'
  if (i === 0 && w.level === 3) return
  if (w.level === 2) {
    w.result = 'Disabled / no change'
    return
  }
  if (i === 0 && a) {
    if (enter) w.pin = !w.pin
    return
  }
  if (a && [11, 13].includes(i)) {
    w.result = ['Busy', 'No matches', 'Paused'][[0, 11, 13].indexOf(i)]
    return
  }
  if (!d && !enter) return
  const cycle = (n) => (w.value + d + n) % n
  const step = (amount, lo, hi) => Math.max(lo, Math.min(hi, w.value + amount * d))
  w.events++
  if (i >= 24) return extraAct(w, d, enter)
  if (i === 0 && enter) {
    w.value++
    w.result = 'Saved ' + w.value + ' time' + (w.value === 1 ? '' : 's')
  } else if ([1, 2, 3, 10, 12, 14, 15, 21].includes(i) && enter) {
    w.value = 1 - w.value
    w.result = ''
  } else if (i === 4) w.value = step(a ? 1 : 10, 0, 100)
  else if (i === 5) w.value = step(a ? 5 : 1, 1, 99)
  else if (i === 6) w.value = cycle(a ? 2 : 3)
  else if (i === 7) {
    if (enter) {
      if (!w.opened) w.choice = w.value
      else w.value = w.choice
      w.opened = !w.opened
      w.result = ''
    } else if (w.opened) w.choice = (w.choice + d + 2) % 2
  } else if ([8, 9, 11, 20].includes(i)) {
    w.value = cycle(3)
    w.result = ''
    if (enter && [9, 11].includes(i)) w.result = 'Selected ' + optionsFor(w)[w.value]
  } else if (i === 16 || i === 19) {
    if (w.result && enter) {
      w.result = ''
      w.value = 0
      return
    }
    w.value = cycle(a ? 3 : 2)
    if (enter) w.result = optionsFor(w)[w.value] + ' selected'
  } else if ([17, 18].includes(i) && enter) {
    w.opened = !w.opened
    w.result = ''
  } else if (i === 13) w.value = step(10, 0, 100)
  else if (i === 22) w.value = step(1, 0, 7)
  else if (i === 23) w.value = step(a ? 100 : 1, 0, 999)
}
function optionsFor(w) {
  const alt = w.level === 1
  return {
    6: alt ? ['Degrees', 'Radians'] : ['Degrees', 'Radians', 'Gradians'],
    7: alt ? ['Def', 'Org'] : ['Default', 'Orange'],
    8: ['main', 'notes' + (alt ? '*' : ''), 'log'],
    9: alt ? ['View', 'Edit', 'Move'] : ['Open file', 'Edit label', 'Move file'],
    11: ['Open Editor', 'Open Files', 'Open Terminal'],
    16: alt ? ['Cancel', 'Save', 'Discard'] : ['Cancel', 'Discard'],
    19: alt ? ['Cancel', 'Apply', 'More'] : ['Cancel', 'Apply'],
    20: alt
      ? ['Drum             -4', 'Lead             -6', 'Bass             -8']
      : ['Lead             -6', 'Bass             -8', 'Drum             -4'],
  }[w.i]
}
function widgetKeys(w) {
  if (w.help) return ['guide', 'escape']
  if (w.i === 8) return ['ctrl+tab', 'f', 'x', 'guide', 'escape']
  const action = [25, 32, 0, 1, 2, 3, 10, 12, 14, 15, 17, 18, 21].includes(w.i)
    ? ['enter']
    : [7, 9, 11, 16, 19, 30, 36].includes(w.i)
      ? ['z', 'c', 'enter']
      : ['z', 'c']
  return [...action, 'f', 'x', 'guide', 'escape']
}
function paintWidget(w, ext) {
  const { i, level, value: v } = w,
    ex = examples[i],
    a = level === 1,
    off = level === 2 || level === 3
  const tone = off ? txt : accent
  const center = (y, s, col = name, scale = 1) => {
    ctx.save()
    ctx.translate(160 - s.length * 4 * scale, y)
    ctx.scale(scale, scale)
    text(0, 0, s, col)
    ctx.restore()
  }
  rect(0, 0, 320, 170, bg)
  if (w.help) {
    text(9, 29, ex[5], accent)
    text(9, 54, ex[2], name)
    text(9, 77, ex[4], name)
    text(9, 104, 'Example module', txt)
    text(9, 124, 'src/demos/' + shortName(i) + '.' + ext, accent)
    hints([
      ['fn+h', 'live'],
      ['esc', 'back'],
    ])
    return
  }
  {
    ;(i === 0 ? ['Normal', 'Toggle', 'Busy', 'Disabled'] : ['Normal', ex[3], 'Disabled']).forEach((s, j) => {
      const size = i === 0 ? 78 : 104
      const ink = box(5 + size * j, 24, size - 3, 20, j === level)
      text(4 + size / 2 + size * j - s.length * 4, 28, s, ink)
    })
  }
  function action(y, label) {
    const color = box(76, y, 168, 25, !off)
    center(y + 7, label, color)
  }
  function choose(opts, n, y = 54) {
    opts.forEach((s, j) => {
      const ink = box(19, y + 22 * j, 282, 19, !off && j === n)
      text(27, y + 22 * j + 4, s, ink)
    })
  }
  function meter(value) {
    rect(22, 91, 276, 8, tile)
    rect(22, 91, Math.round(value * 2.76), 8, off ? txt : main)
  }
  if (off) ctx.globalAlpha = 0.6
  const opts = optionsFor(w)
  if (i >= 24) extraPaint(w, center, choose, tone)
  switch (i) {
    case 0:
      action(72, a ? (w.pin ? 'Pinned' : 'Pin track') : level === 2 ? 'Saving...' : 'Save draft')
      break
    case 1:
      action(72, (v ? '* ' : '') + (a ? 'Pin' : v ? 'Track pinned' : 'Pin track'))
      break
    case 2:
      rect(67, 75, 18, 18, tone)
      rect(69, 77, 14, 14, bg)
      if (v) {
        for (let j = 0; j < 4; j++) rect(70 + j, 82 + j, 2, 2, tone)
        for (let j = 0; j < 8; j++) rect(74 + j, 86 - j, 2, 2, tone)
      } else if (a) rect(71, 83, 10, 2, tone)
      text(97, 78, 'Include labels', name)
      break
    case 3:
      rect(132, 74, 48, 20, v ? tone : main)
      rect(v ? 160 : 134, 76, 18, 16, bg)
      if (!a) text(72, 78, 'Mute', name)
      text(194, 78, v ? 'On' : 'Off', name)
      break
    case 4:
    case 13:
      text(22, 62, ex[1], name)
      text(266, 62, v + '%', tone)
      meter(v)
      if (i === 4) rect(19 + Math.round(v * 2.76), 86, 6, 18, tone)
      text(22, 109, '0', txt)
      text(274, 109, '100', txt)
      break
    case 5:
      center(59, 'Copies', txt)
      center(84, '-  ' + v + '  +', tone, 2)
      break
    case 6:
      opts.forEach((label, j) => {
        const y = 54 + 24 * j,
          ink = box(19, y, 282, 21, !off && j === v)
        ctx.beginPath()
        ctx.arc(35, y + 10.5, 6, 0, Math.PI * 2)
        ctx.strokeStyle = ink
        ctx.lineWidth = 1.5
        ctx.stroke()
        if (j === v) {
          ctx.beginPath()
          ctx.arc(35, y + 10.5, 3, 0, Math.PI * 2)
          ctx.fillStyle = ink
          ctx.fill()
        }
        text(51, y + 5, label, ink)
      })
      break
    case 7:
      if (w.opened) choose(opts, w.choice, 66)
      else action(72, 'Theme  ' + opts[v] + ' v')
      break
    case 8:
      opts.forEach((t, j) => {
        const ink = box(8 + 102 * j, 58, 98, 20, j === v)
        text(16 + 102 * j, 62, t, ink)
      })
      center(97, ['fn main()', 'Packing list', 'Build OK'][v])
      break
    case 9:
      choose(opts, v)
      break
    case 10:
      action(56, (v ? '-' : '+') + ' Audio')
      if (v) {
        center(89, 'Volume          70%')
        if (a) center(109, 'Mute            Off')
      }
      break
    case 11:
      if (a) center(82, 'No matches / clear filter', tone)
      else choose(opts, v)
      break
    case 12:
      if (v) {
        box(9, 59, 302, 52, false)
        center(69, a ? 'Save failed' : 'Storage almost full', tone)
        center(90, a ? 'Free space and retry' : 'Check available storage')
      } else center(84, 'Dismissed', txt)
      break
    case 14:
      center(
        79,
        v
          ? '|/-\\'[Math.floor(performance.now() / 140) % 4] + '  Loading'
          : a
            ? 'Load failed / retry'
            : 'Ready',
        tone,
      )
      break
    case 15:
      center(57, 'Radio   /   listening', txt)
      if (v) {
        box(8, 83, 304, 29, false)
        center(92, a ? 'Bring the spare battery and...' : 'Message / On my way', tone)
      }
      break
    case 16:
    case 19:
      if (w.result) center(78, 'Enter to reopen', txt)
      else {
        center(57, i === 16 ? (a ? 'Discard unsaved edits?' : 'Discard edits?') : 'Keep changes?', tone)
        opts.forEach((s, j) => {
          const width = Math.floor(296 / opts.length),
            ink = box(12 + width * j, 86, width - 5, 23, j === v)
          text(12 + width * j + width / 2 - s.length * 4 - 2, 92, s, ink)
        })
      }
      break
    case 17:
      center(57, '01  Track  /  3:18')
      if (w.opened) {
        box(3, 77, 314, 49, false)
        center(85, 'Stereo   44.1 kHz', tone)
        if (a) center(105, 'Codec  /  FLAC')
      } else center(95, 'Enter for details', txt)
      break
    case 18:
      action(55, 'Help')
      if (w.opened) {
        box(42, 84, 236, 31, false)
        center(94, a ? 'Z lowers, C raises' : 'Z/C adjusts volume', tone)
      }
      break
    case 20:
      choose(opts, v)
      break
    case 21:
      center(59, (v ? '-' : '+') + ' src/', tone)
      if (v) {
        center(85, a ? '(empty)' : '  main')
        if (!a) center(103, '  widgets')
      }
      break
    case 22: {
      const data = [3, 5, 4, 6, 2, 5, 3, 4]
      data.forEach((n, j) => {
        const x = 24 + 35 * j,
          y = 119 - n * 9
        if (a) {
          if (j) {
            ctx.beginPath()
            ctx.moveTo(x - 35, 119 - data[j - 1] * 9)
            ctx.lineTo(x, y)
            ctx.strokeStyle = main
            ctx.lineWidth = 2
            ctx.stroke()
          }
          rect(x - 3, y - 3, 6, 6, j === v ? tone : txt)
        } else rect(x, y, 22, n * 9, j === v ? tone : main)
      })
      break
    }
    case 23: {
      const start = Math.min(997, Math.max(0, v - 1))
      choose(
        [0, 1, 2].map((j) => 'Event ' + String(start + j + 1).padStart(4, '0') + '        / 1000'),
        v - start,
      )
      break
    }
  }
  ctx.globalAlpha = 1
  let status =
    i === 0 && level === 2 ? 'Saving / ignores more presses' : off ? 'Input disabled' : w.result || ex[2]
  if (!off && !w.result) {
    if (i === 4) status = 'Step ' + (a ? 1 : 10) + '%    /    ' + v + '%'
    if (i === 22) status = 'Sample ' + (v + 1) + '   /   ' + [3, 5, 4, 6, 2, 5, 3, 4][v]
    if (i === 20) status = 'Track / peak (dBFS)'
    if (i === 23) status = 'Row ' + (v + 1) + ' / 1000'
  }
  center(132, status, tone)
  const keys = widgetKeys(w)
  hints([
    ...(i === 8 ? [['ctrl+tab', 'file']] : []),
    ...(keys.includes('z') ? [['z/c', 'edit']] : []),
    ...(keys.includes('enter') ? [['ent', 'act']] : []),
    ['f/x', 'state'],
    ['fn+h', 'help'],
  ])
}

// Additional keyboard examples. Each row defines a use, alternate state, test and controls.
const more = [
  [
    'Badge',
    'Unread count',
    'Z/C changes the count.',
    'Compact',
    'Counts above 99 show 99+.',
    'Messages / unread',
    98,
    110,
  ],
  [
    'Clipboard',
    'Copy selection',
    'Enter copies one sample.',
    'No text',
    'An empty selection copies nothing.',
    'Editor / copy text',
    0,
    1,
  ],
  [
    'Rating',
    'Track rating',
    'Z/C adds or removes a star.',
    'Three stars',
    'Zero clears the rating.',
    'Player / favourites',
    3,
    5,
  ],
  [
    'Time field',
    'Set an alarm',
    'Z/C changes the time.',
    'Hours',
    'Wrap at midnight in either direction.',
    'Clock / alarm',
    1438,
    1439,
  ],
  [
    'Colour picker',
    'Accent role',
    'Z/C previews a theme colour.',
    'Contrast',
    'Use the role name to identify it.',
    'Settings / colour',
    0,
    3,
  ],
  [
    'Date picker',
    'Select a day',
    'Z/C selects a date.',
    'Week',
    'Moving past midnight changes month.',
    'Calendar / event',
    0,
    40,
  ],
  [
    'Toolbar',
    'Formatting',
    'Z/C moves. Enter applies a style.',
    'Compact',
    'The active format stays selected.',
    'Editor / text style',
    0,
    2,
  ],
  [
    'Steps',
    'First run',
    'Z/C moves between steps.',
    'Error',
    'Fix an error before continuing.',
    'Setup / progress',
    0,
    2,
  ],
  [
    'Skeleton',
    'Loading list',
    'Enter toggles loaded content.',
    'No results',
    'Keep the layout stable as data loads.',
    'Files / waiting for rows',
    0,
    1,
  ],
  [
    'Message',
    'Conversation',
    'Z/C moves through messages.',
    'Attachment',
    'Show the selected message in context.',
    'LoRa / messages',
    1,
    2,
  ],
  [
    'Image',
    'Cover image',
    'Z/C selects a cover.',
    'Missing',
    'Display the name when art is missing.',
    'Player / album art',
    0,
    2,
  ],
  [
    'Diff',
    'Changed settings',
    'Z/C selects a changed line.',
    'Inline',
    'Keep old and new values together.',
    'Editor / review changes',
    0,
    2,
  ],
  [
    'Editor',
    'Edit a note',
    'Z/C moves. Enter inserts a letter.',
    'Read only',
    'The cursor moves in read-only mode.',
    'Notes / multiline input',
    1,
    8,
  ],
  [
    'Split view',
    'Panel width',
    'Z/C resizes the left panel.',
    'Stacked',
    'Reserve space for the smaller pane.',
    'Files / preview',
    5,
    8,
  ],
  [
    'Scroll view',
    'Read a document',
    'Z/C scrolls through the text.',
    'Page',
    'Stop at the last complete view.',
    'Help / guide',
    0,
    7,
  ],
  [
    'Description list',
    'Track details',
    'Z/C selects a property.',
    'Long value',
    'Keep labels aligned with values.',
    'Player / track info',
    0,
    2,
  ],
]
examples.push(...more)
function extraAct(w, d, enter) {
  const i = w.i,
    a = w.level === 1,
    max = more[i - 24][7]
  if ([25, 32].includes(i)) {
    if (enter) w.value = i === 25 ? (a ? 0 : 1) : 1 - w.value
    return
  }
  if (i === 30 && enter) {
    w.choice = w.value
    return
  }
  if (i === 36 && enter) {
    if (!a)
      w.note = (w.note || 'demo text').slice(0, w.value) + 'Q' + (w.note || 'demo text').slice(w.value + 1)
    return
  }
  if (i === 27) {
    w.value = mod(w.value + d * (a ? 60 : 1), 1440)
    return
  }
  w.value = Math.max(
    i === 37 ? 2 : 0,
    Math.min(
      a && i === 26 ? 3 : a && i === 31 ? 1 : max,
      w.value + d * (i === 29 && a ? 7 : i === 38 && a ? 3 : 1),
    ),
  )
}
function extraPaint(w, center, choose, tone) {
  const i = w.i,
    a = w.level === 1,
    v = w.value
  const line = (s, y = 83) => center(y, s, tone)
  const pad = (n) => String(n).padStart(2, '0')
  switch (i) {
    case 24: {
      center(79, 'Inbox           ')
      const color = box(178, 72, 46, 25, v > 0)
      text(184, 79, v > 99 ? '99+' : a && v > 0 ? '*' : String(v), color)
      break
    }
    case 25:
      line(a ? 'No selection' : v ? 'Copied   /   blue' : 'Select   /   blue')
      break
    case 26:
      line('* '.repeat(v) + '- '.repeat((a ? 3 : 5) - v))
      break
    case 27:
      center(75, pad(Math.floor(v / 60)) + ':' + pad(v % 60), tone, 2)
      break
    case 28:
      rect(65, 62, 190, 47, [accent, main, txt, icon][v])
      center(79, ['Highlight', 'Main', 'Text', 'Icon'][v], a ? bg : on)
      break
    case 29: {
      const dt = new Date(Date.UTC(2026, 11, 28 + v))
      line(dt.toISOString().slice(0, 10), 62)
      for (let n = 0; n < 7; n++) {
        const x = 20 + n * 40
        const col = box(x, 87, 37, 23, n === 3)
        text(x + 10, 93, pad(new Date(+dt + (n - 3) * 86400000).getUTCDate()), col)
      }
      break
    }
    case 30:
      ;['Bold', 'Italic', 'Code'].forEach((label, j) => {
        let col = box(10 + j * 101, 59, 97, 23, j === v)
        text(17 + j * 101, 65, a ? label[0] : label, col)
      })
      line('Style   /   ' + ['Bold', 'Italic', 'Code'][w.choice], 102)
      break
    case 31:
      line(a && v === 1 ? 'Choose a language' : ['Welcome', 'Language', 'Finish'][v], 68)
      for (let j = 0; j < 3; j++) rect(19 + j * 96, 97, 90, 5, j <= v ? tone : tile)
      break
    case 32:
      if (!v)
        for (let j = 0; j < 3; j++) {
          rect(20, 55 + 25 * j, 17, 17, main)
          rect(47, 58 + 25 * j, 200 - j * 26, 11, tile)
        }
      else if (a) line('No files')
      else choose(['Notes', 'Draft', 'Log'], -1)
      break
    case 33: {
      const messages = ['Meet at eight?', a ? 'route.txt   /   2 KB' : 'Yes, see you there.', 'On my way.']
      messages.forEach((message, row) => {
        const x = row === 1 ? 104 : 9
        const y = 54 + row * 24
        const ink = box(x, y, 207, 21, w.level !== 2 && row === v)
        text(x + 7, y + 5, message, ink)
      })
      break
    }
    case 34:
      if (a) line('Cover missing / ' + (v + 1))
      else {
        rect(126, 52, 68, 68, main)
        for (let j = 0; j < 7; j++) rect(131 + j * 8, 57 + ((j + v * 3) % 6) * 6, 6, 28, j % 2 ? tone : bg)
      }
      break
    case 35: {
      const k = ['Volume', 'Light', 'Sleep'][v],
        prev = ['60', '80', '5 min'][v],
        next = ['70', '90', '10 min'][v]
      if (a) line(k + '   ' + prev + ' -> ' + next)
      else {
        center(62, '- ' + k + '   ' + prev, txt)
        line('+ ' + k + '   ' + next, 95)
      }
      break
    }
    case 36:
      text(49, 61, '1   Field notes', txt)
      text(49, 87, '2   ' + (w.note || 'demo text'), name)
      rect(81 + v * 8, 102, 8, 2, tone)
      break
    case 37:
      rect(11, 55, 298, 66, tile)
      if (a) {
        rect(11, 55 + 6 * v, 298, 2, tone)
        center(56, 'Files')
        center(108, 'Preview')
      } else {
        rect(11 + 30 * v, 55, 2, 66, tone)
        text(15, 81, 'Files', name)
        text(251, 81, 'Preview', name)
      }
      break
    case 38:
      for (let j = 0; j < 3; j++)
        text(
          20,
          59 + j * 23,
          String(v + j + 1).padStart(2, '0') +
            '   ' +
            [
              'Open the catalogue',
              'Choose a category',
              'Select a demo',
              'Try the keys',
              'Change the state',
              'Check the result',
              'Open the guide',
              'Locate the example',
              'Edit the module',
              'Run it again',
            ][v + j],
          name,
        )
      rect(300, 53, 4, 69, tile)
      rect(300, 53 + 7 * v, 4, 20, tone)
      break
    case 39:
      ;['Track', 'Length', 'Codec'].forEach((k, j) => {
        text(30, 59 + 23 * j, k, j === v ? tone : txt)
        text(126, 59 + 23 * j, [a ? 'Night train live' : 'Night train', '03:18', 'FLAC'][j], name)
      })
      break
  }
}
