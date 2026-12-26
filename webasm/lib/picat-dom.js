/*
 * picat-dom.js -- the Picat DOM library: loads the webasm Picat and
 * gives an ARBITRARY host page event handlers written in Picat, in two
 * shapes (webasm/dist/host.html is a demo page using both on one page):
 *
 *   PicatDom.mount({ program, root, ... })  -- an ISLAND: Picat renders
 *     and owns a host element's content (lib2/dom_web.pi's el-terms +
 *     dom_run), the way webasm/dist/ui.html does, but scoped to any
 *     element of any page;
 *
 *   PicatDom.wire({ program, ... })         -- WIRED: the page keeps its
 *     own markup; elements marked data-picat-click / data-picat-input /
 *     data-picat-change forward their events to Picat handlers
 *     (handle(State, Ev) = NextState clauses), and the state comes back
 *     as one JSON object that updates the page's data-picat-bind="key"
 *     elements' text;
 *
 *   PicatDom.auto({...})                    -- mount every
 *     <script type="text/picat"> on the page (data-mode="island" needs
 *     data-mount="#selector"; anything else is wired).
 *
 * The program travels as the text of a <script type="text/picat">
 * element (pass the element or a '#selector'), a URL ending in .pi, or
 * a source string.  Each mount boots its OWN wasm interpreter (each
 * PicatWasm() call is an independent instance with its own filesystem),
 * so several apps can live on one page: their /dom_frame, /dom_events
 * and /dom_state files cannot collide.  Stopping is per instance too:
 * the library writes /picat_stop into the one module's filesystem (the
 * interpreter's yield points check it -- browser_stub.c); the page-wide
 * window.__picatStop global would stop every mount at once.
 *
 * The wasm files (picat.js, picat.wasm, picat.data) must be served
 * somewhere: opts.wasm is the directory holding them (default: the
 * directory this script was loaded from).  The Picat runtime modules
 * (dom_web.pi, jsonx.pi, ...) are preloaded inside picat.data.
 *
 * app.stop() / app.restart() / app.destroy(); app.status; app.state
 * (wire mode: the last parsed state); callbacks opts.onStatus(s),
 * opts.onOutput(s), opts.onEvent(ev), opts.onState(state) (wire mode),
 * opts.onEnded(s).
 */
