// Saves up to 8 still images of a video: frames VIDEO FOLDER
import AVFoundation
import AppKit

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let length = try await asset.load(.duration).seconds
let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.maximumSize = CGSize(width: 1280, height: 1280)
let count = min(8, max(1, Int(length / 2)))
for i in 0..<count {
    let time = CMTime(seconds: length * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
    guard let image = try? await generator.image(at: time).image,
          let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { continue }
    try jpeg.write(to: URL(fileURLWithPath: String(format: "%@/frame-%02d.jpg", CommandLine.arguments[2], i + 1)))
}
