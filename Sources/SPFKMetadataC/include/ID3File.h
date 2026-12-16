// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#import <Foundation/Foundation.h>

#pragma once

NS_ASSUME_NONNULL_BEGIN

/// Every ID3v2 frame, not just the ones `TagFile`'s property map covers - PRIV (where XMP lives) and
/// TXXX included.
@interface ID3File : NSObject

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// Keyed by frame ID ("TIT2"), a TXXX by its description.
@property(nullable, nonatomic) NSMutableDictionary *dictionary;

@property(nonatomic, strong, nonnull) NSString *path;

- (instancetype)initWithPath:(nonnull NSString *)path;

/// False when there is no ID3v2 tag or it has no frames.
- (bool)load;

@end

NS_ASSUME_NONNULL_END
