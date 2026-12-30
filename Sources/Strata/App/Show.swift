import MetalKit

/// What fills one display while the saver is up: the flight (Renderer), a look down the microscope, a battlefield or powder in the air.
protocol Show: MTKViewDelegate {
    var recorder: BugRecorder? { get set }
    // Set by the S key: the next frame is saved here as a PNG at screen size.
    var shotPath: String? { get set }
    func setBattery(_ battery: Bool, view: MTKView)
    /// Waits for every frame already committed.
    func drain()
    /// The state a B press records beside the clip.
    func report(to dir: URL, binary: String)
}
