// Run the catalogue, route keyboard events and composite the Zig screens.
const decode = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0))
const font = decode(assets.font)
const z = new WebAssembly.Instance(new WebAssembly.Module(decode(assets.wasm))).exports
const palettes = assets.themes.map((theme) =>
  ['background', 'tile', 'main', 'highlight', 'text', 'name', 'icon', 'text-on-main', 'selected-tile'].map(
    (role) => theme[role],
  ),
)
let orange = false
const $ = (id) => document.getElementById(id)
let ctx

let bg, tile, main, accent, txt, name, icon, on, sel
const memo = new Map()
function rect(x, y, w, h, c) {
  ctx.fillStyle = c
  ctx.fillRect(x, y, w, h)
}
function text(x, y, s, c = txt) {
  for (let ch of s) {
    const key = ch + c
    if (!memo.has(key)) {
      const w = font[4],
        h = font[5],
        a = document.createElement('canvas')
      a.width = w
      a.height = h
      const g = a.getContext('2d'),
        pixel = g.createImageData(w, h),
        pos = 10 + (ch.charCodeAt(0) - font[8]) * w * h
      for (let i = 0; i < w * h; i++) pixel.data[i * 4 + 3] = font[pos + i]
      g.putImageData(pixel, 0, 0)
      g.globalCompositeOperation = 'source-in'
      g.fillStyle = c
      g.fillRect(0, 0, w, h)
      memo.set(key, a)
    }
    ctx.drawImage(memo.get(key), x - font[6] / 4, y - 3, font[4] / 4, font[5] / 4)
    x += 8
  }
}
function box(x, y, w, h, active) {
  rect(x, y, w, h, active ? sel : tile)
  if (active && orange) {
    rect(x, y, w, h, main)
    rect(x + 2, y + 2, w - 4, h - 4, sel)
  } else
    for (let i of [0, 1])
      for (let j of [0, 1]) {
        rect(x + i * (w - 5), y + j * (h - 1), 5, 1, active ? accent : main)
        rect(x + i * (w - 1), y + j * (h - 5), 1, 5, active ? accent : main)
      }
  return active && !orange ? on : name
}
let lastHints = []
function hints(items) {
  lastHints = items
}
const screenCanvas = $('screen').querySelector('canvas')
const parts = ['Screws', 'Washers', 'Nuts']
const state = () => current
function centered(y, str, c, scale = 1) {
  ctx.save()
  ctx.translate(160 - str.length * 4 * scale, y)
  ctx.scale(scale, scale)
  text(0, 0, str, c)
  ctx.restore()
}
function right(y, str, c = name) {
  text(312 - 8 * str.length, y, str, c)
}
function counts(s) {
  const v = s.counts[s.row]
  rect(0, 0, 320, 170, bg)
  if (s.reset) {
    box(7, 35, 306, 96, false)
    centered(51, 'Reset ' + parts[s.row] + '?', name)
    centered(79, v + ' -> 0', accent, 2)
    hints([
      ['ent', 'reset'],
      ['esc', 'cancel'],
    ])
    return
  }
  parts.forEach((p, i) => {
    const y = 26 + 32 * i,
      ink = box(6, y, 308, 27, s.row === i)
    text(15, y + 8, p, ink)
    const label = String(s.counts[i])
    text(303 - label.length * 8, y + 8, label, ink)
  })
  text(9, 132, 'Total ' + s.counts.reduce((a, b) => a + b), txt)
  right(132, 'Z -   C +', accent)
  hints([
    ['f/x', 'row'],
    ['z/c', 'count'],
    ['r', 'reset'],
  ])
}
const groups = ['Widgets', 'Input', 'Drawing', 'Style', 'Runtime', 'Recipes']
// Each example appears in exactly one category. Aliases also match old entry names.
const inventory = [
  [0, 1, 24, 2, 3, 25],
  [4, 5, 26, 27],
  [8, 9, 10, 11, 28, 29],
  [12, 13, 14, 15, 30, 31],
  [16, 17, 18, 19, 32, 33],
  [20, 21, 22, 23, 34, 35],
  [36, 38, 39, 61, 62, 66],
  [40, 41, 42, 43, 63, 64, 65],
  [44, 45, 46, 47, 67, 74],
  [48, 49, 50, 51, 60, 68, 69],
  [52, 53, 54, 70, 72, 73],
  [56, 57, 58, 59, 71, 75],
]
const all = inventory.flat()
const groupOf = (i) => inventory.findIndex((a) => a.includes(i))
const members = (g) => inventory[g]

