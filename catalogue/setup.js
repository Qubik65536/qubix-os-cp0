// First-boot design simulator. All state stays in this page, including synthetic failures.
const flows = [
  [
    'Guided tour',
    'Start with hands-on keys. Continue one screen at a time.',
    'Best for a new keyboard. The longer introduction can be skipped.',
  ],
  [
    'Essentials first',
    'Set up the device, then choose lessons and preferences.',
    'Keep required setup in order and save optional lessons for later.',
  ],
  [
    'Setup checklist',
    'Visit any section. Review points out missing essentials.',
    'Flexible for experienced users. More choices on the first screen.',
  ],
]
const sections = {
  guide: [
    'Keyboard guide',
    'Learn the printed layers and the Qubix shortcuts. Use the suggested keys below the display or your keyboard.',
  ],
  zone: [
    'Time zone',
    'Choose the standard UTC offset. Summer time adds the seasonal adjustment shown in the next field.',
  ],
  device: [
    'Device name',
    'The name identifies this computer on a network. Use a generated example or try a fictional name. Use letters, digits and internal hyphens.',
  ],
  account: [
    'Local account',
    'Choose a Linux user name. Use a simulated password and confirmation. This page never accepts a real password.',
  ],
  network: [
    'Connection',
    'Choose Wi-Fi, Ethernet or offline setup. Network examples and static settings are simulated.',
  ],
  clock: [
    'Date and time',
    'Use network time when connected. Set the clock manually when offline or if synchronisation fails.',
  ],
  ssh: [
    'Remote login',
    'This controls incoming SSH connections to the CardputerZero. The separate SSH app connects out to other computers.',
  ],
  look: [
    'Qubix preferences',
    'Preview the theme, select the starting input language and choose key sounds. Ctrl+Space changes input language in text fields.',
  ],
  review: [
    'Review and apply',
    'Check the summary. Enter on a row returns to that section. Changes are simulated only after confirmation.',
  ],
}
const systemSteps = ['zone', 'device', 'account', 'network', 'clock', 'ssh']
const personal = (d) => d.source !== 0 || d.settings
const steps = (d) =>
  personal(d)
    ? ['guide', 'look', 'review']
    : d.flow === 1
      ? [...systemSteps, 'guide', 'look', 'review']
      : ['guide', ...systemSteps, 'look', 'review']
const lessons = [
  ['Plain letters', 'Type abc', 'a b c', 'Plain keys type letters in a text field.'],
  [
    'Hold Shift',
    'Hold Shift and press A',
    'Shift+A',
    'Hold Shift while you type. Releasing it ends the modifier.',
  ],
  ['Tap Shift', 'Tap Shift, then type a b', 'Shift a b', 'A single tap applies Shift to just the next key.'],
  [
    'Lock Shift',
    'Tap twice, then type a b c',
    'Shift Shift a b c',
    'Double-tapping keeps Shift on until you release the lock.',
  ],
  ['Unlock', 'Tap Shift, then type a', 'Shift a', 'Tap the locked modifier once to return to lowercase.'],
  [
    'Blue symbols',
    'Type ! @ # with Sym',
    'Sym 1 Sym 2 Sym 3',
    'Sym selects the blue legends. Use the simulated Sym key for each symbol.',
  ],
  [
    'Orange functions',
    'Up, down, quieter, louder',
    'Fn f Fn x Fn s Fn d',
    'Fn selects the orange legends. Volume changes are simulated.',
  ],
  [
    'Mix the layers',
    'Type Hi Qubix!',
    'Shift h i Space Shift q u b i x Sym 1',
    'Combine uppercase letters, lowercase letters, a space and a symbol.',
  ],
  [
    'Move on Home',
    'Move right, then open Search',
    'c Space',
    'On Home, F/X/Z/C move the selection. Space opens Search.',
  ],
  [
    'Type in Search',
    'Type f, then move down',
    'f Fn x',
    'Plain letters type in Search. Fn with the same keys moves through matches.',
  ],
  [
    'Input language',
    'Switch to CN. Type nihao. Pick 1.',
    'Ctrl+Space n i h a o 1',
    'Ctrl+Space changes the input language. Pick the first Simplified Chinese candidate.',
  ],
  [
    'Home and lock',
    'Try tap and hold',
    'Esc Hold-Esc Tab Hold-Tab',
    'Tap Esc for Back. Hold it for Home. Tap Tab to change fields or hold it to lock. These actions stay inside practice.',
  ],
]
const shortcuts = [
  ['Fn + 1 ... 0', 'F1 ... F10'],
  ['Fn + O / P', 'F11 / F12'],
  ['Fn + Backspace', 'Delete'],
  ['Fn + Q', 'Play / pause'],
  ['Fn + W / E', 'Previous / next'],
  ['Fn + U / I', 'Dim / brighten'],
  ['Fn + A', 'Mute'],
  ['Fn + S / D', 'Volume - / +'],
  ['Fn + F X Z C', 'Up down left right'],
  ['Fn + H', 'Help'],
  ['Fn + J', 'Screenshot'],
  ['Fn + K / N', 'Home / End'],
  ['Fn + L / M', 'Page up / down'],
  ['Fn + B', 'Insert'],
  ['On Home, D', 'Quick Controls'],
  ['On Home, 1-6', 'Visible tiles'],
  ['On Home, 7-0', 'Favourites'],
  ['Ctrl + Space', 'EN / CN input'],
]
const offsets = [
  '-11:00',
  '-10:00',
  '-09:00',
  '-08:00',
  '-07:00',
  '-06:00',
  '-05:00',
  '-04:00',
  '-03:30',
  '-03:00',
  '-02:00',
  '-01:00',
  '+00:00',
  '+01:00',
  '+02:00',
  '+03:00',
  '+03:30',
  '+04:00',
  '+04:30',
  '+05:00',
  '+05:30',
  '+05:45',
  '+06:00',
  '+06:30',
  '+07:00',
  '+08:00',
  '+08:45',
  '+09:00',
  '+09:30',
  '+10:00',
  '+10:30',
  '+11:00',
  '+12:00',
  '+12:45',
  '+13:00',
  '+14:00',
]
const seasonal = (idx) =>
  [2, 3, 4, 5, 6, 7, 8, 11, 12, 13, 14, 28, 29, 32, 33].includes(idx) ? 60 : idx === 30 ? 30 : 0
