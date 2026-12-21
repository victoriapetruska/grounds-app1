import SwiftUI

/// Required attribution wherever Google Maps Platform content (ratings, photos,
/// reviews, hours) is shown off a Google map. Google's policy: the "Google Maps"
/// logo, or when space is limited the exact text "Google Maps" — not translated,
/// not restyled, on one line, regular weight, 12–16pt, in white, #1F1F1F or #5E5E5E
/// with at least 4.5:1 contrast. #5E5E5E on the parchment background is about 5.5:1.
/// https://developers.google.com/maps/documentation/places/web-service/policies
struct GoogleMapsAttribution: View {
    /// Use on dark backgrounds (e.g. the full-screen photo viewer).
    var onDark = false

    var body: some View {
        Text(verbatim: "Google Maps")
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(onDark ? Color.white : Color(red: 0x5E / 255, green: 0x5E / 255, blue: 0x5E / 255))
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel(Text(verbatim: "Google Maps"))
    }
}
