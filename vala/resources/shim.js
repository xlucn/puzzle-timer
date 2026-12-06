// The host shim: everything the bundle expects from a Node-ish global.
//
// The bundle's `isInNode` test (csTimer's `lib/utillib.js`) is
//     typeof process === 'object' && typeof require === 'function'
//     && typeof global === 'object'
// and that flag flips `execBoth()` into the *worker* branch — the branch that
// installs `module.exports`, `self.$` and `self.kernel`. Fake those three
// globals and the bundle loads with no other host support.
//
// Three extras are needed:
//   - `SCRAMBLE_NOOBST` / `SCRAMBLE_NOOBSS`: csTimer language strings the
//     module does not bundle. Without them `333noob` throws *and* desyncs the
//     shared seeded RNG, corrupting every later type in the dump.
//   - `String.prototype.substr`: guarded, because boa 0.22 omits this Annex B
//     method and exactly 3 types (`pyrm`, `mpyr`, `333noob`) call it.
//   - `globalThis`: ES2020, so the ES5-only hosts (JScript 9) reach the global
//     object through sloppy-mode `this` instead.
//
// This is the same shim as `src/scramble/host.rs` and `tools/rust-embed/shim.js`.
// Keep the three in step: a change to one is a change to all.
(function(){
  var g = (typeof globalThis !== 'undefined') ? globalThis : this;
  g.global = g;
  g.process = {};
  g.require = function(){ return {}; };
  g.module = { exports: {} };
  g.console = { log: function(){}, warn: function(){}, error: function(){} };

  g.SCRAMBLE_NOOBST = [
    ['turn the top face', 'turn the bottom face'],
    ['turn the right face', 'turn the left face'],
    ['turn the front face', 'turn the back face']
  ];
  g.SCRAMBLE_NOOBSS =
    ' clockwise by 90 degrees,| counterclockwise by 90 degrees,| by 180 degrees,';

  if (!String.prototype.substr) {
    String.prototype.substr = function(start, len) {
      var s = String(this);
      start = start < 0 ? Math.max(s.length + start, 0) : Math.min(start, s.length);
      if (len === undefined) return s.slice(start);
      return s.slice(start, start + Math.max(len, 0));
    };
  }
  return 'shim-ok';
})()
