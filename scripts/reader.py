"""Publish T3 quota-only caches to CodexBar's native account widgets."""
import base64
import datetime as dt
import hashlib
import json
import math
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

ROOT = Path.home()
CACHE = ROOT / '.t3/caches'
SETTINGS = ROOT / '.t3/userdata/settings.json'
SOURCES = ('claude-nycu', 'claudeAgent', 'claude-cs14', 'codex-nycu', 'codex')
AGY_ACCOUNT = ROOT / 'Library/Application Support/T3UsageDesktop/antigravity.json'
AGY_WINDOWS = {'gemini-5h': 'Session', 'gemini-weekly': 'Weekly'}
HUB_CACHE = ROOT / 'Library/Application Support/T3UsageDesktop/hub-quotas.json'
HUB_TTL = 240   # each read issues and revokes a T3 session, so not on every 30-second snapshot
COMPUTAI = ROOT / '.local/bin/computai'
SPEND_CACHE = ROOT / 'Library/Application Support/T3UsageDesktop/spend.json'
SPEND_EVERY = 300
STATE_URL = 'http://127.0.0.1:8765/api/state'
T3_RUNTIME = ROOT / '.t3/userdata/server-runtime.json'
NUDGE_STATE = ROOT / 'Library/Application Support/T3UsageDesktop/nudge.json'
LAST_GOOD = ROOT / 'Library/Application Support/T3UsageDesktop/last-good.json'
NUDGE_AFTER = 600   # T3 refreshes every 5 minutes; two missed rounds means it has stopped
NUDGE_EVERY = 600


def t3_cli(home):
    # The desktop launcher follows app updates. A standalone CLI can lag behind
    # the running server's database migrations and fail to issue a session.
    desktop = home / '.t3/bin/t3'
    if desktop.is_file() and os.access(desktop, os.X_OK):
        return desktop
    return home / '.local/bin/t3'


T3 = t3_cli(ROOT)