(function (global) {
'use strict';

/* the directory this script was loaded from: the default home of the
   wasm files */
var THIS_DIR = (function () {
  var s = document.currentScript;
  return s && s.src ? s.src.replace(/[^/]*$/, '') : '';
})();

function normalizeBase(base) {
  return (base || '').replace(/\/*$/, '') + '/';
}

/* ---- the wasm factory, once per base ----------------------------------- */

var wasmFactories = {};

function loadWasm(base) {
  if (!wasmFactories[base]) {
    wasmFactories[base] = new Promise(function (resolve, reject) {
      var s = document.createElement('script');
      s.src = base + 'picat.js';
      s.onload = function () {
        if (typeof global.PicatWasm !== 'function')
          reject(new Error('picat.js loaded but PicatWasm is missing'));
        else resolve(global.PicatWasm);
      };
      s.onerror = function () { reject(new Error('cannot load ' + s.src)); };
      document.head.appendChild(s);
    });
  }
  return wasmFactories[base];
}

/* ---- program delivery ---------------------------------------------------
   a <script type="text/picat"> element, a '#selector' for one, a URL
   ending in .pi (or an absolute http(s) URL), or a source string. */
function programText(spec) {
  try {
    if (spec && spec.nodeType === 1) return Promise.resolve(spec.textContent);
    if (typeof spec !== 'string') throw new Error('bad program spec');
    if (spec.charAt(0) === '#') {
      var t = document.querySelector(spec);
      if (!t) throw new Error('no <script type="text/picat"> for ' + spec);
      return Promise.resolve(t.textContent);
    }
    if (/^https?:\/\//i.test(spec) || /\.pi(\?|#|$)/.test(spec)) {
      return fetch(spec).then(function (r) {
        if (!r.ok) throw new Error('cannot load ' + spec + ': ' + r.status);
        return r.text();
      });
    }
    return Promise.resolve(spec);
  } catch (e) { return Promise.reject(e); }
}

/* ---- the app object ----------------------------------------------------- */

function newApp(opts, base, mode) {
  var app = {
    mode: mode,
    status: 'booting\u2026',
    state: null,          /* wire mode: the last parsed state object */
    _base: base,
    _src: null,
    _root: null,          /* island: the host element */
    _scope: null,         /* wired: where the listeners sit */
    _mod: null,
    _booted: false,
    _running: false,
    _restartRequested: false,
    _seq: 0,
    _lastFrame: null,
    _lastState: null,
    _timer: null,
    _listeners: [],
    onStatus: opts.onStatus || null,
    onOutput: opts.onOutput || null,
    onEvent: opts.onEvent || null,
    onState: opts.onState || null,
    onEnded: opts.onEnded || null,

    /* stop THIS interpreter only: the per-instance stop file.  The
       window.__picatStop global is shared by every mount on the page,
       so the library never uses it. */
    stop: function () {
      if (app._running && app._mod) {
        try { app._mod.FS.writeFile('/picat_stop', '1'); } catch (e) {}
        setStatus(app, 'stopping\u2026');
      }
    },

    restart: function () {
      if (app._running) { app.stop(); app._restartRequested = true; }
      else start(app);
    },

    destroy: function () {
      app.stop();
      if (app._timer) { clearInterval(app._timer); app._timer = null; }
      app._listeners.forEach(function (l) {
        l[0].removeEventListener(l[1], l[2]);
      });
      app._listeners = [];
      app._booted = false;
      app._mod = null;   /* the interpreter's memory is reclaimed */
    },

    program: function () { return app._src; }
  };
  return app;
}

function setStatus(app, s) {
  app.status = s;
  if (app.onStatus) { try { app.onStatus(s); } catch (e) {} }
}

function out(app, s) {
  if (app.onOutput) { try { app.onOutput(s); } catch (e) {} }
}

/* layer 2 (of 2) of output: drain the emscripten tty buffers below fds
   1 and 2 (the C stdio buffer was already pushed down by fflush in
   browser_rerun) */
function flush(app) {
  var st;
  try {
    if ((st = app._mod.FS.getStream(1)) && st.tty) st.tty.ops.fsync(st.tty);
    if ((st = app._mod.FS.getStream(2)) && st.tty) st.tty.ops.fsync(st.tty);
  } catch (e) { /* best effort only */ }
}

function writeEvent(app, type, id, value) {
  if (!app._booted || !app._mod) return;
  app._seq++;
  var ev = { n: app._seq, type: type, id: id || '',
             value: value == null ? '' : value };
  app._mod.FS.writeFile('/dom_events', JSON.stringify(ev));
  if (app.onEvent) { try { app.onEvent(ev); } catch (e) {} }
}

/* ---- boot and run -------------------------------------------------------
   A fresh interpreter per (re)start: drop the old module (its memory is
   reclaimed), create a new one, boot with /lib2 on the path, run the
   program.  A dom_run/dom_wire_run program never returns: the ccall is
   fired (not awaited by the caller) and settles when the stop ends the
   run at the yield point (rc 130) -- until then the page stays
   responsive (the yield gives the browser its frames). */

async function start(app) {
  setStatus(app, 'booting\u2026');
  app._restartRequested = false;
  app._lastFrame = null;
  app._lastState = null;
  app._seq = 0;
  app._booted = false;
  app._mod = null;
  var PicatWasm;
  try {
    PicatWasm = await loadWasm(app._base);
    app._mod = await PicatWasm({
      print:    function (s) { out(app, s); },
      printErr: function (s) { out(app, s); }
    });
  } catch (e) {
    setStatus(app, 'failed');
    throw e;
  }
  app._mod.ccall('browser_boot', 'null', ['string'], ['/lib2']);
  app._booted = true;
  flush(app);
  runProgram(app);
}

async function runProgram(app) {
  /* picat requires the module name to match the file (/user_code.pi), so
     a declared name is retargeted to user_code -- the same retarget the
     editor page does.  A program with no module line is left alone (the
     library never adds one: that breaks some libraries). */
  var code = app._src.replace(/^\s*module\s+[A-Za-z_]\w*\s*\./m,
                              'module user_code.');
  app._mod.FS.writeFile('/user_code.pi', code);
  flush(app);
  app._running = true;
  setStatus(app, 'running\u2026');
  var rc = -1, failed = false;
  try {
    rc = await app._mod.ccall('browser_rerun', 'number', ['string'], ['']);
    flush(app);
  } catch (e) {
    /* picat calls exit(1) on uncaught errors; the runtime survives */
    failed = true; flush(app);
  }
  app._running = false;
  var msg = failed ? 'failed' :
            (rc === 130 ? 'stopped' : 'ended (rc ' + rc + ')');
  setStatus(app, msg);
  if (app.onEnded) { try { app.onEnded(msg); } catch (e) {} }
  if (app._restartRequested) start(app);
}

/* ---- island mode: /dom_frame -> the host element ------------------------ */

function islandPaint(app) {
  if (!app._booted) return;
  var f;
  try { f = app._mod.FS.readFile('/dom_frame', { encoding: 'utf8' }); }
  catch (e) { return; }
  if (f == null || f === app._lastFrame) return;
  app._lastFrame = f;
  var ae = document.activeElement, aid = ae && ae.id;
  app._root.innerHTML = f;
  /* the input focus is restored by id across re-renders, the caret kept
     at the value's end, so typing in a field the program mirrors into
     its state survives the repaint */
  if (aid) {
    var n = document.getElementById(aid);
    if (n && n !== document.activeElement) {
      n.focus();
      try { n.setSelectionRange(n.value.length, n.value.length); } catch (e2) {}
    }
  }
}

function wireIslandEvents(app, rootEl) {
  /* only the marked event name dispatches: a click into an input-marked
     field is just the caret moving -- without the guard it wrote a FAKE
     input event with an empty value, which a mirroring program turned
     into a clobbered draft */
  function click(e) {
    var t = e.target.closest('[data-dom-ev]');
    if (!t || !rootEl.contains(t) ||
        t.getAttribute('data-dom-ev') !== 'click') return;
    e.preventDefault();
    writeEvent(app, 'click',
               t.getAttribute('data-dom-id') || t.id || '', '');
  }
  function input(e) {
    var t = e.target.closest('[data-dom-ev]');
    if (!t || !rootEl.contains(t) ||
        t.getAttribute('data-dom-ev') !== 'input') return;
    writeEvent(app, 'input', t.getAttribute('data-dom-id') || t.id || '',
               t.value);
  }
  rootEl.addEventListener('click', click);
  rootEl.addEventListener('input', input);
  app._listeners.push([rootEl, 'click', click], [rootEl, 'input', input]);
}

/* ---- wired mode: /dom_state -> the data-picat-bind elements ------------- */

function wirePaint(app) {
  if (!app._booted) return;
  var j;
  try { j = app._mod.FS.readFile('/dom_state', { encoding: 'utf8' }); }
  catch (e) { return; }
  if (j == null || j === app._lastState) return;
  app._lastState = j;
  var st;
  try { st = JSON.parse(j); } catch (e2) { return; }
  app.state = st;
  if (app.onState) { try { app.onState(st); } catch (e3) {} }
  var binds = app._scope.querySelectorAll('[data-picat-bind]');
  for (var i = 0; i < binds.length; i++) {
    var k = binds[i].getAttribute('data-picat-bind');
    if (Object.prototype.hasOwnProperty.call(st, k)) {
      var v = st[k];
      binds[i].textContent = (v == null) ? '' : String(v);
    }
  }
}

function wireHostEvents(app, scope) {
  function handler(type) {
    return function (e) {
      var t = e.target.closest('[data-picat-' + type + ']');
      if (!t) return;
      if (scope !== document && !scope.contains(t)) return;
      if (type === 'click') e.preventDefault();
      writeEvent(app, type, t.id || '',
                 t.value == null ? '' : t.value);
    };
  }
  ['click', 'input', 'change'].forEach(function (type) {
    var h = handler(type);
    scope.addEventListener(type, h);
    app._listeners.push([scope, type, h]);
  });
}

/* ---- the two mounts ------------------------------------------------------ */

async function mount(opts) {
  opts = opts || {};
  var rootEl = typeof opts.root === 'string'
    ? document.querySelector(opts.root) : opts.root;
  if (!rootEl) throw new Error('picat-dom mount: no root element');
  var app = newApp(opts, normalizeBase(opts.wasm || THIS_DIR), 'island');
  app._root = rootEl;
  app._src = await programText(opts.program);
  wireIslandEvents(app, rootEl);
  app._timer = setInterval(function () { islandPaint(app); }, 60);
  await start(app);
  return app;
}

async function wire(opts) {
  opts = opts || {};
  var app = newApp(opts, normalizeBase(opts.wasm || THIS_DIR), 'wire');
  app._scope = opts.scope || document;
  app._src = await programText(opts.program);
  wireHostEvents(app, app._scope);
  app._timer = setInterval(function () { wirePaint(app); }, 60);
  await start(app);
  return app;
}

/* auto(): mount every <script type="text/picat"> in DOM order.
   data-mode="island" (or a data-mount attribute) mounts an island into
   the data-mount element; anything else is wired.  Returns the apps in
   the same order as the tags. */
async function auto(opts) {
  opts = opts || {};
  var tags = document.querySelectorAll('script[type="text/picat"]');
  var apps = [], errs = [];
  for (var i = 0; i < tags.length; i++) {
    var t = tags[i];
    var mode = t.getAttribute('data-mode') ||
               (t.getAttribute('data-mount') ? 'island' : 'wire');
    var o = {};
    for (var k in opts) o[k] = opts[k];
    o.program = t;
    try {
      if (mode === 'island') {
        o.root = t.getAttribute('data-mount');
        if (!o.root) throw new Error('data-mode="island" needs data-mount');
        apps.push(await mount(o));
      } else {
        apps.push(await wire(o));
      }
    } catch (e) {
      errs.push(e);
      if (opts.onError) opts.onError(e, t);
    }
  }
  if (errs.length && !opts.onError) throw errs[0];
  return apps;
}

global.PicatDom = {
  mount: mount,
  wire: wire,
  auto: auto,
  version: '0.1'
};

})(typeof window !== 'undefined' ? window : this);
