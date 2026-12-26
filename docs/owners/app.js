// Grounds for Shops: owner portal.
import {
  sb, configured, isDemo, el, show, must, busy, flash, friendly,
  mapsLink, fmtDate, offerStatus, wireSignIn,
} from "./common.js";
import { hasSearch, suggest, endSession } from "./places.js";

// ── Data access (the real database, or sample data in demo mode) ───────────
const real = {
  async user() { return (await sb.auth.getSession()).data.session?.user ?? null; },
  async owner(uid) { return must(await sb.from("owners").select("*").eq("id", uid).maybeSingle()); },
  async createOwner(row) { must(await sb.from("owners").insert(row)); },
  async claims() { return must(await sb.from("shop_claims").select("*").order("created_at", { ascending: false })); },
  async fileClaim(row) { must(await sb.from("shop_claims").insert(row)); },
  async withdrawClaim(id) { must(await sb.from("shop_claims").delete().eq("id", id)); },
  async profile(placeId) { return must(await sb.from("shop_profiles").select("*").eq("place_id", placeId).maybeSingle()); },
  async saveProfile(row) { must(await sb.from("shop_profiles").upsert(row)); },
  async offers(placeId) { return must(await sb.from("promotions").select("*").eq("place_id", placeId).order("starts_at", { ascending: false })); },
  async addOffer(row) { must(await sb.from("promotions").insert(row)); },
  async setOfferActive(id, on) { must(await sb.from("promotions").update({ is_active: on }).eq("id", id)); },
  async deleteOffer(id) { must(await sb.from("promotions").delete().eq("id", id)); },
  async signOut() { await sb.auth.signOut(); },
};
const api = isDemo ? (await import("./demo.js")).ownerApi : real;

let me = null;          // the signed-in auth user
let openShop = null;    // place_id whose editor is open

// ── Routing ─────────────────────────────────────────────────────────────────
async function route() {
  try {
    me = await api.user();
    document.getElementById("account").hidden = !me;
    if (!me) return show("signin");
    document.getElementById("account-email").textContent = me.email || "";
    const owner = await api.owner(me.id);
    if (!owner) return show("onboarding");
    document.getElementById("hello").textContent = `Hi, ${owner.full_name.split(" ")[0]}`;
    show("dashboard");
    await renderClaims();
  } catch (e) {
    show("signin");
    const msg = document.querySelector("#signin-form .msg");
    msg.textContent = friendly(e);
    msg.className = "msg error";
  }
}

// ── Sign in / onboarding ───────────────────────────────────────────────────
wireSignIn(document.getElementById("signin-form"), (email) => {
  document.getElementById("sent-to").textContent = email;
  show("sent");
});
document.getElementById("try-again").addEventListener("click", () => show("signin"));
document.getElementById("sign-out").addEventListener("click", async () => {
  await api.signOut();
  openShop = null;
  route();
});

const ownerForm = document.getElementById("owner-form");
ownerForm.addEventListener("submit", (e) => {
  e.preventDefault();
  busy(ownerForm.querySelector("button"), ownerForm.querySelector(".msg"), async () => {
    await api.createOwner({
      id: me.id,
      full_name: ownerForm.full_name.value.trim(),
      phone: ownerForm.phone.value.trim(),
    });
    await route();
  });
});

// ── Claims list ──────────────────────────────────────────────────────────────
const STATUS_TEXT = { pending: "In review", approved: "Approved", rejected: "Not approved" };

async function renderClaims() {
  const box = document.getElementById("claims");
  const claims = await api.claims();
  box.replaceChildren();
  if (!claims.length) {
    box.append(el("div", { class: "card inset" },
      el("h2", { text: "Claim your first shop" }),
      el("p", { class: "muted", text: "Find your shop below. Once we've confirmed you run it, you can add your story and post offers." })));
  } else {
    box.append(el("div", { class: "card" }, claims.map(claimRow)));
  }
  const approved = claims.filter((c) => c.status === "approved");
  if (!approved.some((c) => c.place_id === openShop)) openShop = approved[0]?.place_id ?? null;
  const shop = approved.find((c) => c.place_id === openShop);
  if (shop) await renderEditor(shop);
  else document.getElementById("editor").replaceChildren();
}

