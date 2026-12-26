import CoreMediaIO
import Foundation

let camera = try CameraProvider(camera: CameraDevice(relay: CameraRelay()))
CMIOExtensionProvider.startService(provider: camera.provider)
CFRunLoopRun()
