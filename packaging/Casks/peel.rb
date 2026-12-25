cask "peel" do
  version "2.4.0"
  sha256 :no_check # Replace with SHA-256 from release SHA256SUMS.txt

  url "https://github.com/debajyotiadhikari/peel/releases/download/v#{version}/Peel-#{version}-arm64.dmg"
  name "Peel"
  desc "Fast, offline, zero-click radial file converter for macOS powered by Rust"
  homepage "https://github.com/debajyotiadhikari/peel"

  depends_on macos: ">= :ventura"
  depends_on arch: :arm64
  # Self-contained! ffmpeg, ffprobe, cwebp & exiftool are bundled inside Peel.app.

  app "Peel.app"
  binary "#{appdir}/Peel.app/Contents/MacOS/peel"

  zap trash: [
    "~/Library/Application Support/Peel",
    "~/Library/Preferences/io.github.debajyotiadhikari.peel.plist",
  ]
end
