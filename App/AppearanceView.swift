import SwiftUI

@MainActor
struct AppearanceView: View {
    @Binding var look: Appearance

    private var colour: Binding<Color> {
        Binding(
            get: { Color(chartHex: look.customColour ?? Appearance.Theme.custom.seed) },
            set: { picked in
                var r: CGFloat = 0
                var g: CGFloat = 0
                var b: CGFloat = 0
                var a: CGFloat = 0
                UIColor(picked).getRed(&r, green: &g, blue: &b, alpha: &a)
                look.customColour = RGB(r: r, g: g, b: b).hex
                look.theme = .custom
            })
    }

    var body: some View {
        Form {
            Section("Preview") { AppearancePreview(look: look).listRowInsets(EdgeInsets()) }
            Section("Colour") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 14) {
                    ForEach(Appearance.Theme.allCases.filter { $0 != .custom }, id: \.self) { theme in
                        swatch(theme)
                    }
                }.padding(.vertical, 6)
                ColorPicker("Choose my own colour", selection: colour, supportsOpacity: false)
                Text("Lighter and darker shades are worked out for you, so words stay easy to read.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Lettering") {
                Picker("Text", selection: $look.text) {
                    ForEach(Appearance.TextFont.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Headings", selection: $look.headings) {
                    ForEach(Appearance.HeadingFont.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                VStack(alignment: .leading) {
                    Text("Text size \(Int((look.size * 100).rounded()))%")
                    Slider(value: $look.size, in: Appearance.sizes, step: 0.05) {
                        Text("Text size")
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller")
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger")
                    }
                }
            }
            Section("Light or dark") {
                Picker("Light or dark", selection: $look.mode) {
                    ForEach(Appearance.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Section {
                Button("Back to the original look") { look = Appearance() }.disabled(look == Appearance())
            } footer: {
                Text("Go back and tap Save to use your changes everywhere.")
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Colours & fonts").navigationBarTitleDisplayMode(.inline)
    }

    private func swatch(_ theme: Appearance.Theme) -> some View {
        let palette = Appearance(theme: theme).palette
        let chosen = look.theme == theme
        return Button {
            look.theme = theme
        } label: {
            VStack(spacing: 5) {
                Circle().fill(Color(chartHex: palette.soft))
                    .overlay(Circle().inset(by: 9).fill(Color(chartHex: palette.strong)))
                    .overlay { if chosen { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white) } }
                    .frame(width: 46, height: 46)
                Text(theme.rawValue).font(.caption)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Drawn with the choices on this page, before they are saved.
@MainActor
private struct AppearancePreview: View {
    let look: Appearance
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { look.mode == .dark || (look.mode == .automatic && scheme == .dark) }
    var body: some View {
        let palette = look.palette
        let ink = Color(chartHex: dark ? palette.inkDark : palette.ink)
        VStack(alignment: .leading, spacing: 10) {
            Text("Rose cardigan")
                .font(
                    look.headings == .script
                        ? .custom("Ballet28pt-Regular", size: 30 * look.size, relativeTo: .title2)
                        : .faun(28, bold: true, relativeTo: .title2, in: look)
                ).padding(.horizontal, look.headings == .script ? 8 : 0).padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 8) {
                Text("Row 3 of 8 · Repeat 2 of 9").font(.faun(21, bold: true, relativeTo: .headline, in: look))
                Text("Knit 2, purl 2 to the end of the round.").font(.faun(18, bold: false, relativeTo: .subheadline, in: look))
                ProgressView(value: 0.35).tint(Color(chartHex: dark ? palette.strongDark : palette.strong))
                Text("Next row").font(.faun(20, bold: true, relativeTo: .body, in: look))
                    .foregroundStyle(Color(chartHex: palette.onSoft)).frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color(chartHex: palette.soft), in: RoundedRectangle(cornerRadius: 16))
            }.padding(14).background(Color(chartHex: dark ? palette.cardDark : palette.card), in: RoundedRectangle(cornerRadius: 18))
        }.padding(14).foregroundStyle(ink).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(chartHex: dark ? palette.pageDark : palette.page))
            .accessibilityElement(children: .combine)
    }
}
