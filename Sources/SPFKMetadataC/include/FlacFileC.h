// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#import <Foundation/Foundation.h>

#import "BEXTDescriptionC.h"
#import "TagAudioPropertiesC.h"

@class MetadataSaveSession;

NS_ASSUME_NONNULL_BEGIN

/// A FLAC's iXML and BEXT, stored in APPLICATION blocks (RFC 9639 § 8.4). Tags, artwork and chapters
/// go through the generic paths.
@interface FlacFileC : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// Set by `load`.
@property(nullable, nonatomic) TagAudioPropertiesC *audioPropertiesC;

@property(nullable, nonatomic) BEXTDescriptionC *bextDescriptionC;

@property(nullable, nonatomic) NSString *iXML;

/// False leaves the file's BEXT block as it is, whatever `bextDescriptionC` holds; true writes each
/// field that differs from the stored block over it. Defaults to true.
@property(nonatomic) bool bextNeedsSave;

/// False leaves the file's iXML block as it is, whatever `iXML` holds. Defaults to true.
@property(nonatomic) bool iXMLNeedsSave;

@property(nonatomic, strong, nonnull) NSString *path;

- (instancetype)initWithPath:(nonnull NSString *)path;

/// False when the file can't be opened or isn't FLAC.
- (bool)load;

/// `load` from `session`'s file. False when it is not a FLAC file.
- (bool)readFromSession:(MetadataSaveSession *)session;

/// A nil property removes its block.
- (bool)save;

/// `save`'s change, made to `session`'s file without saving it. False when it is not a FLAC file.
- (bool)writeToSession:(MetadataSaveSession *)session;

@end

NS_ASSUME_NONNULL_END
