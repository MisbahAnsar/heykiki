#import <AVFAudio/AVFAudio.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Opens microphones without the risk of ending the app.
///
/// When a microphone goes away or changes its format at the wrong moment, AVFoundation raises an Objective-C exception.
/// Swift cannot catch one, so it ends the app. These wrappers turn it into an ordinary error.
@interface SafeAudio : NSObject

- (instancetype)init NS_UNAVAILABLE;

/// The engine's microphone. Fails when there is none.
+ (nullable AVAudioInputNode *)inputNodeOfEngine:(AVAudioEngine *)engine
                                           error:(NSError **)error NS_SWIFT_NAME(inputNode(of:));

/// Turns Apple's voice processing (echo cancellation) on or off. Before the engine starts.
+ (BOOL)setVoiceProcessing:(BOOL)enabled
                    onNode:(AVAudioInputNode *)node
                     error:(NSError **)error NS_SWIFT_NAME(setVoiceProcessing(_:on:));

/// Listens to the node in whatever format it delivers. An earlier tap is replaced.
+ (BOOL)installTapOnNode:(AVAudioNode *)node
              bufferSize:(AVAudioFrameCount)bufferSize
                   block:(AVAudioNodeTapBlock)block
                   error:(NSError **)error NS_SWIFT_NAME(installTap(on:bufferSize:block:));

+ (BOOL)startEngine:(AVAudioEngine *)engine error:(NSError **)error NS_SWIFT_NAME(start(_:));

/// Removes the tap and stops the engine. Never fails: there is nothing left to do about it.
+ (void)stopEngine:(AVAudioEngine *)engine node:(nullable AVAudioNode *)node NS_SWIFT_NAME(stop(_:tappedNode:));

@end

NS_ASSUME_NONNULL_END
