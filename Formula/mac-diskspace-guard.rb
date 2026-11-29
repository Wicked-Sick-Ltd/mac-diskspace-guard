# This repository doubles as its own Homebrew tap:
#   brew tap wicked-sick-ltd/diskspace-guard https://github.com/Wicked-Sick-Ltd/mac-diskspace-guard
#   brew install --HEAD mac-diskspace-guard
# HEAD-only until the project publishes tagged releases.
class MacDiskspaceGuard < Formula
  desc "Free disk space automatically when a Mac runs low"
  homepage "https://github.com/Wicked-Sick-Ltd/mac-diskspace-guard"
  license "MIT"
  head "https://github.com/Wicked-Sick-Ltd/mac-diskspace-guard.git", branch: "main"

  depends_on :macos

  def install
    system "swiftc", "-O", "-o", "evict-item", "evict_item.swift"
    bin.install "diskspace_guard.sh", "cloudspace_evict.sh", "cloudspace_report.sh", "evict-item"
    pkgshare.install "config.example"
  end

  def caveats
    <<~EOS
      Settings live in ~/.config/mac-diskspace-guard/config. To start from the example:
        mkdir -p ~/.config/mac-diskspace-guard
        cp #{opt_pkgshare}/config.example ~/.config/mac-diskspace-guard/config

      Run the guard every 15 minutes:
        brew services start mac-diskspace-guard
    EOS
  end

  service do
    run opt_bin/"diskspace_guard.sh"
    run_type :interval
    interval 900
    environment_variables PATH: std_service_path_env
    error_log_path var/"log/mac-diskspace-guard.err.log"
  end

  test do
    output = shell_output("#{bin}/diskspace_guard.sh --threshold-gb 0 --percent-free 0 " \
                          "--logfile #{testpath}/guard.log")
    assert_match "OK: thresholds not crossed", output
  end
end
