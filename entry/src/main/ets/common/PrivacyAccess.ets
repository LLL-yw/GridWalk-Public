import { DEBUG, PRODUCT_NAME } from 'BuildProfile';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { privacyManager } from '@kit.AppGalleryKit';
import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import {
  allowsNetwork, hostedLinks, isPrivacyServiceUnavailable, privacyEventAgreed, PrivacyLink, PrivacySign,
  PRIVACY_STATE_EVENT, HostedPrivacyLinks
} from '../domain/PrivacyConsent';

const DOMAIN: number = 0xF1A2;
const TAG: string = 'GridWalkPrivacy';

/** SDK adapter. Node tests cover PrivacyConsent, not this file. */
export class PrivacyAccess {
  /**
   * True when the hosted privacy agreement is FULL_MODE_AGREED.
   * Error 1006700003 (not hosted, or emulator) allows the debug build to use the network.
   * Any other failure blocks network.
   */
  static networkAllowed(): boolean {
    const product: string = PRODUCT_NAME;
    if (DEBUG && product === 'networkTest') { return true; }
    try {
      const results: privacyManager.AppPrivacyResult[] = privacyManager.getAppPrivacyResult();
      const signs: PrivacySign[] = [];
      for (let index: number = 0; index < results.length; index++) {
        signs.push({ type: results[index].type, result: results[index].result });
      }
      const allowed: boolean = allowsNetwork(signs, false);
      if (!allowed) {
        hilog.info(DOMAIN, TAG, 'privacy not agreed; skip network');
      }
      return allowed;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      if (isPrivacyServiceUnavailable(failure.code)) {
        hilog.warn(DOMAIN, TAG, 'hosted privacy unavailable code=%{public}d',
          failure.code);
        return allowsNetwork([], DEBUG);
      }
      hilog.error(DOMAIN, TAG, 'getAppPrivacyResult failed code=%{public}d', failure.code);
      return false;
    }
  }

  static links(): HostedPrivacyLinks {
    try {
      const info: privacyManager.AppPrivacyMgmtInfo = privacyManager.getAppPrivacyMgmtInfo();
      const links: PrivacyLink[] = [];
      const rows: privacyManager.AppPrivacyLink[] = info.privacyInfo;
      for (let index: number = 0; index < rows.length; index++) {
        links.push({ type: rows[index].type, url: rows[index].url });
      }
      return hostedLinks(links, false);
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      hilog.warn(DOMAIN, TAG, 'getAppPrivacyMgmtInfo code=%{public}d', failure.code);
      return hostedLinks([], isPrivacyServiceUnavailable(failure.code));
    }
  }

  static subscribe(currentClone: number, onAgreed: () => void): Promise<commonEventManager.CommonEventSubscriber | undefined> {
    const info: commonEventManager.CommonEventSubscribeInfo = { events: [PRIVACY_STATE_EVENT] };
    return commonEventManager.createSubscriber(info).then((subscriber: commonEventManager.CommonEventSubscriber) => {
      try {
        commonEventManager.subscribe(subscriber, (err: BusinessError, data: commonEventManager.CommonEventData) => {
          if (err) {
            hilog.error(DOMAIN, TAG, 'privacy event failed code=%{public}d', err.code);
            return;
          }
          const raw: string = typeof data.data === 'string' ? data.data : '';
          if (privacyEventAgreed(raw, currentClone).agreed) {
            hilog.info(DOMAIN, TAG, 'privacy agreed; load data');
            onAgreed();
          }
        });
      } catch (error) {
        const failure: BusinessError = error as BusinessError;
        hilog.error(DOMAIN, TAG, 'subscribe privacy event code=%{public}d', failure.code);
      }
      return subscriber;
    }).catch((error: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'create privacy subscriber code=%{public}d', error.code);
      return undefined;
    });
  }

  static unsubscribe(subscriber: commonEventManager.CommonEventSubscriber | undefined): void {
    if (subscriber === undefined) {
      return;
    }
    try {
      commonEventManager.unsubscribe(subscriber);
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      hilog.warn(DOMAIN, TAG, 'unsubscribe privacy event code=%{public}d', failure.code);
    }
  }
}