// Keep IDs stable across categories, search results and the browser checks.
// Each record has a name, kit topic, instructions, search terms, Zig module and explanation.
// Two legacy entries now resolve to Dialog and Radio through search aliases.
const kitExamples = [
  [
    'Title bar',
    'widgets.drawTitleBar',
    'Z/C changes Wi-Fi bars. Try charging, a full battery and a later clock. The clock stays aligned.',
    'DeviceStatus status wifi',
    'widgets',
    'The title takes its readings from device status. Zero bars means Wi-Fi is off.',
  ],
  [
    'Key hints',
    'widgets.drawHintBar',
    'Z/C switches the hint bar between Home, Search and an app placeholder. Tab shows it in the launcher.',
    'Hint',
    'widgets',
    'Home offers navigation and page dots. Search and the app placeholder show their own actions in the same hint bar.',
  ],
  [
    'Tiles',
    'widgets.drawTile',
    'F/X/Z/C moves between tiles and pages. Enter opens a placeholder. Space opens Search. Esc goes back.',
    'selection selected',
    'widgets',
    'Cross the right edge to see the second page. The grid and active page dot come from Home.',
  ],
  [
    'List',
    'widgets.drawListItem',
    'Up/Down scrolls the full list. Type to filter, including F and X. Enter opens a result. Esc goes back.',
    'listItem list rows list row scrolling',
    'widgets',
    'The first four rows fit on screen. Move down four times to scroll. Type ssh to filter. Backspace clears a letter.',
  ],
  [
    'Text entry',
    'widgets.drawTextField',
    'Type to edit the shared Search field. Enter saves a label. Tab shows the full Search screen.',
    'typing field',
    'widgets',
    'The field draws the prompt and cursor. The app keeps draft and saved text separate. Type fxzc, save and reopen.',
  ],
  [
    'Key events',
    'KeyEvent',
    'Press a key to inspect the event.',
    'KeyEvent.is NamedKey',
    'event',
    'Character keys and named keys arrive differently. Compare a letter, Space and Enter.',
  ],
  null,
  null,
  [
    'Shapes',
    'Canvas.fillPolygon',
    'Change the shape.',
    'Canvas.fill stroke strokeCorners clear',
    'canvas',
    'Compare a stroked rectangle with a filled rectangle and a polygon.',
  ],
  [
    'Blending',
    'Canvas.blendPixel',
    'Adjust the opacity of the highlighted box.',
    'blendPixel opacity',
    'canvas',
    'At 0% the underlying box is unchanged. At 100% the foreground covers it.',
  ],
  [
    'Clipping',
    'Canvas.fill',
    'Move the block across the edge of the frame.',
    'bounds',
    'canvas',
    'Only pixels inside the simulated viewport are drawn. The block can extend beyond its right edge.',
  ],
  [
    'RGB565',
    'Canvas.encodeRgb565',
    'Change the red component of a 16-bit pixel.',
    'pixel encodeRgb565',
    'canvas',
    'RGB565 packs red, green and blue into 5, 6 and 5 bits. Watch the high bits change as red increases.',
  ],
  [
    'Palette',
    'Theme',
    'Browse the theme roles. Try switching themes.',
    'BuiltInTheme.load',
    'theme',
    'Inspect all ten roles. Toggle the theme to compare their values while keeping the same selection.',
  ],
  [
    'Icons',
    'Icon.draw',
    'Z/C changes the icon. Tab shows the app placeholder with the same icon.',
    'Icon.draw',
    'icon',
    'The icon is centred at its original 24 × 24 size. Tab shows it on the app placeholder.',
  ],
  [
    'Fonts',
    'mono / small / clock',
    'Compare three font sizes.',
    'Font.draw small mono clock',
    'font',
    'All three kit fonts render the same time. The clock font contains digits and a colon.',
  ],
  [
    'Wallpaper',
    'wallpaper.draw',
    'Switch between the cube and dots.',
    'wallpaper.drawDots',
    'wallpaper',
    'The kit can draw the cube in a bounded region or render a regular dot grid.',
  ],
  [
    'Motion',
    'tick + render',
    'Space pauses or resumes the moving point.',
    'tickInterval elapsed',
    'app',
    'Animation uses elapsed time. A paused demo should stop asking the kit for ticks.',
  ],
  [
    'Date math',
    'Date.print',
    'Move forward or back by a day.',
    'Date.parse Date.print Date.weekday Date.fromDays',
    'date',
    'Advance from Dec 31 to Jan 1. The weekday and formatted date must both change.',
  ],
  [
    'Battery',
    'Context.status',
    'Z/C changes the battery reading on Home in steps of ten. Compare 90% and 100%.',
    'battery charging',
    'widgets',
    'The title bar reserves enough space for 100%. Watch the clock while the number of digits changes.',
  ],
  [
    'Caps',
    'Context.status.cap',
    'Z/C changes the accessory. Watch the cap line in the real lock panel.',
    'Cap lora cc1101',
    'event',
    'The preview sends a simulated cap event to the Zig system. The lock screen draws the result.',
  ],
  [
    'Parts counter',
    'List + key handling',
    'Select a part and adjust the count. R resets a row after confirmation.',
    'widgets.drawListItem total',
    'widgets',
    'Adjust two parts. Press R, then Esc. Both counts and their total should survive.',
  ],
  [
    'Stopwatch',
    'tickInterval',
    'Space starts or pauses. R clears.',
    'timer tickInterval',
    'app',
    'A stopwatch accumulates elapsed time across starts and stops. R clears it.',
  ],
  [
    'Arithmetic',
    'Text + input',
    'Type a sum such as 17+5. Enter calculates it.',
    'calculator math',
    'widgets',
    'The app parses the input. Compare 17+5, 9-11 and an incomplete sum.',
  ],
  [
    'Search',
    'List + text field',
    'Type a name such as ssh. The launcher ranks prefix matches first.',
    'filter',
    'widgets',
    'Search draws the shared text field and result list. Try s, then ssh or a query that has no matches.',
  ],
  [
    'Page dots',
    'widgets.PageIndicator',
    'Z/C changes the active page. Tab compares the same dots on Home.',
    'PageIndicator',
    'widgets',
    'The launcher passes PageIndicator to drawHintBar. Only the active dot uses the highlight colour.',
  ],
  [
    'Empty state',
    'widgets.content',
    'Z/C switches between an empty search and a matching result. Tab shows the full search screen.',
    'no matches',
    'widgets',
    'When there are no rows, replace selection with an explanation and a recovery action.',
  ],
  [
    'Modifiers',
    'KeyEvent.ctrl / alt',
    'Compare key events with modifier flags.',
    'ctrl alt',
    'event',
    'Modifier flags travel alongside the key. The sketch cycles through sample combinations without intercepting browser shortcuts.',
  ],
  [
    'Hold key',
    'KeyEvent.down + tick',
    'Change the example press duration.',
    'key release',
    'app',
    'A simulated press crosses the 600 ms threshold. Compare it with a tap and release.',
  ],
  [
    'Hit test',
    'Rect.contains',
    'Move the point through the rectangle.',
    'Rect.contains',
    'canvas',
    'The left edge is inside the rectangle and the right edge is outside. Check x = 220.',
  ],
  [
    'Frame size',
    'Canvas.frameSize',
    'Change the rendering scale.',
    'Canvas.setScale frameSize width height max_frame_size max_scale',
    'canvas',
    'Each RGB565 pixel needs two bytes. Doubling both dimensions makes a frame four times larger.',
  ],
  [
    'Alignment',
    'Font.measure',
    'Change how the number is aligned.',
    'Font.measure drawRightAligned',
    'font',
    'Measure the string in pixels before centering or aligning it to the right edge.',
  ],
  [
    'Theme files',
    'Theme.parse',
    'Compare a valid theme with two invalid files.',
    'Theme.parse Color.parse',
    'theme',
    'Every role is required exactly once. A missing role and a duplicate role produce different errors.',
  ],
  [
    'Device status',
    'Context.status',
    'Z/C selects a status event. The arrow shows which value changed on the lock screen.',
    'Environment.init Environment.apply Environment.context uptime charging clock',
    'app',
    'The sample applies a clock, uptime, charging, Wi-Fi or battery event to the lock screen.',
  ],
  [
    'App lifecycle',
    'run + Action',
    'Follow an app from launch to quit.',
    'run Action.quit handleKey render',
    'app',
    'Follow a key press through the app. The quit action exits the runtime. Here it only ends the example.',
  ],
  [
    'Form',
    'widgets.drawTextField',
    'Enter a quantity from 1 to 99. Submit an empty field to try validation.',
    'validation',
    'widgets',
    'Validate before changing the saved value. Try 12, then an invalid edit. Esc discards the draft.',
  ],
  [
    'Event log',
    'Event.parse',
    'Step through protocol lines. Watch which events update the battery.',
    'Event.parse',
    'event',
    'A malformed event must leave the last valid battery reading intact. Compare a parse error with a clamped reading.',
  ],
]
const names = [],
  topics = [],
  guide = [],
  aliases = [],
  info = []