function claimRow(c) {
  const actions = el("div", { class: "actions" });
  if (c.status === "approved") {
    actions.append(el("button", {
      class: "btn small" + (c.place_id === openShop ? " secondary" : ""), type: "button",
      text: c.place_id === openShop ? "Editing" : "Manage",
      onclick: () => { openShop = c.place_id; renderClaims(); },
    }));
  } else if (c.status === "pending") {
    actions.append(el("button", {
      class: "btn small secondary", type: "button", text: "Withdraw",
      onclick: (e) => {
        if (!confirm(`Withdraw your claim for ${c.shop_name}?`)) return;
        busy(e.currentTarget, null, async () => { await api.withdrawClaim(c.id); await renderClaims(); });
      },
    }));
  }
  return el("div", { class: "claim" },
    el("div", {},
      el("h3", {}, c.shop_name, " ", el("span", { class: `chip ${c.status}`, text: STATUS_TEXT[c.status] })),
      el("p", { class: "meta" }, c.shop_address || "", c.shop_address ? " · " : "",
        el("a", { href: mapsLink(c.place_id, c.shop_name), target: "_blank", rel: "noopener", text: "View on Google Maps" })),
      c.status === "pending" && el("p", { class: "note muted", text: `Submitted ${fmtDate(c.created_at)}. We'll email you when it's reviewed.` }),
      c.status === "rejected" && c.review_note && el("p", { class: "note", text: c.review_note })),
    actions);
}

// ── Shop editor: profile + offers ────────────────────────────────────────────
async function renderEditor(shop) {
  const box = document.getElementById("editor");
  const [profile, offers] = await Promise.all([api.profile(shop.place_id), api.offers(shop.place_id)]);
  const p = profile || { description: "", specialties: [], website: "", instagram: "" };

  // Preview of how the shop page looks in the app
  const preview = el("div", { class: "phone-preview" });
  const drawPreview = () => {
    const live = offers.filter((o) => offerStatus(o)[0] === "Live");
    const tags = form.specialties.value.split(",").map((s) => s.trim()).filter(Boolean).slice(0, 8);
    preview.replaceChildren(...[
      el("p", { class: "eyebrow", text: "In the Grounds app" }),
      el("div", { class: "shop", text: shop.shop_name }),
      el("p", { class: "desc", text: form.description.value.trim() || "Your description appears here." }),
      tags.length ? el("div", { class: "tags" }, tags.map((t) => el("span", { text: t }))) : null,
      live.length
        ? live.map((o) => el("div", { class: "app-offer" },
            el("div", { class: "stamp", text: "OFFER" }),
            el("div", {}, el("strong", { text: o.title }), el("span", { text: o.details || `Until ${fmtDate(o.ends_at)}` }))))
        : el("p", { class: "muted small", text: "Live offers appear here." }),
    ].flat().filter(Boolean));
  };

  // Profile form
  const msg = el("p", { class: "msg", role: "status" });
  const form = el("form", { class: "card" },
    el("h2", { text: "Your shop's story" }),
    el("p", { class: "muted small", text: "Shown on your shop page in Grounds, alongside your Google Maps details." }),
    el("label", {}, "Description",
      el("span", { class: "hint", text: "What makes your shop worth the trip? Up to 600 characters." }),
      el("textarea", { name: "description", rows: 4, maxlength: 600, value: p.description, oninput: () => drawPreview() })),
    el("label", {}, "Specialties",
      el("span", { class: "hint", text: "Separated by commas, up to 8. e.g. pour-over, oat milk, house-made pastries" }),
      el("input", { name: "specialties", value: (p.specialties || []).join(", "), oninput: () => drawPreview() })),
    el("div", { class: "row" },
      el("label", {}, "Website", el("input", { name: "website", type: "url", placeholder: "https://", value: p.website })),
      el("label", {}, "Instagram", el("input", { name: "instagram", placeholder: "yourshop (no @)", value: p.instagram }))),
    el("button", { class: "btn", type: "submit", text: "Save" }),
    msg);
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    busy(form.querySelector("button"), msg, async () => {
      const website = form.website.value.trim();
      await api.saveProfile({
        place_id: shop.place_id,
        description: form.description.value.trim(),
        specialties: form.specialties.value.split(",").map((s) => s.trim()).filter(Boolean).slice(0, 8),
        website: website && !/^https?:\/\//i.test(website) ? "https://" + website : website.replace(/^http:\/\//i, "https://"),
        instagram: form.instagram.value.trim().replace(/^@/, ""),
      });
      flash(msg, "Saved");
    });
  });

  box.replaceChildren(
    el("h2", { class: "section-title", text: `Managing ${shop.shop_name}` }),
    el("div", { class: "editor-grid" },
      el("div", {}, form, offersCard(shop, offers)),
      el("div", {}, preview)));
  drawPreview();
}

