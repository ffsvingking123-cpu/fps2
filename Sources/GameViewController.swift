import UIKit
import SceneKit
import AudioToolbox

// MARK: - Helpers

private extension UIColor {
    convenience init(hex: Int, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

private func clampFloat(_ v: Float, _ lo: Float, _ hi: Float) -> Float {
    return max(lo, min(hi, v))
}

private func dampFloat(_ current: Float, _ target: Float, _ lambda: Float, _ dt: Float) -> Float {
    return current + (target - current) * (1.0 - exp(-lambda * dt))
}

private func normalizeAngleDiff(_ target: Float, _ current: Float) -> Float {
    var diff = target - current
    while diff > Float.pi { diff -= Float.pi * 2 }
    while diff < -Float.pi { diff += Float.pi * 2 }
    return diff
}

// MARK: - Game Types & Specs

private enum AppPhase {
    case lobby
    case loading
    case playing
}

private enum MapId: String, CaseIterable, Codable {
    case shoothouse
    case desert
    case warehouse
    case nightCompound = "night_compound"

    var name: String {
        switch self {
        case .shoothouse: return "ลานฝึก CQB"
        case .desert: return "ฐานทะเลทราย"
        case .warehouse: return "โกดังสินค้า"
        case .nightCompound: return "ค่ายกลางคืน"
        }
    }

    var subtitle: String {
        switch self {
        case .shoothouse: return "คอนกรีตกลางแจ้ง · 44×44m"
        case .desert: return "กำแพงดินทราย · 48×48m"
        case .warehouse: return "ตู้คอนเทนเนอร์ · 46×46m"
        case .nightCompound: return "สปอตไลท์กลางคืน · 44×44m"
        }
    }

    var accentHex: Int {
        switch self {
        case .shoothouse: return 0xe06a26
        case .desert: return 0xc88a2e
        case .warehouse: return 0x3b7496
        case .nightCompound: return 0xd99b38
        }
    }

    var isNight: Bool { self == .nightCompound }
}

private enum CharacterId: String, CaseIterable, Codable {
    case ranger, ghost, nomad, arctic

    var name: String {
        switch self {
        case .ranger: return "เรนเจอร์"
        case .ghost: return "โกสต์"
        case .nomad: return "โนแมด"
        case .arctic: return "อาร์กติก"
        }
    }

    var role: String {
        switch self {
        case .ranger: return "พรางป่า"
        case .ghost: return "ชุดดำ"
        case .nomad: return "ทะเลทราย"
        case .arctic: return "เทา-ขาว"
        }
    }

    var sleeveHex: Int {
        switch self {
        case .ranger: return 0x525a41
        case .ghost: return 0x23272c
        case .nomad: return 0xa28863
        case .arctic: return 0xc4cbd1
        }
    }

    var gloveHex: Int {
        switch self {
        case .ranger: return 0x262925
        case .ghost: return 0x121417
        case .nomad: return 0x453726
        case .arctic: return 0x333b44
        }
    }

    var skinHex: Int {
        switch self {
        case .ranger: return 0xc99a78
        case .ghost: return 0xd0a88d
        case .nomad: return 0xb98462
        case .arctic: return 0xd9b39a
        }
    }
}

private enum WeaponId: String, CaseIterable, Codable {
    case rifle, pistol, shotgun, knife

    var shortLabel: String {
        switch self {
        case .rifle: return "M4A1"
        case .pistol: return "USP"
        case .shotgun: return "M870"
        case .knife: return "มีด"
        }
    }

    var displayName: String {
        switch self {
        case .rifle: return "M4A1 Carbine"
        case .pistol: return "USP Tactical"
        case .shotgun: return "M870 Breacher"
        case .knife: return "M9 Combat Knife"
        }
    }

    var maxAmmo: Int {
        switch self {
        case .rifle: return 30
        case .pistol: return 15
        case .shotgun: return 8
        case .knife: return 0
        }
    }

    var startReserve: Int {
        switch self {
        case .rifle: return 120
        case .pistol: return 60
        case .shotgun: return 32
        case .knife: return 0
        }
    }

    var cooldown: Float {
        switch self {
        case .rifle: return 0.13
        case .pistol: return 0.19
        case .shotgun: return 0.72
        case .knife: return 0.42
        }
    }

    var reloadDuration: Float {
        switch self {
        case .rifle: return 1.15
        case .pistol: return 0.85
        case .shotgun: return 1.45
        case .knife: return 0.0
        }
    }

    var damage: Int {
        switch self {
        case .rifle: return 22
        case .pistol: return 20
        case .shotgun: return 14
        case .knife: return 55
        }
    }

    var headshotDamage: Int {
        switch self {
        case .rifle: return 46
        case .pistol: return 48
        case .shotgun: return 24
        case .knife: return 100
        }
    }

    var pellets: Int { self == .shotgun ? 6 : 1 }
    var isAuto: Bool { self == .rifle }
    var isMelee: Bool { self == .knife }

    var spread: Float {
        switch self {
        case .rifle: return 0.012
        case .pistol: return 0.008
        case .shotgun: return 0.065
        case .knife: return 0.0
        }
    }

    var adsFov: CGFloat {
        switch self {
        case .rifle: return 44
        case .pistol: return 54
        case .shotgun: return 52
        case .knife: return 66
        }
    }

    var recoilPitch: Float {
        switch self {
        case .rifle: return 0.015
        case .pistol: return 0.018
        case .shotgun: return 0.052
        case .knife: return 0.0
        }
    }
}

private enum BotPose: Int {
    case patrol = 0
    case idle = 1
}

private enum CrosshairStyle: String, Codable, CaseIterable {
    case cross, dot, circle
    var label: String {
        switch self {
        case .cross: return "กากบาท"
        case .dot: return "จุด"
        case .circle: return "วงกลม"
        }
    }
}

private enum GraphicsPreset: String, Codable, CaseIterable {
    case low, medium, high
    var label: String {
        switch self {
        case .low: return "ต่ำ"
        case .medium: return "กลาง"
        case .high: return "สูง"
        }
    }
}

private enum HudControlId: String, CaseIterable, Codable {
    case joystick, weapons, crouch, jump, reload, aim, fire
}

private struct HudSettings: Codable {
    var buttonScale: Float = 1.0
    var hudOpacity: Float = 1.0
    var crosshairStyle: CrosshairStyle = .cross
    var crosshairColorHex: Int = 0xffffff
    var showCrosshair: Bool = true
    var showTopInfo: Bool = true
    var showBotHpBars: Bool = true
    var buttonPositions: [String: [Double]] = [:] // controlId -> [normX, normY]
}

private struct GraphicsSettings: Codable {
    var preset: GraphicsPreset = .medium
    var resolutionScale: Float = 1.5
    var shadowsEnabled: Bool = true
    var shadowMapSize: Int = 1024
}

private struct LoadoutConfig: Codable {
    var mapId: MapId = .shoothouse
    var characterId: CharacterId = .ranger
    var weaponId: WeaponId = .rifle
    var botCount: Int = 2
}

private struct MapCollider {
    let minX: Float
    let maxX: Float
    let minZ: Float
    let maxZ: Float
}

private struct PlayerSpawnPoint {
    let x: Float
    let z: Float
    let yaw: Float
}

private final class BotEntity {
    let root = SCNNode()
    let bodyPivot = SCNNode()
    let leftLeg = SCNNode()
    let rightLeg = SCNNode()
    let leftArm = SCNNode()
    let rightArm = SCNNode()
    let riflePivot = SCNNode()
    let muzzleFlash = SCNNode()
    let muzzlePoint = SCNNode()
    let hpBg = SCNNode()
    let hpFill = SCNNode()
    let bodyMats: [SCNMaterial]

    var position = SCNVector3Zero
    var yaw: Float = 0
    var hp: Int = 100
    let maxHp: Int = 100
    var alive: Bool = true
    var respawnTimer: Float = 0
    var waypointIdx: Int = 0
    var pauseTimer: Float = 0.8
    var curSpeed: Float = 0
    var walkPhase: Float = 0
    var aimBlend: Float = 0 // 0 = folded patrol carry, 1 = shouldered aim
    var losTimer: Float = 0
    var fireCooldown: Float = 0.4
    var burstLeft: Int = 3
    var burstPause: Float = 0.9
    var flinchTimer: Float = 0
    var flashTimer: Float = 0
    var deathProgress: Float = 0
    var recoilKick: Float = 0

    init(index: Int, spawn: SCNVector3, showHpBar: Bool) {
        self.position = spawn
        self.waypointIdx = index

        // Articulated tactical soldier using PBR materials
        let uniformMat = SCNMaterial()
        uniformMat.diffuse.contents = UIColor(hex: 0x4b5540)
        uniformMat.roughness.contents = 0.85

        let vestMat = SCNMaterial()
        vestMat.diffuse.contents = UIColor(hex: 0x2f3530)
        vestMat.roughness.contents = 0.78

        let skinMat = SCNMaterial()
        skinMat.diffuse.contents = UIColor(hex: 0xc99c7c)
        skinMat.roughness.contents = 0.65

        let gunMat = SCNMaterial()
        gunMat.diffuse.contents = UIColor(hex: 0x22262b)
        gunMat.metalness.contents = 0.72
        gunMat.roughness.contents = 0.35

        let bootMat = SCNMaterial()
        bootMat.diffuse.contents = UIColor(hex: 0x1e2022)
        bootMat.roughness.contents = 0.8

        self.bodyMats = [uniformMat, vestMat, skinMat]

        root.position = spawn
        root.addChildNode(bodyPivot)

        // Torso & tactical vest
        let torsoGeo = SCNBox(width: 0.44, height: 0.56, length: 0.25, chamferRadius: 0.04)
        torsoGeo.materials = [uniformMat]
        let torsoNode = SCNNode(geometry: torsoGeo)
        torsoNode.name = "bot_body_\(index)"
        torsoNode.position = SCNVector3(0, 1.12, 0)
        torsoNode.castsShadow = true
        bodyPivot.addChildNode(torsoNode)

        let vestGeo = SCNBox(width: 0.46, height: 0.38, length: 0.29, chamferRadius: 0.03)
        vestGeo.materials = [vestMat]
        let vestNode = SCNNode(geometry: vestGeo)
        vestNode.name = "bot_body_\(index)"
        vestNode.position = SCNVector3(0, 1.16, 0.01)
        vestNode.castsShadow = true
        bodyPivot.addChildNode(vestNode)

        // Head & helmet
        let headGeo = SCNBox(width: 0.24, height: 0.25, length: 0.24, chamferRadius: 0.06)
        headGeo.materials = [skinMat]
        let headNode = SCNNode(geometry: headGeo)
        headNode.name = "bot_head_\(index)"
        headNode.position = SCNVector3(0, 1.56, 0)
        headNode.castsShadow = true
        bodyPivot.addChildNode(headNode)

        let helmetGeo = SCNBox(width: 0.29, height: 0.16, length: 0.30, chamferRadius: 0.06)
        helmetGeo.materials = [vestMat]
        let helmetNode = SCNNode(geometry: helmetGeo)
        helmetNode.name = "bot_head_\(index)"
        helmetNode.position = SCNVector3(0, 1.66, -0.01)
        helmetNode.castsShadow = true
        bodyPivot.addChildNode(helmetNode)

        // Legs (pivoted at hip height 0.84)
        func buildLeg(offsetX: Float, node: SCNNode) {
            node.position = SCNVector3(offsetX, 0.84, 0)
            let legGeo = SCNBox(width: 0.17, height: 0.72, length: 0.18, chamferRadius: 0.03)
            legGeo.materials = [uniformMat]
            let legMesh = SCNNode(geometry: legGeo)
            legMesh.name = "bot_body_\(index)"
            legMesh.position = SCNVector3(0, -0.36, 0)
            legMesh.castsShadow = true
            node.addChildNode(legMesh)

            let bootGeo = SCNBox(width: 0.18, height: 0.14, length: 0.26, chamferRadius: 0.02)
            bootGeo.materials = [bootMat]
            let bootMesh = SCNNode(geometry: bootGeo)
            bootMesh.position = SCNVector3(0, -0.77, 0.04)
            bootMesh.castsShadow = true
            node.addChildNode(bootMesh)
            bodyPivot.addChildNode(node)
        }
        buildLeg(offsetX: -0.12, node: leftLeg)
        buildLeg(offsetX: 0.12, node: rightLeg)

        // Arms (pivoted at shoulder height 1.36)
        func buildArm(offsetX: Float, node: SCNNode) {
            node.position = SCNVector3(offsetX, 1.36, 0)
            let armGeo = SCNBox(width: 0.13, height: 0.54, length: 0.13, chamferRadius: 0.03)
            armGeo.materials = [uniformMat]
            let armMesh = SCNNode(geometry: armGeo)
            armMesh.name = "bot_body_\(index)"
            armMesh.position = SCNVector3(0, -0.24, 0)
            armMesh.castsShadow = true
            node.addChildNode(armMesh)
            bodyPivot.addChildNode(node)
        }
        buildArm(offsetX: -0.29, node: leftArm)
        buildArm(offsetX: 0.29, node: rightArm)

        // Bot rifle (blends cleanly between folded across-chest carry & raised aim)
        let stock = SCNNode(geometry: SCNBox(width: 0.05, height: 0.10, length: 0.22, chamferRadius: 0.01))
        stock.geometry?.materials = [gunMat]
        stock.position = SCNVector3(0, 0, -0.24)
        riflePivot.addChildNode(stock)

        let body = SCNNode(geometry: SCNBox(width: 0.06, height: 0.11, length: 0.36, chamferRadius: 0.01))
        body.geometry?.materials = [gunMat]
        riflePivot.addChildNode(body)

        let mag = SCNNode(geometry: SCNBox(width: 0.04, height: 0.16, length: 0.06, chamferRadius: 0.008))
        mag.geometry?.materials = [bootMat]
        mag.position = SCNVector3(0, -0.11, 0.05)
        mag.eulerAngles.x = 0.2
        riflePivot.addChildNode(mag)

        let barrel = SCNNode(geometry: SCNCylinder(radius: 0.015, height: 0.34))
        barrel.geometry?.materials = [gunMat]
        barrel.eulerAngles.x = Float.pi / 2
        barrel.position = SCNVector3(0, 0.02, 0.34)
        riflePivot.addChildNode(barrel)

        muzzlePoint.position = SCNVector3(0, 0.02, 0.52)
        riflePivot.addChildNode(muzzlePoint)

        let flashMat = SCNMaterial()
        flashMat.diffuse.contents = UIColor(hex: 0xffd27a)
        flashMat.emission.contents = UIColor(hex: 0xffae38)
        let flashGeo = SCNSphere(radius: 0.11)
        flashGeo.materials = [flashMat]
        muzzleFlash.geometry = flashGeo
        muzzleFlash.position = SCNVector3(0, 0.02, 0.55)
        muzzleFlash.isHidden = true
        riflePivot.addChildNode(muzzleFlash)

        bodyPivot.addChildNode(riflePivot)

        // Floating 3D billboard HP bar above head
        let bgGeo = SCNPlane(width: 0.72, height: 0.11)
        let bgMat = SCNMaterial()
        bgMat.diffuse.contents = UIColor(white: 0.08, alpha: 0.78)
        bgMat.isDoubleSided = true
        bgMat.lightingModel = .constant
        bgGeo.materials = [bgMat]
        hpBg.geometry = bgGeo
        hpBg.position = SCNVector3(0, 1.98, 0)
        hpBg.constraints = [SCNBillboardConstraint()]
        hpBg.isHidden = !showHpBar

        let fillGeo = SCNPlane(width: 0.66, height: 0.065)
        let fillMat = SCNMaterial()
        fillMat.diffuse.contents = UIColor(hex: 0x22c55e)
        fillMat.isDoubleSided = true
        fillMat.lightingModel = .constant
        fillGeo.materials = [fillMat]
        hpFill.geometry = fillGeo
        hpFill.position = SCNVector3(0, 0, 0.01)
        hpBg.addChildNode(hpFill)
        root.addChildNode(hpBg)

        updatePoseVisuals(elapsed: 0)
    }

    func updateHpBar(visible: Bool) {
        hpBg.isHidden = !visible || !alive
        let ratio = clampFloat(Float(hp) / Float(max(1, maxHp)), 0.0, 1.0)
        hpFill.scale = SCNVector3(max(0.001, ratio), 1, 1)
        hpFill.position.x = -0.33 * (1.0 - ratio)
        let color: UIColor = ratio > 0.55 ? UIColor(hex: 0x22c55e) : ratio > 0.25 ? UIColor(hex: 0xf59e0b) : UIColor(hex: 0xef4444)
        hpFill.geometry?.firstMaterial?.diffuse.contents = color
    }

    func triggerFlash() {
        muzzleFlash.isHidden = false
        recoilKick = 1.0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) { [weak self] in
            self?.muzzleFlash.isHidden = true
        }
    }

    func updatePoseVisuals(elapsed: Float) {
        if !alive {
            let eased = 1.0 - pow(1.0 - deathProgress, 3.0)
            bodyPivot.eulerAngles.x = -(Float.pi / 2.0) * eased
            bodyPivot.position.y = eased * 0.12
            hpBg.isHidden = true
            return
        }

        bodyPivot.eulerAngles.x = -flinchTimer * 0.16
        bodyPivot.position.y = 0

        let swing = sin(walkPhase) * min(1.0, curSpeed / 1.4)
        leftLeg.eulerAngles.x = swing * 0.52
        rightLeg.eulerAngles.x = -swing * 0.52

        // Blend arms and rifle smoothly between folded across-chest carry (aimBlend=0) and shouldered aim (aimBlend=1)
        let a = aimBlend
        let recoilZ = recoilKick * 0.045

        // Folded across chest (aimBlend = 0) -> Aimed forward toward player (aimBlend = 1)
        rightArm.eulerAngles = SCNVector3(
            0.55 * (1 - a) + 1.42 * a,
            -0.25 * (1 - a),
            0.18 * (1 - a)
        )
        leftArm.eulerAngles = SCNVector3(
            0.68 * (1 - a) + 1.46 * a,
            0.58 * (1 - a) + 0.42 * a,
            -0.12 * (1 - a)
        )

        riflePivot.position = SCNVector3(
            0.04 * (1 - a) + 0.16 * a,
            1.08 * (1 - a) + 1.30 * a + sin(elapsed * 2.0) * 0.008,
            0.26 * (1 - a) + (0.34 - recoilZ) * a
        )
        riflePivot.eulerAngles = SCNVector3(
            0.34 * (1 - a) - recoilKick * 0.05 * a,
            -0.96 * (1 - a) + 0.0 * a,
            0.22 * (1 - a)
        )

        let e = flashTimer * 0.6
        for m in bodyMats {
            m.emission.contents = e > 0.02
                ? UIColor(red: CGFloat(e), green: CGFloat(e * 0.2), blue: CGFloat(e * 0.1), alpha: 1)
                : UIColor.black
        }
    }
}

// MARK: - Virtual Analog Joystick

private final class VirtualJoystickView: UIView {
    private let baseView = UIView()
    private let knobView = UIView()
    private var activeTouch: UITouch?
    var onChange: ((Float, Float, Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        baseView.backgroundColor = UIColor(white: 0.08, alpha: 0.56)
        baseView.layer.borderWidth = 1.5
        baseView.layer.borderColor = UIColor(white: 1.0, alpha: 0.24).cgColor
        baseView.isUserInteractionEnabled = false
        addSubview(baseView)

        knobView.backgroundColor = UIColor(white: 0.96, alpha: 0.86)
        knobView.layer.shadowColor = UIColor.black.cgColor
        knobView.layer.shadowOpacity = 0.35
        knobView.layer.shadowRadius = 4
        knobView.isUserInteractionEnabled = false
        addSubview(knobView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        baseView.frame = bounds
        baseView.layer.cornerRadius = bounds.width / 2
        let knobSize: CGFloat = bounds.width * 0.44
        if activeTouch == nil {
            knobView.frame = CGRect(
                x: (bounds.width - knobSize) / 2,
                y: (bounds.height - knobSize) / 2,
                width: knobSize,
                height: knobSize
            )
            knobView.layer.cornerRadius = knobSize / 2
        }
    }

    func reset() {
        activeTouch = nil
        let knobSize: CGFloat = bounds.width * 0.44
        knobView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        knobView.bounds = CGRect(x: 0, y: 0, width: knobSize, height: knobSize)
        onChange?(0, 0, false)
    }

    private func handlePoint(_ pt: CGPoint) {
        let cx = bounds.midX
        let cy = bounds.midY
        let maxR = bounds.width * 0.36
        var dx = pt.x - cx
        var dy = pt.y - cy
        let dist = hypot(dx, dy)
        if dist > maxR && dist > 0.001 {
            dx = dx / dist * maxR
            dy = dy / dist * maxR
        }
        knobView.center = CGPoint(x: cx + dx, y: cy + dy)
        let normX = Float(dx / max(1, maxR))
        let normY = Float(-dy / max(1, maxR))
        onChange?(normY, normX, dist > maxR * 0.88)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let t = touches.first else { return }
        activeTouch = t
        handlePoint(t.location(in: self))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        handlePoint(t.location(in: self))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = activeTouch, touches.contains(t) { reset() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = activeTouch, touches.contains(t) { reset() }
    }
}

// MARK: - Main Game View Controller

final class GameViewController: UIViewController {
    // Storage Keys
    private let loadoutKey = "tactical_fps_loadout_v1"
    private let hudKey = "tactical_fps_hud_v1"
    private let gfxKey = "tactical_fps_gfx_v1"

    // Persistent State
    private var loadout = LoadoutConfig()
    private var hudSettings = HudSettings()
    private var gfxSettings = GraphicsSettings()
    private var soundEnabled = true

    // Phase State
    private var phase: AppPhase = .lobby
    private var loadStartTime: CFTimeInterval = 0
    private let loadDelay: CFTimeInterval = 3.5

    // SceneKit
    private var sceneView: SCNView!
    private var scene = SCNScene()
    private var mapRoot = SCNNode()
    private var cameraNode = SCNNode()
    private var keyLight = SCNLight()
    private var keyLightNode = SCNNode()
    private var hemiLight = SCNLight()
    private var rimLight = SCNLight()
    private var viewmodelPivot = SCNNode()
    private var activeWeaponNode = SCNNode()
    private var fpMuzzlePoint = SCNNode()
    private var fpMuzzleFlash = SCNNode()
    private var fpArmLeft = SCNNode()
    private var fpArmRight = SCNNode()
    private var tracerContainer = SCNNode()

    // Map Geometry Data
    private var colliders: [MapCollider] = []
    private var patrolWaypoints: [SCNVector3] = []
    private var playerSpawns: [PlayerSpawnPoint] = []
    private var mapHalfSize: Float = 21.0
    private var bots: [BotEntity] = []
    private var botPose: BotPose = .patrol

    // Loop & Input
    private var displayLink: CADisplayLink?
    private var lastFrameTime: CFTimeInterval = 0
    private var elapsed: Float = 0
    private var lookTouch: UITouch?
    private var lastLookPoint: CGPoint = .zero
    private var moveFwd: Float = 0
    private var moveRight: Float = 0
    private var moveSprint = false
    private var isFiringHeld = false
    private var semiConsumed = false
    private var isAiming = false
    private var isCrouching = false
    private var isGrounded = true
    private var isReloading = false
    private var reloadTimer: Float = 0
    private var fireCooldown: Float = 0
    private var activeWeapon: WeaponId = .rifle
    private var ammoMap: [WeaponId: (ammo: Int, reserve: Int)] = [:]
    private var slashCombo = 0
    private var slashTimer: Float = 0
    private var recoilKick: Float = 0

    // Player Kinematics & Health
    private let eyeStand: Float = 1.62
    private let eyeCrouch: Float = 1.02
    private let eyeDead: Float = 0.42
    private var playerPos = SCNVector3(0, 1.62, 11.2)
    private var playerVelX: Float = 0
    private var playerVelZ: Float = 0
    private var verticalOffset: Float = 0
    private var verticalVel: Float = 0
    private var curEyeHeight: Float = 1.62
    private var yaw: Float = 0
    private var pitch: Float = -0.02
    private var targetYaw: Float = 0
    private var targetPitch: Float = -0.02
    private var playerHp: Int = 100
    private var playerAlive: Bool = true
    private var playerRespawnTimer: Float = 0
    private var damageFlashAlpha: Float = 0
    private var hitMarkerAlpha: Float = 0
    private var lastSpawnIdx: Int = -1
    private var kills: Int = 0

    // UI Containers
    private var lobbyContainer = UIView()
    private var lobbySummaryLabel = UILabel()
    private var mapButtons: [MapId: UIButton] = [:]
    private var charButtons: [CharacterId: UIButton] = [:]
    private var weaponLobbyButtons: [WeaponId: UIButton] = [:]
    private var botCountLobbyButtons: [Int: UIButton] = [:]

    private var loadingContainer = UIView()
    private var loadTitleLabel = UILabel()
    private var loadMetaLabel = UILabel()
    private var loadStageLabel = UILabel()
    private var loadProgressView = UIProgressView(progressViewStyle: .default)

    private var hudContainer = UIView()
    private var damageVignette = UIView()
    private var topInfoLabel = UILabel()
    private var centerNoticeLabel = UILabel()
    private var crosshairView = UIView()
    private var hitMarkerView = UILabel()
    private var optionsBtn = UIButton(type: .system)

    // Draggable HUD Controls
    private var joystick = VirtualJoystickView()
    private var weaponsBar = UIView()
    private var weaponHudBtns: [WeaponId: UIButton] = [:]
    private var crouchBtn = UIButton(type: .system)
    private var jumpBtn = UIButton(type: .system)
    private var reloadBtn = UIButton(type: .system)
    private var aimBtn = UIButton(type: .system)
    private var fireBtn = UIButton(type: .system)
    private var controlViews: [HudControlId: UIView] = [:]
    private var dragRecognizers: [HudControlId: UIPanGestureRecognizer] = [:]
    private var editLayout = false
    private var editBar = UIView()

    // Tabbed Options Drawer
    private var menuDrawer = UIView()
    private var menuOpen = false
    private var menuTabControl = UISegmentedControl(items: ["เกม", "HUD", "กราฟิก"])
    private var gameTabStack = UIStackView()
    private var hudTabStack = UIStackView()
    private var gfxTabStack = UIStackView()

    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)

    // MARK: Lifecycle

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: 0x0e1318)
        view.isMultipleTouchEnabled = true

        loadPersistedState()
        setupSceneView()
        setupHudOverlay()
        setupLobbyUI()
        setupLoadingUI()

        showPhase(.lobby)
        startDisplayLink()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sceneView.frame = view.bounds
        lobbyContainer.frame = view.bounds
        loadingContainer.frame = view.bounds
        hudContainer.frame = view.bounds
        damageVignette.frame = view.bounds
        crosshairView.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        hitMarkerView.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        centerNoticeLabel.frame = CGRect(x: 24, y: view.bounds.midY - 24, width: view.bounds.width - 48, height: 48)
        layoutHudControls()
        layoutOptionsDrawer()
    }

