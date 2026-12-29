import InputMethodKit

MainActor.assumeIsolated {
    if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--convert" {
        let session = Session(history: History())
        for ch in CommandLine.arguments[2] { session.insert(String(ch)) }
        print(session.reading)
        session.cycle()
        print(session.current?.candidates.joined(separator: " / ") ?? "")
    } else {
        let app = NSApplication.shared
        let bundle = Bundle.main
        guard let name = bundle.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
              let server = IMKServer(name: name, bundleIdentifier: bundle.bundleIdentifier) else {
            fatalError("Launch TanuIME.app or use --convert <romaji>")
        }
        withExtendedLifetime(server) { app.run() }
    }
}
