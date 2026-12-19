// First-boot design simulator. All state stays in this page, including synthetic failures.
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
    'Theme and key sounds',
    'Preview the colours and key sounds. English and Simplified Chinese Pinyin are always available. Ctrl+Space switches in place.',
  ],
  review: [
    'Review and apply',
    'Check the summary. Enter on a row returns to that section. Changes are simulated only after confirmation.',
  ],
}
const systemSteps = ['zone', 'device', 'account', 'network', 'clock', 'ssh']
const personal = (d) => d.source !== 0 || d.applied
const steps = (d) => (personal(d) ? [] : [...systemSteps, 'review'])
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
  ['Fn + L / M', 'Search up/down 3'],
  ['Recorder R / Space', 'Record / save'],
  ['Remote Tab / N', 'Remote / page'],
  ['Fn + B', 'Insert'],
  ['On Home, D', 'Quick Controls'],
  ['On Home, 1-6', 'Visible tiles'],
  ['On Home, 7-0', 'Favourites'],
  ['Tab on a tile', 'Pin favourite'],
  ['Fn+Tab', 'Switch apps'],
  ['Ctrl+Tab', 'Editor files'],
  ['Fn+Space', 'Keyboard modes'],
  ['Fn+Esc', 'Send Esc in Type'],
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
const fresh = (flow, source, autoGuide = true) => {
  const d = {
    flow,
    source,
    view: 'typing',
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
    group: 0,
    seen: new Set(),
    autoGuide,
    fullSize: true,
    finished: false,
    sounds: 1,
    input: { cn: false, spell: '', candidatePage: 0 },
    wifi: 0,
    manual: '',
    secret: false,
    hiddenOpen: 0,
    staticFields: [0, 0, 0],
    error: '',
    fault: '',
    returnTo: '',

    applied: false,
    progress: 0,
    returnRow: 0,
  }
  startTour(d)
  return d
}
let sessions,
  active = 0
