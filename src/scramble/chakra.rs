//! The Chakra host for the vendored `cstimer_module` bundle.
//!
//! `chakra.dll` is the EdgeHTML engine Windows still ships in-box, so this
//! backend adds no bytes to the executable: the DLL is loaded at run time and
//! JsRT is a flat C API resolved with `GetProcAddress`. It is selected with
//! `--features chakra-engine`; V8 stays the default Windows engine because
//! Chakra's JIT is lazy and per function, which makes the first use of some
//! types very slow (measured in RUST-PORT.md §11).
//!
//! The context is created, used and released on one thread, exactly like the
//! JSC and V8 backends: JsRT contexts must not cross a thread boundary.

use super::host::Payload;

#[cfg(windows)]
use super::host::{BUNDLE, SHIM, json_string};

/// Types cheap enough to compile at startup, in the order their shared helpers
/// warm best. Big cubes and the solver-heavy types are deliberately absent:
/// `444wca` costs 2.8 s and `roux` 16.9 s cold, so paying them on every launch
/// would be worse than paying them when the user first asks.
#[cfg(windows)]
const WARMUP_TYPES: &[&str] = &[
    "333", "222so", "333oh", "333fm", "333ni", "pyrso", "skbso", "sqrs", "clkwca", "mgmp", "minx2g",
];

/// A fixed warm-up seed, so warm-up never depends on the session's seed.
#[cfg(windows)]
const WARMUP_SEED: &str = "puzzle-timer-warmup";

#[cfg(windows)]
mod sys {
    //! Just enough JsRT to host one global context.

    use std::ffi::c_void;

    pub type JsErrorCode = u32;
    pub type JsValueRef = *mut c_void;
    pub type JsRuntimeHandle = *mut c_void;
    pub type JsContextRef = *mut c_void;