    deinit {
        displayLink?.invalidate()
    }

    // MARK: Persistence

    private func loadPersistedState() {
        let defaults = UserDefaults.standard
        if let d = defaults.data(forKey: loadoutKey), let decoded = try? JSONDecoder().decode(LoadoutConfig.self, from: d) {
            loadout = decoded
        }
        if let d = defaults.data(forKey: hudKey), let decoded = try? JSONDecoder().decode(HudSettings.self, from: d) {
            hudSettings = decoded
        }
        if let d = defaults.data(forKey: gfxKey), let decoded = try? JSONDecoder().decode(GraphicsSettings.self, from: d) {
            gfxSettings = decoded
        }
    }

    private func saveLoadout() {
        if let d = try? JSONEncoder().encode(loadout) { UserDefaults.standard.set(d, forKey: loadoutKey) }
    }
    private func saveHudSettings() {
        if let d = try? JSONEncoder().encode(hudSettings) { UserDefaults.standard.set(d, forKey: hudKey) }
    }
    private func saveGfxSettings() {
        if let d = try? JSONEncoder().encode(gfxSettings) { UserDefaults.standard.set(d, forKey: gfxKey) }
    }

    // MARK: Scene Setup

    private func setupSceneView() {
        sceneView = SCNView(frame: view.bounds)
        sceneView.scene = scene
        sceneView.isMultipleTouchEnabled = true
        sceneView.isUserInteractionEnabled = false // handled cleanly by controller touches
        sceneView.antialiasingMode = .multisampling2X
        view.addSubview(sceneView)

        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.05
        cameraNode.camera?.zFar = 220
        cameraNode.camera?.fieldOfView = 66
        cameraNode.eulerOrder = .yxz
        scene.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode

        cameraNode.addChildNode(viewmodelPivot)

        // Lights
        hemiLight.type = .ambient
        let hemiNode = SCNNode()
        hemiNode.light = hemiLight
        scene.rootNode.addChildNode(hemiNode)

        keyLight.type = .directional
        keyLight.shadowMode = .forward
        keyLight.shadowSampleCount = 4
        keyLight.shadowRadius = 2.0
        keyLightNode.light = keyLight
        scene.rootNode.addChildNode(keyLightNode)

        rimLight.type = .directional
        let rimNode = SCNNode()
        rimNode.light = rimLight
        rimNode.eulerAngles = SCNVector3(-0.35, Float.pi * 0.78, 0)
        scene.rootNode.addChildNode(rimNode)

        scene.rootNode.addChildNode(mapRoot)
        scene.rootNode.addChildNode(tracerContainer)

        applyGraphicsSettings()
    }

