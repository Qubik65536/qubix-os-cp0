// First-boot design simulator. All state stays in this page, including synthetic failures.
const sections = {
  guide: [
    'Keyboard Guide',
    'Learn the printed layers and the Qubix shortcuts. Use the suggested keys below the display or your keyboard.',
  ],
  zone: [
    'Time Zone',
    'Type part of a city or region and pick a match. The local time beside it helps you check. Summer time follows the place automatically.',
  ],
  device: [
    'Device Name',
    'The name identifies this computer on a network. Use a generated example or try a fictional name. Use letters, digits and internal hyphens.',
  ],
  account: [
    'Local Account',
    'Choose a Linux user name. Use a simulated password and confirmation. This page never accepts a real password.',
  ],
  network: [
    'Connection',
    'Choose Wi-Fi, Ethernet or offline setup. Network examples and static settings are simulated.',
  ],
  clock: [
    'Date and Time',
    'Use network time when connected. Set the clock manually when offline or if synchronisation fails.',
  ],
  ssh: [
    'Remote Login',
    'This controls incoming SSH connections to the CardputerZero. The separate SSH app connects out to other computers.',
  ],
  look: [
    'Theme and Key Sounds',
    'Preview the colours and key sounds. English and Simplified Chinese Pinyin are always available. Ctrl+Space switches in place.',
  ],
  review: [
    'Review and Apply',
    'Check the summary. Enter on a row returns to that section. Changes are simulated only after confirmation.',
  ],
}
const systemSteps = ['zone', 'device', 'account', 'network', 'clock', 'ssh']
const personal = (d) => d.source !== 0 || d.applied
const steps = (d) => (personal(d) ? [] : [...systemSteps, 'review'])
const lessons = [
  ['Plain Letters', 'Type abc.', 'a b c', 'Plain keys type letters in a text field.'],
  [
    'Hold Shift',
    'Hold Shift and press A.',
    'Shift+A',
    'Hold Shift while you type. Releasing it ends the modifier.',
  ],
  [
    'Blue Symbols',
    'Type ! @ # with Sym.',
    'Sym 1 Sym 2 Sym 3',
    'Sym selects the blue legends. Use the simulated Sym key for each symbol.',
  ],
  [
    'Orange Functions',
    'Press up, down, quieter and louder.',
    'Fn f Fn x Fn s Fn d',
    'Fn selects the orange legends. Volume changes are simulated.',
  ],
  [
    'Esc and Tab',
    'Tap and hold each of them.',
    'Esc Hold-Esc Tab Hold-Tab',
    'Tap Esc for Back. Hold it 3 seconds for Home. Tap Tab to change fields or hold it 3 seconds to lock. These actions stay inside practice.',
  ],
  ['Tap Shift', 'Tap Shift, then type a b.', 'Shift a b', 'A single tap applies Shift to just the next key.'],
  [
    'Lock Shift',
    'Tap Shift twice, then type a b c.',
    'Shift Shift a b c',
    'Double-tapping keeps Shift on until you release the lock.',
  ],
  ['Unlock', 'Tap Shift, then type a.', 'Shift a', 'Tap the locked modifier once to return to lowercase.'],
  [
    'Mix the Layers',
    'Type Hi Qubix!',
    'Shift h i Space Shift q u b i x Sym 1',
    'Combine uppercase letters, lowercase letters, a space and a symbol.',
  ],
  [
    'Move on Home',
    'Move right, then open Search.',
    'c Space',
    'On Home, F/X/Z/C move the selection. Space opens Search.',
  ],
  [
    'Type in Search',
    'Type f, then move down.',
    'f Fn x',
    'Plain letters type in Search. Fn with the same keys moves through matches.',
  ],
  [
    'Input Language',
    'Switch to CN. Type nihao. Pick 1.',
    'Ctrl+Space n i h a o 1',
    'Ctrl+Space changes the input language. Pick the first Simplified Chinese candidate.',
  ],
]
// What each key of a lesson types or does, as the prompt shows it. Modifiers show nothing: the
// cursor shows what the key after them makes.
const echoes = [
  ['a', 'b', 'c'],
  ['A'],
  ['', '!', '', '@', '', '#'],
  ['', 'Up ', '', 'Down ', '', '- ', '', '+'],
  ['Back ', 'Home ', 'Tab ', 'Lock'],
  ['', 'A', 'b'],
  ['', '', 'A', 'B', 'C'],
  ['', 'a'],
  ['', 'H', 'i', ' ', '', 'Q', 'u', 'b', 'i', 'x', '', '!'],
  ['Right ', 'Search'],
  ['f', '', ' Down'],
  ['CN ', 'n', 'i', 'h', 'a', 'o', '1'],
]
const modifiers = ['Shift', 'Sym', 'Fn']
// The first five lessons cover the keys that OS setup needs. The rest open the launcher tour.
const essentials = 5
const allLessons = [0, lessons.length]
const holdLesson = lessons.findIndex(([title]) => title === 'Esc and Tab')
const pinyinLesson = lessons.findIndex(([title]) => title === 'Input Language')
const shortcuts = [
  ['Fn + 1 ... 0', 'F1 ... F10'],
  ['Fn + O / P', 'F11 / F12'],
  ['Fn + Backspace', 'Delete'],
  ['Fn + Q', 'Play / Pause'],
  ['Fn + W / E', 'Previous / Next'],
  ['Fn + U / I', 'Dim / Brighten'],
  ['Fn + A', 'Mute'],
  ['Fn + S / D', 'Volume - / +'],
  ['Fn + F X Z C', 'Up Down Left Right'],
  ['Fn + H', 'Help'],
  ['Fn + J', 'Screenshot'],
  ['Fn + K / N', 'Home / End'],
  ['Fn + L / M', 'Search Up/Down 3'],
  ['Recorder R / Space', 'Record / Save'],
  ['Remote Tab / N', 'Remote / Page'],
  ['Fn + B', 'Insert'],
  ['On Home, A', 'All Apps'],
  ['On Home, D', 'Quick Controls'],
  ['On Home, 1-6', 'Visible Tiles'],
  ['On Home, 7-0', 'Favourites'],
  ['On Home, Tab', 'Menu of a Tile'],
  ['Fn+Tab', 'Switch Apps'],
  ['Switcher, Del', 'Close an App'],
  ['Files, Tab', 'N M R D Keys'],
  ['Editor, Ctrl+M', 'Select'],
  ['Ctrl+Tab', 'Editor Files'],
  ['Fn+Space', 'Keyboard Modes'],
  ['Fn+Esc', 'Send Esc in Type'],
  ['Ctrl + Space', 'EN / CN Input'],
]
// Sample places for the time zone search: name, tz database region, standard offset in minutes,
// and whether summer time applies in the north (N) or south (S).
const places = [
  ['UTC', 'Etc', 0, ''],
  ['London', 'Europe', 0, 'N'],
  ['Lisbon', 'Europe', 0, 'N'],
  ['Paris', 'Europe', 60, 'N'],
  ['Berlin', 'Europe', 60, 'N'],
  ['Helsinki', 'Europe', 120, 'N'],
  ['Cairo', 'Africa', 120, ''],
  ['Lagos', 'Africa', 60, ''],
  ['Nairobi', 'Africa', 180, ''],
  ['Dubai', 'Asia', 240, ''],
  ['Kolkata', 'Asia', 330, ''],
  ['Kathmandu', 'Asia', 345, ''],
  ['Shanghai', 'Asia', 480, ''],
  ['Hong Kong', 'Asia', 480, ''],
  ['Tokyo', 'Asia', 540, ''],
  ['Adelaide', 'Australia', 570, 'S'],
  ['Sydney', 'Australia', 600, 'S'],
  ['Auckland', 'Pacific', 720, 'S'],
  ['Honolulu', 'Pacific', -600, ''],
  ['Los Angeles', 'America', -480, 'N'],
  ['Denver', 'America', -420, 'N'],
  ['Chicago', 'America', -360, 'N'],
  ['New York', 'America', -300, 'N'],
  ['Sao Paulo', 'America', -180, ''],
]
const zoneId = ([name, region]) => region + '/' + name.replaceAll(' ', '_')
// The sketch date is in December, so only southern zones are on summer time.
const placeOffset = ([, , minutes, summer]) => minutes + (summer === 'S' ? 60 : 0)
const placeClock = (p) => {
  const t = (((12 * 60 + 7 + placeOffset(p)) % 1440) + 1440) % 1440
  return String(Math.floor(t / 60)).padStart(2, '0') + ':' + String(t % 60).padStart(2, '0')
}
const placeUtc = (p) => {
  const m = placeOffset(p),
    a = Math.abs(m)
  return 'UTC' + (m < 0 ? '-' : '+') + Math.floor(a / 60) + (a % 60 ? ':' + String(a % 60).padStart(2, '0') : '')
}
const placeMatches = (q) =>
  places.filter((p) => {
    const s = q.trim().toLowerCase()
    // Match the start of a word, the region or the whole zone name, as Search matches name starts.
    return !s || zoneId(p).toLowerCase().startsWith(s) || p[0].toLowerCase().split(' ').some((w) => w.startsWith(s))
  })
