// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#import <Foundation/Foundation.h>

#import "TagAudioPropertiesC.h"
#import "TagPicture.h"

NS_ASSUME_NONNULL_BEGIN

/// What a failed `-[CAFFileC save]` could not write.
typedef NS_OPTIONS(NSUInteger, CAFFileComponents) {
    CAFFileComponentsNone = 0,

    /// The file was refused or could not be opened: nothing was written, and `refusal` says why.
    CAFFileComponentsContainer = 1 << 0,

    /// The rating included.
    CAFFileComponentsTags = 1 << 1,

    CAFFileComponentsArtwork = 1 << 2,
    CAFFileComponentsXMP = 1 << 3,
    CAFFileComponentsIXML = 1 << 4,

    /// The regions included.
    CAFFileComponentsMarkers = 1 << 5,

    /// The Apple Loops strings.
    CAFFileComponentsLoop = 1 << 6,
};

/// Why `-[CAFFileC save]` left the file as it was.
typedef NS_ENUM(NSInteger, CAFFileRefusal) {
    CAFFileRefusalNone = 0,

    /// Not a CAF, or not readable or writable.
    CAFFileRefusalNotOpened,

    /// The recording was never finished: its audio runs to the end of the file, so anything added
    /// would become audio.
    CAFFileRefusalUnfinishedRecording,

    /// The chunks do not end where the file does, as in a truncated file or one whose writer padded
    /// a chunk: anything added could not be found again.
    CAFFileRefusalMalformedChunks,
};

/// A Core Audio Format file's `info` and Apple Loops strings, ID3 chunk (tags, rating, artwork and
/// XMP packet), iXML and markers through AudioToolbox, the ID3 tag itself through TagLib.
@interface CAFFileC : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// Set by `load` and `loadTags`.
@property(nullable, nonatomic) TagAudioPropertiesC *audioPropertiesC;

/// Every `info` string with a value, keyed as `kAFInfoDictionary_…` spells it. On save, the keys
/// set, an empty value removing its key; every key it does not name is left as it is.
@property(nonatomic) NSMutableDictionary *infoDictionary;

/// The ID3v2 tag's properties, keyed and joined as `TagFile.dictionary` holds them, `"RATING"`
/// included. Written through `TagFile`, so frames without a property key are kept.
@property(nonatomic) NSMutableDictionary *id3Properties;

/// The strings of the Apple Loops chunk, those with an empty value included. Empty when the file is
/// not a loop.
@property(nonatomic) NSMutableDictionary *loopStrings;

@property(nullable, nonatomic) NSString *iXML;

@property(nullable, nonatomic) TagPicture *tagPicture;

/// `AudioMarker`s of generic type. Nil when the file has none. A marker of any other type is another
/// app's: not listed, and kept by every save.
@property(nonatomic, strong, nullable) NSArray *markers;

/// `ChapterMarker`s, one for each region made of a start and an end marker alone. Nil when the file
/// has none. A region of any other shape is not listed, and is kept by every save.
@property(nonatomic, strong, nullable) NSArray *regions;

/// The XMP packet in the ID3 tag's `PRIV` frame.
@property(nullable, nonatomic) NSString *xmpPacket;

@property(nonatomic, strong, nonnull) NSString *path;

/// Default true. With false, `save` leaves the `info` strings and the ID3 properties as they are.
@property(nonatomic) bool tagsNeedsSave;

/// Default false. With true, `save` sets each of `loopStrings` the Apple Loops chunk has a key for,
/// adding and removing none. In a file with a `midi` chunk, fails and leaves the strings as they are
/// when they could not stay in their place, the `info`, `ID3 ` and `iXML` chunks beside them moved
/// away or not.
@property(nonatomic) bool loopNeedsSave;

/// Default true. With true, a nil `tagPicture` removes the artwork.
@property(nonatomic) bool artworkNeedsSave;

/// Default false, which keeps the stored packet. With true, `save` replaces it with `xmpPacket`,
/// removing it when nil.
@property(nonatomic) bool xmpNeedsSave;

/// Default true. With true, a nil or empty `iXML` removes the chunk.
@property(nonatomic) bool iXMLNeedsSave;

/// Default true. Covers `markers` and `regions`.
@property(nonatomic) bool markersNeedsSave;

- (instancetype)initWithPath:(nonnull NSString *)path;

/// False when Core Audio does not open the file as a CAF. Reads a file `save` would refuse.
- (bool)load;

/// Everything `load` reads but the markers, regions and artwork.
- (bool)loadTags;

/// Writes in place the chunks whose content changes, never moving the audio, then reads them back.
/// Nothing is written when nothing differs. On `false`, `failedComponents` names what was not
/// written; unless it holds `CAFFileComponentsContainer`, everything else was.
- (bool)save;

/// Set by `save`.
@property(nonatomic, readonly) CAFFileComponents failedComponents;

/// Set by `save`.
@property(nonatomic, readonly) CAFFileRefusal refusal;

@end

NS_ASSUME_NONNULL_END
