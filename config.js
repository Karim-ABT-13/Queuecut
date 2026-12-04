// QueueCut configuration
// 1. Create a Supabase project: https://supabase.com/dashboard
// 2. Run supabase/migrations/001_queuecut.sql in the SQL Editor
// 3. Enable Realtime for table "tickets" (Database → Replication)
// 4. Paste your Project URL and anon/public key below
// NEVER put service_role keys here.

window.QUEUECUT_CONFIG = {
  supabaseUrl: "https://YOUR-PROJECT.supabase.co",
  supabaseAnonKey: "YOUR_SUPABASE_ANON_OR_PUBLISHABLE_KEY"
};
