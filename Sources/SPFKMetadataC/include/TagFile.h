// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#import "TagAudioPropertiesC.h"
#import <Foundation/Foundation.h>

@class MetadataSaveSession;

NS_ASSUME_NONNULL_BEGIN

/// Any TagLib format's tags as a dictionary keyed by property name.
@interface TagFile : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// Set by `load`.
@property(nullable, nonatomic) TagAudioPropertiesC *audioProperties;

/// `"RATING"` is carried here like any key but stored in each format's own rating frame. A FLAC,
/// Vorbis or Opus file's chapter fields are left out: they are markers, read by `XiphChapterUtil`.
@property(nullable, nonatomic) NSDictionary *dictionary;

@property(nonatomic, strong, nonnull) NSString *path;

/// An MP3's XMP packet, from the ID3v2 `PRIV` frame owned by `XMP`. Set by `load`.
@property(nullable, nonatomic) NSString *xmpPacket;

/// Default false, which keeps an MP3's stored packet. With true, `save` replaces it with `xmpPacket`,
/// removing it when nil. Other formats ignore both.
@property(nonatomic) bool xmpNeedsSave;

- (instancetype)initWithPath:(nonnull NSString *)path;

/// False when the file can't be opened or has no tag.
- (bool)load;

/// Replaces every tag with `dictionary`. Artwork is kept, and so are the chapters: every ID3v2 frame
/// of an MP3 that has no property key (`CHAP`, `CTOC`, other applications' `PRIV` and `GEOB`), and
/// a Xiph comment's chapter fields, which a chapter key in `dictionary` does not replace.
- (bool)save;

/// `save`'s changes, made to `session`'s file without saving it. False only when the rating cannot
/// be written.
- (bool)writeToSession:(MetadataSaveSession *)session;

@end

NS_ASSUME_NONNULL_END
