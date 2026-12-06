import unittest
from datetime import date

from wec_place_evidence import classify_evidence, enrich_latest, lap_evidence, race_hours, season_grid


class WecPlaceEvidenceTests(unittest.TestCase):
    def test_end_classification_with_shortened_race_needs_explicit_points_or_finished_distance(self):
        row = dict(number='8', position=1, result='Classified', className='HYPERCAR',
                   drivers=['Driver A','Driver B'], gap="4:00'08.509")
        event = dict(classification=[row])
        pdf = '6 Hours of Imola\nRace\nFinal Classification\n'
        lap_data = {('8','drivera'):3000}, set()
        entries = {('HYPERCAR','8')}
        classify_evidence(event, 2026, pdf, entries, lap_data)
        self.assertNotIn('wecPointsFactor', event)
        classify_evidence(event, 2026, pdf + 'Half championship points will be awarded for this race.', entries, lap_data)
        self.assertEqual(event['wecPointsFactor'], .5)
        self.assertEqual(row['wecEligibleDrivers'], ['Driver A'])
        classify_evidence(event, 2026, pdf + 'No points are awarded for this race.', entries, lap_data)
        self.assertEqual(event['wecPointsFactor'], 0)

    def test_title_must_be_the_finish_or_official_reduced_race(self):
        self.assertIsNone(race_hours('8 Hours of Bahrain\nRace\nClassification after Hour 6'))
        self.assertEqual(race_hours('Qatar 1812km\nRace\nProvisional Classification'),10)
        self.assertEqual(race_hours('24 Heures du Mans\nRace\nFinal Classification'),24)

    def test_analysis_deduplicates_laps_and_omits_pit_stops_and_neutralised_laps(self):
        header = 'NUMBER; LAP_NUMBER; LAP_TIME; CROSSING_FINISH_LINE_IN_PIT;PIT_TIME;DRIVER_NAME;FLAG_AT_FL\n'
        text = header + '08;2;1:40.000;;;A;GF\n08;2;1:40.000;;;A;GF\n08;3;1:51.000;;;A;GF\n' + \
            '08;4;2:00.000;B;;A;GF\n08;5;2:01.000;;1:42.002;B;GF\n08;6;1:40.000;;;B;FF\n'
        self.assertEqual(lap_evidence(text), ({('08','a'):200}, {'08'}))

    def test_grid_is_season_specific_and_an_old_race_makes_no_extra_requests(self):
        cards = ''.join(f'<div class="card-team"><span>{group}</span><a href="/en/car/2026/{car}">X</a></div>'
                        for car,group in [('007','Hypercar'),('7','LMGT3')])
        self.assertEqual(season_grid(cards,2026), {('HYPERCAR','007'),('LMGT3','7')})
        self.assertFalse(season_grid(cards,2027))
        enrich_latest([{'date':'2026-11-01'}], [], [], 2026, lambda *_: self.fail('historic fetch'), date(2026,11,28))