    private func applyGraphicsSettings() {
        let maxScale = UIScreen.main.scale
        let targetScale = CGFloat(clampFloat(gfxSettings.resolutionScale, 0.75, Float(max(1.5, maxScale))))
        sceneView.contentScaleFactor = targetScale
        keyLight.castsShadow = gfxSettings.shadowsEnabled
        let s = CGFloat(gfxSettings.shadowMapSize)
        keyLight.shadowMapSize = CGSize(width: s, height: s)
    }

    // MARK: Phase Flow

    private func showPhase(_ next: AppPhase) {
        phase = next
        lobbyContainer.isHidden = (next != .lobby)
        loadingContainer.isHidden = (next != .loading)
        hudContainer.isHidden = (next != .playing)
        sceneView.isHidden = (next == .lobby)

        if next == .lobby {
            menuOpen = false
            menuDrawer.isHidden = true
            editLayout = false
            editBar.isHidden = true
            resetTransientInputs()
            updateLobbySelectionUI()
        } else if next == .loading {
            loadStartTime = CACurrentMediaTime()
            let map = loadout.mapId
            loadTitleLabel.text = map.name
            loadMetaLabel.text = "\(loadout.characterId.name) · \(loadout.weaponId.displayName) · บอท \(loadout.botCount) ตัว"
            loadStageLabel.text = "กำลังสร้างแผนที่และสิ่งกีดขวาง..."
            loadProgressView.progress = 0.02
            buildMatch()
        } else if next == .playing {
            applyHudSettings()
            updateTopHud()
        }
    }

