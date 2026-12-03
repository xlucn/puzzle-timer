// The sweep every probe runs: seed once, then walk the catalogue in lockstep,
// calling `getImage` after each scramble so the RNG stream stays aligned with
// the Node reference (which does the same). It evaluates to one string holding
// both the dump and the counts; `run.sh` keeps the block between the markers.
//
// `__TYPES__` is replaced with the escaped contents of `types.json`, so the
// catalogue is still the app's own. ES5 only: JScript 9 must be able to run it.
(function(){
  var g = (typeof globalThis !== 'undefined') ? globalThis : this;
  var c = g.module.exports;
  var types = JSON.parse('__TYPES__');
  c.setSeed('42');
  var ok = 0, empty = 0, img = 0, failed = [], slow = [], times = [], dump = [];
  var tAll = Date.now();
  for (var i = 0; i < types.length; i++) {
    var ty = types[i];
    var s0 = Date.now();
    var scr;
    try { scr = c.getScramble(ty.id, ty.len); }
    catch (e) { failed.push(ty.id + ': scramble ERROR ' + e.message); continue; }
    slow.push([Date.now() - s0, ty.id]);
    times.push([ty.id, Date.now() - s0]);
    dump.push(ty.id + '\t' + JSON.stringify(String(scr)));
    if (String(scr).trim() === '') { empty++; } else { ok++; }
    try {
      var im = c.getImage(scr, ty.id);
      if (typeof im === 'string' && im.length) img++;
    } catch (e) { failed.push(ty.id + ': image ERROR ' + e.message); }
  }
  slow.sort(function(a, b) { return b[0] - a[0]; });
  var out = [];
  out.push('generated OK=' + ok + ' empty=' + empty + ' images=' + img +
           ' failures=' + failed.length + ' total=' + types.length);
  for (var i = 0; i < failed.length; i++) out.push('  FAIL ' + failed[i]);
  out.push('sweep wall time: ' + (Date.now() - tAll) + 'ms');
  out.push('slowest types:');
  for (var i = 0; i < Math.min(5, slow.length); i++) {
    out.push('  ' + slow[i][1] + ' ' + slow[i][0] + 'ms');
  }
  out.push('===TIMES===');
  for (var i = 0; i < times.length; i++) {
    out.push(times[i][0] + ' ' + times[i][1] + 'ms');
  }
  return '===DUMP===\n' + dump.join('\n') + '\n===COUNTS===\n' + out.join('\n');
})()
