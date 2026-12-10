import SwiftUI
import RoomPlan
import AVFoundation
import simd

struct RoomScanData: Codable {
    var version = 1
    let capturedAt: String
    let surfaces: [RoomScanSurface]
    var walls: [RoomScanSurface] { surfaces.filter { $0.kind == "wall" } }
}
struct RoomScanSurface: Codable, Identifiable {
    let id: String
    let kind: String
    let x1: Double
    let z1: Double
    let x2: Double
    let z2: Double
    let width: Double
    let height: Double
    var isValid: Bool {
        guard width.isFinite, width > 0, width <= 100, height.isFinite, height >= 0, height <= 100 else { return false }
        return [x1, z1, x2, z2].allSatisfy { $0.isFinite && abs($0) <= 10000 }
    }
    init(id: UUID, kind: String, width: Float, height: Float, transform: simd_float4x4) {
        self.id = id.uuidString; self.kind = kind; self.width = Double(width); self.height = Double(height)
        let center = transform.columns.3
        let axis = transform.columns.0 * (width / 2)
        x1 = Double(center.x - axis.x); z1 = Double(center.z - axis.z)
        x2 = Double(center.x + axis.x); z2 = Double(center.z + axis.z)
    }
}
enum RoomScanningCapability {
    static var supported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        RoomCaptureSession.isSupported
        #endif
    }
}

@MainActor @Observable
final class RoomScanModel {
    var view: RoomCaptureView?
    var scanning = false
    var processing = false
    var result: RoomScanData?
    var hasNewCapture = false
    var error: String?
    private var delegate: ScanCaptureDelegate?
    func start() async {
        guard RoomScanningCapability.supported else { error = "Den här enheten saknar stöd för LiDAR-skanning."; return }
        guard await AVCaptureDevice.requestAccess(for: .video) else { error = "Tillåt kameraåtkomst i Inställningar för att skanna ett rum."; return }
        guard UIApplication.shared.applicationState == .active else { return }
        result = nil; hasNewCapture = false; error = nil; processing = false
        let capture = RoomCaptureView(frame: .zero)
        delegate = ScanCaptureDelegate { [weak self] room, error in
            guard let self else { return }
            self.scanning = false; self.processing = false
            if let error { self.error = error.localizedDescription; return }
            guard let room else { return }
            let groups: [(String, [CapturedRoom.Surface])] = [("wall", room.walls), ("door", room.doors), ("window", room.windows), ("opening", room.openings)]
            var surfaces: [RoomScanSurface] = []
            for group in groups {
                for source in group.1 {
                    let surface = RoomScanSurface(id: source.identifier, kind: group.0, width: source.dimensions.x, height: source.dimensions.y, transform: source.transform)
                    if surface.isValid { surfaces.append(surface) }
                }
            }
            guard surfaces.contains(where: { $0.kind == "wall" }), surfaces.count <= 256 else { self.error = "Inga användbara väggar hittades, eller rummet blev för stort. Försök skanna ett mindre rum."; return }
            self.hasNewCapture = true
            self.result = RoomScanData(capturedAt: ISO8601DateFormatter().string(from: Date()), surfaces: surfaces)
        }
        capture.delegate = delegate
        view = capture; scanning = true
        capture.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }
    func finish() { guard scanning, !processing else { return }; processing = true; view?.captureSession.stop(pauseARSession: true) }
    func cancel() {
        view?.delegate = nil
        view?.captureSession.stop(pauseARSession: true)
        view = nil; delegate = nil; scanning = false; processing = false
    }
}
@objc(NspectorRoomCaptureDelegate)
final class ScanCaptureDelegate: NSObject, RoomCaptureViewDelegate {
    private let completion: @MainActor (CapturedRoom?, Error?) -> Void
    init(completion: @escaping @MainActor (CapturedRoom?, Error?) -> Void) { self.completion = completion }
    required init?(coder: NSCoder) { return nil }
    func encode(with coder: NSCoder) {}
    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        if let error { Task { @MainActor in completion(nil, error) }; return false }
        return true
    }
    func captureView(didPresent processedResult: CapturedRoom, error: Error?) { Task { @MainActor in completion(processedResult, error) } }
}
private struct RoomCaptureSurface: UIViewRepresentable {
    let view: RoomCaptureView
    func makeUIView(context: Context) -> RoomCaptureView { view }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}
