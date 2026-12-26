// Shop search using Google Places autocomplete (Maps JavaScript API).
// Only the chosen place's ID, name and address are kept, on the claim.
import { cfg } from "./common.js";

let loading;
function loadMaps() {
  if (window.google?.maps?.importLibrary) return Promise.resolve();
  loading ??= new Promise((resolve, reject) => {
    window.__groundsMapsReady = resolve;
    const s = document.createElement("script");
    s.src = "https://maps.googleapis.com/maps/api/js?key=" + encodeURIComponent(cfg.googleMapsKey)
      + "&v=weekly&loading=async&callback=__groundsMapsReady";
    s.async = true;
    s.onerror = () => reject(new Error("Couldn't load Google Maps"));
    document.head.append(s);
  });
  return loading;
}

export const hasSearch = () => Boolean(cfg.googleMapsKey);

let token;
/** Returns [{ placeId, name, address }] for what the person typed. */
export async function suggest(input) {
  await loadMaps();
  const { AutocompleteSuggestion, AutocompleteSessionToken } = await google.maps.importLibrary("places");
  token ??= new AutocompleteSessionToken();
  const { suggestions } = await AutocompleteSuggestion.fetchAutocompleteSuggestions({
    input,
    sessionToken: token,
    includedPrimaryTypes: ["cafe", "coffee_shop", "bakery"],
  });
  return suggestions
    .map((s) => s.placePrediction)
    .filter(Boolean)
    .map((p) => ({ placeId: p.placeId, name: p.mainText?.text || p.text.text, address: p.secondaryText?.text || "" }));
}

/** Call after a shop is picked so the next search starts a new billing session. */
export function endSession() { token = undefined; }
