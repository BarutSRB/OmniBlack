import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen 16: BitwiseCopyable POD Conformance & Memory Layout Suite")
struct BitwiseCopyablePODTests {

    // Generic helper strictly gated by BitwiseCopyable constraint
    private func assertBitwiseCopyableConstraint<T: BitwiseCopyable>(_ value: T) -> T {
        return value
    }

    // Byte-level bitwise clone helper using raw memory copy
    private func bitwiseClone<T: BitwiseCopyable>(_ value: T) -> T {
        var copy = value
        withUnsafeBytes(of: value) { srcBytes in
            withUnsafeMutableBytes(of: &copy) { dstBytes in
                dstBytes.copyMemory(from: srcBytes)
            }
        }
        return copy
    }

    // =========================================================================
    // MARK: - 1. ResolvedBorderGeometry
    // =========================================================================

    @Test("ResolvedBorderGeometry conforms to BitwiseCopyable compile-time constraint")
    func testResolvedBorderGeometryBitwiseConstraint() {
        let geometry = ResolvedBorderGeometry(
            surfaceFrame: CGRect(x: 10.5, y: 20.25, width: 800.0, height: 600.0),
            rimLayerFrame: CGRect(x: 2.5, y: 2.5, width: 800.0, height: 600.0),
            backingScale: 2.0,
            clearance: 2.5
        )

        let constrained = assertBitwiseCopyableConstraint(geometry)
        #expect(constrained == geometry)
        #expect(constrained.rimBounds == geometry.rimBounds)
    }

    @Test("ResolvedBorderGeometry raw bitwise memory copy fidelity")
    func testResolvedBorderGeometryRawMemoryCopy() {
        let original = ResolvedBorderGeometry(
            surfaceFrame: CGRect(x: -500.75, y: 123.456, width: 1920.125, height: 1080.875),
            rimLayerFrame: CGRect(x: 4.0, y: 4.0, width: 1920.125, height: 1080.875),
            backingScale: 3.0,
            clearance: 4.0
        )

        let cloned = bitwiseClone(original)
        #expect(cloned == original)
        #expect(cloned.surfaceFrame == original.surfaceFrame)
        #expect(cloned.rimLayerFrame == original.rimLayerFrame)
        #expect(cloned.backingScale == original.backingScale)
        #expect(cloned.clearance == original.clearance)
    }

    @Test("ResolvedBorderGeometry MemoryLayout characteristics")
    func testResolvedBorderGeometryMemoryLayout() {
        #expect(MemoryLayout<ResolvedBorderGeometry>.size == 80)
        #expect(MemoryLayout<ResolvedBorderGeometry>.stride == 80)
        #expect(MemoryLayout<ResolvedBorderGeometry>.alignment == 8)
    }

    @Test("ResolvedBorderGeometry field byte offsets are contiguous with zero padding")
    func testResolvedBorderGeometryFieldOffsets() {
        #expect(MemoryLayout<ResolvedBorderGeometry>.offset(of: \ResolvedBorderGeometry.surfaceFrame) == 0)
        #expect(MemoryLayout<ResolvedBorderGeometry>.offset(of: \ResolvedBorderGeometry.rimLayerFrame) == 32)
        #expect(MemoryLayout<ResolvedBorderGeometry>.offset(of: \ResolvedBorderGeometry.backingScale) == 64)
        #expect(MemoryLayout<ResolvedBorderGeometry>.offset(of: \ResolvedBorderGeometry.clearance) == 72)
    }

    @Test("ResolvedBorderGeometry zero constant and raw zeroed memory layout")
    func testResolvedBorderGeometryZeroConstant() {
        let zero = ResolvedBorderGeometry.zero
        #expect(zero.surfaceFrame == .zero)
        #expect(zero.rimLayerFrame == .zero)
        #expect(zero.backingScale == 1.0)
        #expect(zero.clearance == 0.0)

        // Raw byte-level zero fill
        let zeroBytes = [UInt8](repeating: 0, count: MemoryLayout<ResolvedBorderGeometry>.size)
        let bitwiseZero = zeroBytes.withUnsafeBytes { raw in
            raw.load(as: ResolvedBorderGeometry.self)
        }
        #expect(bitwiseZero.surfaceFrame == .zero)
        #expect(bitwiseZero.rimLayerFrame == .zero)
        #expect(bitwiseZero.backingScale == 0.0)
        #expect(bitwiseZero.clearance == 0.0)
    }