    private func startDisplayLink() {
        displayLink?.invalidate()
        lastFrameTime = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(onFrame(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    // MARK: Match Builder (4 Maps + Multi-Spawn + Character Hands)

    private func buildMatch() {
        // Clear previous map & bots
        mapRoot.childNodes.forEach { $0.removeFromParentNode() }
        tracerContainer.childNodes.forEach { $0.removeFromParentNode() }
        bots.forEach { $0.root.removeFromParentNode() }
        bots.removeAll()
        colliders.removeAll()
        patrolWaypoints.removeAll()
        playerSpawns.removeAll()

        kills = 0
        playerHp = 100
        playerAlive = true
        playerRespawnTimer = 0
        damageFlashAlpha = 0
        hitMarkerAlpha = 0
        isCrouching = false
        isGrounded = true
        isAiming = false
        isReloading = false
        activeWeapon = loadout.weaponId
        for w in WeaponId.allCases {
            ammoMap[w] = (w.maxAmmo, w.startReserve)
        }

        buildMapGeometry(loadout.mapId)
        buildFirstPersonRig(character: loadout.characterId)
        selectWeapon(loadout.weaponId, playSound: false)

        // Pick randomized initial player spawn
        lastSpawnIdx = -1
        let sp = pickPlayerSpawn()
        playerPos = SCNVector3(sp.x, eyeStand, sp.z)
        yaw = sp.yaw
        targetYaw = sp.yaw
        pitch = -0.02
        targetPitch = -0.02
        curEyeHeight = eyeStand
        verticalOffset = 0
        verticalVel = 0

        // Spawn bots
        syncBotCount(loadout.botCount)
        applyGraphicsSettings()
        updateTopHud()
    }

    private func addSolidBox(cx: Float, cz: Float, w: Float, h: Float, d: Float, color: Int, baseY: Float = 0, collide: Bool = true, blocksBullet: Bool = true) {
        let geo = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0.02)
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor(hex: color)
        mat.roughness.contents = 0.85
        geo.materials = [mat]

        let node = SCNNode(geometry: geo)
        node.position = SCNVector3(cx, baseY + h / 2.0, cz)
        node.castsShadow = true
        node.name = blocksBullet ? "MapSolid" : "MapDecor"
        mapRoot.addChildNode(node)

        if collide {
            colliders.append(MapCollider(minX: cx - w / 2, maxX: cx + w / 2, minZ: cz - d / 2, maxZ: cz + d / 2))
        }
    }

    private func buildMapGeometry(_ id: MapId) {
        let half: Float
        let groundColor: Int
        let wallColor: Int
        let skyColor: Int
        let fogDensity: CGFloat

        switch id {
        case .shoothouse:
            half = 22
            groundColor = 0x7a8084
            wallColor = 0x9aa0a4
            skyColor = 0xd5dde4
            fogDensity = 0.011
            hemiLight.color = UIColor(hex: 0xcce0f5)
            hemiLight.intensity = 520
            keyLight.color = UIColor(hex: 0xfff1dc)
            keyLight.intensity = 1150
            keyLightNode.eulerAngles = SCNVector3(-0.85, 0.65, 0)
            rimLight.color = UIColor(hex: 0xa8c8ea)
            rimLight.intensity = 340

            // Containers & shoothouse
            addSolidBox(cx: -10.5, cz: 4.8, w: 2.5, h: 2.6, d: 6.2, color: 0x4e5c45)
            addSolidBox(cx: -13.8, cz: -3.5, w: 2.5, h: 2.6, d: 6.2, color: 0x415668)
            addSolidBox(cx: -13.8, cz: -3.5, w: 2.5, h: 2.4, d: 6.2, color: 0x7c4338, baseY: 2.6, collide: false)
            addSolidBox(cx: -9.5, cz: -13.2, w: 6.2, h: 2.6, d: 2.5, color: 0x4e5c45)
            addSolidBox(cx: -3.6, cz: 6.6, w: 3.0, h: 1.15, d: 0.7, color: 0xb4b1a6)
            addSolidBox(cx: 3.6, cz: 6.6, w: 3.0, h: 1.15, d: 0.7, color: 0xb4b1a6)
            addSolidBox(cx: -4.8, cz: -0.6, w: 1.35, h: 1.35, d: 1.35, color: 0x9c7d56)
            addSolidBox(cx: 4.8, cz: -4.8, w: 1.35, h: 1.35, d: 1.35, color: 0x9c7d56)
            addSolidBox(cx: 0, cz: -8.8, w: 3.4, h: 1.15, d: 0.7, color: 0xb4b1a6)
            addSolidBox(cx: 8.4, cz: 2.2, w: 2.8, h: 2.9, d: 0.5, color: wallColor)
            addSolidBox(cx: 14.6, cz: 2.2, w: 3.6, h: 2.9, d: 0.5, color: wallColor)
            addSolidBox(cx: 7.2, cz: -1.8, w: 0.5, h: 2.9, d: 3.6, color: wallColor)
            addSolidBox(cx: 7.2, cz: -8.0, w: 0.5, h: 2.9, d: 3.4, color: wallColor)
            addSolidBox(cx: 11.8, cz: -9.8, w: 9.2, h: 2.9, d: 0.5, color: wallColor)
            addSolidBox(cx: 0, cz: -17.6, w: 8.8, h: 3.2, d: 3.8, color: wallColor)
            addSolidBox(cx: 11.5, cz: 15.2, w: 5.4, h: 2.6, d: 2.4, color: 0x7c4338)

            patrolWaypoints = [
                SCNVector3(0, 0, 1.5), SCNVector3(2.6, 0, -2.0), SCNVector3(2.2, 0, -5.6),
                SCNVector3(-2.4, 0, -5.6), SCNVector3(-2.6, 0, -2.0), SCNVector3(-1.4, 0, 2.8),
                SCNVector3(2.0, 0, 3.2), SCNVector3(0, 0, -1.2)
            ]
            playerSpawns = [
                PlayerSpawnPoint(x: 0, z: 11.2, yaw: 0),
                PlayerSpawnPoint(x: -16.5, z: 13.5, yaw: -0.68),
                PlayerSpawnPoint(x: 16.8, z: 9.8, yaw: 0.72),
                PlayerSpawnPoint(x: 17.5, z: -14.2, yaw: 2.35),
                PlayerSpawnPoint(x: -17.2, z: -14.5, yaw: -2.4),
                PlayerSpawnPoint(x: 0, z: -12.6, yaw: Float.pi)
            ]

        case .desert:
            half = 24
            groundColor = 0xcbb086
            wallColor = 0xc9b086
            skyColor = 0xe6d4b5
            fogDensity = 0.012
            hemiLight.color = UIColor(hex: 0xf7e6c4)
            hemiLight.intensity = 560
            keyLight.color = UIColor(hex: 0xffe4b5)
            keyLight.intensity = 1280
            keyLightNode.eulerAngles = SCNVector3(-0.78, 0.85, 0)
            rimLight.color = UIColor(hex: 0x9cc0e0)
            rimLight.intensity = 280

            addSolidBox(cx: 0, cz: 0, w: 5.2, h: 1.35, d: 5.2, color: wallColor)
            addSolidBox(cx: 0, cz: 0, w: 2.2, h: 2.3, d: 2.2, color: 0x9b8562, baseY: 1.35, collide: false)
            addSolidBox(cx: 0, cz: 0, w: 5.8, h: 0.16, d: 5.8, color: 0xb05336, baseY: 3.7, collide: false, blocksBullet: false)
            addSolidBox(cx: -11.5, cz: 6.8, w: 5.4, h: 2.8, d: 0.7, color: wallColor)
            addSolidBox(cx: -14.0, cz: 9.2, w: 0.7, h: 2.8, d: 5.2, color: wallColor)
            addSolidBox(cx: 11.5, cz: 6.8, w: 5.4, h: 2.8, d: 0.7, color: wallColor)
            addSolidBox(cx: 14.0, cz: 9.2, w: 0.7, h: 2.8, d: 5.2, color: wallColor)
            addSolidBox(cx: -11.2, cz: -8.5, w: 2.6, h: 2.6, d: 6.2, color: 0xa68b60)
            addSolidBox(cx: 11.2, cz: -8.5, w: 2.6, h: 2.6, d: 6.2, color: 0x8b4f39)
            addSolidBox(cx: -5.8, cz: 10.5, w: 3.4, h: 1.15, d: 0.7, color: 0xc9b38b)
            addSolidBox(cx: 5.8, cz: 10.5, w: 3.4, h: 1.15, d: 0.7, color: 0xc9b38b)
            addSolidBox(cx: 0, cz: -18.8, w: 4.4, h: 6.4, d: 4.4, color: wallColor)

            patrolWaypoints = [
                SCNVector3(-4.8, 0, 4.8), SCNVector3(4.8, 0, 4.8), SCNVector3(5.2, 0, -4.8),
                SCNVector3(-5.2, 0, -4.8), SCNVector3(0, 0, -8.5), SCNVector3(0, 0, 8.2),
                SCNVector3(-7.2, 0, 1.8), SCNVector3(7.2, 0, -1.8)
            ]
            playerSpawns = [
                PlayerSpawnPoint(x: 0, z: 16.5, yaw: 0),
                PlayerSpawnPoint(x: -18.5, z: 16.5, yaw: -0.78),
                PlayerSpawnPoint(x: 18.5, z: 16.5, yaw: 0.78),
                PlayerSpawnPoint(x: -18.5, z: -16.5, yaw: -2.35),
                PlayerSpawnPoint(x: 18.5, z: -16.5, yaw: 2.35),
                PlayerSpawnPoint(x: 0, z: -13.5, yaw: Float.pi)
            ]

        case .warehouse:
            half = 23
            groundColor = 0x626a72
            wallColor = 0x6f7982
            skyColor = 0xc6d2dc
            fogDensity = 0.011
            hemiLight.color = UIColor(hex: 0xd0e2f0)
            hemiLight.intensity = 540
            keyLight.color = UIColor(hex: 0xeef4fa)
            keyLight.intensity = 1050
            keyLightNode.eulerAngles = SCNVector3(-0.92, -0.58, 0)
            rimLight.color = UIColor(hex: 0xa4bdd4)
            rimLight.intensity = 320

            addSolidBox(cx: -7.8, cz: 5.2, w: 2.5, h: 2.6, d: 6.2, color: 0x2d5a7c)
            addSolidBox(cx: -7.8, cz: 5.2, w: 2.5, h: 2.4, d: 6.2, color: 0xb07228, baseY: 2.6, collide: false)
            addSolidBox(cx: 7.8, cz: -5.2, w: 2.5, h: 2.6, d: 6.2, color: 0xb07228)
            addSolidBox(cx: 7.8, cz: -5.2, w: 2.5, h: 2.4, d: 6.2, color: 0x2d5a7c, baseY: 2.6, collide: false)
            addSolidBox(cx: -7.8, cz: -7.8, w: 2.5, h: 2.6, d: 6.2, color: 0x7d3733)
            addSolidBox(cx: 7.8, cz: 7.8, w: 2.5, h: 2.6, d: 6.2, color: 0x7d3733)
            addSolidBox(cx: -16.2, cz: 0, w: 2.5, h: 2.6, d: 6.8, color: 0x2d5a7c)
            addSolidBox(cx: 16.2, cz: 0, w: 2.5, h: 2.6, d: 6.8, color: 0x2d5a7c)
            addSolidBox(cx: 0, cz: 0, w: 2.1, h: 1.35, d: 2.1, color: 0x9c7d56)
            addSolidBox(cx: 0, cz: 0, w: 1.3, h: 1.1, d: 1.3, color: 0x9c7d56, baseY: 1.35, collide: false)
            addSolidBox(cx: -3.8, cz: 12.2, w: 3.0, h: 1.15, d: 0.7, color: 0x8f9aa4)
            addSolidBox(cx: 3.8, cz: -12.2, w: 3.0, h: 1.15, d: 0.7, color: 0x8f9aa4)
            for gz: Float in [-8, 8] {
                addSolidBox(cx: 0, cz: gz, w: 37.6, h: 0.6, d: 0.7, color: 0x30363c, baseY: 6.8, collide: false, blocksBullet: false)
            }

            patrolWaypoints = [
                SCNVector3(-3.5, 0, 4.5), SCNVector3(3.5, 0, -4.5), SCNVector3(0, 0, 7.2),
                SCNVector3(0, 0, -7.2), SCNVector3(-4.2, 0, -5.2), SCNVector3(4.2, 0, 5.2),
                SCNVector3(-12.2, 0, 0), SCNVector3(12.2, 0, 0)
            ]
            playerSpawns = [
                PlayerSpawnPoint(x: 0, z: 16.5, yaw: 0),
                PlayerSpawnPoint(x: -12.5, z: 16.2, yaw: -0.45),
                PlayerSpawnPoint(x: 12.5, z: 16.2, yaw: 0.45),
                PlayerSpawnPoint(x: 0, z: -16.5, yaw: Float.pi),
                PlayerSpawnPoint(x: -12.5, z: -16.2, yaw: -2.6),
                PlayerSpawnPoint(x: 12.5, z: -16.2, yaw: 2.6)
            ]

        case .nightCompound:
            half = 22
            groundColor = 0x343c44
            wallColor = 0x545d68
            skyColor = 0x1d2733
            fogDensity = 0.018
            hemiLight.color = UIColor(hex: 0x5c7696)
            hemiLight.intensity = 340
            keyLight.color = UIColor(hex: 0xaec8e8)
            keyLight.intensity = 520
            keyLightNode.eulerAngles = SCNVector3(-0.85, 0.55, 0)
            rimLight.color = UIColor(hex: 0xffc67d)
            rimLight.intensity = 220

            addSolidBox(cx: -4.4, cz: 3.8, w: 1.8, h: 3.0, d: 1.8, color: wallColor)
            addSolidBox(cx: 4.4, cz: 3.8, w: 1.8, h: 3.0, d: 1.8, color: wallColor)
            addSolidBox(cx: -4.4, cz: -4.4, w: 1.8, h: 3.0, d: 1.8, color: wallColor)
            addSolidBox(cx: 4.4, cz: -4.4, w: 1.8, h: 3.0, d: 1.8, color: wallColor)
            addSolidBox(cx: 0, cz: 2.2, w: 3.2, h: 1.15, d: 0.7, color: 0x4f5862)
            addSolidBox(cx: 0, cz: -5.8, w: 3.2, h: 1.15, d: 0.7, color: 0x4f5862)
            addSolidBox(cx: -11.8, cz: 0, w: 2.5, h: 2.6, d: 6.4, color: 0x2d3834)
            addSolidBox(cx: 11.8, cz: 0, w: 2.5, h: 2.6, d: 6.4, color: 0x283647)
            addSolidBox(cx: -10.2, cz: -11.5, w: 5.8, h: 2.6, d: 2.5, color: 0x283647)
            addSolidBox(cx: 10.2, cz: 11.5, w: 5.8, h: 2.6, d: 2.5, color: 0x2d3834)

            // Warm floodlight pools for clear night readability
            for pos in [SCNVector3(-14, 6, -14), SCNVector3(14, 6, 14), SCNVector3(0, 4.5, 0)] {
                let pLight = SCNLight()
                pLight.type = .omni
                pLight.color = UIColor(hex: 0xffd292)
                pLight.intensity = 780
                pLight.attenuationEndDistance = 26
                let pn = SCNNode()
                pn.light = pLight
                pn.position = pos
                mapRoot.addChildNode(pn)
            }

            patrolWaypoints = [
                SCNVector3(0, 0, -1.8), SCNVector3(-2.2, 0, 0.2), SCNVector3(2.2, 0, 0.2),
                SCNVector3(0, 0, 5.2), SCNVector3(0, 0, -8.8), SCNVector3(-7.2, 0, -4.5),
                SCNVector3(7.2, 0, 4.5), SCNVector3(-7.2, 0, 1.8)
            ]
            playerSpawns = [
                PlayerSpawnPoint(x: 0, z: 14.2, yaw: 0),
                PlayerSpawnPoint(x: -15.8, z: 13.8, yaw: -0.68),
                PlayerSpawnPoint(x: 15.8, z: -13.8, yaw: 2.45),
                PlayerSpawnPoint(x: -15.8, z: -13.8, yaw: -2.45),
                PlayerSpawnPoint(x: 16.2, z: 5.8, yaw: 1.25),
                PlayerSpawnPoint(x: 0, z: -14.5, yaw: Float.pi)
            ]
        }

        mapHalfSize = half - 0.9
        scene.background.contents = UIColor(hex: skyColor)
        scene.fogColor = UIColor(hex: skyColor)
        scene.fogDensityExponent = fogDensity
        scene.fogStartDistance = 14
        scene.fogEndDistance = id.isNight ? 62 : 95

        // Ground
        let floor = SCNFloor()
        floor.reflectivity = 0
        let fMat = SCNMaterial()
        fMat.diffuse.contents = UIColor(hex: groundColor)
        fMat.roughness.contents = 0.92
        floor.materials = [fMat]
        let floorNode = SCNNode(geometry: floor)
        floorNode.name = "MapSolid"
        mapRoot.addChildNode(floorNode)

        // Perimeter walls
        addSolidBox(cx: 0, cz: -half, w: half * 2 + 0.8, h: 4.0, d: 0.7, color: wallColor)
        addSolidBox(cx: 0, cz: half, w: half * 2 + 0.8, h: 4.0, d: 0.7, color: wallColor)
        addSolidBox(cx: -half, cz: 0, w: 0.7, h: 4.0, d: half * 2, color: wallColor)
        addSolidBox(cx: half, cz: 0, w: 0.7, h: 4.0, d: half * 2, color: wallColor)
    }

    private func buildFirstPersonRig(character: CharacterId) {
        viewmodelPivot.childNodes.forEach { $0.removeFromParentNode() }

        let sleeveMat = SCNMaterial()
        sleeveMat.diffuse.contents = UIColor(hex: character.sleeveHex)
        sleeveMat.roughness.contents = 0.88

        let skinMat = SCNMaterial()
        skinMat.diffuse.contents = UIColor(hex: character.skinHex)
        skinMat.roughness.contents = 0.65

        let gloveMat = SCNMaterial()
        gloveMat.diffuse.contents = UIColor(hex: character.gloveHex)
        gloveMat.roughness.contents = 0.6

        func makeArm(isLeft: Bool) -> SCNNode {
            let root = SCNNode()
            let sleeve = SCNNode(geometry: SCNBox(width: 0.085, height: 0.08, length: 0.34, chamferRadius: 0.02))
            sleeve.geometry?.materials = [sleeveMat]
            sleeve.position = SCNVector3(0, -0.02, 0.22)
            root.addChildNode(sleeve)

            let wrist = SCNNode(geometry: SCNBox(width: 0.068, height: 0.064, length: 0.08, chamferRadius: 0.015))
            wrist.geometry?.materials = [skinMat]
            wrist.position = SCNVector3(0, -0.01, 0.04)
            root.addChildNode(wrist)

            let hand = SCNNode(geometry: SCNBox(width: 0.072, height: 0.068, length: 0.11, chamferRadius: 0.02))
            hand.geometry?.materials = [gloveMat]
            hand.position = SCNVector3(0, -0.005, -0.03)
            root.addChildNode(hand)

            root.position = isLeft ? SCNVector3(-0.18, -0.14, -0.18) : SCNVector3(0.20, -0.16, -0.12)
            root.eulerAngles = isLeft ? SCNVector3(0.18, -0.35, 0) : SCNVector3(0.08, 0.12, 0)
            return root
        }

        fpArmLeft = makeArm(isLeft: true)
        fpArmRight = makeArm(isLeft: false)
        viewmodelPivot.addChildNode(fpArmLeft)
        viewmodelPivot.addChildNode(fpArmRight)
        viewmodelPivot.addChildNode(activeWeaponNode)

        let flashMat = SCNMaterial()
        flashMat.diffuse.contents = UIColor(hex: 0xffe094)
        flashMat.emission.contents = UIColor(hex: 0xffa838)
        let fGeo = SCNSphere(radius: 0.06)
        fGeo.materials = [flashMat]
        fpMuzzleFlash = SCNNode(geometry: fGeo)
        fpMuzzleFlash.isHidden = true
        viewmodelPivot.addChildNode(fpMuzzleFlash)
        viewmodelPivot.addChildNode(fpMuzzlePoint)
    }

    private func selectWeapon(_ w: WeaponId, playSound: Bool = true) {
        activeWeapon = w
        isAiming = false
        isReloading = false
        reloadTimer = 0
        fireCooldown = 0.2

        activeWeaponNode.childNodes.forEach { $0.removeFromParentNode() }
        let gunDark = SCNMaterial()
        gunDark.diffuse.contents = UIColor(hex: 0x24292e)
        gunDark.metalness.contents = 0.78
        gunDark.roughness.contents = 0.34

        let metalSilver = SCNMaterial()
        metalSilver.diffuse.contents = UIColor(hex: 0xaab2ba)
        metalSilver.metalness.contents = 0.92
        metalSilver.roughness.contents = 0.22

        switch w {
        case .rifle:
            let body = SCNNode(geometry: SCNBox(width: 0.055, height: 0.09, length: 0.42, chamferRadius: 0.01))
            body.geometry?.materials = [gunDark]
            let barrel = SCNNode(geometry: SCNCylinder(radius: 0.012, height: 0.30))
            barrel.geometry?.materials = [gunDark]
            barrel.eulerAngles.x = Float.pi / 2
            barrel.position = SCNVector3(0, 0.02, -0.34)
            let optic = SCNNode(geometry: SCNBox(width: 0.04, height: 0.042, length: 0.08, chamferRadius: 0.008))
            optic.geometry?.materials = [gunDark]
            optic.position = SCNVector3(0, 0.065, -0.02)
            activeWeaponNode.addChildNode(body)
            activeWeaponNode.addChildNode(barrel)
            activeWeaponNode.addChildNode(optic)
            fpMuzzlePoint.position = SCNVector3(0.18, -0.10, -0.78)
            fpMuzzleFlash.position = fpMuzzlePoint.position
            fpArmLeft.isHidden = false
            fpArmLeft.position = SCNVector3(-0.02, -0.15, -0.42)

        case .pistol:
            let slide = SCNNode(geometry: SCNBox(width: 0.036, height: 0.046, length: 0.22, chamferRadius: 0.008))
            slide.geometry?.materials = [gunDark]
            let grip = SCNNode(geometry: SCNBox(width: 0.032, height: 0.11, length: 0.046, chamferRadius: 0.008))
            grip.geometry?.materials = [gunDark]
            grip.position = SCNVector3(0, -0.07, 0.07)
            grip.eulerAngles.x = 0.22
            activeWeaponNode.addChildNode(slide)
            activeWeaponNode.addChildNode(grip)
            fpMuzzlePoint.position = SCNVector3(0.16, -0.10, -0.52)
            fpMuzzleFlash.position = fpMuzzlePoint.position
            fpArmLeft.isHidden = true

        case .shotgun:
            let body = SCNNode(geometry: SCNBox(width: 0.062, height: 0.085, length: 0.44, chamferRadius: 0.012))
            body.geometry?.materials = [gunDark]
            let barrel = SCNNode(geometry: SCNCylinder(radius: 0.018, height: 0.36))
            barrel.geometry?.materials = [metalSilver]
            barrel.eulerAngles.x = Float.pi / 2
            barrel.position = SCNVector3(0, 0.02, -0.36)
            activeWeaponNode.addChildNode(body)
            activeWeaponNode.addChildNode(barrel)
            fpMuzzlePoint.position = SCNVector3(0.18, -0.10, -0.82)
            fpMuzzleFlash.position = fpMuzzlePoint.position
            fpArmLeft.isHidden = false
            fpArmLeft.position = SCNVector3(-0.02, -0.16, -0.44)

        case .knife:
            let handle = SCNNode(geometry: SCNBox(width: 0.03, height: 0.036, length: 0.14, chamferRadius: 0.008))
            handle.geometry?.materials = [gunDark]
            let guardNode = SCNNode(geometry: SCNBox(width: 0.025, height: 0.078, length: 0.018, chamferRadius: 0.004))
            guardNode.geometry?.materials = [gunDark]
            guardNode.position = SCNVector3(0, 0, -0.075)
            let blade = SCNNode(geometry: SCNBox(width: 0.008, height: 0.032, length: 0.22, chamferRadius: 0.002))
            blade.geometry?.materials = [metalSilver]
            blade.position = SCNVector3(0, 0.006, -0.19)
            activeWeaponNode.addChildNode(handle)
            activeWeaponNode.addChildNode(guardNode)
            activeWeaponNode.addChildNode(blade)
            fpArmLeft.isHidden = true
        }

        if playSound { AudioServicesPlaySystemSound(1104) }
        for (id, btn) in weaponHudBtns {
            btn.backgroundColor = id == w ? UIColor(hex: 0xe06a26) : UIColor(white: 1, alpha: 0.06)
            btn.setTitleColor(id == w ? .white : UIColor(white: 0.85, alpha: 1), for: .normal)
        }
        reloadBtn.isHidden = w.isMelee && !editLayout
        aimBtn.isHidden = w.isMelee && !editLayout
        fireBtn.setTitle(w.isMelee ? "ฟัน" : "ยิง", for: .normal)
        updateTopHud()
    }

    // MARK: Spawning & Collisions

    private func pickPlayerSpawn() -> PlayerSpawnPoint {
        guard !playerSpawns.isEmpty else { return PlayerSpawnPoint(x: 0, z: 10, yaw: 0) }
        var bestList: [(sp: PlayerSpawnPoint, idx: Int, score: Float)] = []
        for (i, sp) in playerSpawns.enumerated() {
            var minBotDist: Float = 999
            for b in bots where b.alive {
                let d = hypot(sp.x - b.position.x, sp.z - b.position.z)
                if d < minBotDist { minBotDist = d }
            }
            let samePenalty: Float = (i == lastSpawnIdx) ? -25 : 0
            let jitter = Float.random(in: 0...8)
            bestList.append((sp, i, minBotDist + samePenalty + jitter))
        }
        bestList.sort { $0.score > $1.score }
        let pick = bestList[Int.random(in: 0..<min(3, bestList.count))]
        lastSpawnIdx = pick.idx
        return pick.sp
    }

    private func resolveCollision(_ pos: inout SCNVector3, radius: Float) {
        for c in colliders {
            let nx = clampFloat(pos.x, c.minX, c.maxX)
            let nz = clampFloat(pos.z, c.minZ, c.maxZ)
            let dx = pos.x - nx
            let dz = pos.z - nz
            let distSq = dx * dx + dz * dz
            if distSq < radius * radius {
                if distSq > 0.00001 {
                    let dist = sqrt(distSq)
                    let push = (radius - dist) / dist
                    pos.x += dx * push
                    pos.z += dz * push
                } else {
                    pos.z = c.maxZ + radius
                }
            }
        }
        pos.x = clampFloat(pos.x, -mapHalfSize, mapHalfSize)
        pos.z = clampFloat(pos.z, -mapHalfSize, mapHalfSize)
    }

    private func syncBotCount(_ count: Int) {
        let target = max(1, min(6, count))
        loadout.botCount = target
        while bots.count < target {
            let idx = bots.count
            let wp = patrolWaypoints.isEmpty ? SCNVector3(0, 0, 0) : patrolWaypoints[idx % patrolWaypoints.count]
            let bot = BotEntity(index: idx, spawn: wp, showHpBar: hudSettings.showBotHpBars)
            scene.rootNode.addChildNode(bot.root)
            bots.append(bot)
        }
        while bots.count > target {
            bots.removeLast().root.removeFromParentNode()
        }
        updateTopHud()
    }

    // MARK: Combat

    private func fireShot() {
        guard playerAlive, !isReloading else { return }

        if activeWeapon.isMelee {
            fireCooldown = activeWeapon.cooldown
            semiConsumed = true
            slashTimer = 1.0
            slashCombo = (slashCombo + 1) % 3
            if soundEnabled { AudioServicesPlaySystemSound(1105) }
            impactMedium.impactOccurred()

            // Forward melee ray check
            let from = cameraNode.position
            let fwd = forwardVector(yaw: yaw, pitch: pitch)
            let to = SCNVector3(from.x + fwd.x * 3.0, from.y + fwd.y * 3.0, from.z + fwd.z * 3.0)
            checkHitRay(from: from, to: to, dmg: activeWeapon.damage, headDmg: activeWeapon.headshotDamage, isMelee: true)
            return
        }

        guard var st = ammoMap[activeWeapon] else { return }
        if st.ammo <= 0 {
            triggerReload()
            return
        }
        st.ammo -= 1
        ammoMap[activeWeapon] = st
        fireCooldown = activeWeapon.cooldown
        if !activeWeapon.isAuto { semiConsumed = true }

        recoilKick = 1.0
        targetPitch = clampFloat(targetPitch + activeWeapon.recoilPitch * (isAiming ? 0.55 : 1.0), -1.35, 1.35)
        fpMuzzleFlash.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.fpMuzzleFlash.isHidden = true
        }
        if soundEnabled { AudioServicesPlaySystemSound(1104) }
        impactLight.impactOccurred()

        let from = cameraNode.position
        var endPos = SCNVector3(from.x, from.y, from.z - 25)
        for _ in 0..<activeWeapon.pellets {
            let sp = activeWeapon.spread * (isAiming ? 0.45 : 1.0) * (isCrouching ? 0.72 : 1.0)
            let ry = yaw + Float.random(in: -sp...sp)
            let rp = pitch + Float.random(in: -sp...sp)
            let dir = forwardVector(yaw: ry, pitch: rp)
            let to = SCNVector3(from.x + dir.x * 65, from.y + dir.y * 65, from.z + dir.z * 65)
            if let hitPt = checkHitRay(from: from, to: to, dmg: activeWeapon.damage, headDmg: activeWeapon.headshotDamage, isMelee: false) {
                endPos = hitPt
            } else {
                endPos = to
            }
        }
        spawnTracer(from: fpMuzzlePoint.worldPosition, to: endPos, color: 0xffe094)

        if st.ammo == 0 && st.reserve > 0 {
            triggerReload()
        }
        updateTopHud()
    }

    @discardableResult
    private func checkHitRay(from: SCNVector3, to: SCNVector3, dmg: Int, headDmg: Int, isMelee: Bool) -> SCNVector3? {
        let hits = scene.rootNode.hitTestWithSegment(
            from: from,
            to: to,
            options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue]
        )
        for hit in hits {
            let name = hit.node.name ?? ""
            if name == "MapSolid" { return hit.worldCoordinates }
            if name.hasPrefix("bot_") {
                let parts = name.split(separator: "_")
                if parts.count == 3, let idx = Int(parts[2]), idx < bots.count {
                    let bot = bots[idx]
                    if bot.alive {
                        let isHead = (parts[1] == "head")
                        damageBot(bot, amount: isHead ? headDmg : dmg, isHead: isHead)
                        return hit.worldCoordinates
                    }
                }
            }
        }
        return nil
    }

