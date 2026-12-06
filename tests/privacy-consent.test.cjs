const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const filename = 'domain/PrivacyConsent.ets';
let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
source = source.replace(/^import .*;\r?$/gm, '');
source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
source = source.replace(/\bexport\s+(?=(?:class|function|const|let|interface)\b)/g, '');
const context = vm.createContext({});
vm.runInContext(source, context, { filename });
const api = vm.runInContext(`({
  allowsNetwork, hostedLinks, isPrivacyServiceUnavailable, privacyEventAgreed,
  PRIVACY_AGREEMENT_TYPE, FULL_MODE_AGREED, PRIVACY_STATEMENT_LINK, USER_AGREEMENT_LINK, NOT_HOSTED_CODE
})`, context);

test('network waits for a full-mode privacy agreement and ignores a user-agreement row', () => {
  assert.equal(api.allowsNetwork([], false), false);
  assert.equal(api.allowsNetwork([{ type: api.PRIVACY_AGREEMENT_TYPE, result: 0 }], false), false);
  assert.equal(api.allowsNetwork([{ type: api.PRIVACY_AGREEMENT_TYPE, result: 2 }], false), false);
  assert.equal(api.allowsNetwork([{ type: 2, result: api.FULL_MODE_AGREED }], false), false);
  assert.equal(api.allowsNetwork([
    { type: 2, result: 1 },
    { type: api.PRIVACY_AGREEMENT_TYPE, result: api.FULL_MODE_AGREED }
  ], false), true);
});

test('a missing privacy manager allows network so debug and emulator builds still load', () => {
  assert.equal(api.isPrivacyServiceUnavailable(api.NOT_HOSTED_CODE), true);
  assert.equal(api.isPrivacyServiceUnavailable(1006700001), false);
  assert.equal(api.allowsNetwork([], true), true);
  assert.equal(api.allowsNetwork([{ type: 1, result: 0 }], true), true);
});

test('hosted links come from the service and stay empty when it is unavailable', () => {
  const ready = api.hostedLinks([
    { type: api.PRIVACY_STATEMENT_LINK, url: 'https://privacy.example/statement' },
    { type: api.USER_AGREEMENT_LINK, url: 'https://privacy.example/terms' },
    { type: api.PRIVACY_STATEMENT_LINK, url: '' }
  ], false);
  assert.equal(ready.available, true);
  assert.equal(ready.statementUrl, 'https://privacy.example/statement');
  assert.equal(ready.agreementUrl, 'https://privacy.example/terms');
  assert.equal(ready.hint, '');
  const missing = api.hostedLinks([], false);
  assert.equal(missing.available, false);
  assert.match(missing.hint, /未取得/);
  const offline = api.hostedLinks([{ type: 1, url: 'https://should-not-show.example' }], true);
  assert.equal(offline.available, false);
  assert.equal(offline.statementUrl, '');
  assert.match(offline.hint, /未托管/);
});

test('the privacy sign event loads data only for this clone after full agreement', () => {
  assert.equal(api.privacyEventAgreed(JSON.stringify({ resultType: 1, appIndex: 0 }), 0).agreed, true);
  assert.equal(api.privacyEventAgreed(JSON.stringify({ resultType: 0, appIndex: 0 }), 0).agreed, false);
  assert.equal(api.privacyEventAgreed(JSON.stringify({ resultType: 1, appIndex: 2 }), 0).agreed, false);
  assert.equal(api.privacyEventAgreed(JSON.stringify({ resultType: 1, appIndex: 2 }), 2).agreed, true);
  assert.equal(api.privacyEventAgreed('not-json', 0).agreed, false);
  assert.equal(api.privacyEventAgreed('', 0).agreed, false);
});

test('release and debug builds use their respective network policy when hosted privacy is unavailable', () => {
  const access = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/common/PrivacyAccess.ets'), 'utf8');
  const body = access.slice(access.indexOf('  static networkAllowed()'), access.indexOf('  static links()'));
  for (const debug of [true, false]) {
    const native = { getAppPrivacyResult() { throw { code: api.NOT_HOSTED_CODE }; } };
    const env = { DEBUG: debug, PRODUCT_NAME: "default", privacyManager: native, allowsNetwork: api.allowsNetwork,
      isPrivacyServiceUnavailable: api.isPrivacyServiceUnavailable, hilog: { info() {}, warn() {}, error() {} }, TAG: '', DOMAIN: 0 };
    const Gate = vm.runInNewContext(stripTypeScriptTypes('(class Gate {' + body + '})'), env);
    assert.equal(Gate.networkAllowed(), debug);
    native.getAppPrivacyResult = () => [];
    assert.equal(Gate.networkAllowed(), false);
    env.PRODUCT_NAME = "networkTest";
    assert.equal(Gate.networkAllowed(), debug);
  }
});
