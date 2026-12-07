#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BTState) {
    BTStateCheckingFiles = 1,
    BTStateMetadata = 2,
    BTStateDownloading = 3,
    BTStateFinished = 4,
    BTStateSeeding = 5,
    BTStateCheckingResume = 7,
};

typedef NS_ENUM(NSInteger, BTEventKind) {
    BTEventFinished,
    BTEventError,
    BTEventAddFailed,
    BTEventMissing,
};

@interface BTTorrentStatus : NSObject
@property (nonatomic, readonly) NSString *ident;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *savePath;
@property (nonatomic, readonly) NSString *error;
@property (nonatomic, readonly) NSString *tracker;
@property (nonatomic, readonly) BTState state;
@property (nonatomic, readonly) BOOL paused;
@property (nonatomic, readonly) BOOL autoManaged;
@property (nonatomic, readonly) BOOL hasMetadata;
@property (nonatomic, readonly) BOOL moving;
@property (nonatomic, readonly) BOOL missing;
@property (nonatomic, readonly) double progress;
@property (nonatomic, readonly) int64_t total;
@property (nonatomic, readonly) int64_t done;
@property (nonatomic, readonly) int64_t downRate;
@property (nonatomic, readonly) int64_t upRate;
@property (nonatomic, readonly) int64_t downloaded;
@property (nonatomic, readonly) int64_t uploaded;
@property (nonatomic, readonly) int seeds;
@property (nonatomic, readonly) int peers;
@property (nonatomic, readonly) int seedsTotal;
@property (nonatomic, readonly) int peersTotal;
@property (nonatomic, readonly) int queue;
@property (nonatomic, readonly) int downLimit;
@property (nonatomic, readonly) int upLimit;
@property (nonatomic, readonly) double availability;
@property (nonatomic, readonly) int64_t added;
@property (nonatomic, readonly) int64_t completed;
@property (nonatomic, readonly) int64_t seedingTime;
@end

@interface BTEvent : NSObject
@property (nonatomic, readonly) BTEventKind kind;
@property (nonatomic, readonly) NSString *ident;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *message;
@end

@interface BTUpdate : NSObject
@property (nonatomic, readonly) NSArray<BTTorrentStatus *> *changed;
@property (nonatomic, readonly) NSArray<NSString *> *removed;
@property (nonatomic, readonly) NSArray<BTEvent *> *events;
@property (nonatomic, readonly) int dhtNodes;
@property (nonatomic, readonly) int port;
@end

@interface BTFile : NSObject
@property (nonatomic, readonly) int index;
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) int64_t size;
@property (nonatomic, readonly) double progress;
@property (nonatomic, readonly) int priority;
@end

@interface BTPeer : NSObject
@property (nonatomic, readonly) NSString *address;
@property (nonatomic, readonly) NSString *client;
@property (nonatomic, readonly) NSString *flags;
@property (nonatomic, readonly) double progress;
@property (nonatomic, readonly) int64_t downRate;
@property (nonatomic, readonly) int64_t upRate;
@property (nonatomic, readonly) int64_t downloaded;
@property (nonatomic, readonly) int64_t uploaded;
@end

@interface BTTracker : NSObject
@property (nonatomic, readonly) NSString *url;
@property (nonatomic, readonly) int tier;
@property (nonatomic, readonly) NSString *status;
@property (nonatomic, readonly) int seeds;
@property (nonatomic, readonly) int peers;
@property (nonatomic, readonly) int downloaded;
@property (nonatomic, readonly) int nextAnnounce;
@end

@interface BTInfo : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *hashV1;
@property (nonatomic, readonly) NSString *hashV2;
@property (nonatomic, readonly) NSString *comment;
@property (nonatomic, readonly) NSString *creator;
@property (nonatomic, readonly) int64_t created;
@property (nonatomic, readonly) int64_t totalSize;
@property (nonatomic, readonly) int pieceSize;
@property (nonatomic, readonly) int pieces;
@property (nonatomic, readonly) BOOL isPrivate;
@property (nonatomic, readonly) NSArray<BTFile *> *files;
@end

@interface BTSession : NSObject

- (instancetype)initWithStateDirectory:(NSString *)dir settings:(NSDictionary<NSString *, id> *)settings;
- (void)applySettings:(NSDictionary<NSString *, id> *)settings;
- (NSInteger)loadIPFilter:(nullable NSString *)path;
- (BTUpdate *)poll;
- (void)shutdown;

+ (nullable BTInfo *)infoForFile:(NSString *)path error:(NSString *_Nullable *_Nullable)error;
+ (nullable NSString *)nameForMagnet:(NSString *)uri;
- (nullable NSString *)addFile:(NSString *)path savePath:(NSString *)savePath priorities:(nullable NSArray<NSNumber *> *)priorities paused:(BOOL)paused;
- (nullable NSString *)addMagnet:(NSString *)uri savePath:(NSString *)savePath paused:(BOOL)paused;

- (void)pause:(NSString *)ident;
- (void)resume:(NSString *)ident;
- (void)forceStart:(NSString *)ident;
- (void)remove:(NSString *)ident deleteFiles:(BOOL)deleteFiles;
- (void)recheck:(NSString *)ident;
- (void)checkMissing;
- (void)locate:(NSString *)ident at:(NSString *)path;
- (void)reannounce:(NSString *)ident;
- (void)move:(NSString *)ident to:(NSString *)path;
- (void)queue:(NSString *)ident direction:(int)direction;
- (void)setFile:(NSString *)ident indexes:(NSArray<NSNumber *> *)indexes priority:(int)priority;
- (void)setLimits:(NSString *)ident down:(int)down up:(int)up;
- (void)setTrackers:(NSString *)ident tiers:(NSArray<NSArray<NSString *> *> *)tiers;
- (void)setPex:(BOOL)enabled;
- (nullable NSString *)magnet:(NSString *)ident;

- (nullable BTInfo *)info:(NSString *)ident;
- (NSArray<BTFile *> *)files:(NSString *)ident;
- (NSArray<BTPeer *> *)peers:(NSString *)ident;
- (NSArray<BTTracker *> *)trackers:(NSString *)ident;

+ (nullable NSString *)createTorrent:(NSString *)source
                              output:(NSString *)output
                            trackers:(NSArray<NSArray<NSString *> *> *)trackers
                            webSeeds:(NSArray<NSString *> *)webSeeds
                           pieceSize:(int)pieceSize
                           isPrivate:(BOOL)isPrivate
                             comment:(NSString *)comment
                             version:(int)version
                            progress:(void (^)(double))progress
                              magnet:(NSString *_Nullable *_Nonnull)magnet;

@end

NS_ASSUME_NONNULL_END