kitExamples.forEach((entry, id) => {
  if (!entry) return
  const [title, topic, instructions, terms, module, description] = entry
  names[id] = title
  topics[id] = topic
  guide[id] = instructions
  aliases[id] = terms
  info[id] = [module, description]
})
let current, seen
const mod = (v, n) => ((v % n) + n) % n
const slug = (id) => names[id].toLowerCase().replaceAll(' ', '_')
const newState = () => ({
  group: 0,
  pos: 0,
  view: 'groups',
  q: '',
  cursor: 0,
  id: -1,
  data: {},
  presses: 0,
})
function reset() {
  liveView = false
  current = newState()
  seen = new Set()
  update()
}
groups.push(...families)
examples.forEach((ex) => {
  names.push(ex[0])
  topics.push('Component sketch')
  guide.push(ex[2])
  aliases.push(ex[1])
  info.push(['widgets', ex[4]])
})
const alternateNames = {
  0: 'status bar titlebar',
  1: 'kbd key hint shortcut hintbar',
  2: 'grid layout',
  3: 'list item',
  4: 'input group text field',
  17: 'date math',
  23: 'query filter',
  24: 'page dot pagination',
  25: 'empty state',
  34: 'validation questionnaire',
  36: 'toggle pressed',
  42: 'choices choice radio group',
  43: 'dropdown',
  45: 'dropdown button',
  46: 'collapsible',
  47: 'command palette',
  51: 'toast',
  52: 'confirmation focus trap alertdialog alert dialog',
  54: 'tooltip hover card',
  56: 'datatable data table',
  58: 'plot graph',
  59: 'virtuallist',
  60: 'tag unread',
  64: 'color picker',
  67: 'stepper',
  68: 'shimmer',
  69: 'bubble attachment conversation',
  72: 'textarea multiline text area',
  73: 'resizable',
  74: 'scrollable textview',
  75: 'descriptionlist',
}
for (const [i, a] of Object.entries(alternateNames)) aliases[i] += ' ' + a
// Use the actual OS frame for the sample. All callouts are outside the copied region.
const components = {
  0: ['Title bar', 5, 'Wi-Fi bars', 'Home'],
  1: ['Key hints', 3, 'Screen', 'Home'],
  24: ['Page dots', 2, 'Page', 'Home'],
  2: ['Tile', 6, 'Tile', 'Home'],
  3: ['List row', 10, 'Row', 'Search'],
  4: ['Text field', 3, 'Query', 'Search'],
  25: ['Empty state', 2, 'Query', 'Search'],
  18: ['Battery', 11, 'Charge', 'Home'],
  19: ['Caps', 3, 'Accessory', 'Lock screen'],
  32: ['Device status', 5, 'Event', 'Lock screen'],
  13: ['Icons', 10, 'Icon', 'App placeholder'],
}

const appNames = [
  'settings',
  'files',
  'terminal',
  'network',
  'ssh',
  'keyboard',
  'gps',
  'messages',
  'listener',
  'nfc',
]
function scene(id, d, scale) {
  const v = d.v,
    [label, n, what, origin] = components[id]
  let r = [0, 0, 320, 19],
    sample = origin,
    detail = '',
    pin = 158
  startFrame()
  if (id === 0) {
    send('wifi ' + v)
    if (d.charging) send('charging on')
    if (d.full) send('battery 100')
    if (d.late) send('clock 23:59')
    detail = 'Signal   ' + v + ' of 4'
    pin = d.full || d.charging ? 300 : d.late ? 254 : 218
  }
  if (id === 18) {
    send('battery ' + v * 10)
    detail = 'Battery   ' + v * 10 + '%'
    pin = 302
  }
  if (id === 24 || id === 1) {
    r = [0, 153, 320, 17]
    if (id === 1) {
      if (v === 1) {
        keyToZig(' ')
        keyToZig('s')
      }
      if (v === 2) keyToZig('enter')
      sample = ['Home', 'Search', 'App placeholder'][v]
      detail = ['3 actions', '2 actions', '1 action'][v]
      pin = 20
    } else {
      if (v) page2()
      detail = 'Page ' + (v + 1) + ' of 2'
      pin = v ? 312 : 304
    }
  }
  if (id === 13) {
    if (v >= 6) page2()
    const j = v % 6
    for (let k = 0; k < j % 3; k++) keyToZig('right')
    if (j > 2) keyToZig('down')
    keyToZig('enter')
    r = [14, 34, 24, 24]
    detail = appNames[v]
  }
  if ([4, 25].includes(id)) {
    keyToZig(' ')
    if (id === 4) {
      const query = d.draft ?? ['s', 'ssh', 'fxzc'][v]
      for (const k of query) keyToZig(k)
      r = [4, 22, 312, 23]
      detail = d.saved ? 'Saved   ' + d.saved.slice(0, 19) : 'Type to edit'
    }
    if (id === 25) {
      keyToZig(v ? 's' : 'q')
      r = [4, 48, 312, 26]
      detail = v ? 'Match for s' : 'No match for q'
    }
  }
  if (id === 19 || id === 32) {
    if (id === 19) {
      const cap = ['none', 'lora', 'cc1101'][v]
      send('cap ' + cap)
      detail = 'Cap   ' + cap
    } else {
      detail = ['clock 23:59', 'uptime 341', 'charging on', 'wifi 0', 'battery 75'][v]
      send(detail)
    }
    send('key down tab')
    z.wait(600)
    send('key up tab')
    pin = id === 19 ? 100 : [35, 117, 68, 84, 68][v]
    r = [4, 13, 185, 144]
  }
  return { id, label, sample, detail, pin, r, img: raster(0, 0, [], scale), scale }
}
function showImage(img, scale) {
  if (scale === 4) ctx.putImageData(img, 0, 0)
  else {
    const tmp = document.createElement('canvas')
    tmp.width = 320
    tmp.height = 170
    tmp.getContext('2d').putImageData(img, 0, 0)
    ctx.imageSmoothingEnabled = false
    ctx.drawImage(tmp, 0, 0)
  }
}
function marker(x, y, dir) {
  rect(x - 1, dir > 0 ? y - 13 : y, 3, 14, accent)
  for (let i = 0; i < 7; i++) rect(x - i, y - dir * i, 2 * i + 1, 1, accent)
}
function project(sc, center, full = false) {
  const { id, label, sample, detail, pin, r, img, scale } = sc
  const [x, y, w, h] = r,
    dx = center ? Math.floor((320 - w) / 2) : x,
    dy = center ? Math.floor((170 - h) / 2) : y
  if (full) {
    showImage(img, scale)
    return r
  }
  rect(0, 0, 320, 170, bg)
  const top = y === 0,
    bottom = y === 153,
    lock = h === 144
  if (lock) {
    if (center) {
      text(94, 1, 'LIVE / CENTRED', accent)
    } else {
      text(200, 10, 'LIVE DEMO', accent)
      text(200, 142, 'Z/C   Tab', name)
      rect(196, pin, 36, 2, accent)
      for (let j = 0; j < 6; j++) rect(194 + j, pin + 1 - j, 1, j * 2 + 1, accent)
      text(200, pin < 80 ? 104 : 49, id === 19 ? 'Change cap' : 'Change event', txt)
    }
  } else if (center) {
    text(10, 10, label, accent)
    text(10, 32, sample + '   /   ' + detail, name)
    text(10, 126, 'Live demo in the centre', accent)
    text(10, 148, id === 4 ? 'Type to edit    Tab compares' : 'Z/C changes    Tab compares', txt)
  } else if (top || bottom) {
    const offset = bottom ? 0 : 40
    text(10, 12 + offset, label, name)
    text(10, 35 + offset, sample + '   /   ' + detail, txt)
    text(10, 68 + offset, 'Z/C changes    Tab compares', name)
    text(10, 89 + offset, 'H opens the guide', txt)
    if (bottom) {
      if (id === 24) text(10, 129, 'LIVE DEMO   /   BOTTOM RIGHT', accent)
      else text(40, 129, 'LIVE DEMO   /   BOTTOM BAR', accent)
      marker(pin, 148, 1)
    } else {
      text(10, 24, 'LIVE DEMO   /   TOP BAR', accent)
      marker(pin, 22, -1)
    }
  } else {
    const below = y + h <= 86
    const a = below ? y + h + 22 : y - 27
    marker(x + Math.floor(w / 2), below ? y + h + 3 : y - 4, below ? -1 : 1)
    text(9, a, 'LIVE DEMO   /   ' + label.toUpperCase(), accent)
    text(9, below ? a + 21 : a - 21, sample + '   /   ' + detail, name)
    text(
      9,
      below ? a + 42 : a - 42,
      id === 4 ? 'Type to edit    Tab compares' : 'Z/C changes    Tab compares',
      txt,
    )
  }
  if (scale === 4) ctx.putImageData(img, (dx - x) * 4, (dy - y) * 4, x * 4, y * 4, w * 4, h * 4)
  else {
    const tmp = document.createElement('canvas')
    tmp.width = 320
    tmp.height = 170
    tmp.getContext('2d').putImageData(img, 0, 0)
    ctx.imageSmoothingEnabled = false
    ctx.drawImage(tmp, x, y, w, h, dx, dy, w, h)
  }
  return [dx, dy, w, h]
}

