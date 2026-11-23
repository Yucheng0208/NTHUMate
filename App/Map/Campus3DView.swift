import AppKit
import SceneKit
import SwiftUI

/// 3D campus: building outlines extruded to their (recorded or estimated) height.
/// Drag to orbit, scroll or pinch to zoom, two-finger drag to pan, click a building to select it.
struct Campus3DView: NSViewRepresentable {
    let data: CampusMapData
    @Binding var selected: CampusMapData.Building?
    let highlighted: Set<String>       // buildings with classes today
    let accent: NSColor
    let monochrome: Bool
    let labelLanguage: ResolvedLanguage

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.buildScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .clear
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.defaultCameraController.maximumVerticalAngle = 85
        view.defaultCameraController.minimumVerticalAngle = 8
        view.pointOfView = context.coordinator.cameraNode
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        view.addGestureRecognizer(click)
        context.coordinator.view = view
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.applyColors()
        context.coordinator.focus(on: selected)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: Campus3DView
        weak var view: SCNView?
        let cameraNode = SCNNode()
        private var buildingNodes: [String: SCNNode] = [:]
        private var focusedID: String?

        init(_ parent: Campus3DView) { self.parent = parent }

        // Local metres: x east, z south (SceneKit y is up).
        private func local(lat: Double, lon: Double) -> (x: Double, z: Double) {
            let o = parent.data.origin
            let x = (lon - o.lon) * 111_320 * cos(o.lat * .pi / 180)
            let y = (lat - o.lat) * 110_540
            return (x, -y)
        }

        private func shapePath(_ points: [[Double]]) -> NSBezierPath? {
            guard points.count >= 3 else { return nil }
            let path = NSBezierPath()
            for (i, p) in points.enumerated() where p.count == 2 {
                let l = local(lat: p[0], lon: p[1])
                // SCNShape draws in the XY plane; use (x, -z) so north stays "up" after rotating flat.
                let pt = NSPoint(x: l.x, y: -l.z)
                if i == 0 { path.move(to: pt) } else { path.line(to: pt) }
            }
            path.close()
            path.flatness = 0.3
            return path
        }

