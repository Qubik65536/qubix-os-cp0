// Launcher tour sketches. Keep the feature examples separate from Linux setup.
const groups = ['Home', 'Typing', 'Apps', 'Sharing', 'Sensors', 'Tools']
// Each stop has a short explanation that also fits the device at 320 × 170.
const stops = [
  [
    'home',
    'Turn the page',
    'Move with F X Z C. Cross the edge.',
    'The title bar shows status. Look below the six tiles for key hints and page dots. Move right three times to see the next page.',
    'c c c',
    'live',
  ],
  [
    'style',
    'Lock and unlock',
    'Hold Tab. Tap Tab, then Enter.',
    'Move right with C. Hold Tab for 0.6 seconds to lock. Release it, then tap Tab and press Enter to return to the same tile. To compare themes, open Theme and key sounds and select the Theme row.',
    'Hold-Tab Tab Enter',
    'live',
  ],
  [
    'quick',
    'Quick Controls',
    'D opens six controls on Home.',
    'Press D. Use F/X to move and Z/C to adjust the selected row. Esc returns to the same tile. Preview Settings shows how to swap Airplane with EXT power.',
    'd Settings 3',
    'live controls quick-order quick-swap',
  ],
  [
    'settings',
    'Settings',
    'Open Display. Check the timeout.',
    'Each category shows its current values. Open Display and look at the timeout before changing it.',
    'Enter',
    'settings settings-display',
  ],
  [
    'search',
    'The Qubix prompt',
    'Space opens Search. Type ssh.',
    'On Home, F/X/Z/C move the selection. In the ~$ field those letters type. Try ssh, Backspace and other letters. Use the arrow keys for Fn navigation.',
    'Space s s h',
    'live',
  ],
  [
    'input',
    'One field, two inputs',
    'Ctrl+Space, shijie, 1, Ctrl+Space.',
    'Keep “Hello ” in place. Switch to CN and type shijie. Pick 1 for 世界. Switch back to EN and add !. English and Simplified Chinese Pinyin are both available everywhere you type.',
    'Ctrl+Space s h i j i e 1 Ctrl+Space !',
    'input',
  ],
  [
    'editor',
    'Editor',
    'Enter edits. Ctrl+F finds text.',
    'View uses letters for navigation. Enter changes to Edit. Try finding the next occurrence of square in a Zig document.',
    'Enter Ctrl+F',
    'editor-view editor find',
  ],
  [
    'calc',
    'Calculator',
    'Open the tools and plot a curve.',
    'History keeps earlier expressions. Follow the sample from the tools list to a graph of the square function, then read the value at x = 2.',
    'Tab Plot',
    'calc calc-tools graph',
  ],
  [
    'store',
    'Find apps in Store',
    'C twice, then Space and N42.',
    'Browse, Installed and Updates share an update count. Move through the tabs, then search by share code N42 for Field Notes. The Store uses sample data here.',
    'c c Space n 4 2',
    'store-browse store-installed store-updates store-find',
  ],
  [
    'pins',
    'Shortcuts and favourites',
    'Compare 2 and 7 on both Home pages.',
    'Plain numbers 1–6 follow the visible tiles. A filled badge marks a favourite. Keys 7, 8, 9 and 0 always open the same app across pages.',
    '2 Escape 7 Escape c c c 2 Escape',
    'live',
  ],
  [
    'switch',
    'App switcher',
    'Open the strip. Z twice, then Enter.',
    'Switch apps without losing your work. This example starts with six apps open. The centre preview shows the selected app, its task and memory use.',
    'Switcher z z Enter',
    'switcher',
  ],
  [
    'connections',
    'Network tools',
    'Local IP, SSH and Tailscale.',
    'Compare local network status, saved outbound SSH connections and Tailscale devices. T shows the saved networks. These are example screens.',
    'SSH Tailscale t',
    'network-ip ssh-saved tailscale-devices tailscale-networks',
  ],
  [
    'messages',
    'Messages and Radio',
    'Tab changes from Chat to Radio.',
    'Watch a message appear during a simulated voice turn. Chat keeps the draft and the incoming text. Both features use the LoRa cap.',
    'Tab Incoming',
    'lora-chat lora-radio lora-text',
  ],
  [
    'nfc',
    'NFC cards',
    'Read the note. Press S to share.',
    'The CC1101 cap also supports NFC. See a sample note, then compare writing a tag with sharing by tap. No tag is written.',
    's',
    'nfc-read nfc-share',
  ],
  [
    'camera',
    'Camera',
    '7 zooms in. 5 zooms out.',
    'Compare the framing and the zoom marker. The unobstructed centre is the viewfinder. The right strip holds the shutter and last photo.',
    '7 5',
    'camera-full camera-zoom camera-full',
  ],
  [
    'keyboard',
    'Keyboard and mouse',
    'Try a USB keyboard connection.',
    'Choose a USB cable or a Bluetooth destination, then compare the remote control modes. No keys leave this sketch.',
    'Enter Modes',
    'keyboard-devices keyboard-usb keyboard-modes',
  ],
  [
    'gps',
    'GPS track',
    'Z/C moves between data pages.',
    'The trail stays visible as you move between Motion, Position and Trip. This example uses simulated data for the LoRa cap.',
    'c c',
    'gps-track gps-position gps-trip',
  ],
  [
    'scope',
    'Audio scope',
    'Compare the three views with C.',
    'Tuner shows pitch, Waveform shows clipping and Spectrum shows the frequency peaks. The readings are simulated.',
    'c c',
    'scope-tuner scope-wave scope-spectrum',
  ],
  [
    'radio',
    'Sub-GHz listener',
    'Compare levels, scope and bursts.',
    'The CC1101 listener compares channels, follows signal strength and lists recent bursts. These are sample readings.',
    'c c',
    'sub-ghz-levels sub-ghz-scope sub-ghz-bursts',
  ],
  [
    'ir',
    'Infrared remote',
    'N opens the next six buttons.',
    'Each remote has its own pages. Compare an empty Mute button with a saved Back command. The example sends no infrared signal.',
    'n',
    'ir ir-more',
  ],
  [
    'terminal',
    'Linux terminal',
    'F6 switches between 40 and 80 cols.',
    'Terminal opens the local Linux shell. Compare the narrow shell with an example of a wide report after panning. SSH separately opens a remote session.',
    'F6',
    'terminal terminal-wide',
  ],
  [
    'python',
    'Run a script',
    'Enter runs the selected script.',
    'Run the sample conversion and read the exit status. The real design opens a script in Editor with E. No code runs here.',
    'Enter',
    'python-scripts python-output',
  ],
  [
    'sound',
    'Recorder and Tracker',
    'Save a take. Try a step pattern.',
    'Follow a simulated recording into Timed Notes, where a line points back to audio. Then look at how the tracker arranges four parts over 16 steps.',
    'r Tracker',
    'recorder timed-notes tracker',
  ],
  [
    'games',
    'Games and demos',
    'See Trace, Bank Shot and Key Lab.',
    'Follow a circuit, bounce a beam and inspect key presses. These are three separate apps. Step through their design sketches.',
    'Next Next',
    'trace bank-shot key-lab',
  ],
].map(([id, title, tip, explain, sequence, frames]) => ({
  id,
  title,
  tip,
  explain,
  keys: sequence.split(' '),
  frames: frames.split(' '),
}))
// How to reach the feature outside the tour. Reference examples stay separate from proposed Qubix keys.
const instructions = {
  home: [
    'Hold Esc for 0.6 seconds to reach Home.',
    'Use F/X to change rows and Z/C to move across the grid.',
    'At the edge, C turns the page. Enter opens the selected tile.',
  ],
  style: [
    'Select a tile. Hold Tab for 0.6 seconds to lock.',
    'Release Tab. Tap it once, then press Enter to unlock.',
    'For colours, open Theme and key sounds and choose Theme.',
  ],
  quick: [
    'On Home press D. Use F/X to pick a row and Z/C to adjust it.',
    'To change the six rows, open Quick Controls in Settings.',
    'Pick 3 then 7 to swap Airplane and EXT power. Esc cancels a pick.',
  ],
  settings: [
    'On Home select Settings and press Enter.',
    'Open Display. Find Screen timeout with F/X.',
    'Use Z/C to change the value. Esc returns to the categories.',
  ],
  search: [
    'Press Space on Home and type part of a name, such as ssh.',
    'Use Fn+F or Fn+X to move while letters still type.',
    'Enter opens a match. Esc returns to the same Home tile.',
  ],
  input: [
    'In a text field press Ctrl+Space to switch to Pinyin.',
    'Type shijie and press 1 to choose the first candidate.',
    'Esc cancels spelling. Ctrl+Space switches back to English.',
  ],
  editor: [
    'Open a file in Editor. It starts in View. Enter starts editing.',
    'Ctrl+F opens Find. Type a word to locate it.',
    'Ctrl+S saves. Esc from Edit keeps the draft in View.',
  ],
  calc: [
    'In Calculator enter square(x) = x^2 to define a function.',
    'Press Tab, type plot and press Enter to insert the example.',
    'Press Enter again to draw it. At x = 2 the height is 4.',
  ],
  store: [
    'Open Store on Browse. Use Z/C to reach Installed or Updates.',
    'Press Space on any tab. Type an app name or a code like N42.',
    'Enter opens details. Esc returns to the tab you came from.',
  ],
  pins: [
    'No setup for 1-6. Count across each row. Key 2 opens Files here.',
    'In w3z315, select a tile. Tap Tab, choose "Put on slot" and press 7.',
    'Messages is already pinned to 7 in this example. Try it on both pages.',
  ],
  switch: [
    'Start GPS recording. Open Editor while GPS runs in the background.',
    'In an app, Gh0st uses Fn+Tab. Here choose Preview / Switcher.',
    'Z/C browses. Enter resumes. Esc cancels and keeps your draft.',
  ],
  connections: [
    'In Network select Wi-Fi or Ethernet to check the local connection.',
    'Open SSH to connect out to a saved computer.',
    'In Tailscale press T to see saved networks. One is active at a time.',
  ],
  messages: [
    'Messages uses the LoRa cap. The tour simulates a connected pair.',
    'In Chat type a message and press Enter. Tab switches to Radio.',
    'Hold Space to talk. Release to listen. Tab returns to Chat.',
  ],
  nfc: [
    'Open NFC with the CC1101 cap. The tour supplies a sample tag.',
    'Bring a tag close to read it. Review its content first.',
    'Press S to share. Choose writing a tag or sharing by tap.',
  ],
  camera: [
    'Open Camera. Use 7 to zoom in and 5 to zoom out.',
    'Pan with F/X/Z/C. Enter or 6 takes the picture.',
    'Press 8 for the gallery. Z/C browses and Esc returns.',
  ],
  keyboard: [
    'Open Keyboard and mouse. Choose USB cable or Bluetooth LE.',
    'Follow the USB setup prompt or pair the computer over Bluetooth.',
    'When connected, press Ctrl+Esc to choose a mode. Key 2 is Mouse.',
  ],
  gps: [
    'Open GPS with the LoRa cap. Check the fix on Motion.',
    'Enter starts recording. This example is already recording.',
    'Use Z/C for Position and Trip. Enter stops the recording.',
  ],
  scope: [
    'Open Audio scope. The microphone supplies all three views.',
    'Play a steady note. Use Z/C for Tuner, Waveform and Spectrum.',
    'Press Space to freeze a sample. Press it again to resume.',
  ],
  radio: [
    'Open the Sub-GHz listener with the CC1101 cap.',
    'Use Z/C to compare Levels, Scope and Bursts.',
    'The tour uses example signals. No receiver is needed here.',
  ],
  ir: [
    'In Infrared remote choose a button. Press L to learn.',
    'Press the matching key on the original remote. Enter saves.',
    'Enter sends a saved command. N changes page. R changes remote.',
  ],
  terminal: [
    'Open Terminal to start the local Linux shell.',
    'Type a command and press Enter. F6 switches between 40 and 80 columns.',
    'For a shell on another computer, open SSH instead.',
  ],
  python: [
    'Open Python. Choose a recent script or start a new one in Editor.',
    'Ctrl+S saves a new script. Enter runs the selected script.',
    'Choose Interactive prompt to try one line at a time.',
  ],
  sound: [
    'In Recorder press R to record. Press R again to save.',
    'Choose a Timed Notes line. Enter plays from that moment.',
    'Open Tracker separately. Space starts or stops its loop.',
  ],
  games: [
    'Choose Trace, Bank Shot or Key Lab from Home. Each opens separately.',
    'In Trace use F/X/Z/C to connect the contacts.',
    'In Key Lab press keys and use Space to replay the last eight.',
  ],
}
const stopIndex = (id) => stops.findIndex((stop) => stop.id === id)
const allStops = stops.map((_, i) => i)
const groupSize = stops.length / groups.length
const groupStops = (i) => allStops.slice(i * groupSize, (i + 1) * groupSize)
const tourViews = ['typing', 'library', 'topics', 'card', 'demo', 'how', 'end']
const pictures = {}
const loaded = Promise.all(
  Object.entries(assets.screens).map(([key, src]) => {
    const image = new Image()
    pictures[key] = image
    return new Promise((resolve, reject) => {
      image.onload = () => resolve()
      image.onerror = () => reject(new Error('Missing tour sketch ' + key))
      image.src = 'data:image/png;base64,' + src
    })
  }),
)
const stopOf = (d) => stops[d.stop]
const route = (d) => (d.browsing ? groupStops(d.group) : allStops)
const tourNext = (d) => (personal(d) ? 'Home' : 'OS setup')
const newTrial = () => ({
  pos: 0,
  typed: '',
  cn: false,
  spell: '',
  candidatePage: 0,
  keys: [],
  focus: 'home',
  search: false,
  tab: 0,
})
function openStop(d, i) {
  d.stop = i
  d.group = Math.floor(i / groupSize)
  d.trial = newTrial()
  if (stops[i].id === 'pins') d.trial.tried = new Set()
  if (stops[i].id === 'quick') d.trial.controls = { row: 4, values: [1, 0, 0, 0, 70, 40] }
  if (stops[i].id === 'input') d.trial.typed = 'Hello '
  visit(d, 'demo')
}
function library(d) {
  d.browsing = true
  visit(d, 'library', d.group)
}
function startTour(d) {
  d.browsing = false
  d.group = 0
  openTyping(d, 0)
}
function leaveTour(d) {
  d.finished = true
  if (personal(d)) visit(d, 'home')
  else openStep(d, needed(d)[0] || 'review')
}
function advance(d) {
  const list = route(d),
    i = list.indexOf(d.stop)
  if (!d.browsing && i + 1 === list.length / 2) openTyping(d, 1)
  else if (i >= 0 && i + 1 < list.length) openStop(d, list[i + 1])
  else if (d.browsing) library(d)
  else openTyping(d, 2)
}
function instruction(d) {
  const t = d.trial
  if (t.tried) {
    if (t.focus === 'app') return 'Escape'
    if (!t.tried.has('0:2')) return t.page ? 'z' : '2'
    if (!t.tried.has('7')) return '7'
    if (!t.tried.has('1:2')) return t.page ? '2' : 'c'
    return
  }
  return stopOf(d).keys[t.pos]
}
const syllables = {
  shijie: ['世界', '时节', '视界', '使节', '石阶', '师姐', '十届', '十节', '市界', '诗节', '世杰', '试解'],
  nihao: ['你好', '拟好', '你号'],
}
function composer(t, k, limit = 24) {
  if (k === 'Ctrl+Space') {
    if (t.spell) return 'Pick a candidate or cancel the spelling with Esc before switching.'
    t.cn = !t.cn
  } else if (k === 'Backspace') {
    if (t.spell) t.spell = t.spell.slice(0, -1)
    else t.typed = t.typed.slice(0, -1)
    t.candidatePage = 0
  } else if (k === 'Escape' && t.spell) {
    t.spell = ''
    t.candidatePage = 0
  } else if (k === 'Enter' && t.spell) {
    t.typed += t.spell
    t.spell = ''
    t.candidatePage = 0
  } else if (t.spell && ['ArrowLeft', 'ArrowRight'].includes(k)) {
    if (syllables[t.spell]?.length > 6) t.candidatePage ^= 1
  } else if (t.spell && /^[1-6 ]$/.test(k)) {
    const word = syllables[t.spell]?.[6 * t.candidatePage + (k === ' ' ? 0 : Number(k) - 1)]
    if (!word) return 'Try shijie or nihao in this sample dictionary.'
    t.typed += word
    t.spell = ''
    t.candidatePage = 0
  } else if (t.cn && /^[a-z]$/i.test(k) && t.spell.length < 10) {
    t.spell += k.toLowerCase()
    t.candidatePage = 0
  } else if (!t.spell && /^[ -~]$/.test(k) && t.typed.length < limit) t.typed += k
}
function inputPicture(t) {
  bars(
    'files / rename ' + (t.cn ? 'CN' : 'EN'),
    t.spell ? '1-6|pick|fn z/c|page|esc|cancel' : '^spc|input|ent|rename|esc|back',
  )
  text(12, 32, 'Rename folder', name)
  text(12, 54, 'Current name', txt)
  right(54, 'Drafts', name)
  const y = t.spell ? 73 : 83
  rect(4, y, 312, 25, tile)
  text(12, y + 6, 'name', accent)
  composeLine(t, y, 52)
}
function composeLine(t, y, x = 36) {
  const words = syllables[t.spell] || []
  rect(x, y + 1, 310 - x, 21, tile)
  const glyph = (x, y, s, c) => {
    ctx.font = '14px system-ui'
    ctx.fillStyle = c
    ctx.fillText(s, x, y + 12)
  }
  const cells = (c) => (c.charCodeAt(0) > 127 ? 16 : 8)
  const chars = Array.from(t.typed)
  let width = chars.reduce((n, c) => n + cells(c), 0) + 8 * t.spell.length
  while (width > 248) width -= cells(chars.shift())
  for (const ch of chars) {
    if (cells(ch) === 8) text(x, y + 6, ch, name)
    else glyph(x, y + 5, ch, name)
    x += cells(ch)
  }
  text(x, y + 6, t.spell, accent)
  rect(x, y + 20, t.spell.length * 8, 1, accent)
  rect(x + 8 * t.spell.length, y + 5, 2, 15, accent)
  if (!t.spell) return
  // Slide the two rows above a low field so they never cover the hint bar.
  ctx.save()
  ctx.translate(0, (y > 80 ? y - 50 : y + 26) - 99)
  x = Math.min(x, 92)
  rect(x, 99, 224, 48, main)
  rect(x + 1, 100, 222, 46, tile)
  if (!words.length) {
    text(x + 8, 116, 'shijie  /  nihao', txt)
    ctx.restore()
    return
  }
  words.slice(t.candidatePage * 6, t.candidatePage * 6 + 6).forEach((word, i) => {
    const left = x + 6 + (i % 3) * 60,
      top = 104 + Math.floor(i / 3) * 20
    if (!i) rect(left - 2, top - 2, 55, 19, sel)
    const ink = !i && !orange ? on : name
    text(left, top, String(i + 1), i ? accent : ink)
    glyph(left + 13, top, word, ink)
  })
  text(x + 193, 105, 1 + t.candidatePage + '/' + Math.ceil(words.length / 6), txt)
  ctx.restore()
}
function picture(key) {
  ctx.drawImage(pictures[key], 0, 0, 320, 170)
}
// All examples depicting the running Home screen route device input through Zig.
// Keep a separate history for each sketch since painting a card resets the renderer.
const directions = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' }
const liveView = (d) =>
  d.view === 'home' ||
  (d.view === 'demo' && stopOf(d).frames[Math.min(d.trial.pos, stopOf(d).frames.length - 1)] === 'live')
