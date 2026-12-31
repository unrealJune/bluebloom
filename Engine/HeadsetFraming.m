#import "HeadsetFraming.h"

NSString *const HeadsetFramingSonyMDR = @"sony-mdr";

static const uint8_t kStart = 0x3E, kEnd = 0x3C, kEscape = 0x3D;
// Type, sequence, length and checksum
static const NSUInteger kEnvelopeBytes = 7;
// Longer than any message there is: what is collected without an end is thrown away
static const NSUInteger kMaxFrameBytes = 4096;
static const double kAckSeconds = 0.6;
static const NSUInteger kSendAttempts = 3;
static const double kHandshakeSeconds = 1;

@implementation SonyMDRMessage
- (instancetype)initWithType:(uint8_t)type sequence:(uint8_t)sequence payload:(NSData *)payload {
    if ((self = [super init])) {
        _type = type;
        _sequence = sequence;
        _payload = [payload copy];
    }
    return self;
}
@end

@implementation SonyMDRCodec {
    NSMutableData *_frame;   // Between start and end, unescaped; nil outside of a frame
    BOOL _escaped;
}

+ (NSData *)frameOfType:(uint8_t)type sequence:(uint8_t)sequence payload:(NSData *)payload {
    uint32_t length = (uint32_t)payload.length;
    uint8_t head[] = {type, sequence, (uint8_t)(length >> 24), (uint8_t)(length >> 16), (uint8_t)(length >> 8), (uint8_t)length};
    NSMutableData *plain = [NSMutableData dataWithBytes:head length:sizeof(head)];
    if (payload) [plain appendData:payload];
    uint8_t sum = 0;
    const uint8_t *bytes = plain.bytes;
    for (NSUInteger i = 0; i < plain.length; i++) sum = (uint8_t)(sum + bytes[i]);
    [plain appendBytes:&sum length:1];

    NSMutableData *frame = [NSMutableData dataWithBytes:&kStart length:1];
    bytes = plain.bytes;
    for (NSUInteger i = 0; i < plain.length; i++) {
        uint8_t byte = bytes[i];
        if (byte == kStart || byte == kEnd || byte == kEscape) {
            [frame appendBytes:&kEscape length:1];
            byte &= 0xEF;
        }
        [frame appendBytes:&byte length:1];
    }
    [frame appendBytes:&kEnd length:1];
    return frame;
}

static SonyMDRMessage *MessageFrom(NSData *frame) {
    if (frame.length < kEnvelopeBytes) return nil;
    const uint8_t *bytes = frame.bytes;
    uint32_t length = (uint32_t)bytes[2] << 24 | (uint32_t)bytes[3] << 16 | (uint32_t)bytes[4] << 8 | bytes[5];
    if (length != frame.length - kEnvelopeBytes) return nil;
    uint8_t sum = 0;
    for (NSUInteger i = 0; i < frame.length - 1; i++) sum = (uint8_t)(sum + bytes[i]);
    if (sum != bytes[frame.length - 1]) return nil;
    return [[SonyMDRMessage alloc] initWithType:bytes[0] sequence:bytes[1] payload:[frame subdataWithRange:NSMakeRange(6, length)]];
}

- (NSArray<SonyMDRMessage *> *)messagesFrom:(NSData *)data {
    NSMutableArray<SonyMDRMessage *> *messages = [NSMutableArray array];
    const uint8_t *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) {
        uint8_t byte = bytes[i];
        // Neither ever appears inside a frame, so a start always begins a new one, whatever came before
        if (byte == kStart) {
            _frame = [NSMutableData data];
            _escaped = NO;
        } else if (!_frame) {
            continue;
        } else if (byte == kEnd) {
            SonyMDRMessage *message = _escaped ? nil : MessageFrom(_frame);
            if (message) [messages addObject:message];
            _frame = nil;
        } else if (byte == kEscape && !_escaped) {
            _escaped = YES;
        } else {
            if (_escaped) byte |= 0x10;
            _escaped = NO;
            [_frame appendBytes:&byte length:1];
            if (_frame.length > kMaxFrameBytes) _frame = nil;
        }
    }
    return messages;
}

@end

@interface HeadsetFramedSend : NSObject
@property (nonatomic, copy) NSData *payload;
@property (nonatomic, copy) void (^completion)(BOOL delivered, BOOL writeFailed);
@end

@implementation HeadsetFramedSend
@end

typedef NS_ENUM(NSInteger, HandshakeState) { HandshakeNotStarted, HandshakeRunning, HandshakeDone };

@implementation HeadsetFramedChannel {
    BOOL (^_write)(NSData *frame);
    SonyMDRCodec *_codec;
    NSMutableArray<HeadsetFramedSend *> *_queue;
    HeadsetFramedSend *_current;
    NSUInteger _attempts;
    uint8_t _sequence;             // Of the next payload: what the last acknowledgement asked for
    NSUInteger _generation;        // Timers of before do nothing
    HandshakeState _handshake;
    NSData *_lastPayload;          // The last one received, to tell a repeat of it from a new one
    int _lastSequence;
    BOOL _invalid;
}

