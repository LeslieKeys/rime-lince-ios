#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DRGate) {
    DRGateReady = 0,
    DRGateMaintenance = 1,
    DRGateNoSession = 2,
    DRGateStale = 3,
    DRGateDeployFailed = 4,
};

typedef NS_ENUM(NSInteger, DRAction) {
    DRActionClearComposition = 0,
    DRActionSelectCandidateOnCurrentPage = 1,
    DRActionChangePage = 2,
    DRActionSelectSchema = 3,
    DRActionSelectTab = 4,
    DRActionDeleteCandidateOnCurrentPage = 5,
    DRActionToggleAscii = 6,
    DRActionClearTabs = 7,
    DRActionSetOption = 8,
    DRActionSetCaretPos = 9,
    DRActionCommitComposition = 10,
    DRActionSelectCandidateGlobal = 11,
    DRActionDeleteCandidateGlobal = 12,
    DRActionRefresh = 13,
    DRActionCandidateKeyOnCurrentPage = 14,
    DRActionCandidateKeyGlobal = 15,
    DRActionStrokeInput = 16,
    DRActionClearStroke = 17,
    DRActionSetPrivateInput = 18,
    DRActionBuildCorrection = 19,
    DRActionClearCorrection = 20,
};

@interface DRSnapshot : NSObject
@property (nonatomic, readonly) int64_t generation;
@property (nonatomic, readonly) int64_t revision;
@property (nonatomic, readonly) int64_t optionsRevision;
@property (nonatomic, readonly) int64_t tabsRevision;
@property (nonatomic, readonly) int64_t inputStatistics;
@property (nonatomic, readonly) BOOL handled;
@property (nonatomic, readonly) BOOL ascii;
@property (nonatomic, readonly) BOOL lastPage;
@property (nonatomic, readonly) DRGate gate;
@property (nonatomic, readonly) int32_t cursor;
@property (nonatomic, readonly) int32_t page;
@property (nonatomic, readonly) int32_t highlighted;
@property (nonatomic, copy, readonly) NSString *commit;
@property (nonatomic, copy, readonly) NSString *preedit;
@property (nonatomic, copy, readonly) NSString *schema;
@property (nonatomic, copy, readonly) NSString *schemaName;
@property (nonatomic, copy, readonly) NSString *preview;
@property (nonatomic, copy, readonly) NSArray<NSString *> *candidates;
@property (nonatomic, copy, readonly) NSArray<NSString *> *comments;
@property (nonatomic, copy, readonly) NSArray<NSString *> *tabs;
@property (nonatomic, copy, readonly) NSArray<NSString *> *labels;
@property (nonatomic, copy, readonly) NSString *strokeSequence;
@property (nonatomic, readonly) BOOL strokeAvailable;
@property (nonatomic, readonly) BOOL strokeTruncated;
@property (nonatomic, readonly) int64_t strokeEpoch;
@property (nonatomic, readonly) BOOL hostContextAllowed;
@property (nonatomic, readonly) int64_t hostContextPolicyRevision;
@end

@interface DRRawInput : NSObject
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, readonly) int32_t caret;
@end

/// Objective-C++ bridge around `direct_rime::Engine`.
/// IMPORTANT: Every method on an instance MUST be invoked on the exact same
/// single owner thread/queue that constructed the instance.
@interface DirectRimeEngine : NSObject

- (instancetype)init;

- (BOOL)startWithSharedDir:(NSString *)sharedDir
                   userDir:(NSString *)userDir
                   version:(NSString *)version
                 fullCheck:(BOOL)fullCheck
               minLogLevel:(int32_t)minLogLevel
                     error:(NSError * _Nullable * _Nullable)error;

- (void)stop;

- (DRSnapshot *)beginWithGeneration:(int64_t)generation
                            program:(NSString *)program
                         noLearning:(BOOL)noLearning
                    reuseAcrossApps:(BOOL)reuseAcrossApps
                         resetAscii:(BOOL)resetAscii;

- (DRSnapshot *)endWithGeneration:(int64_t)generation;

- (DRSnapshot *)beginSettings;
- (void)endSettings;

- (DRSnapshot *)keyWithGeneration:(int64_t)generation
                              sym:(int32_t)sym
                             mask:(int32_t)mask
                          release:(BOOL)isRelease
                       statistics:(BOOL)statistics;

- (DRSnapshot *)actionWithGeneration:(int64_t)generation
                            revision:(int64_t)revision
                              action:(DRAction)action
                               index:(int32_t)index
                               value:(NSString *)value
                          statistics:(BOOL)statistics;

- (nullable DRRawInput *)rawInputWithGeneration:(int64_t)generation
                                       revision:(int64_t)revision;

- (BOOL)deploy;
- (BOOL)deploymentDegraded;
- (BOOL)deploymentSucceeded;

- (NSArray<NSString *> *)schemas;
- (NSArray<NSString *> *)schemaEntries;
- (NSArray<NSString *> *)options;
- (NSString *)currentSchema;
- (BOOL)selectSchemas:(NSArray<NSString *> *)schemaIds;

- (BOOL)sync;
- (BOOL)restoreUserDictionary:(NSString *)snapshotPath;
- (NSArray<NSString *> *)restoreUserDictionaries:(NSArray<NSString *> *)snapshotPaths;
- (NSString *)syncDir;

- (NSArray<NSString *> *)candidatesWithGeneration:(int64_t)generation
                                           offset:(int32_t)offset
                                            limit:(int32_t)limit;

- (void)configurePredictionLearningWithGeneration:(int64_t)generation session:(NSString *)session;
- (NSString *)predictionLearningEventWithGeneration:(int64_t)generation;
- (void)acknowledgePredictionLearningWithGeneration:(int64_t)generation
                                              token:(NSString *)token
                                           accepted:(BOOL)accepted;
- (void)resetPredictionLearningWithGeneration:(int64_t)generation;
- (BOOL)clearPredictionLearningWithGeneration:(int64_t)generation;

@end

NS_ASSUME_NONNULL_END
