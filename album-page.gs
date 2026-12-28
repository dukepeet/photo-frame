/**
 * The web page where anyone adds a Google Photos album to the photo frame, opens
 * one that is there to add single photos to it, or switches one off. It lives in
 * a Google Sheet: Extensions > Apps Script, paste this, then Deploy > New
 * deployment > Web app, execute as yourself, access for Anyone.
 * After changing this code: Deploy > Manage deployments > Edit > New version.
 *
 * The PC asks for the list every minute and syncs when the answer differs from the
 * one before. So that new photos change it too, the answer has a checksum of what
 * is in each album, which this page works out again every half hour while the PC
 * is asking.
 *
 * Albums can also be shared with the frame's own Google account, without a link. Only
 * the PC can see those: it sends their list, and this page puts them among the rest.
 * The account's sign-in passes through here from the PC where it was made, locked
 * with a key that only the frame's PC can open.
 *
 * The switches can be kept to some people: with a Google client ID in the sheet, they
 * only show for those who sign in with a listed address. The frame's own account is
 * always one of them, and each of them can add and remove others on the page.
 *
 * The sheet gets four tabs: Albumok (the list; "ki" under Be/ki keeps an album
 * off the frame, a deleted row takes it off the page too; then the checksum and when
 * the album was last read, or why it couldn't be; "igen" under Fő makes it the main
 * album), Napló (the PC's log, newest first) and Laptop (the key frame-sync.ps1 asks
 * for, the album given at its setup, which is put on the list once, when someone last
 * asked for a sync, and for the Google account the PC's lock, a sign-in on its way,
 * the address and how it is) and Belépés (who may use the switches, this page's
 * address, and the client ID and secret for Google's login). Functions ending in _ can't be called from the page. A '
 * in front keeps the sheet from reading text as a formula or a date.
 *
 * @OnlyCurrentDoc
 */
