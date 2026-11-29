// Capitalism! data pull for combat routes: runs inside a Wowhead (WoW Forever) tab, in the page's own origin, so pages load like normal
// browsing. Paste it into the tab's console (or run it through the browser tool); it defines window.CAP.
//
//   await CAP.list('items/trade-goods')       one list page -> record kind "list"
//   CAP.run('item', [7080, ...])              item pages: who drops it (count / out of), and the other source tables     -> kind "item"
//   CAP.run('npc', [7132, ...])               npc pages: spawn points per zone, the loot table, skinning / pickpocketing,
//                                             quick facts (level, health, type), vendor and buyout prices of what it drops -> kind "npc"
//   CAP.status()                              how far it is
//   CAP.save('npc')                           downloads capitalism_pull_npc.json (every record of that kind)
//
// Records are kept in the tab's IndexedDB: a pull that stops (tab closed, Wowhead refusing for a while) resumes where it was; pages already
// saved are never fetched again. Pages are spaced out (CAP.gap, adapting to refusals) and a refusal (403 / 405 / 429 / a page without
// data) waits 3 minutes before trying again, at most 6 times in a row, then the run stops.
(() => {
  const DB = 'capPull', STORE = 'rec';
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  let dbp;
  function db() {
    if (!dbp) dbp = new Promise((res, rej) => {
      const r = indexedDB.open(DB, 1);
      r.onupgradeneeded = () => r.result.createObjectStore(STORE, { keyPath: 'k' });
      r.onsuccess = () => res(r.result);
      r.onerror = () => rej(r.error);
    });
    return dbp;
  }
  async function put(kind, rec) {
    const d = await db();
    return new Promise((res, rej) => {
      const tx = d.transaction(STORE, 'readwrite');
      tx.objectStore(STORE).put({ k: kind + ':' + rec.id, kind, rec });
      tx.oncomplete = res; tx.onerror = () => rej(tx.error);
    });
  }
  async function all(kind) {
    const d = await db();
    return new Promise((res, rej) => {
      const out = [];
      const r = d.transaction(STORE).objectStore(STORE).openCursor();
      r.onsuccess = () => {
        const c = r.result;
        if (!c) return res(out);
        if (!kind || c.value.kind === kind) out.push(c.value.rec);
        c.continue();
      };
      r.onerror = () => rej(r.error);
    });
  }

  // the JavaScript value that starts at text[i] ('[' or '{'), read up to its matching bracket (strings skipped)
  function grab(text, i) {
    const open = text[i], close = open === '[' ? ']' : '}';
    let depth = 0, q = null;
    for (let j = i; j < text.length; j++) {
      const c = text[j];
      if (q) { if (c === '\\') j++; else if (c === q) q = null; continue; }
      if (c === '"' || c === "'") q = c;
      else if (c === '[' || c === '{') depth++;
      else if (c === ']' || c === '}') { depth--; if (depth === 0) return text.slice(i, j + 1); }
    }
    return null;
  }
  const val = src => (new Function('return ' + src))();
  // every Listview of a page that has inline data: { id: rows }
  function listviews(t) {
    const out = {};
    const re = /new Listview\(\{/g;
    let m;
    while ((m = re.exec(t))) {
      const body = t.slice(m.index, m.index + 4000);
      const id = (body.match(/id: ?'([a-z-]+)'/) || [])[1];
      const d = body.indexOf('data:');
      if (!id || d < 0) continue;
      const at = m.index + d + 5;
      const k = t.slice(at).search(/\S/) + at;
      if (t[k] !== '[') continue;
      const src = grab(t, k);
      if (!src) continue;
      try { out[id] = val(src); } catch (e) { /* not plain data */ }
    }
    return out;
  }
  function facts(t) {
    const m = t.match(/WH\.markup\.printHtml\("(\[ul\][^]*?\[\\\/ul\])"/);
    return m ? m[1].replace(/\\\//g, '/').replace(/\[\/?(ul|li|color[^\]]*|url[^\]]*|acronym[^\]]*)\]/g, '|').replace(/\|+/g, '|').slice(0, 400) : '';
  }
  // the item data of a page (WH.Gatherer.addData(3, ...)): { id: [sellprice, avgbuyout, quality, name] }
  function itemData(t) {
    const out = {};
    const re = /WH\.Gatherer\.addData\(3, \d+, /g;
    let m;
    while ((m = re.exec(t))) {
      const src = grab(t, m.index + m[0].length);
      if (!src) continue;
      try {
        const d = val(src);
        for (const id in d) {
          const e = d[id], je = e.jsonequip || {};
          out[id] = [je.sellprice || 0, je.avgbuyout || 0, e.quality, e.name_enus];
        }
      } catch (e) { }
    }
    return out;
  }
  const rows = (lv, extra) => (lv || []).map(r => {
    const o = [r.id, r.count || 0, r.outof || 0];
    if (extra) extra(o, r);
    return o;
  });

  const PARSE = {
    item(t, id) {
      const lv = listviews(t);
      if (!Object.keys(lv).length && !/<h1/.test(t)) return null;           // not a real page (a refusal or a challenge)
      const rec = { id, name: (t.match(/<h1[^>]*>([^<]+)</) || [])[1] || '', tables: {} };
      rec.drops = rows(lv['dropped-by'], (o, r) => o.push(r.name, r.minlevel, r.maxlevel, r.classification, r.type, r.location || [], r.react || []));
      for (const k of ['skinned-from', 'pickpocketed-from', 'gathered-from-object', 'mined-from-object', 'contained-in-object',
                       'contained-in-item', 'fished-in', 'sold-by', 'disenchanted-from', 'created-by-spell']) {
        if (lv[k]) rec.tables[k] = rows(lv[k], (o, r) => { if (r.cost) o.push(r.cost); });
      }
      return rec;
    },
    npc(t, id) {
      const lv = listviews(t);
      const mm = t.match(/g_mapperData\s*=\s*/);
      let zones = {};
      if (mm) {
        try {
          const md = val(grab(t, mm.index + mm[0].length));
          for (const z in md) {
            const pts = [];
            for (const layer of md[z]) for (const c of layer.coords || []) pts.push(Math.round(c[0] * 10) * 1001 + Math.round(c[1] * 10));
            zones[z] = pts;
          }
        } catch (e) { }
      }
      if (!Object.keys(lv).length && !mm && !/<h1/.test(t)) return null;
      const total = +((t.match(/id: 'drops'[^]{0,400}?_totalCount: ?(\d+)/) || [])[1] || 0);
      const stack = (o, r) => { if (r.stack && (r.stack[0] !== 1 || r.stack[1] !== 1)) o.push(r.stack[0], r.stack[1]); };
      return {
        id, name: (t.match(/<h1[^>]*>([^<]+)</) || [])[1] || '', facts: facts(t), zones, total,
        drops: rows(lv['drops'], stack), skin: rows(lv['skinning'], stack), pick: rows(lv['pickpocketing'], stack),
        mine: rows(lv['mining'], stack), herb: rows(lv['herbalism'], stack), items: itemData(t),
        hp: +(((t.match(/Health: ([\d,]+)/) || [])[1] || '0').replace(/,/g, '')),
      };
    },
  };

  const CAP = window.CAP = window.CAP || {};
  CAP.st = CAP.st || { kind: null, done: 0, total: 0, skipped: 0, fails: 0, state: 'idle', last: null, log: [] };
  CAP.status = () => ({ ...CAP.st, log: CAP.st.log.slice(-5) });
  CAP.all = all;

  CAP.list = async (path) => {
    const t = await (await fetch('/forever/' + path)).text();
    const m = t.match(/var listviewitems = /);
    if (!m) return { err: 'no data' };
    const d = val(grab(t, m.index + m[0].length));
    const items = d.map(x => [x.id, x.name, x.classs, x.subclass, x.quality, x.level, x.source || []]);
    await put('list', { id: path, items });
    return { n: items.length };
  };

  // the pace adapts: it starts at a page every 4-6 s; every refusal makes the gap half as long again (at most 30 s) and waits 3 minutes,
  // and every 40 pages in a row without one shortens it a little again
  CAP.gap = CAP.gap || 4000;
  CAP.run = async (kind, ids) => {
    if (CAP.st.state === 'running') return 'already running';
    const token = CAP.token = (CAP.token || 0) + 1;
    const have = new Set((await all(kind)).map(r => String(r.id)));
    const todo = ids.filter(id => !have.has(String(id)));
    Object.assign(CAP.st, { kind, done: 0, total: todo.length, skipped: ids.length - todo.length, fails: 0, state: 'running' });
    (async () => {
      let streak = 0, clean = 0;
      for (let i = 0; i < todo.length && CAP.st.state === 'running' && CAP.token === token; i++) {
        const id = todo[i];
        let rec = null, code = 0;
        try {
          const r = await fetch('/forever/' + kind + '=' + id);
          code = r.status;
          if (r.ok) rec = PARSE[kind](await r.text(), id);
        } catch (e) { code = -1; }
        if (rec) {
          await put(kind, rec);
          CAP.st.done++; CAP.st.last = id; streak = 0;
          if (++clean >= 40) { clean = 0; CAP.gap = Math.max(4000, CAP.gap * 0.85); }
          await sleep(CAP.gap + Math.random() * 2000);
        } else if (code === 404) {
          await put(kind, { id, missing: true });
          CAP.st.done++;
          await sleep(2000);
        } else {
          CAP.st.fails++; streak++; clean = 0;
          CAP.gap = Math.min(30000, CAP.gap * 1.5);
          CAP.st.log.push(new Date().toISOString() + ' ' + kind + '=' + id + ' -> ' + code);
          if (streak >= 6) { CAP.st.state = 'stopped (refused 6 times)'; break; }
          CAP.st.cooling = Date.now() + 180000;
          await sleep(180000);                                   // Wowhead said no: wait 3 minutes, then the same page again
          CAP.st.cooling = null;
          i--;
        }
      }
      if (CAP.st.state === 'running' && CAP.token === token) CAP.st.state = 'finished';
    })();
    return 'started: ' + todo.length + ' pages (' + (ids.length - todo.length) + ' already saved)';
  };
  CAP.stop = () => { CAP.st.state = 'stopped'; CAP.token = (CAP.token || 0) + 1; };

  CAP.save = async (kind) => {
    const recs = await all(kind);
    const blob = new Blob([JSON.stringify(recs)], { type: 'application/json' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'capitalism_pull_' + kind + '.json';
    document.body.appendChild(a); a.click(); a.remove();
    return recs.length + ' records';
  };
})();
