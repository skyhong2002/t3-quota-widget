#!/usr/bin/env python3
"""Render every widget in every state it can reach, from synthetic data, to check a layout change.

    python3 scripts/states.py build/states                       # the working tree
    python3 scripts/states.py build/states-old --ref origin/main # the same states from another commit

Each job is one widget at one size, in one state, language and appearance. The two runs use the same
data, clock and canvas, so the images can be compared one to one. Nothing here reads local accounts.
"""
import copy
import datetime as dt
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from previews import NOW, ROOT, WEEK, LEDGER, account, at, reader, row   # noqa: E402

PARTS = int(os.environ.get('PARTS', 3))   # renderers at once
SIZES = {'small': (170, 170), 'medium': (364, 170), 'large': (364, 382)}
NARROW = {'small': (155, 155), 'medium': (329, 155), 'large': (329, 345)}


def aged(value, minutes, reason=None, source=None):
    value = copy.deepcopy(value)
    value['usage']['updatedAt'] = at(-minutes)
    for quota in value['usage']['usageRows']:   # the reset times were read back then too
        reset = dt.datetime.fromisoformat(quota['window']['resetsAt'].replace('Z', '+00:00')) - dt.timedelta(minutes=minutes)
        quota['window']['resetsAt'] = reset.isoformat().replace('+00:00', 'Z')
    if reason:
        value['staleReason'] = reason
    if source:
        value['usage']['source'] = source
    return value


def unread(provider, email, reason=None):
    value = {'id': provider + '/' + email, 'provider': provider, 'label': email}
    if reason:
        value['staleReason'] = reason
    return value


CLAUDE = account('claude', 'personal@example.com', 'Claude Max Subscription',
                 [row('five_hour', 'Session', 38, 130, 300), row('seven_day', 'Weekly', 29, 4560, WEEK), row('fable', 'Weekly · Fable', 16, 4560, WEEK)])
WORK = account('claude', 'work@example.com', 'Claude Max Subscription',
               [row('five_hour', 'Session', 82, 170, 300), row('seven_day', 'Weekly', 65, 6900, WEEK), row('fable', 'Weekly · Fable', 48, 6900, WEEK)])
TEAM = account('claude', 'team@example.com', 'Claude Team Subscription',
               [row('five_hour', 'Session', 100, 52, 300), row('seven_day', 'Weekly', 44, 2600, WEEK), row('fable', 'Weekly · Fable', 8, 2600, WEEK)])
CODEX = account('codex', 'primary@example.com', 'ChatGPT Pro 20x Subscription', [row('primary', 'Weekly', 19, 7300, WEEK)], credits=(2, 26000))
CODEX2 = account('codex', 'secondary@example.com', 'ChatGPT Pro 20x Subscription', [row('primary', 'Weekly', 61, 8400, WEEK)], credits=(1, 37000))
GEMINI = account('agy', 'gemini@example.com', None, [row('gemini-5h', 'Session', 12, 214, 300), row('gemini-weekly', 'Weekly', 57, 3300, WEEK)])
LONG = account('claude', 'research-operations.shared@long-department.example.com', 'Claude Enterprise Premium Seat Subscription',
               [row('five_hour', 'Session', 91, 44, 300), row('seven_day', 'Weekly', 97, 1500, WEEK), row('fable', 'Weekly · Fable', 88, 1500, WEEK)])
FRESH = account('claude', 'personal@example.com', 'Claude Max Subscription',
                [row('five_hour', 'Session', 0, 298, 300), row('seven_day', 'Weekly', 1, 10000, WEEK)])
DUE = account('claude', 'personal@example.com', 'Claude Max Subscription',
              [row('five_hour', 'Session', 74, -6, 300), row('seven_day', 'Weekly', 29, 4560, WEEK)])
OFF = aged(WORK, 3 * 1440, 'turnedOff')
TWINS = [account('claude', 'alex@' + domain, 'Claude Max Subscription', [row('five_hour', 'Session', used, 130, 300), row('seven_day', 'Weekly', 29, 4560, WEEK)])
         for domain, used in (('example.com', 88), ('example.org', 20))]
