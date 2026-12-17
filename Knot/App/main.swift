import AppKit

// 命令行 `knot`：带命令参数时不开界面，做完就退出（见 KnotCLI）
let cliArgs = Array(CommandLine.arguments.dropFirst())
if KnotCLI.isCLI(cliArgs, env: ProcessInfo.processInfo.environment) {
    Task.detached {
        let code = await KnotCLI.main(cliArgs)
        exit(code)
    }
    dispatchMain()
}

// 改名前的设置、数据要在 AppDelegate 读设置之前搬好
LegacyMigration.run()

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
