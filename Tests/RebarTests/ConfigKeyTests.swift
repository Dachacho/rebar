import Testing
@testable import Rebar

private func keyDecodeFailure(_ source: String) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source)
        return nil
    } catch {
        return error
    }
}

@Test func configLoaderDecodesFontWeightAppIconsAndClockDate() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [modules.front_app]
    font_weight = "semibold"
    [modules.workspaces]
    app_icons = "all"
    [modules.clock]
    date = ""
    """)
    #expect(config.modules.frontApp.common.fontWeight == .semibold)
    #expect(config.modules.workspaces.appIcons == .all)
    #expect(config.modules.clock.date == "")

    let legacy = try ConfigLoader.decode("version = 1\n[modules.workspaces]\napp_icons = false\n")
    #expect(legacy.modules.workspaces.appIcons == WorkspacesAppIcons.none)

    for bad in [
        "version = 1\n[modules.clock]\nfont_weight = \"heavy\"\n",
        "version = 1\n[modules.workspaces]\napp_icons = \"some\"\n",
        "version = 1\n[modules.clock]\ndate = 3\n",
    ] {
        let error = try #require(keyDecodeFailure(bad))
        #expect(error.kind == .validation)
    }
    #expect(try ConfigLoader.decode(ConfigSerializer.toTOML(config)) == config)
}
