// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#import <Foundation/Foundation.h>

#import "TagPictureRef.h"

@class MetadataSaveSession;

NS_ASSUME_NONNULL_BEGIN

/// Why `readPath:result:` returned what it did.
typedef NS_ENUM(NSInteger, TagPictureReadResult) {
    TagPictureReadResultFound = 0,
    TagPictureReadResultNone,
    TagPictureReadResultOpenFailed,
    TagPictureReadResultDecodeFailed,
};

/// Embedded artwork through TagLib's PICTURE complex property, in any container that has one.
@interface TagPicture : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@property(nullable, nonatomic) TagPictureRef *pictureRef;

- (nullable instancetype)initWithPicture:(nonnull TagPictureRef *)pictureRef;

// MARK: - Path-based (opens its own FileRef)

/// The first picture, or for a FLAC with none the XiphComment copy older versions wrote. Nil when
/// there is none or it doesn't decode.
- (nullable instancetype)initWithPath:(nonnull NSString *)path;

/// The picture `initWithPath:` reads; nil unless `result` is `TagPictureReadResultFound`.
+ (nullable TagPictureRef *)readPath:(nonnull NSString *)path result:(nonnull TagPictureReadResult *)result;

/// Nil removes the artwork. False only when the file can't be opened or the image can't be encoded.
+ (bool)write:(nullable TagPictureRef *)picture path:(nonnull NSString *)path;

/// `write:path:`'s change, made to `session`'s file without saving it. False only when the image
/// can't be encoded.
+ (bool)write:(nullable TagPictureRef *)picture toSession:(nonnull MetadataSaveSession *)session;

@end

NS_ASSUME_NONNULL_END
