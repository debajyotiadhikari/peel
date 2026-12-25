use crate::{ConversionError, Format};
use std::path::{Path, PathBuf};
use uuid::Uuid;

/// Guard that owns a temporary output file in the SAME directory as the target.
/// If dropped without calling `commit()`, the temporary file is deleted automatically.
pub struct AtomicTempFile {
    temp_path: PathBuf,
    final_path: PathBuf,
    committed: bool,
}

impl AtomicTempFile {
    pub fn new(source: &Path, target_format: Format, out_dir: Option<&Path>) -> Result<Self, ConversionError> {
        let parent = match out_dir {
            Some(d) => d.to_path_buf(),
            None => source
                .parent()
                .filter(|p| !p.as_os_str().is_empty())
                .unwrap_or_else(|| Path::new("."))
                .to_path_buf(),
        };

        std::fs::create_dir_all(&parent)?;

        let stem = clean_stem(source);

        let final_path = next_available_path(&parent, &stem, target_format.ext());
        let temp_name = format!(".peel-tmp-{}.{}", Uuid::new_v4(), target_format.ext());
        let temp_path = parent.join(temp_name);

        Ok(Self {
            temp_path,
            final_path,
            committed: false,
        })
    }

    pub fn temp_path(&self) -> &Path {
        &self.temp_path
    }

    pub fn final_path(&self) -> &Path {
        &self.final_path
    }

    /// Atomically rename the verified temp file to its final destination.
    /// ONLY call this after `verify::verify_output` succeeds.
    pub fn commit(mut self) -> Result<PathBuf, ConversionError> {
        std::fs::rename(&self.temp_path, &self.final_path)?;
        self.committed = true;
        Ok(self.final_path.clone())
    }
}

impl Drop for AtomicTempFile {
    fn drop(&mut self) {
        if !self.committed && self.temp_path.exists() {
            let _ = std::fs::remove_file(&self.temp_path);
        }
    }
}

/// Strip compound extensions like `.tar.gz` cleanly before computing output filenames.
pub fn clean_stem(path: &Path) -> String {
    if let Some(name) = path.file_name().and_then(|s| s.to_str()) {
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz"] {
            if let Some(stripped) = name.strip_suffix(suffix) {
                if !stripped.is_empty() {
                    return stripped.to_string();
                }
            }
        }
    }
    path.file_stem()
        .and_then(|s| s.to_str())
        .filter(|s| !s.is_empty())
        .unwrap_or("converted")
        .to_string()
}

/// Collision-safe naming: `file.ext`, then `file (2).ext`, `file (3).ext`, etc.
/// Never silently overwrites an existing file.
pub fn next_available_path(dir: &Path, stem: &str, ext: &str) -> PathBuf {
    let candidate = dir.join(format!("{stem}.{ext}"));
    if !candidate.exists() {
        return candidate;
    }
    for n in 2..=10_000 {
        let numbered = dir.join(format!("{stem} ({n}).{ext}"));
        if !numbered.exists() {
            return numbered;
        }
    }
    dir.join(format!("{stem}-{}.{ext}", Uuid::new_v4()))
}

/// Remove any orphaned `.peel-tmp-*` files inside a directory.
pub fn cleanup_orphans(dir: &Path) -> usize {
    let mut removed = 0;
    if let Ok(entries) = std::fs::read_dir(dir) {
        for entry in entries.flatten() {
            let name = entry.file_name();
            if name.to_string_lossy().starts_with(".peel-tmp-") && entry.path().is_file() {
                if std::fs::remove_file(entry.path()).is_ok() {
                    removed += 1;
                }
            }
        }
    }
    removed
}
