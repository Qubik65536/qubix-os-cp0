// Launcher tour sketches. Keep the feature examples separate from Linux setup.
const groups = ['Home', 'Typing', 'Apps', 'Sharing', 'Sensors', 'Tools']
// Each stop has a short explanation that also fits the device at 320 × 170.
const stops = [
  [
    'home',
    'Turn the Page',
    'Press C three times to reach page two.',
    'The title bar shows status. Look below the six tiles for key hints and page dots. Move right three times to see the next page.',
    'c c c',
    'live',
  ],
  [
    'style',
    'Lock and Unlock',
    'Hold Tab anywhere. Release it, tap Tab, then Enter.',
    'Hold Tab on Home, in Search or inside an app until the screen locks. Unlocking brings you back to what you were doing. Try it halfway through a search.',
    'Hold-Tab Tab Enter',
    'live',
  ],
  [
    'quick',
    'Quick Controls',
    'D opens six rows. Esc goes Home.',
    'Put EXT Power where Airplane is now. D opens the six rows you use. Settings lists all eight, including two spares. Moving a control keeps its value.',
    'd Escape Space q u i c k Enter 3 7',
    'live controls quick-order quick-swap quick-result',
  ],
  [
    'settings',
    'Settings',
    'Enter opens Display. Tap C once to set a 5 min timeout.',
    'Display shows brightness and the time before the screen sleeps. Change the timeout from 2 minutes to 5 minutes. Brightness stays at 70%.',
    'Enter c Escape',
    'settings settings-display',
  ],
  [
    'search',
    'The Qubix Prompt',
    'Space opens Search. Fn+L/M pages.',
    'Move three results at a time. The search field keeps your query. Plain letters still type.',
    'Space PageDown PageUp s s h',
    'live',
  ],
  [
    'input',
    'One Field, Two Inputs',
    'Press Tab and R, then Ctrl+Space, shijie, 1.',
    'Files shows your home folder. Tab shows the keys for files and folders: N makes a file, M a folder, R renames and D deletes. Rename Hello: add a space, switch to CN and type shijie, pick 1 for 世界, then switch back to EN and add !. English and Simplified Chinese Pinyin are both available everywhere you type.',
    'Tab r Space Ctrl+Space s h i j i e 1 Ctrl+Space !',
    'input',
  ],
  [
    'editor',
    'Editor',
    'Enter edits. Ctrl+M selects. Ctrl+Tab switches.',
    'View uses letters for navigation. Enter changes to Edit. Ctrl+M sets a mark, and moving selects the text up to the cursor. Copy it, switch to your notes and back, then find square without losing the draft.',
    'Enter Ctrl+M ArrowDown Ctrl+C Ctrl+Tab Ctrl+Tab Ctrl+F',
    'editor-view editor find',
  ],
  [
    'calc',
    'Calculator',
    'Tab opens tools. Press Enter twice.',
    'Plot Graph is highlighted in the tools. Insert its example, then run it.',
    'Tab Enter Enter',
    'calc calc-tools expression graph',
  ],
  [
    'store',
    'Find Apps in Store',
    'Press C twice, then Space and N42.',
    'Browse, Installed and Updates share an update count. Move through the tabs, then search by share code N42 for Field Notes. The Store uses sample data here.',
    'c c Space n 4 2',
    'store-browse store-installed store-updates store-find',
  ],
  [
    'pins',
    'Shortcuts and Favourites',
    'Select GPS. Tap Tab, X, Enter, then 7.',
    'Plain numbers 1–6 follow the visible tiles. The menu that Tab opens on a tile gives its app a favourite key: 7, 8, 9 or 0. The filled badge follows the app across Home pages. The same menu moves and hides tiles.',
    '2 Escape c c c 2 Escape c Tab x Enter 7 z z 7 Escape',
    'live',
  ],
  [
    'switch',
    'App Switcher',
    'Fn+Tab opens the switcher. Press Z, Backspace, Enter.',
    'Start in Editor with six apps open. Close Settings with Backspace, the Del key, then resume GPS without losing your draft. The centre card shows the selected app, task and memory, and Running for an app that works in the background.',
    'Fn+Tab z Backspace Enter',
    'switcher',
  ],
  [
    'connections',
    'Network Tools',
    'Esc lists tools. Press X, then Enter.',
    'Network shows local connections. SSH connects to another computer. Tailscale lists devices and saved networks. The tour groups these three apps for practice.',
    'Escape x Enter Escape x Enter t',
    'network-ip ssh-saved tailscale-devices tailscale-networks',
  ],
  [
    'messages',
    'Messages by LoRa',
    'Tab opens Talk. Hold Space to talk.',
    'Messages uses the LoRa cap. Try a simulated call. Release Space to listen and see a text arrive while your chat draft stays saved.',
    'Tab Hold-Space',
    'lora-chat radio-ready lora-text',
  ],
  [
    'nfc',
    'NFC Cards',
    'Read the note. Press S to share.',
    'The CC1101 cap also supports NFC. See a sample note, then compare writing a tag with sharing by tap. No tag is written.',
    's',
    'nfc-read nfc-share',
  ],
  [
    'camera',
    'Camera',
    'C zooms in. 6 takes a photo. 4 opens it.',
    'Compare the framing and the zoom marker. The unobstructed centre is the viewfinder. The right strip holds the shutter and last photo.',
    'c 6 4 Escape z',
    'camera-full camera-zoom',
  ],
  [
    'keyboard',
    'Keyboard and Mouse',
    'Fn+Esc sends Esc. Fn+Space opens Modes.',
    'Try a simulated USB connection and switch from typing to mouse control. No cable is needed and no keys leave the exercise.',
    'Enter Fn+Esc Fn+Space 2',
    'keyboard-devices keyboard-type keyboard-modes mouse-ready',
  ],
  [
    'gps',
    'GPS Track',
    'C turns pages. Hold Esc, find Editor, Fn+Tab, Z, Enter.',
    'The trail stays visible as you move between Motion, Position and Trip. GPS keeps recording when it leaves the front: hold Esc, find Editor with Space, then come back with the switcher. This example uses simulated data for the LoRa cap.',
    'c c Hold-Esc Space e Enter Fn+Tab z Enter',
    'gps-track gps-position gps-trip',
  ],
  [
    'scope',
    'Audio Scope',
    'Compare the three views with C.',
    'Tuner shows pitch, Waveform shows clipping and Spectrum shows the frequency peaks. The readings are simulated.',
    'c c',
    'scope-tuner scope-wave scope-spectrum',
  ],
  [
    'radio',
    'Sub-GHz Listener',
    'Compare levels, scope and bursts.',
    'The CC1101 listener compares channels, follows signal strength and lists recent bursts. These are sample readings.',
    'c c',
    'sub-ghz-levels sub-ghz-scope sub-ghz-bursts',
  ],
  [
    'ir',
    'Infrared Remote',
    'Tab changes remotes. N turns a page.',
    'Each remote has its own pages. Compare an empty Mute button with a saved Back command. The example sends no infrared signal.',
    'Tab Tab n',
    'ir ir-more',
  ],
  [
    'terminal',
    'Linux Terminal',
    'F6 switches between 40 and 80 cols.',
    'Terminal opens the local Linux shell. Compare the narrow shell with an example of a wide report after panning. SSH separately opens a remote session.',
    'F6',
    'terminal terminal-wide',
  ],
  [
    'python',
    'Run a Script',
    'Enter runs the selected script.',
    'Press Enter on convert.py. Read the output and check the exit status. A zero means the script succeeded. This exercise uses saved output.',
    'Enter',
    'python-scripts python-output',
  ],
  [
    'sound',
    'Recorder and Tracker',
    'R or Space starts and saves a take.',
    'Start a sample take and save it to see a transcript with timestamps. Open Tracker from the tour list to see its four parts.',
    'Space Space Escape x Enter',
    'recorder timed-notes tracker',
  ],
  [
    'games',
    'Games and Demos',
    'Esc lists games. Press X, then Enter.',
    'Trace, Bank Shot and Key Lab are separate apps. This exercise lets you compare their screens using a list of examples.',
    'Escape x Enter Escape x Enter',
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
// These steps describe the current exercise. Sources and design questions belong in the docs.
const instructions = {
  home: [
    'Start on Home. Press C three times to reach page two.',
    'Watch the page dots. Z moves left and F/X changes rows.',
    'Enter opens a tile. Hold Esc 3 seconds to return Home.',
  ],
  style: [
    'Hold Tab 3 seconds to lock. This works on any screen.',
    'Release Tab. Tap Tab once, then press Enter to unlock.',
    'You return to the same place, even in the middle of a search.',
  ],
  quick: [
    'On Home, press D to see six rows. Press Esc to go back to Home.',
    'Press Space, type quick, then press Enter for all 8 rows in Settings.',
    'Press 3 to pick Airplane. Press 7 to swap in EXT Power.',
  ],
  settings: [
    'Display is highlighted. Press Enter to open it.',
    'Tap C once to change Screen Timeout from 2 min to 5 min.',
    'Press Esc. Check that Display now shows 70% / 5 min.',
  ],
  search: [
    'Press Space on Home. Fn+M jumps down three results.',
    'Fn+L moves back three. Fn+F and Fn+X move one row.',
    'Type ssh to narrow the list. Enter opens a match.',
  ],
  input: [
    'In Files press Tab for N, M, R and D. R renames Hello.',
    'Add a space. Ctrl+Space switches to Pinyin. Type shijie, press 1.',
    'Press Ctrl+Space again and type ! to finish the name.',
  ],
  editor: [
    'Press Enter to edit main.zig. Tab indents in Edit.',
    'Ctrl+M sets a mark. Fn+X selects down to line 6. Ctrl+C copies.',
    'Ctrl+Tab twice visits notes.md. Ctrl+F finds square.',
  ],
  calc: [
    'In Calculator press Tab. Plot Graph is already selected.',
    'Press Enter to insert plot(x^2) at the prompt.',
    'Press Enter again to draw the curve. At x = 2 the height is 4.',
  ],
  store: [
    'Press C twice in Store to move from Browse to Updates.',
    'Press Space and type N42 to find Field Notes by share code.',
    'Esc closes the search and returns to the same tab.',
  ],
  pins: [
    'Press 2 then Esc. Press C three times. Try 2 then Esc again.',
    'Tap C to select GPS. Tap Tab, X and Enter for its key, then press 7.',
    'Press Z twice to return to page one. Press 7 for GPS, then Esc.',
  ],
  switch: [
    'In an app, hold Fn and tap Tab. Release both to browse open apps.',
    'From Editor, press Z for Settings. Backspace, the Del key, closes it.',
    'GPS takes its place, still running. Enter resumes it.',
  ],
  connections: [
    'Start in Network. Esc opens the tour list. X then Enter opens SSH.',
    'From SSH, press Esc, X and Enter to open Tailscale.',
    'Press T for saved networks. Only one is active at a time.',
  ],
  messages: [
    'In Messages, press Tab to switch from Chat to Talk.',
    'Hold Space to talk. Release to listen. No sound is transmitted.',
    'A sample text appears when you release Space. Tab returns to Chat.',
  ],
  nfc: [
    'NFC has read a sample note using the CC1101 cap.',
    'Press S to open Share for this note.',
    'Compare Write a Tag and Share by Tap. No data is written.',
  ],
  camera: [
    'Press C to zoom in. Watch the marker on the left.',
    'Press 6 or Enter to take a photo. Press 4 to open Gallery.',
    'Esc returns to the same framing. Z zooms out.',
  ],
  keyboard: [
    'Press Enter on USB Cable. The exercise simulates a connected host.',
    'Fn+Esc sends Esc to the computer. Esc returns to Devices.',
    'Press Fn+Space for Modes, then 2 for Mouse.',
  ],
  gps: [
    'GPS is recording. Tap C for Position and again for Trip.',
    'Hold Esc for Home. GPS keeps recording. Find Editor with Space.',
    'Press Fn+Tab, Z for GPS and Enter. The time has moved on.',
  ],
  scope: [
    'Open Audio Scope. The microphone supplies all three views.',
    'Tap C to see Waveform. Look for the flat peaks.',
    'Tap C again to see Spectrum. Z returns to Waveform.',
  ],
  radio: [
    'Open the Sub-GHz Listener with the CC1101 cap.',
    'Use Z/C to compare Levels, Scope and Bursts.',
    'The tour uses example signals. No receiver is needed here.',
  ],
  ir: [
    'Tap Tab on the TV remote to switch to Sound.',
    'Tap Tab again to return to TV. Holding Tab locks.',
    'Press N to find Back on page two. No signal is sent.',
  ],
  terminal: [
    'Open Terminal to start the local Linux shell.',
    'Press Fn+6 (F6) to change from 40 to 80 columns.',
    'Press F6 again to return. Both views use sample output.',
  ],
  python: [
    'Open Python. The recent script convert.py is selected.',
    'Enter shows the sample output without executing any code.',
    'Check the exit status. Esc returns to the script list.',
  ],
  sound: [
    'Tap R or Space to start. Tap either key again to save.',
    'Read the timed notes. Esc lists Recorder and Tracker.',
    'Press X to select Tracker and Enter to view its pattern.',
  ],
  games: [
    'Start in Trace. Esc opens the tour list of three games.',
    'Press X and Enter for Bank Shot. Look for the cannon and mirrors.',
    'Esc, X and Enter opens Key Lab. Compare the highlighted keys.',
  ],
}
// The list belongs to the tour. It never assigns the name of an app to a device key.
const sampleLists = {
  connections: ['Network', 'SSH', 'Tailscale'],
  sound: ['Recorder', 'Tracker'],
  games: ['Trace', 'Bank Shot', 'Key Lab'],
}
const stopIndex = (id) => stops.findIndex((stop) => stop.id === id)
const allStops = stops.map((_, i) => i)
const groupSize = stops.length / groups.length
const groupStops = (i) => allStops.slice(i * groupSize, (i + 1) * groupSize)
const tourViews = ['typing', 'library', 'topics', 'card', 'demo', 'how', 'end']
// After an exercise, the keyboard ignores Enter this long so a double press cannot skip the next one.
const cardSettle = 300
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
function practiceTip(d) {
  const t = d.trial
  if (t.controls && t.opened) return 'Press Space, type quick, press Enter. 3 picks Airplane. 7 swaps in EXT Power.'
  return stopOf(d).tip
}
const route = (d) => (d.browsing ? groupStops(d.group) : allStops)
const tourNext = (d) => (personal(d) ? 'Home' : 'OS Setup')
const newTrial = () => ({
  pos: 0,
  typed: '',
  cn: false,
  spell: '',
  candidatePage: 0,
  keys: [],
  focus: 'home',
  tile: 'tiles',
  search: false,
  tab: 0,
})
function openStop(d, i) {
  d.stop = i
  d.group = Math.floor(i / groupSize)
  d.trial = newTrial()
  if (stops[i].id === 'camera') d.trial.photos = ['camera-full', 'camera-zoom', 'camera-full']
  if (stops[i].id === 'settings') d.trial.timeout = 2
  if (stops[i].id === 'pins') {
    d.trial.tried = new Set()
  }
  if (sampleLists[stops[i].id]) d.trial.list = sampleLists[stops[i].id]
  if (stops[i].id === 'quick') d.trial.controls = { row: 4, values: [1, 0, 0, 0, 70, 40] }
  if (stops[i].id === 'input') {
    // Files lists the home folder first. R renames the selected folder.
    d.trial.files = true
    d.trial.typed = 'Hello'
  }
  if (stops[i].id === 'switch') d.trial.open = tasks.map((_, n) => n)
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
// The tour begins with the remaining keyboard lessons, now that Home is on screen.
function takeTour(d) {
  d.offer = false
  d.browsing = false
  d.group = 0
  openStop(d, 0)
  openGuide(d, [essentials, lessons.length], 'demo')
}
function leaveTour(d) {
  d.finished = true
  d.offer = false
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
function searchGoal(t, word) {
  const value = t.typed.toLowerCase()
  return word.startsWith(value) ? word[value.length] || 'Enter' : 'Backspace'
}
const timeoutChoices = ['30 s', '1 min', '2 min', '5 min']
const goalTimeout = timeoutChoices.length - 1
// A tile's menu is open, or what it leads to: the keys are its own.
const inMenu = (t) => t.focus === 'home' && t.tile !== 'tiles'
function instruction(d) {
  const t = d.trial
  const id = stopOf(d).id
  if (inMenu(t) && id !== 'pins') return 'Escape'
  if (t.focus === 'all') return 'Escape'
  if (id === 'ir') {
    if (!t.triedSound || t.soundRemote) return 'Tab'
    return t.pos ? undefined : 'n'
  }
  if (id === 'settings') {
    if (t.pos) return t.timeout === goalTimeout ? 'Escape' : 'c'
    return t.timeout === goalTimeout ? undefined : 'Enter'
  }
  if (id === 'editor') {
    if (t.notes) return 'Ctrl+Tab'
    if (t.pos === 0) return 'Enter'
    if (t.pos === 1 && !t.copied) return !t.mark ? 'Ctrl+M' : !t.selected ? 'ArrowDown' : 'Ctrl+C'
    if (t.pos === 1) return t.visitedNotes ? 'Ctrl+F' : 'Ctrl+Tab'
    return
  }
  if (id === 'switch') {
    if (t.closed && t.origin === gpsTask && t.selection == null) return
    if (t.selection == null) return 'Fn+Tab'
    // Close Settings first, then resume GPS.
    const target = t.open.indexOf(t.closed ? gpsTask : t.open.at(-1))
    if (t.selection === target) return t.closed ? 'Enter' : 'Backspace'
    const n = t.open.length
    return (target - t.selection + n) % n < (t.selection - target + n) % n ? 'c' : 'z'
  }
  if (id === 'gps') {
    if (t.back) return
    if (!t.away) return t.paged ? 'Hold-Esc' : 'c'
    if (t.away === 'home') return 'Space'
    if (t.away === 'search') return t.typed ? 'Enter' : 'e'
    if (t.away === 'editor') return 'Fn+Tab'
    return t.strip ? 'z' : 'Enter'
  }
  if (id === 'keyboard') {
    if (t.pos === 0) return 'Enter'
    if (t.pos === 1) return t.sentEsc ? 'Fn+Space' : 'Fn+Esc'
    return t.pos === 2 ? '2' : undefined
  }
  if (id === 'camera') {
    if (t.gallery) return 'Escape'
    if (!t.zoomed) return t.reviewed ? undefined : 'c'
    if (t.photos.length === 3 || t.photos.at(-1) !== 'camera-zoom') return '6'
    return t.reviewed ? 'z' : '4'
  }
  if (t.list) {
    if (t.picker != null) return t.picker === t.destination ? 'Enter' : 'x'
    if (id === 'sound' && t.pos === 0) return 'Space'
    if (id === 'connections' && t.pos === 2) return 't'
    if (t.pos === stopOf(d).frames.length - 1) return
    return 'Escape'
  }
  if (t.controls) {
    if (t.pos === 4) return
    if (t.pos === 3) return '7'
    if (t.pos === 2) return '3'
    if (t.pos === 1) return 'Escape'
    if (t.search) return searchGoal(t, 'quick')
    return t.opened ? 'Space' : 'd'
  }
  if (id === 'input') {
    if (t.files) return t.moreKeys ? 'r' : 'Tab'
    if (t.spell) {
      if (!'shijie'.startsWith(t.spell)) return 'Backspace'
      if (t.candidatePage) return 'ArrowLeft'
      return 'shijie'[t.spell.length] || '1'
    }
    if (t.typed === 'Hello 世界!') return t.cn ? 'Ctrl+Space' : undefined
    if (t.typed === 'Hello 世界') return t.cn ? 'Ctrl+Space' : '!'
    if (t.typed === 'Hello ') return t.cn ? 's' : 'Ctrl+Space'
    if ('Hello '.startsWith(t.typed))
      return t.cn ? 'Ctrl+Space' : 'Hello '[t.typed.length] === ' ' ? 'Space' : 'Hello '[t.typed.length]
    return 'Backspace'
  }
  if (id === 'search' && t.search) {
    if (!t.typed && !t.spell && !t.cn && !t.pagedUp) return t.pagedDown ? 'PageUp' : 'PageDown'
    return t.typed.toLowerCase() === 'ssh' ? undefined : searchGoal(t, 'ssh')
  }
  if (id === 'store' && t.search)
    return t.typed.toLowerCase() === 'n42' || t.typed.toLowerCase() === 'field notes'
      ? undefined
      : searchGoal(t, 'n42')
  if (t.tried) {
    if (t.focus === 'app') return 'Escape'
    // What Tab leads to: its menu, where Favourite Key comes second, and the keys.
    if (t.tile === 'menu' && t.cursor === gpsTile) return t.entry < 1 ? 'x' : t.entry > 1 ? 'f' : 'Enter'
    if (t.tile === 'favourite' && t.cursor === gpsTile) return '7'
    if (t.tile !== 'tiles') return 'Escape'
    if (!t.tried.has('0:2')) return t.page ? 'z' : '2'
    if (!t.tried.has('1:2')) return t.page ? (t.page > 1 ? 'z' : '2') : 'c'
    if (!t.assigned) {
      if (t.page !== 1) return t.page ? 'z' : 'c'
      return ['c', 'Tab', 'z', 'f', 'f', 'f'][t.cursor]
    }
    if (!t.tried.has('7')) return t.page ? 'z' : '7'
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
    'Files / Rename ' + (t.cn ? 'CN' : 'EN'),
    t.spell ? '1-6|Pick|Fn+Z/C|Page|Esc|Cancel' : 'Ctrl+Spc|Input|Ent|Rename|Esc|Back',
  )
  text(12, 32, 'Rename Folder', name)
  text(12, 54, 'Current Name', txt)
  right(54, 'Hello', name)
  const y = t.spell ? 73 : 83
  rect(4, y, 312, 25, tile)
  text(12, y + 6, 'Name', accent)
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
// GPS, the second tile of page two, gets the favourite key of the example.
const gpsTile = 1
// What the keys do on Home: move between the tiles, or work in the menu that Tab opens.
const homeModes = ['tiles', 'menu', 'favourite', 'moving', 'reset']
function restoreLauncher(t) {
  startFrame()
  for (const k of t.keys) {
    if (k === 'Hold-Tab' || k === 'Hold-Esc') {
      const name = k === 'Hold-Tab' ? 'tab' : 'esc'
      send('key down ' + name)
      z.wait(3000)
      send('key up ' + name)
    } else keyToZig(k)
  }
  return ['home', 'search', 'app', 'locked', 'ready', 'all'][z.view()]
}
function launcherKey(d, k) {
  const t = d.trial
  const id = d.view === 'home' ? null : stopOf(d).id
  const before = t.focus
  const raw = k === 'Space' ? ' ' : k
  const native = directions[k] || raw.toLowerCase()
  if (before === 'search' && (k === 'PageDown' || k === 'PageUp')) {
    if (t.spell) return
    t.keys.push(k)
    if (k === 'PageDown') t.pagedDown = true
    else if (t.pagedDown) t.pagedUp = true
    restoreLauncher(t)
    return
  }
  if (before === 'search' && t.controls && !t.spell && k === 'Enter' && t.typed.toLowerCase() === 'quick') {
    t.keys.push('escape')
    t.focus = restoreLauncher(t)
    t.search = false
    t.typed = ''
    t.pos = 2
    return
  }
  if (before === 'home' && id === 'quick' && native === 'd') {
    t.opened = true
    t.pos = 1
    return
  }
  if (k === 'Hold-Esc') t.keys.push(k)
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
  if (t.focus !== 'search') {
    t.typed = ''
    t.cn = false
    t.spell = ''
    t.candidatePage = 0
  }
  if (id === 'pins' && before === 'home') {
    // A number that opened something, and the key that GPS got.
    if (t.focus === 'app' && /^[1-6]$/.test(raw)) t.tried.add((t.page || 0) + ':' + raw)
    if (t.focus === 'app' && raw === '7' && t.assigned && !t.page) t.tried.add('7')
    if (t.tile === 'favourite' && raw === '7') t.assigned = t.page === 1 && t.cursor === gpsTile && !t.assigned
    if (t.tile === 'tiles' && t.focus === 'home' && /^[7890]$/.test(raw)) d.error = 'That key is free. Give it to a tile with Tab.'
  }
  t.tile = homeModes[z.homeMode()]
  t.entry = z.homeEntry()
  if (!id) return
  if ((id === 'home' || id === 'pins') && t.focus === 'home') {
    t.page = z.homePage()
    t.cursor = z.homeSelection()
    t.pos = t.page ? 3 : z.homeSelection() % 3
  } else if (id === 'search') {
    const query = t.typed.toLowerCase()
    t.pos = t.search ? 1 + ('ssh'.startsWith(query) ? query.length : 0) : 0
  }
}
function quickPanel({ row, values, swapped }) {
  bars('quick Controls', 'F/X|Move|Z/C|Adjust|Esc|Back')
  const labels = ['Wi-Fi', 'Bluetooth', swapped ? 'EXT Power' : 'Airplane', 'Mute', 'Brightness', 'Volume']
  values.forEach((v, i) => {
    const y = 21 + i * 22,
      hit = i === row,
      fg = box(4, y, 312, 20, hit)
    text(14, y + 4, labels[i], fg)
    if (i < 4) {
      rect(225, y + 4, 25, 11, bg)
      rect(v ? 239 : 227, y + 6, 9, 7, v ? accent : txt)
      text(281, y + 4, v ? 'On' : 'Off', fg)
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
const gpsTask = 4
// GPS works in the background, so the switcher says it is running, left of its memory.
function runningMark(memory) {
  text(312 - 8 * (memory.length + 8), 136, 'Running', txt)
}
// The strip of open apps, as the switcher draws it. Each row is one of the tasks above.
function drawStrip(open, i) {
  bars('Switcher  ' + (i + 1) + '/' + open.length, 'Z/C|Move|Ent|Open|Bksp|Close|Esc|Back')
  for (const offset of open.length > 1 ? [-1, 0, 1] : [0]) {
    const x = 60 + 207 * offset
    rect(x, 23, 200, 108, offset ? main : accent)
    ctx.save()
    if (offset) ctx.globalAlpha = 0.45
    ctx.drawImage(pictures[tasks[open[next(i + offset, open.length)]][0]], x + 2, 25, 196, 104)
    ctx.restore()
  }
  const [, title, task, memory] = tasks[open[i]]
  text(6, 136, title, name)
  text(113, 136, task, txt)
  right(136, memory, accent)
  if (open[i] === gpsTask) runningMark(memory)
}
function switcherScreen(t) {
  const i = t.selection
  if (i == null) return picture(tasks[t.origin ?? 0][0])
  const shown = t.open[i]
  // The agreed sketches show the whole strip of six.
  if (t.open.length === tasks.length && (shown === 0 || shown === gpsTask)) {
    picture(shown ? 'switch-gps' : 'switch-editor')
    if (shown) runningMark(tasks[gpsTask][3])
    return
  }
  drawStrip(t.open, i)
}
function switcherKey(d, key) {
  const t = d.trial
  if (t.selection == null) {
    if (key === 'fn+tab') t.selection = Math.max(0, t.open.indexOf(t.origin ?? 0))
  } else if (key === 'escape' || key === 'enter') {
    if (key === 'enter') t.origin = t.open[t.selection]
    t.selection = null
  } else if (key === 'backspace') {
    // Closing Editor or GPS would end this example.
    if ([0, gpsTask].includes(t.open[t.selection])) {
      d.error = 'Keep Editor and GPS open in this example. Close another app.'
      return
    }
    t.open.splice(t.selection, 1)
    t.selection = Math.min(t.selection, t.open.length - 1)
    t.closed = true
  } else if (key === 'z' || key === 'c') t.selection = next(t.selection + (key === 'z' ? -1 : 1), t.open.length)
}
// GPS in the background: Home, then Editor, then the switcher with GPS and Editor.
const gpsStrip = [gpsTask, 0]
function gpsAway(t) {
  if (t.away === 'home') {
    startFrame()
    for (const k of ['c', 'c', 'c', 'c']) keyToZig(k)
    return ctx.putImageData(raster(0), 0, 0)
  }
  if (t.away === 'search') {
    startFrame()
    for (const k of [' ', ...t.typed]) keyToZig(k)
    return ctx.putImageData(raster(0), 0, 0)
  }
  if (t.away === 'editor') return picture('editor-view')
  drawStrip(gpsStrip, t.strip)
}
function gpsKey(t, raw, key) {
  if (!t.away) {
    if (raw === 'Hold-Esc') t.away = 'home'
    else if (key === 'c' || key === 'z') {
      t.pos = next(t.pos + (key === 'c' ? 1 : -1), 3)
      if (t.pos === 2) t.paged = true
    }
  } else if (t.away === 'home') {
    if (raw === ' ') t.away = 'search'
  } else if (t.away === 'search') {
    // Any start of the name finds it.
    if (key === 'escape') t.away = 'home'
    else if (key === 'backspace') t.typed = t.typed.slice(0, -1)
    else if (key === 'enter' && t.typed) t.away = 'editor'
    else if (key.length === 1 && 'editor'.startsWith(t.typed + key)) t.typed += key
    if (t.away !== 'search') t.typed = ''
  } else if (t.away === 'editor') {
    if (raw === 'Fn+Tab') {
      t.away = 'switcher'
      t.strip = 1
    }
  } else if (key === 'z' || key === 'c') t.strip ^= 1
  else if (key === 'escape' || key === 'enter') {
    // Enter on GPS resumes it. Esc, or Enter on Editor, returns to Editor.
    const resumed = key === 'enter' && !t.strip
    t.away = resumed ? null : 'editor'
    if (resumed) t.back = true
  }
}
// The time GPS shows after it recorded behind Editor.
function gpsResumed(stop, t) {
  picture(stop.frames[t.pos])
  rect(52, 24, 46, 15, bg)
  text(54, 26, '01:46', name)
}
// Files as it opens on the home folder, before R renames the selected folder.
function filesList(t) {
  bars('~/', t.moreKeys ? 'N|File|M|Folder|R|Rename|D|Delete' : 'Ent|Open|Esc|Quit|.|Hidden|Tab|More')
  ;[
    ['Drafts/', ''],
    ['Hello/', ''],
    ['notes.md', '94 B'],
    ['todo.txt', '51 B'],
  ].forEach(([entry, size], i) => {
    const y = 22 + 18 * i
    rect(4, y, 308, 16, i === 1 ? sel : tile)
    text(13, y + 4, entry, i === 1 && !orange ? on : name)
    text(304 - 8 * size.length, y + 4, size, txt)
  })
}
// Editor after Ctrl+M and a move down: the text from the mark to the cursor is selected.
function editorSelection(t) {
  picture('editor')
  // The cursor leaves the end of line 5 for the end of line 6.
  rect(225, 110, 4, 16, tile)
  if (t.selected) {
    ctx.save()
    ctx.globalAlpha = 0.5
    rect(33, 127, 184, 15, sel)
    ctx.restore()
  }
  rect(217, 127, 2, 15, accent)
}
function cameraScreen(t, stop) {
  const shot = pictures[t.photos.at(-1)]
  if (t.gallery) {
    bars('Gallery / ' + t.gallery + ' of ' + t.photos.length, 'Z/C|Browse|Esc|Camera')
    ctx.drawImage(pictures[t.photos[t.gallery - 1]], 47 * 4, 0, 226 * 4, 680, 71, 19, 178, 134)
    return
  }
  // Fit the entire viewfinder above the tour's hint bar.
  rect(0, 0, 320, 170, bg)
  ctx.save()
  ctx.translate(16, 0)
  ctx.scale(0.9, 0.9)
  picture(stop.frames[Number(!!t.zoomed)])
  if (t.photos.length > 3) {
    rect(280, 3, 36, 20, bg)
    text(286, 8, String(t.photos.length).padStart(3, '0'), accent)
    ctx.drawImage(shot, 47 * 4, 0, 226 * 4, 680, 282, 111, 32, 24)
  }
  ctx.restore()
}
function drawDemo(d) {
  const t = d.trial,
    stop = d.view === 'home' ? null : stopOf(d)
  if (t.picker != null) {
    bars('Tour / Choose an App', 'F/X|Move|Ent|Open|Esc|Guide')
    text(10, 29, stop.title, accent)
    t.list.forEach((item, i) => lineAt(54 + 28 * i, item, i === t.picker ? 'Open' : '', i === t.picker))
    return
  }
  if (stop?.id === 'input') return t.files ? filesList(t) : inputPicture(t)
  if (stop?.id === 'switch') return switcherScreen(t)
  if (stop?.id === 'gps' && t.away) return gpsAway(t)
  if (stop?.id === 'gps' && t.back) return gpsResumed(stop, t)
  if (t.controls && [1, 4].includes(t.pos)) return quickPanel(t.controls)
  if (stop?.id === 'camera') return cameraScreen(t, stop)
  if (stop?.id === 'ir' && t.soundRemote) {
    bars('qubix@cp0:~/ir / Sound', 'Tab|Remote')
    rect(0, 19, 320, 134, bg)
    ;['Power', 'Vol+', 'Vol-', 'Mute', 'Input', 'Play'].forEach((label, i) => {
      const x = 5 + (i % 3) * 104,
        y = i < 3 ? 24 : 75
      const ink = box(x, y, 101, 47, i === 3)
      text(x + 50 - label.length * 4, y + 10, label, ink)
      text(x + 38, y + 28, '---', ink)
    })
    text(6, 133, 'Sound Remote', accent)
    right(133, '1 / 1', name)
    return
  }
  if (stop?.id === 'sound' && !t.pos && !t.recording) {
    bars('qubix@cp0:~/rec / Ready', 'R/Spc|Record')
    rect(0, 19, 320, 134, bg)
    text(8, 28, 'New Recording', name)
    right(28, '0:00', txt)
    rect(8, 51, 304, 64, tile)
    rect(12, 83, 296, 1, main)
    text(8, 129, 'It is ready to record.', accent)
    return
  }
  if (stop?.id === 'editor' && t.notes) {
    bars('Editor / View', 'Ctrl+Tab|main.zig')
    rect(0, 19, 320, 134, bg)
    rect(5, 22, 155, 20, tile)
    const ink = box(165, 22, 150, 20, true)
    text(10, 26, t.pos ? 'main.zig *' : 'main.zig', txt)
    text(171, 26, 'notes.md', ink)
    text(10, 55, '1', txt)
    text(34, 55, '# Next step', accent)
    text(10, 74, '2', txt)
    text(34, 74, 'Find square in main.zig.', name)
    return
  }
  if (stop?.id === 'editor' && t.pos === 1 && t.moved) return editorSelection(t)
  if (stop?.id === 'keyboard' && t.pos === 3) {
    picture('mouse-ready')
    rect(170, 20, 150, 22, bg)
    right(26, 'USB', txt)
    return
  }
  if (stop?.id === 'keyboard' && t.pos === 1 && t.sentEsc) {
    picture('keyboard-type')
    rect(6, 123, 308, 25, bg)
    text(10, 129, 'Esc is sent to the laptop.', accent)
    return
  }
  if (stop?.id === 'calc' && !t.pos) {
    picture('calc')
    // Start with an empty prompt so inserting the plot expression has a visible effect.
    const empty = raster(3, 0, ['', '', ''])
    ctx.putImageData(empty, 0, 104 * 4, 4 * 4, 22 * 4, 312 * 4, 23 * 4)
    return
  }
  if (stop?.id === 'calc' && t.pos === 2) {
    bars('Calc / Expression', 'Ent|Run|Esc|Tools')
    text(10, 38, 'Plot Graph', name)
    lineAt(69, 'plot(x^2)', '', true)
    text(10, 112, 'Enter draws the curve.', txt)
    return
  }
  if (stop?.id === 'calc' && t.pos === 3) {
    picture('graph')
    // The picture has the curve of the calculator's guide, whose function is the same.
    rect(4, 20, 84, 16, bg)
    text(8, 24, 'x^2', name)
    return
  }
  if (stop?.id === 'messages' && (t.pos === 1 || t.talking)) {
    if (t.talking) return picture('lora-radio')
    picture('lora-text')
    rect(0, 103, 320, 50, bg)
    text(9, 120, 'Hold Space to talk.', name)
    return
  }
  if (stop?.id === 'settings') {
    picture(stop.frames[t.pos])
    const display = t.pos === 1
    const y = display ? 46 : 24
    const fg = box(4, y, 310, 19, true)
    text(10, y + 4, display ? 'Screen Timeout' : 'Display', fg)
    const timeout = timeoutChoices[t.timeout]
    const value = display ? timeout : '70% / ' + timeout + ' >'
    text(306 - 8 * value.length, y + 4, value, fg)
    if (display) {
      // The picture has one theme, and Settings names each after its main colour.
      const ink = box(4, 68, 310, 19, false)
      text(10, 72, 'Theme', ink)
      text(306 - 8 * main.length, 72, main, txt)
    }
    return
  }
  if (t.search && (t.cn || /[^ -~]/.test(t.typed))) {
    const title = stop?.id === 'store' ? 'Store / Find' : 'Find'
    ctx.putImageData(
      raster(3, 0, [
        title + (t.cn ? ' CN' : ' EN'),
        t.spell ? '1-6|Pick|Fn+Z/C|Page|Esc|Cancel' : 'Ctrl+Spc|Input|Esc|Back',
        '',
      ]),
      0,
      0,
    )
    rect(0, 46, 320, 106, bg)
    text(10, 110, 'No sample matches.', txt)
    composeLine(t, 22)
    return
  }
  if (t.controls && t.search && t.typed && 'quick'.startsWith(t.typed.toLowerCase())) {
    ctx.putImageData(raster(3, 0, ['Find', 'Ent|Open|Esc|Back', t.typed, 'Quick Controls']), 0, 0)
    rect(0, 74, 320, 79, bg)
    return
  }
  if (!stop || stop.frames[Math.min(t.pos, stop.frames.length - 1)] === 'live') {
    restoreLauncher(t)
    ctx.putImageData(raster(0), 0, 0)
    return
  }
  if (stop.id === 'store') {
    if (!t.search) return picture(stop.frames[t.tab])
    if (t.typed.toUpperCase() === 'N42') return picture('store-find')
    const match = t.typed && 'field notes'.includes(t.typed.toLowerCase())
    ctx.putImageData(
      raster(3, 0, ['Store / Find EN', 'Ent|Details|Esc|Back', t.typed, match ? 'Field Notes' : '']),
      0,
      0,
    )
    rect(0, match ? 74 : 46, 320, match ? 78 : 106, bg)
    if (!match) text(10, 60, t.typed ? 'No sample matches.' : 'Type N42 or Field Notes.', txt)
    return
  }
  picture(stop.frames[Math.min(t.pos, stop.frames.length - 1)])
}
function listKey(t, key, id) {
  if (t.picker != null) {
    if (key === 'f' || key === 'x') t.picker = next(t.picker + (key === 'x' ? 1 : -1), t.list.length)
    if (key === 'enter') {
      t.pos = id === 'sound' ? t.picker + 1 : t.picker
      t.picker = null
    }
  } else if (key === 'escape') {
    t.picker = id === 'sound' ? t.pos - 1 : Math.min(t.pos, t.list.length - 1)
    t.destination = next(t.picker + 1, t.list.length)
  } else if (id === 'sound' && t.pos < 2 && (key === 'r' || key === ' ')) {
    t.recording = !t.recording
    t.pos = t.recording ? 0 : 1
  } else if (id === 'connections' && t.pos === 2 && key === 't') t.pos = 3
}
function tryKey(d, k) {
  const t = d.trial,
    stop = stopOf(d),
    expect = instruction(d)
  const raw = k === 'Space' ? ' ' : k
  const move = { ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }
  const key = (move[raw] || raw).toLowerCase()
  if (stop.id === 'switch') return switcherKey(d, key)
  if (stop.id === 'gps') return gpsKey(t, raw, key)
  if (stop.id === 'input' && t.files) {
    if (raw === 'Tab') t.moreKeys = !t.moreKeys
    else if (key === 'r') t.files = false
    else if (['n', 'm', 'd'].includes(key)) d.error = 'This example renames the Hello folder. Press R.'
    return
  }
  if (t.list) return listKey(t, key, stop.id)
  if (stop.id === 'ir') {
    if (raw === 'Tab') {
      t.soundRemote = !t.soundRemote
      t.triedSound = true
    } else if (key === 'n' && !t.soundRemote) t.pos ^= 1
    return
  }
  if (stop.id === 'terminal' && key === 'f6') {
    t.pos ^= 1
    return
  }
  if (stop.id === 'editor') {
    if (raw === 'Ctrl+Tab' && t.pos < 2) {
      t.notes = !t.notes
      t.visitedNotes = true
    } else if (raw === 'Enter' && !t.notes && !t.pos) t.pos = 1
    else if (raw === 'Ctrl+M' && !t.notes && t.pos === 1) {
      t.mark = !t.mark
      t.selected = false
    } else if (raw === 'ArrowDown' && !t.notes && t.pos === 1) {
      t.moved = true
      t.selected = !!t.mark
    } else if (raw === 'Ctrl+C' && !t.notes && t.selected) {
      // Copying keeps the text and clears the mark, as in Editor.
      t.copied = true
      t.mark = false
      t.selected = false
    } else if (raw === 'Ctrl+F' && !t.notes && t.pos === 1 && t.visitedNotes && t.copied) t.pos = 2
    return
  }
  if (stop.id === 'keyboard') {
    if (raw === 'Enter' && !t.pos) t.pos = 1
    else if (raw === 'Fn+Esc' && t.pos === 1) t.sentEsc = true
    else if (raw === 'Fn+Space' && t.pos && t.pos !== 2) {
      t.previousMode = t.pos
      t.pos = 2
    } else if (t.pos === 2 && key === '2') t.pos = 3
    else if (t.pos === 2 && key === '1') t.pos = 1
    return
  }
  if (stop.id === 'camera') {
    if (t.gallery) {
      if (key === 'escape') t.gallery = 0
      else if (key === 'z' || key === 'c')
        t.gallery = 1 + next(t.gallery - 1 + (key === 'c' ? 1 : -1), t.photos.length)
    } else if (key === 'c' || key === 'z') t.zoomed = key === 'c'
    else if (key === '6' || key === 'enter') {
      t.photos.push(t.zoomed ? 'camera-zoom' : 'camera-full')
      t.reviewed = false
    } else if (key === '4') {
      t.gallery = t.photos.length
      t.reviewed = t.photos.length > 3 && t.photos.at(-1) === 'camera-zoom'
    }
    return
  }
  if (stop.id === 'messages') {
    if (raw === 'Tab') t.pos = t.pos ? 0 : 1
    else if (t.pos && raw === 'Hold-Space') t.pos = 2
    t.talking = false
    return
  }
  const match = expect && (expect === 'Space' ? raw === ' ' : key === expect.toLowerCase())
  if (t.controls && t.pos === 3 && key === '7') {
    t.controls.swapped = true
    t.controls.row = 2
    t.controls.values[2] = 0
    t.pos = 4
    return
  }
  if (stop.id === 'settings') {
    if (!t.pos && key === 'enter') t.pos = 1
    else if (t.pos && key === 'z') t.timeout = Math.max(0, t.timeout - 1)
    else if (t.pos && key === 'c') t.timeout = Math.min(timeoutChoices.length - 1, t.timeout + 1)
    return
  }
  if (t.controls && [1, 4].includes(t.pos) && /^[0-9]$/.test(key)) {
    d.error = 'Use numbers in Settings. Press Esc for Home, then Space, type quick and press Enter.'
    return
  }
  if (t.controls && [1, 4].includes(t.pos) && ['f', 'x', 'z', 'c'].includes(key)) {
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
  } else if (stop.id === 'store') {
    if (raw === ' ') t.search = true
    else if (['z', 'c'].includes(key)) t.tab = next(t.tab + (key === 'z' ? -1 : 1), 3)
  } else if (['radio', 'scope'].includes(stop.id) && ['c', 'z'].includes(key)) {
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
  if (t.gallery) return 'camera'
  if (t.notes) return 'file'
  if (stopOf(d).id === 'keyboard' && t.pos) return t.pos === 2 ? 'cancel' : 'devices'
  if (inMenu(t)) return 'cancel'
  if (t.list && t.picker == null && !(stopOf(d).id === 'sound' && !t.pos)) return 'list'
  if (t.pos > 0 && ['calc', 'editor', 'python', 'nfc', 'settings'].includes(stopOf(d).id)) return 'back'
  if (t.selection != null || t.away === 'switcher') return 'cancel'
  if (t.spell) return 'cancel'
  if (t.search) return stopOf(d).id === 'store' ? 'store' : 'home'
  if (t.focus === 'app' || t.focus === 'all') return 'home'
  if (t.controls && t.pos) return t.pos === 3 ? 'cancel' : 'home'
  return 'guide'
}
function practiseExample(d, k) {
  const t = d.trial
  if (k === 'Escape' && escapeTarget(d) === 'guide') {
    d.cardAt = 0
    return visit(d, 'card')
  }
  if (t.notes && k === 'Escape') t.notes = false
  else if (stopOf(d).id === 'keyboard' && k === 'Hold-Esc') return openStop(d, stopIndex('home'))
  else if (stopOf(d).id === 'keyboard' && k === 'Escape') {
    t.pos = t.pos === 2 ? t.previousMode : 0
    if (!t.pos) t.sentEsc = false
  } else if (liveView(d)) launcherKey(d, k)
  else if (k === 'Escape' && t.controls) t.pos = t.pos === 3 ? 2 : 0
  else if (k === 'Escape' && escapeTarget(d) === 'back') t.pos--
  else tryKey(d, k)
  finishExample(d)
}
function finishExample(d) {
  const t = d.trial
  // A new attempt earns its own completion, even on a previously visited topic.
  if (t.complete || instruction(d)) return
  t.complete = true
  d.seen.add(d.stop)
  d.cardAt = performance.now()
  visit(d, 'card')
}
function tourKey(d, k) {
  const key = { ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }[k] || k
  if (k === 'finish') return leaveTour(d)
  if (k === 'explore') return library(d)
  if (k === 'how' || (k === 'help' && ['card', 'demo'].includes(d.view))) {
    d.howFrom = d.view
    return visit(d, 'how')
  }
  if (k === 'guide' && d.view === 'typing' && d.beat === 0) return afterTyping(d)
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
      else if (k === 'Enter' || k === 'advance') advance(d)
      else if (k === 'Tab') library(d)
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
function howSteps(d) {
  const { id } = stopOf(d)
  return instructions[id]
}
// The key of a hint, as the kit prints it.
const capital = (word) => word[0].toUpperCase() + word.slice(1)
const hintKey = (goal) => ({ Space: 'Spc', Enter: 'Ent', Backspace: 'Bksp' })[goal] || capital(goal)
function practiceHint(d) {
  const t = d.trial,
    id = stopOf(d).id,
    goal = instruction(d)
  if (t.selection != null || t.away === 'switcher') {
    const shown = t.away ? gpsStrip[t.strip] : t.open[t.selection]
    if (goal === 'Backspace') return 'Bksp|Close ' + tasks[shown][1]
    if (goal === 'Enter') return 'Ent|Resume ' + tasks[shown][1]
    return 'Z/C|Move|Ent|Open'
  }
  if (id === 'input' && t.files) return t.moreKeys ? 'R|Rename|N/M|New|D|Delete' : 'Tab|More Keys'
  if (id === 'gps' && !t.complete && goal !== 'c')
    return { 'Hold-Esc': 'Hold Esc|Home', Space: 'Spc|Find', e: 'E|Type editor', Enter: 'Ent|Open', 'Fn+Tab': 'Fn+Tab|Switch Apps' }[goal]
  if (inMenu(t)) return { x: 'X|Favourite Key', f: 'F|Up', Enter: 'Ent|Choose', 7: '7|Key for GPS' }[goal] || ''
  if (t.spell)
    return syllables[t.spell]
      ? '1-6|Pick|Fn+Z/C|Page'
      : id === 'input' && goal && goal.length === 1
        ? hintKey(goal) + '|Type shijie'
        : 'Bksp|Erase'
  if (t.controls && [1, 4].includes(t.pos)) return 'F/X|Row|Z/C|Adjust'
  if (t.picker != null) return 'F/X|Move|Ent|Open'
  if (id === 'ir') return t.soundRemote ? 'Tab|TV' : 'Tab|Sound|N|Page'
  if (id === 'sound' && !t.pos) return t.recording ? 'R/Spc|Save' : 'R/Spc|Record'
  if (goal === 'PageDown') return 'Fn+M|Down 3'
  if (goal === 'PageUp') return 'Fn+L|Up 3'
  if (id === 'switch') return 'Fn+Tab|Switch Apps'
  if (t.gallery) return 'Z/C|Browse'
  if (t.controls && t.search)
    return goal === 'Enter'
      ? 'Ent|Edit All 8 Rows'
      : goal === 'Backspace'
        ? 'Bksp|Erase'
        : goal
          ? hintKey(goal) + '|Type quick'
          : 'Bksp|Erase'
  if (t.controls && t.pos === 2) return '3|Pick Airplane'
  if (t.controls && t.pos === 3) return '7|Swap in EXT Power'
  if (t.controls && t.focus === 'home' && !t.complete)
    return t.opened ? 'Spc|Type quick' : 'D|See 6 Controls'
  if (id === 'messages' && !t.pos) return 'Tab|Talk'
  if (id === 'messages' && t.pos) return t.talking ? 'Spc|Release' : 'Hold Spc|Talk|Tab|Chat'
  if (id === 'settings') {
    if (!t.pos) return 'Ent|Open Display'
    if (goal === 'Escape') return ''
    return 'C|Set to ' + timeoutChoices[t.timeout + 1] + (t.timeout ? '|Z|Shorter' : '')
  }
  if (goal === 'Escape') return ''
  if (id === 'store' && !t.search && !t.complete)
    return t.tab === 2 ? 'Spc|Find by Code' : t.tab === 1 ? 'C|See Updates' : 'C|See Installed'
  if (id === 'input' && goal === 'Ctrl+Space') return t.cn ? 'Ctrl+Spc|Use English' : 'Ctrl+Spc|Use Pinyin'
  if (id === 'terminal') return t.pos ? 'F6|40 Columns' : 'F6|80 Columns'
  if (!t.complete && ['gps', 'scope', 'radio'].includes(id)) {
    const views = { gps: ['Position', 'Trip'], scope: ['Waveform', 'Spectrum'], radio: ['Scope', 'Bursts'] }
    return 'C|See ' + views[id][t.pos]
  }
  if (goal === 'Fn+Esc') return 'Fn+Esc|Send Esc'
  if (goal === 'Fn+Space' || (id === 'keyboard' && t.pos === 3)) return 'Fn+Spc|Modes'
  if (goal === 'Ctrl+Tab') return 'Ctrl+Tab|' + (t.notes ? 'main.zig' : 'notes.md')
  if (goal === 'Ctrl+M') return 'Ctrl+M|Mark'
  if (goal === 'ArrowDown') return 'Fn+X|Select Down'
  if (goal === 'Ctrl+C') return 'Ctrl+C|Copy'
  if (id === 'camera')
    return (
      { c: 'C|Zoom In', z: 'Z|Zoom Out', 6: '6|Take Photo', 4: '4|Gallery' }[goal] || 'Z/C|Zoom|4|Gallery'
    )
  if (id === 'calc' && !t.pos) return 'Tab|Tools'
  if (id === 'keyboard' && !t.pos) return 'Ent|Connect USB'
  if (id === 'calc' && t.pos === 1) return 'Ent|Insert'
  if (id === 'calc' && t.pos === 2) return 'Ent|Run'
  if (id === 'python' && !t.pos) return 'Ent|Run convert.py'
  if (id === 'editor' && !t.pos) return 'Ent|Edit'
  if (id === 'keyboard' && t.pos === 2) return '2|Mouse'
  if (id === 'style' && !t.complete) return 'Hold Tab|Lock'
  if (t.focus === 'app') return ''
  if (t.search && !['store', 'search'].includes(id)) return 'Ctrl+Spc|Input'
  if (t.complete) {
    if (t.search) return 'Bksp|Erase'
    if (stopOf(d).frames[0] === 'live' && !(t.controls && t.pos)) return 'FXZC|Move|Ent|Open'
    if (['gps', 'scope', 'radio', 'store'].includes(id)) return 'Z/C|Views'
    return ''
  }
  if (id === 'pins')
    return {
      2: t.page ? '2|Open GPS' : '2|Open Files',
      7: '7|GPS',
      Tab: 'Tab|Menu',
      f: 'F|Up',
      c: 'C|Right',
      z: 'Z|Left',
    }[goal]
  if (id === 'home') return 'C|Right x' + (3 - t.pos) + '|Z|Left'
  if (id === 'search' && t.search)
    return t.typed && !'ssh'.startsWith(t.typed.toLowerCase()) ? 'Bksp|Erase' : hintKey(goal) + '|Type ssh'
  if (goal === 'Backspace') return 'Bksp|Erase'
  if (id === 'input' && t.cn && !t.typed.includes('世界')) return 'S|Start shijie'
  if (id === 'input' || (id === 'store' && t.search))
    return goal === 'Ctrl+Space' ? 'Ctrl+Spc|Switch' : hintKey(goal) + '|Type'
  const action = {
    Space: 'Search',
    Enter: 'Open',
    d: 'Controls',
    c: 'Next',
    z: 'Left',
    'Ctrl+F': 'Find',
    s: 'Share Note',
    t: 'Networks',
    3: 'Pick Row',
  }
  return hintKey(goal) + '|' + (action[goal] || 'Try')
}
// Make the mode change visible before Tab and Enter take on guide actions.
const takeaways = {
  home: 'You reached page 2. Z goes back across the edge.',
  style: 'Hold Tab anywhere. Unlocking keeps your place.',
  quick: 'EXT Power is now in row 3. Airplane is a spare in row 7.',
  settings: 'Display shows when the screen sleeps.',
  search: 'In Search, letters type. On Home, C moves right.',
  input: 'Tab shows the file keys. Ctrl+Space keeps the text.',
  editor: 'Ctrl+M selects, and Ctrl+F finds text while editing.',
  calc: 'The curve shows y = 4 at x = 2.',
  store: 'A share code can find an app by itself.',
  pins: 'Key 2 follows the page. Key 7 stays with GPS.',
  switch: 'Backspace closed Settings. GPS kept recording.',
  connections: 'T shows your saved networks.',
  messages: 'Talk shows new texts. Tab returns to Chat.',
  nfc: 'You can read a tag or share a note.',
  camera: 'Z/C zoom. Press 4 for Gallery.',
  keyboard: 'Switch modes to control a pointer or type.',
  gps: 'GPS kept recording while Editor was in front.',
  scope: 'Spectrum shows the frequency peaks.',
  radio: 'Compare bursts with signal levels.',
  ir: 'Tab changes remotes. N turns a page.',
  terminal: 'F6 switches the terminal width.',
  python: 'Check the output and exit status after each run.',
  sound: 'Timed notes link text to a moment in a recording.',
  games: 'Key Lab shows the keys you press.',
}
function nextExample(d) {
  const list = route(d)
  const step = list.indexOf(d.stop) + 1
  if (!d.browsing && step === list.length / 2) return 'A Capital Q'
  return stops[list[step]]?.title || (d.browsing ? 'All Topics' : 'One Last Hello')
}
function recap(d) {
  const stop = stopOf(d),
    done = d.trial.complete
  const list = route(d),
    step = list.indexOf(d.stop) + 1
  // Capture the exact selection, including any edits made during free practice.
  const result = document.createElement('canvas')
  result.width = ctx.canvas.width
  result.height = ctx.canvas.height
  result.getContext('2d').drawImage(ctx.canvas, 0, 0)
  bars(
    'Guide ' + step + '/' + list.length + (done ? ' / Done' : ' / Paused'),
    'Ent|' + (done ? 'Next' : 'Skip') + '|Esc|Resume|Fn+H|How|Tab|All',
    6,
  )
  meter(23, step, list.length)
  text(9, 34, stop.title, accent)
  rect(8, 54, 134, 73, main)
  ctx.drawImage(result, 9, 55, 132, 71)
  let line = '',
    y = 55
  for (const word of (done ? takeaways[stop.id] : practiceTip(d)).split(' ')) {
    if ((line + word).length > 19) {
      text(152, y, line, name)
      line = ''
      y += 18
    }
    line += word + ' '
  }
  text(152, y, line, name)
  text(9, 135, 'Next  ' + nextExample(d), txt)
}
function exerciseHints(d) {
  if (d.trial.controls && d.trial.pos === 1 && d.error) return 'Esc|Go Home first, then press Space.'
  const cue = practiceHint(d)
  if (stopOf(d).id === 'settings' && d.trial.pos)
    return cue ? cue + '|Esc|Summary' : 'Esc|Check Summary|Z|Shorter'
  const back = d.trial.controls && d.trial.pos === 1 ? 'Home > Space' : escapeTarget(d)
  return (cue ? cue + '|' : '') + 'Esc|' + capital(back)
}
// The task stays visible while the key hint explains the next action.
const tasksToTry = {
  home: 'Move to the second page of Home.',
  style: 'Lock, then return to the same place.',
  quick: 'Replace Airplane with EXT Power.',
  settings: 'Set Screen Timeout to 5 min.',
  search: 'Find SSH from Home.',
  input: 'Rename Hello with a Chinese word.',
  editor: 'Copy a line, check notes, find square.',
  calc: 'Plot the function x^2.',
  store: 'Find Field Notes by code N42.',
  pins: 'Give GPS key 7 and use it on page one.',
  switch: 'Close Settings, then resume GPS.',
  connections: 'Explore Network, SSH and Tailscale.',
  messages: 'Talk while your draft stays in Chat.',
  nfc: 'Share the note from this tag.',
  camera: 'Take and review a zoomed photo.',
  keyboard: 'Switch from typing to mouse control.',
  gps: 'Keep recording while you use Editor.',
  scope: 'Look for clipping in the waveform.',
  radio: 'Find recent radio bursts.',
  ir: 'Try Sound, then find Back on TV.',
  terminal: 'Compare 40 and 80 column views.',
  python: 'Check the output of convert.py.',
  sound: 'Record a note, then open Tracker.',
  games: 'Explore all three games.',
}
function exerciseGoal(d) {
  const t = d.trial
  if (stopOf(d).id === 'settings') {
    if (t.timeout === goalTimeout) return t.pos ? 'It is 5 min. Check the summary.' : 'Display now shows 5 min.'
    if (t.pos) return 'Tap C once to set ' + timeoutChoices[t.timeout + 1] + '.'
  }
  return tasksToTry[stopOf(d).id]
}
// Where the dots of Home's five pages start.
const dotsLeft = 284
// Read the rendered bar so changes to the kit's key spacing cannot cover a hint.
function drawCompletion(strip, edge) {
  const pixels = new Uint32Array(strip.data.buffer)
  const room = (width) => {
    for (let y = 154 * 4; y < strip.height; y++) {
      const row = y * strip.width
      for (let x = (edge - width) * 4; x < edge * 4; x++) if (pixels[row + x] !== pixels[row]) return false
    }
    return true
  }
  if (!room(22)) return
  const label = room(58)
  const x = edge - (label ? 52 : 16)
  // A check remains recognisable at native resolution when the word won't fit.
  for (let i = 0; i < 4; i++) rect(x + i, 160 + i, 2, 2, accent)
  for (let i = 0; i < 8; i++) rect(x + 3 + i, 163 - i, 2, 2, accent)
  if (label) text(x + 16, 157, 'done', accent)
}
function exerciseScreen(d) {
  const t = d.trial
  drawDemo(d)
  if (d.view === 'card') return recap(d)
  const strip = raster(8, 0, ['', exerciseHints(d)])
  const home = t.focus === 'home' && !inMenu(t) && stopOf(d).frames[0] === 'live' && !(t.controls && t.pos)
  // Keep the native page dots at the right end of the hint bar.
  const edge = home ? dotsLeft : 320
  ctx.putImageData(strip, 0, 0, 0, 153 * 4, edge * 4, 17 * 4)
  if (t.complete) drawCompletion(strip, edge)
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
  bars(stopOf(d).title, 'Esc|Back')
  howSteps(d).forEach((step, i) => {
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
    // Topics have their own icons, so no tile suggests an app.
    z.setIconSet(3)
    ctx.putImageData(raster(1, d.row, ['Explore Qubix', 'FXZC|Move|Ent|Open|Esc|Done', ...groups]), 0, 0)
    z.setIconSet(0)
    return
  }
  if (d.view === 'topics') {
    bars('Tour / ' + groups[d.group], 'F/X|Move|Ent|Try|Esc|Back')
    text(9, 30, 'Choose an example.', accent)
    route(d).forEach((n, i) =>
      lineAt(50 + 25 * i, stops[n].title, d.seen.has(n) ? 'Done' : 'Try', i === d.row),
    )
    return
  }
  if (d.view === 'end') {
    bars('Your Qubix', 'F/X|Move|Ent|Select|Esc|More', 6)
    text(10, 26, d.seen.size + ' of ' + stops.length + ' Examples Tried', accent)
    ;['Continue to ' + tourNext(d), 'Explore All Topics', 'Keyboard Guide', 'Theme and Key Sounds'].forEach(
      (title, i) =>
        lineAt(47 + 26 * i, title, ['', String(stops.length), String(lessons.length), ''][i], i === d.row),
    )
    return
  }
}
const keyLabel = (k, editing = false) =>
  ({
    PageUp: 'Fn+L',
    PageDown: 'Fn+M',
    ArrowUp: 'Fn+F',
    ArrowDown: 'Fn+X',
    ArrowLeft: 'Fn+Z',
    ArrowRight: 'Fn+C',
    'Hold-Tab': 'Hold Tab',
    'Hold-Space': 'Hold Space',
    'Hold-Esc': 'Hold Esc',
  })[k] ||
  (!editing && { f: 'F ↑', x: 'X ↓', z: 'Z ←', c: 'C →' }[k]) ||
  k
function launcherPad(t) {
  if (t.focus === 'app') return []
  if (t.search)
    return [
      'ArrowUp',
      'ArrowDown',
      ...(t.spell ? [] : ['PageUp', 'PageDown']),
      'Backspace',
      'Ctrl+Space',
      'Enter',
    ]
  return ['f', 'x', 'z', 'c', 'Enter', 'Space']
}
function quickPrompt(t, goal) {
  if (t.search) {
    if (goal === 'Backspace') return 'Press Backspace to correct the search to quick.'
    if (goal === 'Enter') return 'Quick Controls is selected. Press Enter for all eight rows in Settings.'
    return 'Type quick, then press Enter to edit all eight rows.'
  }
  if (t.controls.swapped) return 'EXT Power is now in row 3. Airplane moved to spare row 7.'
  if (t.pos === 1)
    return 'These six rows adjust values. F/X selects a row and Z/C adjusts it. To change the list, press Esc to return Home.'
  if (t.pos === 2) return 'Settings shows six rows and two spares below the line. Press 3 to pick Airplane.'
  if (t.pos === 3) return 'Airplane is marked Picked. Press 7 to put EXT Power in its place.'
  if (t.opened) return 'On Home, press Space to search. Type quick and press Enter to edit the list.'
  return 'Press D to see the six controls on Home. Look for Airplane in row 3.'
}
function exercisePrompt(t, stop, goal) {
  if (stop.id === 'style' && !t.complete)
    return 'Hold Tab here until the screen locks. No need to return Home.'
  if (t.focus === 'app') return 'You opened a tile.'
  if (t.focus === 'all') return 'All Apps lists every app by title. Press Esc to go back to Home.'
  if (inMenu(t))
    return (
      {
        x: 'This is the menu of the GPS tile. Press X for Favourite Key.',
        f: 'Press F to go back up to Favourite Key.',
        Enter: 'Favourite Key is selected. Press Enter to choose a key.',
        7: 'The list shows what each key opens now. Press 7 to give it to GPS.',
      }[goal] || 'Esc closes the menu of the tile.'
    )
  if (t.picker != null) return 'Choose ' + t.list[t.destination] + ' with F/X, then press Enter.'
  if (t.controls) return quickPrompt(t, goal)
  if (stop.id === 'ir') {
    if (t.soundRemote) return 'Sound has one page. Tap Tab to return to TV.'
    if (!t.triedSound) return 'Tap Tab to switch from TV to Sound. Holding Tab locks the device.'
    if (!t.pos) return 'Press N for page two of the TV remote.'
    return 'Back is selected. No signal was sent.'
  }
  if (stop.id === 'sound' && !t.pos)
    return t.recording
      ? 'The sample is recording. Tap R or Space to save it and read the timed notes.'
      : 'Tap R or Space to start a sample take. The microphone stays off.'
  if (goal === 'PageDown') return 'Press Fn+M to move down three results. Page Down also works here.'
  if (goal === 'PageUp') return 'Press Fn+L to return three rows. Page Up also works here.'
  if (stop.id === 'search' && t.search && !t.complete && !t.cn && goal !== 'Backspace')
    return 'Type ssh to filter the list. Fn+F/X moves one result at a time.'
  if (stop.id === 'settings') {
    const value = timeoutChoices[t.timeout]
    if (!t.pos && t.timeout === goalTimeout) return 'Display now shows 5 min. Brightness stayed at 70%.'
    if (!t.pos) return 'Display is selected. Press Enter to see the current timeout of ' + value + '.'
    if (goal === 'Escape') return 'Screen Timeout is now 5 min. Press Esc to check the Display summary.'
    return 'Tap C once to change Screen Timeout from ' + value + ' to ' + timeoutChoices[t.timeout + 1] + '.'
  }
  if (t.search && !['search', 'store'].includes(stop.id)) return 'Letters type in Search.'
  if (t.talking) return 'Release Space to listen.'
  if (stop.id === 'keyboard') {
    if (!t.pos) return 'Press Enter to connect to the simulated laptop over USB.'
    if (t.pos === 1)
      return t.sentEsc
        ? 'Esc reached the laptop. Use Fn+Space to choose a mode.'
        : 'Use Fn+Esc to send Escape to the laptop. The buttons below work without a physical Fn key.'
    if (t.pos === 2) return 'Press 2 to use the laptop’s pointer.'
    return 'Mouse is active. Fn+Space opens Modes again.'
  }
  if (stop.id === 'camera')
    return (
      {
        c: 'Press C to zoom in on the lighthouse.',
        6: 'Press 6 or Enter to take a sample photo.',
        4: 'The thumbnail changed. Press 4 to review the shot.',
        Escape: 'Use Z/C to browse photos. Esc restores the viewfinder.',
        z: 'The zoom level stayed the same. Press Z for the full frame.',
      }[goal] || takeaways.camera
    )
  if (stop.id === 'input' && t.files)
    return t.moreKeys
      ? 'The hint bar shows N, M, R and D. Press R to rename the Hello folder.'
      : 'Files shows your home folder with Hello selected. Tab shows more keys.'
  if (stop.id === 'editor') {
    if (t.notes) return 'Press Ctrl+Tab to return to main.zig.'
    if (!t.pos) return 'Press Enter to edit main.zig.'
    if (goal === 'Ctrl+M') return 'Press Ctrl+M to set a mark at the cursor.'
    if (goal === 'ArrowDown') return 'Hold Fn and press X to move down. The text from the mark to the cursor is selected.'
    if (goal === 'Ctrl+C') return 'Press Ctrl+C to copy the selection. Ctrl+X cuts and Ctrl+V pastes.'
    if (t.pos === 1)
      return t.visitedNotes
        ? 'The draft and cursor are intact. Press Ctrl+F to find square.'
        : 'The text is copied. Use Ctrl+Tab to check notes.md. The on-screen button works if your browser switches tabs.'
  }
  if (stop.id === 'messages') {
    if (!t.pos) return 'Press Tab to open Talk. Your chat draft stays here.'
    if (t.pos === 1) return 'Hold Space to talk. Release it to listen and see the incoming text.'
    return 'A text arrived while Talk was open. Press Tab to return to Chat.'
  }
  if (t.complete) return takeaways[stop.id]
  if (t.list && goal === 'Escape') return 'Press Esc to choose another app in this exercise.'

  if (stop.id === 'switch' && t.selection == null)
    return t.closed
      ? 'Open the switcher again and resume GPS.'
      : 'Hold Fn and tap Tab to open the switcher. You can also use the Fn+Tab button below.'
  if (stop.id === 'gps')
    return {
      c: 'GPS is recording. Tap C to see the next page.',
      'Hold-Esc': 'Hold Esc to go Home. GPS keeps recording in the background.',
      Space: 'GPS is selected on Home and still records. Press Space to find Editor.',
      e: 'Type E. Editor comes first.',
      'Fn+Tab': 'Editor is in front and GPS still records. Hold Fn and tap Tab to open the switcher.',
      z: 'Press Z to select GPS. It shows Running next to its memory.',
      Enter: t.away === 'search' ? 'Editor is selected. Press Enter to open it.' : 'GPS is selected and still recording. Enter resumes it.',
    }[goal]
  if (stop.id === 'pins')
    return {
      2: t.page
        ? 'Press 2 again. This time it opens GPS.'
        : 'Press 2 for Files, the second tile on page one.',
      7: 'Press 7 for GPS without turning the page.',
      Tab: 'Tap Tab on GPS for its menu.',
      f: 'Press F for the top row.',
      c: t.page ? 'Move right to GPS.' : 'Move right with C until you reach page two.',
      z:
        t.assigned || t.page > 1
          ? 'Move left with Z until you return to page one.'
          : 'Move left to the second tile.',
    }[goal]
  if (stop.id === 'switch') {
    const shown = tasks[t.open[t.selection]][1]
    if (goal === 'Backspace') return shown + ' is selected. Backspace, the Del key, closes it. The next app takes its place.'
    if (goal === 'Enter') return 'GPS is selected and still recording. Enter resumes it.'
    return 'Move with ' + goal.toUpperCase() + ' until ' + (t.closed ? 'GPS' : 'Settings') + ' is in the centre.'
  }
  if (stop.id === 'home')
    return (
      'Move right to page 2. Press C ' +
      (3 - t.pos) +
      (t.pos ? ' more ' : ' ') +
      (t.pos === 2 ? 'time.' : 'times.')
    )
  return 'Next Key · ' + keyLabel(goal, t.search || stop.id === 'input') + '    /    ' + stop.tip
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
    const target = escapeTarget(d)
    const guidance = exercisePrompt(t, stop, goal)
    const back = {
      guide: 'Esc returns to the guide.',
      camera: 'Esc returns to Camera.',
      file: 'Esc returns to the original file.',
      devices: 'Esc returns to Devices.',
      cancel:
        stop.id === 'keyboard'
          ? 'Esc returns to the previous mode.'
          : t.selection != null || t.away === 'switcher'
            ? 'Esc returns to the original app.'
            : inMenu(t) || (t.controls && !t.spell)
              ? 'Esc cancels the selection.'
              : 'Esc cancels spelling.',
      list: 'Esc opens the app list.',
      home: t.tried
        ? 'Esc returns to the grid and continues the exercise.'
        : 'Esc returns to Home, then Esc opens the guide.',
      store: 'Esc closes Search, then Esc opens the guide.',
      back: 'Esc goes back one screen.',
    }
    info(
      [d.error || guidance, (!t.complete && goal === 'Escape') || inMenu(t) ? null : back[target]]
        .filter(Boolean)
        .join(' '),
    )
    const options =
      {
        input: ['Ctrl+Space', 'shijie', 'nihao', '1', '!', 'Backspace'],
        store: ['z', 'c', 'Space', 'N42', 'Backspace'],
        search: t.search ? ['Space', 's', 'h', 'Backspace'] : [],
        messages: ['Tab'],
      }[stop.id] || []
    if (live) options.push(...launcherPad(t))
    if (stop.id === 'switch') {
      if (t.selection != null) options.push('z', 'c', 'Enter', 'Backspace')
      else options.push('Fn+Tab')
    }
    if (stop.id === 'input' && t.files) options.splice(0, options.length, 'Tab', 'r')
    if (stop.id === 'pins' && t.focus === 'home') {
      if (t.tile === 'favourite') options.splice(0, options.length, '7', '8', '9', '0')
      else options.push('Tab', '2', '7', '8', '9', '0')
    }
    if (t.picker != null) options.push('f', 'x', 'Enter')
    if (stop.id === 'ir') options.push('Tab', ...(t.soundRemote ? [] : ['n']))
    if (stop.id === 'sound' && t.picker == null && t.pos < 2) options.push('r', 'Space')
    if (stop.id === 'settings' && t.pos && t.timeout > 0) options.push('z')
    if (stop.id === 'terminal') options.push('F6')
    if (stop.id === 'messages' && t.pos) options.push('Hold-Space')
    if (stop.id === 'keyboard' && t.pos > 0) {
      if (t.pos === 2) options.push('1', '2')
      else options.push('Fn+Space')
      if (t.pos === 1) options.push('Fn+Esc')
    }
    if (stop.id === 'editor' && t.pos === 1) options.push('Ctrl+M', 'ArrowDown', 'Ctrl+C')
    if (stop.id === 'editor' && t.pos < 2) options.push('Ctrl+Tab')
    if (stop.id === 'camera') {
      options.push('z', 'c')
      if (!t.gallery) options.push('6', 'Enter', '4')
    }
    if (stop.id === 'quick' && t.search) options.push('quick')
    if (stop.id === 'quick' && [1, 4].includes(t.pos)) options.push('f', 'x', 'z', 'c')
    if (['scope', 'radio'].includes(stop.id) || (stop.id === 'gps' && !t.away)) options.push('z', 'c')
    if (stop.id === 'gps' && t.away === 'switcher') options.push('z', 'c', 'Enter')
    if (t.search && !live) options.push('Ctrl+Space')
    options.push('Hold-Tab')
    if (t.cn) options.push('shijie', 'nihao', '1')
    if (t.spell) options.push('ArrowLeft', 'ArrowRight', '2', '3', '4', '5', '6')
    const suggested =
      goal === 'Escape'
        ? null
        : live && t.focus !== 'home' && !(t.search && ['search', 'quick'].includes(stop.id))
          ? null
          : goal
    for (const k of new Set([suggested, ...options].filter(Boolean))) {
      if (['shijie', 'nihao', 'N42', 'quick'].includes(k))
        button('pad', 'Type ' + k, () => {
          for (const letter of k) act(d, letter)
        })
      else
        button(
          'pad',
          keyLabel(k, t.search || stop.id === 'input'),
          () => act(d, k),
          !t.complete && k === goal,
        )
    }
    press(t.complete ? 'Next Example' : 'Skip Example', 'advance', !!t.complete)
    if (t.complete) button('actions', 'Try Again', () => openStop(d, d.stop))
    if (target) press('Esc · ' + capital(target), 'Escape', !t.complete && goal === 'Escape')
    press('How To', 'how')
  } else if (d.view === 'card') {
    const done = d.trial.complete
    info(
      (done ? 'Done. ' : 'Paused. ' + practiceTip(d) + ' ') +
        'Enter ' +
        (done ? 'continues' : 'skips this example') +
        '. Esc resumes exactly where you left off.',
    )
    press(done ? 'Enter · Next Example' : 'Enter · Skip Example', 'Enter', done)
    if (done) button('actions', 'Try Again', () => openStop(d, d.stop))
    press('Esc · Resume', 'Escape', !done)
    press('Fn+H · How To', 'help')
    press('Tab · All Topics', 'Tab')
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
  if (!['library', 'card'].includes(d.view)) press('All Topics', 'explore')
  if (!['demo', 'card'].includes(d.view)) press(nextLabel, 'finish')
}
function tourPanel(d) {
  const inExample = ['card', 'demo', 'how'].includes(d.view)
  const stop = inExample ? stopOf(d) : null
  $('counter').textContent = d.seen.size + ' / ' + stops.length + ' COMPLETE'
  $('scope').textContent =
    'Follow the key hints. Finishing an exercise opens the guide once. Enter continues, Esc resumes and Fn+H reviews the steps.'
  $('type').textContent = stop ? 'LAUNCHER · ' + groups[d.group].toUpperCase() : 'LAUNCHER INTRODUCTION'
  $('step').textContent = stop?.title || (d.view === 'typing' ? 'Light the Cube' : 'Launcher Tour')
  $('explain').textContent =
    stop?.explain ||
    (d.view === 'typing'
      ? 'Each typing break lights one face of the cube. The greeting leads to five keyboard lessons, then ' +
        (personal(d) ? 'Home' : 'OS Setup') +
        '.'
      : 'Choose a topic to practise, or continue to ' + tourNext(d) + '.')
  $('steps').replaceChildren()
  if (stop)
    for (const step of howSteps(d)) {
      const item = document.createElement('li')
      item.textContent = step
      $('steps').append(item)
    }
  $('extra').textContent = stop
    ? ''
    : personal(d)
      ? 'Home keeps your current Linux configuration.'
      : 'A fresh image is set up right after the first five lessons.'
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
    $('type').textContent = 'TYPING BREAK · ' + (d.beat + 1) + ' / 3'
    $('scope').textContent =
      'Start with the highlighted letter. Five lessons teach the keys that setup needs. The other seven open the tour.'
  }
  moments.forEach(([label], i) => {
    const el = button('tests', label, () => openTyping(d, i))
    el.setAttribute('aria-pressed', String(d.view === 'typing' && d.beat === i))
  })
  for (const [label, i] of [
    ['Try Bilingual Typing', stopIndex('input')],
    ['Find an App in Store', stopIndex('store')],
    ['Explore All 24 Examples', -1],
  ]) {
    button('tests', label, () => {
      if (i < 0) library(d)
      else {
        d.browsing = false
        openStop(d, i)
      }
    })
  }
  button('tests', 'Keyboard Guide · 12 Lessons', () => tourKey(d, 'guide'))
  button('tests', 'Theme and Key Sounds', () => tourKey(d, 'look'))
  button('tests', 'Skip to ' + tourNext(d), () => leaveTour(d))
  $('resume').disabled = false
}
