import unittest

import race_wikipedia


class JuniorWikipediaTests(unittest.TestCase):
    def test_calendar_prevents_matching_identical_orders_from_different_venues(self):
        rows = [{'position': i, 'drivers': [f'Driver{i}']} for i in range(1, 21)]
        article = 'https://en.wikipedia.org/wiki/2017_Formula_2_Championship'
        jerez = {'id': 'f2:2017:races-classification-0:race-1', 'name': 'Jerez', 'round': 5,
                 'sessions': [{'id': 'race-1'}], 'classification': rows}
        wiki_events = [
            {'id': 'f2:2017:wiki:RBR:feature-race', 'name': 'RBR', 'round': 5,
             'sessions': [{'id': 'feature-race'}], 'classification': rows, 'source': article},
            {'id': 'f2:2017:wiki:JER:feature-race', 'name': 'JER', 'round': 10,
             'sessions': [{'id': 'feature-race'}], 'classification': rows, 'source': article},
        ]
        result = race_wikipedia.merge({'series': 'f2', 'label': '2017', 'events': [jerez], 'attribution': 'FIA', 'gap': ''},
                                      {'events': wiki_events, 'article': article})
        self.assertEqual([(event['id'], event['round']) for event in result['events']],
                         [(wiki_events[0]['id'], 5), (jerez['id'], 10)])

    def test_accepts_a_dead_heat_and_keeps_both_classified_drivers(self):
        html = '<table class="wikitable"><tr><th>Pos</th><th>Driver</th>' \
               '<th colspan="2">MNZ</th><th>Points</th></tr><tr><th>SR</th><th>FR</th></tr>'
        for index in range(1, 23):
            sprint_rank = 8 if index == 9 else index
            html += f'<tr><th>{index}</th><td>Driver {index}</td><td>{sprint_rank}</td><td>{index}</td><td>0</td></tr>'
        result = race_wikipedia.race_matrix(html + '</table>', 'f2', 2024, 'https://en.wikipedia.org/wiki/Test')
        rows = result['events'][0]['classification']
        self.assertEqual([row['position'] for row in rows[7:10]], [8, 8, 10])
        self.assertEqual(len(rows), 22)

    def test_matrix_uses_round_spans_and_keeps_cancellation_without_results(self):
        matrix = ['<table class="wikitable">', '<tr><th>Pos</th><th>Driver</th>'
                  '<th colspan="3">BHR</th><th>Points</th></tr>',
                  '<tr><th>SR1</th><th>SR2</th><th>FR</th></tr>']
        for i in range(1, 17):
            feature = 'Ret' if i == 16 else f'{i}<sup>†</sup>'
            matrix.append(f'<tr><th>{i}</th><td>Driver {i}</td>'
                          f'<td>{i}</td><td>C</td><td>{feature}</td><td>0</td></tr>')
        matrix.append('</table>')
        article = 'https://en.wikipedia.org/wiki/2021_FIA_Formula_2_Championship'
        result = race_wikipedia.race_matrix(''.join(matrix), 'f2', '2021', article)
        self.assertEqual([event['sessions'][0]['id'] for event in result['events']],
                         ['sprint-race-1', 'sprint-race-2', 'feature-race'])
        self.assertEqual(result['events'][1]['status'], 'cancelled')
        self.assertEqual(result['events'][1]['classification'], [])
        self.assertEqual(result['events'][2]['classification'][-1]['result'], 'DNF')
        self.assertEqual(result['article'], article)

    def test_same_race_alias_and_cancelled_classification(self):
        article = 'https://en.wikipedia.org/wiki/FIA_Formula_3_Championship'
        rows = [{'position': i, 'drivers': [f'Example{i}']} for i in range(1, 21)]
        def race(id, name, session):
            return {'id': id, 'name': name, 'sessions': [{'id': session}], 'round': 1, 'classification': rows}
        official = {'series': 'f3', 'attribution': 'FIA', 'gap': '',
                    'events': [race('alias', 'Bahrain Grand Prix', 'sprint-race'),
                               race('bahrain', 'Sakhir', 'sprint-race'),
                               race('spa', 'Spa-Francorchamps', 'feature-race')]}
        wiki = {'article': article, 'events': [race('f3:2025:wiki:BHR:sprint-race', 'Bahrain', 'sprint-race'),
                {**race('f3:2025:wiki:SPA:feature-race', 'Belgium', 'feature-race'),
                 'classification': [], 'status': 'cancelled', 'source': article}]}
        result = race_wikipedia.merge(official, wiki)
        self.assertEqual(len(result['events']), 2)
        self.assertEqual(result['events'][1]['id'], 'spa')
        self.assertEqual(result['events'][1]['status'], 'cancelled')
