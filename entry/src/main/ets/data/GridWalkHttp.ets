import { http } from '@kit.NetworkKit';
import { PrivacyAccess } from '../common/PrivacyAccess';

export const GRIDWALK_BACKEND_ORIGIN: string = 'https://api.leiyiwei.com';

interface HttpLimits {
  connectTimeout: number;
  readTimeout: number;
  deadlineMs: number;
  maxBytes: number;
}

export function responseHeader(headers: Object | undefined, name: string): string {
  const fields = (headers || {}) as Record<string, string | number>;
  const key = Object.keys(fields).find((field: string): boolean => field.toLowerCase() === name.toLowerCase());
  return key === undefined ? '' : String(fields[key]).trim();
}

export class GridWalkHttp {
  private static pending: Map<string, Promise<http.HttpResponse>> = new Map();

  static season(path: string): Promise<http.HttpResponse> {
    return GridWalkHttp.shared(path, { connectTimeout: 8000, readTimeout: 30000, deadlineMs: 38000, maxBytes: 5242880 });
  }

  static history(season: string): Promise<http.HttpResponse> {
    if (!/^\d{4}$/.test(season)) { throw new Error('赛季年份无效'); }
    return GridWalkHttp.shared(`/history/f1/${season}.json`, { connectTimeout: 3000, readTimeout: 8000, deadlineMs: 11000, maxBytes: 2000000 });
  }

  private static async shared(path: string, limits: HttpLimits, body?: string): Promise<http.HttpResponse> {
    const key = body === undefined ? path : path + '\n' + body;
    const pending = GridWalkHttp.pending.get(key);
    if (pending) {
      if (!PrivacyAccess.networkAllowed()) { throw new Error('未同意隐私声明，未联网'); }
      return pending;
    }
    const operation = GridWalkHttp.send(GRIDWALK_BACKEND_ORIGIN + path, limits, body);
    GridWalkHttp.pending.set(key, operation);
    try { return await operation; } finally { GridWalkHttp.pending.delete(key); }
  }

  static resultChanges(scope: string, versions: Record<string,string>): Promise<http.HttpResponse> {
    return GridWalkHttp.shared('/updates/' + scope,
      { connectTimeout: 8000, readTimeout: 30000, deadlineMs: 38000, maxBytes: 5242880 }, JSON.stringify(versions));
  }

  static async send(url: string, limits: HttpLimits, body?: string): Promise<http.HttpResponse> {
    // Check again at dispatch: queued Jolpica requests and cold-cache retries may start much later.
    if (!PrivacyAccess.networkAllowed()) { throw new Error('未同意隐私声明，未联网'); }
    const headers: Record<string, string> = { 'Accept': 'application/json', 'User-Agent': 'GridWalk (HarmonyOS)' };
    if (body !== undefined) {
      headers['Content-Type'] = 'application/json'; headers['X-GridWalk-Result-Format'] = '2';
      headers['X-GridWalk-Archive'] = 'confirmed'; headers['X-GridWalk-Reviewed'] = '1';
    }
    const options: http.HttpRequestOptions = {
      method: body === undefined ? http.RequestMethod.GET : http.RequestMethod.POST, extraData: body, header: headers, expectDataType: http.HttpDataType.STRING,
      usingCache: false, connectTimeout: limits.connectTimeout, readTimeout: limits.readTimeout, maxLimit: limits.maxBytes
    };
    const request = http.createHttp();
    let watchdog: number = -1;
    try {
      const timeout = new Promise<http.HttpResponse>((resolve, reject): void => {
        watchdog = setTimeout((): void => reject(new Error('同步超时，请稍后重试')), limits.deadlineMs);
      });
      return await Promise.race([request.request(url, options), timeout]);
    } finally {
      clearTimeout(watchdog);
      request.destroy();
    }
  }
}