    private func damageBot(_ bot: BotEntity, amount: Int, isHead: Bool) {
        bot.hp = max(0, bot.hp - amount)
        bot.flinchTimer = 1.0
        bot.flashTimer = 1.0
        bot.losTimer = max(bot.losTimer, 1.8)
        hitMarkerAlpha = 1.0
        hitMarkerView.textColor = isHead ? UIColor(hex: 0xff453a) : .white
        bot.updateHpBar(visible: hudSettings.showBotHpBars)
        if soundEnabled { AudioServicesPlaySystemSound(isHead ? 1057 : 1103) }

        if bot.hp <= 0 {
            bot.alive = false
            bot.respawnTimer = 2.6
            bot.deathProgress = 0
            bot.aimBlend = 0
            bot.curSpeed = 0
            kills += 1
        }
        updateTopHud()
    }

    private func damagePlayer(_ amount: Int) {
        guard playerAlive else { return }
        playerHp = max(0, playerHp - amount)
        damageFlashAlpha = min(1.0, damageFlashAlpha + 0.72)
        if soundEnabled { AudioServicesPlaySystemSound(1519) }
        if playerHp <= 0 {
            playerAlive = false
            playerRespawnTimer = 2.5
            isFiringHeld = false
            isAiming = false
            isReloading = false
            damageFlashAlpha = 1.0
        }
        updateTopHud()
    }

    private func hasLineOfSight(from bot: BotEntity) -> Bool {
        let dx = playerPos.x - bot.position.x
        let dz = playerPos.z - bot.position.z
        let dist = hypot(dx, dz)
        if dist > 26 || dist < 0.4 { return false }

        let botEye = SCNVector3(bot.position.x, 1.48, bot.position.z)
        let pEye = SCNVector3(playerPos.x, curEyeHeight + verticalOffset - 0.14, playerPos.z)
        let hits = scene.rootNode.hitTestWithSegment(
            from: botEye,
            to: pEye,
            options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue]
        )
        for h in hits {
            if h.node.name == "MapSolid" { return false }
        }
        return true
    }

