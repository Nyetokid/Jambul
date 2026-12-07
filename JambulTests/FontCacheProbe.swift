import CoreFoundation
import Darwin

/// Counts the entries in CoreGraphics' font cache: one for each font, size and scale the process has drawn text at.
/// CoreGraphics keeps the cache private, so this reads it as a heap dump of Jambul showed it: a 48-byte cache, returned
/// by `CGFontCacheGetLocalCache`, holding its dictionary 32 bytes in. Nil if that ever stops being so.
enum FontCacheProbe {
    static var entries: Int? {
        guard let library = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(library, "CGFontCacheGetLocalCache") else { return nil }
        typealias LocalCache = @convention(c) () -> UnsafeMutableRawPointer?
        guard let cache = unsafeBitCast(symbol, to: LocalCache.self)(), malloc_size(cache) == 48 else { return nil }
        // No dictionary yet: nothing drawn.
        guard let dictionary = cache.load(fromByteOffset: 32, as: UnsafeRawPointer?.self) else { return 0 }
        guard malloc_size(dictionary) == 64 else { return nil }
        let object = Unmanaged<AnyObject>.fromOpaque(dictionary).takeUnretainedValue()
        guard CFGetTypeID(object) == CFDictionaryGetTypeID() else { return nil }
        return CFDictionaryGetCount(unsafeDowncast(object, to: CFDictionary.self))
    }
}