const fullPage = (id) => id === 2 || id === 3
const standalone = [0, 1, 24, 4, 25, 13, 18, 19, 32]
function pageFrame(id, d, k) {
  startFrame()
  z.loadPage(id - 2, !d.loaded)
  d.loaded = true
  if (k) keyToZig(k)
  d.page = z.savePage(id - 2)
  if (d.placeholder) keyToZig('enter')
  if (!k) showNative(0)
}
function sendPageKey(id, d, raw) {
  if (d.placeholder) {
    if (raw === 'escape') d.placeholder = false
  } else if (raw === 'escape' && d.page === id - 2) state().id = -1
  else if (raw === 'enter') {
    startFrame()
    z.loadPage(id - 2, false)
    keyToZig('enter')
    d.placeholder = z.isApp()
  } else pageFrame(id, d, raw)
  update()
}
function matches(s) {
  return all
    .filter((i) =>
      (names[i] + ' ' + groups[groupOf(i)] + ' ' + topics[i] + ' ' + aliases[i])
        .toLowerCase()
        .includes(s.q.toLowerCase()),
    )
    .sort(
      (a, b) =>
        (names[b].toLowerCase() === s.q.toLowerCase()) - (names[a].toLowerCase() === s.q.toLowerCase()) ||
        names[a].localeCompare(names[b]),
    )
}
function openDemo(s, id) {
  if (id == null) return
  s.id = id
  seen.add(id)
  if (id >= 36) {
    s.data[id] ??= initWidget(id - 36)
    if (s.view === 'filter' && s.q.toLowerCase() === 'toggle') s.data[id].level = 1
    return
  }
  const d = (s.data[id] ??= {
    v: [3, 0, 0, 0, 0, 0, 0, 0, 0, 5, 4, 20, 0, 0, 1, 0, 0, 0, 8, 0, 0, 0, 0, 0][id] ?? 0,
    draft: '',
    saved: '',
    row: 0,
    counts: [0, 0, 0],
    reset: false,
    running: id === 16,
    time: 0,
  })
  d.start = performance.now()
}
const limits = [
  5,
  3,
  6,
  10,
  0,
  0,
  2,
  3,
  4,
  11,
  10,
  32,
  10,
  appNames.length,
  3,
  2,
  0,
  0,
  11,
  3,
  0,
  0,
  0,
  0,
  2,
  2,
  4,
  10,
  11,
  4,
  3,
  3,
  5,
  5,
  0,
  4,
]
function elapsed(d) {
  return d.time + (d.running ? performance.now() - d.start : 0)
}
function renderDemo(s) {
  const id = s.id,
    d = s.data[id],
    v = d.v
  rect(0, 0, 320, 170, bg)
  let hint = ['z/c', 'change']
  const block = (x, y, w, h) => {
    rect(x, y, w, h, main)
    rect(x + 2, y + 2, w - 4, h - 4, tile)
  }
  switch (id) {
    case 5:
      centered(42, 'Last key', txt)
      centered(72, d.saved || 'Press a key', accent, 2)
      centered(117, v + ' key presses', txt)
      hint = ['key', 'inspect']
      break
    case 22:
      text(9, 78, 'Result', txt)
      text(9, 103, d.saved || '--', name)
      hint = ['ent', 'calculate']
      break
    case 8:
      if (v === 0) block(106, 39, 108, 69)
      if (v === 1) rect(106, 39, 108, 69, accent)
      if (v === 3) box(106, 39, 108, 69, false)
      if (v === 2) {
        ctx.beginPath()
        ctx.moveTo(160, 33)
        ctx.lineTo(224, 109)
        ctx.lineTo(96, 109)
        ctx.fillStyle = main
        ctx.fill()
      }
      centered(124, ['Outline', 'Fill', 'Polygon', 'Corners'][v], name)
      break
    case 9:
      rect(68, 36, 120, 66, main)
      ctx.globalAlpha = v / 10
      rect(123, 58, 120, 66, accent)
      ctx.globalAlpha = 1
      centered(134, v * 10 + '%', name)
      break
    case 10:
      block(48, 32, 224, 84)
      ctx.save()
      ctx.beginPath()
      ctx.rect(50, 34, 220, 80)
      ctx.clip()
      rect(6 + 26 * v, 49, 66, 48, accent)
      ctx.restore()
      centered(128, 'X = ' + (26 * v - 44), name)
      break
    case 11:
      rect(65, 33, 190, 60, 'rgb(' + Math.round((v * 255) / 31) + ',146,189)')
      centered(
        110,
        'R ' + v + '/31    0x' + ((v << 11) | (36 << 5) | 23).toString(16).padStart(4, '0').toUpperCase(),
        name,
      )
      break
    case 12: {
      const labels = [
          'Main',
          'Highlight',
          'Text',
          'Name',
          'Tile',
          'Background',
          'Icon',
          'Selected tile',
          'Text on main',
          'Wallpaper',
        ],
        colors = [main, accent, txt, name, tile, bg, icon, sel, on, assets.themes[+orange].wallpaper]
      const start = Math.min(6, Math.max(0, v - 1))
      for (let j = 0; j < 4; j++) {
        const k = start + j
        text(7, 35 + 28 * j, (k === v ? '> ' : '  ') + labels[k], k === v ? accent : name)
        rect(142, 30 + 28 * j, 168, 19, colors[k])
      }
      hint = ['f/x', 'role']
      break
    }
    case 16: {
      rect(6, 28, 308, 114, tile)
      const a = Number.isFinite(elapsed(d)) ? elapsed(d) / 540 : 0
      for (let j = 8; j > 0; j--) {
        const t = a - 0.085 * j
        rect(155 + Math.round(126 * Math.sin(t)), 80 + Math.round(43 * Math.cos(2 * t)), 5, 5, main)
      }
      const px = 155 + Math.round(126 * Math.sin(a)),
        py = 80 + Math.round(43 * Math.cos(2 * a))
      rect(px, py, 10, 10, accent)
      hint = ['spc', d.running ? 'pause' : 'resume']
      break
    }
    case 17: {
      const date = new Date(Date.UTC(2026, 11, 18 + v))
      centered(
        55,
        date.toLocaleDateString('en-US', {
          month: 'short',
          year: 'numeric',
          day: 'numeric',
          timeZone: 'UTC',
        }),
        name,
        2,
      )
      centered(103, date.toLocaleDateString('en-US', { weekday: 'long', timeZone: 'UTC' }), accent)
      break
    }
    case 20:
      counts(d)
      return
    case 26:
      centered(50, ['K', 'Ctrl + K', 'Alt + K', 'Ctrl + Alt + K'][v], accent, 2)
      centered(102, 'ctrl=' + !!(v & 1) + '    alt=' + !!(v & 2), name)
      break
    case 27:
      centered(37, 'Press Tab for ' + (v + 1) * 100 + ' ms', name)
      centered(70, v < 5 ? 'Tap / Tab' : 'Hold / Lock', accent, 2)
      rect(30, 112, 260, 6, tile)
      rect(30, 112, 26 * (v + 1), 6, accent)
      break
    case 28: {
      const x = 60 + v * 20
      block(100, 41, 120, 68)
      rect(x - 2, 73, 5, 5, accent)
      centered(124, 'x = ' + x + ' / ' + (x >= 100 && x < 220 ? 'inside' : 'outside'), name)
      break
    }
    case 29: {
      const n = v + 1
      centered(38, n + 'x   ' + 320 * n + ' x ' + 170 * n, name)
      centered(71, String(320 * 170 * 2 * n * n), accent, 2)
      centered(108, 'bytes per frame', txt)
      break
    }
    case 30:
      rect(16, 65, 288, 24, tile)
      text([16, 140, 264][v], 71, '42.75', name)
      centered(110, ['Left', 'Center', 'Right'][v] + ' / 40 px', txt)
      break
    case 31:
      centered(46, ['All roles present', 'No highlight role', 'Two main roles'][v], name)
      centered(84, ['OK', 'MissingRole', 'DuplicateRole'][v], accent, 2)
      break
    case 33:
      centered(46, ['Launch', 'First frame', 'Key down', 'Redraw', 'Exit'][v], txt)
      centered(81, ['run', 'render', 'handleKey', 'render', 'Action.quit'][v], accent, 2)
      break
    case 34:
      text(8, 31, 'Quantity   1 to 99', name)
      text(8, 92, d.message || 'Enter saves the value', accent)
      text(8, 123, 'Saved   ' + (d.saved || '--'), txt)
      hint = ['ent', 'save']
      break
    case 35:
      centered(40, ['battery 55', 'battery bad', 'battery 101', 'battery 80'][v], name)
      centered(75, ['Accepted', 'Invalid number', 'Clamped', 'Accepted'][v], accent, 2)
      centered(119, 'Battery  ' + [55, 55, 100, 80][v] + '%', name)
      break
    case 21: {
      const t = elapsed(d)
      centered(55, (t / 1000).toFixed(1) + ' s', name, 3)
      centered(113, 'R resets the timer', txt)
      hint = ['spc', d.running ? 'stop' : 'start']
      break
    }
  }
  hints([hint, ['esc', 'back']])
}
// Run the actual Zig renderer in memory. No calls to the network or local system.
const launcherIds = [0, 1, 2, 3, 23, 24, 25]
const kitIds = [14, 15]
let zoom = 4,
  liveView = false,
  liveSearch = false,
  livePlaceholder = false