const next = (n, count) => ((n % count) + count) % count
const fresh = (flow, source) => ({
  flow,
  source,
  view: 'start',
  row: 0,
  screen: '',
  done: new Set(),
  lesson: 0,
  part: 0,
  complete: false,
  name: '',
  user: '',
  password: false,
  confirm: false,
  network: '',
  zone: 12,
  summer: 0,
  sync: 0,
  date: '2026-12-19',
  time: '12:00',
  ssh: 0,
  theme: 0,
  language: 0,
  sounds: 1,
  wifi: 0,
  manual: '',
  secret: false,
  hiddenOpen: 0,
  staticFields: [0, 0, 0],
  error: '',
  fault: '',
  returnTo: '',
  settings: false,
  applied: false,
  progress: 0,
  guideHome: false,
})
let sessions,
  active = 1
const current = () => sessions[active]
const isGuided = (d) => d.flow === 0
const needed = (d) => (personal(d) ? [] : systemSteps.filter((k) => !d.done.has(k)))
const phase = (d) => (isGuided(d) ? steps(d) : d.flow === 1 && needed(d).length ? systemSteps : steps(d))
const isList = (d) => d.settings || d.flow === 2 || (d.flow === 1 && !needed(d).length)
const values = (d) => ({
  guide: d.complete ? 'Done' : d.lesson + 1 + ' / ' + lessons.length,
  zone: 'UTC' + offsets[d.zone] + (d.summer ? ' +' + seasonal(d.zone) + 'm' : ''),
  device: d.name.slice(0, 17) || 'Required',
  account: d.user.slice(0, 17) || 'Required',
  network: d.network || 'Choose',
  clock: d.sync ? d.date + ' ' + d.time : 'Network time',
  ssh: d.ssh ? 'Allow' : 'Off',
  look: (d.theme ? 'Orange' : 'Default') + ' / ' + (d.language ? 'CN' : 'EN'),
  review: personal(d) ? 'Finish' : 'Check',
})
function visit(d, view, row = 0) {
  d.view = view
  d.row = row
  d.error = ''
}
function hub(d, k) {
  const order = steps(d)
  visit(d, 'list', Math.max(0, order.indexOf(k)))
}
function openStep(d, key) {
  if (!steps(d).includes(key)) return
  d.screen = key
  if (key === 'guide') {
    if (d.complete) {
      d.lesson = 0
      d.complete = false
    }
    d.part = 0
  }
  if (key === 'clock' && d.network === 'Offline') d.sync = 1
  // Back and the browser jump links cancel unconfirmed changes.
  if (key === 'look') d.original = { theme: d.theme, language: d.language, sounds: d.sounds }
  if (key === 'ssh') d.original = { ssh: d.ssh }
  if (key === 'zone') d.original = { zone: d.zone, summer: d.summer }
  visit(d, key)
}
function finish(d) {
  const k = d.screen
  d.original = null
  d.done.add(k)
  if (d.returnTo) {
    d.returnTo = ''
    openStep(d, 'review')
    return
  }
  if (d.guideHome) {
    d.guideHome = false
    visit(d, 'home')
    return
  }
  if (isList(d)) {
    const todo = needed(d)[0] || steps(d).find((s) => !d.done.has(s))
    hub(d, todo || 'review')
  } else {
    const list = phase(d)
    openStep(d, list[list.indexOf(k) + 1] || 'review')
  }
}
function begin(d) {
  if (isList(d)) hub(d, 'guide')
  else openStep(d, phase(d)[0])
}
function cancelDraft(d) {
  if (d.original) Object.assign(d, d.original)
  d.original = null
}
function back(d) {
  if (d.view === 'home') return
  if (d.view === 'reference') {
    visit(d, 'guide')
    return
  }
  if (d.view === 'confirm') {
    visit(d, 'review', steps(d).length - 1)
    return
  }
  if (d.view === 'list') {
    visit(d, d.settings ? 'home' : 'start')
    return
  }
  if (d.view === 'wifiForm') {
    visit(d, 'wifi', d.wifi)
    return
  }
  if (['wifi', 'ether', 'static', 'netError', 'scanError'].includes(d.view)) {
    visit(d, 'network')
    return
  }
  if (d.view === 'failed') {
    visit(d, 'review')
    return
  }
  if (d.view === 'guide' && d.guideHome) {
    d.guideHome = false
    visit(d, 'home')
    return
  }
  cancelDraft(d)
  if (d.returnTo) {
    d.returnTo = ''
    openStep(d, 'review')
    return
  }
  if (isList(d)) hub(d, d.screen)
  else {
    const list = phase(d),
      prev = list.indexOf(d.screen) - 1
    if (prev >= 0) openStep(d, list[prev])
    else visit(d, 'start')
  }
}
function sample(d, k) {
  if (k === 'name') d.name = 'demo' + String(10 + Math.floor(Math.random() * 90))
  if (k === 'user') d.user = 'sampleuser'
}
function connect(d, kind) {
  if (d.fault === 'link' && kind !== 'Offline') {
    d.fault = ''
    d.retry = kind
    visit(d, 'netError')
    return
  }
  if (d.network !== kind && !(d.network === '' && kind !== 'Offline')) {
    d.done.delete('clock')
    d.sync = kind === 'Offline' ? 1 : 0
  }
  d.network = kind
  d.secret = false
  finish(d)
}
function problem(d, msg) {
  d.error = msg
}
function submit(d) {
  switch (d.view) {
    case 'device':
      if (!/^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/i.test(d.name)) return problem(d, 'Check the device name')
      break
    case 'account':
      if (!/^[a-z_][a-z0-9_-]{0,31}$/.test(d.user) || d.user === 'root')
        return problem(d, 'Check the username')
      if (!d.password || !d.confirm) return problem(d, 'Confirm the sample password')
      break
    case 'wifiForm':
      if (d.wifi === 2 && (!d.manual || d.manual.length > 32))
        return problem(d, 'Network name needs 1 to 32 bytes')
      if (needsPassword(d) && !d.secret) return problem(d, 'Choose the sample credential')
      return connect(d, 'Wi-Fi')
    case 'static':
      if (!d.staticFields[0] || !d.staticFields[1]) return problem(d, 'Set address and gateway')
      return connect(d, 'Ethernet / manual')
    case 'clock':
      if (!d.sync && d.fault === 'sync') {
        d.fault = ''
        d.sync = 1
        return problem(d, 'No sync. Set date and time.')
      }
      if (d.sync) {
        const dt = new Date(d.date + 'T00:00:00Z')
        if (
          !Number.isFinite(+dt) ||
          dt.toISOString().slice(0, 10) !== d.date ||
          !/^([01]\d|2[0-3]):[0-5]\d$/.test(d.time)
        )
          return problem(d, 'Check date and time')
      }
      break
  }
  finish(d)
}
const needsPassword = (d) => d.wifi === 0 || (d.wifi === 2 && !d.hiddenOpen)
const field = (title, key) => ({ title, key })
const choice = (title, value, change) => ({ title, value, change })
const action = (title, run, value = '') => ({ title, run, value })
function fields(d) {
  function select(title, key, labels) {
    return choice(title, labels[d[key]], (delta) => {
      d[key] = next(d[key] + delta, labels.length)
    })
  }
  const ok = action('Continue', () => submit(d), 'Enter')
  const secret = (title, key) =>
    action(
      title,
      () => {
        if (key === 'confirm' && !d.password) return problem(d, 'Set a sample password first')
        if (key === 'confirm' && d.fault === 'match') {
          d.fault = ''
          d.confirm = false
          return problem(d, 'Mismatch. Try again.')
        }
        d[key] = true
        if (key === 'password') d.confirm = false
        d.row++
      },
      d[key] ? '********' : 'Sample',
    )
  switch (d.view) {
    case 'list':
      return steps(d).map((k) =>
        action(sections[k][0], () => openStep(d, k), d.done.has(k) ? 'Done' : values(d)[k]),
      )
    case 'zone': {
      const m = seasonal(d.zone)
      return [
        choice('UTC offset', offsets[d.zone], (delta) => {
          d.zone = next(d.zone + delta, offsets.length)
          d.summer = 0
        }),
        ...(m ? [select('Time mode', 'summer', ['Winter', 'Summer +' + m + 'm'])] : []),
        ok,
      ]
    }
    case 'device':
      return [field('Device name', 'name'), ok]
    case 'account':
      return [field('Username', 'user'), secret('Password', 'password'), secret('Confirm', 'confirm'), ok]
    case 'network':
      return [
        action('Wi-Fi', () => {
          d.secret = false
          visit(d, 'wifi')
        }),
        action('Ethernet', () => visit(d, 'ether')),
        action('Continue offline', () => connect(d, 'Offline'), 'Manual time'),
      ]
    case 'wifi':
      return [
        ...['Secured network', 'Open network', 'Hidden network'].map((s, i) =>
          action(
            s,
            () => {
              d.wifi = i
              d.secret = false
              visit(d, 'wifiForm')
            },
            ['Personal', 'Open', 'Manual'][i],
          ),
        ),
        action('Enterprise network', () => problem(d, 'Unsupported. Choose another network.')),
        action('Scan again', () => {
          d.row = 0
          d.error = 'Updated sample results'
        }),
      ]
    case 'wifiForm':
      return [
        ...(d.wifi === 2
          ? [field('Network name', 'manual'), select('Security', 'hiddenOpen', ['Personal', 'Open'])]
          : []),
        ...(needsPassword(d) ? [secret('Wi-Fi password', 'secret')] : []),
        action('Connect', () => submit(d), needsPassword(d) ? 'Personal' : 'Open'),
      ]
    case 'ether':
      return [
        action('Automatic', () => connect(d, 'Ethernet / DHCP'), 'DHCP'),
        action('Manual IPv4', () => visit(d, 'static')),
      ]
    case 'static':
      return [
        ...['Address / prefix', 'Gateway', 'DNS'].map((s, i) =>
          choice(s, d.staticFields[i] ? 'Sample set' : i === 2 ? 'Optional' : 'Required', () => {
            d.staticFields[i] ^= 1
          }),
        ),
        ok,
      ]
    case 'scanError':
      return [
        action('Scan again', () => visit(d, 'wifi')),
        action('Enter hidden network', () => {
          d.wifi = 2
          d.secret = false
          visit(d, 'wifiForm')
        }),
        action('Continue offline', () => connect(d, 'Offline')),
      ]
    case 'netError':
      return [
        action('Retry', () => connect(d, d.retry)),
        action('Change connection', () => visit(d, 'network')),
        action('Continue offline', () => connect(d, 'Offline')),
      ]
    case 'clock':
      return [
        d.network === 'Offline'
          ? choice('Clock', 'Manual', () => {})
          : select('Clock', 'sync', ['Network time', 'Manual']),
        ...(d.sync ? [field('Date', 'date'), field('Time', 'time')] : []),
        ok,
      ]
    case 'ssh':
      return [select('SSH server', 'ssh', ['Off', 'Allow inbound']), ok]
    case 'look':
      return [
        select('Theme', 'theme', ['Default', 'Orange']),
        select('Input', 'language', ['English', 'Pinyin']),
        select('Key sounds', 'sounds', ['Off', 'On']),
        ok,
      ]
    case 'review':
      return [
        ...steps(d)
          .slice(0, -1)
          .map((k) =>
            action(
              sections[k][0],
              () => {
                d.returnTo = 'review'
                openStep(d, k)
              },
              d.done.has(k) ? values(d)[k] : k === 'guide' || k === 'look' ? 'Optional' : 'Required',
            ),
          ),
        action(
          needed(d).length ? 'Finish required steps' : personal(d) ? 'Save and go Home' : 'Review changes',
          () => {
            if (needed(d).length) {
              const first = needed(d)[0]
              d.returnTo = 'review'
              openStep(d, first)
            } else visit(d, 'confirm')
          },
          'Enter',
        ),
      ]
    default:
      return []
  }
}
function target(d) {
  return lessons[d.lesson][2].split(' ')
}
function practise(d, k) {
  const sequence = target(d),
    goal = sequence[d.part]
  if (k === 'reference' || k === '?') {
    visit(d, 'reference')
    return
  }
  if (k === 'skip' || k === '0') {
    if (d.guideHome) {
      d.guideHome = false
      visit(d, 'home')
      return
    }
    if (d.returnTo) {
      d.returnTo = ''
      openStep(d, 'review')
      return
    }
    if (isGuided(d) && !d.settings) openStep(d, steps(d)[1])
    else if (d.flow === 1 && needed(d).length) openStep(d, needed(d)[0])
    else hub(d, 'look')
    return
  }
  if (k === 'Backspace') {
    d.part = Math.max(0, d.part - 1)
    return
  }
  if (k === 'Escape' && goal !== 'Esc') {
    back(d)
    return
  }
  if (d.part === sequence.length) {
    if (k !== 'Enter') return
    if (d.lesson === lessons.length - 1) {
      d.complete = true
      finish(d)
    } else {
      d.lesson++
      d.part = 0
    }
    return
  }
  const pressed = { ' ': 'Space', Escape: 'Esc', ArrowUp: 'f', ArrowDown: 'x' }[k] || k
  if (pressed.toLowerCase() !== goal.toLowerCase()) return problem(d, 'Try ' + goal + ' next')
  d.part++
}
function simulateApply(d) {
  if (d.fault === 'apply') {
    d.fault = ''
    visit(d, 'failed')
    return
  }
  d.applied = true
  const local = personal(d)
  d.settings = true
  visit(d, local ? 'home' : 'restart')
}
function act(d, k) {
  const step = d.view
  const old = [d.name, d.user, d.password, d.confirm, d.date, d.time, d.sync]
  handle(d, k)
  if (
    ['account', 'device', 'clock'].includes(step) &&
    step === d.view &&
    [d.name, d.user, d.password, d.confirm, d.date, d.time, d.sync].some((v, i) => v !== old[i])
  )
    d.done.delete(step)
}
function handle(d, k) {
  d.error = ''
  switch (d.view) {
    case 'start':
      if (k === 'Enter') begin(d)
      else if (k === 'guide' || k === 'g') openStep(d, 'guide')
      else if (k === 'Escape' && d.source) visit(d, 'home')
      return
    case 'guide':
      return practise(d, k)
    case 'reference':
      if (k === 'Escape' || k === 'Enter') visit(d, 'guide')
      else if (['f', 'x', 'ArrowUp', 'ArrowDown'].includes(k))
        d.row = next(d.row + (['f', 'ArrowUp'].includes(k) ? -1 : 1), shortcuts.length)
      return
    case 'home':
      if (k === 'guide' || k === 'g') {
        d.guideHome = true
        openStep(d, 'guide')
      }
      if (k === 'Enter' || k === '1') {
        d.settings = true
        openStep(d, 'look')
      }
      return
    case 'confirm':
      if (k === 'Escape') back(d)
      if (k === 'Enter') {
        d.progress = 0
        visit(d, 'applying')
      }
      return
    case 'applying':
      return
    case 'failed':
      if (k === 'Enter') {
        d.progress = 0
        visit(d, 'applying')
      }
      if (k === 'Escape') back(d)
      return
    case 'restart':
      if (k === 'Enter') {
        if (d.fault === 'restart') {
          d.fault = ''
          return problem(d, 'Restart failed. Enter retries.')
        }
        visit(d, 'home')
      }
      return
  }
  if (k === 'Escape') {
    back(d)
    return
  }
  const rows = fields(d),
    selected = rows[d.row]
  if (!selected) return
  if (k === 'sample' && selected.key) {
    if (selected.key === 'manual') d.manual = 'Example'
    else if (['date', 'time'].includes(selected.key))
      d[selected.key] = selected.key === 'date' ? '2026-12-19' : '12:00'
    else sample(d, selected.key)
  } else if (k === 'clear' && selected.key) d[selected.key] = ''
  else if (k === 'Enter') {
    if (selected.run) selected.run()
    else d.row = Math.min(rows.length - 1, d.row + 1)
  } else if (k === 'Tab' || k === 'ArrowDown' || k === 'ArrowUp') {
    d.row = next(d.row + (k === 'ArrowUp' ? -1 : 1), rows.length)
  } else if (selected.key) {
    if (k === 'Backspace') d[selected.key] = d[selected.key].slice(0, -1)
    else if (/^[ -~]$/.test(k) && d[selected.key].length < 64) d[selected.key] += k
  } else if (k === 'x' || k === 'f') d.row = next(d.row + (k === 'x' ? 1 : -1), rows.length)
  else if (selected.change && ['z', 'c', 'ArrowLeft', 'ArrowRight'].includes(k))
    selected.change(['z', 'ArrowLeft'].includes(k) ? -1 : 1)
}
function bars(title, keys, mode = 8) {
  ctx.putImageData(raster(mode, 0, [title, keys]), 0, 0)
}
function lineAt(y, title, value, selected) {
  const fg = box(5, y, 310, 22, selected)
  text(11, y + 5, title, fg)
  text(307 - value.length * 8, y + 5, value, selected && !orange ? on : txt)
}
function meter(y, n, total) {
  const w = 308 / total
  for (let j = 0; j < total; j++) rect(6 + Math.floor(j * w), y, Math.floor(w) - 2, 3, j < n ? accent : main)
}
function welcome(d) {
  const local = personal(d)
  bars(
    local ? 'qubix / welcome' : 'qubix / first boot',
    local ? 'ent|start|esc|home' : 'ent|start|g|guide',
    6,
  )
  const [title, hint] = [
    ['Learn the keys', 'Practise first, then configure.'],
    local
      ? ['Keep your setup', 'Your Linux settings stay intact.']
      : ['Set up Qubix', 'Time zone, device, then account.'],
    ['Your checklist', 'Complete sections in any order.'],
  ][d.flow]
  // Use the same colour roles as the device, including for the diagram.
  if (d.flow === 0) {
    for (const [i, key] of ['shift', 'sym', 'fn'].entries()) {
      const x = 10 + i * 101
      const fg = box(x, 30, 97, 35, i === 0)
      text(x + 49 - 4 * key.length, 42, key, fg)
    }
  } else if (d.flow === 1) {
    const labels = local ? ['Keys', 'Style', 'Review'] : ['Time', 'Device', 'User']
    labels.forEach((label, i) => {
      const x = 10 + i * 104
      const fg = box(x, 33, 91, 29, i === 0)
      text(x + 9, 41, String(i + 1), i === 0 ? fg : accent)
      text(x + 27, 41, label, fg)
      if (i < 2) rect(x + 91, 47, 13, 1, main)
    })
  } else {
    for (let j = 0; j < 3; j++) {
      const y = 28 + j * 16
      rect(10, y, 11, 11, main)
      rect(12, y + 2, 7, 7, bg)
      rect(29, y + 3, [80, 125, 94][j], 4, icon)
    }
    right(42, steps(d).length + ' sections', accent)
  }
  text(10, 85, title, name)
  text(10, 105, hint, txt)
  rect(10, 126, 300, 1, main)
  text(10, 134, ['Fresh image', 'Preconfigured image', 'Installed on stock'][d.source], accent)
}
function practiceScreen(d) {
  const [title, task] = lessons[d.lesson],
    keys = target(d),
    ready = d.part === keys.length
  bars(
    'keys ' + (d.lesson + 1) + '/' + lessons.length,
    ready ? 'ent|next|esc|back' : 'bksp|undo|0|skip|?|help',
  )
  meter(22, d.lesson + Number(ready), lessons.length)
  text(9, 33, title, accent)
  text(9, 53, task, name)
  const from = d.lesson === 11 ? Math.max(0, d.part - 1) : Math.max(0, Math.min(d.part - 2, keys.length - 4))
  const shown = keys.slice(from, from + (d.lesson === 11 ? 3 : 4))
  let x = 8
  for (const [i, k] of shown.entries()) {
    const hit = i + from === d.part,
      w = 14 + 8 * k.length
    const fg = box(x, 78, w, 28, hit)
    text(x + 7, 86, k, i + from < d.part ? accent : fg)
    x += w + 5
  }
  const feedback = [
    'abc',
    'A',
    'Ab',
    'ABC',
    'a',
    '!@#',
    'Up Down - +',
    'Hi Qubix!',
    'Files selected / Search',
    'f / Down',
    'CN / candidate 1',
    'Back Home Tab Lock',
  ]
  const progress = [
    ['a', 'ab'],
    [],
    ['Shift once', 'A'],
    ['Shift once', 'Shift locked', 'A', 'AB'],
    ['Shift off'],
    ['Sym once', '!', '!  Sym', '!@', '!@  Sym'],
    ['Fn', 'Up', 'Up   Fn', 'Up Down', 'Up Down  Fn', 'Volume -', 'Volume -  Fn'],
    [
      'Shift',
      'H',
      'Hi',
      'Hi _',
      'Hi  Shift',
      'Hi Q',
      'Hi Qu',
      'Hi Qub',
      'Hi Qubi',
      'Hi Qubix',
      'Hi Qubix  Sym',
    ],
    ['Files selected'],
    ['f', 'f  Fn'],
    ['CN', 'CN', 'CN', 'CN', 'CN', 'CN'],
    ['Back', 'Home', 'Tab'],
  ][d.lesson]
  text(
    9,
    115,
    d.error || (ready ? feedback[d.lesson] : progress[d.part - 1] || 'Next  ' + keys[d.part]),
    d.error ? accent : name,
  )
  if (d.lesson === 10 && d.part > 0 && !d.error) {
    ctx.fillStyle = accent
    ctx.font = '12px system-ui'
    ctx.fillText(ready ? '你好' : 'nihao'.slice(0, d.part - 1) + (d.part === 6 ? '  1 你好' : ''), 205, 125)
  }
  text(9, 134, ready ? 'Complete. Press Enter.' : 'Step ' + (d.part + 1) + ' of ' + keys.length, txt)
}
function listScreen(d, rows) {
  const selected = rows[d.row],
    editing = selected.key
  const title =
    {
      list: 'setup / checklist',
      review: 'review',
      wifi: 'wi-fi / scan',
      wifiForm: 'wi-fi / join',
      ether: 'ethernet',
      static: 'manual ipv4',
      scanError: 'no networks found',
      netError: 'connection failed',
    }[d.view] || sections[d.screen][0].toLowerCase()
  bars(
    title,
    editing
      ? 'tab|field|ent|next|esc|back'
      : selected.change
        ? 'z/c|change|ent|next|esc|back'
        : 'f/x|move|ent|open|esc|back',
  )
  const start = Math.max(0, Math.min(d.row - 2, rows.length - 4))
  const i = steps(d).indexOf(d.screen)
  text(
    9,
    24,
    editing
      ? selected.title
      : d.view === 'list'
        ? needed(d).length
          ? 'Choose a section'
          : 'Optional steps or review'
        : d.view === 'review'
          ? 'Enter edits a row'
          : personal(d)
            ? 'Personal setup'
            : 'Setup ' + (i + 1) + '/' + steps(d).length,
    accent,
  )
  right(24, d.row + 1 + ' / ' + rows.length, txt)
  rows.slice(start, start + 4).forEach((r, n) => {
    const hit = start + n === d.row,
      y = 41 + n * 24
    if (r.key && hit) {
      const img = raster(10, 0, ['', '', d[r.key].slice(-33)])
      ctx.putImageData(img, 0, (y - 54) * 4, 16, 54 * 4, 312 * 4, 23 * 4)
    } else lineAt(y, r.title, r.key ? (d[r.key] || 'Empty').slice(-17) : r.value, hit)
  })
  const info = {
    device: 'Letters, digits and hyphens',
    account: 'Sample credentials only',
    network: 'Wi-Fi, cable or offline',
    ssh: 'Incoming access to this device',
    clock: d.sync ? 'YYYY-MM-DD   HH:MM' : 'Set from the network',
    zone: 'Standard offset, then season',
    look: 'Qubix preferences only',
    review: needed(d).length + ' required steps left',
    netError: 'Sample network unavailable',
    list: steps(d).filter((k) => d.done.has(k)).length + ' completed',
  }[d.view]
  text(8, 139, (d.error || info || 'Esc returns to the previous page').slice(0, 38), d.error ? accent : txt)
}
function paint(d, cv) {
  ctx = cv.getContext('2d')
  ctx.setTransform(4, 0, 0, 4, 0, 0)
  orange = !!d.theme
  ;[bg, tile, main, accent, txt, name, icon, on, sel] = palettes[+orange]
  startFrame()
  if (d.view === 'start') return welcome(d)
  if (d.view === 'guide') return practiceScreen(d)
  if (d.view === 'home') {
    ctx.putImageData(raster(0), 0, 0)
    return
  }
  if (d.view === 'reference') {
    bars('keys / reference', 'f/x|move|esc|guide')
    const first = Math.max(0, Math.min(d.row - 2, shortcuts.length - 5))
    shortcuts.slice(first, first + 5).forEach(([k, v], i) => lineAt(25 + 25 * i, k, v, d.row === first + i))
    return
  }
  const rows = fields(d)
  if (rows.length) return listScreen(d, rows)
  const [heading, first, second, keys] = {
    confirm: [
      'Apply these choices?',
      personal(d) ? 'Qubix preferences only.' : 'Create account and save settings.',
      personal(d) ? 'Keep existing Linux setup.' : 'A restart follows setup.',
      'ent|apply|esc|review',
    ],
    applying: ['Applying settings', 'Checking the selected changes...', 'Simulation only.', ''],
    failed: [
      'Setup interrupted',
      'Could not apply the changes.',
      'Review settings or retry.',
      'ent|retry|esc|review',
    ],
    restart: [
      'Setup complete',
      'Restart to use Qubix.',
      d.error || 'Your settings are saved.',
      'ent|restart',
    ],
  }[d.view]
  bars('setup / finish', keys)
  text(10, 37, heading, accent)
  text(10, 63, first, name)
  text(10, 86, second, txt)
  meter(123, d.view === 'applying' ? d.progress : 10, 10)
}

