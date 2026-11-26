import Foundation
import UIKit
import ImageIO
import Observation

@Observable
final class PhotoStore {
    /// Bumped whenever a photo is saved/deleted so SwiftUI views relying on it re-render.
    private(set) var revision: Int = 0

    private let directory: URL

    init() {
        let fm = FileManager.default
        let support = try! fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = support.appendingPathComponent("photos", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        self.directory = dir
    }

    private func url(forDayKey dayKey: String) -> URL {
        directory.appendingPathComponent(dayKey).appendingPathExtension("jpg")
    }

    /// Photo date keys, sorted most recent first.
    func allPhotoDayKeys() -> [String] {
        _ = revision
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        let dayKeys: [String] = names.compactMap { name in
            guard name.hasSuffix(".jpg") else { return nil }
            return String(name.dropLast(4))
        }
        return dayKeys.sorted(by: >)
    }

    func hasPhoto(for date: Date) -> Bool {
        hasPhoto(forDayKey: Self.dayKey(for: date))
    }

    func hasPhoto(forDayKey dayKey: String) -> Bool {
        FileManager.default.fileExists(atPath: url(forDayKey: dayKey).path)
    }

    func loadImage(for date: Date) -> UIImage? {
        loadImage(forDayKey: Self.dayKey(for: date))
    }

    func loadImage(forDayKey dayKey: String) -> UIImage? {
        let path = url(forDayKey: dayKey).path
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return UIImage(contentsOfFile: path)
    }

    private var thumbnailCache: [String: UIImage] = [:]

    func thumbnail(forDayKey dayKey: String, maxPixelSize: CGFloat = 64) -> UIImage? {
        let url = url(forDayKey: dayKey)
        let key = "\(url.lastPathComponent)|\(Int(maxPixelSize))|\(revision)"
        if let cached = thumbnailCache[key] { return cached }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            return nil
        }
        let img = UIImage(cgImage: cg)
        thumbnailCache[key] = img
        return img
    }

    @discardableResult
    func save(_ image: UIImage, for date: Date) -> Bool {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return false }
        do {
            try data.write(to: url(forDayKey: Self.dayKey(for: date)), options: .atomic)
            revision &+= 1
            return true
        } catch {
            return false
        }
    }

    private static let filenameFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(for date: Date) -> String {
        filenameFormatter.string(from: date)
    }

    static func date(forDayKey dayKey: String) -> Date? {
        filenameFormatter.date(from: dayKey)
    }
}
