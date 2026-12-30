// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#import <AudioToolbox/AudioToolbox.h>

#import <taglib/mpegfile.h>
#import <taglib/tbytevectorstream.h>
#import <taglib/tpropertymap.h>

#import "CAFAppleLoop.h"
#import "CAFChunks.h"
#import "CAFFileC.h"
#import "CAFInfoPairs.h"
#import "CAFMarkerChunks.h"
#import "FileSave.h"
#import "MetadataWriters+Internal.h"
#import "TagFile.h"
#import "TagRatingFile.h"
#import "TagUtil.h"

/// The `ID3 ` chunk's payload as a file holding only a tag, so that TagLib and every writer that
/// takes an MP3 work on it unchanged.
class CAFTagFile {
public:
    explicit CAFTagFile(const ByteVector &payload) : stream(payload), file(&stream, false, AudioProperties::Fast) {}

    MPEG::File *operator->() { return &file; }
    MPEG::File *get() { return &file; }

    /// Empty when the tag is.
    ByteVector render() {
        FileSave::save(&file);
        return *stream.data();
    }

private:
    ByteVectorStream stream;
    MPEG::File file;
};

/// Up to the first null.
static NSString *_Nullable textFromPayload(const ByteVector &payload) {
    const int end = payload.find('\0');
    const ByteVector text = end < 0 ? payload : payload.mid(0, end);

    if (text.isEmpty()) return nil;

    return [[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSUTF8StringEncoding] ?:
        [[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSISOLatin1StringEncoding];
}

static NSString *_Nullable xmpPacketInTag(ID3v2::Tag *tag) {
    const auto packets = TagUtil::xmpPrivateFrameData(tag);
    return packets.empty() ? nil : [[NSString alloc] initWithBytes:packets.front().data() length:packets.front().size() encoding:NSUTF8StringEncoding];
}

/// Joined as `TagFile.dictionary` holds them, with the rating.
static NSMutableDictionary *propertiesInTag(CAFTagFile &tagFile) {
    NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];

    for (const auto &[key, values] : tagFile->ID3v2Tag()->properties()) {
        [dictionary setValue:@(values.toString().toCString(true)) ?: @"" forKey:@(key.toCString(true))];
    }

    // Outside the PropertyMap; see TagRatingFile.h.
    if (const int stars = TagRatingFile::readFromFile(tagFile.get()); stars >= 1) {
        [dictionary setValue:[NSString stringWithFormat:@"%d", stars] forKey:@"RATING"];
    }

    return dictionary;
}

/// Whether `picture` is `stored`, unchanged since it was read.
static bool isStoredPicture(TagPictureRef *_Nullable picture, TagPictureRef *_Nullable stored) {
    if (!picture || !stored) return picture == stored;

    return picture.storedData && [picture.storedData isEqualToData:stored.storedData] &&
        [picture.pictureDescription ?: @"" isEqualToString:stored.pictureDescription ?: @""] &&
        [picture.pictureType ?: @"" isEqualToString:stored.pictureType ?: @""];
}

@implementation CAFFileC

- (instancetype)initWithPath:(nonnull NSString *)path {
    self = [super init];
    _path = path;

    _infoDictionary = [[NSMutableDictionary alloc] init];
    _id3Properties = [[NSMutableDictionary alloc] init];
    _loopStrings = [[NSMutableDictionary alloc] init];

    _tagsNeedsSave = true;
    _artworkNeedsSave = true;
    _iXMLNeedsSave = true;
    _markersNeedsSave = true;

    return self;
}

// MARK: - Load

- (bool)load {
    return [self read:true];
}

- (bool)loadTags {
    return [self read:false];
}

/// The tags, XMP packet, iXML and audio properties, and with `everything` the other components too.
- (bool)read:(bool)everything {
    if (![self readAudioProperties]) return false;

    const CAFChunks::Table table = CAFChunks::read(_path.fileSystemRepresentation);

    _infoDictionary = CAFInfoPairs::read(table.payload("info"));
    _loopStrings = CAFInfoPairs::readAll(table.appleLoopStrings());
    _iXML = textFromPayload(table.payload("iXML"));

    CAFTagFile tagFile(table.payload("ID3 "));
    _id3Properties = propertiesInTag(tagFile);
    _xmpPacket = xmpPacketInTag(tagFile->ID3v2Tag());

    if (everything) {
        TagPictureRef *pictureRef = [TagPicture readFromTag:tagFile->ID3v2Tag()];
        _tagPicture = pictureRef ? [[TagPicture alloc] initWithPicture:pictureRef] : nil;

        _markers = CAFMarkerChunks::readMarkers(table);
        _regions = CAFMarkerChunks::readRegions(table);
    }

    return true;
}

- (bool)readAudioProperties {
    AudioFileID file = nullptr;
    NSURL *url = [NSURL fileURLWithPath:_path];

    if (AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, kAudioFileCAFType, &file) != noErr) return false;

    AudioStreamBasicDescription format = {};
    Float64 duration = 0;
    UInt32 bitRate = 0;
    UInt32 fileType = 0;

    UInt32 size = sizeof(fileType);
    AudioFileGetProperty(file, kAudioFilePropertyFileFormat, &size, &fileType);

    size = sizeof(format);
    const OSStatus status = AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &size, &format);

    size = sizeof(duration);
    AudioFileGetProperty(file, kAudioFilePropertyEstimatedDuration, &size, &duration);

    size = sizeof(bitRate);
    AudioFileGetProperty(file, kAudioFilePropertyBitRate, &size, &bitRate);

    AudioFileClose(file);

    // The type passed to open is a hint: Core Audio opens a WAV given it.
    if (status != noErr || fileType != kAudioFileCAFType) return false;

    _audioPropertiesC = [[TagAudioPropertiesC alloc] init];
    _audioPropertiesC.sampleRate = format.mSampleRate;
    _audioPropertiesC.duration = duration;
    _audioPropertiesC.bitRate = static_cast<int>(bitRate / 1000);
    _audioPropertiesC.channelCount = static_cast<int>(format.mChannelsPerFrame);
    _audioPropertiesC.bitsPerSample = static_cast<int>(format.mBitsPerChannel);

    return true;
}