const locked = (t) => t.focus === 'locked' || t.focus === 'ready'
const favourites = [
  ['', '0', '9', '', '8', ''],
  ['', '7', '', ''],
]
function badges() {
  favourites[z.homePage()].forEach((key, i) => {
    const x = 4 + (i % 3) * 105,
      y = 22 + Math.floor(i / 3) * 66
    text(x + 84, y + 6, String(i + 1), i === z.homeSelection() && !orange ? on : txt)
    if (key) {
      rect(x + 56, y + 4, 18, 18, accent)
      text(x + 61, y + 6, key, bg)
    }
  })
}
function restoreLauncher(t) {
  startFrame()
  for (const k of t.keys) {
    if (typeof k === 'object') z.previewTile(k.page, k.index)
    else if (k === 'Hold-Tab' || k === 'Hold-Esc') {
      const name = k === 'Hold-Tab' ? 'tab' : 'esc'
      send('key down ' + name)
      z.wait(600)
      send('key up ' + name)
    } else keyToZig(k)
  }
  return ['home', 'search', 'app', 'locked', 'ready'][z.view()]
}
function launcherKey(d, k) {
  const t = d.trial
  const id = d.view === 'home' ? null : stopOf(d).id
  const before = t.focus
  const raw = k === 'Space' ? ' ' : k
  const native = directions[k] || raw.toLowerCase()
  if (before === 'home' && id === 'quick' && native === 'd') {
    t.pos = 1
    return
  }
  if (before === 'home' && id === 'pins' && /^[0-9]$/.test(raw)) {
    restoreLauncher(t)
    const page = /^[1-6]$/.test(raw) ? z.homePage() : favourites.findIndex((row) => row.includes(raw))
    const index = /^[1-6]$/.test(raw) ? Number(raw) - 1 : favourites[page].indexOf(raw)
    if (index >= favourites[page].length) return
    t.tried.add(raw === '7' ? raw : page + ':' + raw)
    t.keys.push({ page, index })
  } else if (k === 'Hold-Tab' || k === 'Hold-Esc') t.keys.push(k)
  else if (
    before === 'search' &&
    (raw === 'Ctrl+Space' || t.spell || raw === 'Backspace' || raw.length === 1)
  ) {
    const previous = t.typed
    d.error = composer(t, raw) || ''
    if (d.error) return
    if (t.typed !== previous) {
      if (raw === 'Backspace') t.keys.push('backspace')
      else
        for (const ch of t.typed.slice(previous.length))
          t.keys.push(ch.charCodeAt(0) < 128 ? ch.toLowerCase() : '?')
    }
  } else if (native.length === 1 || directions[k] || ['enter', 'tab', 'escape', 'backspace'].includes(native))
    t.keys.push(native)
  else return
  t.focus = restoreLauncher(t)
  t.search = t.focus === 'search'
  if (t.focus !== 'search' && !locked(t)) {
    t.typed = ''
    t.cn = false
    t.spell = ''
    t.candidatePage = 0
  }
  if (!id) return
  if (id === 'style') {
    if (locked(t)) t.pos = t.focus === 'ready' ? 2 : 1
    else if (before === 'ready') t.pos = 3
  } else if ((id === 'home' || id === 'pins') && t.focus === 'home') {
    t.page = z.homePage()
    t.pos = t.page ? 3 : z.homeSelection() % 3
  } else if (id === 'search' && !locked(t)) {
    const query = t.typed.toLowerCase()
    t.pos = t.search ? 1 + ('ssh'.startsWith(query) ? query.length : 0) : 0
  }
}
function quickPanel({ row, values }) {
  bars('quick controls', 'f/x|move|z/c|adjust|esc|back')
  const labels = ['wi-fi', 'bluetooth', 'airplane', 'mute', 'brightness', 'volume']
  values.forEach((v, i) => {
    const y = 21 + i * 22,
      hit = i === row,
      fg = box(4, y, 312, 20, hit)
    text(14, y + 4, labels[i], fg)
    if (i < 4) {
      rect(225, y + 4, 25, 11, bg)
      rect(v ? 239 : 227, y + 6, 9, 7, v ? accent : txt)
      text(281, y + 4, v ? 'on' : 'off', fg)
    } else {
      const width = Math.round((129 * v) / 100)
      rect(122, y + 8, 129, 5, bg)
      rect(122, y + 8, width, 5, hit ? accent : icon)
      rect(120 + width, y + 6, 4, 9, fg)
      text(305 - String(v + '%').length * 8, y + 4, v + '%', fg)
    }
  })
}
// Keep the order and neighbouring previews from the two agreed switcher sketches.
const tasks = [
  ['editor', 'Editor', 'main.zig *', '18 MB'],
  ['terminal', 'Terminal', 'Shell', '12 MB'],
  ['store-browse', 'Store', 'Browse', '21 MB'],
  ['calc', 'Calculator', 'History', '9 MB'],
  ['gps-track', 'GPS', 'Recording', '16 MB'],
  ['settings', 'Settings', 'Display', '8 MB'],
]
function switcherScreen(t) {
  const i = t.selection
  if (i == null) return picture(tasks[t.origin ?? 0][0])
  if (i === 0 || i === 4) return picture(i === 0 ? 'switch-editor' : 'switch-gps')
  bars('switcher  ' + (i + 1) + '/6', 'z/c|move|ent|resume|esc|back')
  for (const offset of [-1, 0, 1]) {
    const x = 60 + 207 * offset
    rect(x, 23, 200, 108, offset ? main : accent)
    ctx.save()
    if (offset) ctx.globalAlpha = 0.45
    ctx.drawImage(pictures[tasks[next(i + offset, tasks.length)][0]], x + 2, 25, 196, 104)
    ctx.restore()
  }
  text(6, 136, tasks[i][1], name)
  text(113, 136, tasks[i][2], txt)
  right(136, tasks[i][3], accent)
}
function switcherKey(t, key) {
  if (t.selection == null) {
    if (key !== 'switcher') return
    t.selection = t.origin ?? 0
  } else if (key === 'escape' || key === 'enter') {
    if (key === 'enter') t.origin = t.selection
    t.selection = null
    t.pos = t.origin === 4 ? 4 : 0
    return
  } else if (key === 'z' || key === 'c')
    t.selection = next(t.selection + (key === 'z' ? -1 : 1), tasks.length)
  t.pos = t.selection === 4 ? 3 : t.selection === 5 ? 2 : 1
}
function drawDemo(d) {
  const t = d.trial,
    stop = d.view === 'home' ? null : stopOf(d)
  if (stop?.id === 'input') return inputPicture(t)
  if (stop?.id === 'switch') return switcherScreen(t)
  if (stop?.id === 'quick' && t.pos === 1) return quickPanel(t.controls)
  if (t.search && (t.cn || /[^ -~]/.test(t.typed))) {
    const title = stop?.id === 'store' ? 'store / find' : 'search'
    ctx.putImageData(
      raster(3, 0, [
        title + (t.cn ? ' CN' : ' EN'),
        t.spell ? '1-6|pick|fn z/c|page|esc|cancel' : '^spc|input|esc|back',
        '',
      ]),
      0,
      0,
    )
    rect(0, 46, 320, 106, bg)
    text(10, 110, 'No matching sample', txt)
    composeLine(t, 22)
    return
  }
  if (!stop || stop.frames[Math.min(t.pos, stop.frames.length - 1)] === 'live') {
    restoreLauncher(t)
    ctx.putImageData(raster(0), 0, 0)
    if (stop?.id === 'pins' && t.focus === 'home') badges()
    return
  }
  if (stop.id === 'store') {
    if (!t.search) return picture(stop.frames[t.tab])
    if (t.typed.toUpperCase() === 'N42') return picture('store-find')
    const match = t.typed && 'field notes'.includes(t.typed.toLowerCase())
    ctx.putImageData(
      raster(3, 0, ['store / find EN', 'ent|details|esc|back', t.typed, match ? 'Field Notes' : '']),
      0,
      0,
    )
    rect(0, match ? 74 : 46, 320, match ? 78 : 106, bg)
    if (!match) text(10, 60, t.typed ? 'No matching sample' : 'Type N42 or Field Notes', txt)
    return
  }
  picture(stop.frames[Math.min(t.pos, stop.frames.length - 1)])
}
function tryKey(d, k) {
  const t = d.trial,
    stop = stopOf(d),
    expect = instruction(d)
  const raw = k === 'Space' ? ' ' : k
  const move = { ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }
  const key = (move[raw] || raw).toLowerCase()
  if (stop.id === 'switch') return switcherKey(t, key)
  const match = expect && (expect === 'Space' ? raw === ' ' : key === expect.toLowerCase())
  if (stop.id === 'quick' && t.pos === 1 && ['f', 'x', 'z', 'c'].includes(key)) {
    const { row, values } = t.controls
    if (key === 'f' || key === 'x') t.controls.row = next(row + (key === 'f' ? -1 : 1), values.length)
    else
      values[row] =
        row < 4 ? Number(key === 'c') : Math.max(0, Math.min(100, values[row] + (key === 'c' ? 10 : -10)))
    return
  }
  if (stop.id === 'input' || t.search) {
    if (raw === 'Escape' && !t.spell) {
      t.search = false
      t.typed = ''
      t.keys = []
      t.cn = false
      t.pos = stop.id === 'store' ? t.tab : 0
      return
    }
    d.error = composer(t, raw) || ''
    if (d.error) return
  } else if (stop.id === 'messages' && raw === 'Tab') {
    t.pos = t.pos ? 0 : 1
    return
  } else if (stop.id === 'store') {
    if (raw === ' ') t.search = true
    else if (['z', 'c'].includes(key)) t.tab = next(t.tab + (key === 'z' ? -1 : 1), 3)
  } else if (['gps', 'radio', 'scope'].includes(stop.id) && ['c', 'z'].includes(key)) {
    t.pos = next(t.pos + (key === 'c' ? 1 : -1), stop.frames.length)
    return
  } else if (!match) {
    if (expect) d.error = 'Try ' + expect + ' for this example.'
    return
  }
  if (stop.id === 'store') {
    const code = t.typed.toLowerCase()
    t.pos = t.search ? 3 + (code === 'field notes' ? 3 : 'n42'.startsWith(code) ? code.length : 0) : t.tab
  } else if (match) t.pos++
}
// Preserve the live trial while reading the guide. Esc unwinds the innermost layer first.
function escapeTarget(d) {
  const t = d.trial
  if (locked(t)) return ''
  if (t.selection != null) return 'cancel'
  if (t.spell) return 'cancel'
  if (t.search) return stopOf(d).id === 'store' ? 'store' : 'home'
  if (t.focus === 'app') return 'home'
  if (t.controls && t.pos) return t.pos === 1 ? 'home' : 'back'
  return 'guide'
}
function practiseExample(d, k) {
  const t = d.trial
  if (k === 'Escape' && escapeTarget(d) === 'guide') return visit(d, 'card')
  if (liveView(d)) launcherKey(d, k)
  else if (k === 'Escape' && t.controls) t.pos--
  else tryKey(d, k)
  // A new attempt earns its own completion, even on a previously visited topic.
  if (t.complete || instruction(d) || locked(t)) return
  t.complete = true
  d.seen.add(d.stop)
  if (d.autoGuide) visit(d, 'card')
}
function tourKey(d, k) {
  const key = { ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }[k] || k
  if (k === 'finish') return leaveTour(d)
  if (k === 'explore') return library(d)
  if (k === 'how' || (d.view === 'card' && k === '?')) {
    d.howFrom = d.view
    return visit(d, 'how')
  }
  if (k === 'guide' || k === 'look') {
    d.returnTo = d.view
    d.returnRow = d.row
    openStep(d, k)
    return
  }
  switch (d.view) {
    case 'typing':
      return typingKey(d, k)
    case 'library':
      if (k === 'Escape') visit(d, 'end')
      else if (k === 'Enter') {
        d.group = d.row
        visit(d, 'topics')
      } else if ('fxzc'.includes(key)) d.row = next(d.row + { f: -3, x: 3, z: -1, c: 1 }[key], 6)
      break
    case 'topics':
      if (k === 'Escape') library(d)
      else if (k === 'Enter') openStop(d, d.group * groupSize + d.row)
      else if (['f', 'x'].includes(key)) d.row = next(d.row + (key === 'x' ? 1 : -1), groupSize)
      break
    case 'how':
      if (k === 'Escape') visit(d, d.howFrom)
      break
    case 'card':
      if (k === 'Escape') visit(d, 'demo')
      else if (k === 'Tab' || k === 'advance') advance(d)
      else if (k === 'Enter') library(d)
      break
    case 'demo':
      if (k === 'advance') return advance(d)
      return practiseExample(d, k)
    case 'end':
      if (k === 'Escape') library(d)
      else if (k === 'Enter') {
        if (d.row === 0) leaveTour(d)
        else if (d.row === 1) library(d)
        else tourKey(d, d.row === 2 ? 'guide' : 'look')
      } else if (['f', 'x'].includes(key)) d.row = next(d.row + (key === 'x' ? 1 : -1), 4)
  }
}
const isPreview = (k) => k && /^(?:[A-Z][a-z]+|SSH)$/.test(k) && !['Tab', 'Space', 'Enter'].includes(k)
function practiceHint(d) {
  const t = d.trial,
    id = stopOf(d).id,
    goal = instruction(d)
  if (locked(t)) return ''
  if (t.selection != null) return 'z/c|move|ent|resume'
  if (t.spell) return syllables[t.spell] ? '1-6|pick|fn z/c|page' : 'del|erase'
  if (t.focus === 'app') return ''
  if (t.search && !['store', 'search'].includes(id)) return '^spc|input'
  if (t.controls && t.pos === 1) return 'f/x|move|z/c|adjust'
  if (t.complete) {
    if (t.search) return 'del|erase'
    if (stopOf(d).frames[0] === 'live' && !(t.controls && t.pos)) return 'fxzc|move|ent|open'
    if (['gps', 'scope', 'radio', 'store'].includes(id)) return 'z/c|views'
    return ''
  }
  if (id === 'pins') return { 2: '2|tile two', 7: '7|messages', c: 'c|page two', z: 'z|page one' }[goal]
  if (id === 'home') return 'c|right x' + (3 - t.pos) + '|z|left'
  if (id === 'style') return 'hold tab|lock'
  if (id === 'search' && t.search)
    return t.typed && !'ssh'.startsWith(t.typed.toLowerCase()) ? 'del|erase' : goal + '|type ssh'
  if (id === 'input' && t.cn && !t.typed.includes('世界')) return 's|start shijie'
  if (id === 'input' || (id === 'store' && t.search))
    return goal === 'Ctrl+Space' ? '^spc|switch' : goal + '|type'
  if (isPreview(goal)) return ''
  const action = {
    Space: 'search',
    Enter: 'open',
    Tab: 'switch',
    d: 'controls',
    c: 'next',
    z: 'left',
    'Ctrl+F': 'find',
    F6: 'width',
    s: 'share',
    n: 'next',
    r: 'record',
    t: 'networks',
    7: 'zoom in',
    5: 'zoom out',
    3: 'select',
  }
  return goal.toLowerCase() + '|' + (action[goal] || 'try')
}
// Make the mode change visible before Tab and Enter take on guide actions.
const takeaways = {
  home: 'You reached page 2. Z goes back across the edge.',
  style: 'Unlocking keeps your place.',
  quick: 'Settings lets you swap controls in the six rows.',
  settings: 'Display shows when the screen sleeps.',
  search: 'In Search, letters type. On Home, C moves right.',
  input: 'Ctrl+Space changes input and keeps the same text.',
  editor: 'Ctrl+F finds text while editing.',
  calc: 'The curve shows y = 4 at x = 2.',
  store: 'A share code can find an app by itself.',
  pins: 'Key 2 follows the page. Key 7 stays with Messages.',
  switch: 'GPS keeps tracking while you edit.',
  connections: 'T shows your saved networks.',
  messages: 'Chat can reach you during a call.',
  nfc: 'You can read a tag or share a note.',
  camera: 'Use 7 to zoom in and 5 to zoom out.',
  keyboard: 'Switch modes to control a pointer or type.',
  gps: 'The trail stays in view across pages.',
  scope: 'Spectrum shows the frequency peaks.',
  radio: 'Compare bursts with signal levels.',
  ir: 'Each remote has its own pages.',
  terminal: 'F6 switches the terminal width.',
  python: 'Check the output and exit status after each run.',
  sound: 'Timed notes link text to a moment in a recording.',
  games: 'Key Lab shows the keys you press.',
}
function recap(d) {
  const stop = stopOf(d),
    done = d.trial.complete
  const list = route(d),
    step = list.indexOf(d.stop) + 1
  const nextTitle =
    !d.browsing && step === allStops.length / 2
      ? 'A capital Q'
      : stops[list[step]]?.title || (d.browsing ? 'All topics' : 'One last hello')
  // Capture the exact selection, including any edits made during free practice.
  const result = document.createElement('canvas')
  result.width = ctx.canvas.width
  result.height = ctx.canvas.height
  result.getContext('2d').drawImage(ctx.canvas, 0, 0)
  bars(
    'guide ' + step + '/' + list.length + (done ? ' / done' : ' / paused'),
    'tab|' + (done ? 'next' : 'skip') + '|esc|resume|?|how|ent|all',
    6,
  )
  meter(23, step, list.length)
  text(9, 34, stop.title, accent)
  rect(8, 54, 134, 73, main)
  ctx.drawImage(result, 9, 55, 132, 71)
  let line = '',
    y = 55
  for (const word of (done ? takeaways[stop.id] : stop.tip).split(' ')) {
    if ((line + word).length > 19) {
      text(152, y, line, name)
      line = ''
      y += 18
    }
    line += word + ' '
  }
  text(152, y, line, name)
  text(9, 135, 'Next  ' + nextTitle, txt)
}
function exerciseScreen(d) {
  drawDemo(d)
  if (d.view === 'card') return recap(d)
  const t = d.trial
  if (locked(t)) return
  const cue = practiceHint(d)
  const hints = (cue ? cue + '|' : '') + 'esc|' + escapeTarget(d)
  const strip = raster(8, 0, ['', hints])
  const home = t.focus === 'home' && stopOf(d).frames[0] === 'live' && !(t.controls && t.pos)
  // Keep the native page dots at the right end of the hint bar.
  ctx.putImageData(strip, 0, 0, 0, 153 * 4, (home ? 300 : 320) * 4, 17 * 4)
  if (t.complete && escapeTarget(d) === 'guide') right(156, 'done  ', accent)
}
function instructionLines(step) {
  const lines = ['']
  for (const word of step.split(' ')) {
    if ((lines.at(-1) + word).length > 36) lines.push('')
    lines[lines.length - 1] += word + ' '
  }
  return lines
}
function howScreen(d) {
  const { id, title: label } = stopOf(d)
  const title =
    id === 'pins' ? 'pin / example only' : id === 'switch' ? 'open / example only' : label.toLowerCase()
  bars(title, 'esc|back')
  instructions[id].forEach((step, i) => {
    const y = 26 + i * 43
    text(6, y, String(i + 1), accent)
    instructionLines(step).forEach((line, j) => text(23, y + j * 17, line, name))
  })
}
function tourScreen(d) {
  if (d.view === 'how') return howScreen(d)
  if (d.view === 'typing') return typingScreen(d)
  if (d.view === 'demo' || d.view === 'card') return exerciseScreen(d)
  if (d.view === 'library') {
    ctx.putImageData(raster(1, d.row, ['explore qubix', 'f/x|move|ent|open|esc|done', ...groups]), 0, 0)
    return
  }
  if (d.view === 'topics') {
    bars('tour / ' + groups[d.group].toLowerCase(), 'f/x|move|ent|try|esc|back')
    text(9, 30, 'Choose an example', accent)
    route(d).forEach((n, i) =>
      lineAt(50 + 25 * i, stops[n].title, d.seen.has(n) ? 'Done' : 'Try', i === d.row),
    )
    return
  }
  if (d.view === 'end') {
    bars('your qubix', 'f/x|move|ent|select|esc|more', 6)
    text(10, 26, d.seen.size + ' of ' + stops.length + ' examples tried', accent)
    ;['Continue to ' + tourNext(d), 'Explore all topics', 'Keyboard guide', 'Theme and key sounds'].forEach(
      (title, i) =>
        lineAt(47 + 26 * i, title, ['', String(stops.length), String(lessons.length), ''][i], i === d.row),
    )
    return
  }
}
const keyLabel = (k, editing = false) =>
  ({
    ArrowUp: 'Fn+F',
    ArrowDown: 'Fn+X',
    ArrowLeft: 'Fn+Z',
    ArrowRight: 'Fn+C',
    'Hold-Tab': 'Hold Tab',
    'Hold-Esc': 'Hold Esc',
  })[k] ||
  (!editing && { f: 'F ↑', x: 'X ↓', z: 'Z ←', c: 'C →' }[k]) ||
  k
