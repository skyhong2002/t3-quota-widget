#!/usr/bin/env python3
"""Render README previews of every widget from the real SwiftUI views, with synthetic accounts.

    python3 scripts/previews.py            # writes docs/preview.png and docs/previews/*.png

Nothing here reads local accounts or ComputAI: the snapshot below is made up, and pace is worked out
by reader.pace() so the projections match what the widget would show.
"""
import datetime as dt
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
NOW = dt.datetime(2026, 10, 4, 6, 0, tzinfo=dt.timezone.utc)

spec = importlib.util.spec_from_file_location('reader', ROOT / 'scripts/reader.py')
reader = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reader)


def at(minutes):
    return (NOW + dt.timedelta(minutes=minutes)).isoformat().replace('+00:00', 'Z')


def row(id, title, used, resets_in_minutes, window_minutes):
    window = {'usedPercent': used, 'resetsAt': at(resets_in_minutes), 'windowMinutes': window_minutes}
    return {'id': id, 'title': title, 'percentLeft': 100 - used, 'window': {key: value for key, value in window.items() if value is not None}}


def account(provider, email, plan, rows, credits=None):
    result = {'id': provider + '/' + email, 'provider': provider, 'label': email, 'plan': plan,
              'usage': {'provider': provider, 'updatedAt': at(-2), 'usageRows': rows}}
    if credits:
        result['resetCredits'] = {'availableCount': credits[0], 'nextExpiresAt': at(credits[1])}
    return result


WEEK = 10080
ACCOUNTS = [
    account('claude', 'personal@example.com', 'Claude Max Subscription',
            [row('five_hour', 'Session', 38, 130, 300), row('seven_day', 'Weekly', 29, 4560, WEEK), row('fable', 'Weekly · Fable', 16, 4560, WEEK)]),
    account('claude', 'work@example.com', 'Claude Max Subscription',
            [row('five_hour', 'Session', 82, 170, 300), row('seven_day', 'Weekly', 65, 6900, WEEK), row('fable', 'Weekly · Fable', 48, 6900, WEEK)]),
    account('claude', 'team@example.com', 'Claude Team Subscription',
            [row('five_hour', 'Session', 100, 52, 300), row('seven_day', 'Weekly', 44, 2600, WEEK)]),
    account('codex', 'primary@example.com', 'ChatGPT Pro 20x Subscription',
            [row('primary', 'Weekly', 19, 7300, WEEK)], credits=(2, 26000)),
    account('codex', 'secondary@example.com', 'ChatGPT Pro 20x Subscription',
            [row('primary', 'Weekly', 61, 8400, WEEK)], credits=(1, 37000)),
]

# Two cards for the README's "when data goes stale" section: one filled in by a usage hub after T3's own
# check stopped, and one nothing can refresh, which says why.
hub = account('claude', 'team@example.com', 'Claude Team Subscription',
              [row('five_hour', 'Session', 40, 29, 300), row('seven_day', 'Weekly', 53, 6060, WEEK)])
hub['id'] = 'claude/hub'   # team@example.com is already in ACCOUNTS
hub['usage']['source'] = 'hub'
signed_out = {'id': 'claude/old', 'provider': 'claude', 'label': 'old-laptop@example.com', 'staleReason': 'signedOut'}
STATES = [hub, signed_out]

DAYS = [(31, 120), (0, 210), (64, 390), (88, 254), (47, 105), (0, 160), (12, 230),
        (119, 303), (81, 190), (31, 205), (90, 235), (240, 244), (118, 410), (22, 96)]
# The month so far is the last four days, so every widget's totals agree.
MONTH = {'claude': sum(c for c, _ in DAYS[-NOW.day:]), 'codex': sum(x for _, x in DAYS[-NOW.day:])}
LEDGER = {
    'updatedAt': at(-1), 'todayUSD': sum(DAYS[-1]), 'yesterdayUSD': sum(DAYS[-2]),
    'monthUSD': sum(MONTH.values()), 'projectedUSD': 11240.0,
    'sources': [{'provider': name, 'usd': usd} for name, usd in MONTH.items()],
    'devices': [{'name': 'studio', 'usd': 712.0, 'stale': False}, {'name': 'laptop', 'usd': 421.5, 'stale': False},
                {'name': 'gpu-box', 'usd': 218.0, 'stale': False}, {'name': 'mini', 'usd': 103.5, 'stale': False},
                {'name': 'vps', 'usd': 0.0, 'stale': False}],
    'machines': [{'name': 'gpu-box', 'online': True, 'cpu': 41, 'gpu': 63, 'memory': 48, 'watts': 312},
                 {'name': 'laptop', 'online': True, 'cpu': 18, 'gpu': 4, 'memory': 71, 'watts': 22},
                 {'name': 'mini', 'online': True, 'cpu': 9, 'gpu': 0, 'memory': 58, 'watts': 14},
                 {'name': 'nas', 'online': True, 'cpu': 6, 'gpu': None, 'memory': 92, 'watts': None},
                 {'name': 'studio', 'online': True, 'cpu': 27, 'gpu': 12, 'memory': 64, 'watts': 61},
                 {'name': 'vps', 'online': True, 'cpu': 14, 'gpu': None, 'memory': 37, 'watts': None},
                 {'name': 'old-desktop', 'online': False, 'cpu': 0, 'gpu': None, 'memory': None, 'watts': None}],
    'days': [{'day': (NOW - dt.timedelta(days=13 - i)).strftime('%m/%d'), 'claude': c, 'codex': x} for i, (c, x) in enumerate(DAYS)],
    'unpricedModels': 0,
}
DAILY = {'days': [(NOW - dt.timedelta(days=13 - i)).date().isoformat() for i in range(len(DAYS))],
         'sources': {'claude': [c for c, _ in DAYS], 'codex': [x for _, x in DAYS]},
         'tokens': {'claude': [c * 635000 for c, _ in DAYS], 'codex': [x * 3130000 for _, x in DAYS]}}
