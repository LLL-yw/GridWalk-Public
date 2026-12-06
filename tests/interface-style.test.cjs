const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const source = fs.readFileSync('entry/src/main/ets/common/InterfaceStyle.ets', 'utf8').replace(/export /g, '');
const style = vm.runInNewContext(stripTypeScriptTypes(source) + '\n({normalizeAccent, interfaceAccent})');

test('shared palettes reuse stable colors across rows and isolate default, custom and previous themes', () => {
  const theme = fs.readFileSync('entry/src/main/ets/common/Theme.ets', 'utf8')
    .replace(/^import .*;\r?$/gm, '').replace(/export /g, '');
  const palette = vm.runInNewContext(stripTypeScriptTypes(theme) + '\npalette', { interfaceAccent: style.interfaceAccent });
  const light = palette(false);
  const dark = palette(true);
  const teal = palette(false, '#197C76');
  const tealInk = teal.accent;
  assert.equal(palette(false, '#197C76'), teal);
  assert.notEqual(palette(true, '#197C76'), teal);
  assert.notEqual(palette(false, '#AF4566').accent, tealInk);
  assert.equal(teal.accent, tealInk);
  assert.equal(palette(false), light);
  assert.equal(palette(true), dark);
  assert.equal(light.accent, '#96410C');
  assert.equal(dark.accent, '#FFAE71');
});

function luminance(hex) {
  const rgb = hex.slice(1).match(/../g).map(c => parseInt(c,16)/255)
    .map(c => c <= 0.04045 ? c/12.92 : ((c+0.055)/1.055)**2.4);
  return rgb[0]*0.2126 + rgb[1]*0.7152 + rgb[2]*0.0722;
}

test('theme preference accepts a six digit color and restores both original accents', () => {
  assert.equal(style.normalizeAccent(' 19aCbB '),'#19ACBB');
  for (const invalid of ['', '#123', '#1234567', 'orange', '#GG0000']) {
    assert.equal(style.normalizeAccent(invalid),'');
  }
  assert.equal(style.interfaceAccent(false,''),'#96410C');
  assert.equal(style.interfaceAccent(true,''),'#FFAE71');
});

test('custom text, icons and Dock selection remain readable across both palettes', () => {
  for (const chosen of ['#000000','#FFFFFF','#FFFF00','#987654','#008E8E','#197C76']) {
    for (const dark of [true,false]) {
      const accent = luminance(style.interfaceAccent(dark,chosen));
      const bg = luminance(dark ? '#32312D' : '#EDEDEA');
      assert.ok((Math.max(accent,bg)+0.05)/(Math.min(accent,bg)+0.05) >= 4.5);
    }
  }
});

test('native scroll effects follow each tab independently and only collapse the overview header', () => {
  const index = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');
  for (const [tab, scroller] of ['overview', 'season', 'widgets', 'settings'].entries()) {
    assert.ok(index.includes(`this.tabPage(${tab}, this.${scroller}Scroller)`));
  }
  assert.match(index, /bindToScrollable\(\[scroller\]\)/);
  assert.match(index, /hideTitleArea: index === 0, hideBottomBuilder: index === 0/);
  assert.match(index, /hideStatusBar: false/);
});