const day = (d) => d.toISOString().slice(0, 10);
const localDate = (iso) => { const d = new Date(iso); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return day(d); };

function offersCard(shop, offers) {
  const list = el("div", {});
  if (!offers.length) list.append(el("p", { class: "muted small", text: "No offers yet." }));
  for (const o of offers) {
    const [label, tone] = offerStatus(o);
    list.append(el("div", { class: "offer" },
      el("div", { class: "top" },
        el("strong", { text: o.title }),
        el("span", { class: `chip ${tone}`, text: label })),
      o.details && el("p", { text: o.details }),
      el("p", { class: "muted", text: `${fmtDate(o.starts_at)} to ${fmtDate(o.ends_at)}` }),
      label !== "Ended" && el("div", { class: "actions", style: "margin-top:8px" },
        el("button", {
          class: "btn small secondary", type: "button", text: o.is_active ? "Pause" : "Resume",
          onclick: (e) => busy(e.currentTarget, null, async () => { await api.setOfferActive(o.id, !o.is_active); await renderClaims(); }),
        }),
        el("button", {
          class: "link", type: "button", text: "Delete",
          onclick: (e) => {
            if (!confirm(`Delete "${o.title}"?`)) return;
            busy(e.currentTarget, null, async () => { await api.deleteOffer(o.id); await renderClaims(); });
          },
        }))));
  }

  const today = new Date();
  const twoWeeks = new Date(Date.now() + 14 * 864e5);
  const msg = el("p", { class: "msg", role: "status" });
  const form = el("form", { class: "card inset", style: "margin:18px 0 0" },
    el("h3", { text: "New offer" }),
    el("label", {}, "Title",
      el("span", { class: "hint", text: "Short and specific. e.g. \"10% off any latte\" or \"Free cookie with a pour-over\"" }),
      el("input", { name: "title", required: true, minlength: 3, maxlength: 60 })),
    el("label", {}, "Details", el("span", { class: "hint", text: "Optional. Terms, times, limits." }),
      el("input", { name: "details", maxlength: 300, placeholder: "e.g. Weekdays before 10am. One per person." })),
    el("div", { class: "row" },
      el("label", {}, "Starts", el("input", { name: "starts", type: "date", required: true, value: day(today) })),
      el("label", {}, "Ends", el("input", { name: "ends", type: "date", required: true, value: day(twoWeeks) }))),
    el("button", { class: "btn", type: "submit", text: "Post offer" }),
    msg);
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const starts = new Date(form.starts.value + "T00:00:00");
    const ends = new Date(form.ends.value + "T23:59:59");
    if (ends <= starts) { msg.textContent = "The end date must be on or after the start date."; msg.className = "msg error"; return; }
    if (ends < new Date()) { msg.textContent = "That offer would already be over. Pick a later end date."; msg.className = "msg error"; return; }
    busy(form.querySelector("button"), msg, async () => {
      await api.addOffer({
        place_id: shop.place_id,
        title: form.title.value.trim(),
        details: form.details.value.trim(),
        starts_at: starts.toISOString(),
        ends_at: ends.toISOString(),
      });
      await renderClaims();
    });
  });

  return el("div", { class: "card" },
    el("h2", { text: "Offers" }),
    el("p", { class: "muted small", text: "Up to 3 live at a time, each running up to 180 days. Customers show the offer at the counter." }),
    list, form);
}