LEDGER['tokenDays'] = reader.ledger({'daily': DAILY})['tokenDays']
OVER = [0, 0, 1, 0, 3, 2, 0, 0, 0, 1, 4, 2, 0, 0, 6, 11, 9, 4, 30, 96, 140, 118, 102, 61]
LEDGER['skyFast'] = reader.gateway_usage({'aliases7': {'sky-fast': {
    'ok': 318, 'failed': 7, 'fresh': 2, 'engines': 2, 'partial': False,
    'window_start': int(NOW.timestamp())-7*86400+600, 'calls_since': 1,
    'meter': {'since': 1, 'fresh': 2, 'gap': False,
              'rolling7': {'input': 18200000, 'cached': 2450000, 'output': 3800000, 'usd': 3.4995, 'metered': 318}}}}},
    NOW.timestamp())
LEDGER['skyQuality'] = reader.gateway_usage({'aliases7': {'sky-quality': {
    'ok': 1539, 'failed': 16, 'fresh': 2, 'engines': 2, 'partial': False,
    'window_start': int(NOW.timestamp())-7*86400+600, 'calls_since': int(NOW.timestamp())-3*86400,
    'meter': {'since': int(NOW.timestamp())-3*86400, 'fresh': 2, 'gap': False, 'history_metered': 3400,
              'rolling7': {'input': 32000000, 'cached': 0, 'output': 6300000, 'usd': 508, 'metered': 4939}}}}},
    NOW.timestamp(), 'sky-quality')
LEDGER['upstream'] = reader.upstream({
    'tasks': {'state': 'task_fail', 'day': {'first': 137, 'recovered': 18, 'failed': 24},
              'hours': [{'failed': f, 'recovered': r} for f,r in zip(
                  [0,1,0,2,0,3,0,0,0,0,0,0,1,0,0,1,0,1,2,1,4,5,2,1],
                  [0,0,1,1,0,2,0,0,1,0,0,0,0,1,0,1,1,0,1,1,2,4,1,1])],
              'groups': [{'name': 'Codex Direct', 'failed': 14, 'total': 26},
                         {'name': 'Codex Proxy', 'failed': 6, 'total': 33}]},
    'state': 'overloaded', 'busy': 5, 'fleet': [{}], 'native': {'ok': 18, 'runs': 20},
    'day': {'client': 8, 'probes': 5},
    'recent': {'success_pct': 93.4, 'overloaded': 163, 'limited': 0, 'refused': 4},
    'hours': [{'overloaded': o, 'limited': 1 if i in (19, 20) else 0, 'refused': 3 if i == 15 else 0} for i, o in enumerate(OVER)],
    'models': [{'model': 'gpt-6.2-sol', 'overloaded': 402, 'limited': 2}, {'model': 'gpt-6-luna', 'overloaded': 188, 'limited': 0}]})
LEDGER['usage'] = reader.provider_usage(
    [{'source': 'claude', 'cost_usd': MONTH['claude'], 'tokens': 542500000},
     {'source': 'codex', 'cost_usd': MONTH['codex'], 'tokens': 3263000000}],
    DAILY)
SNAPSHOT = {'accounts': ACCOUNTS, 'pace': reader.pace(ACCOUNTS + STATES, now=NOW.timestamp()),
            'spend': reader.spend_from(LEDGER),
            'computai': LEDGER, 'language': 'en', 'states': STATES}

