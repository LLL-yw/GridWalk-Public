import base64
import json
import unittest
from unittest.mock import patch

import requests
from junior_roster import fetch_photo, parse_cards


class RosterTests(unittest.TestCase):
    def card(self, number, year=2026):
        name = f'Entrant {number}'
        data = base64.b64encode(json.dumps({'driver_name': name, 'driver_team': 'Team'}).encode()).decode()
        cdn = f'https://res.cloudinary.com/prod-f2f3/v123/common/f2/{year}/team/driver{number}'
        return (f'<div><a href="/en/drivers/test-{number}" data-uds-a7s-context="{data}">{name}</a>'
                f'<img src="{cdn}/number.webp" alt="{number}"><img src="{cdn}/personright.webp"></div>')

    def test_directory_is_scoped_to_season_and_rejects_partial_or_duplicate_entries(self):
        page = ''.join(self.card(n) for n in range(1,23))
        entries = parse_cards(page, 'f2', 2026)
        self.assertEqual(len(entries), 22)
        self.assertEqual(entries[0]['number'], '1')
        self.assertNotIn('fallback', entries[0]['source'])
        self.assertIn('/c_thumb,g_face,w_240,h_240,', entries[0]['source'])
        for invalid in (page + self.card(1), self.card(1)):
            with self.assertRaises(ValueError):
                parse_cards(invalid, 'f2', 2026)
        with self.assertRaises(ValueError):
            parse_cards(page, 'f2', 2027)

    def test_f3_uses_the_same_official_headshots(self):
        page = ''.join(self.card(n).replace('/common/f2/', '/common/f3/') for n in range(1,31))
        rows = parse_cards(page, 'f3', 2026)
        self.assertEqual(len(rows), 30)
        self.assertTrue(all('/c_thumb,g_face,w_240,h_240,' in r['source'] for r in rows))

    def test_image_outage_preserves_same_driver_photo_only_for_matching_source(self):
        old = dict(source='same', hash='oldhash', image='old')
        with patch('junior_roster.requests.get', side_effect=requests.Timeout()):
            self.assertEqual(fetch_photo(dict(name='Test', source='same'), old)['image'], 'old')
            self.assertNotIn('image', fetch_photo(dict(name='Test', source='different'), old))