+ (NSArray<NSString *> *)knownFramings {
    return @[HeadsetFramingSonyMDR];
}

- (instancetype)initWithFraming:(NSString *)framing write:(BOOL (^)(NSData *))write {
    if ((self = [super init])) {
        _framing = [framing copy];
        _write = [write copy];
        _codec = [SonyMDRCodec new];
        _queue = [NSMutableArray array];
        _lastSequence = -1;
    }
    return self;
}

- (void)after:(double)seconds do:(void (^)(HeadsetFramedChannel *channel))block {
    NSUInteger generation = ++_generation;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf && !strongSelf->_invalid && strongSelf->_generation == generation) block(strongSelf);
    });
}

- (void)send:(NSData *)payload completion:(void (^)(BOOL, BOOL))completion {
    if (_invalid) {
        completion(NO, YES);
        return;
    }
    HeadsetFramedSend *send = [HeadsetFramedSend new];
    send.payload = payload;
    send.completion = completion;
    [_queue addObject:send];
    [self next];
}

- (void)next {
    if (_invalid || _current || _handshake == HandshakeRunning || !_queue.count) return;
    if (_handshake == HandshakeNotStarted) {
        // Sony headphones answer nothing else before this: 00 00, answered 01 …
        const uint8_t hello[] = {0x00, 0x00};
        _handshake = HandshakeRunning;
        HeadsetFramedSend *send = [HeadsetFramedSend new];
        send.payload = [NSData dataWithBytes:hello length:sizeof(hello)];
        __weak typeof(self) weakSelf = self;
        send.completion = ^(BOOL delivered, BOOL writeFailed) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_handshake != HandshakeRunning) return;
            if (!delivered) {
                [strongSelf handshakeEnded];
                return;
            }
            // Headphones that acknowledge it but do not answer get the payloads all the same
            [strongSelf after:kHandshakeSeconds do:^(HeadsetFramedChannel *channel) { [channel handshakeEnded]; }];
        };
        [self start:send];
        return;
    }
    HeadsetFramedSend *send = _queue[0];
    [_queue removeObjectAtIndex:0];
    [self start:send];
}

- (void)handshakeEnded {
    if (_handshake != HandshakeRunning) return;
    _handshake = HandshakeDone;
    [self next];
}

- (void)start:(HeadsetFramedSend *)send {
    _current = send;
    _attempts = 0;
    [self writeCurrent];
}

- (void)writeCurrent {
    _attempts++;
    if (!_write([SonyMDRCodec frameOfType:SonyMDRTypeData sequence:_sequence payload:_current.payload])) {
        [self endCurrent:NO writeFailed:YES];
        return;
    }
    if (!_current) return;
    [self after:kAckSeconds do:^(HeadsetFramedChannel *channel) {
        if (!channel->_current) return;
        if (channel->_attempts < kSendAttempts) [channel writeCurrent];
        else [channel endCurrent:NO writeFailed:NO];
    }];
}

- (void)endCurrent:(BOOL)delivered writeFailed:(BOOL)writeFailed {
    HeadsetFramedSend *send = _current;
    _current = nil;
    _generation++;
    if (send) send.completion(delivered, writeFailed);
    [self next];
}

- (void)take:(NSData *)bytes {
    for (SonyMDRMessage *message in [_codec messagesFrom:bytes]) {
        if (_invalid) return;
        if (message.type == SonyMDRTypeAck) {
            // It carries the number the next payload has; one that asks for the number just sent repeats an older one
            if (!_current || message.sequence == _sequence) continue;
            _sequence = message.sequence;
            [self endCurrent:YES writeFailed:NO];
            continue;
        }
        if (message.type != SonyMDRTypeData && message.type != SonyMDRTypeData2) continue;
        // The headphones repeat a message until it is acknowledged
        _write([SonyMDRCodec frameOfType:SonyMDRTypeAck sequence:(uint8_t)(1 - (message.sequence & 1)) payload:nil]);
        BOOL repeated = message.sequence == _lastSequence && [message.payload isEqualToData:_lastPayload];
        _lastSequence = message.sequence;
        _lastPayload = message.payload;
        if (repeated || !message.payload.length) continue;
        if (_handshake == HandshakeRunning && ((const uint8_t *)message.payload.bytes)[0] == 0x01) {
            // The answer also says that the greeting arrived, should its acknowledgement be lost
            if (_current) {
                _sequence = 1 - _sequence;
                _current = nil;
            }
            _generation++;
            [self handshakeEnded];
            continue;
        }
        if (_received) _received(message.payload);
    }
}

- (void)invalidate {
    _invalid = YES;
    _generation++;
    _current = nil;
    [_queue removeAllObjects];
    _received = nil;
}

@end
