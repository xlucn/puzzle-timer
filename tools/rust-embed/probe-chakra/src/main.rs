//! Chakra (`chakra.dll`) — the engine Windows still ships in-box.
//!
//! Why this probe exists: V8 costs ~44 MB in the binary on Windows, and the
//! only zero-cost alternatives are the engines Microsoft already installs.
//! `chakra.dll` is the EdgeHTML engine; it exposes JsRT, a small flat C API
//! (`JsCreateRuntime`, `JsCreateContext`, `JsRunScript`, …) that is meant for
//! exactly this — hosting a script engine in a native app. Nothing is linked:
//! the DLL is loaded at run time, so the probe builds with no dependency and
//! the app would add no bytes beyond the FFI it already has.
//!
//! Caveats this probe also measures: Chakra is frozen and deprecated (Edge
//! moved to Chromium), so it is only as future-proof as Windows keeps shipping
//! the DLL for EdgeHTML/MSHTML compatibility.
//!
//! Same probe contract as the others: print `===DUMP===` … `===COUNTS===`.
//!
//! Run on Windows: `cargo run --release -p probe-chakra`

#[cfg(windows)]
use probe_common::{SHIM, bundle_path, print_report, split_output, sweep_expr, types_json};
#[cfg(windows)]
use std::time::Instant;

#[cfg(windows)]
mod chakra {
    use std::ffi::c_void;

    type JsErrorCode = u32;
    type JsValueRef = *mut c_void;
    type JsRuntimeHandle = *mut c_void;
    type JsContextRef = *mut c_void;

    /// `JsErrorNoError`. Every other code is an HRESULT-shaped failure.
    const JS_ERROR_NO_ERROR: JsErrorCode = 0;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn LoadLibraryW(name: *const u16) -> *mut c_void;
        fn GetProcAddress(module: *mut c_void, name: *const u8) -> *mut c_void;
        fn GetLastError() -> u32;
    }

    /// The handful of JsRT functions this probe needs. JsRT is a flat C API,
    /// so a struct of function pointers keeps the `GetProcAddress` dance in
    /// one place.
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

    impl Api {
        pub fn load() -> Result<(Self, *mut c_void), String> {
            let root = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_string());
            let path = format!("{root}\\System32\\chakra.dll");
            let library = unsafe { LoadLibraryW(wide(&path).as_ptr()) };
            if library.is_null() {
                return Err(format!("LoadLibraryW({path}) failed with {}", unsafe {
                    GetLastError()
                }));
            }

            unsafe fn cast<T>(address: *mut c_void) -> T {
                unsafe { std::mem::transmute_copy(&address) }
            }

            let api = unsafe {
                Self {
                    create_runtime: cast(symbol(library, "JsCreateRuntime")?),
                    create_context: cast(symbol(library, "JsCreateContext")?),
                    set_current_context: cast(symbol(library, "JsSetCurrentContext")?),
                    dispose_runtime: cast(symbol(library, "JsDisposeRuntime")?),
                    run_script: cast(symbol(library, "JsRunScript")?),
                    convert_value_to_string: cast(symbol(library, "JsConvertValueToString")?),
                    string_to_pointer: cast(symbol(library, "JsStringToPointer")?),
                    get_and_clear_exception: cast(symbol(library, "JsGetAndClearException")?),
                }
            };
            Ok((api, library))
        }

        fn check(code: JsErrorCode, what: &str) -> Result<(), String> {
            if code == JS_ERROR_NO_ERROR {
                Ok(())
            } else {
                Err(format!("{what} failed with 0x{code:08X}"))
            }
        }

        pub unsafe fn new_runtime(&self) -> Result<JsRuntimeHandle, String> {
            let mut runtime = std::ptr::null_mut();
            unsafe {
                Self::check(
                    (self.create_runtime)(0, std::ptr::null_mut(), &mut runtime),
                    "JsCreateRuntime",
                )?;
            };
            Ok(runtime)
        }

        pub unsafe fn new_context(&self, runtime: JsRuntimeHandle) -> Result<JsContextRef, String> {
            let mut context = std::ptr::null_mut();
            unsafe {
                Self::check(
                    (self.create_context)(runtime, &mut context),
                    "JsCreateContext",
                )?
            };
            Ok(context)
        }

        pub unsafe fn set_current(&self, context: JsContextRef) -> Result<(), String> {
            unsafe { Self::check((self.set_current_context)(context), "JsSetCurrentContext") }
        }

        pub unsafe fn dispose(&self, runtime: JsRuntimeHandle) {
            unsafe { _ = (self.dispose_runtime)(runtime) };
        }

        /// Turn a JS value into Rust text; JsRT hands strings back as UTF-16
        /// pointers that stay valid while the value is alive.
        unsafe fn text(&self, value: JsValueRef) -> String {
            let mut string = std::ptr::null_mut();
            if unsafe { (self.convert_value_to_string)(value, &mut string) } != JS_ERROR_NO_ERROR {
                return "<unprintable>".to_string();
            }
            let mut pointer: *const u16 = std::ptr::null();
            let mut length: usize = 0;
            if unsafe { (self.string_to_pointer)(string, &mut pointer, &mut length) }
                != JS_ERROR_NO_ERROR
                || pointer.is_null()
            {
                return "<unprintable>".to_string();
            }
            let units = unsafe { std::slice::from_raw_parts(pointer, length) };
            String::from_utf16_lossy(units)
        }

        unsafe fn exception_text(&self) -> String {
            let mut exception: JsValueRef = std::ptr::null_mut();
            if unsafe { (self.get_and_clear_exception)(&mut exception) } != JS_ERROR_NO_ERROR
                || exception.is_null()
            {
                return "<no exception object>".to_string();
            }
            unsafe { self.text(exception) }
        }

        pub unsafe fn eval(&self, name: &str, source: &str) -> Result<String, String> {
            let script = wide(source);
            let url = wide(name);
            let mut result: JsValueRef = std::ptr::null_mut();
            let code = unsafe { (self.run_script)(script.as_ptr(), 0, url.as_ptr(), &mut result) };
            if code != JS_ERROR_NO_ERROR {
                let detail = unsafe { self.exception_text() };
                return Err(format!("{name}: {detail} (0x{code:08X})"));
            }
            Ok(unsafe { self.text(result) })
        }
    }
}

