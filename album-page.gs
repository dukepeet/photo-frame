/**
 * The web page where anyone adds a Google Photos album to the photo frame, or
 * switches one off. It lives in a Google Sheet: Extensions > Apps Script, paste
 * this, then Deploy > New deployment > Web app, execute as yourself, access for
 * Anyone.
 * After changing this code: Deploy > Manage deployments > Edit > New version.
 *
 * The sheet gets three tabs: Albumok (the list; "ki" in the last column keeps an
 * album off the frame, a deleted row takes it off the page too), Napló (the PC's
 * log, newest first) and Laptop (the key frame-sync.ps1 asks for, and the album
 * given at its setup, which is put on the list once). Functions ending in _ can't
 * be called from the page. A ' in front keeps the sheet from reading text as a
 * formula or a date.
 *
 * @OnlyCurrentDoc
 */
const LINK = /https:\/\/photos\.(?:app\.goo\.gl\/[\w-]+|google\.com\/share\/[^\s"'<>]+)/;
const TABS = { Albumok: ['Mikor', 'Név', 'Link', 'Be/ki'], 'Napló': ['A laptop naplója, a legújabb felül'], Laptop: ['Kulcs', 'Átvett album'] };

function doGet(e) {
  const key = e && e.parameter && e.parameter.key;
  if (key) return json_(key === key_() ? forPc_() : { error: 'wrong key' });
  key_();   // the first visit makes the tabs and the key
  return HtmlService.createHtmlOutput(PAGE).setTitle('Képkeret').addMetaTag('viewport', 'width=device-width, initial-scale=1');
}

function doPost(e) {   // the PC sends its log, or the album given at its setup
  if (e.parameter.key !== key_()) return json_({ error: 'wrong key' });
  if (e.parameter.main) { take_(String(e.parameter.main)); return json_(forPc_()); }
  const lines = String(e.parameter.log || '').split('\n').filter(String).reverse().map(line => ["'" + line]);
  const tab = tab_('Napló');
  if (tab.getLastRow() > 1) tab.getRange(2, 1, tab.getLastRow() - 1, 1).clearContent();
  if (lines.length) tab.getRange(2, 1, lines.length, 1).setValues(lines);
  return json_({ ok: true });
}

function forPc_() {   // the albums that are on, and which setup album is already on the list
  return { main: String(tab_('Laptop').getRange(2, 2).getValue()), albums: albums_().filter(a => a.on).map(a => ({ name: a.name, link: a.link })) };
}

function take_(main) {   // puts the PC's setup album on the list. Only once, so it can be switched off or deleted like the rest
  const link = (main.match(LINK) || [])[0];
  if (!link) return;
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const taken = tab_('Laptop').getRange(2, 2);
    if (String(taken.getValue()) === main) return;
    if (!albums_().some(a => a.link === link)) tab_('Albumok').appendRow([new Date(), 'Fő album', link, 'be']);
    taken.setValue(main);
    SpreadsheetApp.flush();
  } finally { lock.releaseLock(); }
}

function add(pasted, name) {   // called from the page
  const link = (String(pasted).match(LINK) || [])[0];
  if (!link) return { ok: false, text: /photos\.google\.com/.test(pasted)
    ? 'Ez a link csak neked nyílik meg. Az albumban nyomd meg a Megosztás gombot, és az ott létrehozott linket illeszd be.'
    : 'Ebben nem találok Google Fotók-linket. Így kezdődik: https://photos.app.goo.gl/' };
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const all = albums_(), had = all.find(a => a.link === link);
    if (had && had.on) return { ok: true, text: 'Ez az album már a listán van.', list: list() };
    if (had) {
      set_(had, true);
      return { ok: true, text: 'Ez az album ki volt kapcsolva, most újra bekapcsoltam.', list: list() };
    }
    if (all.length >= 200) return { ok: false, text: 'Betelt a lista.' };
    const label = String(name || '').replace(/\s+/g, ' ').trim().slice(0, 60) || 'Album ' + (all.length + 1);
    tab_('Albumok').appendRow([new Date(), "'" + label, link, 'be']);
    SpreadsheetApp.flush();
    return { ok: true, text: 'Kész! A képek fél órán belül elindulnak a képkeretre, ha a laptop be van kapcsolva.', list: list() };
  } finally { lock.releaseLock(); }
}

