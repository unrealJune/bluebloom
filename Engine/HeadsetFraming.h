#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// "transport": { …, "framing": "sony-mdr" }: a plugin's bytes are the payloads of a protocol that has its own envelope, and
// Blue Bloom does the envelope: escaping, length, checksum, sequence numbers, acknowledgements and the opening handshake.
// What a plugin sends and what it matches against are payloads only
extern NSString *const HeadsetFramingSonyMDR;   // "sony-mdr"

// Sony's MDR envelope (Sound Connect), as SonyHub documents it (github.com/gst537/SonyHub, MIT):
//   3E | escaped(type, sequence, length u32 big endian, payload, sum of those bytes mod 256) | 3C
// with 3C, 3D and 3E inside written as 3D 2C, 3D 2D and 3D 2E. Type 0C and 0E carry a payload, 01 acknowledges one
typedef NS_ENUM(uint8_t, SonyMDRType) {
    SonyMDRTypeAck = 0x01,
    SonyMDRTypeData = 0x0C,
    SonyMDRTypeData2 = 0x0E,
};

@interface SonyMDRMessage : NSObject
@property (nonatomic, readonly) uint8_t type;
@property (nonatomic, readonly) uint8_t sequence;
@property (nonatomic, readonly, copy) NSData *payload;
@end

@interface SonyMDRCodec : NSObject
+ (NSData *)frameOfType:(uint8_t)type sequence:(uint8_t)sequence payload:(nullable NSData *)payload;
// Whole, valid messages in what has come so far; a frame may be split over several calls. Damaged ones are left out
- (NSArray<SonyMDRMessage *> *)messagesFrom:(NSData *)bytes;
@end

// One framed RFCOMM channel, from its opening to its closing. Main queue only
@interface HeadsetFramedChannel : NSObject
+ (NSArray<NSString *> *)knownFramings;
// write hands wire bytes to the channel: NO when that failed
- (instancetype)initWithFraming:(NSString *)framing write:(BOOL (^)(NSData *frame))write;
@property (nonatomic, readonly, copy) NSString *framing;
// Payloads the headphones send, but not acknowledgements or the answer to the handshake
@property (nonatomic, copy, nullable) void (^received)(NSData *payload);
// Sends one payload once those before it are through (the first follows the handshake), again when it is not acknowledged.
// completion: delivered is YES once the headphones acknowledged it; writeFailed when the channel did not take the bytes
- (void)send:(NSData *)payload completion:(void (^)(BOOL delivered, BOOL writeFailed))completion;
// Bytes from the channel
- (void)take:(NSData *)bytes;
// The channel is gone: nothing more is written, and no completion comes
- (void)invalidate;
@end

NS_ASSUME_NONNULL_END
