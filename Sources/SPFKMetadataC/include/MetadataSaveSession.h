// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One TagLib open of a file for a save: each writer's `toSession:` method changes it in memory,
/// and `save` writes them all at once, moving any audio they displace at most once.
@interface MetadataSaveSession : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// Nil when TagLib cannot open the file for writing.
- (nullable instancetype)initWithPath:(NSString *)path;

/// An AIFF's markers, written into the `MARK` chunk by `save`; positions convert at `sampleRate`. An
/// empty array removes the chunk.
- (void)setAIFFMarkers:(NSArray *)markers sampleRate:(double)sampleRate;

/// Writes every change and closes the file; the session cannot be used after it.
- (bool)save;

@end

NS_ASSUME_NONNULL_END
