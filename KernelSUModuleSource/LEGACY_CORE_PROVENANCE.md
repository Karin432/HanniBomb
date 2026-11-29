# Legacy HanniCore binary provenance

- Packaged path: `bin/hanni-core`
- Embedded version string: `hanni-core/0.3.1-ai-adaptive`
- SHA-256: `7c5bf441958e548cfdc84ee1aa6b1d0d7845394daf3a5c679126533493706aef`
- Format: ELF64 AArch64 Android PIE, stripped; interpreter `/system/bin/linker64`.
- Matching Rust/C source is **not present** in this source bundle.
- The executable was not run in the x86_64 audit environment. This record documents the shipped artifact only; it does not claim a reproducible build or source-level security audit.

The legacy executable remains packaged only so an existing process can be identified and safely retired during an upgrade. **It is quarantined and is no longer executed, queried, or selected as a fallback.** The Core supervisor starts only the source-available CoreNext build; if CoreNext fails validation or runtime checks, the Shell Engine remains authoritative. The legacy file is not evidence of a trusted or reproducible build. Keep it inert until a matching source archive, toolchain/NDK version, build command, and signed provenance from the original publisher are available.
