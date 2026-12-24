//! Shared host shim and payload for the embedded JavaScript engines.

// `chakra-engine` is a Windows-only backend; on other targets its stub cannot
// load the DLL, so the shim and the bundle stay unused there.
#![allow(dead_code)]

/// Node-like globals and the csTimer language strings missing from the bundle.
///
/// `globalThis` is ES2020; Chakra and JScript do not have it, so the global
/// object is reached through sloppy-mode `this` there.
pub(super) const SHIM: &str = r#"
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
"#;

/// The vendored Closure bundle is embedded in the binary.
pub(super) const BUNDLE: &str = include_str!("../../vendor/cstimer_module.js");

/// One scramble and, when asked for, its SVG.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Payload {
    pub scramble: String,
    pub image: Option<String>,
}

/// JSON string literals are valid JavaScript string literals, quotes and all,
/// except that ES5 script text treats raw U+2028 and U+2029 as line breaks.
/// Escape them so preferences or seeds cannot break out of the literal.
pub(super) fn json_string(text: &str) -> String {
    let encoded = serde_json::to_string(text).expect("strings are JSON-serialisable");
    if encoded.contains(['\u{2028}', '\u{2029}']) {
        encoded
            .replace('\u{2028}', "\\u2028")
            .replace('\u{2029}', "\\u2029")
    } else {
        encoded
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn escapes_javascript_line_separators() {
        let encoded = json_string("a\u{2028}b\u{2029}c\"d");
        assert_eq!(encoded, "\"a\\u2028b\\u2029c\\\"d\"");
        assert!(!encoded.contains('\u{2028}'));
        assert!(!encoded.contains('\u{2029}'));
    }
}
