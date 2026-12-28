"""Deterministic host runner tests: no physical-device claims and no waiting."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import android_fleet as fleet
from android_fleet_auth_fixture import GuestFixture


class Clock:
    def __init__(self): self.now = 0.
    def time(self): return self.now
    def sleep(self, seconds): self.now += seconds


class FakeADB:
    serial, package, executable = 'physical-one', 'com.example.game', 'adb'
    def __init__(self, states):
        self.states = iter(states)
        self.last = {}
        self.commands = []
        self.disconnected = False
    def read_state(self, _run):
        if self.disconnected: raise fleet.Blocked('ADB 연결이 끊겼습니다.')
        self.last = next(self.states, self.last)
        return self.last
    def write_command(self, run, command, timeout=30):
        self.commands.append(command)
        self.last = {**self.last, 'command_seq': command['seq'], 'command_error': ''}
        if command.get('op') == 'autoplay': self.last['autocontrol'] = command['args']['enabled']
    def screenshot(self, _path): pass
    def shell(self, *args, **_kwargs):
        self.commands.append(list(args))
        return ''
    def touch(self, *args): self.commands.append(list(args))
    def launch(self, *_args): self.commands.append('launch')


class AdbStartupStateTests(unittest.TestCase):
    def setUp(self):
        self.adb = fleet.ADB('adb', 'phone', 'com.example')
        self.title = {'run_id': 'run', 'schema_version': 1, 'screen': 'title',
                      'boot_id': 'title-101-1', 'msec': 3000, 'ready': True}
        self.game = {'run_id': 'run', 'schema_version': 1, 'screen': 'first',
                     'boot_id': '101-random', 'msec': 4000}

    def read(self, game, title, connection=b'device'):
        def encoded(value):
            return value if isinstance(value, bytes) else json.dumps(value).encode()
        with patch.object(self.adb, 'run', side_effect=[encoded(game), encoded(title), connection]):
            return self.adb.read_state('run')

    def test_missing_game_file_message_does_not_hide_ready_title(self):
        self.assertEqual(self.read(b'cat: state.json: No such file or directory\n', self.title), self.title)

    def test_partial_game_file_does_not_hide_loading_title(self):
        title = {**self.title, 'ready': False}
        self.assertEqual(self.read(b'{"run_id":', title), title)

    def test_missing_or_partial_title_does_not_hide_valid_game(self):
        for title in (b'cat: startup.json: No such file or directory\n', b'{', b'[]', b'\xff'):
            with self.subTest(title=title):
                self.assertEqual(self.read(self.game, title), self.game)

    def test_game_replaces_title_after_start_touch_in_same_process(self):
        self.assertEqual(self.read(self.game, self.title), self.game)

    def test_new_title_replaces_older_game_process(self):
        old = {**self.game, 'boot_id': '99-old', 'msec': 999999}
        self.assertEqual(self.read(old, self.title), self.title)

    def test_no_valid_files_waits_or_reports_disconnect(self):
        self.assertIsNone(self.read(b'cat: missing', b'{'))
        with self.assertRaises(fleet.Blocked):
            self.read(b'cat: missing', b'{', connection=b'offline')

    def test_selected_state_still_checks_run_and_schema(self):
        for changes in ({'run_id': 'other'}, {'schema_version': 2}):
            with self.subTest(changes=changes), self.assertRaises(fleet.Failure):
                self.read({**self.game, **changes}, b'')
        with self.assertRaises(fleet.Failure):
            self.read(b'', {**self.title, 'schema_version': 2})


class RunnerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.output = Path(self.tmp.name)
    def tearDown(self): self.tmp.cleanup()
    def device(self, states):
        self.clock = Clock()
        self.adb = FakeADB(states)
        return fleet.DeviceRun(self.adb, 'device-1', 'test-run', self.output, 'Game', screen_timeout=1,
                               match_timeout=5, stall_timeout=1, clock=self.clock.time, sleep=self.clock.sleep, protocol=2)
    def test_serials_explicit_limit_and_duplicates(self):
        self.assertEqual(fleet.selected_serials(['one,two', 'three']), ['one', 'two', 'three'])
        self.assertEqual(fleet.selected_serials([]), [])
        for values in (['one,one'], ['a,b,c,d,e'], ['bad;command']):
            with self.assertRaises(ValueError): fleet.selected_serials(values)
    def test_28_jobs_round_robin_no_duplication(self):
        for count in range(1, 5):
            jobs = fleet.combination_jobs(count, protocol=2)
            flat = [(job['character'], job['accessory']) for group in jobs for job in group]
            self.assertEqual(len(flat), 28)
            self.assertEqual(len(set(flat)), 28)
            self.assertLessEqual(max(map(len, jobs))-min(map(len, jobs)), 1)
            self.assertIn(('yu-ran', ''), flat)
    def test_aggregation_never_promotes_blocked_or_skipped(self):
        self.assertEqual(fleet.aggregate([])['status'], 'blocked')
        self.assertEqual(fleet.aggregate([{'status':'미실행'}])['status'], 'blocked')
        self.assertEqual(fleet.aggregate([{'status':'pass'}, {'status':'blocked'}])['status'], 'blocked')
        self.assertEqual(fleet.aggregate([{'status':'fail'}, {'status':'blocked'}])['status'], 'fail')
    def test_wait_deadline_no_hanging(self):
        d = self.device([{'screen':'loading'}])
        with self.assertRaisesRegex(fleet.Failure, '시간 초과'): d.screen('home')
        self.assertGreaterEqual(self.clock.now, 1)
        self.assertLess(self.clock.now, 1.3)
    def test_disconnection_recorded_blocked_preserves_previous(self):
        d = self.device([{'screen':'home'}])
        d.mark('DEV-01', 'pass', 'first attempt')
        self.adb.disconnected = True
        self.assertEqual(d.case('UI-01', lambda: d.screen('shop')), 'blocked')
        self.assertEqual([r['status'] for r in d.results], ['pass', 'blocked'])
        self.assertEqual(json.loads((self.output/'results.json').read_text())[1]['status'], 'blocked')
    def test_combat_negative_stocks_fails_immediately_preserves_actual_snapshot(self):
        state = {'screen':'match', 'snapshot':{'fighters':[{'id':'eliminated','stocks':-1,'state':'FALL','current_hp':0}]}}
        d = self.device([state])
        with self.assertRaisesRegex(fleet.Failure, 'eliminated=-1'):
            d.combat_result()
        self.assertEqual(self.clock.now, 0)
        self.assertEqual(d.case_observations['invalid_combat_state']['snapshot'], state['snapshot'])
        self.assertEqual(d.case_observations['invalid_combat_state']['reason'], 'negative_stocks')
        self.assertTrue(list(self.output.glob('*negative-stocks.json')))
    def test_zero_stocks_dead_is_valid_elimination_not_negative_invariant(self):
        d = self.device([{'screen':'match','snapshot':{'fighters':[{'id':'eliminated','stocks':0,'state':'DEAD','current_hp':0}]}},
                         {'screen':'result','snapshot':{'fighters':[{'id':'player','stocks':1}, {'id':'eliminated','stocks':0,'state':'DEAD'}]},
                          'latest_result':{'winner_id':'player','final_tick':42,'snapshot_hash':'a'*64}}])
        self.assertEqual(d.combat_result()['winner_id'], 'player')
        self.assertNotIn('invalid_combat_state', d.case_observations)

    def test_combat_stall_is_fail(self):
        d = self.device([{'screen':'match', 'snapshot': {'fighters':[{'id':'player','current_hp':100,'stocks':3}]}}])
        with self.assertRaisesRegex(fleet.Failure, '피해'): d.combat_result()
    def test_practice_not_stall_checked_by_navigation(self):
        d = self.device([{'screen':'result', 'snapshot':{'fighters':[{'id':'player'}]}, 'latest_result': {'winner_id':'player','final_tick':10,'snapshot_hash':'a'*64}}])
        self.assertEqual(d.combat_result()['winner_id'], 'player')
    def test_soak_cutoff_returns_incomplete_not_failure(self):
        d = self.device([{'screen':'match', 'snapshot': {'fighters':[{'id':'player','current_hp':100,'stocks':3}]}}])
        d.stall_timeout = 30
        self.assertIsNone(d.combat_result(deadline=.5))
    def test_round_timeout_before_soak_end_is_failure(self):
        d = self.device([{'screen':'match', 'snapshot': {'fighters':[{'id':'player','current_hp':100,'stocks':3}]}}])
        d.stall_timeout = 30
        with self.assertRaisesRegex(fleet.Failure, '한 판'): d.combat_result(deadline=20)
    def test_command_schema_identity_and_ack(self):
        d = self.device([{'screen':'home'}])
        d.read()
        d.command('context')
        command = self.adb.commands[0]
        self.assertEqual({key: command[key] for key in ('schema_version','run_id','seq','case_id','op','args')}, {'schema_version':1,'run_id':'test-run','seq':1,'case_id':'DEV-01','op':'context','args':{}})
        self.assertEqual(command['device'], d.alias)
        self.assertEqual(command['step'], command['op'])
        self.assertEqual(command['expected']['command_seq'], command['seq'])
        records = [json.loads(line) for line in (d.output/'commands.jsonl').read_text().splitlines()]
        self.assertEqual([record['status'] for record in records], ['pending','pass'])
        self.assertEqual(records[-1]['observed']['command_seq'], command['seq'])
        self.assertEqual(records[-1]['observed']['command_error'], command['expected']['command_error'])
    def test_command_disconnect_keeps_observed_blocked(self):
        d = self.device([{'screen':'home'}])
        d.read()
        d.adb.write_command = Mock(side_effect=fleet.Blocked('disconnected'))
        with self.assertRaises(fleet.Blocked): d.command('context')
        records = [json.loads(line) for line in (d.output/'commands.jsonl').read_text().splitlines()]
        self.assertEqual(records[-1]['status'], 'blocked')
        self.assertEqual(records[-1]['observed']['error'], 'disconnected')
        self.assertFalse(any(record['status']=='pass' for record in records))
    def test_command_error_is_failure_and_private_values_are_redacted(self):
        d = self.device([{'screen':'home'}])
        d.read()
        original = d.adb.write_command
        def fail(run, command):
            original(run, command)
            d.adb.last['command_error'] = 'access_token=synthetic-private-value'
        d.adb.write_command = fail
        with self.assertRaises(fleet.Failure): d.command('context')
        raw = (d.output/'commands.jsonl').read_text()
        self.assertNotIn('synthetic-private-value', raw)
        self.assertEqual(json.loads(raw.splitlines()[-1])['status'], 'fail')
    def test_physical_coordinate_scaling_uses_center(self):
        d = self.device([])
        d.physical_size = (2400,1080)
        self.assertEqual(d.center({'x':.25,'y':.75,'width':.2,'height':.1}), (600,810))
    def test_boot_freshness_rejects_old_file(self):
        old = {'screen':'home','boot_id':'old'}
        new = {'screen':'first','boot_id':'new'}
        d = self.device([old, old, old, new])
        d.launch()
        self.assertEqual(d.state['boot_id'], 'new')
        self.assertGreater(self.clock.now, 0)
    def test_title_readiness_requires_real_touch_before_app_boot(self):
        import struct
        old = {'screen': 'home', 'boot_id': 'old'}
        loading = {'screen': 'title', 'boot_id': 'title-new', 'ready': False}
        ready = {**loading, 'ready': True}
        game = {'screen': 'first', 'boot_id': 'new'}
        d = self.device([old, loading, ready, game])
        d.adb.run = Mock(return_value=b'\x89PNG' + b'\0' * 12 + struct.pack('!II', 2400, 1080) + b'\0')
        d.adb.touch = Mock()
        d.launch()
        d.adb.touch.assert_called_once_with(1200, 842, hold_ms=200)
        self.assertEqual(d.state['screen'], 'first')

    def test_rematch_checks_reset_snapshot_not_later_damage(self):
        d = self.device([{'snapshot':{'fighters':[{'current_hp':80,'max_hp':100,'stocks':3}]},
                         'touch':{'active':[]}, 'reset_snapshot':{'fighters':[{'id':'player','current_hp':100,'max_hp':100,'stocks':3,'input_direction':0,'buffered_action':''}]}}])
        d.assert_reset()
    def test_sensitive_nested_data_is_redacted(self):
        value = fleet.redact({'access_token':'private','nested':[{'reconnect_token':'private2'}], 'log':'Authorization Bearer secretvalue'})
        self.assertNotIn('private', json.dumps(value))
        self.assertNotIn('secretvalue', json.dumps(value))
    def test_summary_partial_combinations_not_pass(self):
        d = self.device([])
        d.combos = [{'character':'ja-hyun', 'accessory':''}]
        d.mark('OFF-02','pass','observed')
        fleet.write_summary(self.output,'test-run',{'lan_protocol':2},[d],[])
        result = json.loads((self.output/'results.json').read_text())
        self.assertEqual(sum(c['status']=='pass' for c in result['combination_coverage']),1)
        self.assertEqual(sum(c['status']=='미실행' for c in result['combination_coverage']),27)
    def test_no_device_records_blocked_and_nonzero(self):
        with patch.object(fleet, 'run_process') as proc:
            proc.return_value.stdout = b'head'
            self.assertEqual(fleet.main(['--output',str(self.output)]),2)
        artifact = next(self.output.glob('*/results.json'))
        self.assertEqual(json.loads(artifact.read_text())['summary']['status'],'blocked')
    def test_same_physical_device_rejected_before_install(self):
        with patch.object(fleet, 'inspect_apk', return_value={'package':'com.example','activity':'Game'}), \
             patch.object(fleet, 'ADB') as adb_type, patch.object(fleet, 'run_process') as proc:
            adb_type.return_value.inspect.return_value = {'ro.serialno':'same-phone'}
            adb_type.return_value.shell.return_value = ''
            proc.return_value.stdout = b'head'
            code = fleet.main(['--serial','one,two','--output',str(self.output)])
            self.assertEqual(code,1)
            adb_type.return_value.run.assert_not_called()
        artifact = next(self.output.glob('*/results.json'))
        self.assertIn('같은 물리 기기', json.loads(artifact.read_text())['cases'][0]['message'])
    def test_command_json_never_interpolated_as_shell_code(self):
        adb = fleet.ADB('adb','phone','com.example')
        with patch.object(fleet, 'run_process') as process:
            process.return_value.returncode = 0
            process.return_value.stdout = b''
            payload = {'args':{'value':'$(secret) `secret` ; touch bad'}}
            adb.write_command('safe_run',payload)
            called = process.call_args.args
            self.assertNotIn('secret', ' '.join(called[0]))
            self.assertEqual(json.loads(called[2]),payload)
    def test_android_launch_flags_delivered_as_string_array(self):
        adb = fleet.ADB('adb','phone','com.example')
        with patch.object(adb, 'shell', return_value='Status: ok') as shell:
            adb.launch('Game','safe_run','device-1')
        self.assertEqual(shell.call_args.args[-3:], ('--esa','command_line_params','--,--qa-run=safe_run,--qa-device=device-1'))

    def test_manifest_launcher_alias_when_badging_omits_activity(self):
        manifest = """    E: application (line=24)
      A: android:debuggable(0x0101000f)=(type 0x12)0xffffffff
      E: activity (line=42)
        A: android:name(0x01010003)="com.godot.game.GodotApp"
        A: android:exported(0x01010010)=(type 0x12)0x0
      E: activity-alias (line=55)
        A: android:name(0x01010003)="com.godot.game.GodotAppLauncher"
        A: android:exported(0x01010010)=(type 0x12)0xffffffff
        A: android:targetActivity(0x01010202)="com.godot.game.GodotApp"
        E: intent-filter (line=59)
          E: action (line=60)
            A: android:name(0x01010003)="android.intent.action.MAIN"
          E: category (line=63)
            A: android:name(0x01010003)="android.intent.category.LAUNCHER"
      E: meta-data (line=70)
        A: android:name(0x01010003)="org.forest_arena.qa_launch_adapter"
        A: android:value(0x01010024)=(type 0x10)0x1
      E: provider (line=80)
        A: android:name(0x01010003)="Other"
