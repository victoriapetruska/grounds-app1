// Grounds admin: review shop claims and switch off offers.
import { sb, configured, isDemo, el, show, must, busy, friendly, mapsLink, fmtDate, offerStatus, wireSignIn } from "./common.js";

const real = {
  async user() { return (await sb.auth.getSession()).data.session?.user ?? null; },
  async isAdmin() { return must(await sb.rpc("is_admin")) === true; },
  async claims() {
    return must(await sb.from("shop_claims")
      .select("*, owners(full_name, phone, email)")
      .order("created_at", { ascending: false }).limit(200));
  },
  async review(id, status, note) { must(await sb.from("shop_claims").update({ status, review_note: note }).eq("id", id)); },
  async liveOffers() {
    const offers = must(await sb.from("promotions").select("*")
      .eq("is_active", true).gt("ends_at", new Date().toISOString()).order("starts_at"));
    const claims = must(await sb.from("shop_claims").select("place_id, shop_name").eq("status", "approved"));
    const names = Object.fromEntries(claims.map((c) => [c.place_id, c.shop_name]));
    return offers.map((o) => ({ ...o, shop_name: names[o.place_id] || o.place_id }));
  },
  async switchOff(id) { must(await sb.from("promotions").update({ is_active: false }).eq("id", id)); },
  async signOut() { await sb.auth.signOut(); },
};
const api = isDemo ? (await import("./demo.js")).adminApi : real;

async function route() {
  try {
    const user = await api.user();
    document.getElementById("account").hidden = !user;
    if (!user) return show("signin");
    document.getElementById("account-email").textContent = user.email || "";
    if (!(await api.isAdmin())) return show("denied");
    show("dashboard");
    await render();
  } catch (e) {
    show("signin");
    const msg = document.querySelector("#signin-form .msg");
    msg.textContent = friendly(e);
    msg.className = "msg error";
  }
}

async function render() {
  const [claims, offers] = await Promise.all([api.claims(), api.liveOffers()]);
  const pending = claims.filter((c) => c.status === "pending");
  const reviewed = claims.filter((c) => c.status !== "pending");

  document.getElementById("pending").replaceChildren(pending.length
    ? el("div", { class: "card" }, pending.map(pendingRow))
    : el("p", { class: "muted", text: "No claims waiting. 🎉" }));

  document.getElementById("offers").replaceChildren(offers.length
    ? el("div", { class: "card" }, offers.map((o) => el("div", { class: "claim" },
        el("div", {},
          el("h3", {}, o.title, " ", el("span", { class: `chip ${offerStatus(o)[1]}`, text: offerStatus(o)[0] })),
          el("p", { class: "meta", text: `${o.shop_name} · ${fmtDate(o.starts_at)} to ${fmtDate(o.ends_at)}` }),
          o.details && el("p", { class: "note", text: o.details })),
        el("button", {
          class: "btn small secondary", type: "button", text: "Switch off",
          onclick: (e) => {
            if (!confirm(`Switch off "${o.title}"? The owner can see it was paused.`)) return;
            busy(e.currentTarget, null, async () => { await api.switchOff(o.id); await render(); });
          },
        }))))
    : el("p", { class: "muted", text: "No live offers." }));

  document.getElementById("reviewed").replaceChildren(reviewed.length
    ? el("div", { class: "card" }, reviewed.map((c) => el("div", { class: "claim" },
        el("div", {},
          el("h3", {}, c.shop_name, " ", el("span", { class: `chip ${c.status}`, text: c.status[0].toUpperCase() + c.status.slice(1) })),
          el("p", { class: "meta", text: `${c.owners?.full_name || ""} · ${c.owners?.email || ""}${c.reviewed_at ? " · " + fmtDate(c.reviewed_at) : ""}` }),
          c.review_note && el("p", { class: "note muted", text: c.review_note })),
        c.status === "approved" && el("button", {
          class: "btn small secondary", type: "button", text: "Revoke",
          onclick: (e) => decide(e.currentTarget, c, "rejected", "Revoke this owner's access? Their offers stop showing in the app."),
        }))))
    : el("p", { class: "muted", text: "Nothing yet." }));
}

function pendingRow(c) {
  const o = c.owners || {};
  return el("div", { class: "claim" },
    el("div", {},
      el("h3", {}, c.shop_name),
      el("p", { class: "meta" }, c.shop_address, " · ",
        el("a", { href: mapsLink(c.place_id, c.shop_name), target: "_blank", rel: "noopener", text: "Open in Google Maps (find the phone number)" })),
      el("p", { class: "note" },
        el("strong", { text: o.full_name || "Unknown" }), ` (${c.role}) · `,
        el("a", { href: `mailto:${o.email || ""}`, text: o.email || "no email" }),
        o.phone ? ` · ${o.phone}` : ""),
      c.note && el("p", { class: "note muted", text: `“${c.note}”` }),
      el("p", { class: "note muted", text: `Submitted ${fmtDate(c.created_at)}` })),
    el("div", { class: "actions" },
      el("button", { class: "btn small", type: "button", text: "Approve",
        onclick: (e) => decide(e.currentTarget, c, "approved", `Approve ${o.full_name || "this person"} for ${c.shop_name}?`) }),
      el("button", { class: "btn small secondary", type: "button", text: "Reject",
        onclick: (e) => decide(e.currentTarget, c, "rejected") })));
}

function decide(button, claim, status, question) {
  let note = "";
  if (status === "rejected") {
    const answer = prompt(question ? `${question}\n\nReason the owner will see:` : "Reason the owner will see (e.g. We couldn't confirm you work at this shop):", "We couldn't confirm you run this shop. Reply to our email if this is a mistake.");
    if (answer === null) return;
    note = answer.trim();
  } else if (!confirm(question)) return;
  busy(button, null, async () => { await api.review(claim.id, status, note); await render(); });
}

wireSignIn(document.getElementById("signin-form"), (email) => {
  document.getElementById("sent-to").textContent = email;
  show("sent");
});
document.getElementById("sign-out").addEventListener("click", async () => { await api.signOut(); route(); });

if (isDemo) document.body.prepend(el("div", { class: "demo-banner", text: "Preview with sample data. Nothing is saved." }));
if (!configured && !isDemo) show("setup");
else {
  if (sb) sb.auth.onAuthStateChange((event) => { if (event === "SIGNED_OUT" || event === "SIGNED_IN") route(); });
  route();
}