// MARK: - Save

- (bool)save {
    _failedComponents = CAFFileComponentsNone;

    CAFChunks::Table table = CAFChunks::read(_path.fileSystemRepresentation);

    switch (table.state) {
    case CAFChunks::State::Complete: _refusal = CAFFileRefusalNone; break;
    case CAFChunks::State::Unfinished: _refusal = CAFFileRefusalUnfinishedRecording; break;
    case CAFChunks::State::Malformed: _refusal = CAFFileRefusalMalformedChunks; break;
    case CAFChunks::State::Unreadable: _refusal = CAFFileRefusalNotOpened; break;
    }

    if (_refusal != CAFFileRefusalNone) {
        _failedComponents = CAFFileComponentsContainer;
        return false;
    }

    // First, before another chunk takes the free space beside it, and on its own, so that what
    // becomes of it leaves the rest of the save as asked.
    if (_loopNeedsSave && [self writeLoopTo:table]) {
        table = CAFChunks::read(_path.fileSystemRepresentation);

        if (table.state != CAFChunks::State::Complete) {
            _refusal = CAFFileRefusalMalformedChunks;
            _failedComponents = CAFFileComponentsContainer;
            return false;
        }
    }

    std::vector<CAFChunks::Edit> edits;

    if (_iXMLNeedsSave && ![_iXML ?: @"" isEqualToString:textFromPayload(table.payload("iXML")) ?: @""]) {
        CAFChunks::append(edits, table, "iXML", _iXML.length > 0 ? ByteVector(_iXML.UTF8String) : ByteVector(), CAFFileComponentsIXML);
    }

    if (_tagsNeedsSave) {
        if (const auto info = CAFInfoPairs::applying(_infoDictionary, table.payload("info"))) {
            CAFChunks::append(edits, table, "info", *info, CAFFileComponentsTags);
        } else {
            _failedComponents |= CAFFileComponentsTags;
        }
    }

    [self appendTagEditsTo:edits from:table];

    if (_markersNeedsSave && !CAFMarkerChunks::appendEdits(edits, table, _markers ?: @[], _regions ?: @[], CAFFileComponentsMarkers)) {
        _failedComponents |= CAFFileComponentsMarkers;
    }

    if (!edits.empty() && !CAFChunks::write(_path.fileSystemRepresentation, table, edits)) {
        _refusal = CAFFileRefusalNotOpened;
        _failedComponents = CAFFileComponentsContainer;
        return false;
    }

    for (const CAFChunks::Edit &edit : edits) {
        if (!edit.written) _failedComponents |= static_cast<CAFFileComponents>(edit.owner);
    }

    return _failedComponents == CAFFileComponentsNone;
}

