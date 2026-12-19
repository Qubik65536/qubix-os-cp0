// Launcher tour sketches. Keep the feature examples separate from Linux setup.
const groups = ['Home', 'Typing', 'Apps', 'Sharing', 'Sensors', 'Tools']
// Each stop has a short explanation that also fits the device at 320 × 170.
const stops = [
  [
    'home',
    'Read the launcher',
    'Move with F X Z C. Cross the edge.',
    'The title bar shows status. Look below the six tiles for key hints and page dots. Move right three times to see the next page.',
    'c c c',
    'live',
  ],
  [
    'style',
    'Themes and Lock',
    'Change colours. Hold Tab to lock.',
    'Compare the same Home screen in Default and Orange. Hold Tab for 0.6 seconds to see the clock, status and Qubix cube. This demo leaves your preferences alone.',
    'c Hold-Tab',
    'live',
  ],
  [
    'quick',
    'Quick Controls',
    'D opens six controls on Home.',
    'Open the panel with D. In Settings you can swap one of the first six rows with a spare. This example shows selecting Airplane and highlighting EXT power.',
    'd Settings 3',
    'live quick quick-order quick-swap',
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
    'Compare the badges on both pages.',
    'Keys 1–6 follow the six visible tiles. Favourites 7–0 stay assigned across pages. Notice how tile 2 changes while Messages keeps its favourite shortcut.',
    'Page',
    'home-keys home-pins',
  ],
  [
    'switch',
    'App switcher',
    'From Editor, press Z twice for GPS.',
    'The preview strip shows the task and memory use. Compare the unsaved Editor draft with GPS recording. Enter would resume the selected app.',
    'z z',
    'switch-editor switch-editor switch-gps',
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
    'C changes the six readings.',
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
const stopIndex = (id) => stops.findIndex((stop) => stop.id === id)
const allStops = stops.map((_, i) => i)
const groupSize = stops.length / groups.length
const groupStops = (i) => allStops.slice(i * groupSize, (i + 1) * groupSize)
const tourViews = ['typing', 'library', 'topics', 'card', 'demo', 'end']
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
function openStop(d, i, trial = false) {
  d.stop = i
  d.group = Math.floor(i / groupSize)
  d.trial = {
    pos: 0,
    typed: stops[i].id === 'input' ? 'Hello ' : '',
    cn: false,
    spell: '',
    candidatePage: 0,
    keys: [],
    search: false,

    tab: 0,
  }
  visit(d, trial ? 'demo' : 'card')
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
      top = 104 + Math.floor(i / groupSize) * 20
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
function drawDemo(d) {
  const t = d.trial,
    stop = stopOf(d)
  if (stop.id === 'input') return inputPicture(t)
  if (t.search && (t.cn || /[^ -~]/.test(t.typed))) {
    const title = stop.id === 'store' ? 'store / find' : 'search'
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
  const frame = stop.frames[Math.min(t.pos, stop.frames.length - 1)]
  if (frame !== 'live') {
    picture(frame)
    if (stop.id === 'switch' && t.pos === 1) {
      rect(53, 69, 214, 29, tile)
      centered(78, 'One more Z for GPS', accent)
    }
    return
  }
  for (const k of t.keys) {
    if (k === 'Hold-Tab') {
      send('key down tab')
      z.wait(600)
      send('key up tab')
    } else if (stop.id === 'style') send('theme orange')
    else keyToZig(k)
  }
  ctx.putImageData(raster(0), 0, 0)
}
function tryKey(d, k) {
  const t = d.trial,
    stop = stopOf(d),
    expect = instruction(d)
  const raw = k === 'Space' ? ' ' : k
  const move = { ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }
  const key = (move[raw] || raw).toLowerCase()
  const match = expect && (expect === 'Space' ? raw === ' ' : key === expect.toLowerCase())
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
    if (t.search && stop.id !== 'store') {
      // Replay the committed text in the real launcher. Composition stays in the sketch.
      if (move[raw] && !t.spell) t.keys.push({ f: 'up', x: 'down', z: 'left', c: 'right' }[key])
      else t.keys = [' ', ...t.typed.toLowerCase()]
    }
  } else if (stop.id === 'store') {
    if (raw === ' ') t.search = true
    else if (['z', 'c'].includes(key)) t.tab = next(t.tab + (key === 'z' ? -1 : 1), 3)
  } else if (stop.id === 'home' || stop.id === 'search') {
    if (raw === ' ') {
      t.search = true
      t.keys = [' ']
    } else if (['f', 'x', 'z', 'c'].includes(key) && t.keys.length < 100)
      t.keys.push({ f: 'up', x: 'down', z: 'left', c: 'right' }[key])
  } else if (!match) {
    if (expect) d.error = 'Try ' + expect + ' for this example.'
    return
  } else if (stop.id === 'style') t.keys.push(k)
  if (stop.id === 'store') {
    const code = t.typed.toLowerCase()
    t.pos = t.search ? 3 + (code === 'field notes' ? 3 : 'n42'.startsWith(code) ? code.length : 0) : t.tab
  } else if (stop.id === 'search') {
    t.pos = t.search ? 1 + ('ssh'.startsWith(t.typed.toLowerCase()) ? t.typed.length : 0) : 0
  } else if (match) t.pos++
  if (!instruction(d)) d.seen.add(d.stop)
}
function tourKey(d, k) {
  const key = { ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }[k] || k
  if (k === 'finish') return leaveTour(d)
  if (k === 'explore') return library(d)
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
    case 'card':
      if (k === 'Escape') {
        if (d.browsing) visit(d, 'topics', d.stop % groupSize)
        else visit(d, 'end')
      } else if (k === 'Tab') advance(d)
      else if (k === 'Enter') openStop(d, d.stop, true)
      break
    case 'demo':
      if (k === 'advance' || (k === 'Tab' && instruction(d) !== 'Tab')) return advance(d)
      if (k === 'Escape' && !d.trial.spell && !d.trial.search) return openStop(d, d.stop)
      tryKey(d, k)
      break
    case 'end':
      if (k === 'Escape') library(d)
      else if (k === 'Enter') {
        if (d.row === 0) leaveTour(d)
        else if (d.row === 1) library(d)
        else tourKey(d, d.row === 2 ? 'guide' : 'look')
      } else if (['f', 'x'].includes(key)) d.row = next(d.row + (key === 'x' ? 1 : -1), 4)
  }
}
function tourScreen(d) {
  if (d.view === 'typing') return typingScreen(d)
  if (d.view === 'demo') return drawDemo(d)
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
  if (d.view === 'card') {
    const stop = stopOf(d),
      list = route(d),
      index = list.indexOf(d.stop)
    bars('tour / ' + (index + 1) + ' of ' + list.length, 'ent|try|tab|next|esc|back', 6)
    meter(23, index + 1, list.length)
    text(9, 35, stop.title, accent)
    const slot = document.createElement('canvas')
    slot.width = 1280
    slot.height = 680
    const outer = ctx
    ctx = slot.getContext('2d')
    ctx.scale(4, 4)
    drawDemo(d)
    ctx = outer
    rect(8, 55, 134, 73, main)
    ctx.drawImage(slot, 9, 56, 132, 71)
    let line = '',
      y = 57
    for (const word of stop.tip.split(' ')) {
      if ((line + word).length > 19) {
        text(152, y, line, name)
        line = ''
        y += 18
      }
      line += word + ' '
    }
    text(152, y, line, name)
    text(9, 135, 'Enter to try. Tab moves on.', txt)
    return
  }
}
function tourControls(d, press, info) {
  const nextLabel = 'Continue to ' + tourNext(d)
  if (d.view === 'typing') return typingControls(d, press, info)
  const testing = d.view === 'demo'
  if (testing) {
    const stop = stopOf(d),
      goal = instruction(d)
    info(
      d.error ||
        (goal
          ? 'Next key · ' + goal + '    /    ' + stop.tip
          : 'Example complete. Try other keys here or continue to the next stop.'),
    )
    const options =
      {
        input: ['Ctrl+Space', 'shijie', 'nihao', '1', '!', 'Backspace'],
        store: ['z', 'c', 'Space', 'N42', 'Backspace'],
        home: ['f', 'x', 'z', 'c'],
        search: ['Space', 's', 'h', 'Backspace'],
        style: ['c', 'Hold-Tab'],
      }[stop.id] || []
    if (d.trial.search) options.push('Ctrl+Space')
    if (d.trial.cn) options.push('shijie', 'nihao', '1')
    if (d.trial.spell) options.push('ArrowLeft', 'ArrowRight', '2', '3', '4', '5', '6')
    for (const k of new Set([goal, ...options].filter(Boolean))) {
      if (['shijie', 'nihao', 'N42'].includes(k))
        button('pad', 'Type ' + k, () => {
          for (const letter of k) act(d, letter)
        })
      else button('pad', { ArrowLeft: 'Fn+Z', ArrowRight: 'Fn+C' }[k] || k, () => act(d, k), k === goal)
    }
    press('Next example', 'advance', !goal)
    button('actions', 'Restart example', () => openStop(d, d.stop, true))
    press('Esc', 'Escape')
  } else if (d.view === 'card') {
    info(stopOf(d).explain)
    press('Try it', 'Enter', true)
    press('Next example', 'Tab')
    press('Back', 'Escape')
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
  if (d.view !== 'library') press('All topics', 'explore')
  press(nextLabel, 'finish')
}
function tourPanel(d) {
  const inExample = ['card', 'demo'].includes(d.view)
  const stop = inExample ? stopOf(d) : null
  $('counter').textContent = d.seen.size + ' / ' + stops.length + ' TRIED'
  $('scope').textContent = 'Jump directly into any example. Tab advances. Esc returns to its introduction.'
  $('type').textContent = stop ? 'LAUNCHER · ' + groups[d.group].toUpperCase() : 'LAUNCHER INTRODUCTION'
  $('step').textContent = stop?.title || flows[d.flow][0]
  $('explain').textContent = stop?.explain || flows[d.flow][2]
  $('extra').textContent = personal(d)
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
        openStop(d, n, true)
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
        openStop(d, i, true)
      }
    })
  }
  button('tests', 'Keyboard guide · 12 lessons', () => tourKey(d, 'guide'))
  button('tests', 'Theme and key sounds', () => tourKey(d, 'look'))
  button('tests', 'Skip to ' + tourNext(d), () => leaveTour(d))
  $('resume').disabled = false
}
