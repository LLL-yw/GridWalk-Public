import unittest
from datetime import date

from season_rankings import wec_standing_in_app
from wec_manufacturers import attach_matrix, attach_recent_pole, pole_order


def matrix_html(values, codes=('ITA', 'BEL')):
    headings = ''.join(f'<th class="country-code">{code}</th>' for code in codes)
    rows = []
    for maker, points in values.items():
        cells = ''.join(f'<td class="pts"><div class="pt_base">{p}</div></td>' for p in points)
        rows.append(f'<tr class="competitor"><td><div class="name">{maker}</div></td>{cells}</tr>')
    title = "2026 FIA Hypercar World Endurance Manufacturers’ Championship"
    return f'<table><tr><th class="table-head">{title}</th></tr><tr>{headings}</tr>{"".join(rows)}</table>'


class WecManufacturerTests(unittest.TestCase):
    def setUp(self):
        self.events = [dict(id=f'wec:2026:{slug}', round=i, status='completed') for i, slug in
                       enumerate(('01_IMOLA', '02_SPA FRANCORCHAMPS'), 1)]
        self.ranking = dict(table='manufacturers', className='HYPERCAR',
                            rows=[dict(name='BMW', points=18), dict(name='ALPINE', points=2)])

    def test_explicit_zero_and_negative_revisions_are_attributed_to_the_right_race(self):
        html = matrix_html({'BMW': (20, -2), 'ALPINE': (0, 2)})
        attach_matrix(html, 2026, self.events[::-1], [self.ranking])
        self.assertEqual(self.ranking['throughEventId'], self.events[-1]['id'])
        self.assertEqual(self.events[0]['manufacturerPoints'][1]['points'], 0)
        self.assertEqual(self.events[1]['manufacturerPoints'][0]['points'], -2)

    def test_missing_cells_do_not_become_zero_or_advance_the_full_table(self):
        html = matrix_html({'BMW': (16, 2), 'ALPINE': (2, '')})
        attach_matrix(html, 2026, self.events, [self.ranking])
        self.assertNotIn('throughEventId', self.ranking)
        self.assertEqual(self.events[1]['manufacturerPoints'], [{'name':'BMW', 'group':'HYPERCAR', 'points':2}])

    def test_country_round_and_totals_must_agree(self):
        for html in [matrix_html({'BMW': (14, 4), 'ALPINE': (2, 0)}, ('BEL', 'ITA')),
                     matrix_html({'BMW': (14, 3), 'ALPINE': (2, 0)}),
                     matrix_html({'BMW': ('NaN', 1), 'ALPINE': (2, 0)})]:
            attach_matrix(html, 2026, self.events, [self.ranking])
            self.assertNotIn('manufacturerPoints', self.events[0])
            self.assertNotIn('throughEventId', self.ranking)

    def test_grid_documents_and_intermediate_or_duplicate_hyperpole_results_are_rejected(self):
        text = ('Hyperpole 2 HYPERCAR\nFinal Classification\n'
                '1 83 P Driver HYPERCAR Ferrari 1:33.234\n2 007 Q Driver HYPERCAR Aston Martin 1:34.000')
        self.assertEqual(pole_order(text), ['83', '007'])
        for invalid in [text.replace('Hyperpole 2 HYPERCAR', 'Starting Grid'), text.replace('Final', 'Provisional'),
                        text.replace('2 007', '2 83'), text.replace('1 83', '3 83')]:
            self.assertFalse(pole_order(invalid))

    def test_old_and_non_championship_seasons_do_not_fetch_a_pole_report(self):
        event = dict(date='2026-01-01', classification=[{}])
        read = lambda *_: self.fail('old race attempted a download')
        attach_recent_pole([event], [], 2026, read, date(2026, 1, 9))
        attach_recent_pole([event], [], '2018-2019', read, date(2026, 1, 1))
        self.assertNotIn('wecHyperpoleOrder', event)

    def test_each_trophy_is_limited_to_its_actual_seasons(self):
        for year, group, expected in [(2017, 'LMP1', True), (2019, 'LMP1', False), (2022, 'LMGTE', True),
                                       (2023, 'LMGTE', False), (2024, 'LMGT3', False), (2022, 'HYPERCAR', True)]:
            self.assertEqual(wec_standing_in_app(dict(table='manufacturers', className=group), year), expected)