function launcherPad(t) {
  if (locked(t)) return ['Tab', 'Enter']
  if (t.focus === 'app') return ['Hold-Tab']
  if (t.search) return ['ArrowUp', 'ArrowDown', 'Backspace', 'Ctrl+Space', 'Enter', 'Hold-Tab']
  return ['f', 'x', 'z', 'c', 'Enter', 'Space', 'Hold-Tab']
}
function exercisePrompt(t, stop, goal) {
  if (locked(t))
    return t.focus === 'ready' ? 'Press Enter to unlock.' : 'Release Tab. Tap Tab again, then press Enter.'
  if (t.focus === 'app') return 'You opened a tile.'
  if (t.search && !['search', 'store'].includes(stop.id)) return 'Letters type in Search.'
  if (t.complete) return 'Done. Keep exploring at your own pace.'
  if (isPreview(goal)) return 'Choose Preview · ' + goal + ' below to see the next screen.'
  if (stop.id === 'pins')
    return {
      2: t.page
        ? 'Press 2 again. This time it opens Messages.'
        : 'Press 2 for Files, the second tile on page one.',
      7: 'Press 7 for Messages without turning the page.',
      c: 'Move right with C until you reach page two.',
      z: 'Move left with Z until you return to page one.',
    }[goal]
  if (stop.id === 'switch')
    return t.selection === 4
      ? 'GPS is selected. Enter resumes the recording screen.'
      : 'Move left with Z until GPS is in the centre.'
  if (stop.id === 'home')
    return (
      'Move right to page 2. Press C ' +
      (3 - t.pos) +
      (t.pos ? ' more ' : ' ') +
      (t.pos === 2 ? 'time.' : 'times.')
    )
  return 'Next key · ' + keyLabel(goal, t.search || stop.id === 'input') + '    /    ' + stop.tip
}
function tourControls(d, press, info) {
  if (d.view === 'how') {
    info(
      'Esc takes you back to the same place. These instructions describe the planned features. The browser only simulates the steps in the exercise.',
    )
    press('Esc · Back', 'Escape', true)
    return
  }
  const nextLabel = 'Continue to ' + tourNext(d)
  if (d.view === 'typing') return typingControls(d, press, info)
  const testing = d.view === 'demo'
  if (testing) {
    const live = liveView(d)

    const stop = stopOf(d),
      goal = instruction(d)
    const t = d.trial
    const viewer = isPreview(goal)
    const target = escapeTarget(d)
    const guidance = exercisePrompt(t, stop, goal)
    const back = {
      guide: 'Esc returns to the guide.',
      cancel: t.selection != null ? 'Esc returns to the original app.' : 'Esc cancels spelling.',
      home: t.tried
        ? 'Esc returns to the grid and continues the exercise.'
        : 'Esc returns to Home, then Esc opens the guide.',
      store: 'Esc closes Search, then Esc opens the guide.',
      back: 'Esc goes back one screen.',
    }
    info([d.error || guidance, back[target]].filter(Boolean).join(' '))
    const options =
      {
        input: ['Ctrl+Space', 'shijie', 'nihao', '1', '!', 'Backspace'],
        store: ['z', 'c', 'Space', 'N42', 'Backspace'],
        search: t.search ? ['Space', 's', 'h', 'Backspace'] : [],
        messages: ['Tab'],
      }[stop.id] || []
    if (live) options.push(...launcherPad(t))
    if (stop.id === 'switch') {
      if (t.selection != null) options.push('z', 'c', 'Enter')
      else if (!viewer) press('Preview · Switcher', 'Switcher')
    }
    if (stop.id === 'pins' && t.focus === 'home') options.push('2', '7')
    if (stop.id === 'quick' && t.pos === 1) options.push('f', 'x', 'z', 'c')
    if (['gps', 'scope', 'radio'].includes(stop.id)) options.push('z', 'c')
    if (t.search && !live) options.push('Ctrl+Space')
    if (t.cn && !locked(t)) options.push('shijie', 'nihao', '1')
    if (t.spell && !locked(t)) options.push('ArrowLeft', 'ArrowRight', '2', '3', '4', '5', '6')
    const suggested =
      live && locked(t)
        ? t.focus === 'ready'
          ? 'Enter'
          : 'Tab'
        : live && t.focus !== 'home' && !(t.search && stop.id === 'search')
          ? null
          : goal
    for (const k of new Set([suggested, ...options].filter(Boolean))) {
      if (['shijie', 'nihao', 'N42'].includes(k))
        button('pad', 'Type ' + k, () => {
          for (const letter of k) act(d, letter)
        })
      else if (viewer && k === goal) press('Preview · ' + k, k, true)
      else button('pad', keyLabel(k, t.search || stop.id === 'input'), () => act(d, k), k === goal)
    }
    press(t.complete ? 'Next example' : 'Skip example', 'advance')
    if (target) press('Esc · ' + target, 'Escape', t.complete && target === 'guide')
    if (!locked(t)) press('How to', 'how')
  } else if (d.view === 'card') {
    const done = d.trial.complete
    info(
      (done ? 'Done. ' : 'Paused. ' + stopOf(d).tip + ' ') +
        'Tab ' +
        (done ? 'continues' : 'skips this example') +
        '. Esc resumes exactly where you left off.',
    )
    press(done ? 'Tab · Next example' : 'Tab · Skip example', 'Tab', done)
    press('Esc · Resume', 'Escape', !done)
    press('? · How to', '?')
    press('Enter · All topics', 'Enter')
  } else {
    info(
      d.view === 'library'
        ? 'Choose a group with F/X/Z/C. Enter opens its four examples.'
        : 'F/X moves between rows. Enter opens the selection.',
    )
    for (const k of d.view === 'library' ? ['f', 'x', 'z', 'c'] : ['f', 'x'])
      button('pad', k.toUpperCase(), () => act(d, k))
    press('Enter', 'Enter', true)
    press('Back', 'Escape')
  }
  if (!['library', 'card'].includes(d.view)) press('All topics', 'explore')
  if (!['demo', 'card'].includes(d.view)) press(nextLabel, 'finish')
}
function tourPanel(d) {
  const inExample = ['card', 'demo', 'how'].includes(d.view)
  const stop = inExample ? stopOf(d) : null
  $('counter').textContent = d.seen.size + ' / ' + stops.length + ' TRIED'
  $('scope').textContent =
    'Each example opens ready to use. Follow the Esc hint to the guide. Tab moves on from the guide. Preview buttons show sample screens.'
  $('type').textContent = stop ? 'LAUNCHER · ' + groups[d.group].toUpperCase() : 'LAUNCHER INTRODUCTION'
  $('step').textContent = stop?.title || flows[d.flow][0]
  $('explain').textContent = stop?.explain || flows[d.flow][2]
  $('steps').replaceChildren()
  if (stop)
    for (const step of instructions[stop.id]) {
      const item = document.createElement('li')
      item.textContent = step
      $('steps').append(item)
    }
  $('extra').textContent = stop
    ? {
        pins: 'The pin menu is a reference example. Qubix assignment controls are still open.',
        switch: 'Fn+Tab is a Gh0st shortcut. The Qubix shortcut is still open.',
      }[stop.id] || 'The steps describe the planned feature. The exercise uses sample data.'
    : personal(d)
      ? 'Next up is Home. The current Linux configuration stays intact.'
      : 'Only this fresh image needs Linux setup after the tour.'
  $('chapters').replaceChildren()
  groups.forEach((label, i) => {
    const row = document.createElement('details')
    const head = document.createElement('summary')
    head.textContent = label
    row.append(head)
    row.open = inExample ? d.group === i : d.view === 'topics' ? d.group === i : i === 1
    $('chapters').append(row)
    for (const n of groupStops(i)) {
      const item = stops[n]
      const el = button('chapters', (d.seen.has(n) ? '✓ ' : '') + item.title, () => {
        d.browsing = false
        openStop(d, n)
      })
      el.setAttribute('aria-pressed', String(item === stop))
      row.append(el)
    }
  })
  $('tests').replaceChildren()
  if (d.view === 'typing') {
    $('type').textContent = 'FULL WALKTHROUGH · ' + (d.beat + 1) + ' / 3'
    $('scope').textContent =
      'All three typing styles use the same 24 examples. Jump to a feature or try each greeting on the right.'
  }
  moments.forEach(([label], i) => {
    const el = button('tests', label, () => openTyping(d, i))
    el.setAttribute('aria-pressed', String(d.view === 'typing' && d.beat === i))
  })
  for (const [label, i] of [
    ['Try bilingual typing', stopIndex('input')],
    ['Find an app in Store', stopIndex('store')],
    ['Explore all 24 examples', -1],
  ]) {
    button('tests', label, () => {
      if (i < 0) library(d)
      else {
        d.browsing = false
        openStop(d, i)
      }
    })
  }
  button('tests', 'Keyboard guide · 12 lessons', () => tourKey(d, 'guide'))
  button('tests', 'Theme and key sounds', () => tourKey(d, 'look'))
  button('tests', 'Skip to ' + tourNext(d), () => leaveTour(d))
  $('resume').disabled = false
}
