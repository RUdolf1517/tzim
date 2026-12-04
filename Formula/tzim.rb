# Third-party tap. Homebrew 6+ asks for explicit trust for taps that are not
# official, so the two lines below are the whole install:
#
#   brew tap RUdolf1517/tzim https://github.com/RUdolf1517/tzim
#   brew install RUdolf1517/tzim/tzim
#
# A custom remote is required because the repository is not named
# homebrew-tzim. Short name afterwards:
#
#   brew trust --formula RUdolf1517/tzim/tzim && brew install tzim
#
# The tap builds nothing: it unpacks the published artifact, so the bytes are
# the ones listed in the release notes and in SHA256SUMS.
class Tzim < Formula
  desc "Lossless file optimizer: shrink the file, never the information"
  homepage "https://github.com/RUdolf1517/tzim"
  version "1.0.0"
  license "MIT"

  livecheck do
    url :homepage
    strategy :github_latest
  end

  # One URL per published build. Homebrew on any other platform has no URL here
  # on purpose: `install.sh` and `cargo install --git` cover those, and a
  # formula that silently guessed a binary would be worse.
  on_macos do
    on_arm do
      url "https://github.com/RUdolf1517/tzim/releases/download/v1.0.0/tzim-aarch64-apple-darwin.tar.gz"
      sha256 "2afae65e233cc9862a39dc1e3c513890a4f090c34e583dc9004cb9a3f87ed44d"
    end
    on_intel do
      url "https://github.com/RUdolf1517/tzim/releases/download/v1.0.0/tzim-x86_64-apple-darwin.tar.gz"
      sha256 "4df75bed48683a5f01e92d85e9e1d349b6a67c69e331b8df2adfd73e377774a1"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/RUdolf1517/tzim/releases/download/v1.0.0/tzim-x86_64-unknown-linux-musl.tar.gz"
      sha256 "fe8d446306e6220518deeb0f2773247cde57413c5a59f6437ac2248de592dc56"
    end
    on_arm do
      url "https://github.com/RUdolf1517/tzim/releases/download/v1.0.0/tzim-aarch64-unknown-linux-musl.tar.gz"
      sha256 "d6ee05a7ece3a0e0a6e6671d78563500cf99529eb43ee394756a3aac66f8813b"
    end
  end

  # Archives from v0.11.0 onwards ship the manual page and the three
  # completions next to the binary, so the formula installs the same
  # documentation the .deb, the .rpm and the repository carry. The guards keep
  # older pinned archives installable.
  def install
    bin.install "tzim"
    man1.install "man/tzim.1" if File.exist?("man/tzim.1")
    if File.exist?("completions/tzim.bash")
      bash_completion.install "completions/tzim.bash" => "tzim"
      zsh_completion.install "completions/_tzim"
      fish_completion.install "completions/tzim.fish"
    end
  end

  def caveats
    <<~EOS
      Default handlers: PNG/APNG, gzip, ZIP, ICO/CUR, eligible baseline sequential JPEG,
      TIFF and zlib. Baseline sequential JPEG is enabled by default and independently
      checked with V1 pixel verification. `--formats` is an allowlist for narrowing
      handlers, not a JPEG opt-in; for example, `--formats png` excludes JPEG.
      Progressive JPEG is not supported.

      FLAC and PDF require non-default build features and are absent from this binary.
      FITS is also non-default; it requires a build with the `fits` feature and the
      `--fits-tile` run option, so it is absent from this Homebrew binary.

      No runtime dependencies. The binary is statically linked and opens no sockets.
      Run `tzim --list-formats` to see the handlers compiled into this build.
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/tzim --version")
    formats = shell_output("#{bin}/tzim --list-formats")
    rows = formats.lines.drop(1).take_while { |line| !line.strip.empty? }
    expected = %w[PNG gzip ICO/CUR JPEG TIFF ZIP ZLIB]
    actual = rows.map { |line| line.split.first }
    assert_equal expected, actual
    refute_match(/^\s*(?:FLAC|PDF|FITS)\s/, formats)
  end
end