// The surrounding browser controls let reviewers jump past already familiar steps.
function jump(d, key) {
  cancelDraft(d)
  d.guideHome = false
  d.returnTo = ''
  d.fault = ''
  openStep(d, key)
}
function scenario(d, kind) {
  if (kind === 'match') {
    jump(d, 'account')
    sample(d, 'user')
    d.password = true
    d.confirm = false
    d.done.delete('account')
    d.row = 2
  } else if (kind === 'scan') {
    jump(d, 'network')
    visit(d, 'scanError')
  } else if (kind === 'link') {
    jump(d, 'network')
    visit(d, 'wifi')
  } else if (kind === 'offline') {
    jump(d, 'network')
    connect(d, 'Offline')
    openStep(d, 'clock')
  } else if (kind === 'sync') {
    jump(d, 'network')
    connect(d, 'Wi-Fi')
    openStep(d, 'clock')
    d.sync = 0
    d.row = 1
  } else {
    if (!personal(d)) {
      sample(d, 'name')
      sample(d, 'user')
      d.password = d.confirm = true
      d.network = 'Wi-Fi'
      d.sync = 0
      systemSteps.forEach((k) => d.done.add(k))
    }
    jump(d, 'review')
    d.row = steps(d).length - 1
  }
  d.fault = kind
}
function reopen(d) {
  if (d.applied || d.view === 'home') {
    d.guideHome = false
    d.returnTo = ''
    visit(d, 'home')
    return
  }
  d.password = d.confirm = d.secret = d.guideHome = false
  d.done.delete('account')
  jump(d, needed(d)[0] || 'look')
  d.error = 'Resumed. Credentials cleared.'
}
function button(parent, label, run, primary = false) {
  const el = document.createElement('button')
  el.textContent = label
  if (primary) el.className = 'primary'
  el.onclick = () => {
    run()
    render()
    $('lcd').focus({ preventScroll: true })
  }
  $(parent).append(el)
  return el
}
function controls(d) {
  const press = (label, k, primary = false) => button('actions', label, () => act(d, k), primary)
  const info = (s) => ($('guide').textContent = s)
  $('actions').replaceChildren()
  $('pad').replaceChildren()
  const keys =
    d.view === 'guide'
      ? ['Backspace', 'Enter', 'Escape']
      : ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Tab', 'Enter', 'Escape']
  const labels = {
    ArrowUp: 'F ↑',
    ArrowDown: 'X ↓',
    ArrowLeft: 'Z ←',
    ArrowRight: 'C →',
    Escape: 'Esc',
    Backspace: 'Undo',
  }
  for (const k of keys) button('pad', labels[k] || k, () => act(d, k), k === 'Enter')
  if (d.view === 'guide') {
    const goal = target(d)[d.part]
    info(lessons[d.lesson][3])
    if (goal) press('Press ' + goal, goal, true)
    for (const k of ['Shift', 'Sym', 'Fn', 'Ctrl+Space', 'Hold-Esc', 'Hold-Tab']) if (k !== goal) press(k, k)
    press('Key reference', 'reference')
    press('Skip guide', 'skip')
    const menu = document.createElement('select')
    menu.setAttribute('aria-label', 'Practise a lesson')
    lessons.forEach(([title], i) => menu.add(new Option(i + 1 + ' / ' + title, i)))
    menu.value = d.lesson
    menu.onchange = () => {
      d.lesson = +menu.value
      d.part = 0
      d.error = ''
      render()
      $('lcd').focus()
    }
    $('actions').append(menu)
    button('actions', 'Restart lesson', () => {
      d.part = 0
      d.error = ''
    })
    return
  }
  if (d.view === 'start') {
    info(
      personal(d)
        ? 'Keep the current account, clock, network and SSH settings. Esc goes straight to Home.'
        : flows[d.flow][1],
    )
    press('Start setup', 'Enter', true)
    press('Try the keyboard', 'guide')
    return
  }
  if (d.view === 'home') {
    info('Setup complete. This Home preview links back to the guide and Qubix preferences in Settings.')
    press('Replay guide', 'guide')
    press('Open preferences', 'Enter')
    return
  }
  const rows = fields(d),
    row = rows[d.row]
  if (row?.key) {
    info('Type a fictional value or use the sample. Enter moves on. Backspace removes one character.')
    press('Use sample', 'sample', true)
    press('Clear', 'clear')
  } else if (row?.change) {
    info('Z/C changes the selected value. F/X moves between rows. Enter moves on.')
    press('Previous value', 'ArrowLeft')
    press('Next value', 'ArrowRight')
  } else if (row) {
    info(
      d.view === 'review'
        ? 'Enter edits a section. Move to the last row to continue.'
        : d.view === 'list'
          ? 'Open a section with Enter. Review checks for missing steps.'
          : 'F/X moves between rows. Enter selects the highlighted action.',
    )
    press(row.title, 'Enter', true)
    if (d.view === 'list' || d.view === 'review')
      button('actions', 'Go to last row', () => {
        d.row = rows.length - 1
      })
  } else {
    info(
      {
        reference: 'Scroll with F/X. Esc returns to the same exercise.',
        applying: 'Saving simulated changes…',
        confirm: 'Enter applies the summary. Esc goes back without applying.',
        failed: 'Try again or press Esc to check the details.',
        restart: 'Enter simulates a restart and opens Home.',
      }[d.view],
    )
  }
}
function render() {
  const d = current(),
    busy = ['applying', 'restart'].includes(d.view)
  paint(d, $('lcd'))
  Array.from($('choices').children).forEach((el, i) => el.setAttribute('aria-pressed', String(i === active)))
  $('title').textContent = 'ABC'[active] + ' / ' + flows[active][0]
  $('counter').textContent = personal(d) ? 'QUBIX ONLY' : needed(d).length + ' REQUIRED LEFT'
  $('scope').textContent = personal(d)
    ? 'System setup is already complete. Settings opens the guide again.'
    : 'Jump links are for the preview. Review still checks every required section.'
  $('chapters').replaceChildren()
  const order = steps(d)
  order.forEach((k, i) => {
    const el = button('chapters', sections[k][0], () => jump(d, k))
    const label = document.createElement('span')
    label.textContent = d.done.has(k) ? '✓ ' : String(i + 1).padStart(2, '0')
    if (d.done.has(k)) label.className = 'done'
    el.prepend(label)
    el.disabled = busy
    el.setAttribute('aria-pressed', String(k === d.screen && !['start', 'list', 'home'].includes(d.view)))
  })
  const intro = ['start', 'list', 'home'].includes(d.view)
  $('type').textContent = intro
    ? 'DESIGN ' + 'ABC'[active]
    : systemSteps.includes(d.screen)
      ? 'SYSTEM SETUP'
      : 'QUBIX'
  const [title, body] = intro ? [flows[active][0], flows[active][2]] : sections[d.screen]
  $('step').textContent = title
  $('explain').textContent = body
  $('extra').textContent =
    {
      start: [
        'Try finishing the typing exercises before entering account details.',
        'Try going offline and returning to the keyboard guide later.',
        'Try setting the theme first and reviewing an unfinished setup.',
      ][active],
      guide: 'Use the on-screen keys for layers or shortcuts your computer reserves.',
      ssh: 'Leave this off unless you intend to sign in remotely.',
      zone: 'This sketch uses a manual seasonal adjustment.',
      wifi: 'The demo networks are fictional. Choose Hidden to enter a sample name.',
      static: 'Z/C toggles sample values. DNS is optional.',
      look: 'Esc restores the previous choices.',
      home: 'Only the two actions below Home are active in this sketch.',
    }[d.view] || ''
  controls(d)
  $('tests').replaceChildren()
  const examples = [
    ['Fill sample and review', ''],
    ['Apply fails once', 'apply'],
  ]
  if (!personal(d))
    examples.push(
      ['Password mismatch', 'match'],
      ['Empty Wi-Fi scan', 'scan'],
      ['Connection fails once', 'link'],
      ['Offline clock', 'offline'],
      ['Time sync fails once', 'sync'],
      ['Restart fails once', 'restart'],
    )
  for (const [label, kind] of examples) button('tests', label, () => scenario(d, kind)).disabled = busy
  $('resume').disabled = busy
  if (d.view === 'applying' && !d.timer) {
    d.timer = setInterval(() => {
      if (++d.progress >= 10) {
        clearInterval(d.timer)
        d.timer = null
        simulateApply(d)
      }
      if (d === current()) {
        if (d.timer) paint(d, $('lcd'))
        else render()
      }
    }, 95)
  }
}
function resetAll() {
  const source = $('source').selectedIndex
  sessions?.forEach((d) => clearInterval(d.timer))
  sessions = flows.map((_, i) => fresh(i, source))
  $('choices').replaceChildren()
  flows.forEach(([title, desc], i) => {
    const b = button('choices', '', () => {
      active = i
    })
    const cv = document.createElement('canvas')
    cv.width = 1280
    cv.height = 680
    const example = fresh(i, source)
    begin(example)
    paint(example, cv)
    const label = document.createElement('div'),
      head = document.createElement('strong'),
      detail = document.createElement('span')
    head.textContent = 'ABC'[i] + ' / ' + title
    detail.textContent = desc
    label.append(head, detail)
    b.append(cv, label)
  })
  render()
}
$('source').onchange = () => {
  resetAll()
  $('lcd').focus({ preventScroll: true })
}
$('reset').onclick = () => {
  clearInterval(current().timer)
  sessions[active] = fresh(active, $('source').selectedIndex)
  render()
  $('lcd').focus({ preventScroll: true })
}
$('resume').onclick = () => {
  reopen(current())
  render()
  $('lcd').focus({ preventScroll: true })
}
// Measure the two dual-purpose keys without leaving the final lesson.
const held = new Map()
document.addEventListener('keyup', (e) => {
  const start = held.get(e.key)
  held.delete(e.key)
  if (!start || start.d !== current() || start.d.view !== 'guide' || start.d.lesson !== 11) return
  const key = e.key === 'Escape' ? 'Esc' : 'Tab'
  act(start.d, performance.now() - start.time >= 600 ? 'Hold-' + key : key)
  render()
})
document.addEventListener('keydown', (e) => {
  if (e.metaKey || e.altKey || ![$('lcd'), document.body].includes(e.target)) return
  if (e.ctrlKey && (e.key !== ' ' || current().view !== 'guide')) return
  const d = current()
  let k = e.key
  if (d.view === 'guide') {
    if (d.lesson === 11 && ['Escape', 'Tab'].includes(k) && !e.shiftKey && e.target === $('lcd')) {
      e.preventDefault()
      if (!e.repeat) held.set(k, { d, time: performance.now() })
      return
    }
    if (e.repeat) return
    if (k === 'Control' || (k === 'Shift' && target(d)[d.part] === 'Shift+A')) return
    if (e.ctrlKey) k = 'Ctrl+Space'
    else if (k === 'A' && e.shiftKey) k = 'Shift+A'
  }
  if (k === 'Tab' && (e.target !== $('lcd') || e.shiftKey)) return
  e.preventDefault()
  act(d, k)
  render()
})
resetAll()
// Share a direct link to a section without putting form values in the URL.
const page = location.hash.slice(1)
if (steps(current()).includes(page)) {
  jump(current(), page)
  render()
  $('lcd').focus({ preventScroll: true })
}
