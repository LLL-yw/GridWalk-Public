"""Import the four official open-test classifications of the 2024 Thermal weekend."""
import datetime
import re
import subprocess

from collect import get, OUT, update_archive
from indy_history import row


def sheet(number):
    url = f'https://www.indycar.com/-/media/Files/2024/NICS/02-THRM/indycar-results-OT-p{number}.pdf'
    text = subprocess.run(['pdftotext', '-layout', '-', '-'], input=get(url),
                          capture_output=True, check=True).stdout.decode()
    date = re.search(rf'Session:\s+Test Session {number}\s+(March \d+, 2024)', text)
    day = datetime.datetime.strptime(date[1], '%B %d, %Y').date().isoformat()
    rows = []
    for line in text.splitlines():
        if not re.match(r'^\s*\d+\s+\d+\s+', line):
            continue
        pos, num, rest = line.split(None, 2)
        driver, stats = re.split(r'\s+D/[CH]/F\s+', rest)
        surname, given = driver.replace(' (R)', '').split(', ')
        time, speed, diff, interval, best, laps = stats.split()
        result = row(pos, num, given.strip()+' '+surname.strip(), laps, time)
        result.update(speedMph=speed, gap=diff if pos!='1' else '')
        rows.append(result)
    total = int(re.search(r'Total Laps:\s+(\d+)',text)[1])
    if len(rows)!=27 or sum(int(r['laps']) for r in rows)!=total:
        raise ValueError(f'Incomplete Thermal session {number}')
    return dict(label=f'公开测试 {number}', date=day, source=url, rows=rows)


if __name__=='__main__':
    path = OUT/'indycar-2024.json'
    update_archive(path, {'indycar:2024:5456': [sheet(n) for n in range(1,5)]})
