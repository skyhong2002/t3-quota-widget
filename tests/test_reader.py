import importlib.util, pathlib, tempfile, json, socket, threading, unittest
from unittest.mock import patch
spec = importlib.util.spec_from_file_location('reader', pathlib.Path(__file__).resolve().parents[1]/'scripts/reader.py')
r = importlib.util.module_from_spec(spec); spec.loader.exec_module(r)
class ReaderTest(unittest.TestCase):
    def test_second_gemini_card_requires_a_separate_verified_login(self):
        first, second = 'one@example.test', 'two@example.test'
        settings = {'providerInstances': {
            key: {'driver': 'antigravity', 'enabled': True, 'displayName': email}
            for key, email in [('b', second), ('a', first)]}}
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'CACHE', pathlib.Path(directory)), \
                patch.object(r, 'AGY_ACCOUNT', pathlib.Path(directory)/'pins.json'), \
                patch.object(r, 'LAST_GOOD', pathlib.Path(directory)/'last.json'):
            limits = {'checkedAt': '2026-12-10T00:00:00Z', 'windows': [{'id': 'gemini-weekly', 'usedPercent': 40}]}
            (r.CACHE/'a.json').write_text(json.dumps({'usageLimits': limits}))
            for extra in [{}, {'secondEmail': ' ONE@example.test '}, {'secondEmail': None}]:
                r.AGY_ACCOUNT.write_text(json.dumps({'email': first, **extra}))
                self.assertEqual([a['label'] for a in r.agy_accounts(settings)], [first])
            r.AGY_ACCOUNT.write_text(json.dumps({'email': first, 'secondEmail': second}))
            limits['windows'][0]['usedPercent'] = 15
            for email in [second.upper(), first, None]:
                (r.CACHE/'b.json').write_text(json.dumps({'driver': 'antigravity', 'instanceId': 'b',
                    'auth': {'email': email}, 'usageLimits': limits}))
                a, b = r.keep_last_good(r.agy_accounts(settings))
                self.assertEqual((a['label'], b['label']), (first, second))
                self.assertEqual(a['usage']['usageRows'][0]['percentLeft'], 60)
                if email == second.upper():
                    self.assertEqual(b['usage']['usageRows'][0]['percentLeft'], 85)
                else:
                    self.assertNotIn('usage', b)
                    self.assertEqual(b['staleReason'], 'verifyAccount')

    def test_agy_card_only_reads_the_pinned_accounts_gemini_windows(self):
        email = 'pinned@example.test'
        limits = {'checkedAt': '2026-11-21T00:00:00Z', 'windows': [
            {'id': '3p-5h', 'usedPercent': 87},
            {'id': 'gemini-weekly', 'usedPercent': 12},
            {'id': 'gemini-5h', 'usedPercent': 30, 'windowDurationMins': 300,
             'resetsAt': '2026-11-21T05:00:00.000Z'},
            {'id': 'gemini-argon-wtu-weekly', 'usedPercent': 15},
        ]}
        target = {'driver': 'antigravity', 'id': f'antigravity-{email}.json', 'usageLimits': limits}
        other = dict(target, id='antigravity-other@example.test.json')
        account = r.agy_account({}, email, [other, target])
        self.assertEqual((account['provider'], account['label']), ('agy', email))
        rows = account['usage']['usageRows']
        self.assertEqual([(row['title'], row['percentLeft']) for row in rows], [('Session', 70), ('Weekly', 88)])
        self.assertEqual(rows[0]['window']['resetsAt'], '2026-11-21T05:00:00Z')
        self.assertNotIn('usage', r.agy_account({}, email, [dict(target, email='other@example.test')]))

    def test_agy_prefers_the_newer_of_t3_and_the_hub_and_explains_missing_access(self):
        email = 'pinned@example.test'
        settings = {'providerInstances': {'pinned-antigravity': {'driver': 'antigravity', 'enabled': True, 'displayName': email}}}
        hub = [{'driver': 'antigravity', 'email': email, 'usageLimits': {
            'checkedAt': '2026-11-20T00:00:00Z', 'windows': [{'id': 'gemini-5h', 'usedPercent': 10}]}}]
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'CACHE', pathlib.Path(directory)):
            cache = r.CACHE / 'pinned-antigravity.json'
            cache.write_text(json.dumps({'usageLimits': {'checkedAt': '2026-12-10T00:00:00Z', 'windows': [], 'needsUsageAccess': True}}))
            account = r.agy_account(settings, email, hub)
            self.assertEqual((account['staleReason'], account['usage']['source']), ('usageAccess', 'hub'))
            cache.write_text(json.dumps({'usageLimits': {'checkedAt': '2026-12-10T00:00:00Z',
                                                         'windows': [{'id': 'gemini-weekly', 'usedPercent': 40}]}}))
            account = r.agy_account(settings, email, hub)
            self.assertNotIn('staleReason', account)
            self.assertNotIn('source', account['usage'])
            self.assertEqual(account['usage']['usageRows'][0]['percentLeft'], 60)

    def test_agy_rows_after_access_loss_do_not_replace_the_last_good_reading(self):
        email = 'pinned@example.test'
        settings = {'providerInstances': {'agy': {'driver': 'antigravity', 'enabled': True, 'displayName': email}}}
        limits = {'checkedAt': r.utc(1000), 'windows': [{'id': 'gemini-5h', 'usedPercent': 10}]}
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'CACHE', pathlib.Path(directory)), \
                patch.object(r, 'LAST_GOOD', pathlib.Path(directory) / 'last-good.json'):
            cache = r.CACHE / 'agy.json'
            cache.write_text(json.dumps({'usageLimits': limits}))
            good = r.keep_last_good([r.agy_account(settings, email)])[0]
            cache.write_text(json.dumps({'usageLimits': dict(limits, checkedAt=r.utc(1060), needsUsageAccess=True)}))
            blocked = r.agy_account(settings, email)
            self.assertNotIn('usage', blocked)
            self.assertEqual(r.keep_last_good([blocked]), [dict(good, staleReason='usageAccess', cached=True)])
            hub = [{'driver': 'antigravity', 'email': email, 'usageLimits': dict(limits, checkedAt=r.utc(1030))}]
            current = r.keep_last_good([r.agy_account(settings, email, hub)])[0]
            self.assertEqual(current['usage']['source'], 'hub')
            self.assertNotIn('cached', current)

    def test_signed_out_account_is_filled_in_by_a_hub_that_still_reads_it(self):
        config = {'providerInstances': {'claude-work': {'driver': 'claudeAgent', 'displayName': 'Me@Example.test', 'enabled': True}}}
        windows = [{'id': 'seven_day', 'label': 'Weekly', 'usedPercent': 47, 'resetsAt': '2026-12-14T00:00:00Z'}]
        hub = [{'driver': 'codex', 'email': 'me@example.test', 'usageLimits': {'checkedAt': '2026-12-10T00:00:00Z', 'windows': windows}},
               {'driver': 'claudeAgent', 'email': 'me@example.test', 'usageLimits': {'checkedAt': '2026-12-10T00:00:00Z', 'windows': windows}}]
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'CACHE', pathlib.Path(directory)):
            cache = r.CACHE / 'claude-work.json'
            cache.write_text(json.dumps({'driver': 'claudeAgent', 'status': 'error', 'auth': {'status': 'unauthenticated'}}))
            with patch.object(r.time, 'time', return_value=r.epoch('2026-12-10T00:15:00Z')):
                account = r.account('claude-work', config, hub)
            with patch.object(r.time, 'time', return_value=r.epoch('2026-12-10T00:15:01Z')):
                self.assertNotIn('usage', r.account('claude-work', config, hub))
            self.assertEqual(account['staleReason'], 'signedOut')
            self.assertEqual((account['usage']['source'], account['usage']['updatedAt']), ('hub', '2026-12-10T00:00:00Z'))
            self.assertEqual(account['usage']['usageRows'][0]['percentLeft'], 53)
            self.assertNotIn('usage', r.account('claude-work', config, hub[:1]), 'only the same driver counts')
            limited = [dict(hub[1], usageLimits={'checkedAt': '2026-12-10T00:00:00Z', 'windows': [],
                                                 'unavailable': {'reason': 'probeFailed', 'message': 'refused (HTTP 429).'}})]
            self.assertEqual(r.account('claude-work', config, limited)['staleReason'], 'signedOut', 'the local cause comes first')
            # A fresher local check wins over an older hub read; an older local one does not.
            cache.write_text(json.dumps({'driver': 'claudeAgent', 'auth': {'email': 'me@example.test', 'label': 'Max'},
                                         'usageLimits': {'checkedAt': '2026-12-11T00:00:00Z', 'windows': windows}}))
            self.assertNotIn('source', r.account('claude-work', config, hub)['usage'])
            cache.write_text(json.dumps({'driver': 'claudeAgent', 'auth': {'email': 'me@example.test', 'label': 'Max'},
                                         'usageLimits': {'checkedAt': '2026-12-01T00:00:00Z', 'windows': windows}}))
            account = r.account('claude-work', config, hub)
            self.assertEqual((account['plan'], account['usage']['source']), ('Max', 'hub'))
            self.assertNotIn('staleReason', account)
            self.assertEqual(r.account('claude-work', config, limited)['staleReason'], 'rateLimited')

    def test_reset_credits_distinguish_zero_from_an_unreported_balance(self):
        email = 'sample@example.test'
        config = {'providerInstances': {'sample': {'driver': 'codex', 'displayName': email, 'enabled': True}}}
        limits = {'checkedAt': r.utc(1000), 'windows': [{'id': 'weekly', 'label': 'Weekly', 'usedPercent': 40}]}
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'CACHE', pathlib.Path(directory)):
            (r.CACHE / 'sample.json').write_text(json.dumps({
                'driver': 'codex', 'auth': {'email': email},
                'usageLimits': dict(limits, resetCredits={'availableCount': 2})}))
            hub = {'driver': 'codex', 'email': email, 'usageLimits': dict(limits, checkedAt=r.utc(1000 + r.NUDGE_AFTER + 1))}
            self.assertNotIn('resetCredits', r.account('sample', config, [hub]))
            hub['usageLimits']['resetCredits'] = {'availableCount': 0}
            self.assertEqual(r.account('sample', config, [hub])['resetCredits'], {'availableCount': 0})

    def test_sign_out_drops_cached_quota_plan_and_credits_until_a_new_reading(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'CACHE', pathlib.Path(directory)), \
                patch.object(r, 'LAST_GOOD', pathlib.Path(directory)/'last-good.json'):
            config = {'providerInstances': {'work': {'driver': 'claudeAgent', 'displayName': 'me@example.test', 'enabled': True}}}
            auth = {'email': 'me@example.test', 'label': 'Ultra'}
            limits = {'checkedAt': r.utc(1000), 'resetCredits': {'availableCount': 1},
                      'windows': [{'id': 'week', 'label': 'Weekly', 'usedPercent': 76}]}
            cache = r.CACHE/'work.json'
            def read():
                return r.keep_last_good([r.account('work', config)])[0]
            cache.write_text(json.dumps({'driver': 'claudeAgent', 'auth': auth, 'usageLimits': limits}))
            good = read()
            self.assertEqual(good['usage']['usageRows'][0]['percentLeft'], 24)
            cache.write_text(json.dumps({'driver': 'claudeAgent', 'auth': dict(auth, status='unauthenticated'), 'usageLimits': limits}))
            signed_out = read()
            self.assertEqual(signed_out, {**{key: good[key] for key in ('id', 'provider', 'label')}, 'staleReason': 'signedOut'})
            self.assertEqual(r.pace([signed_out]), [])
            self.assertNotIn(good['id'], json.loads(r.LAST_GOOD.read_text()))
            cache.unlink()
            self.assertNotIn('usage', read())
            cache.write_text(json.dumps({'driver': 'claudeAgent', 'auth': auth, 'usageLimits': limits}))
            self.assertEqual(read(), good)

    def test_hub_is_read_at_most_every_ttl_and_reused_when_t3_is_down(self):
        settings = {'usageLimitSources': {'hub': {'enabled': True}}}
        sources = [{'id': 'hub', 'accounts': [{'id': 'claude-x.json', 'driver': 'claudeAgent', 'email': 'me@example.test',
                                               'plan': 'Claude', 'models': ['m'], 'usageLimits': {
                    'checkedAt': '2026-12-10T00:00:00Z', 'windows': [],
                    'resetCredits': {'availableCount': 1, 'nextCreditId': 'secret-ish'}}}]}]
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'HUB_CACHE', pathlib.Path(directory)/'hub.json'):
            self.assertEqual(r.hub_accounts({}, now=1000), [])
            with patch.object(r, 't3_usage_sources', return_value=sources) as read:
                first = r.hub_accounts(settings, now=1000)
                r.hub_accounts(settings, now=1000 + r.HUB_TTL - 1)
                self.assertEqual(read.call_count, 1)
            self.assertEqual(first[0]['email'], 'me@example.test')
            self.assertNotIn('models', first[0])
            self.assertEqual(first[0]['usageLimits']['resetCredits'], {'availableCount': 1})
            self.assertEqual(r.HUB_CACHE.stat().st_mode & 0o777, 0o600)
            with patch.object(r, 't3_usage_sources', side_effect=ConnectionRefusedError()):
                self.assertEqual(r.hub_accounts(settings, now=1000 + r.HUB_TTL), first)

    def test_identity_gate_and_reset_metadata(self):
        with tempfile.TemporaryDirectory() as directory:
            old = r.CACHE; r.CACHE = pathlib.Path(directory)
            try:
                config={'providerInstances':{'codex':{'driver':'codex','displayName':'demo@example.test','enabled':True}}}
                cache={'driver':'codex','auth':{'email':'demo@example.test','label':'Demo Plan'},'usageLimits':{'checkedAt':'2026-01-01T00:00:00Z','windows':[{'id':'weekly','label':'Weekly','usedPercent':20,'resetsAt':'2026-01-02T00:00:00Z'}],'resetCredits':{'availableCount':2,'nextExpiresAt':'2026-01-03T00:00:00Z'}}}
                path=r.CACHE/'codex.json'; path.write_text(json.dumps(cache))
                a=r.account('codex',config); self.assertEqual(a['plan'],'Demo Plan'); self.assertEqual(a['resetCredits']['availableCount'],2); self.assertEqual(a['usage']['usageRows'][0]['percentLeft'],80)
                cache['auth']['email']='wrong@example.test';path.write_text(json.dumps(cache));a=r.account('codex',config)
                for key in ('usage','plan','resetCredits'): self.assertNotIn(key,a)
            finally: r.CACHE=old
    def test_spend_from_computai_is_cached_and_survives_failures(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory); old = (r.COMPUTAI, r.SPEND_CACHE)
            fake = root/'computai'
            fake.write_text('#!/bin/sh\nprintf "%s" "$CLAUDE_CONFIG_DIR" > "$(dirname "$0")/homes"\ncase "$1" in --line) echo \'{"today_usd": 12.345}\';; *) echo \'{"total_cost_usd": 400.5, "devices": [{}, {}], "unpriced_models": ["x"]}\';; esac\n')
            fake.chmod(0o755); (root/'claude-a/projects').mkdir(parents=True)
            r.COMPUTAI, r.SPEND_CACHE = fake, root/'spend.json'
            try:
                settings = {'providerInstances': {'a': {'driver': 'claudeAgent', 'config': {'homePath': str(root/'claude-a')}},
                                                  'b': {'driver': 'claudeAgent', 'config': {'homePath': str(root/'missing')}}}}
                s = r.spend(settings, now=1000)
                self.assertEqual((s['todayUSD'], s['monthUSD'], s['devices'], s['unpricedModels']), (12.35, 400.5, 2, 1))
                self.assertEqual((root/'homes').read_text(), str(root/'claude-a'))
                fake.write_text('#!/bin/sh\nexit 1\n')
                self.assertEqual(r.spend(settings, now=1100)['monthUSD'], 400.5)
                self.assertEqual(r.spend(settings, now=2000)['monthUSD'], 400.5)
            finally: r.COMPUTAI, r.SPEND_CACHE = old
    def test_ledger_keeps_widget_fields_and_no_projects(self):
        state = {'time': 1791099277, 'today_usd': 10.004, 'total_cost_usd': 100.5, 'unpriced_models': [],
                 'daily': {'days': ['2026-10-03', '2026-10-04'], 'sources': {'claude': [1, 2], 'codex': [3]}},
                 'forecast': {'subscription_value_projected': {'claude': 10, 'codex': 20}},
                 'sources': [{'source': 'claude', 'cost_usd': 40}],
                 'devices': [{'name': 'mini', 'cost_usd': 5, 'stale': False}, {'name': 'mbp', 'cost_usd': 50, 'stale': False}],
                 'machines': [{'machine': 'gpu-box', 'stale': False, 'cpu_pct': 12.4, 'gpu_util': 50.0, 'gpus': [{}], 'mem_used': 4, 'mem_total': 16, 'power_w': 99.6},
                              {'machine': 'nas', 'stale': True, 'cpu_pct': None, 'gpu_util': 0.0, 'gpus': [], 'mem_total': 0, 'power_w': None}],
                 'timeline': {'rows': [{'label': 'secret-project@mbp'}]}}
        l = r.ledger(state)
        self.assertEqual((l['yesterdayUSD'], l['projectedUSD'], l['days'][-1]), (4, 30, {'day': '10/04', 'claude': 2, 'codex': 0, 'gemini': 0, 'other': 0}))
        self.assertEqual([d['name'] for d in l['devices']], ['mbp', 'mini'])
        self.assertEqual(l['machines'][0], {'name': 'gpu-box', 'online': True, 'cpu': 12, 'gpu': 50, 'memory': 25, 'watts': 100})
        self.assertEqual(l['machines'][1], {'name': 'nas', 'online': False, 'cpu': 0, 'gpu': None, 'memory': None, 'watts': None})
        self.assertNotIn('secret-project', json.dumps(l))
    def test_ledger_trims_gateway_health(self):
        self.assertIsNone(r.ledger({})['upstream'])
        hours = [{'hour': i, 'requests': 9, 'ok': 8, 'overloaded': i, 'limited': 0, 'refused': 1, 'errors': 2} for i in range(30)]
        gateway = {'state': 'limited', 'level': 'fail', 'busy': 5, 'hours': hours, 'sources': [{'machine': 'gw-host', 'age': 3}],
                   'recent': {'requests': 50, 'ok': 45, 'overloaded': 7, 'limited': 2, 'refused': 1, 'errors': 0, 'success_pct': 90.0},
                   'models': [{'provider': 'codex', 'model': f'm{i}', 'overloaded': i, 'limited': 1, 'errors': 0} for i in range(5)]}
        u = r.ledger({'gateway': gateway})['upstream']
        self.assertEqual((u['state'], u['successPercent'], u['overloaded'], u['limited'], u['refused'], u['busy']), ('limited', 90.0, 7, 2, 1, 5))
        self.assertEqual(len(u['hours']), 24)
        self.assertEqual(u['hours'][-1], {'overloaded': 29, 'limited': 0, 'refused': 1})
        self.assertEqual([m['model'] for m in u['models']], ['m0', 'm1', 'm2'])
        self.assertNotIn('gw-host', json.dumps(u))   # counts only
    def test_task_failure_overrides_healthy_http_and_keeps_only_totals(self):
        tasks = {'state': 'task_fail', 'day': {'first': 1, 'recovered': 3, 'failed': 20},
                 'hours': [{'failed': 1, 'recovered': 2, 'start': n} for n in range(25)],
                 'groups': [{'name': 'Codex Direct', 'failed': 20, 'total': 24, 'machine': 'private-name'}]}
        u = r.upstream({'tasks': tasks, 'state': 'ok', 'recent': {'success_pct': 100}})
        self.assertEqual(u['state'], 'task_fail')
        self.assertEqual((u['tasks']['first'], u['tasks']['recovered'], u['tasks']['failed']), (1, 3, 20))
        self.assertEqual(len(u['tasks']['hours']), 24)
        self.assertNotIn('private-name', json.dumps(u))
        self.assertEqual(u['tasks']['sources'][0]['total'], 24)

    def test_sky_fast_is_separate_and_allowlisted(self):
        counts = {'window_start': 600, 'ok': 5, 'failed': 3, 'fresh': 1, 'engines': 2, 'key': 'sensitive'}
        report = r.ledger({'time': 604800, 'gateway': {'aliases7': {'sky-fast': counts, 'other': {'key': 'sensitive'}},
                                       'tasks': {'day': {'failed': 1}}}})
        self.assertEqual(report['skyFast'], {'days': 7, 'ok': 5, 'failed': 3, 'fresh': 1, 'engines': 2, 'partial': True, 'callsStart': None})
        self.assertNotIn('sensitive', json.dumps(report))
        self.assertEqual(report['upstream']['tasks']['failed'], 1)
        self.assertIsNone(r.gateway_usage({'aliases7': {'sky-fast': {'ok': -1}}}, 1))
        self.assertIsNone(r.gateway_usage({'state': 'ok'}, 1))

    def test_quality_history_is_separate_from_attempts_and_charges(self):
        period = {'input': 800, 'cached': 30, 'output': 120, 'usd': 0.01, 'metered': 7, 'key': 'private'}
        meter = {'since': 700, 'fresh': 2, 'rolling7': period, 'history_metered': 5}
        quality = {'ok': 2, 'failed': 1, 'fresh': 2, 'engines': 2, 'meter': meter,
                   'window_start': 600, 'calls_since': 700}
        report = r.ledger({'gateway': {'aliases7': {'sky-quality': quality}}, 'time': 604800})
        self.assertIsNone(report['skyFast'])
        self.assertEqual(report['skyQuality']['ok'], 2)
        self.assertEqual(report['skyQuality']['meter']['metered'], 7)
        self.assertEqual(report['skyQuality']['meter']['history'], 5)
        self.assertEqual(report['monthUSD'], 0)
        self.assertNotIn('private', json.dumps(report))
        meter['history_metered'] = 8
        self.assertNotIn('history', r.gateway_usage({'aliases7': {'sky-quality': quality}}, 604800, 'sky-quality')['meter'])

    def test_gateway_rejects_monthly_attempts_and_meter_totals(self):
        now = 30 * 86400
        row = {'window_start': 600, 'fresh': 1, 'engines': 1, 'ok': 8, 'failed': 2,
               'meter': {'fresh': 1, 'since': 1, 'rolling30': {'input': 100, 'cached': 0, 'output': 20}}}
        self.assertIsNone(r.gateway_usage({'aliases': {'sky-fast': row}}, now))
        self.assertIsNone(r.gateway_usage({'aliases7': {'sky-fast': row}}, now))
        row['window_start'] = now - 7 * 86400 + 600
        self.assertNotIn('meter', r.gateway_usage({'aliases7': {'sky-fast': row}}, now))

    def test_api_card_trims_meter_and_omits_stale_totals(self):
        period = {'input': 250, 'cached': 130, 'output': 60, 'usd': 0.0000433, 'key': 'private'}
        meter = {'since': 1797092700, 'fresh': 2, 'rolling7': period, 'gap': False}
        gateway = {'aliases7': {'sky-fast': {'ok': 2, 'failed': 1, 'fresh': 2, 'engines': 2, 'meter': meter,
                    'window_start': 1796488200, 'calls_since': 1797081600}}}
        row = r.gateway_usage(gateway, 1797092800)
        self.assertNotIn('private', json.dumps(row))
        self.assertEqual(row['meter']['usd'], 0.0000433)
        self.assertNotEqual(row['meter']['start'], row['callsStart'])
        self.assertNotIn('month', row['meter'])
        self.assertNotIn('today', row['meter'])
        meter['since'] = 1796488200
        self.assertIsNone(r.gateway_usage(gateway, 1797092800)['meter']['start'])
        self.assertFalse(row['meter']['gap'])
        legacy = {'ok': 2, 'failed': 1, 'fresh': 2, 'engines': 2, 'meter': {'today': period}}
        self.assertIsNone(r.gateway_usage({'aliases7': {'sky-fast': legacy}}, 1797092800))
        meter['fresh'] = 0
        self.assertNotIn('meter', r.gateway_usage(gateway, 1797092800))

    def test_upstream_keeps_client_and_gateway_windows_separate(self):
        u = r.upstream({'partial': True, 'fleet': [{'machine': 'private-host'}],
                        'native': {'runs': 8, 'ok': 5}, 'recent': {'success_pct': 100, 'client': 2},
                        'day': {'client': 17, 'probes': 30}})
        self.assertEqual((u['successPercent'], u['directOK'], u['directRuns']), (100, 5, 8))
        self.assertEqual((u['client'], u['probes'], u['partial']), (17, 30, True))
        self.assertNotIn('private-host', json.dumps(u))
        self.assertIsNone(r.upstream({'recent': {}})['directRuns'])

    def test_ledger_includes_gemini_in_trend_and_yesterday(self):
        state = {'daily': {'days': ['2026-11-20', '2026-11-21'],
                           'sources': {'claude': [1, 2], 'codex': [3, 4], 'gemini': [5, 6],
                                       'openai-api': [7, 8]}}}
        ledger = r.ledger(state)
        self.assertEqual(ledger['days'][-1], {'day': '11/21', 'claude': 2, 'codex': 4, 'gemini': 6, 'other': 8})
        self.assertEqual(ledger['yesterdayUSD'], 16)
        self.assertIsNone(ledger['tokenDays'])

    def test_token_trend_shares_the_last_14_dates_and_includes_other_sources(self):
        labels = ['2026-12-%02d' % day for day in range(1, 17)]
        state = {'daily': {'days': labels, 'sources': {'claude': [1] * 16},
                           'tokens': {'claude': list(range(16)), 'codex': [0] * 15 + [3200000000],
                                      'gemini': [0] * 15 + [400], 'local': [0] * 15 + [50]}}}
        ledger = r.ledger(state)
        days = ledger['tokenDays']
        self.assertEqual([d['day'] for d in days], [d['day'] for d in ledger['days']])
        self.assertEqual(len(days), 14)
        self.assertEqual(days[0]['claude'], 2)
        self.assertEqual(days[-1], {'day': '12/16', 'claude': 15, 'codex': 3200000000, 'gemini': 400, 'other': 50})

    def test_usage_breakdown_keeps_provider_costs_and_unpriced_tokens_separate(self):
        sources = [{'source': 'claude', 'cost_usd': 20.35, 'tokens': 3000000000},
                   {'source': 'codex', 'cost_usd': 6.50, 'tokens': 800},
                   {'source': 'gemini', 'cost_usd': 0, 'tokens': 100},
                   {'source': 'local', 'cost_usd': 0, 'tokens': 3}]
        daily = {'days': ['2026-11-30', '2026-12-01'],
                 'sources': {'claude': [3.25, 2.35], 'codex': [0, 6.50]},
                 'tokens': {'claude': [50, 200], 'codex': [0, 800], 'gemini': [0, 100], 'local': [0, 3]}}
        usage = r.spend_from(r.ledger({'sources': sources, 'daily': daily}))['usage']
        rows = {row['provider']: row for row in usage}
        self.assertEqual(list(rows), ['total', 'claude', 'codex', 'gemini', 'other'])
        self.assertEqual(rows['claude']['yesterday'], {'usd': 3.25, 'tokens': 50})
        self.assertEqual(rows['gemini']['today'], {'usd': 0, 'tokens': 100})
        self.assertEqual(rows['other']['month'], {'usd': 0, 'tokens': 3})
        self.assertEqual(rows['total']['month'], {'usd': 26.85, 'tokens': 3000000903})
        self.assertEqual(rows['total']['today'], {'usd': 8.85, 'tokens': 1103})

    def test_fallback_and_older_dashboard_leave_unavailable_periods_blank(self):
        month = [{'source': 'claude', 'cost_usd': 12, 'totals': {
            'input': 80, 'cache_read': 30, 'cache_write_5m': 3,
            'cache_write_1h': 5, 'output': 10, 'reasoning': 4}}]
        total, claude, codex = r.provider_usage(month)
        self.assertEqual(claude['month'], {'usd': 12, 'tokens': 128})
        self.assertEqual(claude['today'], {'usd': None, 'tokens': None})
        self.assertEqual(codex['month'], {'usd': 0, 'tokens': 0})
        old_daily = {'days': ['2026-12-01'], 'sources': {'claude': [8]}}
        _, claude, _ = r.provider_usage(month, old_daily)
        self.assertEqual(claude['today'], {'usd': 8, 'tokens': None})
        self.assertEqual(claude['yesterday'], {'usd': None, 'tokens': None})

    def test_pace_projects_every_account_from_window_start(self):
        def row(title, used, resets_in_minutes, minutes):
            return {'title': title, 'window': {'usedPercent': used, 'windowMinutes': minutes,
                    'resetsAt': r.utc(1000 * 60 + resets_in_minutes * 60)}}
        accounts = [{'id': 'claude/1', 'provider': 'claude', 'label': 'me@example.test', 'plan': 'Claude Max Subscription',
                     'usage': {'updatedAt': r.utc(1000 * 60), 'usageRows': [row('Session', 50, 200, 300), row('Weekly · Fable', 10, 5000, 10080),
                                                               row('Weekly', 100, 60, 10080), row('Weekly', 1, 10079, 10080),
                                                               row('Weekly', 30, 0, 10080)]}},
                    {'id': 'agy/1', 'provider': 'agy', 'label': 'old', 'usage': {'updatedAt': r.utc(1000 * 60), 'usageRows': [row('Session', 5, -1, 300)]}},
                    {'provider': 'codex', 'label': 'other', 'usage': None}]
        p = r.pace(accounts, now=1000 * 60)
        self.assertEqual(len(p), 1)
        a = p[0]
        self.assertEqual((a['id'], a['name'], a['plan']), ('claude/1', 'me', 'Claude Max'))
        session, fable, spent, fresh = a['windows']
        self.assertEqual((session['title'], session['runsOutAt']), ('Session', r.utc(1000 * 60 + 6000)))   # 50% in 100 min -> 100 more min, reset in 200
        self.assertEqual((fable['title'], fable['runsOutAt'], fable['forecast']), ('Weekly · Fable', None, True))
        self.assertEqual((spent['percentLeft'], spent['forecast']), (0, True))
        self.assertEqual((fresh['runsOutAt'], fresh['forecast']), (None, False))     # too early in the window to project

    def test_an_account_turned_off_in_t3_is_explained_and_never_refreshed(self):
        settings = {'providerInstances': {'claudeAgent': {'driver': 'claudeAgent', 'enabled': False, 'displayName': 'off@example.test'}}}
        account = r.account('claudeAgent', settings)
        self.assertEqual(account['staleReason'], 'turnedOff')
        fresh = {'usage': {'updatedAt': r.utc(10000)}}
        email = 'pinned@example.test'
        off = {'driver': 'antigravity', 'enabled': False, 'displayName': email}
        self.assertEqual(r.agy_account({'providerInstances': {'a': off}}, email)['staleReason'], 'turnedOff')
        self.assertNotIn('staleReason', r.agy_account({'providerInstances': {'a': off, 'b': dict(off, enabled=True)}}, email))
        hub = [{'driver': 'antigravity', 'email': email, 'usageLimits': {'checkedAt': r.utc(10000), 'windows': [{'id': 'gemini-5h', 'usedPercent': 10}]}}]
        account = r.agy_account({'providerInstances': {'a': off}}, email, hub)
        self.assertEqual((account['staleReason'], 'usage' in account), ('turnedOff', False), 'a hub does not turn it back on')
        self.assertFalse(r.should_nudge([fresh, dict(account, usage={'updatedAt': r.utc(0)})], now=10000))

    def test_pace_keeps_a_used_up_window_without_a_length_and_says_when_it_cannot_project(self):
        def limits(*windows):
            return r.usage_from('claude', {'checkedAt': r.utc(1000 * 60), 'windows': [
                dict(window, id=str(i), label=label) for i, (label, window) in enumerate(windows)]})
        def reset(minutes):
            return r.utc((1000 + minutes) * 60)
        def windows(*given):
            result = r.pace([{'id': 'a', 'provider': 'claude', 'label': 'a@example.test', 'usage': limits(*given)}], now=1000 * 60)
            return result[0]['windows'] if result else None
        used_up = ('Session', {'usedPercent': 100, 'resetsAt': reset(90)})
        session, weekly = windows(used_up, ('Weekly', {'usedPercent': 9, 'resetsAt': reset(5040), 'windowDurationMins': 10080}))
        self.assertEqual((session['percentLeft'], session['resetsAt'], session['windowMinutes']), (0, reset(90), None))
        self.assertEqual((weekly['runsOutAt'], weekly['forecast']), (None, True))
        self.assertEqual([window['title'] for window in windows(used_up)], ['Session'])
        early, = windows(('Session', {'usedPercent': 94, 'resetsAt': reset(295), 'windowDurationMins': 300}))
        self.assertEqual((early['runsOutAt'], early['forecast']), (None, False), '5 minutes in is too early to call it safe')
        unused, = windows(('Session', {'usedPercent': 0, 'resetsAt': reset(299), 'windowDurationMins': 300}))
        self.assertTrue(unused['forecast'], 'nothing is being used')
        for unknown in ({'usedPercent': 40, 'resetsAt': reset(90)}, {'usedPercent': 40, 'windowDurationMins': 300}, {'usedPercent': 0}):
            self.assertFalse(windows(('Session', unknown))[0]['forecast'])
        late, = windows(('Session', {'usedPercent': 50, 'resetsAt': reset(200), 'windowDurationMins': 300}))
        self.assertEqual(late['runsOutAt'], reset(100))
        self.assertIsNone(windows(('Session', {'usedPercent': 100, 'resetsAt': reset(0)})), 'it has reset')
        # Ten minutes later, from the same reading, the projection has not moved.
        account = {'id': 'a', 'provider': 'claude', 'label': 'a@example.test', 'usage': limits(('Session', {'usedPercent': 50, 'resetsAt': reset(200), 'windowDurationMins': 300}))}
        self.assertEqual(r.pace([account], now=1010 * 60)[0]['windows'][0]['runsOutAt'], reset(100))

    def test_accounts_a_refresh_cannot_fix_never_ask_for_one(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(r, 'NUDGE_STATE', pathlib.Path(directory) / 'nudge.json'):
            off = {'label': 'off', 'staleReason': 'turnedOff'}
            self.assertFalse(r.should_nudge([off, dict(off)], now=10000))
            self.assertFalse(r.should_nudge([off, {'staleReason': 'signedOut', 'usage': {'updatedAt': r.utc(0)}}], now=10000))
            self.assertTrue(r.should_nudge([off, {'label': 'never read'}], now=10000))
            # Turned off right after a reading: the last quota is kept, with the reason.
            with patch.object(r, 'LAST_GOOD', pathlib.Path(directory) / 'last-good.json'):
                r.keep_last_good([{'id': 'a', 'label': 'x', 'usage': {'updatedAt': r.utc(9900), 'usageRows': []}}])
                kept, = r.keep_last_good([{'id': 'a', 'label': 'x', 'staleReason': 'turnedOff'}])
            self.assertEqual((kept['staleReason'], kept['usage']['updatedAt']), ('turnedOff', r.utc(9900)))

    def test_nudge_only_when_t3_stopped_and_not_asked_recently(self):
        with tempfile.TemporaryDirectory() as directory:
            old = r.NUDGE_STATE; r.NUDGE_STATE = pathlib.Path(directory)/'nudge.json'
            try:
                fresh = [{'usage': {'updatedAt': r.utc(10000 - 600)}}, {'label': 'no usage'}]
                stale = fresh + [{'usage': {'updatedAt': r.utc(10000 - 601)}}]
                self.assertFalse(r.should_nudge(fresh, now=10000))
                self.assertTrue(r.should_nudge([{'label': 'no usage'}], now=10000), 'every T3 check failed')
                self.assertTrue(r.should_nudge(stale, now=10000))
                explained = fresh + [{'staleReason': 'usageAccess', 'usage': {'updatedAt': r.utc(0)}}]
                self.assertFalse(r.should_nudge(explained, now=10000), 'a refresh cannot fix a known reason')
                r.record_nudge(10000, 'started')
                self.assertFalse(r.should_nudge(stale, now=10600))
                self.assertTrue(r.should_nudge(stale, now=10601))
            finally: r.NUDGE_STATE = old
    def test_failed_t3_check_keeps_last_good_quota(self):
        with tempfile.TemporaryDirectory() as directory:
            old = r.LAST_GOOD; r.LAST_GOOD = pathlib.Path(directory)/'last-good.json'
            try:
                good = {'id': 'a', 'label': 'x', 'plan': 'Max', 'usage': {'updatedAt': r.utc(1000), 'usageRows': []}}
                self.assertEqual(r.keep_last_good([good, {'id': 'b', 'label': 'y'}]), [good, {'id': 'b', 'label': 'y'}])
                self.assertEqual(r.keep_last_good([{'id': 'a', 'label': 'x'}]), [good])
                newer = dict(good, usage={'updatedAt': r.utc(2000), 'usageRows': []})
                self.assertEqual(r.keep_last_good([newer]), [newer])
                self.assertEqual(r.LAST_GOOD.stat().st_mode & 0o777, 0o600)
                # A failed check keeps its reason on the old quota; a hub read without a plan keeps the saved one.
                self.assertEqual(r.keep_last_good([{'id': 'a', 'label': 'x', 'staleReason': 'rateLimited'}]),
                                 [dict(newer, staleReason='rateLimited', cached=True)])
                from_hub = {'id': 'a', 'label': 'x', 'staleReason': 'rateLimited', 'usage': {'updatedAt': r.utc(3000), 'usageRows': []}}
                self.assertEqual(r.keep_last_good([from_hub])[0]['plan'], 'Max')
                self.assertNotIn('staleReason', json.loads(r.LAST_GOOD.read_text())['a'])
            finally: r.LAST_GOOD = old
    def test_ws_call_sends_one_rpc_and_reads_its_exit(self):
        server = socket.socket(); server.bind(('127.0.0.1', 0)); server.listen(1); seen = {}
        def serve():
            conn, _ = server.accept(); head = b''
            while b'\r\n\r\n' not in head: head += conn.recv(1)
            seen['auth'] = b'Authorization: Bearer secret-token' in head
            seen['path'] = head.split(b' ')[1]
            conn.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n')
            h = conn.recv(2); n = h[1] & 127; mask = conn.recv(4); body = b''
            while len(body) < n: body += conn.recv(n - len(body))
            seen['request'] = json.loads(bytes(b ^ mask[i % 4] for i, b in enumerate(body)))
            for message in ({'_tag': 'Chunk', 'requestId': '1'}, {'_tag': 'Exit', 'requestId': '1', 'exit': {'_tag': 'Success'}}):
                data = json.dumps(message).encode(); conn.sendall(bytes([0x81, len(data)]) + data)
            conn.close()
        thread = threading.Thread(target=serve); thread.start()
        try: self.assertEqual(r.ws_call(server.getsockname()[1], 'secret-token', 'server.refreshProviders', {}), 'Success')
        finally: thread.join(); server.close()
        self.assertTrue(seen['auth'])
        self.assertEqual(seen['path'], b'/ws?orchestrationProtocol=2')
        self.assertEqual((seen['request']['tag'], seen['request']['payload']), ('server.refreshProviders', {}))
    def test_t3_prefers_desktop_launcher_over_standalone_cli(self):
        with tempfile.TemporaryDirectory() as directory:
            home = pathlib.Path(directory)
            standalone, desktop = home/'.local/bin/t3', home/'.t3/bin/t3'
            for cli in (standalone, desktop):
                cli.parent.mkdir(parents=True)
                cli.touch()
            standalone.chmod(0o755)
            self.assertEqual(r.t3_cli(home), standalone)
            desktop.chmod(0o755)
            self.assertEqual(r.t3_cli(home), desktop)
            standalone.unlink()
            self.assertEqual(r.t3_cli(home), desktop)
            desktop.unlink()
            with patch.object(r, 'T3', r.t3_cli(home)), patch.object(r.subprocess, 'Popen') as launch:
                r.nudge([], now=10000)
                launch.assert_not_called()

    def test_refresh_revokes_its_token_even_when_t3_is_unreachable(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory); old = (r.T3, r.T3_RUNTIME)
            fake = root/'t3'
            fake.write_text('#!/bin/sh\necho "$@" >> "$(dirname "$0")/calls"\n[ "$3" = issue ] && echo \'{"token": "t", "sessionId": "s1"}\'\nexit 0\n')
            fake.chmod(0o755)
            closed = socket.socket(); closed.bind(('127.0.0.1', 0)); port = closed.getsockname()[1]; closed.close()
            (root/'runtime.json').write_text(json.dumps({'port': port}))
            r.T3, r.T3_RUNTIME = fake, root/'runtime.json'
            lsof = r.subprocess.run
            # Keep the test off any real T3 server on this machine.
            r.subprocess.run = lambda args, **kw: lsof(args, **kw) if args[0] != '/usr/sbin/lsof' else r.subprocess.CompletedProcess(args, 0, '', '')
            try:
                with self.assertRaises(OSError): r.refresh_t3()
                self.assertEqual((root/'calls').read_text().splitlines()[-1], 'auth session revoke s1')
            finally: r.T3, r.T3_RUNTIME = old; r.subprocess.run = lsof
    def test_ports_fall_back_to_what_the_t3_app_listens_on(self):
        with tempfile.TemporaryDirectory() as directory:
            old = (r.T3_RUNTIME, r.subprocess.run)
            r.T3_RUNTIME = pathlib.Path(directory)/'runtime.json'
            r.T3_RUNTIME.write_text(json.dumps({'port': 60265}))
            listing = 'p862\ncT3\\x20Cod\nn127.0.0.1:3773\np1810\ncnode\nn127.0.0.1:7676\n'
            r.subprocess.run = lambda args, **kw: r.subprocess.CompletedProcess(args, 0, listing, '')
            try: self.assertEqual(r.t3_ports(), [60265, 3773])
            finally: r.T3_RUNTIME, r.subprocess.run = old
