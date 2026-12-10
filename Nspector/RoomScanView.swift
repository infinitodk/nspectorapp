import SwiftUI
import RoomPlan
import AVFoundation
import simd

struct RoomScanData: Codable {
    var version = 1
    let capturedAt: String
    let surfaces: [RoomScanSurface]
    var captureId: String? = nil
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

struct LocalRoomScanMedia: Identifiable {
    let kind: String
    let file: PendingAttachment
    var id: UUID { file.id }
}
struct RoomScanMedia: Decodable, Identifiable {
    let id: Int
    let kind: String
    let name: String
    let mime: String
    let size: Int
    let captureId: String
    var createdAt: String? = nil
}

@MainActor @Observable
final class RoomScanModel {
    var view: RoomCaptureView?
    var scanning = false
    var processing = false
    var result: RoomScanData?
    var hasNewCapture = false
    var media: [LocalRoomScanMedia] = []
    var error: String?
    var recording: RoomVideoCapture?
    private(set) var captureId = UUID().uuidString
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    var onCompleted: ((RoomScanData?, [LocalRoomScanMedia], String) throws -> Void)?
    private var videoTask: Task<URL, Error>?
    private var directory: URL?
    private var generation = UUID()
    private var delegate: ScanCaptureDelegate?
    var modelURL: URL? { media.first { $0.kind == "model" }?.file.url }
    var videoURL: URL? { media.first { $0.kind == "video" }?.file.url }