    private func spawnTracer(from: SCNVector3, to: SCNVector3, color: Int) {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let dz = to.z - from.z
        let len = sqrt(dx * dx + dy * dy + dz * dz)
        guard len > 0.2 else { return }

        let cyl = SCNCylinder(radius: 0.01, height: CGFloat(len))
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor(hex: color, alpha: 0.85)
        mat.lightingModel = .constant
        cyl.materials = [mat]

        let mesh = SCNNode(geometry: cyl)
        mesh.eulerAngles.x = Float.pi / 2

        let pivot = SCNNode()
        pivot.position = SCNVector3((from.x + to.x) * 0.5, (from.y + to.y) * 0.5, (from.z + to.z) * 0.5)
        pivot.addChildNode(mesh)
        pivot.look(at: to)
        tracerContainer.addChildNode(pivot)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            pivot.removeFromParentNode()
        }
    }

    private func triggerReload() {
        guard playerAlive, !activeWeapon.isMelee, !isReloading else { return }
        guard let st = ammoMap[activeWeapon], st.ammo < activeWeapon.maxAmmo, st.reserve > 0 else { return }
        isReloading = true
        reloadTimer = activeWeapon.reloadDuration
        if soundEnabled { AudioServicesPlaySystemSound(1106) }
        updateTopHud()
    }

    private func forwardVector(yaw: Float, pitch: Float) -> SCNVector3 {
        let cp = cos(pitch)
        return SCNVector3(-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)
    }

    // MARK: Frame Loop (CADisplayLink - Main Thread Safe)

    @objc private func onFrame(_ link: CADisplayLink) {
        let now = link.timestamp
        let rawDt = Float(now - lastFrameTime)
        lastFrameTime = now
        let dt = rawDt.isFinite ? clampFloat(rawDt, 0, 0.05) : 0.016
        elapsed += dt

        if phase == .loading {
            let p = Float((CACurrentMediaTime() - loadStartTime) / loadDelay)
            let clamped = clampFloat(p, 0, 1)
            loadProgressView.progress = clamped
            if clamped < 0.3 {
                loadStageLabel.text = "กำลังสร้างแผนที่และสิ่งกีดขวาง..."
            } else if clamped < 0.65 {
                loadStageLabel.text = "กำลังจัดวางจุดเกิดและบอท..."
            } else if clamped < 0.92 {
                loadStageLabel.text = "กำลังเตรียมตัวละครและอาวุธ..."
            } else {
                loadStageLabel.text = "พร้อมเข้าสู่สนาม"
            }
            if p >= 1.0 {
                showPhase(.playing)
            }
            return
        }

        guard phase == .playing else { return }
        stepSimulation(dt)
    }

    private func stepSimulation(_ dt: Float) {
        // Player death & respawn at random safe point
        if !playerAlive {
            playerRespawnTimer -= dt
            curEyeHeight = dampFloat(curEyeHeight, eyeDead, 6, dt)
            cameraNode.position = SCNVector3(playerPos.x, curEyeHeight, playerPos.z)
            cameraNode.eulerAngles = SCNVector3(pitch, yaw, 0.18)
            centerNoticeLabel.isHidden = false
            centerNoticeLabel.text = "คุณถูกกำจัด · เกิดใหม่ใน \(max(0, Int(ceil(playerRespawnTimer))))s"
            if playerRespawnTimer <= 0 {
                let sp = pickPlayerSpawn()
                playerPos = SCNVector3(sp.x, eyeStand, sp.z)
                yaw = sp.yaw
                targetYaw = sp.yaw
                playerHp = 100
                playerAlive = true
                damageFlashAlpha = 0
                curEyeHeight = eyeStand
                centerNoticeLabel.isHidden = true
                for w in WeaponId.allCases { ammoMap[w] = (w.maxAmmo, w.startReserve) }
                updateTopHud()
            }
            updateBots(dt)
            updateOverlays(dt)
            return
        }

        centerNoticeLabel.isHidden = true

        if !menuOpen && !editLayout {
            yaw = dampFloat(yaw, targetYaw, 18, dt)
            pitch = dampFloat(pitch, targetPitch, 18, dt)

            let fx = -sin(yaw)
            let fz = -cos(yaw)
            let rx = cos(yaw)
            let rz = -sin(yaw)
            let maxSpeed: Float = isCrouching ? 2.55 : isAiming ? 2.6 : moveSprint ? 7.2 : 4.6
            let tvx = (fx * moveFwd + rx * moveRight) * maxSpeed
            let tvz = (fz * moveFwd + rz * moveRight) * maxSpeed
            playerVelX = dampFloat(playerVelX, tvx, 11, dt)
            playerVelZ = dampFloat(playerVelZ, tvz, 11, dt)

            playerPos.x += playerVelX * dt
            playerPos.z += playerVelZ * dt
            resolveCollision(&playerPos, radius: 0.42)

            if !isGrounded {
                verticalVel -= 17.5 * dt
                verticalOffset += verticalVel * dt
                if verticalOffset <= 0 {
                    verticalOffset = 0
                    verticalVel = 0
                    isGrounded = true
                }
            }

            if isReloading {
                reloadTimer -= dt
                if reloadTimer <= 0 {
                    isReloading = false
                    if var st = ammoMap[activeWeapon] {
                        let load = min(activeWeapon.maxAmmo - st.ammo, st.reserve)
                        st.ammo += load
                        st.reserve -= load
                        ammoMap[activeWeapon] = st
                    }
                    updateTopHud()
                }
            }

            if fireCooldown > 0 { fireCooldown -= dt }
            if isFiringHeld && fireCooldown <= 0 && !isReloading {
                if activeWeapon.isAuto || !semiConsumed { fireShot() }
            }
        }

        let targetEye = isCrouching ? eyeCrouch : eyeStand
        curEyeHeight = dampFloat(curEyeHeight, targetEye, 13, dt)
        let speed = hypot(playerVelX, playerVelZ)
        let bob = (isGrounded && speed > 0.35) ? sin(elapsed * (moveSprint ? 12.0 : 8.5)) * 0.025 : 0
        cameraNode.position = SCNVector3(playerPos.x, curEyeHeight + verticalOffset + bob, playerPos.z)
        cameraNode.eulerAngles = SCNVector3(pitch, yaw, 0)

        let targetFov: CGFloat = isAiming ? activeWeapon.adsFov : (moveSprint && speed > 2 ? 70 : 66)
        if let cam = cameraNode.camera {
            cam.fieldOfView = cam.fieldOfView + (targetFov - cam.fieldOfView) * CGFloat(min(1, dt * 12))
        }

        // First-person weapon transform
        recoilKick = max(0, recoilKick - dt * 10)
        if slashTimer > 0 { slashTimer = max(0, slashTimer - dt * 3.4) }
        let reloadDip: Float = isReloading ? -0.10 : 0
        let aimX: Float = isAiming ? 0.0 : 0.16
        let aimY: Float = isAiming ? -0.095 : -0.15
        let slashX: Float = slashTimer > 0 ? -sin(slashTimer * Float.pi) * 0.22 : 0
        let slashRotY: Float = slashTimer > 0 ? sin(slashTimer * Float.pi) * (slashCombo == 0 ? 0.8 : -0.8) : 0
        activeWeaponNode.position = SCNVector3(aimX + slashX, aimY + reloadDip + bob * 0.4, -0.34 + recoilKick * 0.05)
        activeWeaponNode.eulerAngles = SCNVector3(recoilKick * 0.09, slashRotY, isReloading ? 0.35 : 0)
        fpArmRight.position = SCNVector3(aimX + 0.03, aimY - 0.02 + reloadDip, -0.14 + recoilKick * 0.04)

        updateBots(dt)
        updateOverlays(dt)
    }

    private func updateBots(_ dt: Float) {
        guard !patrolWaypoints.isEmpty else { return }

        for i in 0..<bots.count {
            let bot = bots[i]
            if bot.flinchTimer > 0 { bot.flinchTimer = max(0, bot.flinchTimer - dt * 5.0) }
            if bot.flashTimer > 0 { bot.flashTimer = max(0, bot.flashTimer - dt * 6.0) }
            if bot.recoilKick > 0 { bot.recoilKick = max(0, bot.recoilKick - dt * 10.0) }

            if !bot.alive {
                bot.deathProgress = min(1.0, bot.deathProgress + dt * 2.4)
                bot.respawnTimer -= dt
                if bot.respawnTimer < 0.65 { bot.root.isHidden = true }
                bot.updatePoseVisuals(elapsed: elapsed)
                if bot.respawnTimer <= 0 {
                    let wp = patrolWaypoints[Int.random(in: 0..<patrolWaypoints.count)]
                    bot.position = wp
                    bot.root.position = wp
                    bot.root.isHidden = false
                    bot.hp = bot.maxHp
                    bot.alive = true
                    bot.aimBlend = 0
                    bot.losTimer = 0
                    bot.updateHpBar(visible: hudSettings.showBotHpBars)
                    updateTopHud()
                }
                continue
            }

            let toPx = playerPos.x - bot.position.x
            let toPz = playerPos.z - bot.position.z
            let dist = hypot(toPx, toPz)
            let canSee = !menuOpen && !editLayout && playerAlive && hasLineOfSight(from: bot)
            if canSee {
                bot.losTimer = 1.15
            } else if bot.losTimer > 0 {
                bot.losTimer = max(0, bot.losTimer - dt)
            }

            if playerAlive && bot.losTimer > 0 {
                // Combat state: stops, raises rifle smoothly from folded carry, fires bursts once aimed
                bot.aimBlend = dampFloat(bot.aimBlend, 1.0, 7.5, dt)
                bot.curSpeed = dampFloat(bot.curSpeed, 0, 10, dt)
                let desiredYaw = atan2(toPx, toPz)
                let diff = normalizeAngleDiff(desiredYaw, bot.yaw)
                bot.yaw += diff * min(1, dt * 6.8)
                bot.root.eulerAngles.y = bot.yaw

                if bot.fireCooldown > 0 { bot.fireCooldown -= dt }
                if bot.burstPause > 0 { bot.burstPause -= dt }

                if canSee && bot.aimBlend >= 0.82 && abs(diff) < 0.35 && bot.burstPause <= 0 && bot.fireCooldown <= 0 {
                    bot.triggerFlash()
                    let playerSpeed = hypot(playerVelX, playerVelZ)
                    let chance = clampFloat(0.60 - dist * 0.017, 0.16, 0.56) * (isCrouching ? 0.72 : 1.0) * (playerSpeed > 2 ? 0.78 : 1.0)
                    let pTarget = SCNVector3(playerPos.x + (Float.random(in: -0.25...0.25)), curEyeHeight - 0.25, playerPos.z)
                    spawnTracer(from: bot.muzzlePoint.worldPosition, to: pTarget, color: 0xff7849)
                    if soundEnabled { AudioServicesPlaySystemSound(1103) }
                    if Float.random(in: 0...1) < chance {
                        damagePlayer(Int.random(in: 8...11))
                    }
                    bot.burstLeft -= 1
                    if bot.burstLeft <= 0 {
                        bot.burstLeft = 3
                        bot.burstPause = Float.random(in: 1.25...1.95)
                    } else {
                        bot.fireCooldown = Float.random(in: 0.21...0.27)
                    }
                }
            } else {
                // Lower rifle back to folded carry and resume patrol
                bot.aimBlend = dampFloat(bot.aimBlend, 0.0, 6.5, dt)
                if botPose == .patrol {
                    if bot.pauseTimer > 0 {
                        bot.pauseTimer -= dt
                        bot.curSpeed = dampFloat(bot.curSpeed, 0, 8, dt)
                    } else {
                        let wp = patrolWaypoints[bot.waypointIdx % patrolWaypoints.count]
                        let dx = wp.x - bot.position.x
                        let dz = wp.z - bot.position.z
                        let wpDist = hypot(dx, dz)
                        if wpDist < 0.4 {
                            bot.waypointIdx = (bot.waypointIdx + 1) % patrolWaypoints.count
                            bot.pauseTimer = Float.random(in: 0.8...1.6)
                        } else {
                            let targetYaw = atan2(dx, dz)
                            bot.yaw += normalizeAngleDiff(targetYaw, bot.yaw) * min(1, dt * 4.8)
                            bot.curSpeed = dampFloat(bot.curSpeed, 1.25, 7, dt)
                            let step = min(wpDist, bot.curSpeed * dt)
                            bot.position.x += (dx / wpDist) * step
                            bot.position.z += (dz / wpDist) * step
                            resolveCollision(&bot.position, radius: 0.55)
                            bot.root.position = bot.position
                            bot.root.eulerAngles.y = bot.yaw
                            bot.walkPhase += dt * 4.6
                        }
                    }
                } else {
                    bot.curSpeed = dampFloat(bot.curSpeed, 0, 9, dt)
                }
            }
            bot.updatePoseVisuals(elapsed: elapsed)
        }
    }

    private func updateOverlays(_ dt: Float) {
        if damageFlashAlpha > 0 && playerAlive {
            damageFlashAlpha = max(0, damageFlashAlpha - dt * 1.9)
        }
        let lowHpAlpha: CGFloat = playerHp <= 30 ? 0.24 : 0.0
        damageVignette.alpha = min(0.85, CGFloat(damageFlashAlpha) * 0.72 + lowHpAlpha)

        if hitMarkerAlpha > 0 {
            hitMarkerAlpha = max(0, hitMarkerAlpha - dt * 4.2)
            hitMarkerView.alpha = CGFloat(hitMarkerAlpha)
        } else {
            hitMarkerView.alpha = 0
        }
        crosshairView.isHidden = !hudSettings.showCrosshair || isAiming || !playerAlive
    }

    private func updateTopHud() {
        let aliveCount = bots.filter { $0.alive }.count
        let st = ammoMap[activeWeapon] ?? (0, 0)
        let ammoStr = activeWeapon.isMelee ? "ระยะประชิด" : isReloading ? "รีโหลด..." : "\(st.ammo)/\(st.reserve)"
        topInfoLabel.text = "\(activeWeapon.displayName)  ·  HP \(playerHp)  ·  บอท \(aliveCount)/\(loadout.botCount)  ·  สังหาร \(kills)  ·  \(ammoStr)"
        topInfoLabel.textColor = loadout.mapId.isNight ? .white : UIColor(hex: 0x18222c)
        topInfoLabel.isHidden = !hudSettings.showTopInfo
    }

    // MARK: Touch Look Handling

    private func resetTransientInputs() {
        lookTouch = nil
        isFiringHeld = false
        semiConsumed = false
        moveFwd = 0
        moveRight = 0
        moveSprint = false
        joystick.reset()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard phase == .playing, !menuOpen, !editLayout else { return }
        if lookTouch == nil, let t = touches.first {
            lookTouch = t
            lastLookPoint = t.location(in: view)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard phase == .playing, !menuOpen, !editLayout else { return }
        guard let t = lookTouch, touches.contains(t) else { return }
        let pt = t.location(in: view)
        let dx = Float(pt.x - lastLookPoint.x)
        let dy = Float(pt.y - lastLookPoint.y)
        lastLookPoint = pt
        let sens: Float = isAiming ? 0.0024 : 0.0042
        targetYaw -= dx * sens
        targetPitch = clampFloat(targetPitch - dy * sens, -1.35, 1.35)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = lookTouch, touches.contains(t) { lookTouch = nil }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = lookTouch, touches.contains(t) { lookTouch = nil }
    }

    // MARK: Lobby UI

    private func setupLobbyUI() {
        lobbyContainer.backgroundColor = UIColor(hex: 0x0e1318)
        view.addSubview(lobbyContainer)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        lobbyContainer.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: lobbyContainer.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: lobbyContainer.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: lobbyContainer.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: lobbyContainer.safeAreaLayoutGuide.trailingAnchor)
        ])

        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 18
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 18),
            content.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -18),
            content.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -36)
        ])

        // Header + Play CTA
        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 12
        let titleStack = UIStackView()
        titleStack.axis = .vertical
        titleStack.spacing = 2
        let titleLbl = UILabel()
        titleLbl.text = "Tactical Range 3D"
        titleLbl.font = .systemFont(ofSize: 24, weight: .bold)
        titleLbl.textColor = .white
        lobbySummaryLabel.font = .systemFont(ofSize: 12)
        lobbySummaryLabel.textColor = UIColor(white: 0.68, alpha: 1)
        titleStack.addArrangedSubview(titleLbl)
        titleStack.addArrangedSubview(lobbySummaryLabel)

        let startBtn = makePrimaryButton("เข้าสู่สนาม", target: self, action: #selector(onTapStartGame))
        startBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        headerRow.addArrangedSubview(titleStack)
        headerRow.addArrangedSubview(startBtn)
        content.addArrangedSubview(headerRow)

        // 01. Maps (4)
        content.addArrangedSubview(makeSectionLabel("01. เลือกแผนที่ (4 แมพ · เกิดสุ่ม 6 จุด)"))
        let mapGrid = makeTwoRowGrid()
        for id in MapId.allCases {
            let b = UIButton(type: .system)
            b.titleLabel?.numberOfLines = 2
            b.titleLabel?.textAlignment = .center
            b.setTitle("\(id.name)\n\(id.subtitle)", for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            b.layer.cornerRadius = 10
            b.layer.borderWidth = 1.5
            b.heightAnchor.constraint(equalToConstant: 64).isActive = true
            b.tag = MapId.allCases.firstIndex(of: id) ?? 0
            b.addTarget(self, action: #selector(onPickMap(_:)), for: .touchUpInside)
            mapButtons[id] = b
            mapGrid.add(b)
        }
        content.addArrangedSubview(mapGrid.view)

        // 02. Characters (4)
        content.addArrangedSubview(makeSectionLabel("02. เลือกตัวละคร (สีแขนเสื้อและถุงมือจริงในเกม)"))
        let charRow = UIStackView()
        charRow.axis = .horizontal
        charRow.spacing = 8
        charRow.distribution = .fillEqually
        for id in CharacterId.allCases {
            let b = UIButton(type: .system)
            b.titleLabel?.numberOfLines = 2
            b.titleLabel?.textAlignment = .center
            b.setTitle("\(id.name)\n\(id.role)", for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            b.layer.cornerRadius = 10
            b.layer.borderWidth = 1.5
            b.heightAnchor.constraint(equalToConstant: 58).isActive = true
            b.tag = CharacterId.allCases.firstIndex(of: id) ?? 0
            b.addTarget(self, action: #selector(onPickCharacter(_:)), for: .touchUpInside)
            charButtons[id] = b
            charRow.addArrangedSubview(b)
        }
        content.addArrangedSubview(charRow)

        // 03. Weapons (4)
        content.addArrangedSubview(makeSectionLabel("03. เลือกอาวุธเริ่มต้น"))
        let wepRow = UIStackView()
        wepRow.axis = .horizontal
        wepRow.spacing = 8
        wepRow.distribution = .fillEqually
        for w in WeaponId.allCases {
            let b = UIButton(type: .system)
            b.setTitle(w.shortLabel, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
            b.layer.cornerRadius = 10
            b.layer.borderWidth = 1.5
            b.heightAnchor.constraint(equalToConstant: 46).isActive = true
            b.tag = WeaponId.allCases.firstIndex(of: w) ?? 0
            b.addTarget(self, action: #selector(onPickLobbyWeapon(_:)), for: .touchUpInside)
            weaponLobbyButtons[w] = b
            wepRow.addArrangedSubview(b)
        }
        content.addArrangedSubview(wepRow)

        // 04. Bot Count (1-6)
        content.addArrangedSubview(makeSectionLabel("04. จำนวนบอท (1–6 ตัว)"))
        let botRow = UIStackView()
        botRow.axis = .horizontal
        botRow.spacing = 6
        botRow.distribution = .fillEqually
        for n in 1...6 {
            let b = UIButton(type: .system)
            b.setTitle("\(n)", for: .normal)
            b.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
            b.layer.cornerRadius = 8
            b.layer.borderWidth = 1
            b.heightAnchor.constraint(equalToConstant: 42).isActive = true
            b.tag = n
            b.addTarget(self, action: #selector(onPickLobbyBotCount(_:)), for: .touchUpInside)
            botCountLobbyButtons[n] = b
            botRow.addArrangedSubview(b)
        }
        content.addArrangedSubview(botRow)
        updateLobbySelectionUI()
    }

    private func makeTwoRowGrid() -> (view: UIStackView, add: (UIView) -> Void) {
        let outer = UIStackView()
        outer.axis = .vertical
        outer.spacing = 8
        let r1 = UIStackView()
        r1.axis = .horizontal
        r1.spacing = 8
        r1.distribution = .fillEqually
        let r2 = UIStackView()
        r2.axis = .horizontal
        r2.spacing = 8
        r2.distribution = .fillEqually
        outer.addArrangedSubview(r1)
        outer.addArrangedSubview(r2)
        var count = 0
        return (outer, { v in
            if count < 2 { r1.addArrangedSubview(v) } else { r2.addArrangedSubview(v) }
            count += 1
        })
    }

    private func updateLobbySelectionUI() {
        lobbySummaryLabel.text = "\(loadout.mapId.name) · \(loadout.characterId.name) · \(loadout.weaponId.shortLabel) · บอท \(loadout.botCount)"
        for (id, b) in mapButtons {
            let sel = id == loadout.mapId
            b.backgroundColor = sel ? UIColor(hex: 0x1e2833) : UIColor(hex: 0x141a21)
            b.layer.borderColor = sel ? UIColor(hex: 0xe06a26).cgColor : UIColor(white: 1, alpha: 0.14).cgColor
            b.setTitleColor(.white, for: .normal)
        }
        for (id, b) in charButtons {
            let sel = id == loadout.characterId
            b.backgroundColor = UIColor(hex: id.sleeveHex, alpha: sel ? 0.95 : 0.45)
            b.layer.borderColor = sel ? UIColor(hex: 0xe06a26).cgColor : UIColor(white: 1, alpha: 0.16).cgColor
            b.setTitleColor(id == .arctic ? UIColor(hex: 0x18222c) : .white, for: .normal)
        }
        for (w, b) in weaponLobbyButtons {
            let sel = w == loadout.weaponId
            b.backgroundColor = sel ? UIColor(hex: 0xe06a26) : UIColor(hex: 0x141a21)
            b.layer.borderColor = sel ? UIColor(hex: 0xf4a261).cgColor : UIColor(white: 1, alpha: 0.14).cgColor
            b.setTitleColor(.white, for: .normal)
        }
        for (n, b) in botCountLobbyButtons {
            let sel = n == loadout.botCount
            b.backgroundColor = sel ? UIColor(hex: 0xe06a26) : UIColor(hex: 0x141a21)
            b.layer.borderColor = sel ? UIColor(hex: 0xf4a261).cgColor : UIColor(white: 1, alpha: 0.14).cgColor
            b.setTitleColor(.white, for: .normal)
        }
    }

    // MARK: Loading UI (3.5s)

    private func setupLoadingUI() {
        loadingContainer.backgroundColor = UIColor(hex: 0x0d1217)
        loadingContainer.isHidden = true
        view.addSubview(loadingContainer)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        loadingContainer.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: loadingContainer.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: loadingContainer.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: loadingContainer.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: loadingContainer.trailingAnchor, constant: -28)
        ])

        loadTitleLabel.font = .systemFont(ofSize: 28, weight: .bold)
        loadTitleLabel.textColor = .white
        loadTitleLabel.textAlignment = .center

        loadMetaLabel.font = .systemFont(ofSize: 13)
        loadMetaLabel.textColor = UIColor(white: 0.72, alpha: 1)
        loadMetaLabel.textAlignment = .center

        loadProgressView.progressTintColor = UIColor(hex: 0xe06a26)
        loadProgressView.trackTintColor = UIColor(white: 1, alpha: 0.12)
        loadProgressView.heightAnchor.constraint(equalToConstant: 6).isActive = true

        loadStageLabel.font = .systemFont(ofSize: 12)
        loadStageLabel.textColor = UIColor(white: 0.75, alpha: 1)
        loadStageLabel.textAlignment = .center

        let footLbl = UILabel()
        footLbl.text = "Loading..."
        footLbl.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        footLbl.textColor = UIColor(white: 0.45, alpha: 1)
        footLbl.textAlignment = .center

        [loadTitleLabel, loadMetaLabel, loadProgressView, loadStageLabel, footLbl].forEach {
            stack.addArrangedSubview($0)
        }
    }

    // MARK: HUD & Settings Overlay

    private func setupHudOverlay() {
        hudContainer.isHidden = true
        hudContainer.isMultipleTouchEnabled = true
        view.addSubview(hudContainer)

        damageVignette.isUserInteractionEnabled = false
        damageVignette.backgroundColor = UIColor(hex: 0xb91c1c, alpha: 0.48)
        damageVignette.alpha = 0
        hudContainer.addSubview(damageVignette)

        topInfoLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        topInfoLabel.numberOfLines = 1
        topInfoLabel.adjustsFontSizeToFitWidth = true
        topInfoLabel.minimumScaleFactor = 0.75
        hudContainer.addSubview(topInfoLabel)

        centerNoticeLabel.font = .systemFont(ofSize: 18, weight: .bold)
        centerNoticeLabel.textColor = .white
        centerNoticeLabel.textAlignment = .center
        centerNoticeLabel.layer.shadowColor = UIColor.black.cgColor
        centerNoticeLabel.layer.shadowOpacity = 0.85
        centerNoticeLabel.layer.shadowRadius = 4
        centerNoticeLabel.isHidden = true
        hudContainer.addSubview(centerNoticeLabel)

        crosshairView.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        crosshairView.isUserInteractionEnabled = false
        hudContainer.addSubview(crosshairView)

        hitMarkerView.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        hitMarkerView.text = "✕"
        hitMarkerView.font = .systemFont(ofSize: 22, weight: .bold)
        hitMarkerView.textAlignment = .center
        hitMarkerView.alpha = 0
        hudContainer.addSubview(hitMarkerView)

        // Options Button
        optionsBtn.setTitle("ตัวเลือก", for: .normal)
        optionsBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        optionsBtn.setTitleColor(.white, for: .normal)
        optionsBtn.backgroundColor = UIColor(hex: 0x141a20, alpha: 0.84)
        optionsBtn.layer.cornerRadius = 8
        optionsBtn.layer.borderWidth = 1
        optionsBtn.layer.borderColor = UIColor(white: 1, alpha: 0.2).cgColor
        optionsBtn.addTarget(self, action: #selector(onToggleMenu), for: .touchUpInside)
        hudContainer.addSubview(optionsBtn)

        // Layout Edit Mode Bar
        editBar.backgroundColor = UIColor(hex: 0x12181e, alpha: 0.94)
        editBar.isHidden = true
        let editHint = UILabel()
        editHint.text = "ลากปุ่มเพื่อย้ายตำแหน่ง"
        editHint.font = .systemFont(ofSize: 12, weight: .medium)
        editHint.textColor = .white
        editHint.tag = 901
        let resetPosBtn = makeGhostButton("รีเซ็ตตำแหน่ง", target: self, action: #selector(onResetPositions))
        resetPosBtn.tag = 902
        let doneEditBtn = makePrimaryButton("เสร็จสิ้น", target: self, action: #selector(onFinishEditLayout))
        doneEditBtn.tag = 903
        [editHint, resetPosBtn, doneEditBtn].forEach { editBar.addSubview($0) }
        hudContainer.addSubview(editBar)

        // Movable Controls
        joystick.onChange = { [weak self] fwd, rgt, sprint in
            self?.moveFwd = fwd
            self?.moveRight = rgt
            self?.moveSprint = sprint
        }
        registerControl(.joystick, view: joystick)

        weaponsBar.backgroundColor = UIColor(hex: 0x141a20, alpha: 0.82)
        weaponsBar.layer.cornerRadius = 10
        weaponsBar.layer.borderWidth = 1
        weaponsBar.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        let wStack = UIStackView()
        wStack.axis = .horizontal
        wStack.spacing = 4
        wStack.distribution = .fillEqually
        wStack.frame = CGRect(x: 4, y: 4, width: 204, height: 36)
        wStack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        for w in WeaponId.allCases {
            let b = UIButton(type: .system)
            b.setTitle(w.shortLabel, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 11, weight: .bold)
            b.layer.cornerRadius = 7
            b.tag = WeaponId.allCases.firstIndex(of: w) ?? 0
            b.addTarget(self, action: #selector(onTapHudWeapon(_:)), for: .touchDown)
            weaponHudBtns[w] = b
            wStack.addArrangedSubview(b)
        }
        weaponsBar.addSubview(wStack)
        registerControl(.weapons, view: weaponsBar)

        crouchBtn = makeActionButton("นั่ง", bg: 0x141a20, radius: 10)
        crouchBtn.addTarget(self, action: #selector(onTapCrouch), for: .touchDown)
        registerControl(.crouch, view: crouchBtn)

        jumpBtn = makeActionButton("กระโดด", bg: 0x141a20, radius: 10)
        jumpBtn.addTarget(self, action: #selector(onTapJump), for: .touchDown)
        registerControl(.jump, view: jumpBtn)

        reloadBtn = makeActionButton("รีโหลด", bg: 0x141a20, radius: 10)
        reloadBtn.addTarget(self, action: #selector(onTapReload), for: .touchDown)
        registerControl(.reload, view: reloadBtn)

        aimBtn = makeActionButton("เล็ง", bg: 0x141a20, radius: 28)
        aimBtn.addTarget(self, action: #selector(onTapAim), for: .touchDown)
        registerControl(.aim, view: aimBtn)

        fireBtn = makeActionButton("ยิง", bg: 0xd95d1e, radius: 38)
        fireBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        fireBtn.layer.borderColor = UIColor(hex: 0xf4a261).cgColor
        fireBtn.layer.borderWidth = 2
        fireBtn.addTarget(self, action: #selector(onFireDown), for: .touchDown)
        fireBtn.addTarget(self, action: #selector(onFireUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        registerControl(.fire, view: fireBtn)

        setupMenuDrawer()
        applyHudSettings()
    }

    private func registerControl(_ id: HudControlId, view ctrl: UIView) {
        controlViews[id] = ctrl
        hudContainer.addSubview(ctrl)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onDragControl(_:)))
        pan.isEnabled = false
        ctrl.addGestureRecognizer(pan)
        dragRecognizers[id] = pan
    }

    private func layoutHudControls() {
        let safe = view.safeAreaInsets
        let vw = view.bounds.width
        let vh = view.bounds.height
        let scale = CGFloat(clampFloat(hudSettings.buttonScale, 0.8, 1.3))

        topInfoLabel.frame = CGRect(x: safe.left + 16, y: safe.top + 12, width: vw - safe.left - safe.right - 108, height: 24)
        optionsBtn.frame = CGRect(x: vw - safe.right - 84, y: safe.top + 8, width: 74, height: 36)

        editBar.frame = CGRect(x: 0, y: 0, width: vw, height: safe.top + 52)
        if let hint = editBar.viewWithTag(901) {
            hint.frame = CGRect(x: safe.left + 14, y: safe.top + 10, width: 170, height: 32)
        }
        if let rst = editBar.viewWithTag(902) {
            rst.frame = CGRect(x: vw - safe.right - 196, y: safe.top + 10, width: 102, height: 32)
        }
        if let done = editBar.viewWithTag(903) {
            done.frame = CGRect(x: vw - safe.right - 86, y: safe.top + 10, width: 74, height: 32)
        }

        let defaults: [HudControlId: (CGPoint, CGSize)] = [
            .joystick: (CGPoint(x: safe.left + 72, y: vh - safe.bottom - 72), CGSize(width: 112, height: 112)),
            .weapons: (CGPoint(x: vw > 600 ? vw / 2 : vw - safe.right - 118, y: vw > 600 ? vh - safe.bottom - 34 : vh - safe.bottom - 176), CGSize(width: 212, height: 44)),
            .crouch: (CGPoint(x: vw - safe.right - 166, y: vh - safe.bottom - 122), CGSize(width: 52, height: 46)),
            .jump: (CGPoint(x: vw - safe.right - 108, y: vh - safe.bottom - 122), CGSize(width: 54, height: 46)),
            .reload: (CGPoint(x: vw - safe.right - 46, y: vh - safe.bottom - 122), CGSize(width: 58, height: 46)),
            .aim: (CGPoint(x: vw - safe.right - 134, y: vh - safe.bottom - 48), CGSize(width: 56, height: 56)),
            .fire: (CGPoint(x: vw - safe.right - 52, y: vh - safe.bottom - 52), CGSize(width: 76, height: 76))
        ]

        for (id, pair) in defaults {
            guard let ctrl = controlViews[id] else { continue }
            ctrl.transform = .identity
            ctrl.bounds = CGRect(origin: .zero, size: pair.1)
            if let saved = hudSettings.buttonPositions[id.rawValue], saved.count == 2 {
                ctrl.center = CGPoint(x: CGFloat(saved[0]) * vw, y: CGFloat(saved[1]) * vh)
            } else {
                ctrl.center = pair.0
            }
            ctrl.transform = CGAffineTransform(scaleX: scale, y: scale)
            ctrl.alpha = editLayout ? 1.0 : CGFloat(hudSettings.hudOpacity)
            if editLayout {
                ctrl.layer.borderColor = UIColor(hex: 0xf4a261).cgColor
                ctrl.layer.borderWidth = 2
            } else if id != .fire && id != .joystick && id != .weapons {
                ctrl.layer.borderColor = UIColor(white: 1, alpha: 0.2).cgColor
                ctrl.layer.borderWidth = 1
            } else if id == .joystick {
                ctrl.layer.borderWidth = 0
            }
        }
    }

    private func applyHudSettings() {
        crosshairView.subviews.forEach { $0.removeFromSuperview() }
        let color = UIColor(hex: hudSettings.crosshairColorHex)
        let cx = crosshairView.bounds.midX
        let cy = crosshairView.bounds.midY

        switch hudSettings.crosshairStyle {
        case .cross:
            let bars: [CGRect] = [
                CGRect(x: cx - 1, y: cy - 10, width: 2, height: 6),
                CGRect(x: cx - 1, y: cy + 4, width: 2, height: 6),
                CGRect(x: cx - 10, y: cy - 1, width: 6, height: 2),
                CGRect(x: cx + 4, y: cy - 1, width: 6, height: 2),
                CGRect(x: cx - 1.5, y: cy - 1.5, width: 3, height: 3)
            ]
            for r in bars {
                let v = UIView(frame: r)
                v.backgroundColor = color
                crosshairView.addSubview(v)
            }
        case .dot:
            let v = UIView(frame: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6))
            v.layer.cornerRadius = 3
            v.backgroundColor = color
            crosshairView.addSubview(v)
        case .circle:
            let ring = UIView(frame: CGRect(x: cx - 9, y: cy - 9, width: 18, height: 18))
            ring.layer.cornerRadius = 9
            ring.layer.borderWidth = 1.5
            ring.layer.borderColor = color.cgColor
            crosshairView.addSubview(ring)
            let dot = UIView(frame: CGRect(x: cx - 1.5, y: cy - 1.5, width: 3, height: 3))
            dot.layer.cornerRadius = 1.5
            dot.backgroundColor = color
            crosshairView.addSubview(dot)
        }

        for b in bots { b.updateHpBar(visible: hudSettings.showBotHpBars) }
        layoutHudControls()
        updateTopHud()
    }

    // MARK: Tabbed Settings Drawer

    private func setupMenuDrawer() {
        menuDrawer.backgroundColor = UIColor(hex: 0x12181e, alpha: 0.96)
        menuDrawer.layer.cornerRadius = 12
        menuDrawer.layer.borderWidth = 1
        menuDrawer.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        menuDrawer.isHidden = true
        hudContainer.addSubview(menuDrawer)

        menuTabControl.selectedSegmentIndex = 0
        menuTabControl.selectedSegmentTintColor = UIColor(hex: 0xe06a26)
        menuTabControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        menuTabControl.setTitleTextAttributes([.foregroundColor: UIColor(white: 0.78, alpha: 1)], for: .normal)
        menuTabControl.addTarget(self, action: #selector(onChangeMenuTab), for: .valueChanged)
        menuTabControl.translatesAutoresizingMaskIntoConstraints = false
        menuDrawer.addSubview(menuTabControl)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        menuDrawer.addSubview(scroll)

        NSLayoutConstraint.activate([
            menuTabControl.topAnchor.constraint(equalTo: menuDrawer.topAnchor, constant: 12),
            menuTabControl.leadingAnchor.constraint(equalTo: menuDrawer.leadingAnchor, constant: 12),
            menuTabControl.trailingAnchor.constraint(equalTo: menuDrawer.trailingAnchor, constant: -12),
            menuTabControl.heightAnchor.constraint(equalToConstant: 32),
            scroll.topAnchor.constraint(equalTo: menuTabControl.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: menuDrawer.bottomAnchor, constant: -12),
            scroll.leadingAnchor.constraint(equalTo: menuDrawer.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: menuDrawer.trailingAnchor, constant: -12)
        ])

        let wrapper = UIStackView()
        wrapper.axis = .vertical
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(wrapper)
        NSLayoutConstraint.activate([
            wrapper.topAnchor.constraint(equalTo: scroll.topAnchor),
            wrapper.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            wrapper.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            wrapper.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            wrapper.widthAnchor.constraint(equalTo: scroll.widthAnchor)
        ])

        // Tab 1: Game
        gameTabStack.axis = .vertical
        gameTabStack.spacing = 10
        let botSeg = UISegmentedControl(items: ["1", "2", "3", "4", "5", "6"])
        botSeg.selectedSegmentIndex = max(0, min(5, loadout.botCount - 1))
        botSeg.addTarget(self, action: #selector(onGameBotCountChanged(_:)), for: .valueChanged)
        gameTabStack.addArrangedSubview(makeSectionLabel("จำนวนบอท"))
        gameTabStack.addArrangedSubview(botSeg)

        let poseSeg = UISegmentedControl(items: ["เดิน", "ยืนนิ่ง"])
        poseSeg.selectedSegmentIndex = 0
        poseSeg.addTarget(self, action: #selector(onGamePoseChanged(_:)), for: .valueChanged)
        gameTabStack.addArrangedSubview(makeSectionLabel("ท่าทางบอท"))
        gameTabStack.addArrangedSubview(poseSeg)

        gameTabStack.addArrangedSubview(makeGhostButton("เปิด/ปิดเสียง", target: self, action: #selector(onToggleSound)))
        gameTabStack.addArrangedSubview(makeGhostButton("รีเซ็ตแมตช์", target: self, action: #selector(onResetMatch)))
        gameTabStack.addArrangedSubview(makePrimaryButton("กลับหน้า Lobby", target: self, action: #selector(onBackToLobby)))
        wrapper.addArrangedSubview(gameTabStack)

        // Tab 2: HUD
        hudTabStack.axis = .vertical
        hudTabStack.spacing = 10
        hudTabStack.isHidden = true
        hudTabStack.addArrangedSubview(makePrimaryButton("ย้ายตำแหน่งปุ่ม", target: self, action: #selector(onEnterEditLayout)))

        let scaleSlider = makeSlider(min: 0.8, max: 1.3, val: hudSettings.buttonScale, action: #selector(onHudScaleChanged(_:)))
        hudTabStack.addArrangedSubview(makeSectionLabel("ขนาดปุ่ม"))
        hudTabStack.addArrangedSubview(scaleSlider)

        let opSlider = makeSlider(min: 0.4, max: 1.0, val: hudSettings.hudOpacity, action: #selector(onHudOpacityChanged(_:)))
        hudTabStack.addArrangedSubview(makeSectionLabel("ความโปร่งใส HUD"))
        hudTabStack.addArrangedSubview(opSlider)

        let chSeg = UISegmentedControl(items: CrosshairStyle.allCases.map { $0.label })
        chSeg.selectedSegmentIndex = CrosshairStyle.allCases.firstIndex(of: hudSettings.crosshairStyle) ?? 0
        chSeg.addTarget(self, action: #selector(onCrosshairStyleChanged(_:)), for: .valueChanged)
        hudTabStack.addArrangedSubview(makeSectionLabel("รูปแบบเป้าเล็ง"))
        hudTabStack.addArrangedSubview(chSeg)

        let colorSeg = UISegmentedControl(items: ["ขาว", "เขียว", "แดง", "เหลือง"])
        colorSeg.selectedSegmentIndex = 0
        colorSeg.addTarget(self, action: #selector(onCrosshairColorChanged(_:)), for: .valueChanged)
        hudTabStack.addArrangedSubview(makeSectionLabel("สีเป้าเล็ง"))
        hudTabStack.addArrangedSubview(colorSeg)

        hudTabStack.addArrangedSubview(makeGhostButton("แสดง/ซ่อนเป้าเล็ง", target: self, action: #selector(onToggleCrosshair)))
        hudTabStack.addArrangedSubview(makeGhostButton("แสดง/ซ่อนเลือดบอท", target: self, action: #selector(onToggleBotHpBars)))
        hudTabStack.addArrangedSubview(makeGhostButton("รีเซ็ต HUD", target: self, action: #selector(onResetHud)))
        wrapper.addArrangedSubview(hudTabStack)

        // Tab 3: Graphics (Performance & Shadows ONLY — NO reshade)
        gfxTabStack.axis = .vertical
        gfxTabStack.spacing = 10
        gfxTabStack.isHidden = true
        let presetSeg = UISegmentedControl(items: GraphicsPreset.allCases.map { $0.label })
        presetSeg.selectedSegmentIndex = GraphicsPreset.allCases.firstIndex(of: gfxSettings.preset) ?? 1
        presetSeg.addTarget(self, action: #selector(onGfxPresetChanged(_:)), for: .valueChanged)
        gfxTabStack.addArrangedSubview(makeSectionLabel("ระดับกราฟิก (ไม่มีรีเฉด)"))
        gfxTabStack.addArrangedSubview(presetSeg)

        let resSlider = makeSlider(min: 0.75, max: 2.0, val: gfxSettings.resolutionScale, action: #selector(onGfxResChanged(_:)))
        gfxTabStack.addArrangedSubview(makeSectionLabel("ความละเอียดภาพ"))
        gfxTabStack.addArrangedSubview(resSlider)

        gfxTabStack.addArrangedSubview(makeGhostButton("เปิด/ปิดเงา", target: self, action: #selector(onToggleShadows)))

        let shSeg = UISegmentedControl(items: ["512", "1024", "2048"])
        shSeg.selectedSegmentIndex = gfxSettings.shadowMapSize == 512 ? 0 : gfxSettings.shadowMapSize == 2048 ? 2 : 1
        shSeg.addTarget(self, action: #selector(onShadowSizeChanged(_:)), for: .valueChanged)
        gfxTabStack.addArrangedSubview(makeSectionLabel("ความคมชัดเงา"))
        gfxTabStack.addArrangedSubview(shSeg)
        wrapper.addArrangedSubview(gfxTabStack)
    }

    private func layoutOptionsDrawer() {
        let safe = view.safeAreaInsets
        let w: CGFloat = min(290, view.bounds.width - safe.left - safe.right - 24)
        let h: CGFloat = min(400, view.bounds.height - safe.top - safe.bottom - 72)
        menuDrawer.frame = CGRect(x: view.bounds.width - safe.right - w - 10, y: safe.top + 52, width: w, height: h)
    }

    // MARK: Actions

    @objc private func onPickMap(_ sender: UIButton) {
        loadout.mapId = MapId.allCases[sender.tag]
        saveLoadout()
        updateLobbySelectionUI()
    }
    @objc private func onPickCharacter(_ sender: UIButton) {
        loadout.characterId = CharacterId.allCases[sender.tag]
        saveLoadout()
        updateLobbySelectionUI()
    }
    @objc private func onPickLobbyWeapon(_ sender: UIButton) {
        loadout.weaponId = WeaponId.allCases[sender.tag]
        saveLoadout()
        updateLobbySelectionUI()
    }
    @objc private func onPickLobbyBotCount(_ sender: UIButton) {
        loadout.botCount = sender.tag
        saveLoadout()
        updateLobbySelectionUI()
    }
    @objc private func onTapStartGame() { showPhase(.loading) }
    @objc private func onBackToLobby() { showPhase(.lobby) }

    @objc private func onToggleMenu() {
        menuOpen.toggle()
        menuDrawer.isHidden = !menuOpen
        optionsBtn.setTitle(menuOpen ? "ปิด" : "ตัวเลือก", for: .normal)
        if menuOpen { resetTransientInputs() }
    }
    @objc private func onChangeMenuTab() {
        let i = menuTabControl.selectedSegmentIndex
        gameTabStack.isHidden = (i != 0)
        hudTabStack.isHidden = (i != 1)
        gfxTabStack.isHidden = (i != 2)
    }

    @objc private func onTapHudWeapon(_ sender: UIButton) {
        selectWeapon(WeaponId.allCases[sender.tag])
    }
    @objc private func onTapCrouch() { isCrouching.toggle() }
    @objc private func onTapJump() {
        guard isGrounded, playerAlive else { return }
        isCrouching = false
        verticalVel = 6.0
        isGrounded = false
    }
    @objc private func onTapReload() { triggerReload() }
    @objc private func onTapAim() {
        guard !activeWeapon.isMelee else { return }
        isAiming.toggle()
    }
    @objc private func onFireDown() {
        isFiringHeld = true
        if fireCooldown <= 0 { fireShot() }
    }
    @objc private func onFireUp() {
        isFiringHeld = false
        semiConsumed = false
    }

    @objc private func onGameBotCountChanged(_ seg: UISegmentedControl) {
        syncBotCount(seg.selectedSegmentIndex + 1)
        saveLoadout()
    }
    @objc private func onGamePoseChanged(_ seg: UISegmentedControl) {
        botPose = seg.selectedSegmentIndex == 0 ? .patrol : .idle
    }
    @objc private func onToggleSound() { soundEnabled.toggle() }
    @objc private func onResetMatch() {
        menuOpen = false
        menuDrawer.isHidden = true
        optionsBtn.setTitle("ตัวเลือก", for: .normal)
        buildMatch()
    }

    // HUD Drag Mode
    @objc private func onEnterEditLayout() {
        menuOpen = false
        menuDrawer.isHidden = true
        optionsBtn.isHidden = true
        topInfoLabel.isHidden = true
        editLayout = true
        editBar.isHidden = false
        resetTransientInputs()
        for (_, pan) in dragRecognizers { pan.isEnabled = true }
        reloadBtn.isHidden = false
        aimBtn.isHidden = false
        layoutHudControls()
    }
    @objc private func onFinishEditLayout() {
        editLayout = false
        editBar.isHidden = true
        optionsBtn.isHidden = false
        for (_, pan) in dragRecognizers { pan.isEnabled = false }
        reloadBtn.isHidden = activeWeapon.isMelee
        aimBtn.isHidden = activeWeapon.isMelee
        saveHudSettings()
        applyHudSettings()
    }
    @objc private func onResetPositions() {
        hudSettings.buttonPositions.removeAll()
        saveHudSettings()
        layoutHudControls()
    }
    @objc private func onDragControl(_ pan: UIPanGestureRecognizer) {
        guard editLayout, let targetView = pan.view else { return }
        guard let id = controlViews.first(where: { $0.value === targetView })?.key else { return }
        let t = pan.translation(in: view)
        pan.setTranslation(.zero, in: view)
        let vw = max(1, view.bounds.width)
        let vh = max(1, view.bounds.height)
        let cx = max(36, min(vw - 36, targetView.center.x + t.x))
        let cy = max(72, min(vh - 36, targetView.center.y + t.y))
        targetView.center = CGPoint(x: cx, y: cy)
        hudSettings.buttonPositions[id.rawValue] = [Double(cx / vw), Double(cy / vh)]
    }

    @objc private func onHudScaleChanged(_ s: UISlider) {
        hudSettings.buttonScale = s.value
        saveHudSettings()
        layoutHudControls()
    }
    @objc private func onHudOpacityChanged(_ s: UISlider) {
        hudSettings.hudOpacity = s.value
        saveHudSettings()
        layoutHudControls()
    }
    @objc private func onCrosshairStyleChanged(_ seg: UISegmentedControl) {
        hudSettings.crosshairStyle = CrosshairStyle.allCases[seg.selectedSegmentIndex]
        saveHudSettings()
        applyHudSettings()
    }
    @objc private func onCrosshairColorChanged(_ seg: UISegmentedControl) {
        let palette = [0xffffff, 0x4ade80, 0xff5252, 0xfacc15]
        hudSettings.crosshairColorHex = palette[seg.selectedSegmentIndex]
        saveHudSettings()
        applyHudSettings()
    }
    @objc private func onToggleCrosshair() {
        hudSettings.showCrosshair.toggle()
        saveHudSettings()
        applyHudSettings()
    }
    @objc private func onToggleBotHpBars() {
        hudSettings.showBotHpBars.toggle()
        saveHudSettings()
        applyHudSettings()
    }
    @objc private func onResetHud() {
        hudSettings = HudSettings()
        saveHudSettings()
        applyHudSettings()
    }

    @objc private func onGfxPresetChanged(_ seg: UISegmentedControl) {
        let p = GraphicsPreset.allCases[seg.selectedSegmentIndex]
        gfxSettings.preset = p
        switch p {
        case .low:
            gfxSettings.resolutionScale = 1.0
            gfxSettings.shadowsEnabled = false
            gfxSettings.shadowMapSize = 512
        case .medium:
            gfxSettings.resolutionScale = 1.5
            gfxSettings.shadowsEnabled = true
            gfxSettings.shadowMapSize = 1024
        case .high:
            gfxSettings.resolutionScale = 2.0
            gfxSettings.shadowsEnabled = true
            gfxSettings.shadowMapSize = 2048
        }
        saveGfxSettings()
        applyGraphicsSettings()
    }
    @objc private func onGfxResChanged(_ s: UISlider) {
        gfxSettings.resolutionScale = s.value
        saveGfxSettings()
        applyGraphicsSettings()
    }
    @objc private func onToggleShadows() {
        gfxSettings.shadowsEnabled.toggle()
        saveGfxSettings()
        applyGraphicsSettings()
    }
    @objc private func onShadowSizeChanged(_ seg: UISegmentedControl) {
        gfxSettings.shadowMapSize = [512, 1024, 2048][seg.selectedSegmentIndex]
        saveGfxSettings()
        applyGraphicsSettings()
    }

    // MARK: UI Factories

    private func makeSectionLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = UIColor(white: 0.78, alpha: 1)
        return l
    }

    private func makePrimaryButton(_ title: String, target: Any, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        b.backgroundColor = UIColor(hex: 0xe06a26)
        b.layer.cornerRadius = 8
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        b.addTarget(target, action: action, for: .touchUpInside)
        return b
    }

    private func makeGhostButton(_ title: String, target: Any, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        b.backgroundColor = UIColor(white: 1, alpha: 0.08)
        b.layer.cornerRadius = 8
        b.layer.borderWidth = 1
        b.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true
        b.addTarget(target, action: action, for: .touchUpInside)
        return b
    }

    private func makeActionButton(_ title: String, bg: Int, radius: CGFloat) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        b.backgroundColor = UIColor(hex: bg, alpha: 0.80)
        b.layer.cornerRadius = radius
        return b
    }

    private func makeSlider(min: Float, max: Float, val: Float, action: Selector) -> UISlider {
        let s = UISlider()
        s.minimumValue = min
        s.maximumValue = max
        s.value = val
        s.minimumTrackTintColor = UIColor(hex: 0xe06a26)
        s.addTarget(self, action: action, for: .valueChanged)
        return s
    }
}