# Read a few minutes ago, but its only window has reset since; and read long ago, likewise.
RESET = account('codex', 'primary@example.com', 'ChatGPT Pro 20x Subscription', [row('primary', 'Weekly', 61, -5, WEEK)])
LONG_AGO = aged(account('codex', 'secondary@example.com', 'ChatGPT Pro 20x Subscription', [row('primary', 'Weekly', 61, 60, WEEK)]), 200)
# T3 can leave out how long a window is, and a window can be too new to project.
NO_LENGTH = account('claude', 'no-length@example.com', 'Claude Max Subscription', [row('five_hour', 'Session', 100, 90, None), row('seven_day', 'Weekly', 9, 4560, WEEK)])
ONLY_USED_UP = account('claude', 'only@example.com', 'Claude Team Subscription', [row('five_hour', 'Session', 100, 90, None)])
EARLY = account('claude', 'early@example.com', 'Claude Max Subscription', [row('five_hour', 'Session', 94, 295, 300), row('seven_day', 'Weekly', 9, 4560, WEEK)])
JUST_OUT = dict(aged(WORK, 5, 'signedOut'), cached=True)
OFF_FRESH = aged(TEAM, 2, 'turnedOff')
# Read just before a reset, for a widget that is drawn just before or after it.
AT_RESET = account('claude', 'reset@example.com', 'Claude Max Subscription', [row('five_hour', 'Session', 100, 2, 300), row('seven_day', 'Weekly', 29, 4560, WEEK)])
RUNS_OUT = account('claude', 'soon@example.com', 'Claude Max Subscription', [row('five_hour', 'Session', 98, 60, 300), row('seven_day', 'Weekly', 29, 4560, WEEK)])
NO_EXPIRY = copy.deepcopy(CODEX)
NO_EXPIRY['resetCredits'] = {'availableCount': 0}
EXPIRED_CREDIT = dict(CODEX, resetCredits={'availableCount': 1, 'nextExpiresAt': at(-1)})

GEMINI2 = account('agy', 'second@example.com', None, [row('gemini-weekly', 'Weekly', 0, 10000, WEEK)])
TYPICAL = [CLAUDE, WORK, TEAM, CODEX, CODEX2, GEMINI, GEMINI2]
MIXED = [LONG, aged(WORK, 13 * 1440, 'signedOut'), aged(TEAM, 190), aged(CODEX, 2, source='hub'),
         unread('codex', 'secondary@example.com'), unread('agy', 'gemini@example.com', 'usageAccess')]


def ledger(**changes):
    return dict(copy.deepcopy(LEDGER), **changes)


def with_gemini():
    value = ledger()
    for index, day in enumerate(value['days']):
        day['gemini'] = [0, 12, 0, 31, 8, 0, 44, 20, 0, 16, 38, 9, 27, 6][index]
    for index, day in enumerate(value['tokenDays']):
        day['gemini'] = value['days'][index]['gemini'] * 2_400_000
    gemini = {'today': 6.0, 'yesterday': 27.0, 'month': 80.0}
    value['usage'][0] = {'provider': 'total', **{period: {'usd': value['usage'][0][period]['usd'] + usd} for period, usd in gemini.items()}}
    value['usage'].append({'provider': 'gemini', **{period: {'usd': usd} for period, usd in gemini.items()}})
    value.update({key: value['usage'][0][period]['usd'] for key, period in (('todayUSD', 'today'), ('yesterdayUSD', 'yesterday'), ('monthUSD', 'month'))})
    value['devices'][0]['usd'] += gemini['month']
    return value