def iso(value):
    parsed = dt.datetime.fromisoformat(value.replace('Z', '+00:00'))
    if parsed.tzinfo is None:
        raise ValueError('Missing timezone')
    return parsed.astimezone(dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')


def usage_from(provider, limits, titles=None):
    """Quota rows from a T3 usageLimits block, or None when it reports none.
    titles keeps only those window ids, in that order, under those names."""
    if not limits.get('checkedAt'):
        return None
    windows = limits.get('windows') or []
    if titles is not None:
        reported = {window.get('id'): window for window in windows}
        windows = [dict(reported[key], label=title) for key, title in titles.items() if key in reported]
    usage = {'provider': provider, 'updatedAt': iso(limits['checkedAt']), 'dailyUsage': [], 'usageRows': []}
    for window in windows:
        used = window.get('usedPercent')
        if isinstance(used, bool) or not isinstance(used, (int, float)) or not math.isfinite(used) or not 0 <= used <= 100:
            continue
        rate = {'usedPercent': used}
        if window.get('resetsAt'):
            rate['resetsAt'] = iso(window['resetsAt'])
        if window.get('windowDurationMins'):
            rate['windowMinutes'] = window['windowDurationMins']
        label = window['label']
        row = {'id': window['id'], 'title': label, 'percentLeft': 100 - used, 'window': rate}
        usage['usageRows'].append(row)
        if window.get('kind') == 'session':
            usage['primary'] = rate
        elif label == 'Weekly':
            usage['secondary'] = rate
        elif 'tertiary' not in usage:
            usage['tertiary'] = rate
    return usage if usage['usageRows'] else None


def credits_from(limits):
    credits = limits.get('resetCredits') or {}
    count = credits.get('availableCount')
    if not isinstance(count, int) or isinstance(count, bool) or count < 0:
        return None
    result = {'availableCount': count}
    if credits.get('nextExpiresAt'):
        result['nextExpiresAt'] = iso(credits['nextExpiresAt'])
    return result


def hub_reason(limits):
    """Why a hub could not read an account, as a code the widget can explain."""
    message = (limits.get('unavailable') or {}).get('message') or ''
    return 'rateLimited' if '429' in message else None


def newer(candidate, current):
    """True when candidate should replace current. The first source stays while it keeps up (T3 checks
    every 5 minutes), so a card does not switch back and forth between two sources that are both fresh."""
    return bool(candidate) and (not current or epoch(candidate['updatedAt']) - epoch(current['updatedAt']) > NUDGE_AFTER)


def account(source, settings, hub=()):
    """One T3 account. T3's own check comes first; when that fails (signed out here, or not refreshed),
    a usage hub that still reads the same account fills in, so the card keeps updating on its own."""
    config = settings['providerInstances'][source]
    provider = 'codex' if config['driver'] == 'codex' else 'claude'
    expected = config.get('displayName', '').strip().lower()
    pin = provider + '/t3:' + hashlib.sha256((source + ':' + expected).encode()).hexdigest()
    result = {'id': pin, 'provider': provider, 'label': config['displayName']}
    if not config.get('enabled'):
        result['staleReason'] = 'turnedOff'   # on purpose, so neither a refresh nor the person has to fix it
        return result
    try:
        data = json.loads((CACHE / (source + '.json')).read_text())
    except (OSError, ValueError):
        data = {}
    auth = data.get('auth') or {}
    usage = None
    if data.get('driver') == config['driver'] and auth.get('status') == 'unauthenticated':
        result['staleReason'] = 'signedOut'
    elif data.get('driver') == config['driver'] and (auth.get('email') or '').strip().lower() == expected:
        limits = data.get('usageLimits') or {}
        result['plan'] = auth.get('label') or auth.get('type')
        credits = credits_from(limits)
        if credits:
            result['resetCredits'] = credits
        usage = usage_from(provider, limits)
    for entry in hub:
        if entry.get('driver') != config['driver'] or (entry.get('email') or '').strip().lower() != expected:
            continue
        limits = entry.get('usageLimits') or {}
        remote = usage_from(provider, limits)
        # A cached hub can outlive the login. Only a current reading may stand in for it.
        if remote and result.get('staleReason') == 'signedOut' and time.time() - epoch(remote['updatedAt']) > 900:
            continue
        if newer(remote, usage):
            usage = dict(remote, source='hub')
            # A newer reading must not carry an older source's credit balance.
            result.pop('resetCredits', None)
            credits = credits_from(limits)
            if credits:
                result['resetCredits'] = credits
        elif not remote and 'staleReason' not in result and hub_reason(limits):
            result['staleReason'] = hub_reason(limits)
    if usage:
        result['usage'] = usage
    return result


def claude_homes(settings):
    """Every Claude home T3 knows about, including proxy accounts, so ComputAI counts all of them."""
    homes = []
    for config in settings.get('providerInstances', {}).values():
        home = config.get('config', {}).get('homePath')
        if config.get('driver') == 'claudeAgent' and home and Path(home, 'projects').is_dir() and home not in homes:
            homes.append(home)
    return homes


def computai(settings, *args):
    env = dict(os.environ, COMPUTAI_NO_UPDATE_CHECK='1')
    homes = claude_homes(settings)
    if homes:
        env['CLAUDE_CONFIG_DIR'] = ','.join(homes)
    out = subprocess.run([str(COMPUTAI), *args, '--json'], env=env, capture_output=True, timeout=180, check=True)
    return json.loads(out.stdout)


def spend(settings, now=None):
    """API-equivalent spend from ComputAI, refreshed every SPEND_EVERY seconds. None when ComputAI is absent."""
    now = time.time() if now is None else now
    try:
        cached = json.loads(SPEND_CACHE.read_text())
    except (OSError, ValueError):
        cached = None
    if cached and now - cached.get('checkedEpoch', 0) < SPEND_EVERY:
        return cached['spend']
    if not COMPUTAI.exists():
        return None
    try:
        month = computai(settings, '--summary', '--month')
        today = computai(settings, '--line')
        result = {'todayUSD': round(float(today['today_usd']), 2),
                  'monthUSD': round(float(month['total_cost_usd']), 2),
                  'devices': max(1, len(month.get('devices', []))),
                  'unpricedModels': len(month.get('unpriced_models', [])),
                  'updatedAt': dt.datetime.fromtimestamp(now, dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')}
        if 'sources' in month:
            result['usage'] = provider_usage(month['sources'])
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return cached['spend'] if cached else None
    SPEND_CACHE.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', dir=SPEND_CACHE.parent, delete=False) as tmp:
        json.dump({'checkedEpoch': now, 'spend': result}, tmp)
    os.replace(tmp.name, SPEND_CACHE)
    return result


def utc(epoch):
    return dt.datetime.fromtimestamp(epoch, dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')


def computai_state():
    """State of the running ComputAI dashboard (computai --web), or None when it is not running."""
    try:
        with urllib.request.urlopen(STATE_URL, timeout=3) as response:
            return json.load(response)
    except (OSError, ValueError):
        return None


def provider_usage(sources, daily=None):
    """Today, yesterday and month by provider, with token totals independent of prices."""
    month = {source['source']: source for source in sources}
    daily = daily or {}
    costs, tokens = daily.get('sources'), daily.get('tokens')
    count = len(daily.get('days', []))
    names = set(month) | set(costs or {}) | set(tokens or {})

    def on_day(series, providers, offset):
        if series is None or count < offset:
            return None
        index = count - offset
        values = [series.get(provider, []) for provider in providers]
        return sum(row[index] for row in values if index < len(row))

    def month_tokens(provider):
        if provider not in month:
            return 0
        row = month[provider]
        if 'totals' in row:  # CLI summary uses buckets; the dashboard supplies the total.
            return sum(row['totals'].get(key, 0) for key in
                       ('input', 'cache_read', 'cache_write_5m', 'cache_write_1h', 'output'))
        return row.get('tokens')

    def amount(providers, offset):
        usd = on_day(costs, providers, offset)
        return {'usd': round(usd, 2) if usd is not None else None, 'tokens': on_day(tokens, providers, offset)}

    rows = []
    groups = [('total', names), ('claude', {'claude'}), ('codex', {'codex'}), ('gemini', {'gemini'}),
              ('other', names - {'claude', 'codex', 'gemini'})]
    for label, providers in groups:
        monthly_tokens = [month_tokens(provider) for provider in providers]
        periods = {
            'today': amount(providers, 1),
            'yesterday': amount(providers, 2),
            'month': {'usd': round(sum(month.get(provider, {}).get('cost_usd') or 0 for provider in providers), 2),
                      'tokens': None if None in monthly_tokens else sum(monthly_tokens)},
        }
        if label not in ('gemini', 'other') or any(value for period in periods.values() for value in period.values()):
            rows.append({'provider': label, **periods})
    return rows


def ledger(state):
    """Trim the dashboard state to what the widgets draw. Machine and device names only; no projects."""
    daily = state.get('daily') or {}
    series = daily.get('sources') or {}
    token_series = daily.get('tokens')
    labels = daily.get('days', [])
    providers = ('claude', 'codex', 'gemini')
    def spend_on(values, index):
        return values[index] if index < len(values) else 0

    days = [{'day': labels[i][5:].replace('-', '/'),
             **{provider: round(spend_on(series.get(provider, []), i), 2) for provider in providers},
             'other': round(sum(spend_on(values, i) for provider, values in series.items() if provider not in providers), 2)}
            for i in range(max(0, len(labels) - 14), len(labels))]
    token_days = None
    if token_series is not None:
        other = token_series.keys() - providers
        token_days = [
            {'day': day['day'], **{provider: spend_on(token_series.get(provider, []), i) for provider in providers},
             'other': sum(spend_on(token_series[provider], i) for provider in other)}
            for i, day in enumerate(days, start=len(labels) - len(days))
        ]
    yesterday = (sum(spend_on(values, len(labels) - 2) for values in series.values())
                 if len(labels) > 1 else None)
    projected = (state.get('forecast') or {}).get('subscription_value_projected') or {}
    machines = []
    for m in state.get('machines', []):
        memory = m.get('mem_total')
        machines.append({'name': m['machine'], 'online': not m.get('stale'),
                         'cpu': round(m.get('cpu_pct') or 0),
                         'gpu': round(m['gpu_util']) if m.get('gpus') and m.get('gpu_util') is not None else None,
                         'memory': round(100 * m.get('mem_used', 0) / memory) if memory else None,
                         'watts': round(m['power_w']) if m.get('power_w') is not None else None})
    return {'updatedAt': utc(state.get('time', time.time())),
            'todayUSD': round(state.get('today_usd') or 0, 2),
            'yesterdayUSD': round(yesterday, 2) if yesterday is not None else None,
            'monthUSD': round(state.get('total_cost_usd') or 0, 2),
            'projectedUSD': round(sum(projected.values()), 2) if projected else None,
            'sources': [{'provider': s['source'], 'usd': round(s.get('cost_usd') or 0, 2)} for s in state.get('sources', [])],
            'usage': provider_usage(state.get('sources', []), daily),
            'devices': sorted(({'name': d['name'], 'usd': round(d.get('cost_usd') or 0, 2), 'stale': bool(d.get('stale'))}
                               for d in state.get('devices', [])), key=lambda d: -d['usd']),
            'machines': machines, 'days': days, 'tokenDays': token_days,
            'unpricedModels': len(state.get('unpriced_models') or []),
            'skyFast': gateway_usage(state.get('gateway'), state.get('time', time.time()), 'sky-fast'),
            'skyQuality': gateway_usage(state.get('gateway'), state.get('time', time.time()), 'sky-quality'),
            'upstream': upstream(state.get('gateway'))}


def gateway_usage(gateway, now, alias='sky-fast'):
    """Publish a rolling usage estimate separately from live gateway attempts."""
    fast = ((gateway or {}).get('aliases7') or {}).get(alias)
    if not isinstance(fast, dict):
        return None
    def counts(row, fields):
        if not isinstance(row, dict) or not all(type(row.get(k)) is int and 0 <= row[k] < 2**60 for k in fields):
            return None
        return {k: row[k] for k in fields}
    window = fast.get('window_start')
    if type(window) is not int or window != (int(now) // 600 - 7 * 24 * 6 + 1) * 600:
        return None  # Never label a legacy daily snapshot as a 7-day total.
    def coverage(since):
        if type(since) is int and window < since <= now + 60:
            return time.strftime('%m/%d %H:%M', time.localtime(since))
        return None
    usage = counts(fast, ('ok', 'failed', 'fresh', 'engines'))
    if not usage:
        return None
    usage['days'] = 7
    usage['partial'] = bool(fast.get('partial') or fast['fresh'] < fast['engines'])
    usage['callsStart'] = coverage(fast.get('calls_since'))
    meter = fast.get('meter') or {}
    status = counts(meter, ('fresh', 'since'))
    if not status or not status['fresh'] or status['since'] > now + 60:
        return usage
    source = meter.get('rolling7')
    amount = counts(source, ('input', 'cached', 'output'))
    if not amount or amount['cached'] > amount['input']:
        return usage
    if counts(source, ('metered',)):
        amount['metered'] = source['metered']
        if counts(meter, ('history_metered',)) and meter['history_metered'] <= source['metered']:
            amount['history'] = meter['history_metered']
    usd = source.get('usd')
    amount['usd'] = usd if type(usd) in (int, float) and 0 <= usd < 1e15 else None
    amount['start'] = coverage(status['since'])
    amount['gap'] = bool(meter.get('gap') or status['fresh'] < usage['engines'])
    usage['meter'] = amount
    return usage


def upstream(gateway):
    """Use task outcomes when available. Keep HTTP counts for older dashboards."""
    if not gateway:
        return None
    recent = gateway.get('recent') or {}
    native = gateway.get('native') or {}
    day = gateway.get('day') or {}
    tasks = gateway.get('tasks') or {}
    summary = tasks.get('day') or {}
    outcomes = None
    if tasks:
        outcomes = {k: summary.get(k, 0) for k in ('first', 'recovered', 'failed')}
        outcomes['hours'] = [{k: h.get(k, 0) for k in ('recovered', 'failed')} for h in (tasks.get('hours') or [])[-24:]]
        outcomes['sources'] = [{'name': g['name'], 'failed': g['failed'], 'total': g['total']}
                               for g in (tasks.get('groups') or []) if g.get('total')][:2]
    return {'state': tasks.get('state') or gateway.get('state', 'idle'), 'tasks': outcomes,
            'partial': bool(tasks.get('partial') or gateway.get('partial')),
            'directOK': native.get('ok'), 'directRuns': native.get('runs') if gateway.get('fleet') else None,
            'client': day.get('client'), 'probes': day.get('probes'),
            'successPercent': recent.get('success_pct'),
            'overloaded': recent.get('overloaded', 0), 'limited': recent.get('limited', 0),
            'refused': recent.get('refused', 0), 'busy': gateway.get('busy', 5),
            'hours': [{'overloaded': h.get('overloaded', 0), 'limited': h.get('limited', 0), 'refused': h.get('refused', 0)}
                      for h in (gateway.get('hours') or [])[-24:]],
            'models': [{'model': m.get('model') or m.get('provider', ''), 'overloaded': m.get('overloaded', 0),
                        'limited': m.get('limited', 0)} for m in (gateway.get('models') or [])[:3]]}


def pace(accounts, now=None):
    """How fast every T3 account burns each window, as a straight line from the window start.
    Times are clock times, because the snapshot is drawn some minutes after it is written. runsOutAt is set only
    when the window would run out before it resets. forecast is False when that cannot be told: the window has
    barely started, or T3 did not say how long it is or when it resets. A window with 0% left needs no forecast."""
    now = time.time() if now is None else now
    result = []
    for account in accounts:
        usage = account.get('usage')
        if not usage:
            continue
        windows = []
        for row in usage['usageRows']:
            rate = row['window']
            used, minutes = rate['usedPercent'], rate.get('windowMinutes')
            resets_in = epoch(rate['resetsAt']) - now if rate.get('resetsAt') else None
            if resets_in is not None and resets_in <= 0:
                continue   # reset since it was read; the old percentage no longer says anything
            timed = bool(minutes) and resets_in is not None
            runs_out, forecast = None, used >= 100 or (used <= 0 and timed)
            if not forecast and timed:
                length = minutes * 60
                # Measured when the quota was read: an old percentage must not push the projection later every time.
                read = min(now, epoch(usage['updatedAt']))
                elapsed = max(0.0, length - (resets_in + now - read))
                if elapsed >= length * 0.05:   # earlier than this is too early to project
                    forecast = True
                    eta = (100 - used) * elapsed / used
                    runs_out = utc(read + eta) if read + eta < now + resets_in else None
            windows.append({'title': row['title'], 'percentLeft': max(0, 100 - used), 'windowMinutes': minutes,
                            'resetsAt': rate.get('resetsAt'), 'runsOutAt': runs_out, 'forecast': forecast})
        if windows:
            result.append({'id': account['id'], 'provider': account['provider'], 'name': account['label'].split('@')[0],
                           'plan': (account.get('plan') or '').replace(' Subscription', ''),
                           'updatedAt': usage['updatedAt'], 'windows': windows})
    return result


def spend_from(ledger):
    return {'todayUSD': ledger['todayUSD'], 'monthUSD': ledger['monthUSD'], 'devices': max(1, len(ledger['devices'])),
            'unpricedModels': ledger['unpricedModels'], 'updatedAt': ledger['updatedAt'], 'usage': ledger['usage']}


def epoch(value):
    return dt.datetime.fromisoformat(value.replace('Z', '+00:00')).timestamp()


def should_nudge(accounts, now=None):
    """True when T3 has stopped refreshing quotas and we have not asked it to recently.
    T3 only refreshes while one of its windows reports activity, and that report can stop after sleep."""
    now = time.time() if now is None else now
    # An account with a known reason (turned off, signed out here, usage access off) is not something a refresh can fix.
    fixable = [a for a in accounts if not a.get('staleReason')]
    if accounts and not fixable:
        return False
    # No quota at all means every T3 check failed (or never ran); nothing else would retry, so that is stale too.
    # A failed account keeps its last good quota, so its old updatedAt counts here.
    checked = [epoch(a['usage']['updatedAt']) for a in fixable if a.get('usage')] or [0]
    if now - min(checked) <= NUDGE_AFTER:
        return False
    try:
        last = json.loads(NUDGE_STATE.read_text()).get('attemptedEpoch', 0)
    except (OSError, ValueError, AttributeError):
        last = 0
    return now - last > NUDGE_EVERY


def record_nudge(now, result):
    NUDGE_STATE.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', dir=NUDGE_STATE.parent, delete=False) as tmp:
        json.dump({'attemptedEpoch': now, 'result': result}, tmp)
    os.replace(tmp.name, NUDGE_STATE)


def keep_last_good(accounts):
    """Retain quotas through transient failures, but never restore a signed-out session."""
    try:
        saved = json.loads(LAST_GOOD.read_text())
    except (OSError, ValueError):
        saved = {}
    result = []
    for account in accounts:
        previous = saved.get(account['id']) or {}
        if account.get('staleReason') == 'signedOut':
            # No previous plan, credits or quota should return if the next check also fails.
            # A matching hub reading, if present, is already on this account.
            saved.pop(account['id'], None)
        elif account.get('usage'):
            # A hub reports a generic plan name or none; keep the one T3 last saw.
            if not account.get('plan') and previous.get('plan'):
                account = dict(account, plan=previous['plan'])
            saved[account['id']] = {key: value for key, value in account.items() if key != 'staleReason'}
        elif previous and account.get('staleReason') != 'verifyAccount':
            reason = account.get('staleReason')
            # cached: these numbers are from before the reason, unlike a hub's reading that comes with one
            account = dict(previous, staleReason=reason, cached=True) if reason else previous
        result.append(account)
    LAST_GOOD.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', dir=LAST_GOOD.parent, delete=False) as tmp:
        json.dump(saved, tmp)
    os.chmod(tmp.name, 0o600)
    os.replace(tmp.name, LAST_GOOD)
    return result


def nudge(accounts, now=None):
    """Refresh T3 in a detached process so the snapshot is not held up; the next snapshot reads the result."""
    now = time.time() if now is None else now
    if not T3.is_file() or not os.access(T3, os.X_OK) or not should_nudge(accounts, now):
        return
    record_nudge(now, 'started')
    subprocess.Popen([sys.executable, str(Path(__file__).resolve()), '--refresh-t3'], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def t3(*args):
    return subprocess.run([str(T3), *args], capture_output=True, text=True, timeout=30, check=True).stdout


def ws_call(port, token, tag, payload, timeout=60, stream_event=None):
    """Read an RPC exit tag, or the first matching event from a stream."""
    # Newer T3 servers answer 426 unless the client names orchestration protocol 2 in the query.
    with socket.create_connection(('127.0.0.1', port), timeout=timeout) as sock:
        key = base64.b64encode(os.urandom(16)).decode()
        sock.sendall(('GET /ws?orchestrationProtocol=2 HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
                      'Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\nAuthorization: Bearer %s\r\n\r\n'
                      % (port, key, token)).encode())
        head = b''
        while b'\r\n\r\n' not in head:
            chunk = sock.recv(1)
            if not chunk:
                raise ConnectionError('T3 closed the connection')
            head += chunk
        if b' 101 ' not in head.split(b'\r\n', 1)[0]:
            raise ConnectionError(head.split(b'\r\n', 1)[0].decode(errors='replace'))

        def read(n):
            data = b''
            while len(data) < n:
                chunk = sock.recv(n - len(data))
                if not chunk:
                    raise ConnectionError('T3 closed the connection')
                data += chunk
            return data

        def send(message):
            body = json.dumps(message).encode()
            mask = os.urandom(4)
            size = bytes([0x80 | len(body)]) if len(body) < 126 else bytes([0x80 | 126]) + len(body).to_bytes(2, 'big')
            sock.sendall(bytes([0x81]) + size + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(body)))

        send({'_tag': 'Request', 'id': '1', 'tag': tag, 'payload': payload, 'headers': []})
        while True:
            first, second = read(2)
            n = second & 127
            if n == 126:
                n = int.from_bytes(read(2), 'big')
            elif n == 127:
                n = int.from_bytes(read(8), 'big')
            data = read(n)
            if first & 15 == 8:
                raise ConnectionError('T3 closed the connection')
            if first & 15 != 1:
                continue
            packet = json.loads(data)
            for message in packet if isinstance(packet, list) else [packet]:
                if message.get('_tag') == 'Ping':
                    send({'_tag': 'Pong'})
                elif message.get('requestId') == '1':
                    if message.get('_tag') == 'Exit':
                        if stream_event:
                            raise ConnectionError('T3 ended the usage stream')
                        return message['exit']['_tag']
                    if stream_event and message.get('_tag') == 'Chunk':
                        send({'_tag': 'Ack', 'requestId': '1'})
                        for value in message.get('values', []):
                            if value.get('type') == stream_event:
                                return value['payload']


def t3_ports():
    """Ports T3 may be serving on: the one in server-runtime.json first, then whatever the T3 Code app listens on.
    The runtime file is not rewritten when the desktop app restarts its server, so it can name a dead port."""
    ports = []
    try:
        ports.append(int(json.loads(T3_RUNTIME.read_text())['port']))
    except (OSError, ValueError, KeyError, TypeError):
        pass
    try:
        listing = subprocess.run(['/usr/sbin/lsof', '-nP', '-iTCP@127.0.0.1', '-sTCP:LISTEN', '-Fcn'],
                                 capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        listing = ''
    command = ''
    for line in listing.splitlines():
        if line.startswith('c'):
            command = line[1:]
        elif line.startswith('n') and command.startswith('T3') and ':' in line:
            port = line.rsplit(':', 1)[1]
            if port.isdigit() and int(port) not in ports:
                ports.append(int(port))
    return ports


def refresh_t3():
    """Ask the running T3 server to refresh every provider, with a short-lived token revoked right after."""
    ports = t3_ports()
    if not ports:
        raise ConnectionRefusedError('T3 is not listening')
    issued = json.loads(t3('auth', 'session', 'issue', '--json', '--ttl', '5m', '--label', 'T3 quota widget refresh'))
    try:
        for port in ports[:-1]:
            try:
                return ws_call(port, issued['token'], 'server.refreshProviders', {})
            except (ConnectionError, socket.timeout):
                continue
        return ws_call(ports[-1], issued['token'], 'server.refreshProviders', {})
    finally:
        t3('auth', 'session', 'revoke', issued['sessionId'])


def t3_usage_sources():
    ports = t3_ports()
    if not ports:
        raise ConnectionRefusedError('T3 is not listening')
    issued = json.loads(t3('auth', 'session', 'issue', '--json', '--ttl', '5m',
                           '--scope', 'orchestration:read', '--label', 'T3 Widget quota read'))
    try:
        for port in ports[:-1]:
            try:
                return ws_call(port, issued['token'], 'subscribeServerConfig', {'usageLimitSources': True},
                               timeout=4, stream_event='usageLimitSourcesUpdated')['sources']
            except (OSError, ValueError):
                continue
        return ws_call(ports[-1], issued['token'], 'subscribeServerConfig', {'usageLimitSources': True},
                       timeout=4, stream_event='usageLimitSourcesUpdated')['sources']
    finally:
        t3('auth', 'session', 'revoke', issued['sessionId'])


def hub_accounts(settings, now=None):
    """Quota of every account the enabled usage hubs (CLI Proxy) read, at most every HUB_TTL seconds.
    Only ids, emails, plans and quota windows are kept. When T3 cannot be reached, the last read is reused;
    its checkedAt still shows how old it is."""
    if not any(source.get('enabled') for source in (settings.get('usageLimitSources') or {}).values()):
        return []
    now = time.time() if now is None else now
    try:
        cached = json.loads(HUB_CACHE.read_text())
    except (OSError, ValueError):
        cached = None
    if cached and 0 <= now - cached.get('checkedEpoch', 0) < HUB_TTL:
        return cached['accounts']
    try:
        sources = t3_usage_sources()
        accounts = []
        for source in sources:
            for entry in source.get('accounts') or []:
                limits = entry.get('usageLimits') or {}
                kept = {key: limits[key] for key in ('checkedAt', 'windows', 'unavailable', 'needsUsageAccess') if key in limits}
                credits = limits.get('resetCredits')
                if isinstance(credits, dict):
                    kept['resetCredits'] = {key: credits[key] for key in ('availableCount', 'nextExpiresAt') if key in credits}
                accounts.append({'hub': source.get('id'), 'id': entry.get('id'), 'driver': entry.get('driver'),
                                 'email': entry.get('email'), 'plan': entry.get('plan'), 'usageLimits': kept})
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.SubprocessError):
        return cached['accounts'] if cached else []
    HUB_CACHE.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', dir=HUB_CACHE.parent, delete=False) as tmp:
        json.dump({'checkedEpoch': now, 'accounts': accounts}, tmp)
    os.chmod(tmp.name, 0o600)
    os.replace(tmp.name, HUB_CACHE)
    return accounts


def agy_account(settings, email, hub=(), *, require_email=False):
    """The pinned Antigravity account: from T3's own Antigravity provider when it has usage access,
    otherwise from a usage hub that holds the same Google account, whichever checked last."""
    expected = email.strip().lower()
    pin = 'agy/t3:' + hashlib.sha256(expected.encode()).hexdigest()
    result = {'id': pin, 'provider': 'agy', 'label': email}
    on = off = False
    usage = None
    for source, config in (settings.get('providerInstances') or {}).items():
        if config.get('driver') != 'antigravity' or (config.get('displayName') or '').strip().lower() != expected:
            continue
        if not config.get('enabled'):
            off = True
            continue
        on = True
        try:
            data = json.loads((CACHE / (source + '.json')).read_text())
            if data.get('driver', 'antigravity') != 'antigravity' or data.get('instanceId', source) != source:
                continue
            limits = data.get('usageLimits') or {}
            # Without a profile login, T3 may use the same default CLI account for both providers.
            actual = ((data.get('auth') or {}).get('email') or '').strip().lower()
            if (actual or require_email) and actual != expected:
                result['staleReason'] = 'verifyAccount'
                continue
        except (OSError, ValueError, AttributeError):
            continue
        if limits.get('needsUsageAccess'):
            result['staleReason'] = 'usageAccess'
            continue  # The native rows predate access loss. A matching hub may still have a reading.
        try:
            native = usage_from('agy', limits, AGY_WINDOWS)
        except (KeyError, ValueError, TypeError):
            native = None
        if newer(native, usage):
            usage = native
    if off and not on:
        result['staleReason'] = 'turnedOff'
        return result
    for entry in hub:
        if entry.get('driver') != 'antigravity':
            continue
        if not ((entry.get('email') or '').lower() == expected if entry.get('email') else
                (entry.get('id') or '').lower() == 'antigravity-%s.json' % expected):
            continue
        try:
            remote = usage_from('agy', entry.get('usageLimits') or {}, AGY_WINDOWS)
        except (KeyError, ValueError, TypeError):
            continue
        if newer(remote, usage):
            usage = dict(remote, source='hub')
    if usage:
        result['usage'] = usage
        if result.get('staleReason') == 'verifyAccount':
            del result['staleReason']
    return result


def agy_accounts(settings, hub=()):
    try:
        config = json.loads(AGY_ACCOUNT.read_text())
        first = config['email'].strip()
    except (OSError, ValueError, KeyError, AttributeError, TypeError):
        return []
    if not first:
        return []
    accounts = [agy_account(settings, first, hub)]
    second = config.get('secondEmail')
    if isinstance(second, str) and second.strip() and second.strip().lower() != first.lower():
        accounts.append(agy_account(settings, second.strip(), require_email=True))
    return accounts


def build_snapshot(settings):
    accounts = []
    hub = hub_accounts(settings)
    for source in SOURCES:
        try:
            accounts.append(account(source, settings, hub))
        except (OSError, ValueError, KeyError, TypeError):
            config = settings.get('providerInstances', {}).get(source, {})
            expected = config.get('displayName', source)
            provider = 'codex' if source.startswith('codex') else 'claude'
            accounts.append({'id': provider + '/t3:' + hashlib.sha256((source + ':' + expected.strip().lower()).encode()).hexdigest(), 'provider': provider, 'label': expected})
    accounts.extend(agy_accounts(settings, hub))
    try:
        accounts = keep_last_good(accounts)
    except (OSError, TypeError, KeyError):
        pass
    try:
        nudge(accounts)
    except (OSError, ValueError, KeyError, TypeError):
        pass
    state = computai_state()
    details = ledger(state) if state else None
    return {'accounts': accounts, 'pace': pace(accounts), 'spend': spend_from(details) if details else spend(settings), 'computai': details, 'entries': [], 'enabledProviders': ['claude', 'codex'], 'usageBarsShowUsed': False, 'generatedAt': dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')}


if __name__ == '__main__' and '--refresh-t3' in sys.argv:
    try:
        result = refresh_t3()
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        result = type(error).__name__   # never the message: it could carry the token
    record_nudge(time.time(), result)
elif __name__ == '__main__':
    print(json.dumps(build_snapshot(json.loads(SETTINGS.read_text())), separators=(',', ':')))
