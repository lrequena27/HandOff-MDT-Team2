import Foundation

/// Connect the app to your Supabase project here.
///
/// Leave both values empty to run in demo mode (sample data, nothing to set up).
/// Find them in Supabase → Project Settings → API:
///   • Project URL      → supabaseURL
///   • anon public key  → supabaseAnonKey   (safe to ship in an app; the database rules protect the data)
enum Config {
    static let supabaseURL = "https://ygmpnzdlsduabrstqbwy.supabase.co"
    static let supabaseAnonKey = "sb_publishable_DOIDn6epvVLcI58LKgPz-g_btOq3LUM"

    @MainActor
    static func makeBackend() -> Backend {
        if let url = URL(string: supabaseURL), !supabaseURL.isEmpty, !supabaseAnonKey.isEmpty {
            return SupabaseBackend(url: url, anonKey: supabaseAnonKey)
        }
        return DemoBackend()
    }
}
