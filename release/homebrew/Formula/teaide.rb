class Teaide < Formula
  desc "IDE where people review and agents write"
  homepage "https://teaide.dev/"
  version "0.1.1"
  license "FSL-1.1-ALv2"

  if Hardware::CPU.arm?
    url "https://teaide.dev/download/0.1.1/teaide-0.1.1-linux-arm64.tar.gz"
    sha256 "f362c3a1e495093a8c2a7045aa4ad18f1f48d28e13207ee794263af04609d918"
  else
    url "https://teaide.dev/download/0.1.1/teaide-0.1.1-linux-amd64.tar.gz"
    sha256 "bc6afc5db51d1a6385649e52cce6103c83f550d5be5002f069435428de343ba7"
  end

  livecheck do
    url "https://teaide.dev/download/latest/SHA256SUMS"
    regex(/teaide[._-]v?(\d+(?:\.\d+)+)-linux-/i)
  end

  depends_on "patchelf" => :build
  depends_on "curl"
  depends_on "libev"
  depends_on :linux

  def install
    libexec.install Dir["*"]
    rpath = [formula_opt_lib("libev"), formula_opt_lib("curl")].join(":")
    %w[teaide teaide-mcp].each do |program|
      system "patchelf", "--add-rpath", rpath, libexec/"bin"/program
    end
    bin.install_symlink libexec/"bin/teaide"
    (share/"applications").install libexec/"share/applications/teaide.desktop"
    (share/"icons/hicolor/scalable/apps").install libexec/"share/icons/hicolor/scalable/apps/teaide.svg"
    inreplace share/"applications/teaide.desktop", /^Exec=.*/, "Exec=#{opt_bin}/teaide"
  end

  def caveats
    <<~EOS
      TeaIDE needs glibc 2.38 or later (Ubuntu 24.04, Debian 13, Fedora 39, current Arch).
      Run teaide; it opens its page in Chrome's or Chromium's app window when one is installed.
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/teaide version")
  end
end
