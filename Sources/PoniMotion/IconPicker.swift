import SwiftUI

/// Searchable SF Symbols library; a click adds the icon as a vector layer (recolourable, gradients, 3D).
struct IconPicker: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ikon").font(.system(size: 18, weight: .semibold, design: .serif))
                Spacer()
                Button(tr("Tutup")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField(tr("Cari ikon (bahasa Inggris, mis. heart, car, chart)"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(sections, id: \.0) { title, names in
                        Text(tr(title)).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
                            ForEach(names, id: \.self) { n in
                                Button { editor.addIcon(n); dismiss() } label: {
                                    Image(systemName: n).font(.system(size: 22)).frame(width: 52, height: 52)
                                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain).help(n)
                            }
                        }
                    }
                    if sections.isEmpty { Text("Tidak ketemu. Coba kata lain dalam bahasa Inggris.").foregroundStyle(.secondary) }
                }
            }
        }
        .padding(18)
        .frame(width: 560, height: 520)
    }

    /// Catalogue filtered by the query; an exact SF Symbol name outside the catalogue still shows.
    private var sections: [(String, [String])] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return IconCatalog.sections }
        var out = IconCatalog.sections.map { ($0.0, $0.1.filter { $0.contains(q) }) }.filter { !$0.1.isEmpty }
        if !IconCatalog.sections.contains(where: { $0.1.contains(q) }), NSImage(systemSymbolName: q, accessibilityDescription: nil) != nil {
            out.insert(("Hasil", [q]), at: 0)
        }
        return out
    }
}

enum IconCatalog {
    static let sections: [(String, [String])] = [
        ("Umum", ["star.fill", "heart.fill", "bolt.fill", "flame.fill", "sparkles", "crown.fill", "trophy.fill", "gift.fill", "bell.fill",
                  "bookmark.fill", "tag.fill", "flag.fill", "pin.fill", "lightbulb.fill", "checkmark.seal.fill", "hand.thumbsup.fill",
                  "hand.wave.fill", "eye.fill", "magnifyingglass", "gearshape.fill", "lock.fill", "key.fill", "music.note", "camera.fill"]),
        ("Orang", ["person.fill", "person.2.fill", "person.3.fill", "figure.walk", "figure.run", "figure.wave", "figure.child",
                   "figure.stand", "person.crop.circle.fill", "brain.head.profile", "hands.clap.fill", "figure.2.and.child.holdinghands"]),
        ("Alam & Cuaca", ["sun.max.fill", "moon.fill", "cloud.fill", "cloud.rain.fill", "cloud.bolt.rain.fill", "snowflake", "wind",
                          "tornado", "hurricane", "drop.fill", "water.waves", "leaf.fill", "tree.fill", "mountain.2.fill",
                          "globe.asia.australia.fill", "globe.americas.fill", "thermometer.sun.fill", "rainbow", "flame", "sparkle"]),
        ("Tempat & Bangunan", ["house.fill", "building.2.fill", "building.columns.fill", "building.fill", "storefront.fill",
                               "map.fill", "mappin.and.ellipse", "location.fill", "signpost.right.fill", "tent.fill", "graduationcap.fill",
                               "cross.case.fill", "bed.double.fill", "fork.knife"]),
        ("Transportasi", ["car.fill", "bus.fill", "tram.fill", "airplane", "ferry.fill", "sailboat.fill", "bicycle", "scooter",
                          "truck.box.fill", "fuelpump.fill", "road.lanes", "box.truck.fill"]),
        ("Bisnis & Data", ["chart.bar.fill", "chart.line.uptrend.xyaxis", "chart.pie.fill", "chart.xyaxis.line", "dollarsign.circle.fill",
                           "banknote.fill", "creditcard.fill", "cart.fill", "bag.fill", "briefcase.fill", "percent", "calendar",
                           "clock.fill", "hourglass", "target", "doc.text.fill", "list.bullet.clipboard.fill", "building.2.crop.circle.fill"]),
        ("Komunikasi & Teknologi", ["message.fill", "bubble.left.and.bubble.right.fill", "phone.fill", "envelope.fill", "paperplane.fill",
                                    "megaphone.fill", "antenna.radiowaves.left.and.right", "wifi", "iphone", "laptopcomputer", "desktopcomputer",
                                    "cpu.fill", "server.rack", "cloud.fill", "play.rectangle.fill", "mic.fill", "headphones", "gamecontroller.fill"]),
        ("Kesehatan & Bahaya", ["heart.text.square.fill", "cross.fill", "pills.fill", "syringe.fill", "stethoscope", "bandage.fill",
                                "exclamationmark.triangle.fill", "exclamationmark.octagon.fill", "shield.fill", "shield.lefthalf.filled",
                                "lifepreserver.fill", "allergens.fill", "facemask.fill", "staroflife.fill"]),
        ("Makanan", ["cup.and.saucer.fill", "mug.fill", "takeoutbag.and.cup.and.straw.fill", "birthday.cake.fill", "carrot.fill",
                     "fish.fill", "wineglass.fill", "popcorn.fill"]),
        ("Panah & Bentuk", ["arrow.right", "arrow.up.right", "arrow.down", "arrow.clockwise", "arrow.triangle.2.circlepath",
                            "arrowshape.right.fill", "chevron.right.2", "circle.fill", "square.fill", "triangle.fill", "diamond.fill",
                            "hexagon.fill", "seal.fill", "capsule.fill", "plus.circle.fill", "xmark.circle.fill", "checkmark.circle.fill",
                            "questionmark.circle.fill", "info.circle.fill", "number.circle.fill"]),
        ("Hewan", ["pawprint.fill", "dog.fill", "cat.fill", "bird.fill", "fish.fill", "tortoise.fill", "hare.fill", "ant.fill", "ladybug.fill", "lizard.fill"]),
    ]
}
