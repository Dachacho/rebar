class Rebar < Formula
  desc "Tiny native macOS status bar for spaceman"
  homepage "https://github.com/anomalyco/rebar"
  # TODO(release): replace the placeholder sha256 with the v0.1.0 tarball hash
  # once the repository is public and the tag is pushed (milestone 14).
  url "https://github.com/anomalyco/rebar/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  license "MIT"
  head "https://github.com/anomalyco/rebar.git", branch: "main"

  depends_on :macos

  def install
    system "swift", "build", "-c", "release", "--disable-sandbox"
    bin.install ".build/release/rebar"
  end

  def caveats
    <<~EOS
      Install the login item with:
        rebar service install

      Set spaceman's [settings.gaps] top to at least the bar height (height + 4 suggested).
    EOS
  end

  test do
    assert_match "rebar", shell_output("#{bin}/rebar --version")
  end
end