    func start(withVideo: Bool = false, narration: Bool = false) async {
        guard RoomScanningCapability.supported else { error = "Den här enheten saknar stöd för LiDAR-skanning."; return }
        guard await AVCaptureDevice.requestAccess(for: .video) else { error = "Tillåt kameraåtkomst i Inställningar för att skanna ett rum."; return }
        if withVideo && narration {
            guard await AVAudioApplication.requestRecordPermission() else { error = "Tillåt mikrofonåtkomst i Inställningar eller stäng av mikrofonen för att skanna utan röst."; return }
        }
        guard UIApplication.shared.applicationState == .active else { return }
        cancel()
        let token = generation
        error = nil
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("room-capture-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            self.directory = directory
            let capture = RoomCaptureView(frame: .zero)
            if withVideo {
                let orientation = (UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene)?.interfaceOrientation ?? .portrait
                recording = try RoomVideoCapture(session: capture.captureSession.arSession, directory: directory, narration: narration, orientation: orientation) { [weak self] in self?.finish() }
            }
            delegate = ScanCaptureDelegate { [weak self] room, error in Task { await self?.received(room, error: error, token: token) } }
            capture.delegate = delegate
            view = capture; scanning = true
            capture.captureSession.run(configuration: RoomCaptureSession.Configuration())
        } catch { cancel(); self.error = error.localizedDescription }
    }
    func finish() {
        guard scanning, !processing else { return }
        processing = true
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FinishRoomCapture") { [weak self] in self?.endBackgroundTask() }
        if let recording { videoTask = Task { try await recording.finish() } }
        view?.captureSession.stop(pauseARSession: true)
    }
    private func received(_ room: CapturedRoom?, error: Error?, token: UUID) async {
        guard generation == token else { return }
        defer { if generation == token { endBackgroundTask() } }
        guard error == nil, let room, let directory else {
            if videoTask == nil, let recording { videoTask = Task { try await recording.finish() } }
            processing = true
            let (clip, warning) = await recordedFile()
            guard generation == token else { return }
            media = clip.map { [$0] } ?? []; hasNewCapture = !media.isEmpty
            scanning = false; processing = false; recording = nil; videoTask = nil
            if !media.isEmpty { do { try onCompleted?(nil, media, captureId) } catch { self.error = "Filmen kunde inte sparas på enheten: " + error.localizedDescription; return } }
            self.error = (error?.localizedDescription ?? "Rummet kunde inte bearbetas.") + (clip == nil ? (warning.map { " " + $0 } ?? "") : " Filmen finns kvar och kan sparas utan en ny plan.")
            return
        }
        if !processing, let recording { videoTask = Task { try await recording.finish() } }
        processing = true
        let groups: [(String, [CapturedRoom.Surface])] = [("wall", room.walls), ("door", room.doors), ("window", room.windows), ("opening", room.openings)]
        let surfaces = groups.flatMap { kind, sources in sources.map { RoomScanSurface(id: $0.identifier, kind: kind, width: $0.dimensions.x, height: $0.dimensions.y, transform: $0.transform) } }.filter(\.isValid)
        guard surfaces.contains(where: { $0.kind == "wall" }), surfaces.count <= 256 else {
            await received(nil, error: APIError(status: 0, message: "Inga användbara väggar hittades. Försök skanna ett mindre rum."), token: token)
            return
        }
        var files: [LocalRoomScanMedia] = []
        var warnings: [String] = []
        let modelURL = directory.appendingPathComponent("Rum.usdz")
        do {
            try await Task.detached(priority: .userInitiated) { try room.export(to: modelURL, exportOptions: .mesh) }.value
            files.append(try localFile(modelURL, kind: "model", mime: "model/vnd.usdz+zip"))
        } catch { warnings.append("3D-exporten misslyckades. Planen kan fortfarande sparas.") }
        let (clip, warning) = await recordedFile()
        if let clip { files.append(clip) }
        if let warning { warnings.append(warning) }
        guard generation == token else { try? FileManager.default.removeItem(at: directory); return }
        result = RoomScanData(capturedAt: ISO8601DateFormatter().string(from: Date()), surfaces: surfaces, captureId: captureId)
        media = files; hasNewCapture = true; scanning = false; processing = false
        self.error = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
        recording = nil; self.videoTask = nil
        do { try onCompleted?(result, media, captureId) }
        catch { self.error = "Skanningen kunde inte sparas på enheten: " + error.localizedDescription }
    }
    func restore(_ saved: FieldCaptureDraft, files: [LocalRoomScanMedia]) {
        result = saved.scan; media = files; captureId = saved.captureId; hasNewCapture = true
    }
    private func recordedFile() async -> (LocalRoomScanMedia?, String?) {
        guard let videoTask else { return (nil, nil) }
        do { return (try localFile(try await videoTask.value, kind: "video", mime: "video/mp4"), nil) }
        catch { return (nil, "Videon kunde inte färdigställas: " + error.localizedDescription) }
    }
    private func endBackgroundTask() {
        if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask); backgroundTask = .invalid }
    }
    private func localFile(_ url: URL, kind: String, mime: String) throws -> LocalRoomScanMedia {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= RoomVideoSettings.maximumBytes else { throw APIError(status: 0, message: "Filen måste vara mindre än 64 MB.") }
        return LocalRoomScanMedia(kind: kind, file: PendingAttachment(url: url, name: kind == "model" ? "Rum.usdz" : "Rumsfilm.mp4", mime: mime, size: size))
    }
    func cancel() {
        generation = UUID(); captureId = UUID().uuidString; endBackgroundTask()
        recording?.cancel(); recording = nil; videoTask?.cancel(); videoTask = nil
        view?.delegate = nil; view?.captureSession.stop(pauseARSession: true)
        view = nil; delegate = nil; scanning = false; processing = false
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil; media = []; result = nil; hasNewCapture = false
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
    @State private var recordVideo = true
    @State private var recordVoice = true
    @State private var confirmDiscard = false
    @State private var confirmRescan = false
    @State private var saveMessage = "Sparar…"
    private var queued: Bool { store.fieldwork.capture(path: path, roomID: room.id) == nil && store.fieldwork.jobs(path).contains { $0.kind == .scan && store.fieldwork.resolvedRoom(path, id: $0.roomID ?? 0) == room.id } }
    private var canChange: Bool { canEdit && !queued }
    var body: some View {
        NavigationStack {
            Group {
                if model.scanning, let view = model.view {
                    RoomCaptureSurface(view: view).ignoresSafeArea(edges: .bottom)
                        .safeAreaInset(edge: .bottom) {
                            VStack(spacing: 10) {
                                if let recording = model.recording, !model.processing {
                                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                                        HStack { Circle().fill(.red).frame(width: 8, height: 8); Text("REC " + String(format: "%02d:%02d", Int(recording.elapsed) / 60, Int(recording.elapsed) % 60)).monospacedDigit(); Spacer(); Label(recordVoice ? "Mikrofon på" : "Utan mikrofon", systemImage: recordVoice ? "mic.fill" : "mic.slash") }.font(.caption.weight(.semibold))
                                    }
                                }
                                Button { model.finish() } label: { Label(model.processing ? "Bearbetar rum och film…" : "Avsluta skanningen", systemImage: "checkmark") }.buttonStyle(PrimaryButton()).disabled(model.processing)
                            }.padding(20).background(.ultraThinMaterial)
                        }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            SectionTitle(title: room.name, subtitle: "Rumsskanning med LiDAR")
                            let scan = model.hasNewCapture ? model.result : room.roomScan
                            if scan != nil || model.videoURL != nil || !(room.scanMedia ?? []).isEmpty {
                                RoomScanViewer(path: path, scan: scan, media: room.scanMedia ?? [], localModel: model.modelURL, localVideo: model.videoURL).id(scan?.captureId ?? scan?.capturedAt ?? model.captureId)
                            }
                            if let scan {
                                Text("\(scan.walls.count) väggar · \(scan.surfaces.filter { $0.kind == "door" }.count) dörrar · \(scan.surfaces.filter { $0.kind == "window" }.count) fönster").font(.subheadline).foregroundStyle(NSP.muted)
                                Card {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Uppmätta vägglängder").font(.headline)
                                        ForEach(Array(scan.walls.enumerated()), id: \.element.id) { index, wall in LabeledContent("Vägg \(index + 1)", value: wall.width.formatted(.number.precision(.fractionLength(2))) + " m") }
                                    }.font(.subheadline).padding(16)
                                }
                                Text("Måtten är ungefärliga. Kontrollmät där exakt mått behövs.").font(.caption).foregroundStyle(NSP.muted)
                            }
                            if queued { Label("Sparat på enheten · väntar på uppladdning", systemImage: "arrow.up.circle").font(.caption).foregroundStyle(NSP.link) }
                            if model.hasNewCapture && store.fieldwork.capture(path: path, roomID: room.id) != nil { Label("Utkastet är sparat på enheten", systemImage: "internaldrive").font(.caption).foregroundStyle(NSP.green) }
                            if canChange && model.hasNewCapture { Button(saving ? saveMessage : "Spara skanning på rummet") { Task { await save(scan) } }.buttonStyle(PrimaryButton()).disabled(saving).accessibilityIdentifier("roomscan.save") }
                            if canChange && RoomScanningCapability.supported {
                                EmptyCard(title: "Skanna väggar och öppningar", message: "Rör telefonen långsamt runt rummet och följ anvisningarna. Skanningen sparar en plan med väggar, dörrar, fönster och mått på det här rummet.")
                                Card {
                                    VStack(alignment: .leading, spacing: 12) {
                                        Toggle("Filma medan du skannar", isOn: $recordVideo).accessibilityIdentifier("roomscan.record-video")
                                        if recordVideo { Toggle("Spela in min röst", isOn: $recordVoice).accessibilityIdentifier("roomscan.record-voice") }
                                        Text("Beskriv rummet och dina iakttagelser medan du går. Upp till 3 minuter per film. Modellen och filmen sparas internt på rummet när du väljer Spara.").font(.caption).foregroundStyle(NSP.muted)
                                    }.padding(16)
                                }
                                Button { if model.hasNewCapture { confirmRescan = true } else { Task { await model.start(withVideo: recordVideo, narration: recordVoice) } } } label: { Label(model.result == nil ? "Starta LiDAR-skanning" : "Skanna igen", systemImage: "viewfinder") }.buttonStyle(PrimaryButton()).disabled(saving)
                            } else if !RoomScanningCapability.supported {
                                EmptyCard(title: "LiDAR krävs för att skanna", message: "Skanna med en iPhone eller iPad som har LiDAR. Du kan fortsätta lägga till rum manuellt och se sparade skanningar på den här enheten.").accessibilityIdentifier("roomscan.unsupported")
                            }
                            if let error = saveError ?? model.error { Text(error).font(.subheadline).foregroundStyle(.red) }
                        }.padding(20)
                    }.background(NSP.background).accessibilityIdentifier("roomscan.content")
                }
            }
            .navigationTitle("Skanna rum").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Stäng") {
                if model.scanning || (!queued && model.hasNewCapture && store.fieldwork.capture(path: path, roomID: room.id) == nil) { confirmDiscard = true }
                else { model.cancel(); dismiss() }
            }.disabled(saving || model.processing) } }
        }
        .task {
            let fieldwork = store.fieldwork; let lease = fieldwork.lease
            model.onCompleted = { scan, media, captureId in try fieldwork.stashCapture(path: path, room: room, scan: scan, media: media, captureId: captureId, lease: lease) }
            if let capture = fieldwork.captureForViewing(path: path, roomID: room.id) {
                do { let files = try capture.files.map { file in LocalRoomScanMedia(kind: capture.fileKinds[file.id.uuidString] ?? "video", file: try fieldwork.attachment(file)) }; model.restore(capture, files: files) }
                catch { saveError = error.localizedDescription }
            }
        }
        .onDisappear { model.cancel() }
        .onChange(of: scenePhase) { _, phase in if phase == .background && model.scanning { model.finish() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            if (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue, model.scanning { model.finish() }
        }
        .interactiveDismissDisabled(model.scanning || model.processing || (model.hasNewCapture && !queued) || saving)
        .confirmationDialog("Lämna utan att spara skanningen?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Kasta skanningen", role: .destructive) { do { try store.fieldwork.discardCapture(path: path, roomID: room.id); model.cancel(); dismiss() } catch { saveError = error.localizedDescription } }
            Button("Fortsätt", role: .cancel) {}
        }
        .confirmationDialog("Ersätt den osparade skanningen?", isPresented: $confirmRescan, titleVisibility: .visible) {
            Button("Skanna igen", role: .destructive) { Task { await model.start(withVideo: recordVideo, narration: recordVoice) } }
            Button("Avbryt", role: .cancel) {}
        }
    }
    private func save(_ scan: RoomScanData?) async {
        saving = true; saveError = nil; defer { saving = false }
        do {
            if store.fieldwork.capture(path: path, roomID: room.id) == nil { try store.fieldwork.stashCapture(path: path, room: room, scan: scan, media: model.media, captureId: model.captureId, lease: store.fieldwork.lease) }
            try store.fieldwork.submitCapture(path: path, roomID: room.id)
            await saved(); dismiss()
        } catch { saveError = error.localizedDescription }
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