    /// `JsErrorNoError`. Every other code is an HRESULT-shaped failure.
    const JS_ERROR_NO_ERROR: JsErrorCode = 0;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn LoadLibraryW(name: *const u16) -> *mut c_void;
        fn FreeLibrary(module: *mut c_void) -> i32;
        fn GetProcAddress(module: *mut c_void, name: *const u8) -> *mut c_void;
        fn GetLastError() -> u32;
        fn GetSystemDirectoryW(buffer: *mut u16, size: u32) -> u32;
    }

    /// The JsRT entry points this host uses. `Copy` so a context can keep its
    /// own handle to them while the engine keeps the library loaded.
    #[derive(Clone, Copy)]
    pub struct Api {
        // The second argument is the thread-service callback in the current
        // JsRT; null makes the runtime do its background work inline.
        create_runtime:
            unsafe extern "system" fn(u32, *mut c_void, *mut JsRuntimeHandle) -> JsErrorCode,
        create_context:
            unsafe extern "system" fn(JsRuntimeHandle, *mut JsContextRef) -> JsErrorCode,
        set_current_context: unsafe extern "system" fn(JsContextRef) -> JsErrorCode,
        dispose_runtime: unsafe extern "system" fn(JsRuntimeHandle) -> JsErrorCode,
        run_script: unsafe extern "system" fn(
            *const u16,
            usize,
            *const u16,
            *mut JsValueRef,
        ) -> JsErrorCode,
        convert_value_to_string:
            unsafe extern "system" fn(JsValueRef, *mut JsValueRef) -> JsErrorCode,
        string_to_pointer:
            unsafe extern "system" fn(JsValueRef, *mut *const u16, *mut usize) -> JsErrorCode,
        get_and_clear_exception: unsafe extern "system" fn(*mut JsValueRef) -> JsErrorCode,
    }

    /// The `chakra.dll` module, kept alive while the context exists.
    pub struct Library(*mut c_void);

    impl Library {
        pub fn load() -> Result<Self, String> {
            let path = format!("{}\\chakra.dll", system_directory()?);
            let module = unsafe { LoadLibraryW(wide(&path).as_ptr()) };
            if module.is_null() {
                return Err(format!(
                    "chakra.dll is not available ({path}, error {})",
                    unsafe { GetLastError() }
                ));
            }
            Ok(Self(module))
        }

        pub fn api(&self) -> Result<Api, String> {
            unsafe fn cast<T>(address: *mut c_void) -> T {
                unsafe { std::mem::transmute_copy(&address) }
            }

            let module = self.0;
            Ok(unsafe {
                Api {
                    create_runtime: cast(symbol(module, "JsCreateRuntime")?),
                    create_context: cast(symbol(module, "JsCreateContext")?),
                    set_current_context: cast(symbol(module, "JsSetCurrentContext")?),
                    dispose_runtime: cast(symbol(module, "JsDisposeRuntime")?),
                    run_script: cast(symbol(module, "JsRunScript")?),
                    convert_value_to_string: cast(symbol(module, "JsConvertValueToString")?),
                    string_to_pointer: cast(symbol(module, "JsStringToPointer")?),
                    get_and_clear_exception: cast(symbol(module, "JsGetAndClearException")?),
                }
            })
        }
    }

    impl Drop for Library {
        fn drop(&mut self) {
            unsafe { _ = FreeLibrary(self.0) };
        }
    }

    /// The real System32 directory from Win32 rather than an environment
    /// variable, which can be missing or redirected.
    fn system_directory() -> Result<String, String> {
        let mut capacity = 260u32;
        loop {
            let mut buffer = vec![0u16; capacity as usize];
            let written = unsafe { GetSystemDirectoryW(buffer.as_mut_ptr(), capacity) };
            if written == 0 {
                return Err(format!(
                    "could not locate the Windows system directory (error {})",
                    unsafe { GetLastError() }
                ));
            }
            if written < capacity {
                return Ok(String::from_utf16_lossy(&buffer[..written as usize]));
            }
            capacity = written.saturating_add(1);
        }
    }

    fn wide(text: &str) -> Vec<u16> {
        text.encode_utf16().chain(std::iter::once(0)).collect()
    }

    unsafe fn symbol(module: *mut c_void, name: &str) -> Result<*mut c_void, String> {
        let mut c_name = name.as_bytes().to_vec();
        c_name.push(0);
        let address = unsafe { GetProcAddress(module, c_name.as_ptr()) };
        if address.is_null() {
            Err(format!("chakra.dll does not export {name}"))
        } else {
            Ok(address)
        }
    }

    pub fn check(code: JsErrorCode, what: &str) -> Result<(), String> {
        if code == JS_ERROR_NO_ERROR {
            Ok(())
        } else {
            Err(format!("{what} failed with 0x{code:08X}"))
        }
    }

    /// One JsRT global context. Not `Send`: keep it on the thread that made it.
    pub struct Context {
        api: Api,
        runtime: JsRuntimeHandle,
        context: JsContextRef,
    }

    impl Context {
        pub fn new(api: Api) -> Result<Self, String> {
            let mut runtime = std::ptr::null_mut();
            unsafe {
                check(
                    (api.create_runtime)(0, std::ptr::null_mut(), &mut runtime),
                    "JsCreateRuntime",
                )?
            };

            let mut context = std::ptr::null_mut();
            if let Err(error) = unsafe {
                check(
                    (api.create_context)(runtime, &mut context),
                    "JsCreateContext",
                )
            } {
                unsafe { _ = (api.dispose_runtime)(runtime) };
                return Err(error);
            }

            let context = Self {
                api,
                runtime,
                context,
            };
            unsafe {
                check(
                    (context.api.set_current_context)(context.context),
                    "JsSetCurrentContext",
                )?
            };
            Ok(context)
        }

        /// Evaluate one script and return its value as a string.
        pub fn eval(&self, name: &str, source: &str) -> Result<String, String> {
            let script = wide(source);
            let url = wide(name);
            let mut result: JsValueRef = std::ptr::null_mut();

            let code =
                unsafe { (self.api.run_script)(script.as_ptr(), 0, url.as_ptr(), &mut result) };
            if let Err(error) = check(code, "JsRunScript") {
                return Err(format!("[{name}] {error}: {}", unsafe { self.exception() }));
            }

            Ok(unsafe { self.text(result) })
        }

        /// Turn a JS value into Rust text; JsRT hands strings back as UTF-16
        /// pointers that stay valid while the value is alive.
        unsafe fn text(&self, value: JsValueRef) -> String {
            let mut string = std::ptr::null_mut();
            if unsafe { (self.api.convert_value_to_string)(value, &mut string) }
                != JS_ERROR_NO_ERROR
            {
                return "<unprintable>".to_string();
            }
            let mut pointer: *const u16 = std::ptr::null();
            let mut length: usize = 0;
            if unsafe { (self.api.string_to_pointer)(string, &mut pointer, &mut length) }
                != JS_ERROR_NO_ERROR
                || pointer.is_null()
            {
                return "<unprintable>".to_string();
            }
            let units = unsafe { std::slice::from_raw_parts(pointer, length) };
            String::from_utf16_lossy(units)
        }

        unsafe fn exception(&self) -> String {
            let mut exception: JsValueRef = std::ptr::null_mut();
            if unsafe { (self.api.get_and_clear_exception)(&mut exception) } != JS_ERROR_NO_ERROR
                || exception.is_null()
            {
                return "<no exception object>".to_string();
            }
            unsafe { self.text(exception) }
        }
    }

    impl Drop for Context {
        fn drop(&mut self) {
            unsafe {
                _ = (self.api.set_current_context)(std::ptr::null_mut());
                _ = (self.api.dispose_runtime)(self.runtime);
            }
        }
    }
}

/// A Chakra context that already has the shim and the bundle loaded.
#[cfg(windows)]
pub struct Engine {
    // Declared before the library so the context is disposed first.
    context: sys::Context,
    _library: sys::Library,
}

