import InputMethodKit

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if args.count >= 3, args[1] == "--convert" {
        let session = Session(history: History())
        if args.count == 5, args[3] == "--config" {
            do {
                session.config = try Configuration(file: URL(fileURLWithPath: args[4]))
            } catch let error as DictionaryImport.Failure {
                FileHandle.standardError.write(Data((error.message + "\n").utf8))
                exit(1)
            } catch {
                FileHandle.standardError.write(Data("設定を読み込めませんでした。\n".utf8))
                exit(1)
            }
        } else if args.count != 3 {
            exit(2)
        }
        for ch in args[2] {
            let key = String(ch)
            if let symbol = session.config.symbols[key] {
                session.insert(symbol, literal: true)
            } else {
                session.insert(key)
            }
        }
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
        // Load dictionaries before the first key event.
        if Settings.shared.failed { NSSound.beep() }
        withExtendedLifetime(server) { app.run() }
    }
}
