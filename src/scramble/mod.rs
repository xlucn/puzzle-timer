//! The scramble boundary: the vendored `cstimer_module` bundle, its host
//! shim, and the engine context that owns them.
//!
//! The engine is deliberately confined to this module. JSC is the default
//! because it links the system library and keeps the executable small; V8 (the
//! `v8` crate) is the Windows default, and Chakra (`chakra.dll`, `--features
//! chakra-engine`) is the Windows lite build. Swapping engines must only touch
//! this module — `core/` and `ui/` never see one.

mod host;
pub mod worker;

#[cfg(all(feature = "v8-engine", feature = "chakra-engine"))]
compile_error!("enable one scramble engine: v8-engine or chakra-engine, not both");

#[cfg(feature = "chakra-engine")]
pub mod chakra;
#[cfg(not(any(feature = "v8-engine", feature = "chakra-engine")))]
pub mod jsc;
#[cfg(feature = "v8-engine")]
pub mod v8_engine;

pub use host::Payload;

/// What the rest of the app needs from whichever engine is compiled in.
pub trait ScrambleEngine: Sized {
    /// Create an engine and seed its shared RNG stream once.
    fn new(seed: &str) -> Result<Self, String>;

    /// Generate one scramble, optionally with its SVG diagram.
    fn generate(
        &mut self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<Payload, String>;
}

/// The engine selected for this build.
#[cfg(not(any(feature = "v8-engine", feature = "chakra-engine")))]
pub type DefaultEngine = jsc::Engine;
#[cfg(all(feature = "v8-engine", not(feature = "chakra-engine")))]
pub type DefaultEngine = v8_engine::Engine;
#[cfg(feature = "chakra-engine")]
pub type DefaultEngine = chakra::Engine;

#[cfg(not(any(feature = "v8-engine", feature = "chakra-engine")))]
impl ScrambleEngine for jsc::Engine {
    fn new(seed: &str) -> Result<Self, String> {
        jsc::Engine::new(seed)
    }

    fn generate(
        &mut self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<Payload, String> {
        self.scramble(type_id, length, pre_scramble, with_image)
    }
}

#[cfg(all(feature = "v8-engine", not(feature = "chakra-engine")))]
impl ScrambleEngine for v8_engine::Engine {
    fn new(seed: &str) -> Result<Self, String> {
        v8_engine::Engine::new(seed)
    }

    fn generate(
        &mut self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<Payload, String> {
        self.scramble(type_id, length, pre_scramble, with_image)
    }
}

#[cfg(feature = "chakra-engine")]
impl ScrambleEngine for chakra::Engine {
    fn new(seed: &str) -> Result<Self, String> {
        chakra::Engine::new(seed)
    }

    fn generate(
        &mut self,
        type_id: &str,
        length: u32,
        pre_scramble: &str,
        with_image: bool,
    ) -> Result<Payload, String> {
        self.scramble(type_id, length, pre_scramble, with_image)
    }
}
