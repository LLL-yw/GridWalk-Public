import { common } from '@kit.AbilityKit';
import { homeCover } from './HomeCoverArtwork';
import { util } from '@kit.ArkTS';

export interface ModelCredit {
  title: string;
  url: string;
  credit: string;
  face?: string;
  rim?: string;
  length?: number;
  turns?: number;
  licenseUrl?: string;
}
export interface RaceEvidence {
  source: string;
  layoutSource?: string;
  variant?: string;
}
interface LayoutDirectory {
  events: Record<string, string>;
  models: Record<string, ModelCredit>;
  evidence: Record<string, RaceEvidence>;
  aliases: Record<string, string>;
}

// Future calendars can have a reviewed layout before their event enters the historical index.
export function eventTrackKey(book: LayoutDirectory, event: string, alternate: string = ''): string {
  if (book.events[event]) { return event; }
  if (book.events[book.aliases[event]]) { return book.aliases[event]; }
  if (book.events[alternate]) { return alternate; }
  return book.aliases[alternate] || '';
}

export function widgetTrackModel(book: LayoutDirectory, event: string, alternate: string = ''): string {
  return book.events[eventTrackKey(book, event, alternate)] || homeCover(event)[1] || homeCover(alternate)[1] || '';
}

let directory: Promise<LayoutDirectory> | undefined;

export function readDirectory(context: common.UIAbilityContext | common.FormExtensionContext): Promise<LayoutDirectory> {
  if (!directory) {
    directory = context.resourceManager.getRawFileContent('event-tracks/index.json')
      .then((bytes: Uint8Array): LayoutDirectory =>
        JSON.parse(new util.TextDecoder().decodeToString(bytes)) as LayoutDirectory)
      .catch((error: Error): LayoutDirectory => { directory = undefined; throw error; });
  }
  return directory;
}