const sendBuf = (str) =>
  new TextEncoder().encodeInto(str, new Uint8Array(z.memory.buffer, z.input(), 2048)).written
function send(t) {
  z.event(sendBuf(t))
}
function keyToZig(k) {
  const key = k === ' ' ? 'space' : k === 'escape' ? 'esc' : k
  send('key down ' + key)
  send('key up ' + key)
}
function startFrame() {
  z.start()
  send('theme ' + (orange ? 'orange' : 'default'))
}
const page2 = () => {
  for (let i = 0; i < 3; i++) keyToZig('right')
}
function raster(mode, sel = 0, lines = [], scale = 4) {
  const n = sendBuf(lines.join('\n')),
    p = z.paint(scale, mode, sel, n)
  const bytes = new Uint16Array(z.memory.buffer, p, 320 * 170 * scale * scale)
  const img = ctx.createImageData(320 * scale, 170 * scale),
    out = img.data
  for (let i = 0, j = 0; i < bytes.length; i++) {
    const v = bytes[i],
      r = v >> 11,
      g = (v >> 5) & 63,
      b = v & 31
    out[j++] = (r << 3) | (r >> 2)
    out[j++] = (g << 2) | (g >> 4)
    out[j++] = (b << 3) | (b >> 2)
    out[j++] = 255
  }
  return img
}
function showNative(mode, sel, lines) {
  const img = raster(mode, sel, lines, zoom)
  if (zoom === 4) ctx.putImageData(img, 0, 0)
  else {
    const aux = document.createElement('canvas')
    aux.width = 320
    aux.height = 170
    aux.getContext('2d').putImageData(img, 0, 0)
    ctx.save()
    ctx.imageSmoothingEnabled = false
    ctx.drawImage(aux, 0, 0, 320, 170)
    ctx.restore()
  }
}
function osExample(s) {
  startFrame()
  keyToZig('space')
  for (const k of s.data[s.id].draft) keyToZig(k)
  showNative(0)
}
function renderCatalogue(s) {
  startFrame()
  if (s.view === 'groups') {
    const i = s.group >= 6 ? 6 : 0
    showNative(1, s.group % 6, [
      i ? 'components' : 'catalogue',
      'tab|' + (i ? 'kit' : 'more') + '|ent|open|spc|find',
      ...groups.slice(i, i + 6),
    ])
  } else if (s.view === 'list') {
    const items = members(s.group),
      first = Math.max(0, s.pos - 4)
    showNative(2, s.pos - first, [
      groups[s.group].toLowerCase(),
      'f/x|move|ent|open|spc|find|esc|back',
      ...items.slice(first, first + 5).map((j) => names[j]),
    ])
  } else {
    const items = matches(s),
      first = Math.max(0, s.cursor - 3)
    showNative(3, s.cursor - first, [
      'find',
      'ent|open|esc|back',
      s.q,
      ...items.slice(first, first + 4).map((j) => names[j]),
    ])
    if (!items.length) text(12, 58, 'No matching demo', txt)
  }
}
function cardsWithKit(s) {
  const d = s.data[s.id],
    v = d.v
  startFrame()
  if (s.id === 14)
    showNative(5, v, ['fonts', 'z/c|font|esc|back', ['Small / 7 px', 'Mono / 8 px', 'Clock / 16 px'][v]])
  if (s.id === 15) showNative(6, v, ['wallpaper', 'z/c|pattern|esc|back'])
}
function interactiveOS(k) {
  if (k === 'escape' && !liveSearch && !livePlaceholder) {
    liveView = false
    update()
    return
  }
  if (!liveSearch && !livePlaceholder && k === ' ') liveSearch = true
  if (k === 'escape') {
    liveSearch = false
    livePlaceholder = false
  }
  if (k === 'enter') livePlaceholder = true
  keyToZig(k)
  update()
}
function liveButton() {
  liveView = !liveView
  liveSearch = false
  livePlaceholder = false
  if (liveView) startFrame()
  $('live').blur()
  update()
}
function renderFrame(s) {
  if (liveView) {
    send('theme ' + (orange ? 'orange' : 'default'))
    showNative(0)
    return
  }
  if (s.id < 0) {
    renderCatalogue(s)
    return
  }
  if (s.id < 36 && s.data[s.id].help) {
    startFrame()
    showNative(8, 0, [names[s.id].toLowerCase(), 'h|live|esc|back'])
    const wrap = (v, y, n) => {
      let line = ''
      for (const word of v.split(' ')) {
        if ((line + word).length > 36) {
          text(9, y, line, name)
          y += 17
          line = ''
          if (!--n) return
        }
        line += word + ' '
      }
      text(9, y, line, name)
    }
    text(9, 28, topics[s.id], accent)
    wrap(guide[s.id], 54, 4)
    text(9, 130, 'src/' + slug(s.id) + '.' + $('language').value, accent)
    return
  }
  if (fullPage(s.id)) {
    pageFrame(s.id, s.data[s.id])
    return
  }
  if (standalone.includes(s.id)) {
    const d = s.data[s.id]
    project(scene(s.id, d, zoom), s.id === 13, d.context)
    return
  }
  if (s.id === 23) {
    osExample(s)
    return
  }
  if (kitIds.includes(s.id)) {
    cardsWithKit(s)
    return
  }
  lastHints = []
  if (s.id >= 36) paintWidget(s.data[s.id], $('language').value)
  else renderDemo(s)
  startFrame()
  const spec = lastHints.flat().join('|')
  const fieldY = { 22: 29, 34: 54 }[s.id]
  const img = raster(fieldY ? (s.id === 22 ? 9 : 10) : 8, 0, [
    names[s.id].toLowerCase(),
    spec,
    s.data[s.id].draft || '',
  ])
  if (fieldY) ctx.putImageData(img, 0, 0, 0, fieldY * 4, 1280, 92)
  ctx.putImageData(img, 0, 0, 0, 0, 1280, 76)
  ctx.putImageData(img, 0, 0, 0, 612, 1280, 68)
}

