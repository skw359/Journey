import AVFoundation
import UIKit

final class ReplayClipWriter {
    enum WriteError: Error { case couldNotWrite }

    let url: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let width = Int(ReplayClip.size.width * ReplayClip.scale)
    private let height = Int(ReplayClip.size.height * ReplayClip.scale)
    private var frame = 0

    init(url: URL) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.metadata = [Self.playAtFullSpeed]
        writer.shouldOptimizeForNetworkUse = true
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 12_000_000,
                AVVideoExpectedSourceFrameRateKey: ReplayClip.frameRate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? WriteError.couldNotWrite }
        writer.startSession(atSourceTime: .zero)
    }

    // Without this, in a .mov, Photos plays high frame rate videos in slow motion.
    private static var playAtFullSpeed: AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = .quickTimeMetadataFullFrameRatePlaybackIntent
        item.dataType = kCMMetadataBaseDataType_UInt8 as String
        item.value = NSNumber(value: 1)
        return item
    }

    func append(_ view: UIView) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? WriteError.couldNotWrite }
            try await Task.sleep(for: .milliseconds(5))
        }
        let buffer = try picture(of: view)
        let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(ReplayClip.frameRate))
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? WriteError.couldNotWrite
        }
        frame += 1
    }

    func finish() async throws {
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? WriteError.couldNotWrite }
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }

    private func picture(of view: UIView) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) }
        guard let buffer = made else { throw WriteError.couldNotWrite }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw WriteError.couldNotWrite }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: ReplayClip.scale, y: -ReplayClip.scale)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        guard view.drawHierarchy(in: view.bounds, afterScreenUpdates: false) else { throw WriteError.couldNotWrite }
        return buffer
    }
}