        func buildScene() -> SCNScene {
            let scene = SCNScene()
            let root = scene.rootNode

            // Ground
            let b = parent.data.bounds
            let sw = local(lat: b.south, lon: b.west), ne = local(lat: b.north, lon: b.east)
            let ground = SCNPlane(width: CGFloat(abs(ne.x - sw.x) + 400), height: CGFloat(abs(ne.z - sw.z) + 400))
            ground.firstMaterial?.diffuse.contents = NSColor(calibratedRed: 0.86, green: 0.90, blue: 0.84, alpha: 1)
            let groundNode = SCNNode(geometry: ground)
            groundNode.eulerAngles.x = -.pi / 2
            groundNode.position = SCNVector3((sw.x + ne.x) / 2, -0.05, (sw.z + ne.z) / 2)
            root.addChildNode(groundNode)

            // Grass, sports fields, water
            for area in parent.data.areas {
                guard let path = shapePath(area.polygon) else { continue }
                let shape = SCNShape(path: path, extrusionDepth: 0.2)
                let color: NSColor = area.kind == "water" ? NSColor(calibratedRed: 0.55, green: 0.75, blue: 0.95, alpha: 1)
                    : NSColor(calibratedRed: 0.62, green: 0.82, blue: 0.58, alpha: 1)
                shape.firstMaterial?.diffuse.contents = color
                let node = SCNNode(geometry: shape)
                node.eulerAngles.x = -.pi / 2
                root.addChildNode(node)
            }

            // Buildings
            for building in parent.data.buildings {
                guard let path = shapePath(building.footprint) else { continue }
                let h = CGFloat(building.height ?? 12)
                let shape = SCNShape(path: path, extrusionDepth: h)
                shape.chamferRadius = 0
                let node = SCNNode(geometry: shape)
                node.name = building.id
                node.eulerAngles.x = -.pi / 2
                node.position.y = 0          // SCNShape extrudes symmetrically around z=0
                node.pivot = SCNMatrix4MakeTranslation(0, 0, -h / 2)
                root.addChildNode(node)
                buildingNodes[building.id] = node

                if building.hasCourses {
                    let label = SCNText(string: building.name(parent.labelLanguage), extrusionDepth: 0)
                    label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
                    label.flatness = 0.2
                    label.firstMaterial?.diffuse.contents = NSColor.labelColor
                    label.firstMaterial?.lightingModel = .constant
                    let labelNode = SCNNode(geometry: label)
                    let (minB, maxB) = labelNode.boundingBox
                    labelNode.pivot = SCNMatrix4MakeTranslation((maxB.x - minB.x) / 2 + minB.x, 0, 0)
                    let l = local(lat: building.lat, lon: building.lon)
                    labelNode.position = SCNVector3(l.x, Double(h) + 6, l.z)
                    labelNode.constraints = [SCNBillboardConstraint()]
                    labelNode.name = building.id
                    root.addChildNode(labelNode)
                }
            }
            applyColors()

            // Light
            let sun = SCNNode()
            sun.light = SCNLight()
            sun.light?.type = .directional
            sun.light?.intensity = 900
            sun.light?.castsShadow = true
            sun.light?.shadowRadius = 4
            sun.light?.shadowColor = NSColor.black.withAlphaComponent(0.25)
            sun.eulerAngles = SCNVector3(-1.0, 0.6, 0)
            root.addChildNode(sun)
            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 450
            root.addChildNode(ambient)

            // Camera looking at the campus from the south-east, tilted.
            let camera = SCNCamera()
            camera.zFar = 6000
            camera.fieldOfView = 45
            cameraNode.camera = camera
            cameraNode.position = SCNVector3(260, 520, 760)
            cameraNode.look(at: SCNVector3(0, 0, 0))
            root.addChildNode(cameraNode)
            return scene
        }

        func applyColors() {
            for building in parent.data.buildings {
                guard let node = buildingNodes[building.id], let geo = node.geometry else { continue }
                let isSel = parent.selected?.id == building.id
                let isToday = parent.highlighted.contains(building.id)
                var color: NSColor
                if isSel { color = parent.accent }
                else if isToday { color = .systemOrange }
                else if building.hasCourses { color = parent.accent.blended(withFraction: 0.55, of: .white) ?? parent.accent }
                else { color = NSColor(calibratedWhite: 0.93, alpha: 1) }
                if parent.monochrome, let c = color.usingColorSpace(.sRGB) {
                    let y = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
                    color = NSColor(calibratedWhite: y, alpha: 1)
                }
                let m = SCNMaterial()
                m.diffuse.contents = color
                m.lightingModel = .physicallyBased
                m.roughness.contents = 0.85
                geo.materials = [m]
            }
        }

        /// Moves the orbit target to the selected building.
        func focus(on building: CampusMapData.Building?) {
            guard let building, building.id != focusedID, let view else { return }
            focusedID = building.id
            let l = local(lat: building.lat, lon: building.lon)
            let target = SCNVector3(l.x, 0, l.z)
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.6
            view.defaultCameraController.target = target
            cameraNode.position = SCNVector3(l.x + 110, 170, l.z + 190)
            cameraNode.look(at: target)
            SCNTransaction.commit()
        }

        @objc func clicked(_ g: NSClickGestureRecognizer) {
            guard let view else { return }
            let p = g.location(in: view)
            let hit = view.hitTest(p, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue]).first
            guard let id = hit?.node.name ?? hit?.node.parent?.name,
                  let b = parent.data.buildings.first(where: { $0.id == id }) else { return }
            focusedID = b.id          // keep the camera where the user is looking
            parent.selected = b
        }
    }
}
