// Public client config for the landing page.
//
// The anon key is a publishable key guarded by RLS — the waitlist table
// has no read policy, so the only thing a visitor can do with it is
// call join_waitlist. Still: never put the service_role key here.
//
// Fill these in from Supabase → Project Settings → API. Until then the
// form tells visitors the waitlist isn't connected instead of failing
// silently.
window.PLAYZEN_CONFIG = {
  supabaseUrl: '',
  supabaseAnonKey: ''
};