function turn(row, name, on) {   // called from the page: the switch next to an album
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const album = albums_().find(a => a.row === row && a.name === name);   // the sheet may have changed since the page was opened
    if (!album) return { ok: false, text: 'Közben megváltozott a lista. Ez a mostani, próbáld újra.', list: list() };
    set_(album, on === true);
    return { ok: true, text: on === true ? 'Bekapcsolva. A képei fél órán belül elindulnak a képkeretre, ha a laptop be van kapcsolva.'
      : 'Kikapcsolva. A képei nagyjából egy órán belül lekerülnek a képkeretről, ha a laptop be van kapcsolva.' };
  } finally { lock.releaseLock(); }
}

function list() { return albums_().map(a => ({ row: a.row, name: a.name, on: a.on })); }   // called from the page; never sends the links

function albums_() {   // an album is on unless its last column says "ki"; a link that is there twice counts once
  return tab_('Albumok').getDataRange().getValues()
    .map((row, i) => ({ row: i + 1, name: String(row[1]).replace(/^'/, '').trim(), link: (String(row[2]).match(LINK) || [])[0],
      on: String(row[3] || '').trim().toLowerCase() !== 'ki' }))
    .filter((a, i, all) => a.link && all.findIndex(b => b.link === a.link) === i);
}

function set_(album, on) { tab_('Albumok').getRange(album.row, 4).setValue(on ? 'be' : 'ki'); SpreadsheetApp.flush(); }

function key_() {
  const cell = tab_('Laptop').getRange(2, 1);
  if (!cell.getValue()) { cell.setValue('k' + Utilities.getUuid().replace(/-/g, '')); SpreadsheetApp.flush(); }
  return String(cell.getValue());
}

function tab_(name) {
  const book = SpreadsheetApp.getActive();
  let tab = book.getSheetByName(name);
  if (!tab) { tab = book.insertSheet(name); tab.appendRow(TABS[name]); tab.setFrozenRows(1); }
  else if (tab.getLastColumn() < TABS[name].length) tab.getRange(1, 1, 1, TABS[name].length).setValues([TABS[name]]);   // made before the switches
  return tab;
}

function json_(data) { return ContentService.createTextOutput(JSON.stringify(data)).setMimeType(ContentService.MimeType.JSON); }

const PAGE = `<!DOCTYPE html>
<html lang="hu"><head><base target="_top"><meta charset="utf-8"><style>
  :root { color-scheme: light dark }
  body { font: 18px/1.5 system-ui, sans-serif; max-width: 30rem; margin: 0 auto; padding: 1.5rem 1.25rem; color: #222; background: #fff }
  h1 { font-size: 1.6rem; line-height: 1.25; margin: 0 0 .5rem } h2 { font-size: 1.1rem; margin: 2rem 0 .25rem }
  p, ol, ul { margin: .5rem 0 } ol { padding-left: 1.4rem } ul { padding: 0; list-style: none }
  label { display: block; margin-top: 1.1rem; font-weight: 600 } label span { font-weight: 400; color: #666 }
  input { box-sizing: border-box; width: 100%; font: inherit; padding: .7rem; margin-top: .3rem; border: 1px solid #888; border-radius: .5rem; background: transparent; color: inherit }
  button { width: 100%; font: inherit; font-weight: 600; padding: .85rem; margin-top: 1.25rem; border: 0; border-radius: .5rem; background: #1a5fb4; color: #fff }
  button:disabled { opacity: .6 } #answer { min-height: 1.5em; margin-top: 1rem; font-weight: 600 } .good { color: #1b6e2e } .bad { color: #b3261e }
  ul li { border-top: 1px solid #8886 } li p { margin: 0 0 .75rem; font-size: .9rem } li p:empty { display: none }
  li label { display: flex; justify-content: space-between; align-items: center; gap: 1rem; margin: 0; padding: .75rem 0; font-weight: 400 } li label span { color: inherit; min-width: 0; overflow-wrap: anywhere }
  li input { appearance: none; flex: none; width: 3rem; height: 1.75rem; margin: 0; padding: .2rem; border: 0; border-radius: 1rem; background: #888; cursor: pointer }
  li input::before { content: ''; display: block; width: 1.35rem; height: 1.35rem; border-radius: 50%; background: #fff; transition: transform .15s }
  li input:checked { background: #1a5fb4 } li input:checked::before { transform: translateX(1.25rem) } li input:disabled { opacity: .6 }
  @media (prefers-color-scheme: dark) { body { background: #181818; color: #eee } label span { color: #aaa } .good { color: #7ddc92 } .bad { color: #ff9d94 } li input:checked { background: #3584e4 } }
</style></head><body>
<h1>Album a képkeretre</h1>
<ol><li>Nyisd meg az albumot a Google Fotókban.</li><li>Nyomd meg a <b>Megosztás</b> gombot, és másold ki a linket.</li><li>Illeszd be ide.</li></ol>
<form id="form">
  <label>Az album linkje<input id="link" required autocomplete="off" inputmode="url" placeholder="https://photos.app.goo.gl/…"></label>
  <label>Neve <span>(nem kötelező)</span><input id="name" maxlength="60" autocomplete="off" placeholder="pl. Balaton 2026"></label>
  <button id="send">Mehet a képkeretre</button>
</form>
<p id="answer" role="status"></p>
<section id="have" hidden><h2>Albumok a képkereten</h2><p>Amit kikapcsolsz, lekerül a képkeretről, de a Google Fotókban megmarad.</p><p id="changed" role="status"></p><ul id="list"></ul></section>
<script>
  const $ = id => document.getElementById(id);
  const make = (tag, inside) => { const el = document.createElement(tag); el.append(...inside); return el };
  const say = (text, good, where = $('answer')) => { where.textContent = text; where.className = good ? 'good' : 'bad' };
  const show = list => { $('have').hidden = !list.length; $('list').replaceChildren(...list.map(line)) };
  const line = album => {
    const box = make('input', []), note = make('p', []);
    box.type = 'checkbox'; box.setAttribute('role', 'switch'); box.checked = album.on; note.setAttribute('role', 'status');
    box.onchange = () => {
      box.disabled = true; note.className = ''; note.textContent = 'Küldöm…';
      google.script.run
        .withSuccessHandler(r => { box.disabled = false; if (r.ok) say(r.text, true, note); else { show(r.list); say(r.text, false, $('changed')) } })
        .withFailureHandler(() => { box.disabled = false; box.checked = !box.checked; say('Most nem sikerült. Próbáld újra egy perc múlva.', false, note) })
        .turn(album.row, album.name, box.checked);
    };
    return make('li', [make('label', [make('span', [album.name]), box]), note]);
  };
  $('form').onsubmit = e => {
    e.preventDefault(); $('send').disabled = true; $('answer').className = ''; $('answer').textContent = 'Küldöm…';
    google.script.run
      .withSuccessHandler(r => { $('send').disabled = false; say(r.text, r.ok); if (r.list) show(r.list); if (r.ok) $('form').reset() })
      .withFailureHandler(() => { $('send').disabled = false; say('Most nem sikerült. Próbáld újra egy perc múlva.', false) })
      .add($('link').value, $('name').value);
  };
  google.script.run.withSuccessHandler(show).list();
</script></body></html>`;