def busy():
    """More machines and computers than fit, some hot, some offline, and prices missing."""
    value = with_gemini()
    names = ['studio', 'old-desktop', 'gpu-box', 'mini', 'render-node-with-a-long-name', 'vps', 'nas']
    value['devices'] = [{'name': name, 'usd': usd, 'stale': name == 'old-desktop'}
                        for name, usd in zip(names, (6120.4, 3880.0, 2060.1, 961.0, 212.5, 38.0, 0.0))]
    value['machines'] = [
        {'name': 'gpu-box', 'online': True, 'cpu': 97, 'gpu': 100, 'memory': 94, 'watts': 1312},
        {'name': 'render-node-with-a-long-name', 'online': True, 'cpu': 83, 'gpu': 71, 'memory': 62, 'watts': 540}] + [
        machine for machine in value['machines'] if machine['name'] != 'gpu-box'] + [
        {'name': 'lab-%d' % n, 'online': n != 2, 'cpu': 0 if n == 2 else 11 * n, 'gpu': None, 'memory': None if n == 2 else 30 + n, 'watts': None}
        for n in range(1, 6)]
    value['usage'] = [{'provider': name, 'today': {'usd': a}, 'yesterday': {'usd': b}, 'month': {'usd': c}} for name, a, b, c in (
        ('total', 1284.5, 2210.75, 13272.0), ('claude', 640.2, 1100.0, 6120.0), ('codex', 600.3, 1010.75, 6050.0),
        ('gemini', 41.0, 90.0, 980.0), ('other', 3.0, 10.0, 122.0))]
    for day in value['days'][:-4]:
        day.update({name: day[name] * 8 for name in ('claude', 'codex', 'gemini')})
    for index, spent in enumerate(((2100.0, 2200.0, 400.0, 50.0), (2279.8, 2238.95, 449.0, 59.0), (1100.0, 1010.75, 90.0, 10.0), (640.2, 600.3, 41.0, 3.0))):
        value['days'][index - 4].update(zip(('claude', 'codex', 'gemini', 'other'), spent))
    value.update(todayUSD=1284.5, yesterdayUSD=2210.75, monthUSD=13272.0, unpricedModels=2)
    return value


def snapshot(accounts, details=None, spend=None):
    value = {'accounts': accounts}
    if details:
        value['computai'] = details
        value['spend'] = spend or reader.spend_from(details)
    elif spend:
        value['spend'] = spend
    return value


OLD_LEDGER = with_gemini()
OLD_LEDGER['updatedAt'] = at(-200)
CLI = {'todayUSD': 118.0, 'monthUSD': 1455.0, 'devices': 5, 'unpricedModels': 0, 'updatedAt': at(-3),
       'usage': reader.provider_usage([{'source': 'claude', 'cost_usd': 470.0, 'tokens': 1}, {'source': 'codex', 'cost_usd': 985.0, 'tokens': 1}])}
IDLE = ledger(todayUSD=0, yesterdayUSD=0, monthUSD=0, devices=[{'name': 'laptop', 'usd': 0.0, 'stale': False}],
              machines=[{'name': 'laptop', 'online': True, 'cpu': 3, 'gpu': None, 'memory': 41, 'watts': None}])
for series in (IDLE['days'], IDLE['tokenDays']):
    for day in series:
        day.update(claude=0, codex=0)
for item in IDLE['usage']:
    for period in ('today', 'yesterday', 'month'):
        item[period] = {'usd': 0.0}

