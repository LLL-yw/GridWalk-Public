/** Pure decisions for Huawei hosted privacy. No SDK calls. */

export const PRIVACY_AGREEMENT_TYPE: number = 1;
export const FULL_MODE_AGREED: number = 1;
export const PRIVACY_STATEMENT_LINK: number = 1;
export const USER_AGREEMENT_LINK: number = 2;
/** getAppPrivacyMgmtInfo / getAppPrivacyResult: service not used, including emulator. */
export const NOT_HOSTED_CODE: number = 1006700003;
export const PRIVACY_STATE_EVENT: string = 'usual.event.PRIVACY_STATE_CHANGED';

export interface PrivacySign {
  type: number;
  result: number;
}

export interface PrivacyLink {
  type: number;
  url: string;
}

export interface HostedPrivacyLinks {
  statementUrl: string;
  agreementUrl: string;
  available: boolean;
  hint: string;
}

export interface PrivacyEventDecision {
  agreed: boolean;
}

interface PrivacyEventBody {
  resultType?: number;
  appIndex?: number;
}

/**
 * Network is allowed only after FULL_MODE_AGREED on the privacy agreement.
 * When the privacy manager API is unavailable (1006700003), callers pass
 * serviceUnavailable=true so debug and emulator builds can still load data.
 */
export function allowsNetwork(results: PrivacySign[], serviceUnavailable: boolean): boolean {
  if (serviceUnavailable) {
    return true;
  }
  for (let index: number = 0; index < results.length; index++) {
    const item: PrivacySign = results[index];
    if (item.type === PRIVACY_AGREEMENT_TYPE) {
      return item.result === FULL_MODE_AGREED;
    }
  }
  return false;
}

export function isPrivacyServiceUnavailable(code: number): boolean {
  return code === NOT_HOSTED_CODE;
}

export function hostedLinks(links: PrivacyLink[], serviceUnavailable: boolean): HostedPrivacyLinks {
  if (serviceUnavailable) {
    return {
      statementUrl: '',
      agreementUrl: '',
      available: false,
      hint: '当前环境未托管隐私声明，入口暂不可用'
    };
  }
  let statementUrl: string = '';
  let agreementUrl: string = '';
  for (let index: number = 0; index < links.length; index++) {
    const link: PrivacyLink = links[index];
    if (typeof link.url !== 'string' || link.url.length === 0) {
      continue;
    }
    if (link.type === PRIVACY_STATEMENT_LINK) {
      statementUrl = link.url;
    } else if (link.type === USER_AGREEMENT_LINK) {
      agreementUrl = link.url;
    }
  }
  if (statementUrl.length === 0 && agreementUrl.length === 0) {
    return {
      statementUrl: '',
      agreementUrl: '',
      available: false,
      hint: '未取得托管的协议链接'
    };
  }
  return { statementUrl: statementUrl, agreementUrl: agreementUrl, available: true, hint: '' };
}

/** resultType 1 agrees full mode. A different clone index is ignored. */
export function privacyEventAgreed(raw: string, currentClone: number): PrivacyEventDecision {
  try {
    const parsed: PrivacyEventBody = JSON.parse(raw) as PrivacyEventBody;
    const index: number = typeof parsed.appIndex === 'number' ? parsed.appIndex : 0;
    if (index !== currentClone) {
      return { agreed: false };
    }
    return { agreed: parsed.resultType === FULL_MODE_AGREED };
  } catch (error) {
    return { agreed: false };
  }
}
