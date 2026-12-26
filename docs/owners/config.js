// Settings for the shop owner portal. Every value here is PUBLIC by design and
// safe to publish: the Supabase key below can only do what the database's
// security rules allow (see supabase/schema.sql). Never put a "secret" or
// "service_role" key here.
window.GROUNDS_CONFIG = {
  // Supabase › Project Settings › API (or Data API): Project URL
  supabaseUrl: "https://ksofbxcuzukewltlzers.supabase.co",
  // Supabase › Project Settings › API Keys: the publishable key (sb_publishable_…)
  // or, on older projects, the "anon public" key
  supabaseKey: "sb_publishable_WXr6sPMTjeqfMhHBeii2Ow_rdCSmBp4",
  // Optional. A Google Maps key for the website only, restricted to
  // https://joingrounds.app/* (Maps JavaScript API + Places API (New)).
  // Without it, owners enter their shop's Google place ID by hand.
  googleMapsKey: ""
};
