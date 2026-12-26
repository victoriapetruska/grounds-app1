// Sample data for previewing the portal on this Mac (?demo, localhost only).
const now = Date.now(), d = 864e5;
const iso = (t) => new Date(t).toISOString();
const state = {
  user: { id: "demo-owner", email: "sam@kioskcoffee.com" },
  owner: { id: "demo-owner", full_name: "Sam Rivera", phone: "555-0142", email: "sam@kioskcoffee.com" },
  claims: [
    { id: "c1", owner_id: "demo-owner", place_id: "ChIJdemoKiosk", shop_name: "Kiosk Coffee", shop_address: "12 Elm St, Portland, OR", role: "owner", note: "", status: "approved", review_note: "", created_at: iso(now - 9 * d) },
    { id: "c2", owner_id: "demo-owner", place_id: "ChIJdemoKiosk2", shop_name: "Kiosk Coffee Eastside", shop_address: "880 Burnside Ave, Portland, OR", role: "owner", note: "", status: "pending", review_note: "", created_at: iso(now - 1 * d) },
  ],
  profiles: { ChIJdemoKiosk: { place_id: "ChIJdemoKiosk", description: "A tiny walk-up window roasting in small batches every Monday. Grab a pour-over and a cardamom bun.", specialties: ["pour-over", "oat milk", "cardamom buns"], website: "https://kioskcoffee.example", instagram: "kioskcoffee" } },
  offers: [
    { id: "o1", place_id: "ChIJdemoKiosk", title: "10% off any latte", details: "Weekdays before 10am. One per person.", starts_at: iso(now - 2 * d), ends_at: iso(now + 12 * d), is_active: true },
    { id: "o2", place_id: "ChIJdemoKiosk", title: "Free cookie with a pour-over", details: "", starts_at: iso(now + 5 * d), ends_at: iso(now + 20 * d), is_active: true },
  ],
  pendingAdmin: [
    { id: "c9", place_id: "ChIJdemoBlue", shop_name: "Blue Door Roasters", shop_address: "4 Harbor Rd, Seattle, WA", role: "manager", note: "Ask for Priya at the counter.", status: "pending", review_note: "", created_at: iso(now - 3600e3), owners: { full_name: "Priya Shah", phone: "555-0199", email: "priya@bluedoor.example" } },
  ],
};
const wait = () => new Promise((r) => setTimeout(r, 150));
let n = 10;

export const ownerApi = {
  async user() { return state.user; },
  async owner() { return state.owner; },
  async createOwner(row) { state.owner = { ...row }; },
  async claims() { return state.claims; },
  async fileClaim(row) { await wait(); state.claims.unshift({ id: "c" + n++, status: "pending", review_note: "", created_at: iso(Date.now()), ...row }); },
  async withdrawClaim(id) { state.claims = state.claims.filter((c) => c.id !== id); },
  async profile(pid) { return state.profiles[pid] || null; },
  async saveProfile(row) { await wait(); state.profiles[row.place_id] = row; },
  async offers(pid) { return state.offers.filter((o) => o.place_id === pid); },
  async addOffer(row) {
    await wait();
    const live = state.offers.filter((o) => o.place_id === row.place_id && o.is_active && new Date(o.ends_at) > new Date()).length;
    if (live >= 3) throw new Error("A shop can have at most 3 active offers");
    state.offers.unshift({ id: "o" + n++, is_active: true, ...row });
  },
  async setOfferActive(id, on) { state.offers.find((o) => o.id === id).is_active = on; },
  async deleteOffer(id) { state.offers = state.offers.filter((o) => o.id !== id); },
  async signOut() {},
};

export const adminApi = {
  async user() { return { id: "demo-admin", email: "you@joingrounds.app" }; },
  async isAdmin() { return true; },
  async claims() { return [...state.pendingAdmin, ...state.claims.map((c) => ({ ...c, owners: state.owner }))]; },
  async review(id, status, note) {
    const c = state.pendingAdmin.find((x) => x.id === id) || state.claims.find((x) => x.id === id);
    Object.assign(c, { status, review_note: note, reviewed_at: iso(Date.now()) });
  },
  async liveOffers() { return state.offers.map((o) => ({ ...o, shop_name: "Kiosk Coffee" })); },
  async switchOff(id) { state.offers.find((o) => o.id === id).is_active = false; },
  async signOut() {},
};

export function suggest(q) {
  return [
    { placeId: "ChIJdemoA", name: `${q[0].toUpperCase()}${q.slice(1)} Coffee`, address: "221 Main St, Portland, OR" },
    { placeId: "ChIJdemoB", name: `${q[0].toUpperCase()}${q.slice(1)} Roasters`, address: "9 Alder Ave, Portland, OR" },
  ];
}