struct RoomScanView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let path: String
    let room: WorkRoom
    let canEdit: Bool
    let saved: () async -> Void
    @State private var model = RoomScanModel()
    @State private var saving = false
    @State private var saveError: String?
    var body: some View {
        NavigationStack {
            Group {
                if model.scanning, let view = model.view {
                    RoomCaptureSurface(view: view).ignoresSafeArea(edges: .bottom)
                        .safeAreaInset(edge: .bottom) {
                            Button { model.finish() } label: { Label(model.processing ? "Bearbetar rummet…" : "Avsluta skanningen", systemImage: "checkmark") }.buttonStyle(PrimaryButton()).disabled(model.processing).padding(20).background(.ultraThinMaterial)
                        }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            SectionTitle(title: room.name, subtitle: "Rumsskanning med LiDAR")
                            if let scan = model.result ?? room.roomScan {
                                RoomScanPlan(scan: scan).frame(height: 300).background(.white, in: RoundedRectangle(cornerRadius: 16))
                                Text("\(scan.walls.count) väggar · \(scan.surfaces.filter { $0.kind == "door" }.count) dörrar · \(scan.surfaces.filter { $0.kind == "window" }.count) fönster").font(.subheadline).foregroundStyle(NSP.muted)
                                Card {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Uppmätta vägglängder").font(.headline)
                                        ForEach(Array(scan.walls.enumerated()), id: \.element.id) { index, wall in LabeledContent("Vägg \(index + 1)", value: wall.width.formatted(.number.precision(.fractionLength(2))) + " m") }
                                    }.font(.subheadline).padding(16)
                                }
                                Text("Måtten är ungefärliga. Kontrollmät där exakt mått behövs.").font(.caption).foregroundStyle(NSP.muted)
                                if canEdit && model.hasNewCapture { Button(saving ? "Sparar…" : "Spara skanning på rummet") { Task { await save(scan) } }.buttonStyle(PrimaryButton()).disabled(saving).accessibilityIdentifier("roomscan.save") }
                            }
                            if canEdit && RoomScanningCapability.supported {
                                EmptyCard(title: "Skanna väggar och öppningar", message: "Rör telefonen långsamt runt rummet och följ anvisningarna. Skanningen sparar en plan med väggar, dörrar, fönster och mått på det här rummet.")
                                Button { Task { await model.start() } } label: { Label(model.result == nil ? "Starta LiDAR-skanning" : "Skanna igen", systemImage: "viewfinder") }.buttonStyle(PrimaryButton()).disabled(saving)
                            } else if !RoomScanningCapability.supported {
                                EmptyCard(title: "LiDAR krävs för att skanna", message: "Skanna med en iPhone eller iPad som har LiDAR. Du kan fortsätta lägga till rum manuellt och se sparade skanningar på den här enheten.").accessibilityIdentifier("roomscan.unsupported")
                            }
                            if let error = model.error ?? saveError { Text(error).font(.subheadline).foregroundStyle(.red) }
                        }.padding(20)
                    }.background(NSP.background)
                }
            }
            .navigationTitle("Skanna rum").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Stäng") { model.cancel(); dismiss() }.disabled(saving) } }
        }
        .task { model.result = room.roomScan }
        .onDisappear { model.cancel() }
        .onChange(of: scenePhase) { _, phase in if phase != .active && model.scanning { model.cancel(); model.error = "Skanningen avbröts när appen lämnades. Starta en ny skanning när du är redo." } }
        .interactiveDismissDisabled(model.scanning || saving)
    }
    private func save(_ scan: RoomScanData) async {
        guard let api = store.client else { return }; saving = true; saveError = nil; defer { saving = false }
        do { let _: WorkMutationResponse = try await api.json(path + "/rooms/\(room.id)/scan", method: "PUT", body: scan); await saved(); dismiss() }
        catch { saveError = error.localizedDescription; store.handle(error) }
    }
}
struct RoomScanPlan: View {
    let scan: RoomScanData
    var body: some View {
        Canvas { context, size in
            let x = scan.surfaces.flatMap { [$0.x1, $0.x2] }, z = scan.surfaces.flatMap { [$0.z1, $0.z2] }
            guard let minX = x.min(), let maxX = x.max(), let minZ = z.min(), let maxZ = z.max() else { return }
            let scale = min((size.width - 56) / max(maxX - minX, 0.1), (size.height - 56) / max(maxZ - minZ, 0.1))
            let offset = CGPoint(x: (size.width - (maxX - minX) * scale) / 2, y: (size.height - (maxZ - minZ) * scale) / 2)
            for surface in scan.surfaces {
                let a = CGPoint(x: offset.x + (surface.x1 - minX) * scale, y: offset.y + (surface.z1 - minZ) * scale)
                let b = CGPoint(x: offset.x + (surface.x2 - minX) * scale, y: offset.y + (surface.z2 - minZ) * scale)
                var line = Path(); line.move(to: a); line.addLine(to: b)
                context.stroke(line, with: .color(surface.kind == "wall" ? NSP.navy : surface.kind == "window" ? Color.cyan : NSP.link), style: StrokeStyle(lineWidth: surface.kind == "wall" ? 5 : 3, lineCap: .round))
                if surface.kind == "wall" {
                    context.draw(Text(surface.width.formatted(.number.precision(.fractionLength(2))) + " m").font(.system(size: 10, weight: .medium)).foregroundStyle(NSP.muted), at: CGPoint(x: (a.x + b.x) / 2 + 8, y: (a.y + b.y) / 2 - 12))
                }
            }
        }.accessibilityLabel("Skannad rumsplan med väggmått")
    }
}