const next = (n, count) => ((n % count) + count) % count
const fresh = (source) => {
  const d = {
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
    sync: 0,
    date: '2026-12-19',
    time: '12:00',
    ssh: 0,
    theme: 0,
    group: 0,
    seen: new Set(),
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
    place: '',
    city: -1,
    range: [0, essentials],
    offer: false,

    applied: false,
    progress: 0,
    returnRow: 0,
  }
  startTour(d)
  return d
}
let session
const current = () => session
const needed = (d) => (personal(d) ? [] : systemSteps.filter((k) => !d.done.has(k)))
const values = (d) => ({
  zone: d.city < 0 ? 'Required' : places[d.city][0] + ' ' + placeUtc(places[d.city]),
  device: d.name.slice(0, 17) || 'Required',
  account: d.user.slice(0, 17) || 'Required',
  network: d.network || 'Choose',
  clock: d.sync ? d.date + ' ' + d.time : 'Network Time',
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
  // Replays from Home, the summary or the browser cover every lesson.
  if (key === 'guide') return openGuide(d, allLessons, d.returnTo)
  if (key === 'clock' && d.network === 'Offline') d.sync = 1
  // Back and the browser jump links cancel unconfirmed changes.
  if (key === 'look') d.original = { theme: d.theme, sounds: d.sounds }
  if (key === 'ssh') d.original = { ssh: d.ssh }
  if (key === 'zone') d.original = { place: d.place, city: d.city }
  visit(d, key)
}
function openGuide(d, range, returnTo) {
  d.range = range
  d.lesson = range[0]
  d.part = 0
  d.complete = false
  d.returnTo = returnTo
  d.screen = 'guide'
  visit(d, 'guide')
}
function returnFromExtra(d) {
  const view = d.returnTo || 'end'
  d.returnTo = ''
  // After the essentials, a fresh image continues with OS setup. Other installations go Home.
  if (view === 'setup') return personal(d) ? visit(d, 'home') : openStep(d, needed(d)[0] || 'review')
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
      if (!/^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/i.test(d.name)) return problem(d, 'Check the device name.')
      break
    case 'account':
      if (!/^[a-z_][a-z0-9_-]{0,31}$/.test(d.user) || d.user === 'root')
        return problem(d, 'Check the username.')
      if (!d.password || !d.confirm) return problem(d, 'Confirm the sample password.')
      break
    case 'wifiForm':
      if (d.wifi === 2 && (!d.manual || new TextEncoder().encode(d.manual).length > 32))
        return problem(d, 'The network name needs 1 to 32 bytes.')
      if (needsPassword(d) && !d.secret) return problem(d, 'Choose the sample credential.')
      return connect(d, 'Wi-Fi')
    case 'static':
      if (!d.staticFields[0] || !d.staticFields[1]) return problem(d, 'Set the address and the gateway.')
      return connect(d, 'Ethernet / Manual')
    case 'zone':
      if (d.city < 0) return problem(d, 'Pick a place from the list.')
      break
    case 'clock':
      if (!d.sync && d.fault === 'sync') {
        d.fault = ''
        d.sync = 1
        return problem(d, 'The sync failed. Set date and time.')
      }
      if (d.sync) {
        const dt = new Date(d.date + 'T00:00:00Z')
        if (
          !Number.isFinite(+dt) ||
          dt.toISOString().slice(0, 10) !== d.date ||
          !/^([01]\d|2[0-3]):[0-5]\d$/.test(d.time)
        )
          return problem(d, 'Check the date and the time.')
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
        if (key === 'confirm' && !d.password) return problem(d, 'Set a sample password first.')
        if (key === 'confirm' && d.fault === 'match') {
          d.fault = ''
          d.confirm = false
          return problem(d, 'The passwords differ. Try again.')
        }
        d[key] = true
        if (key === 'password') d.confirm = false
        d.row++
      },
      d[key] ? '********' : 'Sample',
    )
  switch (d.view) {
    case 'zone': {
      // Up to five matches follow the field. The list scrolls like Search.
      const found = placeMatches(d.place).slice(0, 5)
      return [
        field('Place', 'place'),
        ...found.map((p) =>
          action(
            p[0],
            () => {
              d.city = places.indexOf(p)
              d.row = found.length + 1
            },
            placeClock(p) + ' ' + placeUtc(p),
          ),
        ),
        action('Continue', () => submit(d), d.city < 0 ? 'Required' : places[d.city][0]),
      ]
    }
    case 'device':
      return [field('Device Name', 'name'), ok]
    case 'account':
      return [field('Username', 'user'), secret('Password', 'password'), secret('Confirm', 'confirm'), ok]
    case 'network':
      return [
        action('Wi-Fi', () => {
          d.secret = false
          visit(d, 'wifi')
        }),
        action('Ethernet', () => visit(d, 'ether')),
        action('Continue Offline', () => connect(d, 'Offline'), 'Manual Time'),
      ]
    case 'wifi':
      return [
        ...['Secured Network', 'Open Network', 'Hidden Network'].map((s, i) =>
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
        action('Enterprise Network', () => problem(d, 'It is unsupported. Choose another.')),
        action('Scan Again', () => {
          d.row = 0
          d.error = 'The sample results are updated.'
        }),
      ]
    case 'wifiForm':
      return [
        ...(d.wifi === 2
          ? [field('Network Name', 'manual'), select('Security', 'hiddenOpen', ['Personal', 'Open'])]
          : []),
        ...(needsPassword(d) ? [secret('Wi-Fi Password', 'secret')] : []),
        action('Connect', () => submit(d), needsPassword(d) ? 'Personal' : 'Open'),
      ]
    case 'ether':
      return [
        action('Automatic', () => connect(d, 'Ethernet / DHCP'), 'DHCP'),
        action('Manual IPv4', () => visit(d, 'static')),
      ]
    case 'static':
      return [
        ...['Address / Prefix', 'Gateway', 'DNS'].map((s, i) =>
          choice(s, d.staticFields[i] ? 'Sample Set' : i === 2 ? 'Optional' : 'Required', () => {
            d.staticFields[i] ^= 1
          }),
        ),
        ok,
      ]
    case 'scanError':
      return [
        action('Scan Again', () => visit(d, 'wifi')),
        action('Enter Hidden Network', () => {
          d.wifi = 2
          d.secret = false
          visit(d, 'wifiForm')
        }),
        action('Continue Offline', () => connect(d, 'Offline')),
      ]
    case 'netError':
      return [
        action('Retry', () => connect(d, d.retry)),
        action('Change Connection', () => visit(d, 'network')),
        action('Continue Offline', () => connect(d, 'Offline')),
      ]
    case 'clock':
      return [
        d.network === 'Offline'
          ? choice('Clock', 'Manual', () => {})
          : select('Clock', 'sync', ['Network Time', 'Manual']),
        ...(d.sync ? [field('Date', 'date'), field('Time', 'time')] : []),
        ok,
      ]
    case 'ssh':
      return [select('SSH Server', 'ssh', ['Off', 'Allow Inbound']), ok]
    case 'look':
      return [
        select('Theme', 'theme', ['Default', 'Orange']),

        select('Key Sounds', 'sounds', ['Off', 'On']),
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
          needed(d).length ? 'Finish Required Steps' : 'Apply Settings',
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
  if (k === 'reference' || k === 'help') {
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
    if (d.lesson === d.range[1] - 1) {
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
  if (pressed.toLowerCase() !== goal.toLowerCase()) return problem(d, 'Try ' + goal + ' next.')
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
      if (k === 'tour') return takeTour(d)
      if (k === 'guide' || k === 'look') {
        d.returnTo = 'home'
        openStep(d, k)
      } else if (d.offer) {
        // The first arrival on Home offers the tour. Enter accepts and Esc declines.
        if (k === 'Enter') takeTour(d)
        if (k === 'Escape') d.offer = false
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
          return problem(d, 'The restart failed. Enter retries.')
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
    ready = d.part === keys.length,
    [start, end] = d.range
  bars(
    'Keys ' + (d.lesson - start + 1) + '/' + (end - start),
    ready ? 'Ent|Next|Esc|Back' : 'Bksp|Undo|0|Skip|Fn+H|Help',
  )
  meter(22, d.lesson - start + Number(ready), end - start)
  // The key that types next: past the modifiers before it.
  let next = d.part
  while (next < keys.length && modifiers.includes(keys[next])) next++
  let line = '',
    typed = 0,
    cursor = 0
  echoes[d.lesson].forEach((echo, i) => {
    if (i === next) {
      typed = line.length + echo.length - echo.trimStart().length
      cursor = echo.trim().length
    }
    line += echo
  })
  line = line.trimEnd()
  if (ready) [typed, cursor] = [line.length, 0]
  // A combination: the modifiers before the key, those pressed too, or a label such as Shift+A.
  let first = d.part
  while (first > 0 && modifiers.includes(keys[first - 1])) first--
  const combination = ready ? [] : keys.slice(first, next + 1).flatMap((k) => k.split('+'))
  const spells = d.lesson === pinyinLesson && d.part > 0 && !d.error
  // One block centred between the progress segments and the hint bar, a small gap apart.
  // Enter once the lesson is done.
  if (ready) combination.push('Enter')
  const top = 36,
    below = top + 54
  centered(top, title, accent)
  promptField(160, top + 15, line, typed, cursor)
  if (spells) {
    ctx.fillStyle = accent
    ctx.font = '12px system-ui'
    const spelling = ready ? '你好' : 'nihao'.slice(0, d.part - 1) + (d.part === 6 ? '  1 你好' : '')
    ctx.fillText(spelling, 160 - ctx.measureText(spelling).width / 2, below + 11)
  } else {
    const widths = combination.map((k) => 8 * k.length + 8)
    let x = 160 - (widths.reduce((a, b) => a + b) + 16 * (combination.length - 1)) / 2
    combination.forEach((k, i) => {
      if (i) {
        text(x + 4, below + 4, '+', txt)
        x += 16
      }
      // The modifiers pressed so far are filled.
      const lit = i < d.part - first
      if (lit) rect(x, below, widths[i], 16, main)
      corners(x, below, widths[i], 16, 4, accent)
      text(x + 4, below + 4, k.replace('-', ' '), lit ? on : name)
      x += widths[i]
    })
  }
  const feedback = [
    'abc',
    'A',
    '!@#',
    'Up Down - +',
    'Back Home Tab Lock',
    'Ab',
    'ABC',
    'a',
    'Hi Qubix!',
    'Files Selected / Search',
    'f / Down',
    'CN / Candidate 1',
  ]
  const told = task + ' Next: ' + keys[next]
  const sentence = d.error || (ready ? feedback[d.lesson] : !spells || told.length > 38 ? task : told)
  const said = below + 22
  centered(said, sentence, d.error ? accent : name)
  centered(said + 16, ready ? 'It is complete. Press Enter.' : 'Step ' + (d.part + 1) + ' of ' + keys.length, txt)
}
function listScreen(d, rows) {
  const selected = rows[d.row],
    editing = selected.key
  const title =
    {
      review: 'Review',
      wifi: 'Wi-Fi / Scan',
      wifiForm: 'Wi-Fi / Join',
      ether: 'Ethernet',
      static: 'Manual IPv4',
      scanError: 'No Networks Found',
      netError: 'Connection Failed',
    }[d.view] || sections[d.screen][0]
  bars(
    title,
    editing
      ? 'Tab|Field|Ent|Next|Esc|Back'
      : selected.change
        ? 'Z/C|Change|Ent|Next|Esc|Back'
        : 'F/X|Move|Ent|Open|Esc|Back',
  )
  const start = Math.max(0, Math.min(d.row - 2, rows.length - 4))
  const i = steps(d).indexOf(d.screen)
  text(
    9,
    24,
    editing
      ? selected.title + (d.input.cn ? '  CN' : '  EN')
      : d.view === 'review'
        ? 'Enter edits a row.'
        : 'OS Setup ' + (i + 1) + '/' + steps(d).length,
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
    device: 'Use letters, digits and hyphens.',
    account: 'Use sample credentials only.',
    network: 'Choose Wi-Fi, a cable or offline.',
    ssh: 'SSH gives access to this device.',
    clock: d.sync ? 'YYYY-MM-DD   HH:MM' : 'The network sets the clock.',
    zone:
      d.city < 0
        ? placeMatches(d.place).length + (placeMatches(d.place).length === 1 ? ' place matches' : ' places match') + '. Tab moves to them.'
        : zoneId(places[d.city]) + '  ' + placeClock(places[d.city]),
    look: 'Both EN and CN are available.',
    review: needed(d).length + ' Required Steps Left',
    netError: 'The sample network is unavailable.',
  }[d.view]
  text(8, 139, (d.error || info || 'Esc returns to the previous page.').slice(0, 38), d.error ? accent : txt)
}
function tourOffer() {
  bars('qubix@cp0:~$', 'Ent|Tour|Esc|Later')
  rect(16, 30, 288, 104, bg)
  box(20, 34, 280, 96, false)
  text(34, 46, 'Home is ready.', accent)
  text(34, 72, 'Take the launcher tour?', name)
  text(34, 94, '7 Key Lessons, 24 Examples', txt)
}
function paint(d, cv) {
  // Keep one rendering path: Chromium moves a canvas to the CPU after repeated reads, which changes scaled photos.
  ctx = cv.getContext('2d', { willReadFrequently: true })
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
  if (d.view === 'home') {
    drawDemo(d)
    if (d.offer) tourOffer()
    return
  }
  if (d.view === 'reference') {
    bars('Keys / Reference', 'F/X|Move|Esc|Guide')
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
      'Ent|Apply|Esc|Review',
    ],
    applying: ['Applying Settings', 'Qubix checks the selected changes.', 'This is only a simulation.', ''],
    failed: [
      'Setup Interrupted',
      'The changes could not be applied.',
      'Review settings or retry.',
      'Ent|Retry|Esc|Review',
    ],
    restart: [
      'Setup Complete',
      'Restart to use Qubix.',
      d.error || 'Your settings are saved.',
      'Ent|Restart',
    ],
  }[d.view]
  bars('Setup / Finish', keys)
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
    // Filled samples replace any draft, so leaving the open step must not restore it.
    d.original = null
    if (!personal(d)) {
      sample(d, 'name')
      sample(d, 'user')
      d.city = places.findIndex(([name]) => name === 'London')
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
  d.error = 'It resumed without the credentials.'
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
      d.offer
        ? 'Enter starts the launcher tour. Esc closes the offer and keeps Home.'
        : t.search
          ? 'Letters type. Use Fn+F and Fn+X to navigate.'
          : 'Use the launcher keys. The replay and preferences buttons below belong to the preview.',
    )
    for (const k of [...launcherPad(t), 'Escape']) button('pad', keyLabel(k, t.search), () => act(d, k))
    press('Replay Launcher Tour', 'tour')
    press('Replay Guide', 'guide')
    press('Open Preferences', 'look')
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
      k === 'Enter' && (d.view !== 'guide' || d.part === target(d).length),
    )
  if (d.view === 'guide') {
    const goal = target(d)[d.part]
    info(
      goal
        ? 'Next Key · ' + goal + '   /   ' + lessons[d.lesson][1]
        : d.lesson === d.range[1] - 1
          ? 'Press Enter to finish these lessons.'
          : 'Press Enter for the next lesson.',
    )
    if (goal) press('Press ' + goal, goal, true)
    for (const k of ['Shift', 'Sym', 'Fn', 'Ctrl+Space', 'Hold-Esc', 'Hold-Tab']) if (k !== goal) press(k, k)
    press('Key Reference', 'reference')
    press('Skip Lessons', 'skip')
    button('actions', 'Restart Lesson', () => {
      d.part = 0
      d.error = ''
    })
    return
  }
  const rows = fields(d),
    row = rows[d.row]
  if (row?.key) {
    info('Type a fictional value or use the sample. Enter moves on. Backspace removes one character.')
    press('Use Sample', 'sample', true)
    press('Ctrl+Space', 'Ctrl+Space')
    press('Clear', 'clear')
  } else if (row?.change) {
    info('Z/C changes the selected value. F/X moves between rows. Enter moves on.')
    press('Previous Value', 'ArrowLeft')
    press('Next Value', 'ArrowRight')
  } else if (row) {
    info(
      d.view === 'review'
        ? 'Enter edits a section. Move to the last row to continue.'
        : 'F/X moves between rows. Enter selects the highlighted action.',
    )
    press(row.title, 'Enter', true)
    if (d.view === 'review')
      button('actions', 'Go to Last Row', () => {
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
  $('steps').hidden = !practising
  $('sketch').textContent =
    tourViews.includes(d.view) || ['guide', 'reference'].includes(d.view)
      ? 'LAUNCHER TOUR · INTERACTIVE SKETCH · 320 × 170'
      : 'SETUP · INTERACTIVE SKETCH · 320 × 170'
  const complete = practising && d.trial.complete && !d.lock
  $('title').textContent = practising
    ? (d.view === 'how' ? 'How To' : d.view === 'card' ? 'Guide' : complete ? '✓ Done' : 'Practice') +
      ' / ' +
      stopOf(d).title
    : d.view === 'typing'
      ? 'Light the Cube'
      : { library: 'All Topics', topics: groups[d.group], end: 'Tour Summary' }[d.view] || 'First-Time Setup'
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
  $('jump').textContent = touring ? 'Try a Feature' : extra ? 'Launcher' : 'Operating System'
  $('path').textContent = touring ? 'Explore Qubix' : extra ? 'More Options' : 'Try a Different Path'
  if (touring) return tourPanel(d)
  $('counter').textContent =
    d.view === 'guide'
      ? 'LESSON ' + (d.lesson - d.range[0] + 1) + ' / ' + (d.range[1] - d.range[0])
      : extra
        ? 'QUBIX'
        : d.applied
          ? 'SAVED'
          : needed(d).length + ' REQUIRED LEFT'
  $('scope').textContent = extra
    ? 'English and Pinyin are available in the same text fields.'
    : 'System settings only apply on the first boot of a fresh image.'
  $('chapters').replaceChildren()
  steps(d).forEach((k, i) => {
    const el = button('chapters', (d.done.has(k) ? '✓ ' : i + 1 + '  ') + sections[k][0], () => jump(d, k))
    el.disabled = busy
    el.setAttribute('aria-pressed', String(k === d.screen && !extra))
  })
  $('type').textContent = !extra ? 'OS SETUP' : d.view === 'guide' || d.view === 'reference' ? 'KEYBOARD GUIDE' : 'LAUNCHER'
  const [title, body] =
    d.view === 'home'
      ? ['Home', 'Your first launch is complete. You can revisit the launcher tour at any time.']
      : sections[d.screen]
  $('title').textContent = title
  $('step').textContent = title
  $('explain').textContent = body
  $('extra').textContent =
    {
      guide: 'Press Enter after each sequence. Press 0 to skip the remaining lessons.',
      ssh: 'Leave this off unless you intend to sign in remotely.',
      zone: 'The sketch lists 24 sample places. A device uses the full time zone database.',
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
      takeTour(d)
    }
    if (d.view === 'guide' || d.view === 'reference') {
      $('scope').textContent = 'Follow the highlighted key. Backspace undoes a step. Fn+H lists shortcuts.'
      $('path').textContent = 'Up Next'
      $('step').textContent = lessons[d.lesson][0]
      $('jump').textContent = 'Lessons'
      $('explain').textContent = lessons[d.lesson][3]
      for (let index = d.range[0]; index < d.range[1]; index++) {
        const b = button('chapters', lessons[index][0], () => {
          d.lesson = index
          d.part = 0
          visit(d, 'guide')
        })
        b.setAttribute('aria-pressed', String(index === d.lesson))
      }
      $('tests').textContent =
        d.returnTo === 'demo'
          ? 'After these lessons, the launcher tour starts with “' + stopOf(d).title + '”.'
          : d.returnTo !== 'setup'
            ? 'Finish or skip to return to the previous screen.'
            : personal(d)
              ? 'After these lessons, Home opens and offers the launcher tour.'
              : 'After these lessons, set up this device. Home then offers the launcher tour.'
      return
    }
    button('chapters', 'Launcher Tour', resume)
    button('tests', 'Try Bilingual Typing', () => {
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
      ['Fill Sample and Review', ''],
      ['Apply Fails Once', 'apply'],
      ['Password Mismatch', 'match'],
      ['Empty Wi-Fi Scan', 'scan'],
      ['Connection Fails Once', 'link'],
      ['Offline Clock', 'offline'],
      ['Time Sync Fails Once', 'sync'],
      ['Restart Fails Once', 'restart'],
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
function resetAll() {
  clearInterval(session?.timer)
  session = fresh($('source').selectedIndex)
  render()
}
function restartPreview() {
  const previous = current()
  resetAll()
  if (['demo', 'card', 'how'].includes(previous.view)) openStop(current(), previous.stop)
  render()
  $('lcd').focus({ preventScroll: true })
}
$('source').onchange = restartPreview
$('reset').onclick = restartPreview
$('resume').onclick = () => {
  reopen(current())
  render()
  $('lcd').focus({ preventScroll: true })
}
// Measure the two dual-purpose keys without leaving the final lesson.
const held = new Map()
// As long as on the device (tap_ms and hold_ms in kit/event.zig).
const tapMs = 600
const holdMs = 3000
// What a key does on its release: the tap, the hold, or nothing for a hold given up early.
function releasedKey(start, tap, name) {
  const ms = performance.now() - start.time
  return ms >= holdMs ? 'Hold-' + name : ms < tapMs ? tap : null
}
function release(start, tap, name) {
  const k = releasedKey(start, tap, name)
  if (!k) return
  act(start.d, k)
  render()
}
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
    release(start, e.key, e.key === 'Tab' ? 'Tab' : 'Esc')
    return
  }
  if (!start || start.d !== current() || start.d.view !== 'guide' || start.d.lesson !== holdLesson) return
  const key = e.key === 'Escape' ? 'Esc' : 'Tab'
  release(start, key, key)
})
document.addEventListener('keydown', (e) => {
  // The page keeps its own keys while the screen hasn't the focus.
  if (e.metaKey || e.target !== $('lcd')) return
  const d = current()
  let k = e.key
  // Tab is a key of the device. Shift+Tab goes back as in any page, and Shift+F6 goes on to the
  // buttons. F6 alone is a key of the Terminal.
  if (k === 'F6' && e.shiftKey) {
    e.preventDefault()
    document.querySelector('#pad button, #actions button, #tests button')?.focus()
    return
  }
  const id = d.view === 'demo' ? stopOf(d).id : null
  // Resolve combinations before the tap/hold handler. The browser may reserve
  // Ctrl+Tab or never expose Fn, so each combination also has a screen button.
  if (e.altKey) return
  const fn = e.getModifierState('Fn')
  // Fn+H is printed as Help on the device. F1 stands in where the browser hides Fn.
  if (k === 'F1' || (fn && k.toLowerCase() === 'h')) {
    e.preventDefault()
    if (!e.repeat && !d.lock) act(d, 'help')
    render()
    return
  }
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
  // In Editor, Fn with F, X, Z or C moves the cursor, as on the device.
  const arrow = fn && id === 'editor' && { f: 'ArrowUp', x: 'ArrowDown', z: 'ArrowLeft', c: 'ArrowRight' }[k.toLowerCase()]
  if (arrow && !d.lock) {
    e.preventDefault()
    act(d, arrow)
    render()
    return
  }
  if (fn || (e.ctrlKey && k === 'Tab')) {
    const shortcut = fn
      ? ['switch', 'gps'].includes(id) && k === 'Tab'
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
  if (e.ctrlKey && k !== ' ' && !(id === 'editor' && ['f', 'm', 'c'].includes(k))) return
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
  if (d.view === 'card' && k === 'Enter' && performance.now() - (d.cardAt || 0) < cardSettle) return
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
    (k === 'Tab' && canLock(d)) || (k === 'Escape' && (liveView(d) || (['keyboard', 'gps'].includes(id) && !d.lock)))
  if (dualKey && e.target === $('lcd') && !e.shiftKey) {
    e.preventDefault()
    if (!e.repeat) beginHold(d, k)
    return
  }
  if (d.view === 'demo') {
    if (e.ctrlKey) {
      e.preventDefault()
      if (e.repeat) return
      if (['f', 'm', 'c'].includes(k)) k = 'Ctrl+' + k.toUpperCase()
    } else if (['Control', 'Shift'].includes(k)) return
  }

  if (d.view === 'home' && ['Control', 'Shift'].includes(k)) return
  if (d.view === 'guide') {
    if (d.lesson === holdLesson && ['Escape', 'Tab'].includes(k) && !e.shiftKey && e.target === $('lcd')) {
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
  const i = stops.findIndex((s) => s.id === page)
  d.lock = null
  if (!page) startTour(d)
  else if (['opening', 'middle', 'finale'].includes(page))
    openTyping(d, ['opening', 'middle', 'finale'].indexOf(page))
  else if (page === 'pinyin') {
    openStop(d, stopIndex('input'))
    // Up to the spelling of shijie in the rename field.
    for (const k of stopOf(d).keys.slice(0, 10)) act(d, k)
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
