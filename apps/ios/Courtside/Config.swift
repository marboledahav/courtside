import Foundation

/// Environment configuration.
/// The local values are the Supabase CLI's standard demo credentials —
/// identical for everyone running `supabase start`, safe to commit.
/// Production values will come from a gitignored xcconfig at TestFlight time.
enum Config {
    static let supabaseURL = URL(string: "http://127.0.0.1:54321")!
    static let supabaseAnonKey =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
}
