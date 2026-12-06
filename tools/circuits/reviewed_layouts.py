"""Exceptions where dates, double headers, sponsor names or multiple courses need race evidence."""
from urllib.parse import quote


def reviewed(event, series, year):
    key, race = event['id'], event['name']
    season = key.split(':')[1]
    def record(file, article):
        source = article if article.startswith('https://') else 'https://en.wikipedia.org/wiki/' + quote(article.replace(' ', '_'))
        return dict(file=file, source=source, date=event.get('date', '')[:10], race=race, series=series)

    if series == 'wec':
        if race.lower() == 'le mans':
            entry = record('Circuit de la Sarthe v2.png' if year >= 2018 else 'Circuit de la Sarthe track map.svg', f'{year}_24_Hours_of_Le_Mans')
            entry['layoutSource'] = 'https://assets.lemans.org/explorer/pdf/courses/2018/24-heures-du-mans/press-kit/uk/statistiques-historiques-en.pdf'
            return entry
        if 'BARCELONA-CATALUNYA' in key and year == 2026:
            return record('Circuit de Catalunya moto 2021.svg','https://www.fiawec.com/en/news/how-to-watch-the-6-hours-of-barcelona-2026-preview-and-guide/13867')
        if 'CIRCUIT OF THE AMERICAS' in key:
            return record('Austin circuit.svg', f'{year}_Lone_Star_Le_Mans')
        if 'AUTODROMO HERMANOS RODRIGUEZ' in key:
            return record('Autódromo Hermanos Rodríguez 2015.svg', f'{year}_6_Hours_of_Mexico')
    if series == 'fe':
        if race.lower() == 'seoul' and year == 2022:
            return record('Seoul eprix.png', 'https://fe-results.s3.amazonaws.com/07_2021-22/15_R15%20Seoul/Event%20Information/S8_R15-16_SEO-CircuitMap-V2.pdf')
        if 'Long Beach' in race:
            return record('Long Beach EPrix.svg', f'{year}_Long_Beach_ePrix')
        if key == 'fe:2014-2015:5':
            return record('Miami EPrix.svg', '2015_Miami_ePrix')
        if key == 'fe:2022-2023:8':
            return record('Berlin Tempelhof 2020 circuit.svg', '2023_Berlin_ePrix')
    if series != 'indycar':
        return None

    if 'Indianapolis' in race and '500' in race:
        file = 'Indianapolis Oval.svg' if year >= 2014 else 'Indianapolis Oval 2007-2013.svg' if year >= 2008 else 'Indianapolis Motor Speedway 2024.svg'
        return record(file, f'{year}_Indianapolis_500')
    if 'Indy Japan' in race:
        return record('Twin Ring Motegi map-2.svg' if year == 2011 else 'Twin Ring Motegi oval map.svg',
                      '2011_Indy_Japan:_The_Final' if year == 2011 else f'{year}_Indy_Japan_300')
    if 'Mid-Ohio' in race:
        return record('Mid-Ohio.svg', f'{year}_IndyCar_Series')
    if 'Grand Prix of Houston' in race:
        return record('Route for the Grand Prix of Houston.svg', f'{year}_Grand_Prix_of_Houston')
    if 'Firestone Twin 275' in race:
        return record('TexasMotorSpeedway.svg', '2011_IndyCar_Series')
    archive = {
        '1996:2233': ('Las Vegas Motor Speedway diagram.svg', '1996_Las_Vegas_500K'),
        '1996:2232': ('New Hampshire Motor Speedway 2024.svg', '1996_True_Value_200'),
        '1997:2226': ('Charlotte Motor Speedway 2024.svg', '1996–97_Indy_Racing_League'),
        '2001:2183': ('TexasMotorSpeedway.svg', '2001_Indy_Racing_League'),
        '2004:2126': ('Richmond Raceway 2024.svg', '2004_IndyCar_Series'),
        '2008:2057': ('Long Beach Street Circuit IndyCar.svg', '2008_Toyota_Grand_Prix_of_Long_Beach'),
        '2010:1994': ('Barber Motorsports Park.svg', 'https://au.motorsport.com/indycar/news/series-birmingham-open-test-day-two-report/2401455/'),
        '2011:2799': ('Barber Motorsports Park.svg', 'https://au.motorsport.com/indycar/news/indycar-birmingham-test-report-2011-03-15/2546593/'),
        '2011:2336': ('Anhembi.svg', '2011_São_Paulo_Indy_300'),
        '2013:3500': ('Toronto, Ontario street circuit track map.svg', '2013_Honda_Indy_Toronto'),
        '2016:3682': ('Pocono Raceway 2024.svg', '2016_ABC_Supply_500'),
        '2018:3823': ('Barber Motorsports Park.svg', '2018_Honda_Indy_Grand_Prix_of_Alabama'),
        '2026:5549': ('Grand Prix of Washington D.C. Track Map.png', 'https://www.indycar.com/Schedule/2026/Washington-DC'),
        '2026:5531': ('Nashville Superspeedway diagram.svg', '2026_IndyCar_Series'),
    }
    item = archive.get(key.split(':', 1)[1])
    if item:
        return record(*item)
    groups = {
        'Phoenix-international-raceway.svg': ('1999:2198','2000:2186','2001:2171','2002:2154','2003:2138','2004:2122','2005:2105'),
        'Homestead-Miami Speedway track map--Speedway.svg': ('2001:2172','2002:2153'),
        'Watkins Glen International Long Circuit 2024.svg': ('2005:2119','2007:2082'),
        'Infineon (Sears Point) with emphasis on Moto-IRL track.svg': ('2005:2117','2006:2102'),
        'Atlanta Motor Speedway.svg': ('1999:2203','2000:2193','2001:2173'),
    }
    for file, keys in groups.items():
        if key.split(':', 1)[1] in keys:
            return record(file, f'{season}_IndyCar_Series' if year >= 2003 else f'{season}_Indy_Racing_League')
