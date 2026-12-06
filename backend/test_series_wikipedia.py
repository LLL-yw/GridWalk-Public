import unittest
from unittest.mock import patch

import series_wikipedia as wiki


SAMPLE = '''
== Results and standings ==
=== Drivers' championships ===
==== Hypercar World Endurance Drivers' Championship ====
{| class="wikitable"
|-
! 1
| [[James Calado]]
| [[AF Corse|Ferrari AF Corse]]
! 133
|-
! 2
| [[Phil Hanson (racing driver)|Phil Hanson]]
| [[AF Corse]]
! 98
==== FIA Endurance Trophy for LMGT3 Teams ====
{| class="wikitable"
|-
! 1
| [[Manthey Racing|Manthey]]
! 140
==== LMP1 Trophy ====
{| class="wikitable"
|-
! 1
| [[André Lotterer]]
| [[Audi Sport Team Joest|Audi]]
! 150
'''


class WikipediaStandingsTests(unittest.TestCase):
    def test_fe_fallback_only_reads_races_from_the_selected_season_calendar(self):
        title = wiki.lookup('fe', 'season-13')['title']
        text = ('Last season: [[2026 London ePrix]].\n== Calendar ==\n{| class="wikitable"\n'
                '| [[2027 Mexico City ePrix]] <ref>[[2026 Miami ePrix]]</ref>\n|}\n'
                '=== Calendar changes ===\n[[2026 Tokyo ePrix]]\n== Results ==\n')
        def load(article, opener):
            self.assertIn(article, (title, '2027 Mexico City ePrix'))
            return (text if article == title else '', article)
        with patch.object(wiki, 'fetch_wikitext', side_effect=load):
            meeting = wiki.build_fe_meeting('season-13')
        self.assertEqual(meeting['label'], '2026-2027')
        self.assertEqual([e['name'] for e in meeting['events']], ['2027 Mexico City ePrix'])

    def test_hypercar_drivers_lmgt3_teams_and_older_lmp1(self):
        tables = wiki.standings_from_wikitext(SAMPLE)
        kinds = [(item['table'], item['className'], item['rows'][0]['name'], item['rows'][0]['points']) for item in tables]
        self.assertEqual(kinds[0], ('drivers', 'Hypercar', 'James Calado', 133))
        self.assertEqual(tables[0]['rows'][1]['name'], 'Phil Hanson')
        self.assertEqual(tables[0]['rows'][1]['team'], 'AF Corse')
        self.assertEqual(kinds[1][0], 'teams')
        self.assertEqual(kinds[1][1], 'LMGT3')
        self.assertEqual(kinds[2][1], 'LMP1')

    def test_titles_cover_calendar_years_and_the_split_wec_season(self):
        self.assertEqual(wiki.lookup('wec', '2018-2019')['label'], '2018-2019')
        self.assertEqual(wiki.lookup('wec', '2019-2020')['title'], '2019–20 FIA World Endurance Championship')
        self.assertEqual(wiki.lookup('wec', '2020'), None)
        self.assertEqual(wiki.lookup('wec', '2021')['label'], '2021')
        self.assertEqual(wiki._class_name('Endurance Trophy for LMP2 Pro/Am Drivers'), 'LMP2 Pro/Am')
        self.assertEqual(wiki._class_name('Endurance Trophy for LMP2 Drivers'), 'LMP2')
        self.assertEqual(wiki.lookup('fe', '2024-2025')['title'], '2024–25 Formula E World Championship')
        self.assertEqual(wiki.lookup('fe', '2021-2022')['title'], '2021–22 Formula E World Championship')
        self.assertIsNone(wiki.lookup('fe', '2022'))
        self.assertTrue(wiki.article_url('2025 FIA World Endurance Championship').startswith('https://en.wikipedia.org/wiki/'))

    def test_formula_e_race_table_reads_position_laps_and_retirement(self):
        text = "\n".join([
            '=== Race ===',
            '{| class="wikitable"',
            '|-',
            '! scope="row" |1',
            '| align="center" | 23',
            '| [[Oliver Rowland]]',
            '| [[Nissan]]',
            '| 36',
            '| 48:20.764',
            '| 4',
            '| 25',
            '|-',
            '! scope="row" |12',
            '| 5',
            '| [[Example Driver]]',
            '| [[Example Team]]',
            '| 20',
            '| Retired',
            '| 8',
            '| 0',
        ])
        rows = wiki.parse_fe_race(text)
        self.assertEqual(rows[0]['number'], '23')
        self.assertEqual(rows[0]['grid'], '4')
        self.assertEqual(rows[0]['drivers'], ['Oliver Rowland'])
        self.assertEqual(rows[0]['laps'], 36)
        self.assertEqual(rows[0]['points'], 25)
        self.assertEqual(rows[1]['result'], 'Retired')
        self.assertEqual(wiki.eprix_titles('See [[2025 Mexico City ePrix|Mexico City]] and [[2025 Monaco ePrix]].'),
                         ['2025 Mexico City ePrix', '2025 Monaco ePrix'])


if __name__ == '__main__':
    unittest.main()
