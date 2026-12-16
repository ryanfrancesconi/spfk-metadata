// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

// ObjC++: names TagLib types, so it can only be imported from a .mm.
//
// The writers' methods on an already-open TagLib file, typed. Swift reaches the same changes
// through the public `toSession:`/`fromSession:` methods, which forward here; it never holds a
// TagLib pointer.

#pragma once

#import <Foundation/Foundation.h>

#import <taglib/fileref.h>
#import <taglib/tag.h>
#import <taglib/tfile.h>

#import "FlacFileC.h"
#import "MetadataSaveSession.h"
#import "MP4ChapterUtil.h"
#import "MPEGChapterUtil.h"
#import "TagFile.h"
#import "TagPicture.h"
#import "XiphChapterUtil.h"

NS_ASSUME_NONNULL_BEGIN

@interface MetadataSaveSession ()
/// Valid until `save` or the session's release.
@property(nonatomic, readonly) TagLib::FileRef *tagLibFileRef;
/// `tagLibFileRef`'s file.
@property(nonatomic, readonly) TagLib::File *tagLibFile;
@end

@interface TagFile ()
/// `save`'s changes, made to an open file without saving it. A WAV's ID3v2 tag alone is written,
/// its pictures untouched; INFO is left to the caller. False only when the rating cannot be written.
- (bool)writeToTagLibFile:(TagLib::File *)file;
@end

@interface FlacFileC ()
/// `load` from an open file. False when it is not a FLAC file.
- (bool)readFromTagLibFile:(TagLib::File *)file;
/// `save`'s change, made to an open file without saving it. False when it is not a FLAC file.
- (bool)writeToTagLibFile:(TagLib::File *)file;
@end

@interface MP4ChapterUtil ()
/// `write:to:`'s change, made to an open file without saving it.
+ (bool)write:(NSArray *)chapters toTagLibFile:(TagLib::File *)file;
@end

@interface MPEGChapterUtil ()
/// `write:to:`'s change, made to an open file without saving it.
+ (bool)write:(NSArray *)chapters toTagLibFile:(TagLib::File *)file;
@end

@interface XiphChapterUtil ()
/// `write:to:`'s change, made to an open file without saving it.
+ (bool)write:(NSArray *)chapters toTagLibFile:(TagLib::File *)file;
@end

@interface TagPicture ()
/// `write:path:`'s change, made to an open file without saving it. False only when the image can't
/// be encoded.
+ (bool)write:(nullable TagPictureRef *)picture toTagLibFileRef:(TagLib::FileRef *)fileRef;

/// The first picture in an open file's tag.
+ (nullable TagPictureRef *)readFromTag:(TagLib::Tag *)tag;

/// Nil removes the artwork. Does not save.
+ (bool)write:(nullable TagPictureRef *)picture toTag:(TagLib::Tag *)tag;
@end

NS_ASSUME_NONNULL_END