SNAPSHOTS = {
    'typical': snapshot(TYPICAL, with_gemini()),
    'unverified': snapshot(TYPICAL[:-1] + [unread('agy', 'second@example.com', 'verifyAccount')], with_gemini()),
    'no-gateway': snapshot(TYPICAL, ledger(skyFast=None, skyQuality=None, upstream=None)),
    'mixed': snapshot(MIXED, busy()),
    'stale': snapshot([aged(a, 200) for a in TYPICAL], OLD_LEDGER),
    'calm': snapshot([FRESH, CODEX], IDLE),
    'cli': snapshot(TYPICAL, spend=CLI),
    'edge': snapshot([*TWINS, OFF, RESET, LONG_AGO], with_gemini()),
    'few': snapshot([CODEX, aged(account('claude', 'work@example.com', 'Claude Max Subscription', [row('seven_day', 'Weekly', 65, 6900, WEEK)]), 40, 'signedOut')], with_gemini()),
    'no-length': snapshot([NO_LENGTH, ONLY_USED_UP, CODEX, GEMINI], with_gemini()),
    'too-early': snapshot([EARLY, CODEX, GEMINI, CLAUDE], with_gemini()),
    'off-fresh': snapshot([OFF_FRESH, CLAUDE, CODEX, GEMINI], with_gemini()),
    'just-signed-out': snapshot([JUST_OUT, CLAUDE, CODEX, GEMINI], dict(IDLE, updatedAt=at(-200))),
    'all-off': snapshot([aged(a, 80, 'turnedOff') for a in TYPICAL], with_gemini()),
    'all-off-unread': snapshot([unread(a['provider'], a['label'], 'turnedOff') for a in TYPICAL], with_gemini()),
    'old-reasons': snapshot([aged(CLAUDE, 200), aged(WORK, 200, 'signedOut'), aged(TEAM, 200, 'rateLimited'), aged(CODEX, 200, 'turnedOff'),
                             unread('codex', 'secondary@example.com'), aged(GEMINI, 200, 'usageAccess')], with_gemini()),
    'before-reset': snapshot([AT_RESET, RUNS_OUT, CODEX, GEMINI], with_gemini()),
    'after-reset': snapshot([AT_RESET, RUNS_OUT, CODEX, GEMINI], with_gemini()),
    'none': {'accounts': []},
}
# Minutes between writing the snapshot and drawing the widget; none unless listed.
DRAWN_LATER = {'before-reset': 1.5, 'after-reset': 4}
CARDS = {
    'ok': CLAUDE, 'low': WORK, 'used-up': TEAM, 'long': LONG, 'new-window': FRESH, 'due': DUE,
    'hub': aged(TEAM, 3, source='hub'), 'stale': aged(WORK, 190), 'signed-out': aged(CLAUDE, 13 * 1440, 'signedOut'),
    'signed-out-unread': unread('claude', 'old-laptop@example.com', 'signedOut'), 'rate-limited': aged(WORK, 45, 'rateLimited'),
    'verify-google': unread('agy', 'second@example.com', 'verifyAccount'),
    'usage-access-unread': unread('agy', 'gemini@example.com', 'usageAccess'), 'unread': unread('claude', 'personal@example.com'),
    'codex': CODEX, 'codex-no-credit': NO_EXPIRY, 'expired-credit': EXPIRED_CREDIT, 'gemini': GEMINI, 'turned-off': OFF, 'signed-out-recent': aged(WORK, 70, 'signedOut'), 'late': aged(WORK, 40),
    'no-length': NO_LENGTH, 'too-early': EARLY, 'off-fresh': OFF_FRESH, 'just-signed-out': JUST_OUT, 'off-unread': unread('claude', 'work@example.com', 'turnedOff'), 'before-reset': AT_RESET, 'after-reset': AT_RESET, 'missing': None,
}
WIDGETS = {
    'gateway': ('small', 'medium'), 'upstream': ('small', 'medium'),
    'limit-pace': ('medium', 'large'), 'account-quotas': ('large',), 'ai-spend': ('small', 'medium'),
    'spend-14-day': ('medium',), 'tokens-14-day': ('small', 'medium'), 'spend-by-computer': ('medium',), 'machines': ('medium', 'large'),
}