"""
        self.assertEqual(fleet.launcher_from_manifest(manifest), 'com.godot.game.GodotAppLauncher')
        apk = self.output/'debug.apk'
        apk.write_bytes(b'fake fixture')
        with patch.object(fleet, 'run_process') as process:
            from types import SimpleNamespace
            process.side_effect = [SimpleNamespace(returncode=0,stdout=b"package: name='com.example'"), SimpleNamespace(returncode=0,stdout=manifest.encode())]
            inspected = fleet.inspect_apk(apk,'aapt')
        self.assertEqual(inspected['activity'],'com.godot.game.GodotAppLauncher')

    def test_repeated_runtime_performance_sample_is_not_duplicated(self):
        d = self.device([{'performance':{'seq':1,'fps':60}},{'performance':{'seq':1,'fps':60}},{'performance':{'seq':2,'fps':59}}])
        d.read(); d.read(); d.read()
        self.assertEqual(len(d.metrics),2)
    def test_cleanup_turns_off_autoplay_without_clearing_saves(self):
        d = self.device([{'boot_id':'boot','command_seq':12,'autocontrol':True}])
        d.read()
        d.stop_autoplay()
        self.assertEqual(d.cleanup_autoplay,'confirmed_disabled')
        self.assertEqual(self.adb.commands[-1]['seq'],13)
        self.assertEqual(self.adb.commands[-1]['args'],{'enabled':False})
    def test_permission_denied_system_metrics_remain_unknown(self):
        d = self.device([])
        self.adb.shell = lambda *_args, **_kwargs: 'Permission Denial: missing permission'
        d.sample_system_metrics()
        self.assertEqual(d.system_metrics[0]['memory']['status'],'미확인')
        self.assertEqual(d.system_metrics[0]['thermal']['status'],'미확인')
    def test_input_release_requires_observed_active_field(self):
        d = self.device([])
        with self.assertRaisesRegex(fleet.Failure,'진단'): d.assert_released({'touch':{}})
        with self.assertRaises(fleet.Failure): d.assert_released({'touch':{'active':['move_right']}})
        d.assert_released({'touch':{'active':[]}})

    def test_original_stores_use_only_hashes_and_known_paths(self):
        adb = fleet.ADB('adb','phone','com.example')
        digest = 'a'*64
        with patch.object(adb, 'shell', side_effect=['package:/data/app/game.apk','/data/user/0/game']), patch.object(adb, 'run', side_effect=[b'device',(digest+'  files/local_player.json\nFOREST_ARENA_STORE_HASHES_DONE').encode(),b'device']) as command:
            result = adb.original_store_hashes()
        self.assertEqual(result,{'files/local_player.json':digest})
        checksum_args = command.call_args_list[1].args
        self.assertTrue(any('sha256sum' in arg for arg in checksum_args))
        self.assertNotIn('cat',checksum_args)
    def test_original_audio_settings_hash_is_preserved_without_reading_values(self):
        adb = fleet.ADB('adb','phone','com.example')
        digest = 'b'*64
        with patch.object(adb,'shell',side_effect=['package:/data/app/game.apk','/data/user/0/game']), patch.object(adb,'run',side_effect=[b'device',(digest+'  files/forest_arena_audio.cfg\nFOREST_ARENA_STORE_HASHES_DONE').encode(),b'device']) as command:
            result = adb.original_store_hashes()
        self.assertEqual(result,{'files/forest_arena_audio.cfg':digest})
        checksum_args = command.call_args_list[1].args
        self.assertTrue(any('files/forest_arena_audio.cfg' in arg for arg in checksum_args))
        self.assertNotIn('cat',checksum_args)
    def test_original_menu_files_and_backups_are_checked_without_values(self):
        adb = fleet.ADB('adb', 'phone', 'com.example')
        paths = [f'files/{name}.json{suffix}' for name in ('menu_presets_v01', 'menu_controls_v01', 'menu_identity_v01', 'menu_progress_v01') for suffix in ('', '.bak')]
        expected = {path: 'c'*64 for path in paths}
        output = '\n'.join(digest+'  '+path for path, digest in expected.items())+'\nFOREST_ARENA_STORE_HASHES_DONE'
        with patch.object(adb, 'shell', side_effect=['package:/data/app/game.apk', '/data/user/0/game']), patch.object(adb, 'run', side_effect=[b'device', output.encode(), b'device']) as command:
            self.assertEqual(adb.original_store_hashes(), expected)
        checksum_args = command.call_args_list[1].args
        for path in paths:
            self.assertTrue(any(path in arg for arg in checksum_args))
        self.assertNotIn('cat', checksum_args)
    def test_empty_transient_checksum_output_is_blocked_not_deleted(self):
        adb = fleet.ADB('adb','phone','com.example')
        with patch.object(adb,'shell',side_effect=['package:/data/app/game.apk','/data/user/0/game']), patch.object(adb,'run',side_effect=[b'device',b'',b'device']):
            with self.assertRaisesRegex(fleet.Blocked,'파일 삭제로 판단하지 않습니다'): adb.original_store_hashes()
    def test_disconnected_save_probe_is_blocked_before_package_lookup(self):
        adb = fleet.ADB('adb','phone','com.example')
        with patch.object(adb,'run',side_effect=fleet.Blocked('disconnected')),patch.object(adb,'shell') as shell:
            with self.assertRaises(fleet.Blocked): adb.original_store_hashes()
            shell.assert_not_called()
    def test_proven_absent_files_return_empty_with_completion_marker(self):
        adb = fleet.ADB('adb','phone','com.example')
        with patch.object(adb,'shell',side_effect=['package:/data/app/game.apk','/data/user/0/game']),patch.object(adb,'run',side_effect=[b'device',b'FOREST_ARENA_STORE_HASHES_DONE',b'device']):
            self.assertEqual(adb.original_store_hashes(),{})

    def test_original_store_changed_is_failure_at_close(self):
        d = self.device([])
        d.original_hashes = {'files/local_player.json':'before'}
        self.adb.original_store_hashes = lambda: {'files/local_player.json':'after'}
        d.close()
        self.assertEqual(d.results[-1]['case_id'],'UI-01')
        self.assertEqual(d.results[-1]['status'],'fail')
        artifact = json.loads((self.output/'original-stores.json').read_text())
        self.assertIs(artifact['unchanged'],False)
    def test_original_store_disconnect_preserves_before_as_unknown(self):
        d = self.device([])
        d.original_hashes = {'files/local_player.json':'before'}
        def disconnected(): raise fleet.Blocked('disconnected')
        self.adb.original_store_hashes = disconnected
        d.close()
        artifact = json.loads((self.output/'original-stores.json').read_text())
        self.assertEqual(artifact['before'],d.original_hashes)
        self.assertIsNone(artifact['after'])
        self.assertIsNone(artifact['unchanged'])
        self.assertEqual(d.results[-1]['status'],'blocked')
    def premium_initial_ui(self, *, failed_purchase=None, failed_settings=False, corrupt_relaunch=False):
        """Drive real node lookup/tap/wait code against a tiny native-menu model."""
        d = self.device([])
        profile = {'characters': [], 'accessories': [], 'accessibility': {'reduce_visual_effects': False}}
        model = {'screen': 'first_selection', 'category': 'character', 'modal': None,
                 'settings_category': 'accessibility', 'draft': False, 'boot_id': 'first-boot'}
        touched, launches = [], []

        def render():
            nodes = []
            def button(id, text, disabled=False):
                nodes.append({'id': id, 'text': text, 'kind': 'button', 'x': .3,
                              'y': .2 + len(nodes)*.075, 'visible': True, 'disabled': disabled})
            if model['screen'] == 'first_selection':
                button('grant/ja-hyun', '자현')
            elif model['screen'] == 'home':
                button('home/shop', '상점 · 모두 0원')
                button('home/accessibility', '접근성 설정')
            elif model['screen'] == 'shop':
                if model['modal']:
                    button('menu/shop/purchase_confirm/' + model['modal'], '0원 · 구매 확인')
                else:
                    button('menu/shop/category/character', '캐릭터')
                    button('menu/shop/category/accessory', '장신구')
                    field = 'characters' if model['category'] == 'character' else 'accessories'
                    products = fleet.CHARACTERS if field == 'characters' else fleet.ACCESSORIES[1:]
                    for product_id in products:
                        button('purchase/' + product_id, '보유 중' if product_id in profile[field] else '0원 · 무료 구매',
                               product_id in profile[field])
            elif model['screen'] == 'accessibility':
                button('menu/settings/category/effects', '화면 효과')
                if model['settings_category'] == 'effects':
                    button('menu/settings/draft/reduce_visual_effects', '피격 번쩍임 줄이기')
                    button('menu/settings/settings_apply', '적용')
            self.adb.last = {'screen': model['screen'], 'boot_id': model['boot_id'],
                             'profile': json.loads(json.dumps(profile)), 'ui': nodes}

        def touch(x, y, hold_ms=0):
            node = next(item for item in self.adb.last['ui'] if d.center(item) == (x, y))
            id = node['id']
            touched.append(id)
            self.adb.commands.append([x, y, hold_ms])
            if id == 'grant/ja-hyun':
                profile['characters'].append('ja-hyun')
                model['screen'] = 'home'
            elif id == 'home/shop': model['screen'] = 'shop'
            elif id.startswith('menu/shop/category/'):
                model['category'] = id.rsplit('/', 1)[1]
            elif id.startswith('purchase/'):
                model['modal'] = id.split('/', 1)[1]
            elif id.startswith('menu/shop/purchase_confirm/'):
                product_id = id.rsplit('/', 1)[1]
                self.assertEqual(model['modal'], product_id)
                field = 'characters' if product_id in fleet.CHARACTERS else 'accessories'
                if product_id != failed_purchase: profile[field].append(product_id)
                model['modal'] = None
            elif id == 'home/accessibility': model['screen'] = 'accessibility'
            elif id == 'menu/settings/category/effects': model['settings_category'] = 'effects'
            elif id == 'menu/settings/draft/reduce_visual_effects':
                model['draft'] = True
                self.assertFalse(profile['accessibility']['reduce_visual_effects'])
            elif id == 'menu/settings/settings_apply':
                if not failed_settings: profile['accessibility']['reduce_visual_effects'] = model['draft']
            render()

        def shell(*args, **kwargs):
            self.adb.commands.append(list(args))
            if args == ('input', 'keyevent', '4'):
                model['screen'] = 'home'
                render()
            return ''

        def launch(activity, run_id, alias):
            launches.append((activity, run_id, alias))
            model.update(screen='home', boot_id='second-boot')
            if corrupt_relaunch: profile['accessories'].pop()
            render()

        self.adb.touch, self.adb.shell, self.adb.launch = touch, shell, launch
        render()
        return d, touched, launches

    def test_initial_ui_native_shop_modal_settings_apply_and_cold_launch(self):
        d, touched, launches = self.premium_initial_ui()
        original = {'files/local_player.json': 'unchanged-original-hash'}
        d.original_hashes = original.copy()
        result = d.initial_ui()
        expected = ['grant/ja-hyun', 'home/shop', 'menu/shop/category/character']
        for product_id in fleet.CHARACTERS[1:]:
            expected += ['purchase/' + product_id, 'menu/shop/purchase_confirm/' + product_id]
        expected += ['menu/shop/category/accessory']
        for product_id in fleet.ACCESSORIES[1:]:
            expected += ['purchase/' + product_id, 'menu/shop/purchase_confirm/' + product_id]
        expected += ['home/accessibility', 'menu/settings/category/effects',
                     'menu/settings/draft/reduce_visual_effects', 'menu/settings/settings_apply']
        self.assertEqual(touched, expected)
        self.assertEqual(set(result['profile']['characters']), set(fleet.CHARACTERS))
        self.assertEqual(set(result['profile']['accessories']), set(fleet.ACCESSORIES[1:]))
        self.assertTrue(result['profile']['accessibility']['reduce_visual_effects'])
        self.assertTrue(result['relaunched'])
        self.assertEqual(launches, [('Game', 'test-run', 'device-1')])
        self.assertEqual(d.original_hashes, original)
        self.assertFalse(any(isinstance(command, dict) for command in self.adb.commands))
        records = [json.loads(line) for line in (self.output/'adb-touch.jsonl').read_text().splitlines()]
        self.assertEqual([record['id'] for record in records], expected)

    def test_initial_ui_does_not_count_modal_open_as_purchase(self):
        d, touched, launches = self.premium_initial_ui(failed_purchase='myo-ryung')
        with self.assertRaisesRegex(fleet.Failure, '상점 구매 저장 myo-ryung'):
            d.initial_ui()
        self.assertIn('menu/shop/purchase_confirm/myo-ryung', touched)
        self.assertNotIn('purchase/nabi', touched)
        self.assertEqual(launches, [])

    def test_initial_ui_requires_settings_apply_success(self):
        d, touched, launches = self.premium_initial_ui(failed_settings=True)
        with self.assertRaisesRegex(fleet.Failure, '화면 효과 설정 적용'):
            d.initial_ui()
        self.assertEqual(touched[-1], 'menu/settings/settings_apply')
        self.assertEqual(launches, [])

    def test_initial_ui_cold_launch_restoration_failure_is_reported(self):
        d, _, launches = self.premium_initial_ui(corrupt_relaunch=True)
        with self.assertRaisesRegex(fleet.Failure, '재실행 뒤 보유·선택·설정'):
            d.initial_ui()
        self.assertEqual(launches, [('Game', 'test-run', 'device-1')])

    def test_shop_scroll_uses_product_body_avoids_left_category_rail(self):
        hidden = {'id':'purchase/fixture-ultimate-charm','x':.75,'y':1.03,'visible':False}
        shown = {**hidden,'y':.70,'visible':True}
        d = self.device([{'screen':'shop','ui':[hidden]},{'screen':'shop','ui':[shown]}])
        d.physical_size = (3088,1440)
        self.assertEqual(d.node(id='purchase/fixture-ultimate-charm'),shown)
        swipe = self.adb.commands[0]
        self.assertEqual(swipe[:2],['input','swipe'])
        self.assertEqual(swipe[2],str(round(3088*.40)))
        self.assertEqual(swipe[2],swipe[4])
        self.assertGreater(int(swipe[2]),3088*.25)

    def test_nonshop_scroll_keeps_existing_position(self):
        hidden = {'id':'legacy/choice','x':.75,'y':1.03,'visible':False}
        shown = {**hidden,'y':.70,'visible':True}
        d = self.device([{'screen':'prepare','ui':[hidden]},{'screen':'prepare','ui':[shown]}])
        self.assertEqual(d.node(id='legacy/choice'), shown)
        self.assertEqual(self.adb.commands[0][2], str(round(1280*.19)))
    def test_websocket_handshake_eof_fails_immediately(self):
        sock = Mock()
        sock.recv.return_value = b''
        with self.assertRaisesRegex(fleet.Failure,'응답 전 종료'):
            fleet._websocket_upgrade(sock,b'request',clock=lambda: 0)
        sock.recv.assert_called_once()
    def test_websocket_handshake_has_total_deadline(self):
        sock = Mock()
        sock.recv.return_value = b'partial'
        with self.assertRaisesRegex(fleet.Failure,'시간 초과'):
            fleet._websocket_upgrade(sock,b'request',clock=iter([0,0,11]).__next__)
        sock.recv.assert_called_once()
    def test_websocket_handshake_limits_header_bytes(self):
        sock = Mock()
        sock.recv.return_value = b'a'*4096
        with self.assertRaisesRegex(fleet.Failure,'크기 오류'):
            fleet._websocket_upgrade(sock,b'request',clock=lambda: 0)
        self.assertEqual(sock.recv.call_count,5)
    def test_websocket_handshake_checks_cancellation(self):
        sock = Mock()
        with patch.object(fleet.CANCELLED,'is_set',return_value=True):
            with self.assertRaises(fleet.Blocked): fleet._websocket_upgrade(sock,b'request')
        sock.recv.assert_not_called()
    def test_websocket_handshake_preserves_appended_frame(self):
        sock = Mock()
        sock.recv.return_value = b'HTTP/1.1 101 Switching Protocols\r\n\r\nframe'
        self.assertEqual(fleet._websocket_upgrade(sock,b'request'),'frame'.encode())
    def test_logcat_failure_records_unavailability_and_stderr(self):
        d = self.device([])
        self.adb.shell = lambda *_args,**_kwargs: 'package:com.example.game uid:123'
        process = Mock(returncode=1)
        process.poll.return_value = 1
        def failed_logcat(*_args,**kwargs):
            kwargs['stderr'].write(b'logcat: unsupported --uid argument')
            return process
        self.adb.run = Mock(return_value=b'--uid UID filter')
        with patch.object(fleet.subprocess,'Popen',side_effect=failed_logcat): d.start_logcat()
        d.close()
        evidence = json.loads((self.output/'game-log.json').read_text())
        self.assertEqual(evidence['status'],'unavailable')
        self.assertEqual(evidence['exit_status'],1)
        self.assertIn('unsupported --uid',evidence['stderr'])
        self.assertEqual(evidence['stdout_bytes'],0)
        self.assertFalse(evidence['running_until_cleanup'])
        self.assertFalse((self.output/'game-log-stderr.raw').exists())
    def test_android11_pid_log_filter_follows_cold_launches(self):
        d = self.device([])
        self.adb.run = Mock(return_value=b'--pid PID filter')
        self.adb.shell = Mock(side_effect=['package:com.example.game uid:123', '101', '202'])
        first, second = Mock(), Mock()
        first.poll.return_value = None
        second.poll.return_value = None
        with patch.object(fleet.subprocess, 'Popen', side_effect=[first, second]) as spawn:
            d.start_logcat()
            spawn.assert_not_called()
            d.state = {'boot_id': 'one'}
            d._start_pid_logcat()
            d.state = {'boot_id': 'two'}
            d._start_pid_logcat()
        first.terminate.assert_called_once()
        first.wait.assert_called_once()
        arguments = [call.args[0] for call in spawn.call_args_list]
        self.assertIn('--pid=101', arguments[0])
        self.assertIn('--pid=202', arguments[1])
        self.assertEqual([x['boot_id'] for x in d.game_log['segments']], ['one', 'two'])
        d.logfile.close()
        d.logstderr.close()
    def test_current_accessory_runtime_ratios_and_replacements(self):
        base = {'max_hp': 100, 'weight': 100, 'ground_speed': 200, 'air_speed': 150,
                'jump_velocity': -500, 'gravity': 1000, 'dash_speed': 300, 'air_jump_count': 1}
        policy = {'': {}, 'fixture-boxing-gloves': {},
                  'fixture-iron-armor': {'weight': 1.05, 'ground_speed': .95},
                  'fixture-thorns': {'air_speed': 1.05, 'ground_speed': .95},
                  'fixture-explosive-gloves': {'jump_velocity': 1.05, 'weight': .95},
                  'fixture-phoenix-revive': {'gravity': .95, 'air_speed': .95},
                  'fixture-ultimate-charm': {'ground_speed': .95}}
        for accessory, ratios in policy.items():
            profile = {'base_stats': base, 'stats': {k: v*ratios.get(k, 1) for k, v in base.items()},
                       'move_set_id': 'yu-ran.base', 'replacement_move_set': 'yu-ran.base',
                       'attack_ids': ['yu-ran-light-01'],
                       'combat_effects': [{'cause_id': accessory, 'kind': 3, 'trigger': 2, 'amount': 4}]}
            observed = fleet.DeviceRun.validate_current_profile({'runtime_profile': profile}, accessory)
            self.assertEqual(observed['actual_effect_trigger'], '미실행: 별도 전투 동작 검사')
            profile['stats'] = {**profile['stats'], 'max_hp': 105}
            with self.assertRaises(fleet.Failure):
                fleet.DeviceRun.validate_current_profile({'runtime_profile': profile}, accessory)
    def test_boxing_accepts_canonical_special_ids_rejects_other_characters(self):
        profile = {'base_stats': {'weight': 100}, 'stats': {'weight': 100},
                   'move_set_id': 'yu-ran.base', 'replacement_move_set': 'yu-ran.base',
                   'attack_ids': ['yu-ran-light-01', 'yu-ran.base-special-side', 'yu-ran.base-special-down', 'yu-ran.base-ultimate']}
        fleet.DeviceRun.validate_current_profile({'runtime_profile': profile}, 'fixture-boxing-gloves')
        for invalid in ('ja-hyun-light-01', 'nabi.base-special-down', 'yu-ranx-ultimate', 'yu-ran.baseX-ultimate'):
            profile['attack_ids'] = ['yu-ran-light-01', invalid]
            with self.assertRaises(fleet.Failure):
                fleet.DeviceRun.validate_current_profile({'runtime_profile': profile}, 'fixture-boxing-gloves')

    def test_current_boxing_and_ultimate_effect_reject_old_bonus_contract(self):
        profile = {'base_stats': {'weight': 100}, 'stats': {'weight': 100},
                   'move_set_id': 'ja-hyun.base', 'replacement_move_set': '', 'attack_ids': ['ja-hyun-light-01']}
        with self.assertRaises(fleet.Failure):
            fleet.DeviceRun.validate_current_profile({'runtime_profile': profile}, 'fixture-boxing-gloves')
        profile['combat_effects'] = [{'cause_id': 'fixture-ultimate-charm', 'kind': 3, 'trigger': 2, 'amount': 6}]
        with self.assertRaises(fleet.Failure):
            fleet.DeviceRun.validate_current_profile({'runtime_profile': profile}, 'fixture-ultimate-charm')

    def test_positive_evade_requires_both_actual_touch_edges_and_evasion(self):
        d = self.device([])
        d.touch_helper = self.output/'helper.jar'
        d.command = Mock()
        before = {'snapshot': {'fighters': [{'id': 'player', 'state': 'IDLE'}]}, 'touch_events': [], 'combat_events': []}
        after = {**before, 'touch': {'active': []}, 'combat_events': [{'id': 'fighter_state', 'fighter_id': 'player', 'seq': 1, 'state': 'EVADE'}]}
        def wait(predicate, **_args):
            state = before if not d.state else after
            self.assertTrue(predicate(state))
            d.state = state
            return state
        d.wait = wait
        d.node = Mock(side_effect=[{'x':.1,'y':.8}, {'x':.8,'y':.8}])
        d.center = Mock(side_effect=[(100,800), (800,800)])
        d.assert_touch_edges = Mock()
        with patch('android_touch.perform', return_value={'source': 'adb_touch_multi_pointer'}) as perform:
            observed = d.positive_evade()
        perform.assert_called_once_with(self.adb, d.touch_helper, (100,800), (800,800))
        self.assertEqual([call.args[0] for call in d.assert_touch_edges.call_args_list], ['move_right','evade'])
        self.assertEqual(observed['combat_state'], 'EVADE')
        self.assertIn('미실행', observed['human_multitouch_quality'])

    def test_manual_pending_preserves_measured_subchecks(self):
        d = self.device([])
        observed = {'actions': ['jump'], 'ultimate_after_ready': True, 'evade_positive': '미실행'}
        def measured():
            raise fleet.ManualPending('동시 터치 수동 검사 필요', observed)
        self.assertEqual(d.case('INPUT-01', measured), 'blocked')
        self.assertEqual(d.results[-1]['observed'], observed)
    def test_recoverable_case_failure_continues_independent_cases(self):
        d = Mock()
        d.output = self.output
        d.case.side_effect = ['pass', 'pass', 'pass', 'blocked', 'pass', 'pass', 'pass']
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'soak', 600, []))
        self.assertEqual(d.prepare.call_count, 2)
        d.soak.assert_called_once_with(600, [])
        d.mark.assert_not_called()
        self.assertEqual([call.args[0] for call in d.case.call_args_list], ['DEV-01', 'UI-01', 'OFF-01', 'INPUT-01', 'LIFE-01', 'OFF-02', 'MODE-01'])
    def test_failed_soak_can_recover_to_home_for_independent_lan(self):
        d = Mock()
        d.output = self.output
        d.case.return_value = 'pass'
        # DeviceRun.soak writes its own failed case and returns normally.
        d.soak.return_value = None
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'soak', 600, []))
        d.command.assert_called_once_with('autoplay', enabled=False)
        d.prepare.assert_called_once()
        d.tap.assert_called_once_with('로비')
        d.screen.assert_called_once_with('home')
        self.assertTrue(json.loads((self.output/'offline-cleanup.json').read_text())['lan_eligible'])
    def test_soak_cleanup_failure_prevents_lan_without_promoting_case(self):
        d = Mock()
        d.output = self.output
        d.case.return_value = 'pass'
        d.command.side_effect = fleet.Blocked('ADB 단절')
        self.assertFalse(fleet.offline(d, Path('game.apk'), 'soak', 600, []))
        evidence = json.loads((self.output/'offline-cleanup.json').read_text())
        self.assertFalse(evidence['lan_eligible'])
        d.mark.assert_not_called()
    def test_off_selection_only_recheck_has_fresh_prerequisites_and_unexecuted_other_cases(self):
        d = Mock()
        d.case.return_value = 'pass'
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'smoke', 0, [], selected_case='OFF-01'))
        self.assertEqual([call.args[0] for call in d.case.call_args_list], ['DEV-01', 'UI-01', 'OFF-01'])
        d.soak.assert_not_called()
        marks = [(call.args[0], call.args[1]) for call in d.mark.call_args_list]
        self.assertEqual(marks, [(case, '미실행') for case in fleet.CASES if case not in ('DEV-01', 'UI-01', 'OFF-01')])
    def test_runner_source_archive_hashes_remain_immutable_after_tools_change(self):
        source = self.output/'tools'
        source.mkdir()
        known = ['android_fleet.py', 'android_touch.py', 'android_fleet_touch/FleetTouch.java', 'android_fleet_auth_fixture.py']
        for name in known:
            target = source/name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text('original '+name)
        (source/'debug.keystore').write_text('private key')
        (source/'auth.env').write_text('private token')
        archive = self.output/'attempt-one'
        metadata = fleet.archive_runner_sources(archive, include_auth=True, source_root=source)
        for name in known:
            original_hash = fleet.hash_file(archive/'runner-source'/name)
            self.assertEqual(metadata['runner_source_files'][name], original_hash)
            (source/name).write_text('changed after launch')
            self.assertEqual(fleet.hash_file(archive/'runner-source'/name), original_hash)
        self.assertTrue((archive/'runner-source/.gdignore').exists())
        self.assertFalse((archive/'runner-source/debug.keystore').exists())
        self.assertFalse((archive/'runner-source/auth.env').exists())
        self.assertEqual(metadata['runner_tool_sha256'], metadata['runner_source_files']['android_fleet.py'])
        second = fleet.archive_runner_sources(self.output/'attempt-two', include_auth=False, source_root=source)
        self.assertNotIn('android_fleet_auth_fixture.py', second['runner_source_files'])
        self.assertNotEqual(metadata['runner_source_sha256'], second['runner_source_sha256'])
        with self.assertRaises(FileExistsError): fleet.archive_runner_sources(archive, source_root=source)

    def setup_mode_device(self, combat_failure=None, recovery_failure=False):
        d = self.device([])
        d.selected_mode = None
        d.attempted = []
        def command(op, **args):
            if op == 'select_config':
                mode = args['mode']
                d.selected_mode = mode
                d.attempted.append(mode)
                teams = ['alpha']*4+['beta']*4 if mode == 2 else ['']*(8 if mode == 1 else 2)
                d.state = {'screen': 'match', 'touch': {'active': []},
                           'snapshot': {'mode': mode, 'fighters': [{'id': str(i), 'team_id': team} for i,team in enumerate(teams)]}}
        def prepare():
            if recovery_failure and d.selected_mode == 1:
                raise fleet.Blocked('복귀 중 ADB 단절')
            d.state['screen'] = 'prepare'
        def result():
            if d.selected_mode == combat_failure:
                raise fleet.Failure('전투가 300초 안에 끝나지 않았습니다.')
            return {'winner_id': '0', 'winner_team_id': 'alpha' if d.selected_mode == 2 else ''}
        d.command = command
        d.prepare = prepare
        d.start_match = Mock()
        d.combat_result = result
        d.evidence = Mock()
        d.read = lambda: d.state
        return d
    def test_mode_solo_failure_preserves_observation_and_still_checks_team_story(self):
        d = self.setup_mode_device(combat_failure=1)
        self.assertEqual(d.case('MODE-01', d.modes), 'fail')
        self.assertEqual(d.attempted, [4,1,2,0])
        subcases = d.results[-1]['observed']['modes']
        self.assertEqual([r['status'] for r in subcases], ['pass','fail','pass','pass'])
        self.assertEqual(subcases[1]['observed']['initial_snapshot']['mode'], 1)
        self.assertIn('last_snapshot', subcases[1]['observed'])
        self.assertTrue(subcases[2]['observed']['return_to_prepare'])
        self.assertTrue(subcases[3]['observed']['entry'])
        self.assertNotIn('result', subcases[3]['observed'])
        for record in subcases:
            for key in ('schema_version','run_id','case_id','mode_case_id','device','step','expected','observed'):
                self.assertIn(key, record)
        self.assertEqual(json.loads((self.output/'mode-results.json').read_text())['modes'][1]['status'], 'fail')
    def test_modes_block_later_cases_only_when_recovery_fails(self):
        d = self.setup_mode_device(combat_failure=1, recovery_failure=True)
        self.assertEqual(d.case('MODE-01', d.modes), 'fail')
        self.assertEqual(d.attempted, [4,1])
        subcases = d.results[-1]['observed']['modes']
        self.assertEqual([r['status'] for r in subcases], ['pass','fail','blocked','blocked'])
        self.assertIn('recovery', subcases[1]['observed'])
    def test_modes_pass_requires_all_subcases_and_return_input_release(self):
        d = self.setup_mode_device()
        self.assertEqual(d.case('MODE-01', d.modes), 'pass')
        self.assertEqual([r['status'] for r in d.results[-1]['observed']['modes']], ['pass']*4)
    def test_mode_only_recheck_has_prerequisites_and_no_lan_or_soak(self):
        d = Mock()
        d.case.return_value = 'pass'
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'smoke', 0, [], selected_case='MODE-01'))
        self.assertEqual([call.args[0] for call in d.case.call_args_list], ['DEV-01','UI-01','MODE-01'])
        d.soak.assert_not_called()
        marks = {call.args[0]: call.args[1] for call in d.mark.call_args_list}
        self.assertEqual(marks['LAN-01'], '미실행')
        self.assertEqual(marks['SOAK-01'], '미실행')
        self.assertEqual(fleet.parser().parse_args(['--case','MODE-01']).case, 'MODE-01')

    def test_soak_only_scope_runs_preparation_positive_duration_and_input_cleanup(self):
        d = Mock()
        d.output = self.output
        d.case.return_value = 'pass'
        d.read.return_value = {'screen':'match'}
        jobs = [{'character':'ja-hyun','accessory':''}]
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'soak', 600, jobs, selected_case='SOAK-01'))
        self.assertEqual([call.args[0] for call in d.case.call_args_list], ['DEV-01','UI-01'])
        d.soak.assert_called_once_with(600,jobs)
        d.command.assert_called_once_with('autoplay',enabled=False)
        d.prepare.assert_called_once()
        d.tap.assert_called_once_with('로비')
        d.screen.assert_called_once_with('home')
        marks = {call.args[0]:call.args[1] for call in d.mark.call_args_list}
        self.assertNotIn('SOAK-01',marks)
        self.assertEqual(marks['MODE-01'],'미실행')
        self.assertEqual(marks['LAN-01'],'미실행')
    def test_selected_soak_failed_prerequisites_always_record_soak_blocked(self):
        for statuses in (['blocked'],['pass','fail']):
            d = Mock()
            d.case.side_effect = statuses
            self.assertFalse(fleet.offline(d,Path('game.apk'),'soak',600,[],selected_case='SOAK-01'))
            d.soak.assert_not_called()
            d.command.assert_not_called()  # Failed UI prerequisites cannot be promoted by screen recovery.
            marks = {call.args[0]:call.args[1] for call in d.mark.call_args_list}
            self.assertEqual(marks['SOAK-01'],'blocked')
            self.assertEqual(marks['LAN-01'],'미실행')
            self.assertEqual(marks['MODE-01'],'미실행')
    def test_selected_soak_failed_cleanup_is_not_promoted_to_completion(self):
        d = Mock()
        d.output = self.output
        d.case.return_value = 'pass'
        d.command.side_effect = fleet.Blocked('ADB 단절')
        self.assertFalse(fleet.offline(d,Path('game.apk'),'soak',600,[],selected_case='SOAK-01'))
        d.soak.assert_called_once_with(600,[])
        self.assertFalse(json.loads((self.output/'offline-cleanup.json').read_text())['lan_eligible'])
        self.assertTrue(any(call.args[0]=='SOAK-01' and call.args[1]=='blocked' for call in d.mark.call_args_list))
    def test_selected_soak_duration_defaults_and_smoke_recheck_limits(self):
        parse = fleet.parser()
        for mode,seconds in (('soak',600),('extended',1800)):
            self.assertEqual(fleet.execution_duration(parse.parse_args(['--case','SOAK-01','--suite',mode])),seconds)
        self.assertEqual(fleet.execution_duration(parse.parse_args(['--case','SOAK-01','--suite','soak','--duration','30'])),30)
        for argv in (['--case','SOAK-01'], ['--case','SOAK-01','--duration','600'],
                     ['--case','SOAK-01','--suite','soak','--duration','0'],
                     ['--case','SOAK-01','--suite','extended','--duration','-1'],
                     ['--case','SOAK-01','--suite','soak','--duration','nan'],
                     ['--case','SOAK-01','--suite','soak','--duration','inf']):
            with self.assertRaises(ValueError): fleet.execution_duration(parse.parse_args(argv))
        for case in ('OFF-01','LIFE-01','MODE-01','LAN-01'):
            self.assertEqual(fleet.execution_duration(parse.parse_args(['--case',case,'--suite','smoke'])),0)
            for extra in (['--suite','soak'],['--duration','1']):
                with self.assertRaises(ValueError): fleet.execution_duration(parse.parse_args(['--case',case]+extra))
    def test_selected_soak_main_never_starts_lan_even_with_explicit_bind(self):
        d = Mock()
        d.output = self.output/'fake-device'
        d.output.mkdir()
        d.alias = 'device-1'
        d.results,d.combos = [],[]
        d.read.return_value = {'screen':'home'}
        def mark(case,status,message):
            d.results.append({'case_id':case,'status':status,'message':message})
        def case(case_id,*_args):
            mark(case_id,'pass','fake unit observation')
            return 'pass'
        d.mark.side_effect = mark
        d.case.side_effect = case
        d.soak.side_effect = lambda *_args: mark('SOAK-01','pass','fake unit round')
        with patch.object(fleet,'run_process') as process, patch.object(fleet,'inspect_apk',return_value={'package':'com.example','activity':'Game'}), \
             patch.object(fleet,'ADB') as adb, patch.object(fleet,'DeviceRun',return_value=d), patch.object(fleet,'LanServer') as server:
            process.return_value.stdout = b'head'
            adb.return_value.inspect.return_value = {'ro.serialno':'physical-one'}
            result = fleet.main(['--case','SOAK-01','--suite','soak','--serial','one',
                                 '--lan-bind','192.168.1.2','--output',str(self.output/'runs')])
        self.assertEqual(result,0)
        server.assert_not_called()
        d.soak.assert_called_once()
        self.assertEqual(d.soak.call_args.args[0],600)
        artifact = json.loads(next((self.output/'runs').glob('*/results.json')).read_text())
        self.assertFalse(artifact['summary']['full_suite_executed'])
        self.assertIn('SOAK-01',artifact['summary']['scope'])
        self.assertTrue(all(r['status']=='미실행' for r in artifact['cases'] if r['case_id'].startswith('LAN-')))
    def test_selected_soak_preflight_error_records_unstarted_soak_blocked(self):
        with patch.object(fleet,'run_process') as process, patch.object(fleet,'inspect_apk',side_effect=fleet.Blocked('APK 검사 불가')):
            process.return_value.stdout = b'head'
            result = fleet.main(['--case','SOAK-01','--suite','extended','--serial','one','--output',str(self.output)])
        self.assertEqual(result,2)
        artifact = json.loads(next(self.output.glob('*/results.json')).read_text())
        self.assertEqual(artifact['metadata']['duration_seconds'],1800)
        self.assertTrue(any(r['case_id']=='SOAK-01' and r['status']=='blocked' for r in artifact['cases']))
        self.assertFalse(artifact['summary']['full_suite_executed'])

    def test_lan_recheck_runs_only_dev_ui_and_verifies_home_entry(self):
        d = Mock()
        d.output = self.output
        d.case.return_value = 'pass'
        d.read.return_value = {'screen': 'home'}
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'smoke', 0, [], selected_case='LAN-01'))
        self.assertEqual([call.args[0] for call in d.case.call_args_list], ['DEV-01', 'UI-01'])
        d.soak.assert_not_called()
        d.prepare.assert_not_called()
        d.screen.assert_called_once_with('home')
        marks = {call.args[0]: call.args[1] for call in d.mark.call_args_list}
        self.assertEqual(marks['OFF-01'], '미실행')
        self.assertEqual(marks['SOAK-01'], '미실행')
        self.assertNotIn('LAN-01', marks)
        self.assertNotIn('LAN-02', marks)
        self.assertNotIn('LAN-03', marks)
    def test_lan_recheck_summary_preserves_error_case_results(self):
        d = self.device([])
        for case in ('DEV-01', 'UI-01', 'LAN-01', 'LAN-03'):
            d.mark(case, 'pass', 'observed')
        d.mark('LAN-02', 'fail', 'actual error UI mismatch')
        summary = fleet.write_summary(self.output, 'test', {'selected_case': 'LAN-01'}, [d], [])
        self.assertEqual(summary['status'], 'fail')
        self.assertIn('LAN-01/02/03', summary['scope'])
        self.assertFalse(summary['full_suite_executed'])
        self.assertIn('actual error UI mismatch', (self.output/'summary.md').read_text())
    def test_lan_pair_does_not_enter_ui_before_both_apps_recovered_home(self):
        host, guest, server = Mock(), Mock(), Mock()
        host.read.return_value = {'screen': 'home'}
        guest.read.return_value = {'screen': 'match'}
        with patch.object(fleet, '_lan_login') as login, self.assertRaises(fleet.Blocked):
            fleet._pair_join(host, guest, server)
        login.assert_not_called()
        host.tap.assert_not_called()
        guest.tap.assert_not_called()

    def test_failed_selected_setup_keeps_unselected_cases_unexecuted(self):
        d = Mock()
        d.case.return_value = 'blocked'
        self.assertFalse(fleet.offline(d, Path('game.apk'), 'smoke', 0, [], selected_case='OFF-01'))
        marks = {call.args[0]: call.args[1] for call in d.mark.call_args_list}
        self.assertEqual(marks['OFF-01'], 'blocked')
        self.assertEqual(marks['SOAK-01'], '미실행')
        self.assertEqual(marks['LAN-01'], '미실행')
    def test_selected_case_summary_labels_limited_scope(self):
        d = self.device([])
        for case in ('DEV-01', 'UI-01', 'OFF-01'):
            d.mark(case, 'pass', 'observed')
        summary = fleet.write_summary(self.output, 'test', {'selected_case': 'OFF-01'}, [d], [])
        self.assertEqual(summary['status'], 'pass')
        self.assertFalse(summary['full_suite_executed'])
        self.assertIn('독립 재검사', summary['scope'])
        self.assertIn('다른 사례의 통과를 뜻하지 않습니다', (self.output/'summary.md').read_text())

    def test_recheck_rejects_soak_time_before_device_operations(self):
        with patch('sys.stderr'), self.assertRaises(SystemExit):
            fleet.main(['--case', 'OFF-01', '--suite', 'soak'])
        self.assertEqual(fleet.parser().parse_args(['--case', 'OFF-01']).case, 'OFF-01')

    def test_failed_recovery_blocks_later_observations(self):
        d = Mock()
        d.case.side_effect = ['pass', 'fail']
        d.command.side_effect = fleet.Blocked('연결 단절')
        self.assertFalse(fleet.offline(d, Path('game.apk'), 'soak', 600, []))
        d.soak.assert_not_called()
        self.assertIn('SOAK-01', [call.args[0] for call in d.mark.call_args_list])
    def test_v1_server_uses_snapshot_without_api_fixture_or_credentials(self):
        server = fleet.LanServer('192.168.1.2', '192.168.1.0/24', 7777, 8888, self.output, 'godot', 'run', '/tmp/snapshot', 1)
        process = Mock()
        process.poll.return_value = None
        def start(args, **kwargs):
            kwargs['stdout'].write(b'FOREST_ARENA_LAN_READY FAH1|ws://192.168.1.2:7777|1\n')
            kwargs['stdout'].flush()
            return process
        with patch.object(fleet.subprocess, 'Popen', side_effect=start) as spawn, \
             patch.dict(fleet.os.environ, {'FOREST_ARENA_SERVICE_TOKEN': 'external', 'FOREST_ARENA_API_BASE_URL': 'external'}), \
             patch('android_fleet_auth_fixture.GuestFixture') as fixture:
            server.start()
        fixture.assert_not_called()
        self.assertEqual(spawn.call_args.args[0][3], '/tmp/snapshot')
        self.assertNotIn('FOREST_ARENA_SERVICE_TOKEN', spawn.call_args.kwargs['env'])
        self.assertNotIn('FOREST_ARENA_API_BASE_URL', spawn.call_args.kwargs['env'])
        server.stream.close()
    def test_protocol_peer_handles_godot_id_ping_mask_and_cleanup(self):
        server = Mock(protocol=1,bind='127.0.0.1',port=1)
        sock = Mock()
        message = json.dumps({'type':'joined','slot':2}).encode()
        key = b'1234'
        masked = bytes(value^key[i%4] for i,value in enumerate(message))
        frames = b'\x82\x04ID42'+b'\x89\x01P'+bytes([0x82,0x80|len(masked)])+key+masked
        with patch.object(fleet.socket,'create_connection',return_value=sock), patch.object(fleet,'_websocket_upgrade',return_value=frames):
            peer = fleet.ProtocolPeer(server)
        self.assertEqual(peer.receive_until(lambda m:m.get('type')=='joined')['slot'],2)
        pong = sock.sendall.call_args.args[0]
        self.assertEqual(pong[0],0x8a)
        self.assertTrue(pong[1]&0x80)
        peer.close()
        peer.close()
        sock.close.assert_called_once()
    def test_protocol_peer_eof_oversize_and_cancel_are_bounded(self):
        server = Mock(protocol=1,bind='127.0.0.1',port=1)
        for frame in (b'\x82\x7e\x20\x01', b'\x88\x00'):
            sock = Mock()
            with patch.object(fleet.socket,'create_connection',return_value=sock), patch.object(fleet,'_websocket_upgrade',return_value=frame):
                peer = fleet.ProtocolPeer(server)
            with self.assertRaises(fleet.Failure): peer.receive_until(lambda _m:False)
            peer.close()
        sock = Mock()
        sock.recv.return_value = b''
        with patch.object(fleet.socket,'create_connection',return_value=sock), patch.object(fleet,'_websocket_upgrade',return_value=b''):
            peer = fleet.ProtocolPeer(server)
        with self.assertRaisesRegex(fleet.Failure,'socket 종료'): peer.receive_until(lambda _m:False)
        with patch.object(fleet.CANCELLED,'is_set',return_value=True), self.assertRaises(fleet.Blocked):
            peer.receive_until(lambda _m:False)
        peer.close()
    def test_capacity_guest_occupies_only_slot2_and_closes_after_error(self):
        server = Mock(protocol=2)
        peer = Mock()
        peer.receive_until.side_effect = [{'type':'joined','slot':2,'reconnect_token':'private'}, {'type':'match_start','slot':2}, {'type':'match_end'}]
        with patch.object(fleet,'_protocol_auth',return_value={'access_token':'private'}), patch.object(fleet,'ProtocolPeer',return_value=peer):
            guest = fleet.CapacityGuest(server,'FA2|http://127.0.0.1:1|ws://127.0.0.1:2|ABCDEFGH|2').start()
        self.assertEqual(guest.observed['slot'],2)
        self.assertEqual(peer.send.call_args_list[0].args[0]['selection']['schema_version'],1)
        self.assertFalse(guest.observed['actual_apk'])
        self.assertFalse(guest.observed['combat_input_sent'])
        self.assertNotIn('private',json.dumps(guest.observed))
        guest.close()
        self.assertEqual([call.args[0]['type'] for call in peer.send.call_args_list],['join_room','leave'])
        peer.close.assert_called_once()
        rejected = Mock()
        rejected.receive_until.return_value = {'type':'error','code':'room_full'}
        with patch.object(fleet,'_protocol_auth',return_value={}), patch.object(fleet,'ProtocolPeer',return_value=rejected):
            fixture = fleet.CapacityGuest(Mock(protocol=1),'FA1|ws://127.0.0.1:1|ABCDEFGH|1')
            with self.assertRaises(fleet.Failure): fixture.start()
        rejected.close.assert_called_once()
    def room_full_ui_devices(self, show_error=True):
        host,guest = Mock(),Mock()
        events = []
        for alias,device in (('host-apk',host),('guest-apk',guest)):
            device.alias = alias
            device.state = {'screen':'lan_menu','match_generation':4,'touch':{'active':[]},'boot_id':alias+'-boot','msec':100,'foreground':True}
            device.node.return_value = {'id':'lan-input'}
            device.read.side_effect = lambda d=device:d.state
            def screen(expected,d=device):
                self.assertEqual(d.state['screen'],expected)
                return d.state
            device.screen.side_effect = screen
            def wait(predicate,d=device,**_kwargs):
                self.assertTrue(predicate(d.state))
                return d.state
            device.wait.side_effect = wait
            def tap(text,d=device):
                events.append((d.alias,text))
                d.state = {**d.state,'msec':d.state['msec']+300}
                if text=='방 만들기': d.state['screen']='lan_host'
                elif text=='초대 코드로 참가': d.state['screen']='lan_join'
                elif text=='방 생성': d.state.update(screen='lan_waiting',lan_invite='FA1|ws://127.0.0.1:1|ABCDEFGH|1')
                elif text=='방 참가':
                    d.state.update(screen='lan_menu',last_lan_error='room_full',ui=[{'text':'LAN 연결 실패: 방이 가득 참' if show_error else 'unrelated text'}])
                elif text=='대전 나가기': d.state['screen']='lan_leave_confirm' if d.state['screen']=='lan_match' else 'lan_menu'
                elif text=='방 닫기': d.state['screen']='lan_menu'
                return d.state
            device.tap.side_effect = tap
            device.assert_released = Mock(side_effect=lambda state,*_args:fleet.DeviceRun.assert_released(state))
        host.wait_new_match.side_effect = lambda *_args,**_kwargs: host.state.update(screen='lan_match')
        return host,guest,events
    def test_full_room_case_uses_actual_other_apk_join_ui_and_menu_return(self):
        host,guest,events = self.room_full_ui_devices()
        server = Mock(protocol=1,code='FAH1|ws://127.0.0.1:1|1')
        fixture = Mock(observed={'source':'protocol_capacity_fixture','slot':2,'actual_apk':False,'combat_input_sent':False})
        with patch.object(fleet,'CapacityGuest',return_value=fixture):
            observed = fleet._room_full_apk_ui(host,guest,server)
        self.assertIn(('host-apk','방 생성'),events)
        self.assertIn(('guest-apk','방 참가'),events)
        self.assertEqual(guest.state['screen'],'lan_menu')
        self.assertEqual(host.state['screen'],'lan_menu')
        self.assertEqual(observed['actual_error_ui_device'],'guest-apk')
        self.assertEqual(observed['error'],'room_full')
        self.assertEqual(observed['error_event'],'room_full')
        self.assertEqual(observed['status'],'blocked')
        self.assertEqual(observed['error_event_status'],'pass')
        self.assertEqual(observed['menu_return_status'],'pass')
        self.assertEqual(observed['error_notice_visual']['reason'],'ManualPending')
        self.assertIn('미확인',observed['actual_error_text_visual'])
        self.assertFalse(observed['capacity_fixture']['actual_apk'])
        self.assertEqual(guest.command.call_args_list[-1].kwargs['value'],'FA1|ws://127.0.0.1:1|ABCDEFGH|1')
        fixture.close.assert_called_once()
    def test_full_room_frozen_label_omission_preserves_error_capture_before_menu(self):
        host,guest,_events = self.room_full_ui_devices(show_error=False)
        fixture = Mock()
        captures = []
        guest.evidence.side_effect = lambda label:captures.append((label,dict(guest.state)))
        with patch.object(fleet,'CapacityGuest',return_value=fixture):
            observed = fleet._room_full_apk_ui(host,guest,Mock(protocol=1,code='FAH1|ws://127.0.0.1:1|1'))
        self.assertIn('미확인',observed['actual_error_text_visual'])
        self.assertEqual(captures[0][0],'room-full-error-event')
        self.assertEqual(captures[0][1]['last_lan_error'],'room_full')
        self.assertEqual(captures[0][1]['ui'][0]['text'],'unrelated text')
        fixture.close.assert_called_once()
        self.assertEqual(host.state['screen'],'lan_menu')

    def test_all_lan_error_captures_before_menu_with_named_files_and_visual_pending(self):
        cases = [('invalid_invite_code','invalid-code-error'),('room_not_found','missing-room-error'),
                 ('connection_lost','server-off-error'),('room_full','room-full-error-event')]
        for error,label in cases:
            with self.subTest(error=error):
                events = []
                state = {'boot_id':'boot','msec':101,'foreground':True,'screen':'lan_menu','last_lan_error':error,'touch':{'active':[]}}
                d = self.device([state])
                d.case_id = 'LAN-02'
                d.adb.screenshot = lambda path:(events.append(('capture',d.state['last_lan_error'])),path.write_bytes(b'unit-test-placeholder'))
                def menu(device):
                    events.append(('menu',device.state['last_lan_error']))
                    device.state = {**device.state,'last_lan_error':''}
                with patch.object(fleet,'_menu',side_effect=menu):
                    observed = fleet._lan_error_apk_ui(d,{'boot_id':'boot','msec':100},(error,),label)
                self.assertEqual(events,[('capture',error),('menu',error)])
                self.assertEqual(observed['error_event_status'],'pass')
                self.assertEqual(observed['menu_return_status'],'pass')
                self.assertEqual(observed['status'],'blocked')
                visual = observed['error_notice_visual']
                self.assertEqual(visual['reason'],'ManualPending')
                self.assertEqual(visual['evidence_label'],label)
                for filename in visual['evidence_files'].values():
                    self.assertTrue((self.output/filename).exists())
                    self.assertIn(label,filename)
                captured = json.loads((self.output/visual['evidence_files']['json']).read_text())
                self.assertEqual(captured['last_lan_error'],error)

    def test_lan_error_capture_rejects_stale_background_wrong_boot_screen_or_error(self):
        state = {'boot_id':'boot','msec':101,'foreground':True,'screen':'lan_menu','last_lan_error':'room_not_found','touch':{'active':[]}}
        for changes in ({'msec':100},{'boot_id':'old-boot'},{'foreground':False},{'screen':'lan_join'},{'last_lan_error':'room_full'}):
            with self.subTest(changes=changes):
                d = self.device([{**state,**changes}])
                d.evidence = Mock()
                with patch.object(fleet,'_menu') as menu, self.assertRaisesRegex(fleet.Failure,'시간 초과'):
                    fleet._lan_error_apk_ui(d,{'boot_id':'boot','msec':100},('room_not_found',),'missing-room-error')
                d.evidence.assert_not_called()
                menu.assert_not_called()
                self.assertLess(self.clock.now,1.3)

    def test_lan_error_capture_release_failure_keeps_pre_return_evidence(self):
        d = self.device([{'boot_id':'boot','msec':101,'foreground':True,'screen':'lan_menu','last_lan_error':'connection_lost','touch':{'active':['light']}}])
        d.case_id = 'LAN-02'
        with patch.object(fleet,'_menu'), self.assertRaisesRegex(fleet.Failure,'입력 고착'):
            fleet._lan_error_apk_ui(d,{'boot_id':'boot','msec':100},('connection_lost',),'server-off-error')
        capture = list(self.output.glob('*server-off-error.json'))
        self.assertEqual(len(capture),1)
        self.assertEqual(json.loads(capture[0].read_text())['last_lan_error'],'connection_lost')

    @staticmethod
    def lan_motion(msec,tick,state='RUN',x=20,vx=150,**changes):
        value = {'boot_id':'lan-boot','msec':msec,'foreground':True,'screen':'lan_match',
                 'connected':True,'peer_connected':True,'reconnecting':False,'lan_slot':1,
                 'match_generation':4,'autocontrol':True,'touch':{'active':[]},'snapshot':{'tick':tick,'fighters':[
                     {'id':'lan_host','state':state,'position':{'x':x,'y':100},'velocity':{'x':vx,'y':0},
                      'current_hp':100,'stocks':3,'input_direction':0}]}}
        value.update(changes)
        return value

    def motion_device(self,states):
        d = self.device(states)
        d.command = Mock(return_value=self.lan_motion(101,11,state='IDLE',x=0,vx=0,autocontrol=False))
        d.case_id = 'LAN-03'
        return d

    def test_lan_before_interrupt_requires_new_neutral_then_two_run_positions_not_renderer_input(self):
        d = self.motion_device([self.lan_motion(100,10,state='IDLE',x=0,vx=0,autocontrol=False),
                                self.lan_motion(101,11,state='IDLE',x=0,vx=0,autocontrol=False),
                                self.lan_motion(102,12,x=1),self.lan_motion(103,13,x=3)])
        result = fleet._lan_before_interrupt(d,10,timeout=1)
        self.assertEqual(result['movement'],'pass')
        self.assertEqual([s['tick'] for s in result['samples']],[12,13])
        self.assertFalse(result['renderer_input_direction_used'])
        self.assertIn('미확인',result['server_nonzero_input'])
        self.assertEqual(d.command.call_args_list[0].kwargs,{'enabled':False})
        self.assertEqual(d.command.call_args_list[1].kwargs,{'enabled':True})
        self.assertTrue(list(self.output.glob('*debug-movement.json')))

    def test_lan_before_interrupt_rejects_stale_background_new_boot_result_and_knockback(self):
        invalid = [self.lan_motion(102,12,state='HITSTUN'), self.lan_motion(101,12),
                   self.lan_motion(102,11), self.lan_motion(102,12,foreground=False),
                   self.lan_motion(102,12,boot_id='another-boot'), self.lan_motion(102,12,screen='lan_result'),
                   self.lan_motion(102,12,connected=False),self.lan_motion(102,12,match_generation=5)]
        for state in invalid:
            with self.subTest(state=state):
                d = self.motion_device([self.lan_motion(100,10,state='IDLE',x=0,vx=0,autocontrol=False),
                                        self.lan_motion(101,11,state='IDLE',x=0,vx=0,autocontrol=False),state])
                with self.assertRaisesRegex(fleet.Blocked,'이동 미확인'):
                    fleet._lan_before_interrupt(d,65,timeout=.3)
                self.assertEqual(d.command.call_args_list[-1].kwargs,{'enabled':False})
                self.assertEqual(d.case_observations['before_interrupt_65']['movement'],'미확인')

    def test_lan_movement_duplicate_sample_and_unchanged_position_do_not_pass(self):
        for last in (self.lan_motion(102,12,x=1),self.lan_motion(103,13,x=1),self.lan_motion(103,13,x=0,vx=-150)):
            with self.subTest(last=last):
                d = self.motion_device([self.lan_motion(100,10,state='IDLE',x=0,vx=0,autocontrol=False),
                                        self.lan_motion(101,11,state='IDLE',x=0,vx=0,autocontrol=False),
                                        self.lan_motion(102,12,x=1),last])
                with self.assertRaises(fleet.Blocked): fleet._lan_before_interrupt(d,10,timeout=.6)

    def test_lan_movement_rejects_damage_and_zero_stocks(self):
        for field,value in (('current_hp',90),('stocks',0)):
            last = self.lan_motion(103,13,x=3)
            last['snapshot']['fighters'][0][field] = value
            d = self.motion_device([self.lan_motion(100,10,state='IDLE',x=0,vx=0,autocontrol=False),
                                    self.lan_motion(101,11,state='IDLE',x=0,vx=0,autocontrol=False),
                                    self.lan_motion(102,12,x=1),last])
            with self.assertRaises(fleet.Blocked): fleet._lan_before_interrupt(d,10,timeout=.6)

    def test_lan_interrupt_orders_active_movement_interrupt_disable_and_new_server_reset(self):
        for seconds in (10,65):
            host,guest,server = Mock(),Mock(),Mock()
            host.assert_released = Mock()
            host.state = self.lan_motion(105,15,interrupt_active=True,connected=False,autocontrol=False)
            guest.state = {'boot_id':'guest-boot','msec':105,'screen':'lan_match','peer_connected':False}
            guest.read.return_value = {'boot_id':'guest-boot','msec':100}
            calls = []
            host.command.side_effect = lambda op,**args:calls.append((op,args))
            host.wait.side_effect = lambda predicate,**_kwargs: host.state if predicate(host.state) else self.fail('host predicate')
            guest.wait.side_effect = lambda predicate,**_kwargs: guest.state if predicate(guest.state) else self.fail('guest predicate')
            reset = {'slot':1,'tick':14,'input_direction':0,'buffered_action':''}
            server.input_resets.side_effect = [[],[reset],[reset]]
            movement = {'samples':[{'boot_id':'lan-boot','msec':103,'tick':13}]}
            with patch.object(fleet,'_lan_before_interrupt',return_value=movement) as before:
                observed = fleet._lan_interrupt_with_movement(host,guest,server,seconds)
            before.assert_called_once_with(host,seconds)
            self.assertEqual(calls,[('interrupt',{'seconds':seconds}),('autoplay',{'enabled':False})])
            self.assertEqual(observed['server_input_resets'],[reset])
            self.assertTrue(observed['peer_offline'])

    def test_lan_interrupt_rejects_old_or_non_neutral_server_reset(self):
        for record,message in (({'slot':1,'tick':12,'input_direction':0,'buffered_action':''},'시간 초과'),
                               ({'slot':1,'tick':14,'input_direction':1,'buffered_action':''},'불일치')):
            with self.subTest(record=record):
                host = self.device([self.lan_motion(105,15,interrupt_active=True,connected=False,autocontrol=False)])
                host.command = Mock()
                guest = Mock()
                guest.read.return_value = {'boot_id':'guest-boot','msec':100}
                guest.wait.side_effect = lambda predicate,**_kwargs: self.assertTrue(predicate({'boot_id':'guest-boot','msec':105,'screen':'lan_match','peer_connected':False}))
                server = Mock()
                old = {'slot':1,'tick':1,'input_direction':0,'buffered_action':''}
                server.input_resets.side_effect = lambda: [old] if server.input_resets.call_count==1 else [old,record]
                with patch.object(fleet,'_lan_before_interrupt',return_value={'samples':[{'boot_id':'lan-boot','msec':103,'tick':13}]}), self.assertRaisesRegex(fleet.Failure,message):
                    fleet._lan_interrupt_with_movement(host,guest,server,10)
                self.assertEqual(host.command.call_args_list[-1].kwargs,{'enabled':False})

    def test_lan_interrupt_rejects_stale_other_apk_offline_snapshot(self):
        host = self.device([self.lan_motion(105,15,interrupt_active=True,connected=False,autocontrol=False)])
        host.command = Mock()
        guest = fleet.DeviceRun(FakeADB([{'boot_id':'guest-boot','msec':100,'screen':'lan_match','peer_connected':False}]),'guest','run',self.output,'Game',clock=self.clock.time,sleep=self.clock.sleep)
        with patch.object(fleet,'_lan_before_interrupt',return_value={'samples':[{'boot_id':'lan-boot','msec':103,'tick':13}]}), self.assertRaisesRegex(fleet.Failure,'새 단절 표시'):
            fleet._lan_interrupt_with_movement(host,guest,Mock(input_resets=Mock(return_value=[])),65)

    def test_v1_full_room_probe_sends_v1_selection_without_auth(self):
        import struct
        server = fleet.LanServer('192.168.1.2', '192.168.1.0/24', 7777, 8888, self.output, 'godot', 'run', protocol=1)
        sock = Mock()
        error = json.dumps({'type': 'error', 'code': 'room_full'}).encode()
        with patch.object(fleet.socket, 'create_connection', return_value=sock), \
             patch.object(fleet, '_websocket_upgrade', return_value=bytes([0x82, len(error)]) + error), \
             patch('urllib.request.urlopen') as http:
            result = fleet._third_guest_rejection(server, 'FA1|ws://192.168.1.2:7777|ABCDEFGH|1')
        http.assert_not_called()
        frame = sock.sendall.call_args.args[0]
        length = frame[1] & 127
        offset = 2
        if length == 126:
            length = struct.unpack('!H', frame[2:4])[0]
            offset = 4
        mask = frame[offset:offset+4]
        message = json.loads(bytes(v ^ mask[i%4] for i,v in enumerate(frame[offset+4:])))
        self.assertEqual(message['protocol_version'], 1)
        self.assertEqual(message['room_code'], 'ABCDEFGH')
        self.assertNotIn('access_token', message)
        self.assertEqual(result['source'], 'protocol_v1_probe')
        sock.close.assert_called_once()

    def test_source_manifest_preserves_token_filename_hashes_but_redacts_private_metadata(self):
        manifest = {'files': {'server/api/tokens.ts': 'a'*64, 'server/game/token_verifier.gd': 'b'*64},
                    'access_token': 'actual-private-token', 'nested': {'reconnect_token': 'actual-reconnect-token'},
                    'log': 'Authorization Bearer actualsecret'}
        destination = self.output/'source-manifest.json'
        fleet.dump_source_manifest(destination, manifest)
        saved = json.loads(destination.read_text())
        self.assertEqual(saved['files'], manifest['files'])
        self.assertEqual(saved['access_token'], '[redacted]')
        self.assertEqual(saved['nested']['reconnect_token'], '[redacted]')
        self.assertNotIn('actualsecret', destination.read_text())
        self.assertEqual(manifest['access_token'], 'actual-private-token')
        self.assertEqual(fleet.redact(manifest)['files']['server/api/tokens.ts'], '[redacted]')
    def test_source_manifest_rejects_non_sha_values_and_unsafe_paths_before_writing(self):
        destination = self.output/'source-manifest.json'
        for invalid in ('real-token-content', 'a'*63, 'a'*65, 'A'*64, None, 123, {'hash':'a'*64}):
            with self.assertRaises(fleet.Failure):
                fleet.dump_source_manifest(destination, {'files': {'server/api/tokens.ts': invalid}})
            self.assertFalse(destination.exists())
        for invalid in ('../secret', '/absolute/path', 'path/../secret', 'path//source', 'path\\source', 'path\nsource', ''):
            with self.assertRaises(fleet.Failure):
                fleet.dump_source_manifest(destination, {'files': {invalid: 'a'*64}})
            self.assertFalse(destination.exists())
        with self.assertRaises(fleet.Failure):
            fleet.source_manifest_metadata({'snapshot_root':'/tmp/source','git_head':'a'*40,'files':{'file':'not-sha'}}, '/tmp/source')

    def test_source_manifest_identifies_original_dirty_source_not_parent_git(self):
        manifest = {'snapshot_root': '/tmp/snapshot', 'source_root': '/tmp/original', 'git_head': 'a'*40,
                    'git_status': ' M asset.png', 'files': {'asset.png': 'b'*64, 'app.gd': 'c'*64}}
        metadata = fleet.source_manifest_metadata(manifest, Path('/tmp/snapshot'))
        self.assertEqual(metadata['code_version'], 'a'*40)
        self.assertTrue(metadata['code_dirty'])
        self.assertEqual(metadata['source_file_count'], 2)
        reversed_manifest = {**manifest, 'files': dict(reversed(list(manifest['files'].items())))}
        self.assertEqual(metadata['source_files_sha256'], fleet.source_manifest_metadata(reversed_manifest, '/tmp/snapshot')['source_files_sha256'])
        with self.assertRaises(fleet.Failure): fleet.source_manifest_metadata(manifest, '/tmp/other')
        with self.assertRaises(fleet.Failure): fleet.source_manifest_metadata({**manifest, 'files': {}}, '/tmp/snapshot')

    def test_explicit_project_and_lan_protocol_default_v6_preserves_v1(self):
        args = fleet.parser().parse_args(['--project-root', '/tmp/snapshot', '--lan-protocol', '1'])
        self.assertEqual(args.project_root, Path('/tmp/snapshot'))
        self.assertEqual(args.lan_protocol, 1)
        self.assertEqual(fleet.parser().parse_args([]).lan_protocol, 6)
        v1 = fleet.LanServer('192.168.1.2', '192.168.1.0/24', 7777, 8888, self.output, 'godot', 'run', '/tmp/snapshot', 1)
        self.assertEqual(v1.code, 'FAH1|ws://192.168.1.2:7777|1')
        self.assertEqual(v1.project_root, Path('/tmp/snapshot'))
    def test_v1_ui_join_skips_v2_auth_screens(self):
        d = Mock()
        d.node.return_value = {'id': 'native-input'}
        with patch.object(fleet, '_menu'):
            fleet._lan_login(d, 'join', 'FA1|ws://192.168.1.2:7777|ABCDEFGH|1', 1)
        d.screen.assert_called_once_with('lan_join')
        self.assertEqual([call.args[0] for call in d.tap.call_args_list], ['초대 코드로 참가', '방 참가'])

    def test_soak_summary_requires_completion_on_every_selected_device(self):
        first = self.device([])
        first.mark('SOAK-01','pass','one complete round')
        second = self.device([])
        second.alias = 'device-2'
        second.mark('DEV-01','pass','connected')
        second.mark('SOAK-01','미실행','legitimate duration cutoff')
        for mode in ('soak','extended'):
            summary = fleet.write_summary(self.output,'test',{'mode':mode},[first,second],[])
            self.assertEqual(summary['status'],'blocked')
        second.mark('SOAK-01','pass','round completed')
        self.assertEqual(fleet.write_summary(self.output,'test',{'mode':'soak'},[first,second],[])['status'],'pass')
        second.mark('SOAK-01','fail','stall')
        self.assertEqual(fleet.write_summary(self.output,'test',{'mode':'soak'},[first,second],[])['status'],'fail')
    def test_option_unfocused_popup_first_down_establishes_focus(self):
        node = {'id':'prepare/choice/장신구','x':.5,'y':.5,'selected':4,'options':[{'id':str(i)} for i in range(5)]}
        def state(visible,focus,selected=4):
            return {'screen':'prepare','ui':[{**node,'popup_visible':visible,'popup_focused':focus,'selected':selected}]}
        d = self.device([state(False,-1),state(True,-1),state(True,0),state(True,2),state(False,-1,2)])
        d.state = {'screen':'prepare'}
        d.node = lambda **_kwargs: node
        d.select_option('장신구','2')
        keys = [c[-1] for c in self.adb.commands if c[:2] == ['input','keyevent']]
        self.assertEqual(keys,['20','20','20','66'])
        self.assertEqual(d.state['ui'][0]['selected'],2)
    def test_option_uses_observed_popup_focus_instead_of_selected(self):
        node = {'id':'prepare/choice/장신구','x':.5,'y':.5,'selected':0,'options':[{'id':str(i)} for i in range(5)]}
        def state(visible,focus,selected=0):
            return {'screen':'prepare','ui':[{**node,'popup_visible':visible,'popup_focused':focus,'selected':selected}]}
        d = self.device([state(False,-1),state(True,3),state(True,1),state(False,-1,1)])
        d.state = {'screen':'prepare'}
        d.node = lambda **_kwargs: node
        d.select_option('장신구','1')
        keys = [c[-1] for c in self.adb.commands if c[:2] == ['input','keyevent']]
        self.assertEqual(keys,['19','19','66'])
    def test_option_unobserved_popup_never_sends_enter(self):
        node = {'id':'prepare/choice/장신구','x':.5,'y':.5,'selected':0,'options':[{'id':'0'}]}
        d = self.device([{'screen':'prepare','ui':[node]}])
        d.state = {'screen':'prepare'}
        d.node = lambda **_kwargs: node
        with self.assertRaisesRegex(fleet.Failure,'선택 목록 열기'): d.select_option('장신구','0')
        self.assertFalse(any(c[:2] == ['input','keyevent'] for c in self.adb.commands))
    def test_global_and_mark_case_records_have_complete_envelope(self):
        d = self.device([])
        d.mark('UI-01','blocked','unavailable')
        self.assertIn('step',d.results[0])
        fleet.write_summary(self.output,'test-run',{},[d],[{'case_id':'DEV-01','status':'blocked','message':'no devices'}])
        cases = json.loads((self.output/'results.json').read_text())['cases']
        for case in cases:
            for field in ('schema_version','run_id','device','case_id','step','expected','observed'):
                self.assertIn(field,case)
        self.assertEqual(cases[0]['device'],'전체')
    def test_server_reset_log_ignores_other_records_and_corrupt_lines(self):
        server = fleet.LanServer('127.0.0.1','127.0.0.0/8',1,2,self.output,'godot','run')
        (self.output/'server.raw').write_text('FOREST_ARENA_QA_LAN_INPUT_RESET bad\nFOREST_ARENA_QA_LAN_INPUT_RESET {"slot":1,"tick":30,"input_direction":0,"buffered_action":""}\n')
        self.assertEqual(server.input_resets(),[{'slot':1,'tick':30,'input_direction':0,'buffered_action':''}])

    def test_install_timeout_is_separate_from_screen_and_match(self):
        args = fleet.parser().parse_args(['--install-timeout','450'])
        self.assertEqual(args.install_timeout,450)
        self.assertEqual(args.screen_timeout,30)
        self.assertEqual(args.match_timeout,300)
        d = self.device([])
        self.assertEqual(d.install_timeout,600)

    def test_android_zero_exit_error_stdout_is_not_accepted(self):
        adb = fleet.ADB('adb','phone','com.example')
        for output in ('Error type 3\nError: Activity class does not exist.', 'java.lang.SecurityException: not exported', 'Status: timeout'):
            with patch.object(adb,'shell',side_effect=['',output]), self.assertRaises(fleet.Failure):
                adb.launch('Game','safe_run','device-1')

    def test_adapter_marker_required_before_install(self):
        apk = self.output/'ordinary-debug.apk'
        apk.write_bytes(b'fixture')
        from types import SimpleNamespace
        ordinary_manifest = '    E: application (line=24)\n      A: android:debuggable(0x0101000f)=(type 0x12)0xffffffff\n'
        with patch.object(fleet,'run_process') as process:
            process.side_effect = [SimpleNamespace(returncode=0,stdout=b"package: name='com.example'\nlaunchable-activity: name='Game'"), SimpleNamespace(returncode=0,stdout=ordinary_manifest.encode())]
            with self.assertRaisesRegex(fleet.Blocked,'adapter'): fleet.inspect_apk(apk,'aapt')
        marked = ordinary_manifest+'      E: meta-data (line=70)\n        A: android:name(0x01010003)="org.forest_arena.qa_launch_adapter"\n        A: android:value(0x01010024)="1"\n'
        self.assertTrue(fleet.has_launch_adapter_marker(marked))
        self.assertFalse(fleet.has_launch_adapter_marker(marked.replace('="1"','="0"')))

    def test_source_apk_changed_before_install_blocks_without_mutation(self):
        d = self.device([])
        apk = self.output/'debug.apk'; apk.write_bytes(b'new')
        d.apk_sha256 = fleet.hash_file(apk)
        apk.write_bytes(b'changed')
        with self.assertRaisesRegex(fleet.Blocked,'원본 APK'): d.setup(apk)
        self.assertEqual(self.adb.commands,[])
    def test_source_apk_changed_during_install_blocks_before_launch(self):
        d = self.device([])
        apk = self.output/'debug.apk'; apk.write_bytes(b'before')
        d.apk_sha256 = fleet.hash_file(apk)
        self.adb.inspect = lambda: {}
        self.adb.original_store_hashes = lambda: {}
        self.adb.run = lambda *_args, **_kwargs: apk.write_bytes(b'after')
        with self.assertRaisesRegex(fleet.Blocked,'설치 중'): d.setup(apk)
        self.assertNotIn('launch', self.adb.commands)
    def test_installed_apk_hash_mismatch_blocks(self):
        d = self.device([])
        d.apk_sha256 = 'a'*64
        self.adb.shell = lambda *args, **kwargs: 'package:/data/app/~~build/com.example-ID/base.apk' if args[0]=='pm' else 'b'*64+'  /data/app/~~build/com.example-ID/base.apk'
        with self.assertRaisesRegex(fleet.Blocked,'해시가 다릅니다'): d.verify_installed_apk()
        self.assertEqual(d.apk_identity['installed'],'b'*64)

    def test_attack_family_rejects_swapped_actions(self):
        d = self.device([])
        self.assertTrue(d.attack_family_matches('attack_light','ja-hyun-air-light'))
        self.assertTrue(d.attack_family_matches('attack_heavy','ja-hyun-heavy-side'))
        self.assertTrue(d.attack_family_matches('attack_special','ja-hyun.base-special-side'))
        self.assertFalse(d.attack_family_matches('attack_light','ja-hyun-heavy-side'))
        self.assertFalse(d.attack_family_matches('attack_special','ja-hyun-light-01'))
    def test_missing_ultimate_touch_cannot_pass(self):
        d = self.device([{'touch_events':[],'touch':{'active':[]}}])
        with self.assertRaises(fleet.Failure): d.assert_touch_edges('ultimate',0)
    def test_result_rejects_empty_winner_bad_hash_and_zero_tick(self):
        d = self.device([])
        snapshot = {'fighters':[{'id':'player'}],'mode':3}
        good = {'winner_id':'player','final_tick':1,'snapshot_hash':'a'*64}
        d.validate_result(good,snapshot)
        for edit in ({'winner_id':''},{'winner_id':'unknown'},{'final_tick':0},{'snapshot_hash':'invalid'}):
            with self.assertRaises(fleet.Failure): d.validate_result({**good,**edit},snapshot)
        with self.assertRaises(fleet.Failure): d.validate_result({**good,'winner_slot':0,'reason':'room_closed'},snapshot,lan=True)
    @staticmethod
    def resume_state(msec, foreground=True, screen='pause', x=.5, boot='same-boot'):
        return {'boot_id':boot,'msec':msec,'foreground':foreground,'screen':screen,'touch':{'active':[]},
                'ui':[{'id':'pause/button/계속하기','text':'계속하기','kind':'button','visible':True,'disabled':False,
                       'x':x,'y':.6,'width':.2,'height':.1}]}
    def test_resume_rejects_stale_pause_background_and_duplicate_publication(self):
        states = [self.resume_state(100), self.resume_state(150, foreground=False),
                  self.resume_state(200), self.resume_state(200), self.resume_state(510)]
        d = self.device(states)
        state = d.wait_resumed('same-boot', 100, 'pause', '계속하기')
        self.assertEqual(state['msec'], 510)
        self.assertGreater(self.clock.now, .45)
        self.assertFalse(self.adb.commands)
    def test_resume_never_accepts_only_old_or_background_state(self):
        for state in (self.resume_state(100), self.resume_state(500, foreground=False)):
            d = self.device([state])
            with self.assertRaisesRegex(fleet.Failure, 'foreground'):
                d.wait_resumed('same-boot', 100, 'pause', '계속하기')
        d = self.device([self.resume_state(500, boot='new-boot')])
        with self.assertRaisesRegex(fleet.Failure, '프로세스'):
            d.wait_resumed('same-boot', 100, 'pause', '계속하기')
    def test_resume_waits_for_two_fresh_stable_position_publications(self):
        d = self.device([self.resume_state(200,x=.2), self.resume_state(510,x=.7),
                         self.resume_state(700,x=.7), self.resume_state(900,x=.7)])
        state = d.wait_resumed('same-boot', 100, 'pause', '계속하기')
        self.assertEqual(state['msec'], 900)
        self.assertEqual(state['ui'][0]['x'], .7)
    def test_home_resume_rechecks_latest_position_before_actual_touch(self):
        states = [self.resume_state(100,screen='match'), self.resume_state(200,foreground=False),
                  self.resume_state(200), self.resume_state(300,x=.3), self.resume_state(610,x=.3),
                  self.resume_state(650,x=.7), self.resume_state(700,x=.7), self.resume_state(1010,x=.7),
                  self.resume_state(1020,x=.7), self.resume_state(1200,screen='match')]
        d = self.device(states)
        d.physical_size = (1000,1000)
        details = d.home_and_return('pause','계속하기')
        touches = [entry for entry in self.adb.commands if isinstance(entry,list) and entry and isinstance(entry[0],int)]
        self.assertEqual(touches, [[700,600,0]])
        self.assertEqual(details['before_home_msec'], 100)
        self.assertEqual(details['after_home_msec'], 200)
        self.assertEqual(details['resumed_msec'], 1010)
        self.assertEqual(details['resume_button']['msec'], 1020)
        self.assertEqual(d.state['screen'], 'match')
        lines = (self.output/'adb-touch.jsonl').read_text().splitlines()
        self.assertEqual(json.loads(lines[0])['x'],700)
    def test_lan_home_resume_requires_fresh_foreground_publications(self):
        states = [self.resume_state(100,screen='lan_match'), self.resume_state(200,foreground=False,screen='lan_match'),
                  self.resume_state(200,screen='lan_match'), self.resume_state(300,foreground=False,screen='lan_match'),
                  self.resume_state(400,screen='lan_match'), self.resume_state(710,screen='lan_match')]
        d = self.device(states)
        details = d.home_and_return('lan_match')
        self.assertEqual(details['resumed_msec'],710)
        self.assertTrue(details['foreground'])
        self.assertNotIn('resume_button',details)
        self.assertEqual(len(self.adb.commands),2)
    def test_life_only_recheck_has_fresh_dev_ui_prerequisites(self):
        d = Mock()
        d.case.return_value = 'pass'
        self.assertTrue(fleet.offline(d, Path('game.apk'), 'smoke', 0, [], selected_case='LIFE-01'))
        self.assertEqual([call.args[0] for call in d.case.call_args_list], ['DEV-01','UI-01','LIFE-01'])
        d.soak.assert_not_called()
        self.assertEqual(fleet.parser().parse_args(['--case','LIFE-01']).case,'LIFE-01')

    def test_modes_reject_wrong_mode_and_solo_teams(self):
        d = self.device([])
        good = {'mode':1,'fighters':[{'team_id':''} for _ in range(8)]}
        d.validate_mode_snapshot(good,1,8)
        with self.assertRaises(fleet.Failure): d.validate_mode_snapshot({**good,'mode':2},1,8)
        with self.assertRaises(fleet.Failure): d.validate_mode_snapshot({'mode':1,'fighters':[{'team_id':'alpha'} for _ in range(8)]},1,8)

    def test_soak_no_complete_round_is_unexecuted_and_never_suite_pass(self):
        d = self.device([])
        d.prepare = lambda: None
        d.command = lambda *args,**kwargs: None
        d.start_match = lambda: None
        d.assert_config = lambda *_args: None
        def unfinished(**kwargs):
            self.clock.now = 1
            return None
        d.combat_result = unfinished
        d.soak(.5,[{'character':'ja-hyun','accessory':''}])
        self.assertEqual(d.results[-1]['status'],'미실행')
        self.assertEqual(d.combos,[])
        d.mark('DEV-01','pass','observed')
        summary = fleet.write_summary(self.output,'test',{'mode':'soak'},[d],[])
        self.assertEqual(summary['status'],'blocked')

    def test_suite_defaults(self):
        self.assertEqual(fleet.parser().parse_args(['--suite','extended']).mode,'extended')


class ProductV3Tests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.output = Path(self.temp.name)
        self.clock = Clock()
        self.adb = FakeADB([])
        self.device = fleet.DeviceRun(self.adb, 'device-1', 'run', self.output, 'Game', clock=self.clock.time, sleep=self.clock.sleep, protocol=4)

    @staticmethod
    def fighter(character='ja-hyun'):
        return {'id': 'player', 'state': 'IDLE', 'character_id': character, 'accessory_id': '', 'position': {'x': 0, 'y': 0},
                'runtime_profile': {'base_stats': {'weight': 100, 'ground_speed': 300}, 'stats': {'weight': 100, 'ground_speed': 300},
                                    'attack_ids': [character+'-light-01', character+'-heavy-side', character+'-air-light', character+'-air-heavy', character+'-special-neutral'], 'combat_effects': [], 'replacement_move_set': ''}}

    @staticmethod
    def ui():
        return [{'id': 'touch/'+action, 'kind': 'touch', 'visible': True} for action in ('move_up', 'move_down', 'move_left', 'move_right')+fleet.PRODUCT_ACTIONS]

    def test_protocol_six_default_and_legacy_codes_preserved(self):
        self.assertEqual(fleet.parser().parse_args([]).lan_protocol, 6)
        self.assertEqual(self.device.protocol, 4)
        for protocol in (1, 2, 3, 4, 5, 6):
            server = fleet.LanServer('192.168.1.2', '192.168.1.0/24', 7777, 8888, self.output/str(protocol), 'godot', 'run', protocol=protocol)
            expected = 'FAH1|ws://192.168.1.2:7777|1' if protocol == 1 else f'FAH{protocol}|http://192.168.1.2:8888|ws://192.168.1.2:7777|{protocol}'
            self.assertEqual(server.code, expected)

    def test_product_jobs_never_empty_for_four_devices_and_never_legacy_combos(self):
        for count in range(1, 5):
            jobs = fleet.combination_jobs(count, protocol=4)
            self.assertEqual(len(jobs), count)
            self.assertTrue(all(jobs))
            self.assertEqual({(job['character'], job['accessory']) for group in jobs for job in group}, {('ja-hyun', ''), ('nabi', '')})
        self.assertEqual(sum(map(len, fleet.combination_jobs(4, protocol=2))), 28)

    def test_new_policy_ignores_legacy_current_policy_flag_and_validates_runtime(self):
        d = fleet.DeviceRun(self.adb, 'device-1', 'run', self.output/'current', 'Game', current_policy=True, protocol=4)
        self.assertFalse(d.current_policy)
        d.state = {'snapshot': {'fighters': [self.fighter(), {**self.fighter('nabi'), 'id': 'ai'}]}}
        d.read = lambda: d.state
        with patch.object(d, 'validate_current_profile', side_effect=AssertionError('legacy contract must not run')):
            result = d.assert_config('ja-hyun', '')
        self.assertEqual(result['combat_policy'], 'two-fighter-no-accessories-v2')
        self.assertIn('not executed', result['runtime_configuration']['legacy_accessory_effect_checks'])

    def test_all_participants_must_be_active_and_unequipped(self):
        state = {'snapshot': {'fighters': [self.fighter(), self.fighter('nabi')]}}
        fleet.DeviceRun.validate_active_fighters(state)
        for change in ({'character_id': 'myo-ryung'}, {'accessory_id': 'fixture-thorns'}):
            bad = {'snapshot': {'fighters': [self.fighter(), {**self.fighter('nabi'), **change}]}}
            with self.assertRaises(fleet.Failure): fleet.DeviceRun.validate_active_fighters(bad)

    def test_runtime_rejects_removed_moves_effects_and_accessory_stat_bonus(self):
        for change in ({'character_id': 'yu-ran'}, {'accessory_id': 'fixture-thorns'}):
            with self.assertRaises(fleet.Failure): fleet.DeviceRun.validate_product_profile({**self.fighter(), **change})
        for edit in ({'attack_ids': ['ja-hyun-ultimate']}, {'attack_ids': ['ja-hyun-dash-light']}, {'attack_ids': ['ja-hyun-heavy-charge']}, {'replacement_move_set': 'yu-ran.base'}, {'combat_effects': [{'cause_id': 'fixture-thorns'}]}, {'stats': {'weight': 105, 'ground_speed': 300}}):
            fighter = self.fighter()
            fighter['runtime_profile'].update(edit)
            with self.assertRaises(fleet.Failure): fleet.DeviceRun.validate_product_profile(fighter)

    def test_exact_four_buttons_and_no_inactive_selection_cards(self):
        fleet.DeviceRun.assert_product_ui({'ui': self.ui()})
        for extra in ({'id': 'touch/ultimate', 'kind': 'touch'}, {'id': 'touch/evade', 'kind': 'touch'}, {'id': 'card/old', 'text': '묘령'}, {'id': 'prepare/choice/장신구'}):
            with self.assertRaises(fleet.Failure): fleet.DeviceRun.assert_product_ui({'ui': self.ui()+[extra]})
        with self.assertRaises(fleet.Failure): fleet.DeviceRun.assert_product_ui({'ui': self.ui()[:-1]})

    def test_native_shop_new_policy_buys_only_active_character_and_no_accessories(self):
        fixture = RunnerTests('test_initial_ui_native_shop_modal_settings_apply_and_cold_launch')
        fixture.setUp()
        self.addCleanup(fixture.tearDown)
        d, touched, _ = fixture.premium_initial_ui()
        d.protocol, d.policy = 3, fleet.product_policy(3)
        original_read = d.read
        def read():
            state = original_read()
            state['profile'].update(selected_character='ja-hyun', selected_accessory='')
            d.state = state
            return state
        d.read = read
        result = d.initial_ui()
        self.assertEqual(result['profile']['characters'], ['ja-hyun', 'nabi'])
        self.assertEqual(result['profile']['accessories'], [])
        self.assertNotIn('menu/shop/category/accessory', touched)
        self.assertFalse(any('myo-ryung' in node or 'yu-ran' in node or 'fixture-' in node for node in touched))
        self.assertIn('preserved', result['legacy_ownership'])

    def test_actual_selection_loop_only_runs_two_unequipped_characters(self):
        d = self.device
        d.state = {'profile': {'selected_character': 'ja-hyun', 'selected_accessory': ''}, 'ui': []}
        d.prepare = Mock()
        d.read = lambda: d.state
        d.tap = lambda name: d.state['profile'].update(selected_character=next(key for key,value in fleet.CHARACTER_LABELS.items() if value == name))
        d.wait = lambda predicate, **kwargs: d.state if predicate(d.state) else self.fail('selection predicate did not match')
        d.start_match = Mock()
        d.assert_config = Mock(return_value={})
        d.select_option = Mock(side_effect=AssertionError('accessory selector must not run'))
        result = d.selections()
        self.assertEqual([(row['character'], row['accessory']) for row in result['actual_match_selections']], [('ja-hyun', ''), ('nabi', '')])
        self.assertEqual(d.start_match.call_count, 2)

    def test_actual_input_loop_skips_all_removed_action_probes(self):
        d = self.device
        d.state = {'ui': self.ui(), 'touch': {'active': []}, 'touch_events': [], 'combat_events': [], 'snapshot': {'fighters': [self.fighter(), {**self.fighter('nabi'), 'id': 'ai'}]}}
        d.prepare, d.start_match, d.command = Mock(), Mock(), Mock()
        d.read = lambda: d.state
        d.wait = lambda predicate, **kwargs: d.state if predicate(d.state) else self.fail(kwargs.get('label', 'predicate failed'))
        touched = []
        def tap(id, **kwargs):
            action = id.removeprefix('touch/')
            touched.append(action)
            seq = len(d.state['touch_events'])+1
            d.state['touch_events'].extend([{'seq': seq, 'action': action, 'edge': 'press'}, {'seq': seq+1, 'action': action, 'edge': 'release'}])
            actor = d.state['snapshot']['fighters'][0]
            actor['position'] = {'x': actor['position']['x']+(10 if action == 'move_right' else -10 if action == 'move_left' else 0), 'y': 0}
            d.state['combat_events'].append({'seq': len(d.state['combat_events'])+1, 'id': 'fighter_state', 'fighter_id': 'player', 'state': 'JUMP' if action == 'jump' else 'ATTACK_ACTIVE', 'attack_id': {'attack_light': 'ja-hyun-light-01', 'attack_heavy': 'ja-hyun-heavy-side', 'attack_special': 'ja-hyun-special-neutral'}.get(action, '')})
        d.tap = tap
        d.positive_evade = Mock(side_effect=AssertionError('legacy evade must not run'))
        result = d.inputs()
        self.assertEqual(touched, ['move_right', 'move_left', 'jump', 'attack_light', 'attack_heavy', 'attack_special'])
        self.assertNotIn('ultimate_after_ready', result)
        self.assertNotIn('evade_positive', result)
        self.assertIn('not executed', result['removed_actions'])

    def test_v3_login_keeps_authenticated_nickname_flow(self):
        d = Mock(alias='phone')
        d.state = {'ui': []}
        d.node.return_value = {'id': 'input'}
        with patch.object(fleet, '_menu'):
            fleet._lan_login(d, 'join', 'FA4|http://192.168.1.2:8888|ws://192.168.1.2:7777|ABCDEFGH|4', 4)
        self.assertIn(unittest.mock.call('demo_nickname'), d.screen.call_args_list)
        self.assertIn(unittest.mock.call('이 닉네임으로 계속'), d.tap.call_args_list)

    def test_v3_room_capacity_uses_authenticated_room_field(self):
        peer = Mock()
        peer.receive_until.side_effect = [{'type': 'joined', 'slot': 2}, {'type': 'match_start', 'slot': 2}, {'type': 'match_end'}]
        with patch.object(fleet, '_protocol_auth', return_value={'access_token': 'private'}), patch.object(fleet, 'ProtocolPeer', return_value=peer):
            guest = fleet.CapacityGuest(Mock(protocol=4), 'FA4|http://127.0.0.1:1|ws://127.0.0.1:2|ABCDEFGH|4').start()
        self.assertEqual(peer.send.call_args.args[0]['room_code'], 'ABCDEFGH')
        self.assertEqual(peer.send.call_args.args[0]['selection']['accessory_id'], '')
        guest.close()

    def test_summary_separates_two_product_jobs_from_legacy_ownership(self):
        d = self.device
        d.mark('DEV-01', 'pass', 'fixture only; not physical')
        d.combos = [{'character': 'ja-hyun', 'accessory': ''}, {'character': 'myo-ryung', 'accessory': 'fixture-thorns'}]
        fleet.write_summary(self.output, 'run', {'lan_protocol': 3}, [d], [])
        result = json.loads((self.output/'results.json').read_text())
        self.assertEqual(len(result['combination_coverage']), 2)
        self.assertEqual(sum(row['status']=='pass' for row in result['combination_coverage']), 1)
        self.assertIn('2개 현재 정책 조합 중 완료 1개', (self.output/'summary.md').read_text())
        self.assertEqual(result['summary']['combat_policy'], 'two-fighter-no-accessories-v2')




class EquipmentV5Tests(unittest.TestCase):
    def test_default_jobs_include_only_active_owned_equipment_candidates(self):
        self.assertEqual(fleet.product_policy()['id'], 'two-fighter-equipment-v3')
        self.assertEqual(fleet.product_policy()['accessories'], ('', 'pebble-yoyo'))
        for count in range(1, 5):
            jobs = fleet.combination_jobs(count)
            self.assertTrue(all(jobs))
            self.assertEqual({(j['character'], j['accessory']) for group in jobs for j in group},
                             {(c, a) for c in fleet.ACTIVE_CHARACTERS for a in ('', 'pebble-yoyo')})

    def test_equipment_button_required_only_for_lan5(self):
        old = ProductV3Tests.ui()
        equipped = old + [{'id': 'touch/use_equipment', 'kind': 'touch', 'visible': True}]
        fleet.DeviceRun.assert_product_ui(equipped_state := {'ui': equipped}, protocol=5)
        with self.assertRaises(fleet.Failure): fleet.DeviceRun.assert_product_ui({'ui': old}, protocol=5)
        with self.assertRaises(fleet.Failure): fleet.DeviceRun.assert_product_ui(equipped_state, protocol=4)

    def test_equipped_profile_preserves_base_combat_and_rejects_legacy_effects(self):
        fighter = ProductV3Tests.fighter()
        fighter['accessory_id'] = 'pebble-yoyo'
        observed = fleet.DeviceRun.validate_product_profile(fighter, protocol=5)
        self.assertEqual(observed['accessory_id'], 'pebble-yoyo')
        self.assertEqual(observed['combat_policy'], 'two-fighter-equipment-v3')
        with self.assertRaises(fleet.Failure): fleet.DeviceRun.validate_product_profile(fighter, protocol=4)
        bad = {**fighter, 'accessory_id': 'fixture-thorns'}
        with self.assertRaises(fleet.Failure): fleet.DeviceRun.validate_product_profile(bad, protocol=5)

    def test_selection_runs_all_four_actual_equipment_combinations(self):
        with tempfile.TemporaryDirectory() as temp:
            d = fleet.DeviceRun(Mock(), 'device-1', 'run', Path(temp), 'Game')
            d.state = {'profile': {'selected_character': 'ja-hyun', 'selected_accessory': ''}, 'ui': []}
            d.prepare = Mock()
            d.read = lambda: d.state
            d.tap = lambda name: d.state['profile'].update(selected_character=next(key for key,value in fleet.CHARACTER_LABELS.items() if value == name))
            d.wait = lambda predicate, **kwargs: d.state if predicate(d.state) else self.fail('selection predicate failed')
            d.select_option = lambda label, value: d.state['profile'].update(selected_accessory=value)
            d.start_match = Mock()
            d.assert_config = Mock(return_value={})
            observed = d.selections()
            self.assertEqual([(row['character'], row['accessory']) for row in observed['actual_match_selections']],
                             [('ja-hyun',''), ('ja-hyun','pebble-yoyo'), ('nabi',''), ('nabi','pebble-yoyo')])
            self.assertEqual(d.start_match.call_count, 4)

class AuthFixtureTests(unittest.TestCase):
    def setUp(self): self.api = GuestFixture('127.0.0.1',0,'service')
    def tearDown(self): self.api.server.server_close()
    def request(self, method, path, data=None, token=None, service=None):
        headers = {}
        if token: headers['Authorization'] = 'Bearer '+token
        if service: headers['x-forest-arena-service-token'] = service
        return self.api.route(method,path,headers,data or {})
    def test_guest_nickname_internal_auth_not_bypassed(self):
        status, auth = self.request('POST','/v1/auth/guest')
        self.assertEqual(status,201)
        token = auth['access_token']
        self.assertEqual(self.request('POST','/internal/v1/lan/auth', {'access_token':token}, service='service')[0],409)
        self.assertEqual(self.request('PATCH','/v1/guest/profile', {'nickname':'QA_one'},token)[0],200)
        self.assertEqual(self.request('POST','/internal/v1/lan/auth', {'access_token':token}, service='wrong')[0],401)
        self.assertEqual(self.request('POST','/internal/v1/lan/auth', {'access_token':token}, service='service')[1]['nickname'],'QA_one')
    def test_two_guest_fixtures_do_not_share_credentials(self):
        other = GuestFixture('127.0.0.1',0,'another-service')
        try:
            _, auth = self.request('POST','/v1/auth/guest')
            status, _ = other.route('GET','/v1/guest/profile',{'Authorization':'Bearer '+auth['access_token']},{})
            self.assertEqual(status,401)
            self.assertEqual(other.players,{})
            self.assertNotEqual(self.api.server.server_address[1],other.server.server_address[1])
        finally:
            other.server.server_close()

    def test_rotation_idempotency_and_identity(self):
        _, auth = self.request('POST','/v1/auth/guest')
        data = {'refresh_token':auth['refresh_token'],'next_refresh_token':'next'}
        _, first = self.request('POST','/v1/auth/refresh',data)
        _, repeat = self.request('POST','/v1/auth/refresh',data)
        self.assertEqual(first,repeat)
        self.assertEqual(first['player_id'],auth['player_id'])
        self.assertEqual(self.request('POST','/v1/auth/refresh',{'refresh_token':auth['refresh_token'],'next_refresh_token':'other'})[0],401)
    def test_nickname_validation_and_uniqueness(self):
        _, one = self.request('POST','/v1/auth/guest')
        _, two = self.request('POST','/v1/auth/guest')
        self.assertEqual(self.request('PATCH','/v1/guest/profile', {'nickname':'QA_one'},one['access_token'])[0],200)
        self.assertEqual(self.request('PATCH','/v1/guest/profile', {'nickname':'qa_ONE'},two['access_token'])[0],409)
        self.assertEqual(self.request('PATCH','/v1/guest/profile', {'nickname':' bad'},one['access_token'])[0],400)


if __name__ == '__main__': unittest.main()