const LINK = /https:\/\/photos\.(?:app\.goo\.gl\/[\w-]+|google\.com\/share\/[^\s"'<>]+)/;
const OWN = 'https://photos.google.com/share/';   // an album without a share link is this and its id, and nothing after it
const TABS = { Albumok: ['Mikor', 'Név', 'Link', 'Be/ki', 'Ellenőrző', 'Megnézve', 'Fő'], 'Napló': ['A laptop naplója, a legújabb felül'],
  Laptop: ['Kulcs', 'Átvett album', 'Kérés', 'Zár', 'Bejelentkezés', 'A képkeret fiókja', 'Állapota'],
  'Belépés': ['Ki kapcsolhat', 'Az oldal címe', 'Client ID', 'Client secret'] };
const OUT = 'ki van jelentkezve';

function doGet(e) {
  const key = e && e.parameter && e.parameter.key;
  if (key) return json_(key !== key_() ? { error: 'wrong key' } : e.parameter.what === 'lock' ? handover_() : forPc_());
  key_();   // the first visit makes the tabs and the key
  const entry = JSON.stringify(enter_((e && e.parameter) || {})).replace(/</g, '\\u003c');
  return HtmlService.createHtmlOutput(PAGE.replace("'ENTRY'", () => entry)).setTitle('Képkeret').addMetaTag('viewport', 'width=device-width, initial-scale=1');
}

function login_() {   // who may use the switches, and what Google's login needs. Without a client ID, everyone may. always is the frame's own account
  const tab = tab_('Belépés'), [address, id, secret] = tab.getRange(2, 2, 1, 3).getValues()[0].map(v => String(v).trim());
  const people = tab.getRange(2, 1, Math.max(1, tab.getLastRow() - 1), 1).getValues().map(row => String(row[0]).trim().toLowerCase()).filter(String);
  const always = String(tab_('Laptop').getRange(2, 6).getValue()).trim().toLowerCase();
  return { people: [...new Set([always, ...people])].filter(String), always, address, id, secret };
}

function enter_({ code, state }) {   // somebody is back from Google's login: a token with their address, for the page to keep
  if (!code) return {};
  try {
    const { address, id, secret } = login_(), sent = unseal_(state);
    if (!sent || !sent.back) throw new Error('not started here, or too long ago');
    const payload = { code, client_id: id, client_secret: secret, redirect_uri: address, grant_type: 'authorization_code' };
    const answer = JSON.parse(UrlFetchApp.fetch('https://oauth2.googleapis.com/token', { method: 'post', payload, muteHttpExceptions: true }).getContentText());
    if (!answer.id_token) throw new Error(answer.error_description || answer.error);
    const who = decode_(answer.id_token.split('.')[1]);   // it comes from Google itself, so its signature needs no check
    if (who.aud !== id || who.email_verified !== true) throw new Error('not for this page, or an address nobody has confirmed');
    return { token: seal_({ email: who.email.toLowerCase() }, 90 * 24) };
  } catch (e) { console.error(e); return { text: 'A belépés most nem sikerült. Próbáld újra.' }; }
}

function seal_(data, hours) {   // something for the page to hold for us. It can be read there, but not changed
  const text = Utilities.base64EncodeWebSafe(JSON.stringify({ ...data, until: Date.now() + hours * 3600000 }));
  return text + '.' + sign_(text);
}

function unseal_(sealed) {
  const [text, sign] = String(sealed || '').split('.');
  if (!sign || sign !== sign_(text)) return null;
  const data = decode_(text);
  return data.until > Date.now() ? data : null;
}

function sign_(text) { return Utilities.base64EncodeWebSafe(Utilities.computeHmacSha256Signature(text, key_())); }

function decode_(text) { return JSON.parse(Utilities.newBlob(Utilities.base64DecodeWebSafe(text.replace(/=+$/, '') + '='.repeat((4 - text.replace(/=+$/, '').length % 4) % 4))).getDataAsString()); }

function may_(token) {   // may whoever sent this use the switches? The list is read each time, so taking someone off it works at once
  const { id, people } = login_(), who = id && unseal_(token);
  return !id || !!(who && people.includes(who.email));
}

function people(token) {   // called from the page: who may use the switches, for one of them. fixed ones can't be removed: the frame's account and whoever asks
  const { id, people, always } = login_();
  if (!id || !may_(token)) return [];
  const me = unseal_(token).email;
  return people.map(email => ({ email, fixed: email === always || email === me, note: email === always ? 'a képkeret fiókja' : email === me ? 'te' : '' }));
}

function person(email, add, token) {   // called from the page: puts somebody on that list, or takes them off
  const wanted = String(email).trim().toLowerCase(), answer = (ok, text) => ({ ok, text, people: people(token) });
  if (!login_().id || !may_(token)) return answer(false, 'Ehhez be kell lépned.');
  if (add && !/^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$/.test(wanted)) return answer(false, 'Ez nem e-mail-cím.');
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const now = people(token), had = now.find(p => p.email === wanted);
    if (add && had) return answer(true, 'Már a listán van.');
    if (add && now.length >= 50) return answer(false, 'Betelt a lista.');
    if (!add && (!had || had.fixed)) return answer(false, had ? 'Ezt a címet nem lehet eltávolítani.' : 'Már nincs a listán.');
    const { people: all, always } = login_(), rest = all.filter(p => p !== always && p !== wanted).concat(add ? [wanted] : []);
    const tab = tab_('Belépés'), rows = Math.max(rest.length, tab.getLastRow() - 1);
    if (rows) tab.getRange(2, 1, rows, 1).setValues(Array.from({ length: rows }, (_, i) => [rest[i] ? "'" + rest[i] : '']));
    SpreadsheetApp.flush();
    return answer(true, add ? 'Hozzáadva: ' + wanted + '. Ezzel a Google-fiókkal léphet be.' : 'Eltávolítva: ' + wanted + '.');
  } finally { lock.releaseLock(); }
}

function doPost(e) {   // the PC sends its log, or one of the things below
  const { key, main, lock, signin, taken, shared } = e.parameter, laptop = tab_('Laptop');
  if (key !== key_()) return json_({ error: 'wrong key' });
  if (main) take_(String(main));   // the album given at its setup
  if (lock) laptop.getRange(2, 4, 1, 2).setValues([[lock, '']]);   // a sign-in locked for an older lock is of no use
  if (taken) laptop.getRange(2, 5, 1, 3).setValues([['', laptop.getRange(2, 6).getValue(), taken === 'ok' ? 'rendben' : taken]]);   // it has the sign-in, or couldn't use it
  if (shared) share_(JSON.parse(shared));
  if (main || lock || taken || shared) { SpreadsheetApp.flush(); return json_(forPc_()); }
  if (signin) { laptop.getRange(2, 5).setValue(signin); return json_({ ok: true }); }   // from the PC where it was made
  const lines = String(e.parameter.log || '').split('\n').filter(String).reverse().map(line => ["'" + line]);
  const tab = tab_('Napló');
  if (tab.getLastRow() > 1) tab.getRange(2, 1, tab.getLastRow() - 1, 1).clearContent();
  if (lines.length) tab.getRange(2, 1, lines.length, 1).setValues(lines);
  return json_({ ok: true });
}

function forPc_() {   // the albums that are on, which setup album is already on the list, when a sync was last asked for, the lock and a sign-in waiting
  try { look_(); } catch (e) { console.error(e); }   // the list matters more than the checksums
  const [main, asked, lock, signin] = tab_('Laptop').getRange(2, 2, 1, 4).getValues()[0].map(String);
  return { main, asked, lock, signin, albums: albums_().filter(a => a.on).map(a => ({ name: a.name, link: a.link, sum: a.sum, main: a.main })) };
}

function handover_() {   // for the PC where a sign-in is made: the lock to close it with, whether the frame's PC still has to take it, and what it said
  const [lock, signin, , state] = tab_('Laptop').getRange(2, 4, 1, 4).getValues()[0].map(String);
  return { lock, waiting: signin !== '', result: state === 'rendben' ? 'ok' : state };
}

function share_({ account, ok, albums }) {   // what the PC sees in the frame's Google account. New albums go on the list, ones no longer shared with it come off
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    tab_('Laptop').getRange(2, 6, 1, 2).setValues([[account || tab_('Laptop').getRange(2, 6).getValue(), ok ? 'rendben' : OUT]]);
    if (!albums) return;
    const tab = tab_('Albumok'), have = albums_().filter(a => a.own), now = albums.filter(a => /^AF1Qip[\w-]+$/.test(a.id)).map(a => ({ name: a.name, link: OWN + a.id }));
    have.filter(a => !now.some(b => b.link === a.link)).reverse().forEach(a => tab.deleteRow(a.row));   // from the bottom, as the rows below move up
    now.filter(a => !have.some(b => b.link === a.link)).forEach(a => tab.appendRow([new Date(), "'" + (tidy_(a.name) || 'Album'), a.link, 'be']));
  } finally { lock.releaseLock(); }
}