#[cfg(windows)]
fn main() {
    match run() {
        Ok(()) => {}
        Err(error) => {
            eprintln!("[chakra] {error}");
            std::process::exit(1);
        }
    }
}

#[cfg(windows)]
fn run() -> Result<(), String> {
    let root = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_string());
    let dll = format!("{root}\\System32\\chakra.dll");
    match std::fs::metadata(&dll) {
        Ok(metadata) => println!("[chakra] {dll} ({} bytes, in-box)", metadata.len()),
        Err(error) => return Err(format!("{dll}: {error}")),
    }

    let (api, _library) = chakra::Api::load()?;
    println!("[chakra] JsRT entry points resolved from chakra.dll");

    let runtime = unsafe { api.new_runtime()? };
    let context = unsafe { api.new_context(runtime)? };
    unsafe { api.set_current(context)? };

    println!("[chakra] shim -> {}", unsafe { api.eval("shim.js", SHIM)? });
    println!("[chakra] engine -> {}", unsafe {
        api.eval(
                "engine.js",
                "var parts = []; parts.push(typeof JSON, typeof Promise, typeof Array.isArray, typeof Object.assign, typeof globalThis); parts.join(' | ')"
            )?
    });

    let started = Instant::now();
    let bundle = std::fs::read_to_string(bundle_path()).expect("read bundle");
    unsafe { api.eval("cstimer_module.js", &bundle)? };
    println!(
        "[chakra] bundle evaluated in {}ms",
        started.elapsed().as_millis()
    );

    // One pass is the contract; argv[1] (or the env var) asks for more passes,
    // which shows what the engine costs once its JIT has seen the code.
    let passes: usize = std::env::args()
        .nth(1)
        .or_else(|| std::env::var("PROBE_CHAKRA_PASSES").ok())
        .and_then(|value| value.parse().ok())
        .unwrap_or(1);
    println!("[chakra] passes={passes}");
    for pass in 1..=passes {
        let started = Instant::now();
        let output = unsafe { api.eval("sweep.js", &sweep_expr(&types_json()))? };
        let (dump, counts) = split_output(&output);
        if pass == 1 {
            print_report(&dump, &counts);
        } else {
            eprintln!(
                "[chakra] pass {pass} took {}ms\n{counts}",
                started.elapsed().as_millis()
            );
        }
    }

    unsafe {
        api.set_current(std::ptr::null_mut())?;
        api.dispose(runtime);
    }
    Ok(())
}

#[cfg(not(windows))]
fn main() {
    eprintln!("probe-chakra runs on Windows only: it loads the in-box chakra.dll at run time.");
    std::process::exit(2);
}
