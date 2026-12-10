import SwiftUI
import SceneKit
import AVKit

struct Room3DScene: UIViewRepresentable {
    let scan: RoomScanData
    let modelURL: URL?
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.allowsCameraControl = true; view.autoenablesDefaultLighting = true
        view.backgroundColor = UIColor(NSP.background)
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Rumsmodell i 3D. Dra för att rotera och nyp för att zooma."
        return view
    }
    func updateUIView(_ view: SCNView, context: Context) {
        let key = (modelURL?.path ?? scan.captureId ?? scan.capturedAt)
        guard context.coordinator.key != key else { return }; context.coordinator.key = key
        let scene = modelURL.flatMap { try? SCNScene(url: $0) } ?? Self.planScene(scan)
        let bounds = scene.rootNode.boundingBox
        let center = SCNVector3((bounds.min.x + bounds.max.x) / 2, (bounds.min.y + bounds.max.y) / 2, (bounds.min.z + bounds.max.z) / 2)
        let extent = max(bounds.max.x - bounds.min.x, bounds.max.y - bounds.min.y, bounds.max.z - bounds.min.z, 1)
        let camera = SCNNode(); camera.camera = SCNCamera(); camera.camera?.zNear = 0.01; camera.camera?.zFar = 10_000
        camera.position = SCNVector3(center.x + extent * 0.9, center.y + extent * 0.8, center.z + extent * 1.3)
        camera.look(at: center); scene.rootNode.addChildNode(camera)
        view.scene = scene; view.pointOfView = camera; view.defaultCameraController.target = center
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var key: String? }
    static func planScene(_ scan: RoomScanData) -> SCNScene {
        let scene = SCNScene()
        for surface in scan.walls where surface.isValid {
            let geometry = SCNBox(width: surface.width, height: max(surface.height, 0.1), length: 0.07, chamferRadius: 0.01)
            geometry.firstMaterial?.diffuse.contents = UIColor(NSP.link).withAlphaComponent(0.7)
            geometry.firstMaterial?.isDoubleSided = true
            let wall = SCNNode(geometry: geometry)
            wall.position = SCNVector3((surface.x1 + surface.x2) / 2, max(surface.height, 0.1) / 2, (surface.z1 + surface.z2) / 2)
            wall.eulerAngles.y = Float(-atan2(surface.z2 - surface.z1, surface.x2 - surface.x1))
            scene.rootNode.addChildNode(wall)
        }
        return scene
    }
}

private struct RoomPlayback: Identifiable {
    let url: URL
    let removeAfterPlayback: Bool
    var id: String { url.path }
}
struct RoomRecordingPlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player).background(.black)
            .task(id: url) { let video = AVPlayer(url: url); player = video; video.play() }
            .onDisappear { player?.pause(); player = nil }
            .accessibilityIdentifier("roomscan.player")
    }
}

struct RoomScanViewer: View {
    @Environment(SessionStore.self) private var store
    let path: String
    let scan: RoomScanData?
    let media: [RoomScanMedia]
    var localModel: URL? = nil
    var localVideo: URL? = nil
    @State private var mode = "3d"
    @State private var downloadedModel: URL?
    @State private var loadingModel = false
    @State private var downloadingVideo: Int?
    @State private var playbackTask: Task<Void, Never>?
    @State private var failedVideo: RoomScanMedia?
    @State private var playback: RoomPlayback?
    @State private var error: String?
    private var currentModel: RoomScanMedia? { media.first { $0.kind == "model" && $0.captureId == scan?.captureId } }
    private var currentVideo: RoomScanMedia? { media.first { $0.kind == "video" && $0.captureId == scan?.captureId } }
    private var olderVideos: [RoomScanMedia] { media.filter { $0.kind == "video" && $0.captureId != scan?.captureId } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let scan {
            Picker("Visa rum", selection: $mode) { Text("3D-rum").tag("3d"); Text("Plan & mått").tag("plan") }.pickerStyle(.segmented).accessibilityIdentifier("roomscan.mode")
            Group {
                if mode == "3d" { Room3DScene(scan: scan, modelURL: localModel ?? downloadedModel).accessibilityIdentifier("roomscan.model") }
                else { RoomScanPlan(scan: scan).background(.white).accessibilityIdentifier("roomscan.plan") }
            }.frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 18))
            if mode == "3d" {
                HStack {
                    Label(localModel != nil || downloadedModel != nil ? "Dra för att rotera · nyp för att zooma" : "Förenklad 3D-plan från väggmåtten", systemImage: "cube.transparent").font(.caption).foregroundStyle(NSP.muted)
                    if loadingModel { ProgressView() }
                }
            }
            }
            if localVideo != nil || currentVideo != nil {
                Button { playbackTask = Task { await play(currentVideo, local: localVideo) } } label: {
                    DetailActionRow(title: "Spela upp rumsfilmen", subtitle: "Videoinspelning från rummet", icon: "play.rectangle")
                }.buttonStyle(.plain).disabled(downloadingVideo != nil).accessibilityIdentifier("roomscan.play")
            }
            if !olderVideos.isEmpty {
                SectionTitle(title: "Tidigare rumsfilmer")
                ForEach(olderVideos) { video in
                    Button { playbackTask = Task { await play(video, local: nil) } } label: {
                        DetailActionRow(title: "Rumsfilm", subtitle: video.createdAt.flatMap { ISO8601DateFormatter().date(from: $0) }?.formatted(date: .abbreviated, time: .shortened) ?? "Sparad inspelning", icon: "film")
                    }.buttonStyle(.plain).disabled(downloadingVideo != nil).accessibilityIdentifier("roomscan.video.\(video.id)")
                }
            }
            if downloadingVideo != nil { ProgressView("Hämtar rumsfilmen…").font(.subheadline) }
            if let error { LoadErrorView(message: error) {
                if let failedVideo { playbackTask = Task { await play(failedVideo, local: nil) } }
                else { Task { await loadModel() } }
            } }
        }
        .task(id: currentModel?.id) { await loadModel() }
        .sheet(item: $playback, onDismiss: {}) { item in
            NavigationStack {
                RoomRecordingPlayer(url: item.url).navigationTitle("Rumsfilm").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Stäng") { playback = nil } } }
            }.onDisappear { if item.removeAfterPlayback { try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent()) } }
        }
        .onDisappear { playbackTask?.cancel(); if let downloadedModel { try? FileManager.default.removeItem(at: downloadedModel.deletingLastPathComponent()) } }
    }
    private func loadModel() async {
        guard localModel == nil, let model = currentModel, let api = store.client else { return }
        loadingModel = true; defer { loadingModel = false }
        do {
            let url = try await api.downloadAttachment(path + "/files/\(model.id)", name: "Rum.usdz", timeout: 180)
            if Task.isCancelled { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()); return }
            downloadedModel = url; error = nil
        } catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
    private func play(_ media: RoomScanMedia?, local: URL?) async {
        if let local { playback = RoomPlayback(url: local, removeAfterPlayback: false); return }
        guard let media, let api = store.client else { return }
        downloadingVideo = media.id; defer { downloadingVideo = nil }
        do {
            let url = try await api.downloadAttachment(path + "/files/\(media.id)", name: media.name, timeout: 180)
            if Task.isCancelled { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()); return }
            failedVideo = nil; error = nil
            playback = RoomPlayback(url: url, removeAfterPlayback: true)
        } catch { if !Task.isCancelled { failedVideo = media; self.error = error.localizedDescription; store.handle(error) } }
    }
}