def jobs():
    def job(widget, family, state, lang='en', scheme='dark', mode='full', sizes=SIZES, tag=''):
        width, height = sizes[family]
        return {'name': f'{widget}-{family}--{state}--{lang}-{scheme}{tag}', 'widget': widget, 'family': family, 'state': state,
                'date': at(DRAWN_LATER.get(state, 0)), 'lang': lang, 'scheme': scheme, 'mode': mode, 'width': width, 'height': height}

    result = []
    pairs = [(widget, family, 'typical', list(SNAPSHOTS)) for widget, families in WIDGETS.items() for family in families]
    pairs += [('account', family, 'low', list(CARDS)) for family in ('medium', 'large')]
    for widget, family, main, states in pairs:
        result += [job(widget, family, state) for state in states]
        result += [job(widget, family, state, 'zh', 'light') for state in states]
        result.append(job(widget, family, main, 'en', 'dark', 'vibrant', tag='-vibrant'))
        result += [job(widget, family, state, 'en', 'dark', sizes=NARROW, tag='-narrow')
                   for state in states if state in (main, 'mixed', 'long') or widget in ('limit-pace', 'account-quotas', 'account') and state in ('no-length', 'old-reasons', 'before-reset')]
    return result


MAIN = r'''
import SwiftUI
import AppKit
import WidgetKit

struct Job: Codable { var name, widget, family, state, date, lang, scheme, mode: String; var width, height: CGFloat }
struct Input: Codable { var snapshots: [String: Snapshot]; var cards: [String: Account?]; var pace: [String: [AccountPace]]; var jobs: [Job] }
let input = try! JSONDecoder().decode(Input.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let out = URL(fileURLWithPath: CommandLine.arguments[2])

@MainActor func view(_ job: Job) -> AnyView {
    let now = ISO8601DateFormatter().date(from: job.date)!
    let family: WidgetFamily = job.family == "large" ? .systemLarge : job.family == "small" ? .systemSmall : .systemMedium
    if job.widget == "account" { return AnyView(SingleTile(entry: card(job, now), family: family)) }
    let snap = input.snapshots[job.state]!
    let entry = Entry(date: now, accounts: snap.accounts, pace: snap.pace ?? [], spend: snap.spend, ledger: snap.computai, language: job.lang)
    switch job.widget {
    case "gateway": return AnyView(SkyFastTile(entry: entry, family: family))
    case "upstream": return AnyView(UpstreamTile(entry: entry, family: family))
    case "limit-pace": return AnyView(PaceTile(entry: entry, family: family))
    case "account-quotas": return AnyView(Tile(entry: entry))
    case "ai-spend": return AnyView(UsageTile(entry: entry, family: family))
    case "spend-14-day": return AnyView(TrendTile(entry: entry, family: family))
    case "tokens-14-day": return AnyView(TrendTile(entry: entry, tokens: true, family: family))
    case "spend-by-computer": return AnyView(DeviceSpendTile(entry: entry))
    default: return AnyView(MachinesTile(entry: entry, family: family))
    }
}

@MainActor func save(_ job: Job) {
    let dark = job.scheme == "dark", vibrant = job.mode == "vibrant"
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    // Vibrant is the look desktop widgets take while another app is in front. The system does the real
    // blending; removing the color here only checks that nothing depends on it.
    let card = view(job).padding(16).frame(width: job.width, height: job.height, alignment: .topLeading)
        .background(vibrant ? Color(white: 0.30) : dark ? Color(white: 0.115) : .white).clipShape(shape)
        .overlay(shape.stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .grayscale(vibrant ? 1 : 0)
        .padding(8).background(dark ? Color(red: 0.13, green: 0.14, blue: 0.20) : Color(red: 0.86, green: 0.88, blue: 0.92))
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.widgetRenderingMode, vibrant ? .vibrant : .fullColor)
        .environment(\.locale, Locale(identifier: job.lang == "en" ? "en_US" : "zh_TW"))
    let renderer = ImageRenderer(content: card); renderer.scale = 2
    guard let image = renderer.cgImage else { print("failed", job.name); return }
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(job.name + ".png"))
}
MainActor.assumeIsolated { for job in input.jobs { save(job) } }
'''


def reader_at(ref):
    """The reader that belongs to those sources: a widget and the snapshot it reads change together."""
    if not ref:
        return reader
    code = subprocess.run(['git', '-C', str(ROOT), 'show', f'{ref}:scripts/reader.py'], capture_output=True, text=True, check=True).stdout
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader('reader_at_ref', loader=None))
    exec(compile(code, f'{ref}:scripts/reader.py', 'exec'), module.__dict__)
    return module