function look_() {   // brings the checksums up to date, for albums not read in the last half hour
  const recent = CacheService.getScriptCache(), end = Date.now() + 20000;
  for (const album of albums_()) {
    if (!album.on || album.own || recent.get(album.link.slice(-200))) continue;
    if (Date.now() > end) return;   // the PC is waiting; the rest can go when it asks again
    recent.put(album.link.slice(-200), 'read', 1800);
    const read = read_(album.link), lock = LockService.getScriptLock(); lock.waitLock(20000);
    try {
      const now = albums_().find(a => a.link === album.link);   // its row may have moved while the album was read
      if (now) tab_('Albumok').getRange(now.row, 5, 1, 2).setValues([[read.sum || now.sum, read.sum ? new Date() : 'Nem sikerült: ' + read.error]]);
      SpreadsheetApp.flush();
    } finally { lock.releaseLock(); }
  }
}

function read_(link) {   // an album's checksum and its name on Google, or why there is none
  for (let left = 2; ; left--) {
    try {
      const start = open_(link), sum = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, ids_(start).sort().join());
      return { sum: 's' + Utilities.base64EncodeWebSafe(sum).slice(0, 12), title: start.title };
    } catch (e) {
      if (e.gone || !left) return { gone: e.gone, error: e.message };
      Utilities.sleep(2000);
    }
  }
}