#[cfg(windows)]
impl Engine {
    /// Create an engine, warm the common types, and seed the RNG once.
    pub fn new(seed: &str) -> Result<Self, String> {
        let library = sys::Library::load()?;
        let context = sys::Context::new(library.api()?)?;
        let engine = Self {
            context,
            _library: library,
        };

        engine.context.eval("shim", SHIM)?;
        engine.context.eval("bundle", BUNDLE)?;
        engine.warm_up()?;
        engine.seed(seed)?;
        Ok(engine)
    }

    /// Apply a seed to the bundle's shared RNG stream.
    fn seed(&self, seed: &str) -> Result<(), String> {
        self.context.eval(
            "seed",
            &format!("global.module.exports.setSeed({})", json_string(seed)),
        )?;
        Ok(())
    }

    /// Compile the common types once with a throwaway seed, then let the
    /// caller re-seed: the real session's RNG stream is untouched.
    fn warm_up(&self) -> Result<(), String> {
        self.seed(WARMUP_SEED)?;
        for type_id in WARMUP_TYPES {
            // A type an older bundle does not know is not fatal here; the real
            // request will report it.
            let _ = self.generate_raw(
                type_id,
                crate::core::scramble_types::scramble_length(type_id),
                "",
                false,
            );
        }
        Ok(())
    }

    /// Generate one scramble. `with_image` mirrors the v0.3.0 worker: the
    /// image is produced in the same round trip, and `getImage` is called only
    /// when asked, because it advances the shared RNG stream.
    pub fn scramble(
        &self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<Payload, String> {
        let output = self.generate_raw(type_id, length, pre_scramble, with_image)?;
        let parsed: serde_json::Value = serde_json::from_str(&output)
            .map_err(|error| format!("scramble reply is not JSON: {error}: {output}"))?;
        let array = parsed
            .as_array()
            .ok_or_else(|| "scramble reply is not an array".to_string())?;
        let scramble = array
            .first()
            .and_then(serde_json::Value::as_str)
            .ok_or_else(|| "scrambler returned no text".to_string())?
            .to_string();
        let image = array
            .get(1)
            .and_then(serde_json::Value::as_str)
            .map(ToString::to_string);

        Ok(Payload { scramble, image })
    }

    /// The `[scramble, image]` JSON the two backends share.
    fn generate_raw(
        &self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<String, String> {
        let type_json = json_string(type_id);
        let pre_json = json_string(pre_scramble);
        let script = if with_image {
            format!(
                r#"(function(){{
                  var c = global.module.exports;
                  c.setGlobal('preScr', {pre_json});
                  var s = c.getScramble({type_json}, {length});
                  var im = c.getImage(s, {type_json});
                  return JSON.stringify([s, (typeof im === 'string' ? im : null)]);
                }})()"#
            )
        } else {
            format!(
                r#"(function(){{
                  var c = global.module.exports;
                  c.setGlobal('preScr', {pre_json});
                  var s = c.getScramble({type_json}, {length});
                  return JSON.stringify([s, null]);
                }})()"#
            )
        };

        self.context.eval("scramble", &script)
    }
}

#[cfg(not(windows))]
/// Chakra lives in `chakra.dll`, which only Windows ships.
pub struct Engine;

#[cfg(not(windows))]
impl Engine {
    pub fn new(_seed: &str) -> Result<Self, String> {
        Err("chakra-engine is a Windows-only build: chakra.dll is not available".into())
    }

    pub fn scramble(
        &self,
        _type_id: &str,
        _length: u32,
        _pre_scramble: &str,
        _with_image: bool,
    ) -> Result<Payload, String> {
        Err("chakra-engine is a Windows-only build: chakra.dll is not available".into())
    }
}

#[cfg(all(test, windows))]
mod tests {
    use super::*;

    #[test]
    fn generates_a_3x3_scramble() {
        let engine = Engine::new("42").expect("engine");
        let payload = engine
            .scramble("333", 25, "", true)
            .expect("3x3 scramble should generate");

        assert!(!payload.scramble.trim().is_empty());
        assert!(payload.scramble.split_whitespace().count() >= 20);
        assert!(
            payload
                .image
                .as_deref()
                .is_some_and(|svg| svg.starts_with('<')),
            "3x3 has a diagram"
        );
    }

    #[test]
    fn the_pre_scramble_is_accepted() {
        let engine = Engine::new("7").expect("engine");
        let payload = engine.scramble("333", 25, "y", false).expect("scramble");
        assert!(!payload.scramble.is_empty());
        assert!(payload.image.is_none());
    }

    // Parity with the Node reference is checked by `scramble_sweep` with seed
    // 42: one engine per process, exactly as the app runs it. Two JsRT
    // contexts in one process do not replay each other's stream, so comparing
    // two engines here would test the host, not the warm-up.
    #[test]
    fn warming_up_leaves_the_first_scramble_of_a_common_type_ready() {
        let engine = Engine::new("42").expect("engine");
        for type_id in ["333", "222so", "sqrs"] {
            let payload = engine
                .scramble(type_id, 0, "", false)
                .expect("a warmed type should scramble");
            assert!(!payload.scramble.trim().is_empty(), "{type_id} is empty");
        }
    }
}