// ── Claim a shop ─────────────────────────────────────────────────────────────
const claimForm = document.getElementById("claim-form");
const search = document.getElementById("shop-search");
const results = document.getElementById("shop-results");
const picked = document.getElementById("picked");
let chosen = null;

if (!hasSearch() && !isDemo) {
  document.getElementById("search-mode").hidden = true;
  document.getElementById("manual-mode").hidden = false;
}

function pick(shop) {
  chosen = shop;
  endSession();
  results.hidden = true;
  search.setAttribute("aria-expanded", "false");
  document.getElementById("search-mode").hidden = true;
  picked.hidden = false;
  picked.replaceChildren(
    el("div", {}, el("strong", { text: shop.name }), el("div", { class: "small muted", text: shop.address })),
    el("button", { class: "link", type: "button", text: "Change", onclick: unpick }));
}
function unpick() {
  chosen = null;
  picked.hidden = true;
  document.getElementById("search-mode").hidden = false;
  search.value = "";
  search.focus();
}

let timer, seq = 0;
search.addEventListener("input", () => {
  clearTimeout(timer);
  const q = search.value.trim();
  if (q.length < 3) { results.hidden = true; return; }
  timer = setTimeout(async () => {
    const mine = ++seq;
    try {
      const found = isDemo ? (await import("./demo.js")).suggest(q) : await suggest(q);
      if (mine !== seq) return;
      results.replaceChildren(...(found.length ? found : [null]).map((s) => s
        ? el("li", { role: "option", onclick: () => pick(s) }, s.name, el("span", { class: "addr", text: s.address }))
        : el("li", { class: "muted", text: "No coffee shops found. Try adding the city." })));
      results.hidden = false;
      document.getElementById("powered").hidden = false;
      search.setAttribute("aria-expanded", "true");
    } catch (e) {
      const msg = claimForm.querySelector(".msg");
      msg.textContent = friendly(e);
      msg.className = "msg error";
    }
  }, 250);
});

claimForm.addEventListener("submit", (e) => {
  e.preventDefault();
  const msg = claimForm.querySelector(".msg");
  const manual = !document.getElementById("manual-mode").hidden;
  const shop = manual
    ? { placeId: claimForm.place_id.value.trim(), name: claimForm.shop_name.value.trim(), address: claimForm.shop_address.value.trim() }
    : chosen;
  if (!shop || !shop.placeId || !shop.name) {
    msg.textContent = manual ? "Enter the shop's name and Google place ID." : "Search for your shop and pick it from the list.";
    msg.className = "msg error";
    return;
  }
  busy(claimForm.querySelector("button"), msg, async () => {
    await api.fileClaim({
      owner_id: me.id,
      place_id: shop.placeId,
      shop_name: shop.name,
      shop_address: shop.address,
      role: claimForm.role.value,
      note: claimForm.note.value.trim(),
    });
    claimForm.reset();
    if (!manual) unpick();
    await renderClaims();
    flash(msg, "Claim submitted. We'll email you once it's reviewed.");
  });
});

// ── Start ────────────────────────────────────────────────────────────────────
if (isDemo) document.body.prepend(el("div", { class: "demo-banner", text: "Preview with sample data. Nothing is saved." }));
if (!configured && !isDemo) show("setup");
else {
  if (sb) sb.auth.onAuthStateChange((event) => {
    // Coming back from the emailed link, or signing out in another tab.
    if (event === "SIGNED_OUT" || (event === "SIGNED_IN" && !me)) route();
  });
  route();
}
