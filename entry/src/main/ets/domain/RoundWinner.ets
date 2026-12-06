import { HistoryRound } from './ChampionshipHistory';
import { SeriesEvent } from './SeriesMeeting';
import { sessionTitle } from './WeekendSessions';
import { F1Names } from '../common/F1Names';
import { NameStyle } from './DisplayPreferences';
import { DriverDirectory } from './DriverDirectory';
import { juniorSessionId } from './ProvisionalPoints';

interface WinningResult { key: string; date: string; name: string; label: string; provisional: boolean; }

function juniorWinnerSession(series: string, year: number, key: string): string {
  const race = /^race-([123])$/.exec(key);
  if (!race) { return key; }
  if (year === 2021) { return race[1] === '3' ? 'feature-race' : 'sprint-race-' + race[1]; }
  if ((series === 'F2' && year >= 2017 || series === 'F3' && year >= 2019) && year <= 2020) {
    return race[1] === '1' ? 'feature-race' : race[1] === '2' ? 'sprint-race' : key;
  }
  return key;
}

export function f1RoundWinner(round: HistoryRound, style: NameStyle): string {
  const race = round.sessions.find(session => session.id === 'race');
  return (race?.rows || []).filter(row => row.position === '1')
    .map(row => F1Names.driver(row.id, row.name, style)).join(' / ');
}

export function regionalRoundWinner(series: string, events: SeriesEvent[]): string {
  const winners: WinningResult[] = [];
  for (const event of events) {
    if (event.status !== 'completed') { continue; }
    const session = event.sessions.find(s => /^(?:feature-race|sprint(?:-race)?|races?)(?:[- ](?:[123]|i{1,3}))?$/i.test(s.id));
    if (!session || session.status === 'cancelled') { continue; }
    const first = event.classification.find(row => row.position === 1);
    if (!first) { continue; }
    let name = first.drivers.filter(driver => !!driver.trim()).join(' / ');
    if (series === 'WEC') {
      const car = first.number ? '#' + first.number + ' 车组' : '';
      name = [car, name || first.team].filter(value => !!value).join(' · ');
    }
    if (!name) { continue; }
    const junior = series === 'F2' || series === 'F3';
    const key = junior ? juniorWinnerSession(series, Number(event.id.split(':')[1]), juniorSessionId(session.id)) : session.id;
    const label = junior ? sessionTitle(key) + ' · ' : '';
    const date = event.date || event.raceSchedule?.find(s => s.id === session.id)?.date || '';
    const provisional = event.classificationStatus === 'provisional';
    const prior = winners.find(w => w.key === key && (!date || !w.date || w.date === date) &&
      (name === w.name || (junior && DriverDirectory.sameDriverName(w.name, name))));
    if (prior) {
      if (prior.provisional && !provisional || prior.provisional === provisional && name.length > prior.name.length) {
        prior.name = name; prior.provisional = provisional;
      }
      if (!prior.date) { prior.date = date; }
    } else { winners.push({ key: key, date: date, name: name, label: label, provisional: provisional }); }
  }
  return winners.map(w => w.label + w.name + (w.provisional ? '（暂定）' : '')).join('\n');
}
