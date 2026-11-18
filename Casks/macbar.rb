cask "macbar" do
  version "1.0.0,27"
  sha256 "e4b8fe3c469325db078b55813539b8209e0fc7ed641ed1cb162c98e8d8bc9c9f"

  # Private repo: release assets download only through the API, with a token.
  url "https://api.github.com/repos/marafa-sugarcrm/MacBar/releases/assets/735733053?version=#{version.csv.first}-#{version.csv.second}",
      header: [
        "Authorization: Bearer #{ENV.fetch("HOMEBREW_GITHUB_API_TOKEN", "")}",
        "Accept: application/octet-stream",
      ]
  name "MacBar"
  desc "Dock and taskbar replacement"
  homepage "https://github.com/marafa-sugarcrm/MacBar"

  depends_on macos: :tahoe

  app "MacBar.app"

  # Self-signed and not notarized, so Gatekeeper blocks a quarantined copy.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/MacBar.app"]
  end

  uninstall quit: "com.marafa.macbar"

  zap trash: [
    "~/Library/Application Support/MacBar",
    "~/Library/Preferences/com.marafa.macbar.plist",
  ]

  caveats <<~EOS
    Before uninstalling, turn off "Hide Apple's Dock" in MacBar Settings
    so the Dock comes back.
  EOS
end
