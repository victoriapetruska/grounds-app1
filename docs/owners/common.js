// Shared by the owner portal and the admin page.
import { createClient } from "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm";

export const cfg = window.GROUNDS_CONFIG || {};
export const configured = Boolean(cfg.supabaseUrl && cfg.supabaseKey);

// Sample data with no server, for previewing the pages on this Mac only.
export const isDemo = new URLSearchParams(location.search).has("demo")
  && ["localhost", "127.0.0.1"].includes(location.hostname);

export const sb = configured && !isDemo
  ? createClient(cfg.supabaseUrl, cfg.supabaseKey, {
      // "implicit" lets the sign-in link work even when opened on another device.
      auth: { flowType: "implicit", persistSession: true, detectSessionInUrl: true },
    })
  : null;

/** Builds DOM safely: text is always set as text, never parsed as HTML. */
export function el(tag, props = {}, ...children) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (value == null || value === false) continue;
    if (key === "class") node.className = value;
    else if (key === "text") node.textContent = value;
    else if (key === "value") node.value = value ?? "";
    else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
    else if (key in node && typeof value !== "string") node[key] = value;
    else node.setAttribute(key, value === true ? "" : value);
  }
  for (const child of children.flat()) {
    if (child == null || child === false) continue;
    node.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return node;
}

export function show(view) {
  document.querySelectorAll("[data-view]").forEach((v) => { v.hidden = v.dataset.view !== view; });
}

export function must({ data, error }) {
  if (error) throw error;
  return data;
}

/** Plain-English versions of database errors. */
export function friendly(error) {
  const m = String(error?.message || error || "");
  const rules = [
    [/at most 3 active offers/i, "You can have up to 3 live offers at once. Pause or delete one first."],
    [/shop_claims_one_open/i, "You've already claimed this shop."],
    [/shop_claims_one_approved/i, "This shop already has an approved owner."],
    [/website_check/i, "Website must be a full address starting with https://"],
    [/instagram_check/i, "Instagram handle: letters, numbers, dots and underscores only (no @)."],
    [/specialties_check/i, "Up to 8 specialties."],
    [/description_check/i, "Description: up to 600 characters."],
    [/promotions_check|ends_at/i, "Check the dates: an offer must end after it starts, and can run up to 180 days."],
    [/title_check/i, "Offer title: 3 to 60 characters."],
    [/details_check/i, "Offer details: up to 300 characters."],
    [/full_name_check/i, "Please enter your name."],
    [/row-level security|permission denied/i, "You don't have permission to do that. Is your claim approved yet?"],
    [/rate limit|too many/i, "Too many attempts. Please wait a minute and try again."],
    [/Failed to fetch|NetworkError/i, "Couldn't reach Grounds. Check your connection and try again."],
  ];
  for (const [re, text] of rules) if (re.test(m)) return text;
  return m || "Something went wrong. Please try again.";
}

/** Disables a button while work runs, and shows errors in `msg`. */
export async function busy(button, msg, work) {
  const label = button.textContent;
  button.disabled = true;
  button.textContent = "Working…";
  if (msg) { msg.textContent = ""; msg.className = "msg"; }
  try {
    await work();
  } catch (e) {
    if (msg) { msg.textContent = friendly(e); msg.className = "msg error"; }
    else alert(friendly(e));
  } finally {
    button.disabled = false;
    button.textContent = label;
  }
}

export function flash(msg, text) {
  msg.textContent = text;
  msg.className = "msg ok";
  setTimeout(() => { if (msg.textContent === text) msg.textContent = ""; }, 3000);
}

export function mapsLink(placeId, name = "") {
  return `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(name || "coffee")}&query_place_id=${encodeURIComponent(placeId)}`;
}

export function fmtDate(iso) {
  return new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" });
}

export function offerStatus(o, now = new Date()) {
  if (!o.is_active) return ["Paused", "muted"];
  if (new Date(o.starts_at) > now) return ["Scheduled", "pending"];
  if (new Date(o.ends_at) < now) return ["Ended", "muted"];
  return ["Live", "approved"];
}

/** Sign-in form shared by both pages: emails a one-time sign-in link. */
export function wireSignIn(form, onSent) {
  const msg = form.querySelector(".msg");
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const email = form.email.value.trim();
    busy(form.querySelector("button"), msg, async () => {
      must(await sb.auth.signInWithOtp({
        email,
        options: { emailRedirectTo: location.origin + location.pathname, shouldCreateUser: true },
      }));
      onSent(email);
    });
  });
}
