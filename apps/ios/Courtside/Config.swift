import Foundation

/// Environment configuration.
///
/// DEBUG builds talk to the local Supabase stack — those are the CLI's
/// standard demo credentials, identical for everyone running
/// `supabase start`, so they are safe to commit.
///
/// RELEASE builds read the cloud project from Info.plist, which is fed
/// by `Config/Production.xcconfig` (gitignored — copy the template at
/// `Config/Production.xcconfig.example` and fill in your values).
/// The anon key is a publishable client key protected by RLS, not a
/// secret — but it stays out of git so the repo carries no project
/// identifiers at all.
enum Config {
    #if DEBUG
    static let supabaseURL = URL(string: "http://127.0.0.1:54321")!
    static let supabaseAnonKey =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
    #else
    static let supabaseURL: URL = {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
              let url = URL(string: raw.hasPrefix("http") ? raw : "https://\(raw)"),
              url.host != nil
        else {
            fatalError("SUPABASE_URL missing — fill in Config/Production.xcconfig")
        }
        return url
    }()

    static let supabaseAnonKey: String = {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String,
              !key.isEmpty
        else {
            fatalError("SUPABASE_ANON_KEY missing — fill in Config/Production.xcconfig")
        }
        return key
    }()
    #endif
}
