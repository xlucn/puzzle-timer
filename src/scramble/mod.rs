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

/// Types whose first scramble pauses while the engine compiles their solver.
///
/// Measured on the Chakra lite build, cold, seed 42: every entry took at least
/// a second on its first use, up to Roux's 16.9 s (RUST-PORT.md §11). The
/// types the lite build warms at startup are absent — they are compiled before
/// the first scramble is asked for.
const SLOW_FIRST_USE_TYPES: [&str; 11] = [
    "roux", "mgmso", "3gen_L", "dmdso", "333drud", "444wca", "half", "ftoso", "RrU", "444bld",
    "444ud3c",
];

/// Whether `type_id` is worth warning about in the type chooser.
///
/// Only the Chakra lite build compiles a type's scramble code on first use;
/// V8 and JSC pay no such pause, so the hint stays off there. The picker marks
/// these rows "(slow)".
pub fn first_use_pause(type_id: &str) -> bool {
    cfg!(feature = "chakra-engine") && SLOW_FIRST_USE_TYPES.contains(&type_id)
}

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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::scramble_types::is_scramble_type;

    #[test]
    fn every_marked_type_exists_in_the_catalogue() {
        for id in SLOW_FIRST_USE_TYPES {
            assert!(is_scramble_type(id), "{id} is not a scramble type");
        }
    }

    #[test]
    fn the_hint_follows_the_engine() {
        assert_eq!(first_use_pause("roux"), cfg!(feature = "chakra-engine"));
        assert!(!first_use_pause("333"));
        assert!(!first_use_pause("not-a-type"));
    }
}
