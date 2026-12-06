export const JUNIOR_VENUE_ALIASES: Map<string, string> = new Map<string, string>([
  ['albert_park', 'melbourne|australia|alb'], ['bahrain', 'bahrain|sakhir|bhr'], ['jeddah', 'jeddah|saudi|jed|jdh'],
  ['imola', 'imola|emilia|imo'], ['monaco', 'monaco|monte.carlo|mon|mco'], ['catalunya', 'barcelona|catalunya|spain|cat'],
  ['red_bull_ring', 'spielberg|austria|rbr'], ['silverstone', 'silverstone|united kingdom|british|sil'],
  ['spa', 'spa|belgium'], ['hungaroring', 'budapest|hungaroring|hungary|hun'], ['monza', 'monza|mnz'],
  ['baku', 'baku|azerbaijan|bak'], ['losail', 'lusail|losail|qatar|lus'], ['yas_marina', 'yas|abu dhabi|united arab emirates|ymc'],
  ['miami', 'miami|mia'], ['villeneuve', 'montr[eé]al|montreal|canada|mtl'], ['madring', 'madrid|madring|mad']
]);

const knownVenue = new RegExp('(?:^|[^a-z])(?:' + Array.from(JUNIOR_VENUE_ALIASES.values()).join('|') + ')(?:$|[^a-z])', 'i');

export function matchesJuniorVenue(venue: RegExp, id: string, name: string): boolean {
  if (venue.test(id)) { return true; }
  // A country-level display name can cover multiple venues in one season.
  return !id.includes(':wiki:') && !knownVenue.test(id) && venue.test(name);
}