/// Whether the file may have changed, so that `table` no longer describes it.
- (bool)writeLoopTo:(const CAFChunks::Table &)table {
    const ByteVector stored = table.appleLoopStrings();
    const auto strings = CAFInfoPairs::replacing(_loopStrings, stored);

    if (strings && *strings == stored) return false;

    if (!strings) {
        _failedComponents |= CAFFileComponentsLoop;
        return false;
    }

    switch (CAFAppleLoop::write(_path.fileSystemRepresentation, table, *strings)) {
    case CAFAppleLoop::Result::Written: break;
    case CAFAppleLoop::Result::Refused: _failedComponents |= CAFFileComponentsLoop; break;
    // With the tags, so that the save is not taken for a complete one.
    case CAFAppleLoop::Result::Failed: _failedComponents |= CAFFileComponentsLoop | CAFFileComponentsTags; break;
    }

    return true;
}

/// The `ID3 ` chunk with whichever of the tags, artwork and packet need saving and differ from the
/// stored ones. Rendering alone reorders and re-encodes frames, so the chunk is not rendered otherwise.
- (void)appendTagEditsTo:(std::vector<CAFChunks::Edit> &)edits from:(const CAFChunks::Table &)table {
    CAFTagFile tagFile(table.payload("ID3 "));
    CAFFileComponents components = CAFFileComponentsNone;

    // Before the artwork, which `TagFile` would otherwise keep as it was.
    if (_tagsNeedsSave && ![_id3Properties isEqualToDictionary:propertiesInTag(tagFile)]) {
        TagFile *properties = [[TagFile alloc] initWithPath:_path];
        properties.dictionary = _id3Properties;
        components |= CAFFileComponentsTags;

        if (![properties writeToTagLibFile:tagFile.get()]) _failedComponents |= CAFFileComponentsTags;
    }

    if (_artworkNeedsSave && !isStoredPicture(_tagPicture.pictureRef, [TagPicture readFromTag:tagFile->ID3v2Tag()])) {
        components |= CAFFileComponentsArtwork;

        if (![TagPicture write:_tagPicture.pictureRef toTag:tagFile->ID3v2Tag(true)]) _failedComponents |= CAFFileComponentsArtwork;
    }

    if (_xmpNeedsSave && ![_xmpPacket ?: @"" isEqualToString:xmpPacketInTag(tagFile->ID3v2Tag()) ?: @""]) {
        components |= CAFFileComponentsXMP;
        TagUtil::setXMPPrivateFrame(tagFile->ID3v2Tag(true), _xmpPacket.length > 0 ? ByteVector(_xmpPacket.UTF8String) : ByteVector());
    }

    if (components != CAFFileComponentsNone) CAFChunks::append(edits, table, "ID3 ", tagFile.render(), components);
}

@end
