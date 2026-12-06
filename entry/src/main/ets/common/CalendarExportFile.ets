import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

/** Own sandbox cache only. Retain shared files so receivers can open them after the sheet closes. */
export class CalendarExportFile {
  static write(context: common.UIAbilityContext, content: string, now: number = Date.now()): string {
    const bytes = new util.TextEncoder().encodeInto(content);
    if (bytes.byteLength === 0 || bytes.byteLength > 250000) { throw new Error('日历文件大小无效'); }
    CalendarExportFile.cleanup(context.cacheDir, now);
    const path = `${context.cacheDir}/harf1-weekend-${now}-${util.generateRandomUUID()}.ics`;
    let created = false;
    try {
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      created = true;
      try {
        const written = fileIo.writeSync(file.fd, bytes.buffer as ArrayBuffer);
        if (written !== bytes.byteLength) { throw new Error('日历文件未完整写入'); }
      } finally { fileIo.closeSync(file); }
      return fileUri.getUriFromPath(path);
    } catch (error) {
      if (created) { try { fileIo.unlinkSync(path); } catch (cleanupError) { /* Retry own stale exports later. */ } }
      throw error as Error;
    }
  }

  private static cleanup(cacheDir: string, now: number): void {
    try {
      for (const name of fileIo.listFileSync(cacheDir, { recursion: false })) {
        const match = /^harf1-weekend-(-?\d{1,16})-[0-9a-fA-F-]{36}\.ics$/.exec(name);
        if (match && now - Number(match[1]) > 86400000) {
          try { fileIo.unlinkSync(`${cacheDir}/${name}`); } catch (error) { /* Do not block a new export. */ }
        }
      }
    } catch (error) { /* Cache enumeration is optional; writing will report its own failure. */ }
  }
}