    // =========================================================================
    // MARK: - 2. SpringState1D
    // =========================================================================

    @Test("SpringState1D conforms to BitwiseCopyable compile-time constraint")
    func testSpringState1DBitwiseConstraint() {
        let spring = SpringState1D(current: 120.5, target: 800.0, velocity: -45.2)
        let constrained = assertBitwiseCopyableConstraint(spring)
        #expect(constrained == spring)
    }

    @Test("SpringState1D raw bitwise memory copy fidelity and step equivalence")
    func testSpringState1DRawMemoryCopyAndStepping() {
        var original = SpringState1D(current: -150.0, target: 1440.0, velocity: 850.5)
        var cloned = bitwiseClone(original)
        #expect(cloned == original)

        let config = SpringConfiguration.hyprlandSnappy
        let dt = 1.0 / 120.0

        for _ in 0..<30 {
            original.step(dt: dt, config: config)
            cloned.step(dt: dt, config: config)
            #expect(cloned == original)
            #expect(cloned.current == original.current)
            #expect(cloned.velocity == original.velocity)
        }
    }

    @Test("SpringState1D MemoryLayout characteristics")
    func testSpringState1DMemoryLayout() {
        #expect(MemoryLayout<SpringState1D>.size == 24)
        #expect(MemoryLayout<SpringState1D>.stride == 24)
        #expect(MemoryLayout<SpringState1D>.alignment == 8)
    }

    @Test("SpringState1D field byte offsets are contiguous with zero padding")
    func testSpringState1DFieldOffsets() {
        #expect(MemoryLayout<SpringState1D>.offset(of: \SpringState1D.current) == 0)
        #expect(MemoryLayout<SpringState1D>.offset(of: \SpringState1D.target) == 8)
        #expect(MemoryLayout<SpringState1D>.offset(of: \SpringState1D.velocity) == 16)
    }

    @Test("SpringState1D zero constant matches raw zero-filled memory")
    func testSpringState1DZeroConstant() {
        let zero = SpringState1D.zero
        #expect(zero.current == 0.0)
        #expect(zero.target == 0.0)
        #expect(zero.velocity == 0.0)

        let zeroBytes = [UInt8](repeating: 0, count: MemoryLayout<SpringState1D>.size)
        let bitwiseZero = zeroBytes.withUnsafeBytes { raw in
            raw.load(as: SpringState1D.self)
        }
        #expect(bitwiseZero == zero)
    }

    // =========================================================================
    // MARK: - 3. WindowPhysicsFrame
    // =========================================================================

    @Test("WindowPhysicsFrame conforms to BitwiseCopyable compile-time constraint")
    func testWindowPhysicsFrameBitwiseConstraint() {
        let frame = WindowPhysicsFrame(
            current: CGRect(x: 100, y: 150, width: 400, height: 300),
            target: CGRect(x: 200, y: 250, width: 800, height: 600),
            initialVelocity: CGVector(dx: 10, dy: -20),
            currentAlpha: 0.2,
            targetAlpha: 1.0,
            initialAlphaVelocity: 0.5
        )

        let constrained = assertBitwiseCopyableConstraint(frame)
        #expect(constrained == frame)
        #expect(constrained.currentRect == frame.currentRect)
        #expect(constrained.targetRect == frame.targetRect)
        #expect(constrained.currentAlpha == frame.currentAlpha)
    }

    @Test("WindowPhysicsFrame raw bitwise memory copy fidelity and step equivalence")
    func testWindowPhysicsFrameRawMemoryCopyAndStepping() {
        var original = WindowPhysicsFrame(
            current: CGRect(x: 50, y: 80, width: 640, height: 480),
            target: CGRect(x: 300, y: 400, width: 1280, height: 960),
            initialVelocity: CGVector(dx: 25.0, dy: -15.0),
            currentAlpha: 0.0,
            targetAlpha: 1.0,
            initialAlphaVelocity: 1.0
        )

        var cloned = bitwiseClone(original)
        #expect(cloned == original)

        let config = SpringConfiguration.criticallyDamped
        let dt = 1.0 / 120.0

        for _ in 0..<20 {
            original.step(dt: dt, config: config)
            cloned.step(dt: dt, config: config)
            #expect(cloned == original)
            #expect(cloned.currentRect == original.currentRect)
            #expect(cloned.currentAlpha == original.currentAlpha)
        }
    }