function draw() {
  const cv = screenCanvas,
    s = state()
  if (cv.width !== 1280) {
    cv.width = 1280
    cv.height = 680
  }
  ctx = cv.getContext('2d')
  ctx.setTransform(4, 0, 0, 4, 0, 0)
  renderFrame(s)
}
function move(p, k, w, h) {
  const dx = k === 'right' ? 1 : k === 'left' ? -1 : 0,
    dy = k === 'down' ? 1 : k === 'up' ? -1 : 0
  return mod(Math.floor(p / w) + dy, h) * w + mod((p % w) + dx, w)
}
function edit(str, k) {
  if (k === 'backspace') return str.slice(0, -1)
  return k.length === 1 ? (str + k).slice(0, 26) : str
}
function typing(s) {
  return s.id < 0 ? s.view === 'filter' : [4, 5, 22, 23, 34].includes(s.id)
}
function nav(s, k) {
  if (s.view === 'filter') {
    const items = matches(s)
    if (k === 'escape') {
      s.q = ''
      s.cursor = 0
      s.view = s.previous
    } else if (k === 'enter') openDemo(s, items[s.cursor])
    else if (k === 'up' || k === 'down') s.cursor = mod(s.cursor + (k === 'up' ? -1 : 1), items.length || 1)
    else {
      s.q = edit(s.q, k)
      s.cursor = 0
    }
  } else if (k === ' ') {
    s.previous = s.view
    s.view = 'filter'
    s.q = ''
    s.cursor = 0
  } else if (s.view === 'groups') {
    if (k === 'enter') {
      s.view = 'list'
      s.pos = 0
    } else if (k === 'tab') s.group = (s.group + 6) % 12
    else s.group = (s.group < 6 ? 0 : 6) + move(s.group % 6, k, 3, 2)
  } else if (k === 'enter') openDemo(s, members(s.group)[s.pos])
  else if (s.view === 'list') {
    if (k === 'escape') s.view = 'groups'
    else s.pos = move(s.pos, k, 1, members(s.group).length)
  }
}
function act(raw) {
  if (liveView) {
    interactiveOS(raw)
    return
  }
  const s = state(),
    id = s.id,
    d = s.data[id],
    k = typing(s)
      ? raw
      : { f: 'up', x: 'down', z: 'left', c: 'right' }[raw.toLowerCase()] || raw.toLowerCase()
  const delta = ['up', 'left'].includes(k) ? -1 : ['down', 'right'].includes(k) ? 1 : 0
  s.presses++
  if (fullPage(id)) {
    const isGuide = raw === 'guide' || (raw === 'h' && d.page === 0 && !d.placeholder)
    if (isGuide || (d.help && raw === 'escape')) {
      d.help = !d.help
      update()
    } else if (!d.help) sendPageKey(id, d, raw)
    return
  }
  if (standalone.includes(id) && k === 'tab' && !d.help) {
    d.context = !d.context
    update()
    return
  }
  if (
    id >= 0 &&
    id < 36 &&
    (k === 'guide' || (k === 'h' && (!typing(s) || d.help)) || (d.help && k === 'escape'))
  ) {
    d.help = !d.help
    update()
    return
  }
  if (id >= 0 && id < 36 && d.help) return
  if (id === 0 && ['charge', 'full', 'clock'].includes(k)) {
    const prop = { charge: 'charging', full: 'full', clock: 'late' }[k]
    d[prop] = !d[prop]
    update()
    return
  }
  if (id >= 36) {
    if (widgetAct(d, k) === 'back') s.id = -1
  } else if (id < 0) nav(s, k)
  else if (d.reset) {
    if (k === 'enter') d.counts[d.row] = 0
    if (k === 'escape' || k === 'enter') d.reset = false
  } else if (k === 'escape') {
    if (d.running) d.time = elapsed(d)
    if (id === 4 || id === 34) {
      d.draft = d.saved
      d.message = ''
    }
    s.id = -1
  } else if (id === 5) {
    d.v++
    d.saved = k === ' ' ? 'Space' : k
  } else if (typing(s)) {
    if (k === 'enter') {
      if (id === 4) d.saved = d.draft
      if (id === 34) {
        if (/^[1-9][0-9]?$/.test(d.draft)) {
          d.saved = d.draft
          d.message = 'Saved'
        } else d.message = 'Enter a number from 1 to 99'
      }
      if (id === 22) {
        const a = d.draft.match(/^(\d{1,8})([+-])(\d{1,8})$/)
        d.saved = a ? String(Number(a[1]) + (a[2] === '+' ? 1 : -1) * Number(a[3])) : 'Try 17+5'
      }
    } else d.draft = edit(d.draft, k)
  } else if (id === 20) {
    if (k === 'r') d.reset = true
    if (['up', 'down'].includes(k)) d.row = mod(d.row + delta, 3)
    if (['left', 'right'].includes(k)) d.counts[d.row] = Math.min(999, Math.max(0, d.counts[d.row] + delta))
  } else if (id === 16 || id === 21) {
    if (k === ' ') {
      d.time = elapsed(d)
      d.start = performance.now()
      d.running = !d.running
    }
    if (k === 'r') {
      d.time = 0
      d.start = performance.now()
    }
  } else if (id === 17) d.v += delta
  else d.v = mod(d.v + delta, limits[id])
  update()
}
function shortcuts(s) {
  const id = s.id
  if (fullPage(id)) {
    const d = s.data[id]
    return d.placeholder
      ? ['escape']
      : d.page === 1
        ? ['up', 'down', 'backspace', 'enter', 'escape']
        : ['f', 'x', 'z', 'c', 'enter', ' ', 'escape']
  }
  if (id >= 36) return widgetKeys(s.data[id])
  if (id >= 0) {
    if (s.data[id].reset) return ['enter', 'escape']
    const list = {
      0: ['z', 'c', 'charge', 'full', 'clock'],
      4: ['type fxzc', 'backspace', 'enter'],
      5: ['f', 'x', 'z', 'c', 'enter'],
      12: ['f', 'x'],
      16: [' '],
      20: ['f', 'x', 'z', 'c', 'r'],
      21: [' ', 'r'],
      22: ['type 17+5', 'backspace', 'enter'],
      23: ['type key', 'backspace'],
      34: ['type 12', 'backspace', 'enter'],
    }
    return [...(list[id] || ['z', 'c']), 'escape']
  }
  return {
    groups: ['tab', 'f', 'x', 'z', 'c', 'enter', ' '],
    list: ['f', 'x', 'enter', ' ', 'escape'],
    filter: ['type text', 'type motion', 'backspace', 'up', 'down', 'enter', 'escape'],
  }[s.view]
}
function update() {
  ;[bg, tile, main, accent, txt, name, icon, on, sel] = palettes[+orange]
  const s = state(),
    id = s.id
  draw()
  const choice =
    id >= 0
      ? id
      : s.view === 'groups'
        ? null
        : s.view === 'filter'
          ? matches(s)[s.cursor]
          : members(s.group)[s.pos]
  $('status').textContent =
    id >= 0
      ? names[id]
      : s.view === 'filter'
        ? 'Search all demos'
        : s.view === 'groups'
          ? 'Browse categories'
          : groups[s.group]
  $('guide').textContent =
    id >= 0
      ? guide[id] + ' Esc goes back.'
      : {
          groups:
            'F/X/Z/C selects a category. Enter opens it. Tab switches between the original kit and proposed components. Space searches both.',
          list: 'F/X selects an example. Enter opens it. Space searches all categories.',
          filter:
            'Type a demo, category or kit function. Arrows select a result. Enter opens it. Esc returns.',
        }[s.view]
  const list = members(s.group)
  $('meta').textContent =
    choice == null
      ? groups[s.group] + '  /  ' + list.length + ' examples'
      : 'src/' + slug(choice) + '.' + $('language').value + '   ·   ' + topics[choice]
  $('lesson').textContent = choice == null ? list.map((i) => names[i]).join('  ·  ') : info[choice][1]
  if (s.view === 'filter' && choice == null) {
    $('meta').textContent = 'No matches'
    $('lesson').textContent = 'Backspace removes a character. Esc returns to browsing.'
  }
  $('source').href =
    'https://github.com/Qubik65536/qubix-os-cp0/blob/main/kit/' +
    (choice == null ? 'kit' : info[choice][0]) +
    '.zig'
  $('source').textContent = 'View kit source ↗'
  if (choice >= 36) {
    const ex = examples[choice - 36]
    $('source').href = 'https://gpui-kit.com/component/'
    $('source').textContent = 'GPUI Kit reference ↗'
    $('lesson').textContent = ex[5] + ' · ' + ex[4]
    if (id >= 36)
      $('guide').textContent = ex[2] + ' F/X cycles states. H toggles the usage guide. Esc goes back.'
  }
  $('keys').replaceChildren()
  function add(key, fn) {
    const b = document.createElement('button')
    b.textContent = key
    b.onclick = () => {
      b.blur()
      fn()
    }
    $('keys').append(b)
  }
  $('live').textContent = liveView ? 'Exit launcher' : 'Live launcher'
  $('badge').textContent =
    liveView || launcherIds.includes(id)
      ? 'ZIG LAUNCHER · SIMULATED STATUS'
      : id < 0 || kitIds.includes(id)
        ? 'ZIG WIDGETS · CATALOGUE PREVIEW'
        : 'INTERACTIVE SKETCH · ZIG BARS'
  $('scale').disabled = !(
    id < 0 ||
    standalone.includes(id) ||
    launcherIds.includes(id) ||
    kitIds.includes(id) ||
    liveView
  )
  if (liveView) {
    $('status').textContent = 'Launcher'
    $('guide').textContent =
      'Use F/X/Z/C, Space, Enter and Esc as on the launcher. Press Exit launcher to return to the catalogue.'
    $('meta').textContent = 'system/system.zig'
    $('lesson').textContent =
      'Launcher and kit code run locally in WebAssembly. The app tiles open placeholders.'
    $('source').textContent = 'View launcher source ↗'
    $('source').href = 'https://github.com/Qubik65536/qubix-os-cp0/blob/main/system/system.zig'
    for (const k of ['up', 'down', 'left', 'right', ' ', 'enter', 'escape'])
      add(k === ' ' ? 'Space' : k, () => act(k))
    return
  }
  const labels = {
    charge: 'Charging',
    clock: 'Clock',
    full: '100%',
    tab: 'Tab · Switch',
    h: 'H · Guide',
    enter: 'Enter',
    escape: 'Esc',
    backspace: 'Backspace',
    ' ': 'Space',
    up: '↑',
    down: '↓',
    f: 'F ↑',
    x: 'X ↓',
    z: 'Z ←',
    c: 'C →',
  }
  for (const k of shortcuts(s))
    add(labels[k] || k.toUpperCase(), () => {
      if (k.startsWith('type ')) {
        if (id < 0) s.q = ''
        else s.data[id].draft = ''
        for (const c of k.slice(5)) act(c)
      } else act(k)
    })
  if (id >= 0 && id < 36) {
    const d = s.data[id]
    if (fullPage(id)) {
      $('badge').textContent = 'ZIG LAUNCHER · FULL SCREEN'
      $('guide').textContent = d.placeholder
        ? 'Esc returns to the selected item.'
        : guide[d.page === 1 ? 3 : 2]
    }
    if (d.help) {
      $('keys').replaceChildren()
      $('badge').textContent = 'GUIDE · EXAMPLE PATH'
    } else if (standalone.includes(id)) {
      $('badge').textContent = d.context ? 'ZIG LAUNCHER · SAME STATE' : 'ZIG WIDGET · DEMO SKETCH'
      add(d.context ? 'Tab · Component' : 'Tab · Full screen', () => act('tab'))
    }
    add(
      d.help ? 'Back to demo' : typing(s) || (fullPage(id) && d.page === 1) ? 'F1 · Guide' : 'H · Guide',
      () => act('guide'),
    )
  }
  if (id >= 0)
    add('Restart demo', () => {
      delete s.data[id]
      openDemo(s, id)
      update()
    })
  $('seen').textContent = seen.size + ' / 72 OPENED'
  document.querySelectorAll('#library button,#controls button').forEach((b) => {
    const j = Number(b.dataset.id)
    b.classList.toggle('visited', seen.has(j))
    b.setAttribute('aria-pressed', id === j)
  })
}
groups.forEach((v, g) => {
  const div = document.createElement('div'),
    title = document.createElement('strong')
  title.textContent = v
  div.append(title)
  for (const i of members(g)) {
    const b = document.createElement('button')
    b.textContent = names[i]
    b.dataset.id = i
    b.onclick = () => {
      b.blur()
      liveView = false
      const s = state()
      if (s.id >= 0) {
        if (s.id < 36) s.data[s.id].help = false
        if (s.data[s.id].reset) act('escape')
        if (s.id >= 36) {
          s.data[s.id].help = false
          s.data[s.id].opened = false
        }
        act('escape')
      }
      s.group = g
      s.view = 'list'
      s.pos = members(g).indexOf(i)
      openDemo(s, i)
      update()
    }
    div.append(b)
  }
  $(g < 6 ? 'library' : 'controls').append(div)
})
document.addEventListener('keydown', (e) => {
  if (e.target.tagName === 'INPUT') return
  if (e.ctrlKey || e.altKey || e.metaKey || ['BUTTON', 'SELECT'].includes(e.target.tagName)) return
  if (!liveView && e.key === 'F1' && state().id >= 0 && state().id < 36) {
    e.preventDefault()
    act('guide')
    return
  }
  if (!liveView && standalone.includes(state().id) && e.key === 'Tab') {
    e.preventDefault()
    act('tab')
    return
  }
  if (
    !liveView &&
    e.key === 'Tab' &&
    !e.shiftKey &&
    state().id < 0 &&
    state().view === 'groups' &&
    e.target === document.body
  ) {
    e.preventDefault()
    act('tab')
    return
  }
  const k =
    {
      Escape: 'escape',
      Enter: 'enter',
      Backspace: 'backspace',
      ArrowUp: 'up',
      ArrowDown: 'down',
      ArrowLeft: 'left',
      ArrowRight: 'right',
    }[e.key] || e.key
  if (/^[ -~]$/.test(k) || ['escape', 'enter', 'backspace', 'up', 'down', 'left', 'right'].includes(k)) {
    e.preventDefault()
    act(k)
  }
})
$('theme').onclick = () => {
  orange = !orange
  $('theme').textContent = orange ? 'Default theme' : 'Orange theme'
  $('theme').blur()
  update()
}
$('reset').onclick = () => {
  $('reset').blur()
  reset()
}
$('language').onchange = () => {
  $('language').blur()
  update()
}
$('live').onclick = liveButton
$('scale').onclick = () => {
  zoom = 5 - zoom
  $('scale').textContent = zoom === 4 ? 'Device pixels' : 'Monitor pixels'
  $('scale').blur()
  update()
}
reset()
setInterval(() => {
  const s = state()
  if (liveView || s.id < 0 || s.data[s.id].help) return
  if (([16, 21].includes(s.id) && s.data[s.id].running) || (s.id === 50 && s.data[50].value)) draw()
}, 40)

