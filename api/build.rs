// The build id: the app's `version:` from app/pubspec.yaml, so the daemon and the app
// (which both link this crate) can tell whether they come from the same release.
// Falls back to "unknown" when the file isn't there (e.g. a crates.io-style source tree).

fn main() {
    let dir = std::env::var("CARGO_MANIFEST_DIR").unwrap_or_default();
    let path = std::path::Path::new(&dir).join("../app/pubspec.yaml");
    println!("cargo:rerun-if-changed={}", path.display());
    let build = std::fs::read_to_string(&path)
        .ok()
        .and_then(|s| {
            s.lines()
                .find_map(|l| l.strip_prefix("version:").map(|v| v.trim().to_string()))
        })
        .filter(|v| !v.is_empty())
        .unwrap_or_else(|| "unknown".to_string());
    println!("cargo:rustc-env=UTRE_BUILD={build}");
}