    @Test("WindowPhysicsFrame MemoryLayout characteristics")
    func testWindowPhysicsFrameMemoryLayout() {
        #expect(MemoryLayout<WindowPhysicsFrame>.size == 152)
        #expect(MemoryLayout<WindowPhysicsFrame>.stride == 152)
        #expect(MemoryLayout<WindowPhysicsFrame>.alignment == 8)
    }

    @Test("WindowPhysicsFrame field byte offsets are contiguous with zero padding")
    func testWindowPhysicsFrameFieldOffsets() {
        #expect(MemoryLayout<WindowPhysicsFrame>.offset(of: \WindowPhysicsFrame.x) == 0)
        #expect(MemoryLayout<WindowPhysicsFrame>.offset(of: \WindowPhysicsFrame.y) == 24)
        #expect(MemoryLayout<WindowPhysicsFrame>.offset(of: \WindowPhysicsFrame.width) == 48)
        #expect(MemoryLayout<WindowPhysicsFrame>.offset(of: \WindowPhysicsFrame.height) == 72)
        #expect(MemoryLayout<WindowPhysicsFrame>.offset(of: \WindowPhysicsFrame.alpha) == 96)
        #expect(MemoryLayout<WindowPhysicsFrame>.offset(of: \WindowPhysicsFrame.initialRect) == 120)
    }

    @Test("WindowPhysicsFrame memberwise init and zero constant")
    func testWindowPhysicsFrameMemberwiseInitAndZero() {
        let x = SpringState1D(current: 10, target: 20, velocity: 5)
        let y = SpringState1D(current: 30, target: 40, velocity: -2)
        let w = SpringState1D(current: 100, target: 200, velocity: 0)
        let h = SpringState1D(current: 150, target: 250, velocity: 0)
        let a = SpringState1D(current: 0.5, target: 1.0, velocity: 0.1)
        let r = CGRect(x: 10, y: 30, width: 100, height: 150)

        let frame = WindowPhysicsFrame(x: x, y: y, width: w, height: h, alpha: a, initialRect: r)
        #expect(frame.x == x)
        #expect(frame.y == y)
        #expect(frame.width == w)
        #expect(frame.height == h)
        #expect(frame.alpha == a)
        #expect(frame.initialRect == r)

        let zero = WindowPhysicsFrame.zero
        #expect(zero.x == .zero)
        #expect(zero.y == .zero)
        #expect(zero.width == .zero)
        #expect(zero.height == .zero)
        #expect(zero.alpha == .zero)
        #expect(zero.initialRect == .zero)

        let zeroBytes = [UInt8](repeating: 0, count: MemoryLayout<WindowPhysicsFrame>.size)
        let bitwiseZero = zeroBytes.withUnsafeBytes { raw in
            raw.load(as: WindowPhysicsFrame.self)
        }
        #expect(bitwiseZero == zero)
    }

    // =========================================================================
    // MARK: - 4. Contiguous Array & Buffer Copy Semantics
    // =========================================================================

    @Test("Contiguous collection of SpringState1D elements supports bulk bitwise transfer")
    func testSpringState1DContiguousBufferTransfer() {
        var items: [SpringState1D] = []
        items.reserveCapacity(100)
        for i in 0..<100 {
            let fi = Double(i)
            items.append(SpringState1D(current: fi, target: fi * 10.0, velocity: fi * 2.0))
        }

        let count = items.count
        let byteCount = count * MemoryLayout<SpringState1D>.stride
        let rawBuffer = UnsafeMutableRawPointer.allocate(
            byteCount: byteCount,
            alignment: MemoryLayout<SpringState1D>.alignment
        )
        defer { rawBuffer.deallocate() }

        items.withUnsafeBytes { src in
            rawBuffer.copyMemory(from: src.baseAddress!, byteCount: byteCount)
        }

        let typedPointer = rawBuffer.bindMemory(to: SpringState1D.self, capacity: count)
        for i in 0..<count {
            #expect(typedPointer[i] == items[i])
        }
    }