const routes = {
  slider: 40,
  title: 0,
  hints: 1,
  message: 69,
  list: 3,
  tile: 2,
  battery: 18,
  caps: 19,
  status: 32,
  icons: 13,
  empty: 25,
  field: 4,
  dots: 24,
  rows: 3,
  tiles: 2,
  radio: 42,
  choices: 42,
  dialog: 52,
  button: 36,
  notification: 51,
}
if (Object.hasOwn(routes, location.hash.slice(1)))
  document.querySelector('[data-id="' + routes[location.hash.slice(1)] + '"]').click()
$('lookup').oninput = () => {
  const q = $('lookup').value.trim()
  const hits = matches({ q })
  for (const b of document.querySelectorAll('[data-id]')) b.hidden = !hits.includes(+b.dataset.id)
  for (const div of document.querySelectorAll('#library>div,#controls>div'))
    div.hidden = !div.querySelector('[data-id]:not([hidden])')
  $('result').textContent = hits.length + ' found'
}
$('lookup').onkeydown = (e) => {
  e.stopPropagation()
  if (e.key === 'Escape') {
    $('lookup').value = ''
    $('lookup').oninput()
    $('lookup').blur()
  } else if (e.key === 'Enter') {
    const id = matches({ q: $('lookup').value.trim() })[0]
    if (id !== undefined) {
      $('lookup').blur()
      document.querySelector('[data-id="' + id + '"]').click()
      if (id === 36 && $('lookup').value.trim().toLowerCase() === 'toggle') {
        state().data[id].level = 1
        update()
      }
    }
  }
}