const current = () => sessions[active]
const needed = (d) => (personal(d) ? [] : systemSteps.filter((k) => !d.done.has(k)))
const values = (d) => ({
  zone: 'UTC' + offsets[d.zone] + (d.summer ? ' +' + seasonal(d.zone) + 'm' : ''),
  device: d.name.slice(0, 17) || 'Required',
  account: d.user.slice(0, 17) || 'Required',
  network: d.network || 'Choose',
  clock: d.sync ? d.date + ' ' + d.time : 'Network time',
  ssh: d.ssh ? 'Allow' : 'Off',
})
function visit(d, view, row = 0) {
  d.input.spell = ''
  d.input.candidatePage = 0
  if (view === 'home') d.trial = d.desktop ??= newTrial()
  d.view = view
  d.row = row
  d.error = ''
}
function openStep(d, key) {
  if (!steps(d).includes(key) && !['guide', 'look'].includes(key)) return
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
  if (key === 'look') d.original = { theme: d.theme, sounds: d.sounds }
  if (key === 'ssh') d.original = { ssh: d.ssh }
  if (key === 'zone') d.original = { zone: d.zone, summer: d.summer }
  visit(d, key)
}
function returnFromExtra(d) {
  const view = d.returnTo || 'end'
  d.returnTo = ''
  visit(d, view, d.returnRow)
}
function finish(d) {
  const k = d.screen
  d.original = null
  if (k === 'guide' || k === 'look') return returnFromExtra(d)
  d.done.add(k)
  const order = steps(d)
  const dest = d.returnTo || order[order.indexOf(k) + 1]
  d.returnTo = ''
  openStep(d, dest)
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
  cancelDraft(d)
  if (['guide', 'look'].includes(d.view)) return returnFromExtra(d)
  if (d.returnTo) {
    d.returnTo = ''
    openStep(d, 'review')
    return
  }
  const order = steps(d),
    prev = order.indexOf(d.screen) - 1
  if (prev >= 0) openStep(d, order[prev])
  else visit(d, 'end')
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
      if (d.wifi === 2 && (!d.manual || new TextEncoder().encode(d.manual).length > 32))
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
              d.done.has(k) ? values(d)[k] : 'Required',
            ),
          ),
        action(
          needed(d).length ? 'Finish required steps' : 'Review changes',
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
  if (k === 'skip' || k === '0') return returnFromExtra(d)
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
  const pressed =
    { ' ': 'Space', Escape: 'Esc', ArrowUp: 'f', ArrowDown: 'x', ArrowLeft: 'z', ArrowRight: 'c' }[k] || k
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
  visit(d, 'restart')
}
// The launcher owns the lock. Keep the underlying exercise and its key history untouched.
// The keyboard guide has a separate sandbox for practising the two long presses.
const canLock = (d) => tourViews.includes(d.view) || ['home', 'look', 'reference'].includes(d.view)
function lockKey(d, k) {
  const lock = (d.lock ??= { keys: [] })
  lock.keys.push({ 'Hold-Tab': 'Hold-Tab', Tab: 'tab', Enter: 'enter' }[k] || 'escape')
  lock.focus = restoreLauncher(lock)
  if (lock.focus === 'locked' || lock.focus === 'ready') return
  d.lock = null
  if (d.view === 'demo' && stopOf(d).id === 'style') {
    d.trial.pos = stopOf(d).keys.length
    finishExample(d)
  }
}
function act(d, k) {
  if (d.lock || (k === 'Hold-Tab' && canLock(d))) return lockKey(d, k)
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
  if (tourViews.includes(d.view)) return tourKey(d, k)
  switch (d.view) {
    case 'guide':
      return practise(d, k)
    case 'reference':
      if (k === 'Escape' || k === 'Enter') visit(d, 'guide')
      else if (['f', 'x', 'ArrowUp', 'ArrowDown'].includes(k))
        d.row = next(d.row + (['f', 'ArrowUp'].includes(k) ? -1 : 1), shortcuts.length)
      return
    case 'home':
      if (k === 'tour') {
        startTour(d)
        return
      }
      if (k === 'guide' || k === 'look') {
        d.returnTo = 'home'
        openStep(d, k)
      } else launcherKey(d, k)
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
  const rows = fields(d),
    selected = rows[d.row]
  if (selected?.key) {
    const state = d.input
    if (
      k === 'Ctrl+Space' ||
      k === 'Backspace' ||
      /^[ -~]$/.test(k) ||
      (state.spell && ['Enter', 'Escape', 'ArrowLeft', 'ArrowRight'].includes(k))
    ) {
      state.typed = d[selected.key]
      d.error = composer(state, k, 64) || ''
      d[selected.key] = state.typed
      return
    }
    state.spell = ''
    state.candidatePage = 0
  }
  if (k === 'Escape') return back(d)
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
  } else if (!selected.key && (k === 'x' || k === 'f'))
    d.row = next(d.row + (k === 'x' ? 1 : -1), rows.length)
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
      ? selected.title + (d.input.cn ? '  CN' : '  EN')
      : d.view === 'review'
        ? 'Enter edits a row'
        : 'OS setup ' + (i + 1) + '/' + steps(d).length,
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
  if (editing && (d.input.cn || /[^ -~]/.test(d[editing])))
    composeLine({ ...d.input, typed: d[editing] }, 41 + (d.row - start) * 24)
  const info = {
    device: 'Letters, digits and hyphens',
    account: 'Sample credentials only',
    network: 'Wi-Fi, cable or offline',
    ssh: 'Incoming access to this device',
    clock: d.sync ? 'YYYY-MM-DD   HH:MM' : 'Set from the network',
    zone: 'Standard offset, then season',
    look: 'Both EN and CN are available',
    review: needed(d).length + ' required steps left',
    netError: 'Sample network unavailable',
  }[d.view]
  text(8, 139, (d.error || info || 'Esc returns to the previous page').slice(0, 38), d.error ? accent : txt)
}
function paint(d, cv) {
  ctx = cv.getContext('2d')
  ctx.setTransform(4, 0, 0, 4, 0, 0)
  orange = !!d.theme
  ;[bg, tile, main, accent, txt, name, icon, on, sel] = palettes[+orange]
  startFrame()
  if (d.lock) {
    restoreLauncher(d.lock)
    ctx.putImageData(raster(0), 0, 0)
    return
  }
  if (tourViews.includes(d.view)) return tourScreen(d)
  if (d.view === 'guide') return practiceScreen(d)
  if (d.view === 'home') return drawDemo(d)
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
      'Create account and save settings.',
      'A restart follows setup.',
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
  cancelDraft(d)
  d.returnTo = ''
  if (d.applied || d.view === 'home' || (personal(d) && d.finished)) {
    visit(d, 'home')
    return
  }
  if (!d.finished) {
    startTour(d)
    return
  }
  d.password = d.confirm = d.secret = false
  d.done.delete('account')
  jump(d, needed(d)[0] || 'review')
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
  if (d.lock) {
    const ready = d.lock.focus === 'ready'
    info(ready ? 'Press Enter to unlock.' : 'Release Tab. Tap Tab again, then press Enter.')
    press('Tab', 'Tab', !ready)
    press('Enter', 'Enter', ready)
    return
  }
  if (tourViews.includes(d.view)) return tourControls(d, press, info)
  if (d.view === 'home') {
    const t = d.trial
    info(
      t.search
        ? 'Letters type. Use Fn+F and Fn+X to navigate.'
        : 'Use the launcher keys. The replay and preferences buttons below belong to the preview.',
    )
    for (const k of [...launcherPad(t), 'Escape']) button('pad', keyLabel(k, t.search), () => act(d, k))
    press('Replay launcher tour', 'tour')
    press('Replay guide', 'guide')
    press('Open preferences', 'look')
    return
  }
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
  const typingField = fields(d)[d.row]?.key
  for (const k of keys)
    button(
      'pad',
      typingField && directions[k] ? keyLabel(k, true) : labels[k] || k,
      () => act(d, k),
      k === 'Enter',
    )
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
  const rows = fields(d),
    row = rows[d.row]
  if (row?.key) {
    info('Type a fictional value or use the sample. Enter moves on. Backspace removes one character.')
    press('Use sample', 'sample', true)
    press('Ctrl+Space', 'Ctrl+Space')
    press('Clear', 'clear')
  } else if (row?.change) {
    info('Z/C changes the selected value. F/X moves between rows. Enter moves on.')
    press('Previous value', 'ArrowLeft')
    press('Next value', 'ArrowRight')
  } else if (row) {
    info(
      d.view === 'review'
        ? 'Enter edits a section. Move to the last row to continue.'
        : 'F/X moves between rows. Enter selects the highlighted action.',
    )
    press(row.title, 'Enter', true)
    if (d.view === 'review')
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
  const practising = ['card', 'demo', 'how'].includes(d.view)
  $('showPair').disabled = busy || !!d.lock
  $('steps').hidden = !practising
  $('choices').hidden = practising
  $('starts').hidden = !practising || !d.compareLayout || !['settings', 'quick'].includes(stopOf(d).id)
  $('withGoal').setAttribute('aria-pressed', String(!d.fullSize))
  $('fullSize').setAttribute('aria-pressed', String(!!d.fullSize))
  $('practice').hidden = !tourViews.includes(d.view) || !!d.lock || !$('starts').hidden
  $('replay').hidden = $('practice').hidden || !practising || stopOf(d).id !== 'home'
  $('replay').textContent = 'Play ' + (d.autoGuide ? 'A' : 'B') + ' · C × 3'
  $('sketch').textContent = !$('starts').hidden
    ? 'INSTRUCTION SKETCHES · CHOOSE A OR B TO RESTART'
    : practising
      ? 'GUIDE SKETCHES · CHOOSE A OR B TO RESTART THIS EXERCISE'
      : tourViews.includes(d.view)
        ? 'AFTER EACH EXERCISE · APPLIES TO ALL 24 EXAMPLES'
        : 'SETUP SKETCH · 320 × 170'
  $('auto').setAttribute('aria-pressed', String(d.autoGuide))
  $('manual').setAttribute('aria-pressed', String(!d.autoGuide))
  Array.from($('choices').children).forEach((el, i) => el.setAttribute('aria-pressed', String(i === active)))
  const complete = practising && d.trial.complete && !d.lock
  $('title').textContent = practising
    ? (d.view === 'how' ? 'How to' : d.view === 'card' ? 'Guide' : complete ? '✓ Done' : 'Practice') +
      ' / ' +
      stopOf(d).title
    : String(active + 1) + ' / ' + flows[active][0]
  if (!$('practice').hidden) $('title').textContent = (d.autoGuide ? 'A · ' : 'B · ') + $('title').textContent
  $('title').classList.toggle('complete', !!complete)
  $('goal').hidden = d.view !== 'demo' || !!d.lock
  $('goal').textContent = $('goal').hidden ? '' : complete ? 'Next · ' + nextExample(d) : exerciseGoal(d)
  $('progress').hidden = !practising
  $('progress').max = stops.length
  $('progress').value = d.seen.size
  controls(d)
  if (!d.lock && canLock(d) && d.view !== 'demo') button('pad', 'Hold Tab', () => act(d, 'Hold-Tab'))
  const touring = tourViews.includes(d.view)
  const extra = ['guide', 'reference', 'look', 'home'].includes(d.view)
  $('jump').textContent = touring ? 'Try a feature' : extra ? 'Launcher' : 'Operating system'
  $('path').textContent = touring ? 'Explore Qubix' : extra ? 'More options' : 'Try a different path'
  if (touring) return tourPanel(d)
  $('counter').textContent = extra ? 'QUBIX' : d.applied ? 'SAVED' : needed(d).length + ' REQUIRED LEFT'
  $('scope').textContent = extra
    ? 'English and Pinyin are available in the same text fields.'
    : 'System settings only apply on the first boot of a fresh image.'
  $('chapters').replaceChildren()
  steps(d).forEach((k, i) => {
    const el = button('chapters', (d.done.has(k) ? '✓ ' : i + 1 + '  ') + sections[k][0], () => jump(d, k))
    el.disabled = busy
    el.setAttribute('aria-pressed', String(k === d.screen && !extra))
  })
  $('type').textContent = extra ? 'LAUNCHER' : 'OS SETUP'
  const [title, body] =
    d.view === 'home'
      ? ['Home', 'Your first launch is complete. You can revisit the launcher tour at any time.']
      : sections[d.screen]
  $('step').textContent = title
  $('explain').textContent = body
  $('extra').textContent =
    {
      guide: 'Use the on-screen keys for combinations your computer reserves.',
      ssh: 'Leave this off unless you intend to sign in remotely.',
      zone: 'The sketch uses a manual seasonal adjustment.',
      wifi: 'Choose Hidden for a sample network name.',
      static: 'Z/C toggles sample values. DNS is optional.',
      look: 'Esc restores the previous choices.',
    }[d.view] || ''
  $('tests').replaceChildren()
  if (extra) {
    $('chapters').replaceChildren()
    const resume = () => {
      cancelDraft(d)
      d.returnTo = ''
      startTour(d)
    }
    button('chapters', 'Launcher tour', resume)
    button('tests', 'Try bilingual typing', () => {
      resume()
      d.browsing = false
      openStop(d, stopIndex('input'))
    })
    if (!d.finished)
      button('tests', 'Continue to ' + tourNext(d), () => {
        cancelDraft(d)
        d.returnTo = ''
        leaveTour(d)
      })
  } else if (!d.applied) {
    const examples = [
      ['Fill sample and review', ''],
      ['Apply fails once', 'apply'],
      ['Password mismatch', 'match'],
      ['Empty Wi-Fi scan', 'scan'],
      ['Connection fails once', 'link'],
      ['Offline clock', 'offline'],
      ['Time sync fails once', 'sync'],
      ['Restart fails once', 'restart'],
    ]
    for (const [label, kind] of examples) button('tests', label, () => scenario(d, kind)).disabled = busy
  }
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
function resetAll(autoGuide = true) {
  const source = $('source').selectedIndex
  sessions?.forEach((d) => clearInterval(d.timer))
  sessions = flows.map((_, i) => fresh(i, source, autoGuide))
  $('choices').replaceChildren()
  flows.forEach(([title, desc], i) => {
    const b = button('choices', '', () => {
      active = i
    })
    const cv = document.createElement('canvas')
    cv.width = 1280
    cv.height = 680
    const example = fresh(i, source)

    paint(example, cv)
    const label = document.createElement('div'),
      head = document.createElement('strong'),
      detail = document.createElement('span')
    head.textContent = String(i + 1) + ' / ' + title
    detail.textContent = desc
    label.append(head, detail)
    b.append(cv, label)
  })
  render()
}
for (const id of ['withGoal', 'fullSize'])
  $(id).onclick = () => {
    const d = current()
    d.fullSize = id === 'fullSize'
    openStop(d, d.stop)
    render()
    $('lcd').focus({ preventScroll: true })
  }
// Typing styles have separate drafts, but share one return mode for the tour.
function setReturnMode(auto) {
  for (const d of sessions) d.autoGuide = auto
}
for (const id of ['auto', 'manual'])
  $(id).onclick = () => {
    const d = current()
    setReturnMode(id === 'auto')
    if (['demo', 'card', 'how'].includes(d.view)) openStop(d, d.stop)
    render()
    $('lcd').focus({ preventScroll: true })
  }
// Run the same key path as a person. Stop if they take over or leave this attempt.
$('replay').onclick = async () => {
  const d = current()
  openStop(d, 0)
  const trial = d.trial
  render()
  $('lcd').focus({ preventScroll: true })
  for (let i = 0; i < 3; i++) {
    await new Promise((resolve) => setTimeout(resolve, 400))
    if (
      !$('comparison').hidden ||
      current() !== d ||
      d.trial !== trial ||
      d.view !== 'demo' ||
      d.lock ||
      trial.keys.length !== i
    )
      return
    act(d, 'c')
    render()
  }
}
function restartPreview(all) {
  const previous = current()
  if (all) resetAll(previous.autoGuide)
  else {
    clearInterval(previous.timer)
    sessions[active] = fresh(active, $('source').selectedIndex, previous.autoGuide)
  }
  if (['demo', 'card', 'how'].includes(previous.view)) openStop(current(), previous.stop)
  render()
  $('lcd').focus({ preventScroll: true })
}
$('source').onchange = () => restartPreview(true)
$('reset').onclick = () => restartPreview(false)
$('resume').onclick = () => {
  reopen(current())
  render()
  $('lcd').focus({ preventScroll: true })
}
// Measure the two dual-purpose keys without leaving the final lesson.
const held = new Map()
const holdMs = 600
function sameScreen(start) {
  return start.d === current() && start.view === start.d.view && start.trial === start.d.trial
}
function beginHold(d, key) {
  const start = { d, view: d.view, trial: d.trial, time: performance.now() }
  held.set(key, start)
  if (key !== 'Tab') return
  // A long press locks while the key is still down. Its release must not be an unlock tap.
  setTimeout(() => {
    if (held.get(key) !== start || !sameScreen(start)) return
    held.delete(key)
    act(d, 'Hold-Tab')
    render()
  }, holdMs)
}
// Independent trials let each Esc button change just its own screen.
const pair = ['a', 'b']
let move = 3,
  playback
function drawOutcome(id, d) {
  const guide = d.view === 'card'
  paint(d, $(id + 'Screen'))
  $(id + 'Note').textContent = !d.trial.complete
    ? 'Both versions start on the same tile. The third C press takes you past Terminal.'
    : guide
      ? id === 'a'
        ? 'The recap opens on the third press. Tab continues to the next exercise. Esc lets you explore page two.'
        : 'You opened the guide with Esc. Press Esc again to pick up where you left off.'
      : id === 'a'
        ? 'You resumed on page two. The guide only interrupts once per exercise.'
        : 'The check mark beside the page dots means you finished. Keep exploring or press Esc for the recap.'
  const back = $(id + 'Esc')
  back.disabled = !d.trial.complete
  back.textContent = guide ? 'Esc · Resume on page two' : 'Esc · Open guide'
  back.onclick = () => {
    act(d, 'Escape')
    drawOutcome(id, d)
  }
}
function showMove(index) {
  clearTimeout(playback)
  move = index
  for (const button of document.querySelectorAll('[data-move]'))
    button.setAttribute('aria-pressed', String(Number(button.dataset.move) === move))
  $('pairStatus').textContent = [
    'Start · Settings selected',
    'First press · Files',
    'Second press · Terminal',
    'Third press · Page two reached',
  ][move]
  for (const id of pair) {
    const d = fresh(active, $('source').selectedIndex, id === 'a')
    d.theme = current().theme
    openStop(d, 0)
    for (let i = 0; i < move; i++) act(d, 'c')
    drawOutcome(id, d)
  }
}
function showPair(resume = true) {
  held.clear()
  $('closePair').hidden = !resume
  $('closePair').textContent = 'Resume walkthrough ' + (current().autoGuide ? 'A' : 'B')
  $('walkthrough').hidden = true
  $('comparison').hidden = false
  showMove(3)
  window.scrollTo(0, 0)
}
function hidePair() {
  clearTimeout(playback)
  $('comparison').hidden = true
  $('walkthrough').hidden = false
  window.scrollTo(0, 0)
}
function playPair(index) {
  showMove(index)
  if (index < 3) playback = setTimeout(() => playPair(index + 1), 800)
}
$('playPair').onclick = () => playPair(0)
for (const button of document.querySelectorAll('[data-move]'))
  button.onclick = () => showMove(Number(button.dataset.move))
$('showPair').onclick = () => showPair()
$('closePair').onclick = () => {
  hidePair()
  render()
  $('lcd').focus({ preventScroll: true })
}
for (const mode of ['A', 'B']) {
  $('full' + mode).onclick = () => {
    hidePair()
    resetAll(mode === 'A')
    $('lcd').focus({ preventScroll: true })
  }
  $('try' + mode).onclick = () => {
    hidePair()
    setReturnMode(mode === 'A')
    const d = current()
    d.browsing = false
    d.compareLayout = false
    openStop(d, 0)
    render()
    $('lcd').focus({ preventScroll: true })
  }
}
let tappedShift
window.addEventListener('blur', () => {
  held.clear()
  tappedShift = null
  const d = current()
  if (d?.trial?.talking) {
    d.trial.talking = false
    render()
  }
})
document.addEventListener('keyup', (e) => {
  const d = current()
  if (e.key === ' ' && d.view === 'demo' && d.trial.talking) {
    act(d, 'Hold-Space')
    render()
    return
  }
  if (e.key === 'Shift' && tappedShift) {
    if (tappedShift === current() && current().view === 'typing') {
      act(current(), 'Shift')
      render()
    }
    tappedShift = null
    return
  }
  const start = held.get(e.key)
  held.delete(e.key)
  if (start && sameScreen(start)) {
    const key = e.key === 'Tab' ? 'Tab' : 'Esc'
    act(start.d, performance.now() - start.time >= holdMs ? 'Hold-' + key : e.key)
    render()
    return
  }
  if (!start || start.d !== current() || start.d.view !== 'guide' || start.d.lesson !== 11) return
  const key = e.key === 'Escape' ? 'Esc' : 'Tab'
  act(start.d, performance.now() - start.time >= holdMs ? 'Hold-' + key : key)
  render()
})
document.addEventListener('keydown', (e) => {
  if (!$('comparison').hidden) {
    if (e.metaKey || e.ctrlKey || e.altKey) return
    const delta = { z: -1, c: 1, arrowleft: -1, arrowright: 1 }[e.key.toLowerCase()]
    if (delta) {
      e.preventDefault()
      if (!e.repeat) showMove(move === 3 && delta === 1 ? 1 : Math.max(0, move + delta))
    }
    return
  }
  if (e.metaKey || ![$('lcd'), document.body].includes(e.target)) return
  const d = current()
  let k = e.key
  const id = d.view === 'demo' ? stopOf(d).id : null
  // Resolve combinations before the tap/hold handler. The browser may reserve
  // Ctrl+Tab or never expose Fn, so each combination also has a screen button.
  if (e.altKey) return
  const fn = e.getModifierState('Fn')
  const navigation = !d.lock && liveView(d) && d.trial.search && searchNavigation(e)
  if (navigation) {
    e.preventDefault()
    act(d, navigation)
    render()
    return
  }
  if (id === 'sound' && e.repeat && ['r', 'R', ' '].includes(k)) {
    e.preventDefault()
    return
  }
  if (fn || (e.ctrlKey && k === 'Tab')) {
    const shortcut = fn
      ? id === 'switch' && k === 'Tab'
        ? 'Fn+Tab'
        : id === 'keyboard' && k === ' '
          ? 'Fn+Space'
          : id === 'keyboard' && k === 'Escape'
            ? 'Fn+Esc'
            : null
      : id === 'editor'
        ? 'Ctrl+Tab'
        : null
    if (shortcut && !d.lock) {
      e.preventDefault()
      if (!e.repeat) act(d, shortcut)
      render()
    }
    if (shortcut || ['Tab', 'Escape', ' '].includes(k)) return
  }
  if (e.ctrlKey && k !== ' ' && !(id === 'editor' && k === 'f')) return
  if (id === 'messages' && d.trial.pos && !d.lock && k === ' ') {
    e.preventDefault()
    d.trial.talking = true
    if (!e.repeat) render()
    return
  }
  // A held key must never confirm the next lesson.
  if (e.repeat && (d.view === 'card' || (d.view === 'demo' && ['Tab', 'Enter', 'Escape'].includes(k)))) {
    e.preventDefault()
    return
  }
  if (e.ctrlKey && e.key === ' ') {
    e.preventDefault()
    if (e.repeat) return
    k = 'Ctrl+Space'
  }
  if (d.view === 'typing' && !d.lock) {
    if (e.repeat || e.ctrlKey) return
    // A solo Shift tap arms the next key. With a chord the browser already supplies a capital.
    tappedShift = k === 'Shift' ? d : null
    if (tappedShift) return
    if (k === ' ') k = 'Space'
  }
  const dualKey =
    (k === 'Tab' && canLock(d)) || (k === 'Escape' && (liveView(d) || (id === 'keyboard' && !d.lock)))
  if (dualKey && e.target === $('lcd') && !e.shiftKey) {
    e.preventDefault()
    if (!e.repeat) beginHold(d, k)
    return
  }
  if (d.view === 'demo') {
    if (e.ctrlKey) {
      e.preventDefault()
      if (e.repeat) return
      if (k === 'f') k = 'Ctrl+F'
    } else if (['Control', 'Shift'].includes(k)) return
  }

  if (d.view === 'home' && ['Control', 'Shift'].includes(k)) return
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
function openPreview() {
  const page = location.hash.slice(1),
    d = current()
  if (page === 'practice' || (!page && location.pathname.endsWith('/guide-return.html')))
    return showPair(false)
  hidePair()
  const i = stops.findIndex((s) => s.id === page)
  d.lock = null
  d.compareLayout = false
  if (!page) startTour(d)
  else if (['opening', 'middle', 'finale'].includes(page))
    openTyping(d, ['opening', 'middle', 'finale'].indexOf(page))
  else if (['quick-live', 'settings-live', 'quick-compare', 'settings-compare'].includes(page)) {
    d.compareLayout = page.endsWith('-compare')
    openStop(d, stopIndex(page.split('-')[0]))
  } else if (page === 'switch-fn') {
    openStop(d, stopIndex('switch'))
  } else if (page === 'pinyin') {
    openStop(d, stopIndex('input'))
    for (const k of stopOf(d).keys.slice(0, 7)) act(d, k)
  } else if (i >= 0) {
    d.browsing = false
    openStop(d, i)
  } else if (page === 'guide' || page === 'look') tourKey(d, page)
  else if (steps(d).includes(page)) {
    leaveTour(d)
    jump(d, page)
  }
  render()
  $('lcd').focus({ preventScroll: true })
}
function startPreview() {
  resetAll()
  openPreview()
  window.addEventListener('hashchange', openPreview)
}
