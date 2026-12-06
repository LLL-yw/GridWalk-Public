"""Historical imports can be partial and can revisit independently verified results."""
import concurrent.futures
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import collect
import press


def sample(label, source, **fields):
    return dict(label=label, source=source, date='2020-03-01',
                rows=[dict(number='7', drivers='Driver A', time='1:22.12')], **fields)


class ArchiveRebuildTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        cache = patch.object(collect, 'CACHE', self.root)
        cache.start()
        self.addCleanup(cache.stop)

    def test_real_indy_api_rebuild_preserves_verified_indianapolis_classifications(self):
        filename = 'indycar-2012.json'
        target = self.root / filename
        data = json.loads((collect.OUT / filename).read_bytes())
        collect.write(target, data)
        key, sheets = next((k, v) for k, v in data.items() if any(s.get('entrySource') for s in v))
        self.assertEqual(len(sheets), 12)
        jobs, stale = [], {}
        for sheet in sheets:
            url = sheet['source']
            rows = sheet['rows']
            if sheet.get('entrySource'):
                url = sheet['sessionKey'].removesuffix(sheet['label'])
                rows = sheets[0]['rows']  # Original API repeats the wrong classification.
            jobs.append((key, sheet['label'], '', url))
            stale[url] = (rows, '2012-05-11')
        # A new API session on another weekend is still accepted.
        new_url = collect.INDY + 'EventsSessionDetails?id=99999'
        jobs.append(('indycar:2012:9999', 'Practice', '', new_url))
        stale[new_url] = (sheets[0]['rows'], '2012-10-01')
        with patch.object(collect, 'OUT', self.root), patch.object(collect, 'archive', return_value={}), \
                patch.object(collect, 'indy_jobs', return_value=jobs), patch.object(collect, 'indy_rows', side_effect=stale.__getitem__):
            collect.collect('indycar')
            result = json.loads(target.read_bytes())
            self.assertEqual(result.pop('indycar:2012:9999')[0]['rows'], sheets[0]['rows'])
            self.assertEqual(result, data)
            with patch.object(collect, 'write', wraps=collect.write) as writer:
                collect.collect('indycar')
                self.assertEqual([arg.args[0].name for arg in writer.call_args_list], ['indycar-unresolved.json'])

    def test_junior_shared_source_keeps_siblings_and_prefers_official_practice(self):
        event = 'f2-2020-monza'
        wiki = 'https://f1pedia.com/en/f2/2020/1'
        practice = sample('Practice', 'https://api.fia.com/results/1', sessionKey='practice')
        qualifying = sample('Qualifying A', wiki, sessionKey='qualifying-a')
        revision = dict(qualifying, rows=[dict(number='12', drivers='Driver B', time='1:22.10')])
        path = self.root / 'f2-2020.json'
        collect.write(path, {event: [practice, qualifying]})
        collect.update_archive(path, {event: [sample('Practice', wiki), revision, sample('Qualifying B', wiki, sessionKey='qualifying-b')]})
        first, second, third = json.loads(path.read_bytes())[event]
        self.assertEqual(first, practice)
        self.assertEqual(second, revision)
        self.assertEqual(third['sessionKey'], 'qualifying-b')

    def test_sourced_clock_only_changes_with_new_evidence_and_speed_tracks_its_lap(self):
        old = sample('Practice', 'https://official.test/1', startAtUtc='2020-03-01T12:00:00Z',
                     timeSource='https://official.test/start', dateSource='https://official.test/date')
        old['rows'][0]['speedMph'] = '100.011'
        incoming = sample('Practice', old['source'])
        incoming['date'] = '2020-02-29'
        self.assertEqual(collect.updated_sheet(old, incoming), old)
        new = dict(incoming, dateSource='https://official.test/updated')
        corrected = collect.updated_sheet(old, new)
        self.assertEqual(corrected['date'], '2020-02-29')
        self.assertNotIn('startAtUtc', corrected)
        self.assertNotIn('timeSource', corrected)
        new.update(startAtUtc='2020-02-29T08:00:00Z', timeSource='https://official.test/new-start')
        new['rows'][0]['time'] = '1:22.98'
        self.assertEqual(collect.updated_sheet(old, new), new)

    def test_same_folder_new_final_replaces_provisional_but_final_survives_replay(self):
        folder = 'https://files.alkamelcloud.com/root/202001011200_Qualifying/'
        provisional = sample('Qualifying', folder + 'classification.csv', classificationStatus='provisional')
        final = sample('Qualifying', folder + 'classification_final.csv', classificationStatus='final')
        path = self.root / 'wec-2020.json'
        event = 'wec:2020:01_TEST'
        for sheet in [provisional, final, provisional]:
            collect.update_archive(path, {event: [sheet]})
        self.assertEqual(json.loads(path.read_bytes()), {event: [final]})
        amended = sample('Qualifying', folder + 'classification_AMENDED.CSV')
        for sheet in [amended, final]:
            collect.update_archive(path, {event: [sheet]})
        [latest] = json.loads(path.read_bytes())[event]
        self.assertEqual(latest['source'], amended['source'])

    def test_unrelated_press_partial_failures_and_concurrent_supplements(self):
        source = 'https://au.motorsport.com/race/press-a'
        old = sample('Practice 1', source, dateSource='https://official.test/schedule')
        path, event = self.root / 'indycar-2008.json', 'indycar:2008:1'
        collect.write(path, {event: [old]})
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(lambda i: collect.update_archive(path, {event: [sample(f'Practice {i+2}', f'https://race.test/{i}')]},
                                                          duplicate=press.same_report), range(8)))
        collect.update_archive(path, {event: []})
        self.assertEqual(len(json.loads(path.read_bytes())[event]), 9)
        self.assertEqual(json.loads(path.read_bytes())[event][0], old)

    def test_interrupted_write_leaves_previous_file_and_can_retry(self):
        path, event = self.root / 'fe-2020-2021.json', 'fe:2020-2021:1'
        old = sample('Practice 1', 'https://race.test/p1')
        new = sample('Practice 2', 'https://race.test/p2')
        collect.write(path, {event: [old]})
        before = path.read_bytes()
        with patch.object(collect, 'write', side_effect=OSError('interrupted')), self.assertRaises(OSError):
            collect.update_archive(path, {event: [new]})
        self.assertEqual(path.read_bytes(), before)
        self.assertFalse(list(self.root.glob(path.name + '.*')))
        collect.update_archive(path, {'fe:2020-2021:2': [dict(new, rows=[])], event: [new]})
        self.assertEqual(json.loads(path.read_bytes()), {event: [old, new]})


if __name__ == '__main__':
    unittest.main()