    @Test("Contiguous collection of ResolvedBorderGeometry elements supports bulk bitwise transfer")
    func testResolvedBorderGeometryContiguousBufferTransfer() {
        var items: [ResolvedBorderGeometry] = []
        items.reserveCapacity(50)
        for i in 0..<50 {
            let fi = Double(i)
            let surface = CGRect(x: fi * 10.0, y: fi * 20.0, width: 800.0 + fi, height: 600.0 + fi)
            let rim = CGRect(x: 2.5, y: 2.5, width: 800.0 + fi, height: 600.0 + fi)
            let scale: CGFloat = (i % 2 == 0) ? 2.0 : 3.0
            items.append(ResolvedBorderGeometry(
                surfaceFrame: surface,
                rimLayerFrame: rim,
                backingScale: scale,
                clearance: 2.5
            ))
        }

        let count = items.count
        let byteCount = count * MemoryLayout<ResolvedBorderGeometry>.stride
        let rawBuffer = UnsafeMutableRawPointer.allocate(
            byteCount: byteCount,
            alignment: MemoryLayout<ResolvedBorderGeometry>.alignment
        )
        defer { rawBuffer.deallocate() }

        items.withUnsafeBytes { src in
            rawBuffer.copyMemory(from: src.baseAddress!, byteCount: byteCount)
        }

        let typedPointer = rawBuffer.bindMemory(to: ResolvedBorderGeometry.self, capacity: count)
        for i in 0..<count {
            #expect(typedPointer[i] == items[i])
        }
    }

    @Test("Contiguous collection of WindowPhysicsFrame elements supports bulk bitwise transfer")
    func testWindowPhysicsFrameContiguousBufferTransfer() {
        var items: [WindowPhysicsFrame] = []
        items.reserveCapacity(50)
        for i in 0..<50 {
            let fi = Double(i)
            let current = CGRect(x: fi * 5.0, y: fi * 10.0, width: 400.0 + fi, height: 300.0 + fi)
            let target = CGRect(x: fi * 15.0, y: fi * 25.0, width: 800.0 + fi, height: 600.0 + fi)
            let velocity = CGVector(dx: fi, dy: -fi)
            let alpha = Float(i) / 100.0
            items.append(WindowPhysicsFrame(
                current: current,
                target: target,
                initialVelocity: velocity,
                currentAlpha: alpha,
                targetAlpha: 1.0,
                initialAlphaVelocity: 0.1
            ))
        }

        let count = items.count
        let byteCount = count * MemoryLayout<WindowPhysicsFrame>.stride
        let rawBuffer = UnsafeMutableRawPointer.allocate(
            byteCount: byteCount,
            alignment: MemoryLayout<WindowPhysicsFrame>.alignment
        )
        defer { rawBuffer.deallocate() }

        items.withUnsafeBytes { src in
            rawBuffer.copyMemory(from: src.baseAddress!, byteCount: byteCount)
        }

        let typedPointer = rawBuffer.bindMemory(to: WindowPhysicsFrame.self, capacity: count)
        for i in 0..<count {
            #expect(typedPointer[i] == items[i])
        }
    }

    @Test("Bitwise copied structures maintain absolute value independence")
    func testBitwiseCopyMutationIndependence() {
        let original = WindowPhysicsFrame(
            current: CGRect(x: 100, y: 100, width: 500, height: 400),
            target: CGRect(x: 200, y: 200, width: 600, height: 500),
            initialVelocity: CGVector(dx: 10, dy: 10),
            currentAlpha: 0.5,
            targetAlpha: 1.0,
            initialAlphaVelocity: 0.25
        )

        var cloned = bitwiseClone(original)
        #expect(cloned == original)

        // Mutate cloned
        cloned.x.current = 999.0
        cloned.alpha.velocity = -88.0

        #expect(original.x.current == 100.0)
        #expect(original.alpha.velocity == 0.25)
        #expect(cloned != original)
    }

    @Test("BitwiseCopyable POD structs safely cross concurrent task boundaries")
    func testConcurrentTaskBoundaryTransfer() async {
        let original = WindowPhysicsFrame(
            current: CGRect(x: 50, y: 50, width: 300, height: 200),
            target: CGRect(x: 150, y: 150, width: 600, height: 400),
            initialVelocity: CGVector(dx: 5, dy: -5),
            currentAlpha: 0.8,
            targetAlpha: 1.0,
            initialAlphaVelocity: 0.0
        )

        let task = Task.detached { () -> WindowPhysicsFrame in
            var frame = original
            frame.step(dt: 1.0 / 120.0, config: .hyprlandSnappy)
            return frame
        }

        let stepped = await task.value
        #expect(stepped != original)
        #expect(stepped.x.current != original.x.current)
    }
}
