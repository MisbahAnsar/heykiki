#import "NudgeSafeAudio.h"

static NSError *ErrorFrom(NSException *exception) {
    return [NSError errorWithDomain:@"lol.heykiki.app.audio"
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: exception.reason ?: exception.name}];
}

@implementation SafeAudio

+ (AVAudioInputNode *)inputNodeOfEngine:(AVAudioEngine *)engine error:(NSError **)error {
    @try {
        AVAudioInputNode *node = engine.inputNode;
        if (node == nil && error) {
            *error = [NSError errorWithDomain:@"lol.heykiki.app.audio" code:2 userInfo:@{NSLocalizedDescriptionKey: @"no microphone"}];
        }
        return node;
    } @catch (NSException *exception) {
        if (error) *error = ErrorFrom(exception);
        return nil;
    }
}

+ (BOOL)setVoiceProcessing:(BOOL)enabled onNode:(AVAudioInputNode *)node error:(NSError **)error {
    @try {
        return [node setVoiceProcessingEnabled:enabled error:error];
    } @catch (NSException *exception) {
        if (error) *error = ErrorFrom(exception);
        return NO;
    }
}

+ (BOOL)installTapOnNode:(AVAudioNode *)node
              bufferSize:(AVAudioFrameCount)bufferSize
                   block:(AVAudioNodeTapBlock)block
                   error:(NSError **)error {
    @try {
        [node removeTapOnBus:0];
        [node installTapOnBus:0 bufferSize:bufferSize format:nil block:block];
        return YES;
    } @catch (NSException *exception) {
        if (error) *error = ErrorFrom(exception);
        return NO;
    }
}

+ (BOOL)startEngine:(AVAudioEngine *)engine error:(NSError **)error {
    @try {
        [engine prepare];
        return [engine startAndReturnError:error];
    } @catch (NSException *exception) {
        if (error) *error = ErrorFrom(exception);
        return NO;
    }
}

+ (void)stopEngine:(AVAudioEngine *)engine node:(AVAudioNode *)node {
    @try {
        [node removeTapOnBus:0];
        [engine stop];
    } @catch (NSException *exception) {
        NSLog(@"HeyKiki: closing the microphone failed: %@", exception.reason);
    }
}

@end