def source_files(ref):
    """{name: text} of the widget sources, from the working tree or from a commit."""
    if not ref:
        return {path.name: path.read_text() for path in (ROOT / 'Sources').glob('*.swift') if path.name != 'Host.swift'}
    git = lambda *args: subprocess.run(['git', '-C', str(ROOT), *args], capture_output=True, text=True, check=True).stdout
    return {name.split('/')[-1]: git('show', f'{ref}:{name}') for name in git('ls-tree', '-r', '--name-only', ref, 'Sources').split()
            if name.endswith('.swift') and not name.endswith('Host.swift')}


def compile_renderer(main, ref=None):
    """Build the widget views and a main.swift into one command-line renderer, once per version of the sources."""
    sources = source_files(ref)
    # Older releases may predate Gateway and Upstream. Do not render Machines in their place.
    if 'struct SkyFastTile' not in sources['LedgerWidgets.swift']:
        main = re.sub(r'    case "(gateway|upstream)":.*\n', '', main)
    key = hashlib.sha256(json.dumps([sources, main]).encode()).hexdigest()[:16]
    folder = ROOT / 'build/renderers' / key
    binary = folder / 'render'
    if binary.exists():
        return binary
    folder.mkdir(parents=True, exist_ok=True)
    files = []
    for name, text in sources.items():
        # Outside WidgetKit the family can't come from the environment; make it a parameter.
        text = re.sub(r'@Environment\(\\\.widgetFamily\) var family', 'var family: WidgetFamily = .systemMedium', text.replace('@main struct', 'struct'))
        (folder / name).write_text(text)
        files.append(str(folder / name))
    if 'pace: AccountPace?' not in ''.join(sources.values()):
        main += '\nfunc card(_ job: Job, _ now: Date) -> SingleEntry { SingleEntry(date: now, account: input.cards[job.state] ?? nil, language: job.lang) }\n'
    else:
        main += '\nfunc card(_ job: Job, _ now: Date) -> SingleEntry { SingleEntry(date: now, account: input.cards[job.state] ?? nil, pace: input.pace[job.state]?.first, language: job.lang) }\n'
    (folder / 'main.swift').write_text(main)
    subprocess.run(['swiftc', '-Onone', '-o', str(folder / 'building'), *files, str(folder / 'main.swift'),
                    '-framework', 'WidgetKit', '-framework', 'SwiftUI', '-framework', 'AppKit'], check=True)
    (folder / 'building').rename(binary)   # a failed or interrupted build never looks finished
    return binary


def main():
    args = sys.argv[1:]
    ref = args.pop(args.index('--ref') + 1) if '--ref' in args else None
    only = args.pop(args.index('--only') + 1).split(',') if '--only' in args else ['']
    out = Path(next(arg for arg in args if not arg.startswith('--')))
    out.mkdir(parents=True, exist_ok=True)
    chosen = [job for job in jobs() if any(part in job['name'] for part in only)]
    if ref and 'struct SkyFastTile' not in source_files(ref)['LedgerWidgets.swift']:
        chosen = [job for job in chosen if job['widget'] not in ('gateway', 'upstream')]
    pace = reader_at(ref).pace
    data = {'snapshots': {name: dict(value, pace=pace(value['accounts'], now=NOW.timestamp())) for name, value in SNAPSHOTS.items()}, 'cards': CARDS,
            'pace': {name: pace([card], now=NOW.timestamp()) for name, card in CARDS.items() if card}}
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        binary = compile_renderer(MAIN, ref)
        running = []
        for part in range(PARTS):
            (tmp / f'{part}.json').write_text(json.dumps(dict(data, jobs=chosen[part::PARTS])))
            running.append(subprocess.Popen([str(binary), str(tmp / f'{part}.json'), str(out)]))
        if any([process.wait() for process in running]):
            sys.exit('a renderer failed')
    print(f'{len(chosen)} images in {out}')


if __name__ == '__main__':
    main()
