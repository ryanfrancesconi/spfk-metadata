// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#import <Foundation/Foundation.h>

@class MetadataSaveSession;

NS_ASSUME_NONNULL_BEGIN

/// Chapters in a FLAC, Vorbis or Opus XiphComment: `CHAPTER000=HH:MM:SS.mmm`, `CHAPTER000NAME`, and
/// for a region `CHAPTER000END`. Without an END, a chapter ends where the next begins.
@interface XiphChapterUtil : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// In chapter-number order; empty when it isn't Xiph or has no chapters. Nil when the file can't be opened.
+ (nullable NSArray *)read:(NSString *)path;

/// Replaces every CHAPTER* field.
+ (bool)write:(NSArray *)chapters to:(NSString *)path;

/// `write:to:`'s change, made to `session`'s file without saving it.
+ (bool)write:(NSArray *)chapters toSession:(MetadataSaveSession *)session;

+ (bool)remove:(NSString *)path;

@end

NS_ASSUME_NONNULL_END
