/**
 * The web page where anyone adds a Google Photos album to the photo frame. It
 * lives in a Google Sheet: Extensions > Apps Script, paste this, then Deploy >
 * New deployment > Web app, execute as yourself, access for Anyone.
 * After changing this code: Deploy > Manage deployments > Edit > New version.
 *
 * The sheet gets three tabs: Albumok (the list; delete a row to take an album
 * off), Napló (the PC's log, newest first) and Laptop (the key frame-sync.ps1
 * asks for). Functions ending in _ can't be called from the page. A ' in front
 * keeps the sheet from reading text as a formula or a date.
 *
 * @OnlyCurrentDoc
 */
const LINK = /https:\/\/photos\.(?:app\.goo\.gl\/[\w-]+|google\.com\/share\/[^\s"'<>]+)/;
const TABS = { Albumok: ['Mikor', 'Név', 'Link'], 'Napló': ['A laptop naplója, a legújabb felül'], Laptop: ['Kulcs'] };

function doGet(e) {
  const key = e && e.parameter && e.parameter.key;
  if (key) return json_(key === key_() ? { albums: albums_().map(a => ({ name: a.name, link: a.link })) } : { error: 'wrong key' });
  key_();   // the first visit makes the tabs and the key
  return HtmlService.createHtmlOutput(PAGE).setTitle('Képkeret').addMetaTag('viewport', 'width=device-width, initial-scale=1');
}

function doPost(e) {   // the PC sends its log
  if (e.parameter.key !== key_()) return json_({ error: 'wrong key' });
  const lines = String(e.parameter.log || '').split('\n').filter(String).reverse().map(line => ["'" + line]);
  const tab = tab_('Napló');
  if (tab.getLastRow() > 1) tab.getRange(2, 1, tab.getLastRow() - 1, 1).clearContent();
  if (lines.length) tab.getRange(2, 1, lines.length, 1).setValues(lines);
  return json_({ ok: true });
}

function add(pasted, name) {   // called from the page
  const link = (String(pasted).match(LINK) || [])[0];
  if (!link) return { ok: false, text: /photos\.google\.com/.test(pasted)
    ? 'Ez a link csak neked nyílik meg. Az albumban nyomd meg a Megosztás gombot, és az ott létrehozott linket illeszd be.'
    : 'Ebben nem találok Google Fotók-linket. Így kezdődik: https://photos.app.goo.gl/' };
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const list = albums_();
    if (list.some(a => a.link === link)) return { ok: true, text: 'Ez az album már a listán van.', names: names() };
    if (list.length >= 200) return { ok: false, text: 'Betelt a lista.' };
    const label = String(name || '').replace(/\s+/g, ' ').trim().slice(0, 60) || 'Album ' + (list.length + 1);
    tab_('Albumok').appendRow([new Date(), "'" + label, link]);
    SpreadsheetApp.flush();
    return { ok: true, text: 'Kész! A képek fél órán belül elindulnak a képkeretre, ha a laptop be van kapcsolva.', names: names() };
  } finally { lock.releaseLock(); }
}

function names() { return albums_().map(a => a.name); }   // called from the page; never sends the links

function albums_() {
  return tab_('Albumok').getDataRange().getValues().slice(1)
    .map(row => ({ name: String(row[1]).replace(/^'/, '').trim(), link: (String(row[2]).match(LINK) || [])[0] })).filter(a => a.link);
}

function key_() {
  const cell = tab_('Laptop').getRange(2, 1);
  if (!cell.getValue()) { cell.setValue('k' + Utilities.getUuid().replace(/-/g, '')); SpreadsheetApp.flush(); }
  return String(cell.getValue());
}

function tab_(name) {
  const book = SpreadsheetApp.getActive();
  let tab = book.getSheetByName(name);
  if (!tab) { tab = book.insertSheet(name); tab.appendRow(TABS[name]); tab.setFrozenRows(1); }
  return tab;
}

function json_(data) { return ContentService.createTextOutput(JSON.stringify(data)).setMimeType(ContentService.MimeType.JSON); }

const PAGE = `<!DOCTYPE html>
<html lang="hu"><head><base target="_top"><meta charset="utf-8"><style>
  :root { color-scheme: light dark }
  body { font: 18px/1.5 system-ui, sans-serif; max-width: 30rem; margin: 0 auto; padding: 1.5rem 1.25rem; color: #222; background: #fff }
  h1 { font-size: 1.6rem; line-height: 1.25; margin: 0 0 .5rem } h2 { font-size: 1.1rem; margin: 2rem 0 .25rem }
  p, ol, ul { margin: .5rem 0 } ol, ul { padding-left: 1.4rem }
  label { display: block; margin-top: 1.1rem; font-weight: 600 } label span { font-weight: 400; color: #666 }
  input { box-sizing: border-box; width: 100%; font: inherit; padding: .7rem; margin-top: .3rem; border: 1px solid #888; border-radius: .5rem; background: transparent; color: inherit }
  button { width: 100%; font: inherit; font-weight: 600; padding: .85rem; margin-top: 1.25rem; border: 0; border-radius: .5rem; background: #1a5fb4; color: #fff }
  button:disabled { opacity: .6 } #answer { min-height: 1.5em; margin-top: 1rem; font-weight: 600 } .good { color: #1b6e2e } .bad { color: #b3261e }
  @media (prefers-color-scheme: dark) { body { background: #181818; color: #eee } label span { color: #aaa } .good { color: #7ddc92 } .bad { color: #ff9d94 } }
</style></head><body>
<h1>Album a képkeretre</h1>
<ol><li>Nyisd meg az albumot a Google Fotókban.</li><li>Nyomd meg a <b>Megosztás</b> gombot, és másold ki a linket.</li><li>Illeszd be ide.</li></ol>
<form id="form">
  <label>Az album linkje<input id="link" required autocomplete="off" inputmode="url" placeholder="https://photos.app.goo.gl/…"></label>
  <label>Neve <span>(nem kötelező)</span><input id="name" maxlength="60" autocomplete="off" placeholder="pl. Balaton 2026"></label>
  <button id="send">Mehet a képkeretre</button>
</form>
<p id="answer" role="status"></p>
<section id="have" hidden><h2>Eddig hozzáadott albumok</h2><ul id="list"></ul></section>
<script>
  const $ = id => document.getElementById(id);
  const show = names => { $('have').hidden = !names.length; $('list').replaceChildren(...names.map(n => { const li = document.createElement('li'); li.textContent = n; return li })) };
  const say = (text, good) => { $('answer').textContent = text; $('answer').className = good ? 'good' : 'bad' };
  $('form').onsubmit = e => {
    e.preventDefault(); $('send').disabled = true; $('answer').className = ''; $('answer').textContent = 'Küldöm…';
    google.script.run
      .withSuccessHandler(r => { $('send').disabled = false; say(r.text, r.ok); if (r.names) show(r.names); if (r.ok) $('form').reset() })
      .withFailureHandler(() => { $('send').disabled = false; say('Most nem sikerült. Próbáld újra egy perc múlva.', false) })
      .add($('link').value, $('name').value);
  };
  google.script.run.withSuccessHandler(show).names();
</script></body></html>`;
