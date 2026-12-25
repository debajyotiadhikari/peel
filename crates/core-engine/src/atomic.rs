use crate::{ConversionError, Format};
use std::path::{Path, PathBuf};
use uuid::Uuid;

/// Guard that owns a temporary output file in the SAME directory as the target.
/// If dropped without calling `commit()`, the temporary file is deleted automatically.
pub struct AtomicTempFile {
    temp_path: PathBuf,
    parent: PathBuf,
    stem: String,
    out_ext: &'static str,
    committed: bool,
}

impl AtomicTempFile {
    pub fn new(source: &Path, target_format: Format, out_dir: Option<&Path>) -> Result<Self, ConversionError> {
        let parent = out_dir
            .filter(|p| !p.as_os_str().is_empty())
            .or_else(|| source.parent().filter(|p| !p.as_os_str().is_empty()))
            .unwrap_or_else(|| Path::new("."))
            .to_path_buf();

        std::fs::create_dir_all(&parent)?;

        let base_stem = clean_stem(source);
        let (stem, out_ext) = match target_format {
            Format::H265 => (format!("{base_stem}-h265"), "mp4"),
            Format::Av1 => (format!("{base_stem}-av1"), "mp4"),
            Format::Prores => (format!("{base_stem}-prores"), "mov"),
            Format::Alac => (format!("{base_stem}-alac"), "m4a"),
            _ => (base_stem, target_format.ext()),
        };
        let temp_name = format!(".peel-tmp-{}.{out_ext}", Uuid::new_v4());
        let temp_path = parent.join(temp_name);

        Ok(Self {
            temp_path,
            parent,
            stem,
            out_ext,
            committed: false,
        })
    }

    pub fn temp_path(&self) -> &Path {
        &self.temp_path
    }

    /// Atomically publish the verified temp file without EVER overwriting an existing file.
    /// Uses `hard_link` + `remove_file` in a retry loop (POSIX atomic `EEXIST` check).
    pub fn commit(mut self) -> Result<PathBuf, ConversionError> {
        let mut attempt = 1u32;
        loop {
            let candidate = if attempt == 1 {
                self.parent.join(format!("{}.{}", self.stem, self.out_ext))
            } else {
                self.parent.join(format!("{} ({attempt}).{}", self.stem, self.out_ext))
            };
            match std::fs::hard_link(&self.temp_path, &candidate) {
                Ok(()) => {
                    let _ = std::fs::remove_file(&self.temp_path);
                    self.committed = true;
                    return Ok(candidate);
                }
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists && attempt < 10_000 => {
                    attempt += 1;
                }
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                    let fallback = self.parent.join(format!("{}-{}.{}", self.stem, Uuid::new_v4(), self.out_ext));
                    std::fs::rename(&self.temp_path, &fallback)?;
                    self.committed = true;
                    return Ok(fallback);
                }
                Err(e) => return Err(ConversionError::Io(e)),
            }
        }
    }
}

impl Drop for AtomicTempFile {
    fn drop(&mut self) {
        if !self.committed && self.temp_path.exists() {
            let _ = std::fs::remove_file(&self.temp_path);
        }
    }
}

/// Strip compound extensions like `.tar.gz` case-insensitively before computing output names.
pub fn clean_stem(path: &Path) -> String {
    if let Some(name) = path.file_name().and_then(|s| s.to_str()) {
        let lower = name.to_ascii_lowercase();
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz"] {
            if lower.ends_with(suffix) && name.len() > suffix.len() {
                return name[..name.len() - suffix.len()].to_string();
            }
        }
    }
    path.file_stem()
        .and_then(|s| s.to_str())
        .filter(|s| !s.is_empty())
        .unwrap_or("converted")
        .to_string()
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn handles_bare_relative_filenames_and_compound_extensions() {
        let tmp = AtomicTempFile::new(Path::new("photo.jpg"), Format::Png, Some(Path::new(""))).unwrap();
        assert_eq!(tmp.parent, Path::new("."));
        assert_eq!(clean_stem(Path::new("archive.TAR.GZ")), "archive");
        assert_eq!(clean_stem(Path::new("backup.tar.gz")), "backup");
    }

    #[test]
    fn commit_never_overwrites_existing_file() {
        let dir = std::env::temp_dir().join(format!("peel-atomic-test-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("out.txt"), "existing").unwrap();

        let tmp = AtomicTempFile::new(&dir.join("out.txt"), Format::Txt, Some(&dir)).unwrap();
        std::fs::write(tmp.temp_path(), "new").unwrap();
        let committed = tmp.commit().unwrap();
        assert_eq!(committed, dir.join("out (2).txt"));
        assert_eq!(std::fs::read_to_string(dir.join("out.txt")).unwrap(), "existing");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