function open_(link) {   // an album's share page, read the way frame-sync.ps1 does it: the address it ends at, the album's name and the data with its start
  let url = link, page;
  for (let hops = 0; hops < 6; hops++) {   // by hand, because a long album needs the address it ends at
    if (!/^https:\/\/photos\.(app\.goo\.gl|google\.com)\//.test(url)) throw new Error('a link nem a Google Fotókhoz vezet');
    page = UrlFetchApp.fetch(url, { followRedirects: false, muteHttpExceptions: true });
    const next = page.getHeaders().Location;
    if (!next || page.getResponseCode() >= 400) break;
    url = next;
  }
  if (page.getResponseCode() === 404) throw Object.assign(new Error('a link nem nyílik meg'), { gone: true });
  for (const m of page.getContentText().matchAll(/AF_initDataCallback\(\{key: 'ds:\d+'[\s\S]*?data:([\s\S]*?), sideChannel: \{\}\}\);<\/script>/g)) {
    let data;
    try { data = JSON.parse(m[1]); } catch (e) { continue; }
    if (!Array.isArray(data) || data.length < 4 || !items_(data).length) continue;
    const title = Array.isArray(data[3]) ? data[3][1] : '';
    return { url, data, title: typeof title === 'string' ? tidy_(title) : '' };
  }
  throw new Error('nem látszik benne kép (' + page.getResponseCode() + ')');
}

function items_(part) {   // the ids in one part of an album
  return (Array.isArray(part[1]) ? part[1] : []).filter(i => Array.isArray(i) && String(i[0]).startsWith('AF1Qip')).map(i => i[0]);
}

function ids_({ url, data }) {   // the ids of everything in an album, from what open_ gave
  const ids = items_(data), seen = {};
  while (data[2]) {   // the page holds only the start of a long album
    const token = String(data[2]), at = url.match(/\/share\/([^/?#]+)[^#]*[?&]key=([^&#]+)/);
    if (!at || seen[token] || Object.keys(seen).length >= 200) throw new Error('a hosszú album vége nem olvasható');
    seen[token] = true;
    const ask = JSON.stringify([at[1], token, null, decodeURIComponent(at[2])]);
    const text = UrlFetchApp.fetch('https://photos.google.com/_/PhotosUi/data/batchexecute', { method: 'post', payload: { 'f.req': JSON.stringify([[['snAcKc', ask]]]) } }).getContentText();
    data = JSON.parse(JSON.parse(text.slice(text.indexOf('['))).find(row => row[1] === 'snAcKc')[2]);
    ids.push(...items_(data));
  }
  return ids;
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

function tidy_(name) { return String(name || '').replace(/\s+/g, ' ').trim().slice(0, 60); }

function title(pasted) {   // called from the page: an album's name on Google, or nothing. What is wrong with a link, add() says
  const link = (String(pasted).match(LINK) || [])[0];
  try { return link ? open_(link).title : ''; } catch (e) { return ''; }
}

function add(pasted, name, token) {   // called from the page. Without a name, the album gets the one it has on Google
  const link = (String(pasted).match(LINK) || [])[0], { account } = frame();
  if (link && own_(link)) return { ok: false, text: 'Ez a link csak annak nyílik meg, akivel megosztották az albumot. ' + (account
    ? 'Oszd meg az albumot a képkerettel is, erre a címre: ' + account : 'Az albumban nyomd meg a Megosztás gombot, és az ott létrehozott linket illeszd be.') };
  if (!link) return { ok: false, text: /photos\.google\.com/.test(pasted)
    ? 'Ez a link csak neked nyílik meg. Az albumban nyomd meg a Megosztás gombot, és az ott létrehozott linket illeszd be.'
    : 'Ebben nem találok Google Fotók-linket. Így kezdődik: https://photos.app.goo.gl/' };
  const read = read_(link);
  if (read.gone) return { ok: false, text: 'Ez a link nem nyílik meg. Nézd meg, hogy az egészet kimásoltad-e, és hogy az albumban be van-e kapcsolva a linkmegosztás.' };
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const all = albums_(), had = all.find(a => a.link === link);
    if (had && had.on) return { ok: true, text: 'Ez az album már a listán van.', list: list() };
    if (had) {
      if (!may_(token)) return { ok: false, text: 'Ez az album ki van kapcsolva. Visszakapcsolni csak az tudja, akinek van hozzá joga.' };
      set_(had, true);
      return { ok: true, text: 'Ez az album ki volt kapcsolva, most újra bekapcsoltam.', list: list() };
    }
    if (all.length >= 200) return { ok: false, text: 'Betelt a lista.' };
    const label = tidy_(name) || read.title || 'Album ' + (all.length + 1);
    tab_('Albumok').appendRow([new Date(), "'" + label, link, 'be', read.sum || '', read.sum ? new Date() : 'Nem sikerült: ' + read.error]);
    SpreadsheetApp.flush();
    CacheService.getScriptCache().put(link.slice(-200), 'read', 1800);
    return { ok: true, text: 'Kész! A képek pár percen belül elindulnak a képkeretre, ha a laptop be van kapcsolva.', list: list() };
  } finally { lock.releaseLock(); }
}

function turn(row, name, on, token) {   // called from the page: the switch next to an album
  if (!may_(token)) return { ok: false, text: 'Ehhez be kell lépned.', list: list() };
  const lock = LockService.getScriptLock(); lock.waitLock(20000);
  try {
    const album = albums_().find(a => a.row === row && a.name === name);   // the sheet may have changed since the page was opened
    if (!album) return { ok: false, text: 'Közben megváltozott a lista. Ez a mostani, próbáld újra.', list: list() };
    set_(album, on === true);
    return { ok: true, text: on === true ? 'Bekapcsolva. A képei pár percen belül elindulnak a képkeretre, ha a laptop be van kapcsolva.'
      : 'Kikapcsolva. A képei pár percen belül lekerülnek a képkeretről, ha a laptop be van kapcsolva.' };
  } finally { lock.releaseLock(); }
}

function ask() {   // called from the page: a new value here changes the answer the PC gets, so it syncs
  tab_('Laptop').getRange(2, 3).setValue(Date.now());
  return 'Rendben! A laptop pár percen belül megnézi az albumokat, ha be van kapcsolva.';
}

function list() { return albums_().map(({ row, name, on, link, main, own }) => ({ row, name, on, link, main, own })); }   // called from the page

function frame(token) {   // called from the page: the Google account to share albums with, if the frame has one, whether it has to sign in again, and the visitor's own login
  const [account, state] = tab_('Laptop').getRange(2, 6, 1, 2).getValues()[0].map(String), { id, address } = login_(), who = unseal_(token);
  const ask = { client_id: id, redirect_uri: address, response_type: 'code', scope: 'openid email', prompt: 'select_account', state: seal_({ back: true }, 24) };
  return { account, out: state === OUT, may: may_(token), who: (id && who && who.email) || '',
    login: id && 'https://accounts.google.com/o/oauth2/v2/auth?' + Object.keys(ask).map(k => k + '=' + encodeURIComponent(ask[k])).join('&') };
}

function own_(link) { return link.startsWith(OWN) && /^AF1Qip[\w-]+$/.test(link.slice(OWN.length)); }

function albums_() {   // an album is on unless Be/ki says "ki"; a link that is there twice counts once. The main one is marked, or else the one given at the PC's setup
  const all = tab_('Albumok').getDataRange().getValues()
    .map((row, i) => ({ row: i + 1, name: String(row[1]).replace(/^'/, '').trim(), link: (String(row[2]).match(LINK) || [])[0],
      on: String(row[3] || '').trim().toLowerCase() !== 'ki', sum: String(row[4] || ''), main: String(row[6] || '').trim().toLowerCase() === 'igen' }))
    .filter((a, i, all) => a.link && all.findIndex(b => b.link === a.link) === i);
  const given = all.some(a => a.main) ? '' : (String(tab_('Laptop').getRange(2, 2).getValue()).match(LINK) || [])[0];
  return all.map(a => ({ ...a, main: a.main || a.link === given, own: own_(a.link) }));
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
  button, .button { display: block; box-sizing: border-box; width: 100%; text-align: center; text-decoration: none; font: inherit; font-weight: 600; padding: .85rem; margin-top: 1.25rem; border: 0; border-radius: .5rem; background: #1a5fb4; color: #fff }
  button:disabled { opacity: .6 } #answer { min-height: 1.5em; margin-top: 1rem; font-weight: 600 } .good { color: #1b6e2e } .bad { color: #b3261e }
  ul li { border-top: 1px solid #8886 } li p { margin: 0 0 .75rem; font-size: .9rem } li p:empty { display: none }
  li div { display: flex; align-items: center; gap: 1rem } li a { flex: 1; min-width: 0; padding: .75rem 0; overflow-wrap: anywhere } li a[href] { color: #1a5fb4 }
  li input { appearance: none; flex: none; width: 3rem; height: 1.75rem; margin: 0; padding: .2rem; border: 0; border-radius: 1rem; background: #888; cursor: pointer }
  [hidden] { display: none !important } small { color: #888 } #login { color: #1a5fb4 } .text { display: inline; flex: none; width: auto; margin: 0; padding: 0; background: none; color: #1a5fb4; font-weight: 400; text-decoration: underline }
  summary { cursor: pointer; margin-top: 1.5rem; font-weight: 600 } #account { font-weight: 600 }
  li input::before { content: ''; display: block; width: 1.35rem; height: 1.35rem; border-radius: 50%; background: #fff; transition: transform .15s }
  li input:checked { background: #1a5fb4 } li input:checked::before { transform: translateX(1.25rem) } li input:disabled { opacity: .6 }
  @media (prefers-color-scheme: dark) { body { background: #181818; color: #eee } label span { color: #aaa } .good { color: #7ddc92 } .bad { color: #ff9d94 } li a[href], #login, .text { color: #99c1f1 } li input:checked { background: #3584e4 } }
</style></head><body>
<h1>Képek a képkeretre</h1>
<p id="out" class="bad" hidden>A képkeretnek újra be kell jelentkeznie a Google-fiókjába. Addig a vele megosztott albumok új képei nem jutnak el hozzá.</p>
<section id="main" hidden><h2>Néhány kép</h2><p>Nyisd meg a közös albumot, és add hozzá a képeidet. Ehhez Google-fiók kell.<span id="invited" hidden> Csak annak nyílik meg, akivel megosztották.</span></p><a id="open" class="button" target="_blank" rel="noopener">A közös album megnyitása</a></section>
<h2>Új album hozzáadása</h2>
<section id="share" hidden>
<p>Az albumot a képkerettel kell megosztani, erre a címre:</p>
<input id="account" readonly aria-label="A képkeret címe">
<ol><li>A gomb kimásolja a címet, és megnyitja az albumaidat a Google Fotókban.</li><li>Válaszd ki az albumot, és nyomd meg a <b>Megosztás</b> gombot.</li><li>Illeszd be a címet, és küldd el.</li></ol>
<a id="copy" class="button" href="https://photos.google.com/albums" target="_blank" rel="noopener">Albumjaim megnyitása</a><p id="copied" role="status"></p>
<p>Mást nem kell tenned. Az album nagyjából fél órán belül megjelenik lent a listán, és csak azok nyithatják meg, akikkel megosztottad.</p>
</section>
<details id="bylink" open><summary hidden>Inkább linkkel adom hozzá</summary>
<ol><li>Nyisd meg az albumot a Google Fotókban.</li><li>Nyomd meg a <b>Megosztás</b> gombot, és másold ki a linket.</li><li>Illeszd be ide.</li></ol>
<p>Az albumot innen bárki megnyithatja, aki ismeri ezt az oldalt, és képeket is tehet bele. Ha az utóbbit nem szeretnéd, az album megosztási beállításaiban kapcsold ki az <b>Együttműködés</b> lehetőséget.</p>
<form id="form">
  <label>Az album linkje<input id="link" required autocomplete="off" inputmode="url" placeholder="https://photos.app.goo.gl/…"></label>
  <label>Neve <span>(magától kitöltődik, átírhatod)</span><input id="name" maxlength="60" autocomplete="off" placeholder="pl. Balaton 2026"></label>
  <button id="send">Mehet a képkeretre</button>
</form>
<p id="answer" role="status"></p>
</details>
<section id="have" hidden><h2>Albumok a képkereten</h2><p>Nyomj egy album nevére, és add hozzá a képeidet. Ehhez Google-fiók kell.<span id="own" hidden> Van, amelyik csak annak nyílik meg, akivel megosztották.</span></p><p id="may" hidden>Amit kikapcsolsz, lekerül a képkeretről, de a Google Fotókban megmarad.</p><p id="changed" role="status"></p><ul id="list"></ul>
<p id="who" hidden><span></span> <a id="login" target="_top">Belépés az albumok ki- és bekapcsolásához</a><button id="leave" class="text" hidden>Kilépés</button></p>
<p>Az új képek maguktól is elindulnak, nagyjából fél órán belül.</p><button id="ask">Új képek keresése most</button><p id="asked" role="status"></p></section>
<section id="people" hidden><h2>Ki kapcsolhatja az albumokat</h2><p>Akik itt vannak, másokat is hozzáadhatnak és eltávolíthatnak.</p><ul id="names"></ul>
<form id="invite"><label>Google-fiók címe<input id="email" type="email" required autocomplete="off" placeholder="valaki@gmail.com"></label><button id="add">Hozzáadás</button></form><p id="told" role="status"></p></section>
<script>
  const $ = id => document.getElementById(id);
  const make = (tag, inside) => { const el = document.createElement(tag); el.append(...inside); return el };
  const say = (text, good, where = $('answer')) => { where.textContent = text; where.className = good ? 'good' : 'bad' };
  const showMain = main => { $('main').hidden = !main.on; $('open').href = main.link; $('invited').hidden = !main.own };   // while it is off, what is added there wouldn't get to the frame
  const entry = 'ENTRY', keep = token => { try { token ? localStorage.setItem('token', token) : localStorage.removeItem('token') } catch (e) { } };
  let token = entry.token || '', may = false, albums = null;
  try { token = token || localStorage.getItem('token') || '' } catch (e) { }
  if (entry.token) keep(token);
  if (entry.token || entry.text) try { google.script.history.replace(null, {}, '') } catch (e) { }   // so that reloading doesn't use Google's code twice
  const show = list => { albums = list; $('have').hidden = !list.length; $('list').replaceChildren(...list.map(line)); $('own').hidden = !list.some(a => a.own); showMain(list.find(a => a.main) || { link: '' }) };
  const line = album => {
    const box = make('input', []), note = make('p', []), name = make('a', [album.name]);
    const open = on => { if (on) name.href = album.link; else name.removeAttribute('href') };   // only while it is on, like the main album's button
    box.type = 'checkbox'; box.setAttribute('role', 'switch'); box.setAttribute('aria-label', album.name); box.checked = album.on; note.setAttribute('role', 'status');
    name.target = '_blank'; name.rel = 'noopener'; open(album.on);
    box.onchange = () => {
      box.disabled = true; note.className = ''; note.textContent = 'Küldöm…';
      google.script.run
        .withSuccessHandler(r => { box.disabled = false; if (r.ok) { say(r.text, true, note); open(box.checked); if (album.main) showMain({ ...album, on: box.checked }) } else { show(r.list); say(r.text, false, $('changed')) } })
        .withFailureHandler(() => { box.disabled = false; box.checked = !box.checked; say('Most nem sikerült. Próbáld újra egy perc múlva.', false, note) })
        .turn(album.row, album.name, box.checked, token);
    };
    return make('li', [make('div', [name, may ? box : make('small', [album.on ? '' : 'kikapcsolva'])]), note]);
  };
  // The album's name on Google goes in the name field, unless something was typed there. filled is what was put there last.
  const hint = $('name').placeholder; let timer, asked = 0, filled = '';
  const cancel = () => { clearTimeout(timer); $('name').placeholder = hint; return ++asked };   // an answer still on its way is ignored
  $('link').oninput = () => {
    const mine = cancel(), link = $('link').value;
    if ($('name').value === filled) $('name').value = '';
    if (!link.includes('https://photos.')) return;
    $('name').placeholder = 'Keresem a nevét…';
    const fill = name => { if (mine !== asked) return; cancel(); if (!$('name').value) $('name').value = filled = name };
    timer = setTimeout(() => google.script.run.withSuccessHandler(fill).withFailureHandler(() => fill('')).title(link), 400);
  };
  $('form').onsubmit = e => {
    e.preventDefault(); cancel(); $('send').disabled = true; $('answer').className = ''; $('answer').textContent = 'Küldöm…';
    google.script.run
      .withSuccessHandler(r => { $('send').disabled = false; say(r.text, r.ok); if (r.list) show(r.list); if (r.ok) $('form').reset() })
      .withFailureHandler(() => { $('send').disabled = false; say('Most nem sikerült. Próbáld újra egy perc múlva.', false) })
      .add($('link').value, $('name').value, token);
  };
  $('ask').onclick = () => {
    $('ask').disabled = true; $('asked').className = ''; $('asked').textContent = 'Küldöm…';
    google.script.run
      .withSuccessHandler(text => { $('ask').disabled = false; say(text, true, $('asked')) })
      .withFailureHandler(() => { $('ask').disabled = false; say('Most nem sikerült. Próbáld újra egy perc múlva.', false, $('asked')) })
      .ask();
  };
  $('copy').onclick = () => {   // the link itself then opens the albums
    $('account').select(); const done = document.execCommand('copy');
    say(done ? 'A cím kimásolva.' : 'A címet nem sikerült kimásolni, másold ki kézzel.', done, $('copied'));
  };
  google.script.run.withSuccessHandler(show).list();
  $('leave').onclick = () => { keep(token = ''); meet() };
  const changed = r => { $('add').disabled = false; say(r.text, r.ok, $('told')); if (r.people.length) names(r.people); else meet(); return r.ok };
  const failed = () => { $('add').disabled = false; say('Most nem sikerült. Próbáld újra egy perc múlva.', false, $('told')) };
  const names = list => $('names').replaceChildren(...list.map(p => {
    const off = make('button', ['Eltávolítás']); off.className = 'text'; off.setAttribute('aria-label', 'Eltávolítás: ' + p.email);
    off.onclick = () => { off.disabled = true; google.script.run.withSuccessHandler(changed).withFailureHandler(failed).person(p.email, false, token) };
    return make('li', [make('div', [make('a', [p.email]), p.fixed ? make('small', [p.note]) : off])]);
  }));
  $('invite').onsubmit = e => {
    e.preventDefault(); $('add').disabled = true; $('told').className = ''; $('told').textContent = 'Küldöm…';
    google.script.run.withSuccessHandler(r => { if (changed(r)) $('invite').reset() }).withFailureHandler(failed).person($('email').value, true, token);
  };
  const meet = () => google.script.run.withSuccessHandler(f => {
    may = f.may; $('may').hidden = !may; if (albums) show(albums);
    $('who').hidden = !f.login; $('login').href = f.login; $('login').hidden = !!f.who; $('leave').hidden = !f.who;
    $('who').firstElementChild.textContent = f.who ? (may ? 'Beléptél: ' : 'Ezzel a fiókkal nem kapcsolhatod az albumokat: ') + f.who : entry.text || '';
    $('people').hidden = !f.who || !may; if (f.who && may) google.script.run.withSuccessHandler(names).people(token);
    $('out').hidden = !f.out; if (!f.account) return;
    $('account').value = f.account; $('share').hidden = false;   // then a link is only the second choice
    $('bylink').open = false; $('bylink').firstElementChild.hidden = false;
  }).frame(token);
  meet();
</script></body></html>`;
