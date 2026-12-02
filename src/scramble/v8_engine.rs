//! Windows-capable V8 host for the vendored `cstimer_module` bundle.
//!
//! The V8 isolate and its context are created and used on the scramble worker
//! thread, just like the default JavaScriptCore backend.

use std::sync::OnceLock;

use serde_json::Value;

use super::host::{BUNDLE, Payload, SHIM, json_string};

static V8_INITIALIZED: OnceLock<()> = OnceLock::new();

fn initialize_v8() {
    V8_INITIALIZED.get_or_init(|| {
        let platform = v8::new_default_platform(0, false).make_shared();
        v8::V8::initialize_platform(platform);
        v8::V8::initialize();
    });
}

/// A V8 isolate with the Node-compatible shim and csTimer bundle loaded.
pub struct Engine {
    // Drop the persistent context handle before its isolate.
    context: v8::Global<v8::Context>,
    isolate: v8::OwnedIsolate,
}

impl Engine {
    /// Create an engine and seed its shared RNG stream once.
    pub fn new(seed: &str) -> Result<Self, String> {
        initialize_v8();

        let mut isolate = v8::Isolate::new(Default::default());
        let context = {
            let isolate_scope = &mut v8::HandleScope::new(&mut isolate);
            let local = v8::Context::new(isolate_scope, Default::default());
            v8::Global::new(isolate_scope, local)
        };
        let mut engine = Self { context, isolate };
        engine.eval("shim", SHIM)?;
        engine.eval("bundle", BUNDLE)?;
        engine.eval(
            "seed",
            &format!("globalThis.module.exports.setSeed({})", json_string(seed)),
        )?;
        Ok(engine)
    }

    /// Generate one scramble. `getImage` is in the same round trip and is only
    /// called when requested, preserving the shared RNG call order.
    pub fn scramble(
        &mut self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<Payload, String> {
        let type_json = json_string(type_id);
        let pre_json = json_string(pre_scramble);
        let script = if with_image {
            format!(
                r#"(function(){{
                  var c = globalThis.module.exports;
                  c.setGlobal('preScr', {pre_json});
                  var s = c.getScramble({type_json}, {length});
                  var im = c.getImage(s, {type_json});
                  return JSON.stringify([s, (typeof im === 'string' ? im : null)]);
                }})()"#
            )
        } else {
            format!(
                r#"(function(){{
                  var c = globalThis.module.exports;
                  c.setGlobal('preScr', {pre_json});
                  var s = c.getScramble({type_json}, {length});
                  return JSON.stringify([s, null]);
                }})()"#
            )
        };

        let output = self.eval("scramble", &script)?;
        let parsed: Value = serde_json::from_str(&output)
            .map_err(|error| format!("scramble reply is not JSON: {error}: {output}"))?;
        let array = parsed
            .as_array()
            .ok_or_else(|| "scramble reply is not an array".to_string())?;
        let scramble = array
            .first()
            .and_then(Value::as_str)
            .ok_or_else(|| "scrambler returned no text".to_string())?
            .to_string();
        let image = array
            .get(1)
            .and_then(Value::as_str)
            .map(ToString::to_string);

        Ok(Payload { scramble, image })
    }

    fn eval(&mut self, name: &str, source: &str) -> Result<String, String> {
        let isolate = &mut self.isolate;
        v8::scope!(let scope, isolate);
        let context = v8::Local::new(scope, &self.context);
        let scope = &mut v8::ContextScope::new(scope, context);
        v8::tc_scope!(let tc, scope);

        let source = v8::String::new(tc, source)
            .ok_or_else(|| format!("[V8] {name}: source too long for a V8 string"))?;
        let script = v8::Script::compile(tc, source, None)
            .ok_or_else(|| format!("[V8] {name}: JavaScript compilation failed"))?;
        let value = script
            .run(tc)
            .ok_or_else(|| format!("[V8] {name}: JavaScript threw while evaluating"))?;
        Ok(value.to_rust_string_lossy(tc))
    }
}