# Each widget at its macOS desktop size; the gallery places them in three columns.
MAIN = r'''
import SwiftUI
import AppKit
import WidgetKit

let snap = try! JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let out = URL(fileURLWithPath: CommandLine.arguments[2])
let now = ISO8601DateFormatter().date(from: CommandLine.arguments[3])!
let e = Entry(date: now, accounts: snap.accounts, pace: snap.pace ?? [], spend: snap.spend, ledger: snap.computai, language: "en")
func pace(_ account: Account?) -> AccountPace? { snap.pace?.first { $0.id == account?.id } }
let single = SingleEntry(date: now, account: snap.accounts.first, pace: pace(snap.accounts.first), language: "en")
struct States: Codable { var states: [Account] }
let states = try! JSONDecoder().decode(States.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))).states
let S = CGSize(width: 170, height: 170), M = CGSize(width: 364, height: 170), L = CGSize(width: 364, height: 382)

struct Card<V: View>: View {
    let size: CGSize
    let content: V
    var body: some View {
        content.padding(16).frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color(white: 0.115)).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .environment(\.colorScheme, .dark)
    }
}

@MainActor func save<V: View>(_ view: V, _ name: String) {
    let r = ImageRenderer(content: view); r.scale = 2
    guard let image = r.cgImage else { return }
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

MainActor.assumeIsolated {
    let widgets: [(String, CGSize, AnyView)] = [
        ("limit-pace-large", L, AnyView(PaceTile(entry: e, family: .systemLarge))),
        ("limit-pace-medium", M, AnyView(PaceTile(entry: e))),
        ("account-claude-medium", M, AnyView(SingleTile(entry: single))),
        ("account-quotas-large", L, AnyView(Tile(entry: e))),
        ("spend-14-day-medium", M, AnyView(TrendTile(entry: e))),
        ("spend-by-computer-medium", M, AnyView(DeviceSpendTile(entry: e))),
        ("machines-large", L, AnyView(MachinesTile(entry: e, family: .systemLarge))),
        ("ai-spend-medium", M, AnyView(UsageTile(entry: e))),
        ("ai-spend-small", S, AnyView(UsageTile(entry: e, family: .systemSmall))),
        ("machines-medium", M, AnyView(MachinesTile(entry: e))),
        ("ai-tokens-medium", M, AnyView(TrendTile(entry: e, tokens: true))),
        ("ai-tokens-small", S, AnyView(TrendTile(entry: e, tokens: true, family: .systemSmall))),
        ("sky-fast-medium", M, AnyView(SkyFastTile(entry: e))),
        ("sky-fast-small", S, AnyView(SkyFastTile(entry: e, family: .systemSmall))),
        ("upstream-medium", M, AnyView(UpstreamTile(entry: e))),
        ("upstream-small", S, AnyView(UpstreamTile(entry: e, family: .systemSmall))),
    ]
    for (name, size, view) in widgets { save(Card(size: size, content: view).padding(8), "previews/\(name).png") }
    let pair = HStack(spacing: 16) {
        ForEach(Array(states.enumerated()), id: \.offset) { _, account in
            Card(size: M, content: SingleTile(entry: SingleEntry(date: now, account: account, pace: pace(account), language: "en")))
        }
    }
    save(pair.padding(8), "previews/account-states-medium.png")
    let cards = widgets.map { Card(size: $0.1, content: $0.2) }
    let gallery = HStack(alignment: .top, spacing: 20) {
        VStack(spacing: 20) { cards[0]; cards[1]; cards[2] }
        VStack(spacing: 20) { cards[3]; cards[4]; cards[5] }
        VStack(alignment: .leading, spacing: 20) { cards[6]; cards[7]; cards[10]; HStack(spacing: 20) { cards[8]; cards[11] } }
    }
    .padding(28)
    .background(LinearGradient(colors: [Color(red: 0.16, green: 0.18, blue: 0.27), Color(red: 0.09, green: 0.09, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
    save(gallery, "preview.png")
}
'''


def main():
    docs = ROOT / 'docs'
    (docs / 'previews').mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        for source in ('Widget.swift', 'LedgerWidgets.swift', 'Logos.swift'):
            text = (ROOT / 'Sources' / source).read_text()
            text = text.replace('@main struct', 'struct')
            # Outside WidgetKit the family can't come from the environment; make it a parameter.
            text = re.sub(r'@Environment\(\\\.widgetFamily\) var family', 'var family: WidgetFamily = .systemMedium', text)
            (tmp / source).write_text(text)
        (tmp / 'main.swift').write_text(MAIN)
        (tmp / 'snapshot.json').write_text(json.dumps(SNAPSHOT))
        binary = tmp / 'render'
        subprocess.run(['swiftc', '-Onone', '-o', str(binary), str(tmp / 'Widget.swift'), str(tmp / 'LedgerWidgets.swift'), str(tmp / 'Logos.swift'), str(tmp / 'main.swift'),
                        '-framework', 'WidgetKit', '-framework', 'SwiftUI', '-framework', 'AppKit'], check=True)
        subprocess.run([str(binary), str(tmp / 'snapshot.json'), str(docs), at(0)], check=True)
    print(docs / 'preview.png')


if __name__ == '__main__':
    main()
