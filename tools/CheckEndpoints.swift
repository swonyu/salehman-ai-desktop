import Foundation

@main
enum CheckEndpoints {
    static func main() {
        let local = "http://127.0.0.1:11434"
        check(local, enabled: false, expected: false)
        check(local, expected: true)
        check("http://localhost:1024", expected: true)
        check("http://127.0.0.1:65535", expected: true)
        check("http://localhost:8000/v1/chat/completions", expected: true)
        check("http://127.0.0.1:11434/api/generate", expected: true)

        for address in [
            "http://localhost.example.invalid:11434",
            "http://example.invalid:11434",
            "http://guest@localhost:11434",
            "http://localhost:8000/v1?q=1/chat/completions",
            "http://localhost:8000/v1#tab/chat/completions",
            "http://127.0.0.1:11434?/api/generate",
            "http://127.0.0.1:11434#/api/generate",
            "https://localhost:11434",
            "http://localhost",
            "http://localhost:1023",
            "http://localhost:65536"
        ] {
            check(address, expected: false)
        }
    }

    static func check(_ address: String, enabled: Bool = true, expected: Bool) {
        guard let url = URL(string: address) else {
            print("FAIL could not parse sample URL \(address)")
            exit(1)
        }
        let allowed = PublicAccess.permits(url, enabled: enabled)
        let outcome = "models \(enabled ? "on" : "off")  \(address) → \(allowed ? "allow" : "deny")"
        guard allowed == expected else {
            print("FAIL \(outcome)")
            exit(1)
        }
        print("PASS \(outcome)")
    }
}
